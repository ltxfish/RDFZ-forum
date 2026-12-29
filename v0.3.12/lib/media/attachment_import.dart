import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum AttachmentKind { photo, video, file }

enum AttachmentImportPhase {
  idle,
  selecting,
  copying,
  checking,
  cancelling,
  selected,
  failed,
}

/// The selected file is a local, app-owned copy, not a remote upload.
@immutable
class ForumFileAttachment {
  const ForumFileAttachment._(this.path, this.name, this.mime, this.bytes);
  final String path, name, mime;
  final int bytes;
  static bool validPath(String path) =>
      path.startsWith('/') &&
      !path.split('/').contains('..') &&
      !path.contains(String.fromCharCode(0)) &&
      RegExp(r'/forum_media/file[-0-9]+[.]bin$').hasMatch(path);
  factory ForumFileAttachment.fromJson(Map<dynamic, dynamic> json) {
    final path = json['path'];
    if (path is! String || !validPath(path)) {
      throw const FormatException('Invalid app-owned attachment path');
    }
    final info = _attachmentInfo(json);
    return ForumFileAttachment._(path, info.name, info.mime, info.bytes);
  }
  Map<String, Object> toJson() => {
    'path': path,
    'name': name,
    'mime': mime,
    'bytes': bytes,
  };
}

/// Private data stores only a native-generated file ID (never a public path).
/// Native resolution always uses the current opaque account; a different
/// account cannot resolve the same ID in its private storage.
@immutable
class PrivateAttachment {
  const PrivateAttachment._(
    this.id,
    this.kind,
    this.name,
    this.mime,
    this.bytes,
  );
  final String id, name, mime;
  final AttachmentKind kind;
  final int bytes;
  factory PrivateAttachment.fromJson(Map<dynamic, dynamic> json) {
    final id = json['id'], k = json['kind'];
    if (id is! String ||
        !RegExp(
          r'^[a-f0-9]{32}[.](img|jpg|jpeg|png|gif|webp|bin|mp4|mov|webm|3gp|mkv)$',
        ).hasMatch(id) ||
        k is! String) {
      throw const FormatException('Invalid private attachment ID');
    }
    final kind = AttachmentKind.values.byName(k);
    if ((kind == AttachmentKind.photo) !=
            RegExp(r'[.](img|jpg|jpeg|png|gif|webp)$').hasMatch(id) ||
        (kind == AttachmentKind.file) != id.endsWith('.bin')) {
      throw const FormatException('Invalid attachment kind');
    }
    final info = _attachmentInfo(json);
    return PrivateAttachment._(id, kind, info.name, info.mime, info.bytes);
  }
  Map<String, Object> toJson() => {
    'id': id,
    'kind': kind.name,
    'name': name,
    'mime': mime,
    'bytes': bytes,
  };
}

({String name, String mime, int bytes}) _attachmentInfo(
  Map<dynamic, dynamic> json,
) {
  final name = json['name'], mime = json['mime'], bytes = json['bytes'];
  if (name is! String ||
      name.trim().isEmpty ||
      name.runes.length > 100 ||
      name.runes.any(
        (r) =>
            r < 32 ||
            r == 127 ||
            r == 47 ||
            r == 92 ||
            (r >= 0x202a && r <= 0x202e) ||
            (r >= 0x2066 && r <= 0x2069),
      ) ||
      mime is! String ||
      mime.length > 100 ||
      !RegExp(r'^[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+$').hasMatch(mime) ||
      bytes is! int ||
      bytes <= 0 ||
      bytes > 128 * 1024 * 1024) {
    throw const FormatException('Invalid attachment metadata');
  }
  return (name: name, mime: mime, bytes: bytes);
}

String attachmentSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// One native request, one local progress state. The native side emits real
/// copied byte counts at at most ~11 Hz. Never updates the host composer
/// layout or pretends transfer to a remote server is happening.
class AttachmentImportController extends ChangeNotifier {
  static const _events = MethodChannel('campus.attachments.progress');
  static final Map<String, AttachmentImportController> _active = {};
  static int _nonce = 0;
  MethodChannel? _channel;
  String? _request;
  bool _disposed = false;
  AttachmentImportPhase phase = AttachmentImportPhase.idle;
  AttachmentKind kind = AttachmentKind.photo;
  int bytes = 0;
  int? total;
  String? error;

  bool get busy => switch (phase) {
    AttachmentImportPhase.selecting ||
    AttachmentImportPhase.copying ||
    AttachmentImportPhase.checking ||
    AttachmentImportPhase.cancelling => true,
    _ => false,
  };
  bool get canCancel =>
      phase == AttachmentImportPhase.copying ||
      phase == AttachmentImportPhase.checking;
  double? get fraction {
    final t = total;
    if (t == null || t <= 0) return null;
    return (bytes / t).clamp(0.0, 1.0).toDouble();
  }

  void _set(AttachmentImportPhase value) {
    if (_disposed) return;
    phase = value;
    notifyListeners();
  }

  static void _install() {
    if (_active.isNotEmpty) return;
    _events.setMethodCallHandler((call) async {
      if (call.method != 'progress' || call.arguments is! Map) return;
      final data = call.arguments as Map;
      _active[data['requestId']]?._progress(data);
    });
  }

  void _progress(Map data) {
    if (_disposed || !busy || phase == AttachmentImportPhase.cancelling) return;
    final b = data['bytes'], t = data['total'];
    if (b is! int || b < bytes) return;
    bytes = b;
    total = t is int && t > 0 ? t : null;
    if (data['phase'] == 'checking') {
      _set(AttachmentImportPhase.checking);
    } else if (data['phase'] == 'copying') {
      _set(AttachmentImportPhase.copying);
    }
  }

  Future<T?> run<T>(
    MethodChannel channel,
    String method,
    AttachmentKind selectedKind,
    T Function(Object value) decode, {
    Map<String, Object> extra = const {},
  }) async {
    if (_disposed || busy) return null;
    _install();
    final id = 'a${DateTime.now().microsecondsSinceEpoch}_${++_nonce}';
    _channel = channel;
    _request = id;
    _active[id] = this;
    kind = selectedKind;
    bytes = 0;
    total = null;
    error = null;
    _set(AttachmentImportPhase.selecting);
    try {
      final raw = await channel.invokeMethod<Object>(method, {
        ...extra,
        'requestId': id,
      });
      if (raw == null) {
        _set(AttachmentImportPhase.idle);
        return null;
      }
      final value = decode(raw);
      // Validation and durable draft ownership take place in the caller.
      // Don't discard or hide an actual native result if dispose raced it;
      // the caller receives the value and cleans the selected draft.
      _set(AttachmentImportPhase.selected);
      return value;
    } on PlatformException catch (e) {
      error = e.message ?? '读取附件失败，请重试';
      _set(AttachmentImportPhase.failed);
      rethrow;
    } catch (_) {
      error = '读取附件失败，请重试';
      _set(AttachmentImportPhase.failed);
      rethrow;
    } finally {
      _active.remove(id);
      if (_request == id) {
        _request = null;
        _channel = null;
      }
    }
  }

  Future<void> cancel() async {
    final id = _request, channel = _channel;
    if (!canCancel || id == null || channel == null) return;
    _set(AttachmentImportPhase.cancelling);
    try {
      final accepted = await channel.invokeMethod<bool>(
        'cancelAttachmentImport',
        {'requestId': id},
      );
      // False means native already finished; let the original response settle.
      if (accepted != true && _request == id)
        _set(AttachmentImportPhase.checking);
    } catch (_) {
      if (_request == id) _set(AttachmentImportPhase.copying);
    }
  }

  /// Used by authorization-aware owners even while the native chooser is
  /// open. It cannot forcibly dismiss another app; native marks the pending
  /// selection cancelled and will not read/write the returned URI.
  Future<void> abort() async {
    final id = _request, channel = _channel;
    if (id == null || channel == null) return;
    _set(AttachmentImportPhase.cancelling);
    try {
      await channel.invokeMethod<Object>('cancelAttachmentImport', {
        'requestId': id,
      });
    } catch (_) {}
  }

  void reset() {
    if (!busy) {
      bytes = 0;
      total = null;
      error = null;
      _set(AttachmentImportPhase.idle);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final id = _request, channel = _channel;
    if (id != null) {
      _active.remove(id);
      if (channel != null) {
        unawaited(
          channel
              .invokeMethod<Object>('cancelAttachmentImport', {'requestId': id})
              .then<void>((_) {}, onError: (Object _, StackTrace __) {}),
        );
      }
    }
    super.dispose();
  }
}

/// Native private attachment operations; IDs remain account-contained.
class PrivateAttachmentStorage {
  const PrivateAttachmentStorage({
    MethodChannel channel = const MethodChannel('campus.local'),
  }) : _channel = channel;
  final MethodChannel _channel;
  Future<PrivateAttachment?> pick(
    String account,
    AttachmentKind kind,
    AttachmentImportController progress,
  ) => progress.run(
    _channel,
    'privateAttachment',
    kind,
    (raw) => PrivateAttachment.fromJson(raw as Map),
    extra: {'account': account, 'kind': kind.name},
  );
  Future<String?> path(String account, String id) =>
      _channel.invokeMethod<String>('privateAttachmentPath', {
        'account': account,
        'id': id,
      });
  Future<void> discard(String account, String id) =>
      _channel.invokeMethod<void>('discardPrivateAttachment', {
        'account': account,
        'id': id,
      });
  Future<void> prune(String account, Iterable<String> keep) =>
      _channel.invokeMethod<void>('prunePrivateAttachments', {
        'account': account,
        'keep': keep.toList(),
      });
}

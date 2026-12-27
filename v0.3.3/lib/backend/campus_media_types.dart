import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:tweaxy/media/attachment_import.dart';

const campusMediaMaxBytes = 128 * 1024 * 1024;
const campusPhotoMaxBytes = 40 * 1024 * 1024;

/// Server identifiers are opaque resources, never arbitrary filesystem paths,
/// media URLs, phone numbers or display names.
String requireCampusResourceId(Object? value, [String field = 'id']) {
  if (value is! String ||
      !RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$').hasMatch(value) ||
      value.contains('..') ||
      RegExp(
        r'^(?:file|asset|http|https|content|data|blob):',
        caseSensitive: false,
      ).hasMatch(value)) {
    throw FormatException('Invalid $field');
  }
  return value;
}

Map<String, Object?> requireCampusMap(Object? value, [String field = 'data']) {
  if (value is! Map || value.keys.any((key) => key is! String)) {
    throw FormatException('Invalid $field');
  }
  return Map<String, Object?>.from(value);
}

void _validateMetadata(
  AttachmentKind kind,
  String name,
  String mime,
  int bytes,
) {
  if (name.trim().isEmpty ||
      name.runes.length > 100 ||
      name.runes.any((r) {
        return r < 32 ||
            r == 127 ||
            r == 47 ||
            r == 92 ||
            (r >= 0x202a && r <= 0x202e) ||
            (r >= 0x2066 && r <= 0x2069);
      }) ||
      mime.length > 100 ||
      !RegExp(r'^[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+$').hasMatch(mime) ||
      kind == AttachmentKind.photo && !mime.startsWith('image/') ||
      kind == AttachmentKind.video && !mime.startsWith('video/') ||
      bytes <= 0 ||
      bytes >
          (kind == AttachmentKind.photo
              ? campusPhotoMaxBytes
              : campusMediaMaxBytes)) {
    throw const FormatException('Invalid attachment metadata');
  }
}

/// The only attachment information passed into a message/post server body is
/// the id returned by authoritative finalization. No app-private path is
/// accepted in this value.
@immutable
class CampusMediaRef {
  const CampusMediaRef._({
    required this.id,
    required this.kind,
    required this.name,
    required this.mime,
    required this.bytes,
    this.revision,
    this.width,
    this.height,
    this.durationMs,
  });

  final String id, name, mime;
  final AttachmentKind kind;
  final int bytes;
  final String? revision;
  final int? width, height, durationMs;

  factory CampusMediaRef.fromJson(Object? value) {
    final json = requireCampusMap(value, 'media');
    final id = requireCampusResourceId(json['id'], 'media id');
    final name = json['name'], mime = json['mime'], bytes = json['bytes'];
    final rawKind = json['kind'];
    if (name is! String ||
        mime is! String ||
        bytes is! int ||
        rawKind is! String) {
      throw const FormatException('Invalid server media metadata');
    }
    final kind = AttachmentKind.values
        .where((v) => v.name == rawKind)
        .firstOrNull;
    if (kind == null) throw const FormatException('Invalid server media kind');
    _validateMetadata(kind, name, mime, bytes);
    int? optionalInt(String key, int maximum) {
      final v = json[key];
      if (v == null) return null;
      if (v is! int || v <= 0 || v > maximum) {
        throw FormatException('Invalid media $key');
      }
      return v;
    }

    final rawRevision = json['revision'];
    final revision = rawRevision == null
        ? null
        : requireCampusResourceId(rawRevision.toString(), 'media revision');
    return CampusMediaRef._(
      id: id,
      kind: kind,
      name: name,
      mime: mime,
      bytes: bytes,
      revision: revision,
      width: optionalInt('width', 32768),
      height: optionalInt('height', 32768),
      durationMs: optionalInt('durationMs', 24 * 60 * 60 * 1000),
    );
  }
}

String _forumMime(AttachmentKind kind, String path) {
  final ext = path.split('.').last.toLowerCase();
  if (kind == AttachmentKind.photo) {
    return switch (ext) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      _ => throw const FormatException('Unsupported selected photo format'),
    };
  }
  if (kind == AttachmentKind.video) {
    return switch (ext) {
      'mp4' => 'video/mp4',
      'mov' => 'video/quicktime',
      'webm' => 'video/webm',
      '3gp' => 'video/3gpp',
      'mkv' => 'video/x-matroska',
      _ => throw const FormatException('Unsupported selected video format'),
    };
  }
  return 'application/octet-stream';
}

/// A single explicitly selected, native app-owned staging file. The path is
/// never serialized. Uploads are streamed and length-checked on every retry;
/// legacy queued records must never be implicitly turned into candidates.
class CampusUploadCandidate {
  CampusUploadCandidate._(
    this._file,
    this.kind,
    this.name,
    this.mime,
    this.bytes,
    this._discard,
  );

  final File _file;
  final AttachmentKind kind;
  final String name, mime;
  final int bytes;
  final Future<void> Function() _discard;
  bool _discarded = false, _discardComplete = false;

  /// Local preview only. Not a server resource, not valid JSON in a request.
  String get previewPath => _file.path;

  Map<String, Object?> get metadata => {
    'kind': kind.name,
    'name': name,
    'mime': mime,
    'bytes': bytes,
  };

  static Future<CampusUploadCandidate> fromForum({
    required String path,
    required AttachmentKind kind,
    String? name,
    String? mime,
    int? bytes,
    required Future<void> Function() discard,
  }) async {
    final suffix = switch (kind) {
      AttachmentKind.photo => r'photo[-0-9]+[.](jpg|jpeg|png|gif|webp)',
      AttachmentKind.video => r'video[-0-9]+[.](mp4|mov|webm|3gp|mkv)',
      AttachmentKind.file => r'file[-0-9]+[.]bin',
    };
    if (!_validAbsolutePath(path) ||
        !RegExp('/forum_media/$suffix\$').hasMatch(path)) {
      throw const FormatException('Invalid selected forum attachment');
    }
    return _open(
      path,
      kind,
      name ?? path.split('/').last,
      mime ?? _forumMime(kind, path),
      bytes,
      discard,
    );
  }

  static Future<CampusUploadCandidate> fromPrivate({
    required String account,
    required PrivateAttachment selected,
    required PrivateAttachmentStorage storage,
  }) async {
    final path = await storage.path(account, selected.id);
    if (path == null ||
        !_validAbsolutePath(path) ||
        !path.contains('/direct_attachments/') ||
        !path.endsWith('/${selected.id}')) {
      throw const FormatException('Invalid selected private attachment');
    }
    return _open(
      path,
      selected.kind,
      selected.name,
      selected.mime,
      selected.bytes,
      () => storage.discard(account, selected.id),
    );
  }

  static bool _validAbsolutePath(String path) =>
      path.startsWith('/') &&
      !path.split('/').contains('..') &&
      !path.contains(String.fromCharCode(0));

  static Future<CampusUploadCandidate> _open(
    String path,
    AttachmentKind kind,
    String name,
    String mime,
    int? bytes,
    Future<void> Function() discard,
  ) async {
    final resolved = await File(path).resolveSymbolicLinks();
    if (Platform.isAndroid &&
        !RegExp(
          r'^/data/(?:user(?:_de)?/[0-9]+/|data/)campus[.]rdfz[.]forum/(?:files/forum_media/|no_backup/direct_attachments/)',
        ).hasMatch(resolved)) {
      throw const FormatException('Attachment is outside app-private storage');
    }
    final file = File(resolved);
    final actual = await file.length();
    if (bytes != null && bytes != actual) {
      throw const FormatException('Selected file length changed');
    }
    _validateMetadata(kind, name, mime, actual);
    return CampusUploadCandidate._(file, kind, name, mime, actual, discard);
  }

  Stream<List<int>> openRead() async* {
    if (_discarded || await _file.length() != bytes) {
      throw const FileSystemException('Selected attachment is no longer valid');
    }
    var read = 0;
    await for (final data in _file.openRead()) {
      if (_discarded) throw const FileSystemException('Attachment discarded');
      read += data.length;
      if (read > bytes)
        throw const FileSystemException('Attachment length changed');
      yield data;
    }
    if (read != bytes)
      throw const FileSystemException('Attachment length changed');
  }

  Future<void> discard() async {
    if (_discardComplete) return;
    _discarded = true;
    await _discard();
    _discardComplete = true;
  }
}

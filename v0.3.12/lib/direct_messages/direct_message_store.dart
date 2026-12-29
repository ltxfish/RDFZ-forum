import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/media/attachment_import.dart';

/// Local-only private records. No transport, recipient inbox, read receipt,
/// real contact lookup, or account authentication is implied by these types.
abstract interface class DirectMessageStorage {
  Future<String?> read(String account);
  Future<void> write(String account, String json);
}

class NativeDirectMessageStorage implements DirectMessageStorage {
  const NativeDirectMessageStorage({
    MethodChannel channel = const MethodChannel('campus.direct_messages'),
  }) : _channel = channel;
  final MethodChannel _channel;

  @override
  Future<String?> read(String account) =>
      _channel.invokeMethod<String>('read', {'account': account});
  @override
  Future<void> write(String account, String json) =>
      _channel.invokeMethod<void>('write', {'account': account, 'json': json});
}

/// Peer IDs are authorized by the local demo's explicit directory. A new
/// backend must instead return authorized opaque peers from its own ACL.
@immutable
class DirectPeer {
  const DirectPeer(this.id, this.name);
  final String id, name;
}

enum DirectContact {
  none,
  localRequest, // NOT transmitted, NOT accepted by the other person.
  declinedLocally,
  blockedLocally,
}

enum DirectMessageState { localPending, cancelledLocally }

enum DirectReportReason { harassment, bullying, privacy, inappropriate, other }

extension DirectReportLabel on DirectReportReason {
  String get label => switch (this) {
    DirectReportReason.harassment => '骚扰或不受欢迎的联系',
    DirectReportReason.bullying => '欺凌或威胁',
    DirectReportReason.privacy => '隐私风险',
    DirectReportReason.inappropriate => '不适当内容',
    DirectReportReason.other => '其他安全问题',
  };
}

@immutable
class DirectLocalMessage {
  const DirectLocalMessage({
    required this.id,
    required this.text,
    required this.at,
    required this.state,
    this.attachment,
  });
  final String id, text;
  final int at;
  final DirectMessageState state;
  final PrivateAttachment? attachment;
  DirectLocalMessage cancelled() => DirectLocalMessage(
    id: id,
    text: text,
    at: at,
    state: DirectMessageState.cancelledLocally,
    attachment: attachment,
  );
  Map<String, Object> toJson() => {
    'id': id,
    'text': text,
    'at': at,
    'state': state.name,
    if (attachment != null) 'attachment': attachment!.toJson(),
  };
  factory DirectLocalMessage.fromJson(Map<String, dynamic> raw) {
    final id = raw['id'], text = raw['text'], at = raw['at'];
    final attachment = raw['attachment'] == null
        ? null
        : PrivateAttachment.fromJson(raw['attachment'] as Map);
    if (id is! String ||
        id.isEmpty ||
        id.length > 80 ||
        text is! String ||
        (text.trim().isEmpty && attachment == null) ||
        text.runes.length > DirectMessageStore.maxText ||
        DirectMessageStore.containsContactDetails(text) ||
        at is! int ||
        at < 0) {
      throw const FormatException('invalid local message');
    }
    return DirectLocalMessage(
      id: id,
      text: text,
      at: at,
      state: DirectMessageState.values.byName(raw['state'] as String),
      attachment: attachment,
    );
  }
}

@immutable
class DirectLocalReport {
  const DirectLocalReport({required this.reason, required this.at});
  final DirectReportReason reason;
  final int at;
  Map<String, Object> toJson() => {'reason': reason.name, 'at': at};
  factory DirectLocalReport.fromJson(Map<String, dynamic> raw) {
    final at = raw['at'];
    if (at is! int || at < 0) throw const FormatException('invalid report');
    return DirectLocalReport(
      reason: DirectReportReason.values.byName(raw['reason'] as String),
      at: at,
    );
  }
}

@immutable
class DirectThread {
  DirectThread({
    required this.peerId,
    this.contact = DirectContact.none,
    this.draft = '',
    this.draftAttachment,
    Iterable<DirectLocalMessage> messages = const [],
    Iterable<DirectLocalReport> reports = const [],
    this.changedAt = 0,
  }) : messages = List.unmodifiable(messages),
       reports = List.unmodifiable(reports);

  final String peerId, draft;
  final PrivateAttachment? draftAttachment;
  final DirectContact contact;
  final List<DirectLocalMessage> messages;
  final List<DirectLocalReport> reports;
  final int changedAt;
  bool get containsRecord =>
      contact != DirectContact.none ||
      draft.isNotEmpty ||
      draftAttachment != null ||
      messages.isNotEmpty ||
      reports.isNotEmpty;

  DirectThread copyWith({
    DirectContact? contact,
    String? draft,
    PrivateAttachment? draftAttachment,
    bool clearDraftAttachment = false,
    Iterable<DirectLocalMessage>? messages,
    Iterable<DirectLocalReport>? reports,
    int? changedAt,
  }) => DirectThread(
    peerId: peerId,
    contact: contact ?? this.contact,
    draft: draft ?? this.draft,
    draftAttachment: clearDraftAttachment
        ? null
        : draftAttachment ?? this.draftAttachment,
    messages: messages ?? this.messages,
    reports: reports ?? this.reports,
    changedAt: changedAt ?? this.changedAt,
  );

  Map<String, Object> toJson() => {
    'peer': peerId,
    'contact': contact.name,
    'draft': draft,
    if (draftAttachment != null) 'draftAttachment': draftAttachment!.toJson(),
    'messages': [for (final p in messages) p.toJson()],
    'reports': [for (final p in reports) p.toJson()],
    'at': changedAt,
  };

  factory DirectThread.fromJson(Map<String, dynamic> raw) {
    final peer = raw['peer'], draft = raw['draft'], at = raw['at'];
    if (peer is! String ||
        draft is! String ||
        draft.runes.length > DirectMessageStore.maxText ||
        DirectMessageStore.containsContactDetails(draft) ||
        at is! int ||
        at < 0 ||
        raw['messages'] is! List ||
        raw['reports'] is! List ||
        (raw['messages'] as List).length > DirectMessageStore.maxMessages ||
        (raw['reports'] as List).length > DirectMessageStore.maxReports) {
      throw const FormatException('invalid local thread');
    }
    final messages = [
      for (final item in raw['messages'] as List)
        DirectLocalMessage.fromJson(Map<String, dynamic>.from(item as Map)),
    ];
    if (messages.map((m) => m.id).toSet().length != messages.length) {
      throw const FormatException('duplicate message');
    }
    final contact = DirectContact.values.byName(raw['contact'] as String);
    // A declined/blocked thread cannot carry transmittable/pending records.
    if (contact != DirectContact.localRequest &&
        messages.any((m) => m.state == DirectMessageState.localPending)) {
      throw const FormatException('contact decision inconsistent');
    }
    return DirectThread(
      peerId: peer,
      contact: contact,
      draft: draft,
      draftAttachment: raw['draftAttachment'] == null
          ? null
          : PrivateAttachment.fromJson(raw['draftAttachment'] as Map),
      messages: messages,
      reports: [
        for (final r in raw['reports'] as List)
          DirectLocalReport.fromJson(Map<String, dynamic>.from(r as Map)),
      ],
      changedAt: at,
    );
  }
}

@immutable
class DirectResult {
  const DirectResult.success({this.warning})
    : error = null,
      commitUncertain = false,
      unconfirmedMessageId = null;
  const DirectResult.failure(
    this.error, {
    this.commitUncertain = false,
    this.unconfirmedMessageId,
  }) : warning = null;
  final String? error, warning;
  // Only the native explicit uncertain error may set these fields. A later
  // account-scoped read, not the returned error, can verify the message ID.
  final bool commitUncertain;
  final String? unconfirmedMessageId;
  bool get ok => error == null;
}

/// Single-writer, immutable committed snapshots. A failed write never
/// presents a queued record as durable or discards the prior saved draft.
/// No private content is serialized into ForumStore/feed/review records.
class DirectMessageStore extends ChangeNotifier {
  DirectMessageStore({
    required this.account,
    required Iterable<DirectPeer> peers,
    this.storage = const NativeDirectMessageStorage(),
    PrivateAttachmentStorage? attachments,
    required bool Function() allowsContact,
    Listenable? restrictionChanges,
    DateTime Function()? clock,
  }) : _peers = {
         for (final p in peers)
           if (isOpaqueAccount(p.id) && p.id != account) p.id: p,
       },
       attachmentStorage =
           attachments ??
           (storage is NativeDirectMessageStorage
               ? const PrivateAttachmentStorage()
               : null),
       _allowsContact = allowsContact,
       _restrictionChanges = restrictionChanges,
       _clock = clock ?? DateTime.now {
    if (!isOpaqueAccount(account)) {
      throw ArgumentError('Opaque account identifier required');
    }
    _restrictionChanges?.addListener(_externalChanged);
  }

  static const maxText = 1000;
  static const maxMessages = 60;
  static const maxReports = 20;
  static const maxBytes = 256 * 1024;

  final String account;
  final DirectMessageStorage storage;
  final PrivateAttachmentStorage? attachmentStorage;
  static const maxAttachmentBytes = 256 * 1024 * 1024;
  final Map<String, DirectPeer> _peers;
  final bool Function() _allowsContact;
  final Listenable? _restrictionChanges;
  final DateTime Function() _clock;
  Map<String, DirectThread> _threads = {};
  Future<void> _tail = Future.value();
  Future<void>? _loading;
  int _nonce = 0;
  bool _disposed = false, _sessionValid = true;
  bool loaded = false;
  String? loadError;
  bool _storageOutcomeUncertain = false;
  bool get storageOutcomeUncertain => _storageOutcomeUncertain;
  static const storageUncertainNotice = '本机保存结果无法确认，请重新读取；消息未发送。';
  String? attachmentCleanupWarning;

  // Do not use a phone number, verification code or display name as an
  // account identifier. Actual account authentication must be server-side.
  static bool isOpaqueAccount(String id) =>
      RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_.:-]{0,79}$').hasMatch(id) &&
      !RegExp(r'^\d+$').hasMatch(id);

  // The demo never asks for real contact details. Reject common explicit
  // phone-number patterns before local persistence, not "scan" server data.
  static bool containsContactDetails(String text) =>
      RegExp(
        r'(^|[^0-9])(?:\+?86[ -]?)?1[3-9](?:[ -]?[0-9]){9}([^-0-9]|$)',
      ).hasMatch(text) ||
      RegExp(
        r'(?:手机号|电话|联系方式|微信号|QQ号|验证码)\s*[：:]?\s*[0-9]{4,}',
        caseSensitive: false,
      ).hasMatch(text);

  bool get canContact {
    if (_disposed || !_sessionValid || !loaded || loadError != null)
      return false;
    try {
      return _allowsContact();
    } catch (_) {
      return false;
    }
  }

  List<DirectPeer> get peers => List.unmodifiable(_peers.values);
  DirectPeer? peer(String id) => _peers[id];
  DirectThread? thread(String id) {
    if (!_peers.containsKey(id) ||
        _disposed ||
        !_sessionValid ||
        !loaded ||
        loadError != null) {
      return null;
    }
    return _threads[id] ?? DirectThread(peerId: id);
  }

  List<DirectThread> get records {
    if (_disposed || !_sessionValid || !loaded || loadError != null)
      return const [];
    return _threads.values.where((t) => t.containsRecord).toList()
      ..sort((a, b) => b.changedAt.compareTo(a.changedAt));
  }

  void _externalChanged() {
    if (!_disposed) notifyListeners();
  }

  Future<void> ensureLoaded({bool retry = false}) {
    if (_disposed || !_sessionValid || loaded && loadError == null)
      return Future.value();
    if (_loading != null) return _loading!;
    if (loaded && loadError != null && !retry) return Future.value();
    return _loading = _load().whenComplete(() => _loading = null);
  }

  Iterable<PrivateAttachment> _attachments(
    Map<String, DirectThread> records,
  ) sync* {
    for (final t in records.values) {
      if (t.draftAttachment != null) yield t.draftAttachment!;
      for (final m in t.messages) {
        if (m.attachment != null) yield m.attachment!;
      }
    }
  }

  Set<String> _attachmentIds(Map<String, DirectThread> records) =>
      _attachments(records).map((a) => a.id).toSet();

  bool hasAttachment(PrivateAttachment attachment) =>
      !_disposed &&
      _sessionValid &&
      loaded &&
      loadError == null &&
      _attachmentIds(_threads).contains(attachment.id);

  /// A retained local attachment is not the same capability as opening or
  /// exporting it from a particular saved message. Cancellation retains the
  /// owner's local history by design, but closes that exact pending-message
  /// viewer/export capability. Send restrictions alone do not revoke reads.
  bool canOpenSavedAttachment({
    required String peerId,
    required String messageId,
    required String attachmentId,
  }) =>
      thread(peerId)?.messages.any(
        (m) =>
            m.id == messageId &&
            m.state == DirectMessageState.localPending &&
            m.attachment?.id == attachmentId,
      ) ==
      true;

  Future<String?> resolveAttachment(PrivateAttachment attachment) async {
    final files = attachmentStorage;
    if (files == null ||
        _disposed ||
        !_sessionValid ||
        !loaded ||
        loadError != null ||
        !_attachmentIds(_threads).contains(attachment.id))
      return null;
    final path = await files.path(account, attachment.id);
    if (_disposed ||
        !_sessionValid ||
        !_attachmentIds(_threads).contains(attachment.id))
      return null;
    if (path != null &&
        (!path.startsWith('/') ||
            path.split('/').contains('..') ||
            !path.endsWith('/${attachment.id}') ||
            !path.contains('/direct_attachments/')))
      return null;
    return path;
  }

  Future<String?> _pruneAttachments(Map<String, DirectThread> records) async {
    final files = attachmentStorage;
    if (files == null) return null;
    try {
      await files.prune(account, _attachmentIds(records));
      attachmentCleanupWarning = null;
      return null;
    } catch (_) {
      return attachmentCleanupWarning = '部分本机附件未能清理，请重新打开私聊后重试。';
    }
  }

  /// The system picker grants only this explicitly selected file. Commit the
  /// private draft durably before it appears in this conversation; a newly
  /// trusted restriction or changed account discards the copied candidate.
  Future<DirectResult?> pickAttachment(
    String peerId,
    AttachmentKind kind,
    AttachmentImportController progress,
  ) async {
    final files = attachmentStorage;
    final t = thread(peerId);
    if (files == null ||
        !canContact ||
        t == null ||
        t.draftAttachment != null ||
        t.contact == DirectContact.blockedLocally ||
        t.contact == DirectContact.declinedLocally) {
      return const DirectResult.failure('当前不能添加附件');
    }
    PrivateAttachment? file;
    try {
      file = await files.pick(account, kind, progress);
    } catch (e) {
      return DirectResult.failure(
        e is PlatformException ? e.message ?? '读取附件失败，请重试' : '读取附件失败，请重试',
      );
    }
    if (file == null) return null; // user cancelled: not a success receipt.
    final selected = file;
    final result = await _commit(peerId, (current, now) {
      if (current.draftAttachment != null ||
          current.contact == DirectContact.blockedLocally ||
          current.contact == DirectContact.declinedLocally) {
        throw const _DirectRejected('当前不能添加附件');
      }
      final bytes = _attachments(
        _threads,
      ).fold<int>(0, (sum, a) => sum + a.bytes);
      if (bytes + selected.bytes > maxAttachmentBytes) {
        throw const _DirectRejected('本机私聊附件空间已满，请先清理');
      }
      return current.copyWith(draftAttachment: selected, changedAt: now);
    }, requiresContact: true);
    if (!result.ok && !result.commitUncertain && loadError == null) {
      try {
        await files.discard(account, selected.id);
      } catch (_) {}
    }
    // If recovery of the JSON write failed, keep the bytes until a valid
    // snapshot is loaded; never delete a file that the durable record may reference.
    return result;
  }

  Future<DirectResult> removeDraftAttachment(String peerId) => _commit(
    peerId,
    (t, now) => t.draftAttachment == null
        ? t
        : t.copyWith(clearDraftAttachment: true, changedAt: now),
  );

  Future<void> _load() async {
    try {
      final raw = await storage.read(account);
      if (_disposed || !_sessionValid) return;
      if (raw == null || raw.isEmpty) {
        _threads = {};
      } else {
        if (utf8.encode(raw).length > maxBytes) {
          throw const FormatException('oversize local record');
        }
        final map = jsonDecode(raw);
        if (map is! Map ||
            map['schema'] != 1 ||
            map['account'] != account ||
            map['threads'] is! List ||
            (map['threads'] as List).length > _peers.length) {
          throw const FormatException(
            'invalid or cross-account private record',
          );
        }
        final items = <String, DirectThread>{};
        for (final x in map['threads'] as List) {
          final t = DirectThread.fromJson(Map<String, dynamic>.from(x as Map));
          if (!_peers.containsKey(t.peerId) || items.containsKey(t.peerId)) {
            throw const FormatException('unknown local peer');
          }
          items[t.peerId] = t;
        }
        final attachments = _attachments(items).toList();
        if (attachments.map((a) => a.id).toSet().length != attachments.length ||
            attachments.fold<int>(0, (sum, a) => sum + a.bytes) >
                maxAttachmentBytes) {
          throw const FormatException('invalid private attachment references');
        }
        _threads = items;
      }
      loadError = null;
      _storageOutcomeUncertain = false;
      // Prune only after successfully decoding the authoritative local snapshot.
      await _pruneAttachments(_threads);
    } catch (_) {
      if (!_disposed) {
        _threads = {};
        loadError = '本机私聊记录读取失败，未覆盖原数据。';
      }
    } finally {
      if (!_disposed) {
        loaded = true;
        notifyListeners();
      }
    }
  }

  String? _validateText(String text, {bool nonEmpty = false}) {
    if (nonEmpty && text.trim().isEmpty) return '请输入内容';
    if (text.runes.length > maxText) return '最多 1000 字';
    if (containsContactDetails(text)) return '请勿记录真实手机号或验证码';
    return null;
  }

  /// Applies a mutation against the latest committed thread, not a stale UI
  /// snapshot. Contact restrictions are checked at operation time.
  Future<DirectResult> _commit(
    String peerId,
    DirectThread Function(DirectThread current, int now) change, {
    bool requiresContact = false,
  }) {
    if (!_peers.containsKey(peerId)) {
      return Future.value(const DirectResult.failure('该账号不在本机联系人目录中'));
    }
    final task = _tail.then((_) async {
      await ensureLoaded();
      if (_disposed || !_sessionValid || loadError != null || !loaded) {
        return const DirectResult.failure('本机记录不可用，请先重试读取');
      }
      if (requiresContact && !canContact) {
        return const DirectResult.failure('当前私聊功能受限，已有记录不会删除');
      }
      final current = _threads[peerId] ?? DirectThread(peerId: peerId);
      final DirectThread next;
      try {
        next = change(current, _clock().millisecondsSinceEpoch);
      } on _DirectRejected catch (e) {
        return DirectResult.failure(e.message);
      }
      if (identical(next, current)) return const DirectResult.success();
      final snapshot = Map<String, DirectThread>.of(_threads);
      if (next.containsRecord) {
        snapshot[peerId] = next;
      } else {
        snapshot.remove(peerId);
      }
      String encode(Map<String, DirectThread> records) => jsonEncode({
        'schema': 1,
        'account': account,
        'threads': [for (final t in records.values) t.toJson()],
      });
      final raw = encode(snapshot);
      if (utf8.encode(raw).length > maxBytes) {
        return const DirectResult.failure('本机记录空间已满，请清理不需要的记录');
      }
      try {
        await storage.write(account, raw);
      } catch (error) {
        if (error is PlatformException &&
            error.code == 'private-storage-uncertain') {
          // Do not continue from an in-memory snapshot that may be older
          // than the durable native record. Keep possibly committed files.
          if (!_disposed && _sessionValid) {
            _storageOutcomeUncertain = true;
            loadError = storageUncertainNotice;
            notifyListeners();
          }
          final newId =
              next.messages.length > current.messages.length &&
                  !current.messages.any(
                    (message) => message.id == next.messages.last.id,
                  )
              ? next.messages.last.id
              : null;
          return DirectResult.failure(
            storageUncertainNotice,
            commitUncertain: true,
            unconfirmedMessageId: newId,
          );
        }
        return const DirectResult.failure('本机保存失败，原记录及草稿未被覆盖');
      }
      // Trusted restrictions can change while the native atomic write is in
      // flight. A denied local action must not report success or consume the
      // old draft. Even a failed recovery is never an external delivery.
      if (requiresContact && !canContact && !_disposed) {
        try {
          await storage.write(account, encode(_threads));
        } catch (_) {
          loadError = '限制已更新，本机记录恢复失败；消息未发送，请重试读取。';
          notifyListeners();
          return const DirectResult.failure('当前私聊受限，本机记录恢复失败；消息未发送');
        }
        return const DirectResult.failure('当前私聊受限，原本机草稿未被覆盖');
      }
      final removedFiles = _attachmentIds(
        _threads,
      ).difference(_attachmentIds(snapshot));
      if (!_disposed && _sessionValid) {
        _threads = snapshot;
        notifyListeners();
      }
      String? warning;
      final files = attachmentStorage;
      if (files != null && removedFiles.isNotEmpty) {
        for (final id in removedFiles) {
          try {
            await files.discard(account, id);
          } catch (_) {
            warning = attachmentCleanupWarning = '记录已保存，但部分附件清理失败，请重新打开私聊后重试。';
          }
        }
      }
      return DirectResult.success(warning: warning);
    });
    _tail = task.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return task;
  }

  Future<void> flush() => _tail;

  Future<DirectResult> saveDraft(String peerId, String text) {
    final error = _validateText(text);
    if (error != null) return Future.value(DirectResult.failure(error));
    // Local draft retention is not contact or a send operation. A restriction
    // that arrives while typing must not lose an already entered valid draft.
    return _commit(peerId, (t, now) {
      if (t.draft == text) return t;
      return t.copyWith(draft: text, changedAt: now);
    });
  }

  Future<DirectResult> requestContact(String peerId) =>
      _commit(peerId, (t, now) {
        if (t.contact == DirectContact.localRequest) return t;
        if (t.contact != DirectContact.none) {
          throw const _DirectRejected('请先恢复联系设置');
        }
        return t.copyWith(contact: DirectContact.localRequest, changedAt: now);
      }, requiresContact: true);

  Future<DirectResult> queueLocal(String peerId, String text) {
    final value = text.trim(), error = _validateText(text);
    if (error != null) return Future.value(DirectResult.failure(error));
    return _commit(peerId, (t, now) {
      if (t.contact != DirectContact.localRequest) {
        throw const _DirectRejected('请先记录本机联系请求');
      }
      if (value.isEmpty && t.draftAttachment == null) {
        throw const _DirectRejected('请输入内容或选择附件');
      }
      if (t.messages.length >= maxMessages) {
        throw const _DirectRejected('该会话的本机记录已满，请先清理');
      }
      String id;
      do {
        id = 'local_${now}_${++_nonce}';
      } while (t.messages.any((m) => m.id == id));
      final message = DirectLocalMessage(
        id: id,
        text: value,
        at: now,
        state: DirectMessageState.localPending,
        attachment: t.draftAttachment,
      );
      return t.copyWith(
        messages: [...t.messages, message],
        draft: '',
        clearDraftAttachment: true,
        changedAt: now,
      );
    }, requiresContact: true);
  }

  Future<DirectResult> cancelLocal(String peerId, String id) => _commit(
    peerId,
    (t, now) {
      if (!t.messages.any(
        (m) => m.id == id && m.state == DirectMessageState.localPending,
      ))
        return t;
      return t.copyWith(
        messages: [for (final m in t.messages) m.id == id ? m.cancelled() : m],
        changedAt: now,
      );
    },
  );

  Future<DirectResult> stopContact(String peerId, {required bool block}) =>
      _commit(peerId, (t, now) {
        final mode = block
            ? DirectContact.blockedLocally
            : DirectContact.declinedLocally;
        if (t.contact == mode || t.contact == DirectContact.blockedLocally)
          return t;
        // Unblocking cannot silently revive an earlier queued request.
        return t.copyWith(
          contact: mode,
          messages: [
            for (final m in t.messages)
              if (m.state == DirectMessageState.localPending)
                m.cancelled()
              else
                m,
          ],
          changedAt: now,
        );
      });

  Future<DirectResult> allowAgain(String peerId) => _commit(peerId, (t, now) {
    if (t.contact != DirectContact.blockedLocally &&
        t.contact != DirectContact.declinedLocally)
      return t;
    return t.copyWith(contact: DirectContact.none, changedAt: now);
  });

  Future<DirectResult> recordReport(String peerId, DirectReportReason reason) =>
      _commit(peerId, (t, now) {
        if (t.reports.length >= maxReports) {
          throw const _DirectRejected('本机安全记录已满');
        }
        return t.copyWith(
          reports: [
            ...t.reports,
            DirectLocalReport(reason: reason, at: now),
          ],
          changedAt: now,
        );
      });

  /// Local deletion never clears the user's block or local safety record.
  Future<DirectResult> clearLocalHistory(String peerId) => _commit(
    peerId,
    (t, now) => t.copyWith(
      messages: [],
      draft: '',
      clearDraftAttachment: true,
      changedAt: now,
    ),
  );

  /// Deliberate account-scoped local deletion, even if an earlier read is
  /// corrupt. Native write is atomic; this is not a server-side deletion,
  /// revocation of a server block or guaranteed physical secure erase.
  Future<DirectResult> clearAllLocal() {
    final task = _tail.then((_) async {
      if (_disposed || !_sessionValid)
        return const DirectResult.failure('本机记录不可用');
      await ensureLoaded();
      if (_disposed || !_sessionValid)
        return const DirectResult.failure('本机记录不可用');
      try {
        await storage.write(
          account,
          jsonEncode({'schema': 1, 'account': account, 'threads': []}),
        );
      } catch (_) {
        return const DirectResult.failure('清除失败，原本机记录未被覆盖');
      }
      if (!_disposed) {
        _threads = {};
        loaded = true;
        loadError = null;
        notifyListeners();
      }
      final warning = await _pruneAttachments({});
      return DirectResult.success(warning: warning);
    });
    _tail = task.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return task;
  }

  /// A route bound to another ForumStore/account cannot expose this snapshot.
  /// Keep the old committed snapshot solely for an already started atomic
  /// write's rollback; getter guards immediately deny every old read/write.
  void invalidateSession() {
    if (!_sessionValid) return;
    _sessionValid = false;
    scheduleMicrotask(() {
      if (!_disposed) notifyListeners();
    });
    // Any already-started atomic write may need the prior committed snapshot
    // for its rollback. Once the queue settles, discard even that memory.
    unawaited(
      _tail.then((_) {
        if (!_sessionValid) _threads = {};
      }),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _restrictionChanges?.removeListener(_externalChanged);
    _threads = {};
    super.dispose();
  }
}

class _DirectRejected implements Exception {
  const _DirectRejected(this.message);
  final String message;
}

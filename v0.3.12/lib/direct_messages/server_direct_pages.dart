import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/backend/campus_media_repository.dart';
import 'package:tweaxy/direct_messages/direct_compose_input.dart';
import 'package:tweaxy/direct_messages/server_direct_repository.dart';
import 'package:tweaxy/media/attachment_feedback.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/media/media_contact.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';

String _safeFailure(Object error) =>
    error is CampusApiFailure ? error.message : '服务暂不可用，请重试。';

String _contactLabel(ServerContactState state) => switch (state) {
  ServerContactState.none => '尚未建立联系',
  ServerContactState.requestSent => '等待对方确认',
  ServerContactState.requestReceived => '收到联系请求',
  ServerContactState.accepted => '',
  ServerContactState.declined => '联系请求已拒绝',
  ServerContactState.blocked => '已屏蔽',
};

/// The real production route. An absent endpoint or unverified account is
/// not permission to populate conversations from the local development demo.
class ServerDirectMessagesPage extends StatefulWidget {
  const ServerDirectMessagesPage({
    super.key,
    required this.controller,
    this.peerId,
  });
  final CampusSessionController? controller;
  final String? peerId;
  @override
  State<ServerDirectMessagesPage> createState() =>
      _ServerDirectMessagesPageState();
}

class _ServerDirectMessagesPageState extends State<ServerDirectMessagesPage> {
  CampusCancellation? _pending;
  CampusSessionController? get _controller => widget.controller;
  late final int? _epoch = _controller?.epoch;
  late final String? _owner = _controller?.session?.memberId;
  List<ServerConversation> _items = [];
  String? _cursor, _error;
  bool _loading = false;
  String? _contactMutation;
  bool get _authorized =>
      _controller?.backend.configured == true &&
      _owner != null &&
      _controller?.session?.memberId == _owner &&
      _controller?.isCurrent(_epoch!) == true;
  ServerDirectRepository get _repo => ServerDirectRepository(_controller!);

  @override
  void initState() {
    super.initState();
    _controller?.addListener(_scopeChanged);
    if (_authorized) unawaited(_load());
  }

  void _scopeChanged() {
    if (_authorized || !mounted) return;
    _pending?.cancel();
    setState(() {
      _items = [];
      _cursor = null;
      _error = null;
      _loading = false;
    });
  }

  Future<void> _load({bool more = false}) async {
    if (!_authorized || _loading) return;
    final signal = _pending = CampusCancellation();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _repo.conversations(
        peerId: widget.peerId,
        cursor: more ? _cursor : null,
        cancellation: signal,
      );
      if (!mounted || !_authorized || signal.isCancelled) return;
      setState(() {
        final byId = <String, ServerConversation>{
          if (more)
            for (final c in _items) c.id: c,
          for (final c in page.items) c.id: c,
        };
        _items = byId.values.toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        _cursor = page.nextCursor;
      });
    } catch (error) {
      if (!mounted || !_authorized || signal.isCancelled) return;
      setState(() {
        _error = _safeFailure(error);
        if (!more) _items = [];
      });
    } finally {
      if (mounted && identical(_pending, signal))
        setState(() {
          _loading = false;
          _pending = null;
        });
    }
  }

  Future<void> _request() async {
    final peer = widget.peerId;
    if (peer == null || !_authorized || _loading) return;
    final signal = _pending = CampusCancellation();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final conversation = await _repo.requestContact(
        peer,
        mutationId: _contactMutation ??= newCampusMutationId(),
        cancellation: signal,
      );
      if (!mounted || !_authorized || signal.isCancelled) return;
      setState(() {
        _items = [conversation];
        _contactMutation = null;
      });
    } catch (error) {
      if (mounted && _authorized && !signal.isCancelled)
        setState(() => _error = _safeFailure(error));
    } finally {
      if (mounted && identical(_pending, signal))
        setState(() {
          _loading = false;
          _pending = null;
        });
    }
  }

  Future<void> _thread(ServerConversation c) async {
    if (!_authorized) return;
    await Navigator.of(context).push<void>(
      ForumMaterialPageRoute<void>(
        builder: (_) =>
            ServerDirectThreadPage(controller: _controller!, initial: c),
      ),
    );
    if (mounted && _authorized) await _load();
  }

  @override
  void dispose() {
    _controller?.removeListener(_scopeChanged);
    _pending?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    if (!_authorized) {
      return Scaffold(
        backgroundColor: p.background,
        appBar: AppBar(title: const Text('私聊')),
        body: Center(
          child: Text(
            _controller?.backend.configured == true &&
                    _controller?.session == null
                ? '请登录后查看私聊'
                : '私聊服务暂不可用',
            style: TextStyle(color: p.secondaryText),
          ),
        ),
      );
    }
    if (widget.peerId != null && _items.length == 1) {
      return ServerDirectThreadPage(
        controller: _controller!,
        initial: _items.single,
      );
    }
    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        title: const Text('私聊'),
        backgroundColor: p.background,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: _loading && _items.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _error != null && _items.isEmpty
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    TextButton(
                      onPressed: () => _load(),
                      child: const Text('重试'),
                    ),
                  ],
                ),
              )
            : widget.peerId != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('尚未建立联系'),
                    TextButton(
                      onPressed: _loading ? null : _request,
                      child: const Text('发送联系请求'),
                    ),
                  ],
                ),
              )
            : RefreshIndicator(
                onRefresh: () => _load(),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(_error!, style: TextStyle(color: p.danger)),
                      ),
                    if (_items.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: Text('暂无会话')),
                      ),
                    for (final c in _items)
                      MediaContactRow(
                        label: c.peer.name,
                        labelIsIdentity: true,
                        subtitle: c.lastMessage?.text.trim().isNotEmpty == true
                            ? c.lastMessage!.text
                            : c.lastMessage?.media.isNotEmpty == true
                            ? c.lastMessage!.media.first.name
                            : _contactLabel(c.contact),
                        leading: CircleAvatar(
                          radius: 21,
                          backgroundColor: p.field,
                          foregroundColor: p.primaryText,
                          child: Text(
                            String.fromCharCode(c.peer.name.runes.first),
                          ),
                        ),
                        onTap: () => _thread(c),
                      ),
                    if (_cursor != null)
                      TextButton(
                        onPressed: _loading ? null : () => _load(more: true),
                        child: const Text('加载更多'),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

class ServerDirectThreadPage extends StatefulWidget {
  const ServerDirectThreadPage({
    super.key,
    required this.controller,
    required this.initial,
  });
  final CampusSessionController controller;
  final ServerConversation initial;
  @override
  State<ServerDirectThreadPage> createState() => _ServerDirectThreadPageState();
}

class _ServerDirectThreadPageState extends State<ServerDirectThreadPage> {
  final _text = TextEditingController(),
      _focus = FocusNode(),
      _scroll = ScrollController();
  final _import = AttachmentImportController();
  final _native = const PrivateAttachmentStorage();
  late final _stagingOwner = 'server_${newCampusMutationId()}';
  late final _epoch = widget.controller.epoch,
      _owner = widget.controller.session?.memberId;
  late final _repo = ServerDirectRepository(widget.controller);
  late final _media = CampusMediaRepository(widget.controller);
  late final _cache = CampusMediaCache(widget.controller);
  late ServerConversation _conversation = widget.initial;
  final _accessRevision = ValueNotifier(0);
  List<ServerDirectMessage> _messages = [];
  CampusCancellation? _read, _action, _send;
  CampusUploadCandidate? _candidate;
  CampusMediaRef? _uploaded;
  CampusTransferProgress? _progress;
  String? _cursor, _error, _mutation, _mutationText;
  Object? _mutationCandidate;
  SendOutcomeHandle? _outcome;
  SendFeedbackPhase _phase = SendFeedbackPhase.ready;
  bool _loading = false,
      _sending = false,
      _sendStarted = false,
      _closed = false,
      _allowPop = false;
  bool get _authorized =>
      !_closed &&
      _owner != null &&
      widget.controller.isCurrent(_epoch) &&
      widget.controller.session?.memberId == _owner &&
      widget.controller.backend.configured;
  bool _relationshipValid = true;
  bool get _canWrite =>
      _authorized &&
      _relationshipValid &&
      _conversation.canSend &&
      !_sending &&
      _action == null;
  bool get _hasDraft => _text.text.trim().isNotEmpty || _candidate != null;
  bool get _canSend => _canWrite && _hasDraft && !_import.busy;
  bool get _canRead => _authorized && !_closed;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_scopeChanged);
    unawaited(_load(refreshRelationship: true));
  }

  void _scopeChanged() {
    if (_authorized || !mounted || _closed) return;
    _closed = true;
    _read?.cancel();
    _action?.cancel();
    _send?.cancel();
    _outcome?.dismiss();
    unawaited(_import.abort());
    final candidate = _candidate;
    _candidate = null;
    _uploaded = null;
    _messages = [];
    _progress = null;
    _accessRevision.value++;
    if (candidate != null) unawaited(candidate.discard().catchError((_) {}));
    unawaited(_cache.close());
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focus.unfocus();
        _text.clear();
      }
    });
  }

  Future<void> _load({
    bool more = false,
    bool refreshRelationship = false,
  }) async {
    if (!_canRead || _loading) return;
    final signal = _read = CampusCancellation();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (refreshRelationship) {
        final page = await _repo.conversations(
          peerId: _conversation.peer.id,
          cancellation: signal,
        );
        if (!mounted || !_authorized || signal.isCancelled) return;
        final current = page.items
            .where((c) => c.id == _conversation.id)
            .firstOrNull;
        if (current == null) {
          setState(() {
            _relationshipValid = false;
            _messages = [];
            _error = '当前会话不可用。';
          });
          _send?.cancel();
          unawaited(_import.abort());
          _accessRevision.value++;
          return;
        }
        _relationshipValid = true;
        if (current.contact != _conversation.contact) {
          if (!current.canSend) {
            _send?.cancel();
            unawaited(_import.abort());
          }
          setState(() => _conversation = current);
          _accessRevision.value++;
        } else {
          _conversation = current;
        }
      }
      final result = await _repo.messages(
        _conversation.id,
        cursor: more ? _cursor : null,
        cancellation: signal,
      );
      if (!mounted || !_authorized || signal.isCancelled) return;
      setState(() {
        final byId = <String, ServerDirectMessage>{
          if (more)
            for (final m in _messages) m.id: m,
          for (final m in result.items) m.id: m,
        };
        _messages = byId.values.toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        _cursor = result.nextCursor;
      });
      _accessRevision.value++;
      if (!more) _toEnd();
    } catch (error) {
      if (!mounted || !_authorized || signal.isCancelled) return;
      setState(() {
        _error = _safeFailure(error);
        if (error is CampusApiFailure &&
            (error.kind == CampusFailureKind.forbidden ||
                error.kind == CampusFailureKind.unauthenticated)) {
          _relationshipValid = false;
          _messages = [];
        }
      });
      _accessRevision.value++;
    } finally {
      if (mounted && identical(_read, signal))
        setState(() {
          _loading = false;
          _read = null;
        });
    }
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients)
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  void _changed(String value) {
    setState(() {
      _phase = SendFeedbackPhase.ready;
      if (_mutationText != value.trim()) {
        _mutation = null;
        _mutationText = null;
      }
    });
  }

  Future<void> _choose() async {
    if (!_canWrite || _candidate != null || _import.busy) return;
    _focus.unfocus();
    final kind = await showModalBottomSheet<AttachmentKind>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: SceneMotion.sheet(context),
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in [
              (AttachmentKind.photo, '选择图片', Icons.image_outlined),
              (AttachmentKind.video, '选择视频', Icons.videocam_outlined),
              (AttachmentKind.file, '选择文件', Icons.attach_file_rounded),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: MediaContactRow(
                  label: item.$2,
                  leading: Icon(item.$3, size: 21),
                  onTap: () => Navigator.of(sheet).pop(item.$1),
                ),
              ),
          ],
        ),
      ),
    );
    if (kind == null || !mounted || !_canWrite) return;
    PrivateAttachment? picked;
    var adopted = false;
    try {
      picked = await _native.pick(_stagingOwner, kind, _import);
      if (picked == null) return;
      if (!mounted || !_canWrite) return;
      final candidate = await CampusUploadCandidate.fromPrivate(
        account: _stagingOwner,
        selected: picked,
        storage: _native,
      );
      if (!mounted || !_canWrite) return;
      setState(() {
        _candidate = candidate;
        _uploaded = null;
        _mutation = null;
        _error = null;
        _phase = SendFeedbackPhase.ready;
      });
      adopted = true;
    } catch (_) {
      if (mounted && _authorized) setState(() => _error = '无法读取附件，请重试。');
    } finally {
      if (!adopted && picked != null)
        unawaited(_native.discard(_stagingOwner, picked.id).catchError((_) {}));
    }
  }

  Future<void> _remove() async {
    if (!_authorized || _sending || _candidate == null) return;
    final candidate = _candidate!;
    setState(() {
      _candidate = null;
      _uploaded = null;
      _mutation = null;
      _error = null;
    });
    try {
      await candidate.discard();
    } catch (_) {
      /* Staging remains private; prune on disposal. */
    }
  }

  Future<void> _submit() async {
    if (!_canSend) return;
    final composing = _text.value.composing;
    if (composing.isValid && !composing.isCollapsed) return;
    final text = _text.text.trim(), candidate = _candidate;
    final conversation = _conversation.id;
    if (_mutation == null ||
        _mutationText != text ||
        !identical(_mutationCandidate, candidate)) {
      _mutation = newCampusMutationId();
      _mutationText = text;
      _mutationCandidate = candidate;
    }
    final mutation = _mutation!, signal = _send = CampusCancellation();
    _outcome?.dismiss();
    final outcome = _outcome = SendOutcomeHandle.begin(
      context,
      intent: SendOutcomeIntent.messageSend,
      message: '正在加载',
      semanticLabel: '正在向服务器发送消息',
    );
    setState(() {
      _sending = true;
      _sendStarted = false;
      _phase = SendFeedbackPhase.saving;
      _error = null;
    });
    try {
      CampusMediaRef? attachment = _uploaded;
      if (candidate != null && attachment == null) {
        attachment = await _media.upload(
          candidate,
          purpose: CampusUploadPurpose.directMessage,
          targetId: conversation,
          mutationId: '$mutation-media',
          cancellation: signal,
          onProgress: (p) {
            if (mounted &&
                _authorized &&
                identical(_send, signal) &&
                !signal.isCancelled)
              setState(() => _progress = p);
          },
        );
        if (!mounted || !_authorized) return;
        signal.check();
        _uploaded = attachment;
      }
      if (!mounted ||
          !_authorized ||
          _conversation.id != conversation ||
          !_relationshipValid ||
          !_conversation.canSend) {
        signal.cancel();
        signal.check();
      }
      signal.check();
      setState(() {
        _sendStarted = true;
        _progress = null;
      });
      final sent = await _repo.send(
        conversationId: conversation,
        text: text,
        media: [if (attachment != null) attachment],
        mutationId: mutation,
        cancellation: signal,
      );
      if (!mounted || !_authorized) return;
      // Authoritative accepted server message only; never synthesize a sent
      // bubble from local input or show a success merely after upload.
      setState(() {
        _messages = [
          for (final m in _messages)
            if (m.id != sent.id) m,
          sent,
        ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        _text.clear();
        _candidate = null;
        _uploaded = null;
        _mutation = null;
        _mutationText = null;
        _mutationCandidate = null;
        _error = null;
        _phase = SendFeedbackPhase.saved;
      });
      if (candidate != null) unawaited(candidate.discard().catchError((_) {}));
      outcome?.succeed('发送成功');
      _toEnd();
    } catch (error) {
      if (!mounted || !_authorized) {
        outcome?.dismiss();
        return;
      }
      final kind = error is CampusApiFailure ? error.kind : null;
      final uncertain =
          _sendStarted &&
          (kind == CampusFailureKind.timeout ||
              kind == CampusFailureKind.network ||
              kind == CampusFailureKind.cancelled ||
              kind == CampusFailureKind.invalidResponse);
      setState(() {
        _phase = SendFeedbackPhase.failed;
        _error = uncertain
            ? '发送状态待确认，可重试。'
            : kind == CampusFailureKind.rejected
            ? null
            : _safeFailure(error);
        if (!_sendStarted && kind == CampusFailureKind.cancelled) {
          _mutation = null;
          _uploaded = null;
        }
      });
      if (kind == CampusFailureKind.cancelled && !uncertain)
        outcome?.dismiss();
      else
        outcome?.fail('发送失败', semanticLabel: _error ?? '发送失败，草稿仍保留。');
    } finally {
      if (mounted && identical(_send, signal)) {
        setState(() {
          _sending = false;
          _send = null;
          _progress = null;
        });
      }
    }
  }

  Future<void> _relationship({bool? accept, bool? block}) async {
    if (!_authorized || _action != null || _sending) return;
    final signal = _action = CampusCancellation();
    setState(() => _error = null);
    try {
      if (accept != null) {
        final result = await _repo.respondContact(
          _conversation,
          accept: accept,
          mutationId: newCampusMutationId(),
          cancellation: signal,
        );
        if (mounted && _authorized) setState(() => _conversation = result);
      } else if (block != null) {
        await _repo.setBlock(
          _conversation.peer.id,
          blocked: block,
          mutationId: newCampusMutationId(),
          cancellation: signal,
        );
        if (mounted && _authorized) {
          setState(() => _relationshipValid = false);
          await _load(refreshRelationship: true);
        }
      }
    } catch (error) {
      if (mounted && _authorized) setState(() => _error = _safeFailure(error));
    } finally {
      if (mounted && identical(_action, signal)) setState(() => _action = null);
    }
  }

  Future<void> _report() async {
    if (!_authorized || _action != null || _sending) return;
    final reason = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: SceneMotion.sheet(context),
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in const [
              ('harassment', '骚扰'),
              ('bullying', '欺凌或威胁'),
              ('privacy', '隐私风险'),
              ('inappropriate', '不当内容'),
              ('other', '其他'),
            ])
              MediaContactRow(
                label: entry.$2,
                onTap: () => Navigator.of(sheet).pop(entry.$1),
              ),
          ],
        ),
      ),
    );
    if (reason == null || !mounted || !_authorized) return;
    final signal = _action = CampusCancellation();
    final outcome = SendOutcomeHandle.begin(
      context,
      intent: SendOutcomeIntent.applicationSubmit,
      message: '正在加载',
    );
    setState(() => _error = null);
    try {
      await _repo.report(
        peerId: _conversation.peer.id,
        conversationId: _conversation.id,
        reason: reason,
        mutationId: newCampusMutationId(),
        cancellation: signal,
      );
      if (mounted && _authorized) outcome?.succeed('举报已提交');
    } catch (error) {
      if (mounted && _authorized) {
        setState(() => _error = _safeFailure(error));
        outcome?.fail('提交失败');
      }
    } finally {
      if (mounted && identical(_action, signal)) setState(() => _action = null);
    }
  }

  bool _mediaAllowed(CampusMediaRef media) =>
      _canRead &&
      _messages.any(
        (m) => m.media.any(
          (a) => a.id == media.id && a.revision == media.revision,
        ),
      );
  Future<void> _openMedia(CampusMediaRef media) async {
    if (!_mediaAllowed(media)) return;
    await Navigator.of(context).push<void>(
      ForumMaterialPageRoute<void>(
        builder: (_) => _ServerMediaPage(
          repository: _media,
          controller: widget.controller,
          cache: _cache,
          media: media,
          accessChanges: _accessRevision,
          allowed: () => _mediaAllowed(media),
        ),
      ),
    );
  }

  Future<void> _leave() async {
    if (_allowPop) return;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(_sending ? '退出会话？' : '放弃草稿？'),
        content: _sending ? const Text('发送结果可能尚待服务器确认。') : null,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('继续'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    _send?.cancel();
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_scopeChanged);
    _read?.cancel();
    _action?.cancel();
    _send?.cancel();
    _outcome?.dismiss();
    _import.dispose();
    final candidate = _candidate;
    if (candidate != null) unawaited(candidate.discard().catchError((_) {}));
    unawaited(_native.prune(_stagingOwner, const []).catchError((_) {}));
    unawaited(_cache.close());
    _accessRevision.dispose();
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    if (!_authorized) return const Scaffold(body: Center(child: Text('会话已关闭')));
    return PopScope<void>(
      canPop: _allowPop || (!_sending && !_hasDraft),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: Scaffold(
        backgroundColor: p.background,
        appBar: AppBar(
          title: Text(
            _conversation.peer.name,
            style: TextStyle(color: p.identityText),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          backgroundColor: p.background,
          scrolledUnderElevation: 0,
          actions: [
            PopupMenuButton<String>(
              enabled: _action == null && !_sending,
              tooltip: '联系设置',
              onSelected: (v) {
                if (v == 'report')
                  unawaited(_report());
                else
                  unawaited(_relationship(block: v == 'block'));
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _conversation.contact == ServerContactState.blocked
                      ? 'unblock'
                      : 'block',
                  child: Text(
                    _conversation.contact == ServerContactState.blocked
                        ? '解除屏蔽'
                        : '屏蔽',
                  ),
                ),
                const PopupMenuItem(value: 'report', child: Text('举报')),
              ],
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              if (!_relationshipValid || !_conversation.canSend)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _relationshipValid
                              ? _contactLabel(_conversation.contact)
                              : '当前会话不可用。',
                          style: TextStyle(color: p.secondaryText),
                        ),
                      ),
                      if (_relationshipValid &&
                          _conversation.contact ==
                              ServerContactState.requestReceived) ...[
                        TextButton(
                          onPressed: _action == null
                              ? () => _relationship(accept: false)
                              : null,
                          child: const Text('拒绝'),
                        ),
                        TextButton(
                          onPressed: _action == null
                              ? () => _relationship(accept: true)
                              : null,
                          child: const Text('接受'),
                        ),
                      ],
                    ],
                  ),
                ),
              Expanded(
                child: _loading && _messages.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : RefreshIndicator(
                        onRefresh: () => _load(refreshRelationship: true),
                        child: ListView(
                          controller: _scroll,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                          children: [
                            if (_cursor != null)
                              TextButton(
                                onPressed: _loading
                                    ? null
                                    : () => _load(more: true),
                                child: const Text('加载更多'),
                              ),
                            if (_messages.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(32),
                                child: Center(child: Text('暂无消息')),
                              ),
                            for (final m in _messages)
                              _ServerBubble(
                                key: ValueKey(m.id),
                                message: m,
                                mine: m.senderId == _owner,
                                onMedia: _openMedia,
                              ),
                          ],
                        ),
                      ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: TextStyle(color: p.danger, fontSize: 13),
                    ),
                  ),
                ),
              if (_candidate != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_candidate!.kind == AttachmentKind.photo &&
                          MediaQuery.sizeOf(context).height -
                                  MediaQuery.viewInsetsOf(context).bottom >
                              520)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(
                            CampusShape.mediaRadius,
                          ),
                          child: SizedBox(
                            height: 120,
                            child: AttachmentPhotoPreview(
                              source: _candidate!.previewPath,
                              maxHeight: 120,
                            ),
                          ),
                        ),
                      if (_candidate!.kind == AttachmentKind.video &&
                          MediaQuery.sizeOf(context).height -
                                  MediaQuery.viewInsetsOf(context).bottom >
                              560)
                        InlineForumVideo(
                          filePath: _candidate!.previewPath,
                          postId: 'pending-$controllerId',
                          autoplay: false,
                        ),
                      ForumFileCard(
                        name: _candidate!.name,
                        bytes: _candidate!.bytes,
                        local: false,
                        onRemove: _authorized && !_sending ? _remove : null,
                        icon: switch (_candidate!.kind) {
                          AttachmentKind.photo => Icons.image_outlined,
                          AttachmentKind.video => Icons.videocam_outlined,
                          AttachmentKind.file =>
                            Icons.insert_drive_file_outlined,
                        },
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: AttachmentImportStatus(controller: _import),
              ),
              if (_sending && _progress != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          value: _progress?.fraction,
                          strokeWidth: 1.8,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _progress?.phase == CampusTransferPhase.transferring
                              ? '正在上传 ${attachmentSize(_progress!.bytes)}'
                              : '正在加载',
                          style: TextStyle(
                            color: p.secondaryText,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      MediaIconContact(
                        tooltip: _sendStarted ? '取消等待' : '取消上传',
                        onPressed: () => _send?.cancel(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
              if (_relationshipValid && _conversation.canSend)
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: p.divider, width: .5),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (_candidate == null)
                          MediaIconContact(
                            tooltip: '添加附件',
                            onPressed: _canWrite && !_import.busy
                                ? _choose
                                : null,
                            foreground: p.primaryText,
                            icon: const Icon(Icons.attach_file_rounded),
                          ),
                        Expanded(
                          child: DirectComposeInput(
                            editorKey: const ValueKey(
                              'server-direct-message-draft',
                            ),
                            controller: _text,
                            focusNode: _focus,
                            enabled: _canWrite,
                            maxLines:
                                MediaQuery.sizeOf(context).height -
                                        MediaQuery.viewInsetsOf(
                                          context,
                                        ).bottom <
                                    350
                                ? 1
                                : 4,
                            maxLength: 1000,
                            onChanged: _changed,
                            hintText: '写消息',
                          ),
                        ),
                        const SizedBox(width: 4),
                        SendFeedbackButton(
                          phase: _phase,
                          tooltip: '发送消息',
                          onPressed: _canSend ? _submit : null,
                          readyIcon: Icons.arrow_upward_rounded,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String get controllerId => _stagingOwner;
}

class _ServerBubble extends StatelessWidget {
  const _ServerBubble({
    super.key,
    required this.message,
    required this.mine,
    required this.onMedia,
  });
  final ServerDirectMessage message;
  final bool mine;
  final ValueChanged<CampusMediaRef> onMedia;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final at = message.createdAt.toLocal();
    final stamp =
        '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: (MediaQuery.sizeOf(context).width * .83)
              .clamp(120, 340)
              .toDouble(),
        ),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          color: p.raisedSurface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(mine ? 16 : 5),
            bottomRight: Radius.circular(mine ? 5 : 16),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (message.text.isNotEmpty) SelectableText(message.text),
            for (final a in message.media)
              MediaContactRow(
                label: a.name,
                subtitle: attachmentSize(a.bytes),
                onTap: () => onMedia(a),
                leading: Icon(
                  switch (a.kind) {
                    AttachmentKind.photo => Icons.image_outlined,
                    AttachmentKind.video => Icons.play_circle_outline,
                    AttachmentKind.file => Icons.insert_drive_file_outlined,
                  },
                  size: 22,
                  color: p.secondaryText,
                ),
              ),
            Text(stamp, style: TextStyle(fontSize: 12, color: p.secondaryText)),
          ],
        ),
      ),
    );
  }
}

class _ServerMediaPage extends StatefulWidget {
  const _ServerMediaPage({
    required this.repository,
    required this.controller,
    required this.cache,
    required this.media,
    required this.accessChanges,
    required this.allowed,
  });
  final CampusMediaRepository repository;
  final CampusSessionController controller;
  final CampusMediaCache cache;
  final CampusMediaRef media;
  final Listenable accessChanges;
  final bool Function() allowed;
  @override
  State<_ServerMediaPage> createState() => _ServerMediaPageState();
}

class _ServerMediaPageState extends State<_ServerMediaPage> {
  final _signal = CampusCancellation();
  CampusMaterializedMedia? _file;
  CampusTransferProgress? _progress;
  String? _error, _textPreview;
  bool get _allowed => widget.allowed() && widget.cache.valid;
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    widget.accessChanges.addListener(_changed);
    unawaited(_load());
  }

  void _changed() {
    if (_allowed || !mounted) return;
    _signal.cancel();
    final file = _file;
    _file = null;
    _textPreview = null;
    if (file != null) unawaited(file.close());
    setState(() => _error = '当前无法查看附件。');
  }

  Future<void> _load() async {
    CampusMaterializedMedia? acquired;
    try {
      acquired = await widget.repository.materialize(
        widget.media,
        cache: widget.cache,
        cancellation: _signal,
        onProgress: (p) {
          if (mounted && _allowed) setState(() => _progress = p);
        },
      );
      if (!mounted || !_allowed) return;
      String? text;
      if (widget.media.mime == 'text/plain' &&
          widget.media.bytes <= 256 * 1024 &&
          acquired.path != null) {
        text = utf8.decode(
          await File(acquired.path!).readAsBytes(),
          allowMalformed: true,
        );
      }
      if (!mounted || !_allowed) return;
      final owned = acquired;
      setState(() {
        _file = owned;
        _textPreview = text;
        _progress = null;
      });
      acquired = null;
    } catch (error) {
      if (mounted && _allowed) setState(() => _error = _safeFailure(error));
    } finally {
      if (acquired != null) await acquired.close();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    widget.accessChanges.removeListener(_changed);
    _signal.cancel();
    final file = _file;
    if (file != null) unawaited(file.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context), path = _file?.path;
    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        title: Text(
          widget.media.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: !_allowed
          ? const Center(child: Text('当前无法查看附件。'))
          : _error != null
          ? Center(child: Text(_error!))
          : path == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(value: _progress?.fraction),
                  const SizedBox(height: 8),
                  const Text('正在加载'),
                ],
              ),
            )
          : widget.media.kind == AttachmentKind.photo
          ? SizedBox.expand(
              child: BoundedPhoto(
                image: localMediaProvider(path),
                fit: BoxFit.contain,
              ),
            )
          : widget.media.kind == AttachmentKind.video
          ? Center(
              child: InlineForumVideo(
                filePath: path,
                postId: 'server-media-${widget.media.id}',
                autoplay: true,
                allowFullscreen: false,
              ),
            )
          : _textPreview != null
          ? SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SelectableText(_textPreview!),
            )
          : Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.media.name, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  const Text('暂不支持预览此文件格式'),
                ],
              ),
            ),
    );
  }
}

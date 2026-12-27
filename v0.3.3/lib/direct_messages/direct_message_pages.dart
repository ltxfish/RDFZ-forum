import 'package:tweaxy/media/media_contact.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/media/attachment_feedback.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'package:tweaxy/widgets/motion/motion_attachment.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';

import 'direct_compose_input.dart';
import 'direct_message_store.dart';

typedef DirectRestrictionBuilder = Widget Function(BuildContext context);
typedef DirectSessionGuard = bool Function(BuildContext context);

class DirectMessagesPage extends StatefulWidget {
  const DirectMessagesPage({
    super.key,
    required this.store,
    this.restrictionBuilder,
    this.sessionGuard,
    this.entryNotice,
  });
  final DirectMessageStore store;
  final DirectRestrictionBuilder? restrictionBuilder;
  final DirectSessionGuard? sessionGuard;
  final String? entryNotice;
  @override
  State<DirectMessagesPage> createState() => _DirectMessagesPageState();
}

class _DirectMessagesPageState extends State<DirectMessagesPage> {
  bool _clearing = false;
  @override
  void initState() {
    super.initState();
    unawaited(widget.store.ensureLoaded());
  }

  Future<void> _open(String id) async {
    if (!mounted || widget.store.peer(id) == null) return;
    await Navigator.of(context).push<void>(
      ForumMaterialPageRoute<void>(
        builder: (_) => DirectThreadPage(
          store: widget.store,
          peerId: id,
          restrictionBuilder: widget.restrictionBuilder,
          sessionGuard: widget.sessionGuard,
        ),
      ),
    );
  }

  Future<void> _pick() async {
    final store = widget.store;
    if (!store.loaded || store.loadError != null) return;
    final id = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      sheetAnimationStyle: SceneMotion.sheet(context),
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '本机示例联系人',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final p in store.peers)
                      MediaContactRow(
                        leading: _PeerAvatar(peer: p),
                        label: p.name,
                        trailing: const Icon(
                          Icons.chevron_right_rounded,
                          size: 19,
                        ),
                        onTap: () => Navigator.pop(sheet, p.id),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (id != null && mounted) await _open(id);
  }

  Future<void> _clearAll() async {
    if (_clearing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('清除当前账户的本机私聊？'),
        content: const Text(
          '将清除该账户的本机消息、草稿、联系设置与安全记录，无法恢复。'
          '不会影响其他账户或任何服务器记录。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('清除全部'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _clearing = true);
    final result = await widget.store.clearAllLocal();
    if (!mounted) return;
    setState(() => _clearing = false);
    LocalReceipt.capture(
      context,
    )?.show(result.ok ? '已清除当前账户的本机私聊记录' : result.error!);
  }

  @override
  Widget build(BuildContext context) {
    if (!(widget.sessionGuard?.call(context) ?? true)) {
      return const _SessionChangedPage();
    }
    final p = CampusPalette.of(context);
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final store = widget.store;
        return Scaffold(
          backgroundColor: p.background,
          appBar: AppBar(
            title: const Text('私聊'),
            backgroundColor: p.background,
            scrolledUnderElevation: 0,
            actions: [
              MediaIconContact(
                tooltip: '选择本机示例联系人',
                onPressed: !_clearing && store.loaded && store.loadError == null
                    ? _pick
                    : null,
                icon: const Icon(Icons.add_comment_outlined),
              ),
              PopupMenuButton<String>(
                tooltip: '私聊本机设置',
                enabled: !_clearing && store.loaded,
                onSelected: (_) => unawaited(_clearAll()),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'clear-local', child: Text('清除本机私聊记录')),
                ],
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                const _LocalOnlyStrip(),
                if (widget.entryNotice != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Text(
                      widget.entryNotice!,
                      style: TextStyle(color: p.secondaryText),
                    ),
                  ),
                if (widget.restrictionBuilder != null)
                  widget.restrictionBuilder!(context),
                Expanded(
                  child: !store.loaded || _clearing
                      ? const Center(child: CircularProgressIndicator())
                      : store.loadError != null
                      ? _ReadFailure(store: store)
                      : store.records.isEmpty
                      ? _ConversationEmpty(onPick: _pick)
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          itemCount: store.records.length,
                          separatorBuilder: (_, __) => Divider(
                            indent: 64,
                            height: 1,
                            thickness: .5,
                            color: p.divider,
                          ),
                          itemBuilder: (context, i) {
                            final thread = store.records[i];
                            final peer = store.peer(thread.peerId)!;
                            return _ConversationRow(
                              peer: peer,
                              thread: thread,
                              onTap: () => _open(peer.id),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// All visible message bodies are explicitly *local* records created by the
/// current account. There is no imagined incoming bubble or online status.
class DirectThreadPage extends StatefulWidget {
  const DirectThreadPage({
    super.key,
    required this.store,
    required this.peerId,
    this.restrictionBuilder,
    this.sessionGuard,
  });
  final DirectMessageStore store;
  final String peerId;
  final DirectRestrictionBuilder? restrictionBuilder;
  final DirectSessionGuard? sessionGuard;
  @override
  State<DirectThreadPage> createState() => _DirectThreadPageState();
}

enum _ThreadMenu { decline, block, restore, report, clear }

class _DirectThreadPageState extends State<DirectThreadPage>
    with WidgetsBindingObserver {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _draftTimer;
  Future<DirectResult>? _draftWrite;
  final _attachmentImport = AttachmentImportController();
  SendFeedbackPhase _sendPhase = SendFeedbackPhase.ready;
  SendOutcomeHandle? _sendOutcome;
  LocalReceipt? _lastReceipt;
  bool? _lastContactAllowed;
  bool _initialized = false,
      _dirty = false,
      _busy = false,
      _allowPop = false,
      _sessionClosed = false;
  String? _error;
  DirectMessageStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _store.addListener(_storeChanged);
    unawaited(_store.ensureLoaded().then((_) => _storeChanged()));
    _storeChanged();
  }

  // A higher-priority trusted restriction must never sit underneath a
  // stale success receipt from this conversation (especially at 200% text).
  // Dismiss only our own receipt handle, not a different route's feedback.
  void _storeChanged() {
    if (!mounted) return;
    final allowed = _store.canContact;
    if (_lastContactAllowed == true && !allowed) {
      _lastReceipt?.dismiss();
      _lastReceipt = null;
      if (_sendOutcome?.isTerminal == true) _sendOutcome?.dismiss();
      unawaited(_attachmentImport.cancel());
    }
    _lastContactAllowed = allowed;
    _loadInitialDraft();
  }

  void _loadInitialDraft() {
    if (!mounted || _initialized) return;
    final t = _store.thread(widget.peerId);
    if (t == null) return;
    _initialized = true;
    _text.text = t.draft;
    setState(() {});
    _toEnd(animate: false);
  }

  void _changed(String value) {
    if (!mounted) return;
    _draftTimer?.cancel();
    if (_sendOutcome?.isTerminal == true) _sendOutcome?.dismiss();
    setState(() {
      _dirty = true;
      _error = null;
      _sendPhase = SendFeedbackPhase.ready;
    });
    _draftTimer = Timer(const Duration(milliseconds: 220), () {
      _draftTimer = null;
      unawaited(_flushDraft());
    });
  }

  Future<DirectResult> _flushDraft() async {
    _draftTimer?.cancel();
    _draftTimer = null;
    final existing = _draftWrite;
    if (existing != null) {
      final prior = await existing;
      if (!prior.ok || !_dirty || !mounted) return prior;
      return _flushDraft();
    }
    if (!_dirty || !_initialized) return const DirectResult.success();
    final value = _text.text;
    final writing = _store.saveDraft(widget.peerId, value);
    _draftWrite = writing;
    final result = await writing;
    if (identical(_draftWrite, writing)) _draftWrite = null;
    if (mounted) {
      setState(() {
        if (result.ok && _text.text == value) _dirty = false;
        if (!result.ok) _error = result.error;
      });
    }
    return result;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _dirty) {
      unawaited(_flushDraft());
    }
  }

  void _setBusy(bool busy) {
    if (mounted) setState(() => _busy = busy);
  }

  void _showResult(DirectResult result, String success) {
    if (!mounted) return;
    if (!result.ok) {
      setState(() => _error = result.error);
      return;
    }
    setState(() => _error = null);
    final receipt = LocalReceipt.capture(context);
    _lastReceipt = receipt;
    receipt?.show(
      result.warning ?? success,
      tone: result.warning != null
          ? LocalReceiptTone.error
          : LocalReceiptTone.saved,
    );
  }

  Future<void> _leave() async {
    if (_busy || !mounted) return;
    _focus.unfocus();
    _setBusy(true);
    final saved = await _flushDraft();
    if (!mounted) return;
    _setBusy(false);
    if (!saved.ok) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('本机草稿尚未保存'),
          content: Text(saved.error ?? '请重试保存，或放弃未保存的更改。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('继续编辑'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('放弃未保存更改'),
            ),
          ],
        ),
      );
      if (!mounted || discard != true) return;
    }
    if (!mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (ModalRoute.isCurrentOf(context) ?? true)) {
        Navigator.of(context).pop();
      }
    });
  }

  void _toEnd({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (!animate || MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      } else {
        unawaited(
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: SceneMotion.arrival,
            curve: SceneMotion.settle,
          ),
        );
      }
    });
  }

  Future<void> _queue() async {
    final current = _store.thread(widget.peerId);
    if (_busy ||
        !_store.canContact ||
        current == null ||
        (_text.text.trim().isEmpty && current.draftAttachment == null))
      return;
    // A native Chinese IME may still be composing. An explicit local save
    // cannot prematurely submit candidate/preedit text.
    final composing = _text.value.composing;
    if (composing.isValid && !composing.isCollapsed) {
      setState(() => _error = '请先完成输入，再保存本机记录');
      return;
    }
    final thread = _store.thread(widget.peerId);
    if (thread == null || thread.contact != DirectContact.localRequest) return;
    _lastReceipt?.dismiss();
    _lastReceipt = null;
    _sendOutcome?.dismiss();
    final outcome = _sendOutcome = SendOutcomeHandle.begin(
      context,
      intent: SendOutcomeIntent.localSave,
      message: '正在本机保存…',
    );
    _setBusy(true);
    setState(() => _sendPhase = SendFeedbackPhase.saving);
    _draftTimer?.cancel();
    _draftTimer = null;
    final draftResult = await _flushDraft();
    if (!mounted || _sessionClosed) {
      outcome?.dismiss();
      return;
    }
    if (!draftResult.ok) {
      _setBusy(false);
      setState(() => _sendPhase = SendFeedbackPhase.failed);
      _showResult(draftResult, '');
      outcome?.fail(draftResult.error ?? '保存失败，草稿仍在');
      return;
    }
    final value = _text.text;
    final result = await _store.queueLocal(widget.peerId, value);
    if (!mounted || _sessionClosed) {
      outcome?.dismiss();
      return;
    }
    _setBusy(false);
    if (result.ok && _text.text == value) {
      setState(() {
        _text.clear();
        _dirty = false;
        _error = null; // this actual durable retry succeeded.
        _sendPhase = SendFeedbackPhase.saved;
      });
      outcome?.succeed('本机已保存\n尚未发送');
      _toEnd();
    } else {
      // Do not erase an unsaved typed value after a failed commit.
      setState(() {
        _dirty = true;
        if (result.ok) _error = null;
        _sendPhase = result.ok
            ? SendFeedbackPhase.saved
            : SendFeedbackPhase.failed;
      });
      if (result.ok) {
        outcome?.succeed('本机已保存\n尚未发送');
      } else {
        _showResult(result, '');
        outcome?.fail(result.error ?? '保存失败，草稿仍在');
      }
    }
  }

  Future<void> _chooseAttachment() async {
    if (_busy || !_store.canContact) return;
    _sendOutcome?.dismiss();
    final restoreFocus = _focus.hasFocus;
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: MediaContactRow(
                leading: const Icon(Icons.image_outlined, size: 21),
                label: '选择图片',
                onTap: () => Navigator.pop(sheet, AttachmentKind.photo),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: MediaContactRow(
                leading: const Icon(Icons.videocam_outlined, size: 21),
                label: '选择视频',
                onTap: () => Navigator.pop(sheet, AttachmentKind.video),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: MediaContactRow(
                leading: const Icon(Icons.attach_file_rounded, size: 21),
                label: '选择文件',
                onTap: () => Navigator.pop(sheet, AttachmentKind.file),
              ),
            ),
          ],
        ),
      ),
    );
    if (kind == null || !mounted || !_store.canContact || _sessionClosed) {
      if (kind == null &&
          mounted &&
          !_sessionClosed &&
          _store.canContact &&
          restoreFocus)
        _focus.requestFocus();
      return;
    }
    _setBusy(true);
    final result = await _store.pickAttachment(
      widget.peerId,
      kind,
      _attachmentImport,
    );
    if (!mounted || _sessionClosed) return;
    _setBusy(false);
    if (result == null) {
      if (restoreFocus &&
          _store.canContact &&
          (ModalRoute.isCurrentOf(context) ?? true))
        _focus.requestFocus();
      return; // picker was cancelled, no fake success.
    }
    if (result.ok) {
      setState(() {
        _sendPhase = SendFeedbackPhase.ready;
        _error = null;
      });
      _toEnd();
    } else if (_attachmentImport.phase != AttachmentImportPhase.failed) {
      _showResult(result, '');
    }
  }

  Future<void> _removeDraftAttachment() async {
    if (_busy) return;
    _setBusy(true);
    final result = await _store.removeDraftAttachment(widget.peerId);
    if (!mounted || _sessionClosed) return;
    _setBusy(false);
    if (!result.ok || result.warning != null) _showResult(result, '');
    setState(() => _sendPhase = SendFeedbackPhase.ready);
  }

  Future<void> _request() async {
    if (_busy || !_store.canContact) return;
    _setBusy(true);
    final result = await _store.requestContact(widget.peerId);
    if (!mounted) return;
    _setBusy(false);
    _showResult(result, '已记录联系请求，尚未发送');
  }

  Future<DirectReportReason?> _pickReport() =>
      showModalBottomSheet<DirectReportReason>(
        context: context,
        useSafeArea: true,
        showDragHandle: true,
        isScrollControlled: true,
        sheetAnimationStyle: SceneMotion.sheet(context),
        builder: (sheet) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 0),
                  child: Text(
                    '保存本机安全记录',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text('此记录未提交给校方或平台，对方未收到。现实紧急安全问题请联系可信成年人或学校正式渠道。'),
                ),
                for (final reason in DirectReportReason.values)
                  ListTile(
                    title: Text(reason.label),
                    onTap: () => Navigator.pop(sheet, reason),
                  ),
              ],
            ),
          ),
        ),
      );

  Future<void> _menu(_ThreadMenu menu) async {
    if (_busy) return;
    _sendOutcome?.dismiss();
    _focus.unfocus();
    if (menu == _ThreadMenu.clear) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('清除这段本机记录？'),
          content: const Text('将删除此会话的本机消息和草稿。屏蔽设置和安全记录仍保留，不影响任何真实对方。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('清除'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    DirectReportReason? report;
    if (menu == _ThreadMenu.report) {
      report = await _pickReport();
      if (report == null || !mounted) return;
    }
    _setBusy(true);
    // Safety actions remain available even when messaging is restricted.
    // Always finish a prior draft transaction before changing contact state.
    if (menu == _ThreadMenu.clear) {
      _draftTimer?.cancel();
      _draftTimer = null;
      _dirty = false;
      await _draftWrite;
    } else {
      await _flushDraft();
    }
    final result = switch (menu) {
      _ThreadMenu.decline => await _store.stopContact(
        widget.peerId,
        block: false,
      ),
      _ThreadMenu.block => await _store.stopContact(widget.peerId, block: true),
      _ThreadMenu.restore => await _store.allowAgain(widget.peerId),
      _ThreadMenu.report => await _store.recordReport(widget.peerId, report!),
      _ThreadMenu.clear => await _store.clearLocalHistory(widget.peerId),
    };
    if (!mounted) return;
    _setBusy(false);
    if (menu == _ThreadMenu.clear && result.ok) {
      setState(() {
        _text.clear();
        _dirty = false;
      });
    }
    _showResult(result, switch (menu) {
      _ThreadMenu.decline => '已在本机拒绝联系，待连接记录已取消',
      _ThreadMenu.block => '已在本机屏蔽，待连接记录已取消',
      _ThreadMenu.restore => '已恢复本机联系设置，不会自动发送',
      _ThreadMenu.report => '安全记录已保存在本机，未提交给校方或平台',
      _ThreadMenu.clear => '已清除本机会话记录',
    });
  }

  Future<void> _cancel(String id) async {
    if (_busy) return;
    _sendOutcome?.dismiss();
    _setBusy(true);
    final result = await _store.cancelLocal(widget.peerId, id);
    if (!mounted) return;
    _setBusy(false);
    _showResult(result, '已取消本机待连接记录');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sendOutcome?.dismiss();
    _attachmentImport.dispose();
    _store.removeListener(_storeChanged);
    _draftTimer?.cancel();
    // Ordinary exits use PopScope and await persistence; lifecycle flushes
    // handle suspension. Do not start a stale write from a disposed route.
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!(widget.sessionGuard?.call(context) ?? true)) {
      if (!_sessionClosed) {
        _sessionClosed = true;
        _draftTimer?.cancel();
        _draftTimer = null;
        _dirty = false;
        _lastReceipt?.dismiss();
        _lastReceipt = null;
        _sendOutcome?.dismiss();
        unawaited(_attachmentImport.abort());
        // The first changed-account frame already contains no old text.
        // Release the native IME and erase the old editor's in-memory value
        // once its old EditableText is detached, never persisting to the new account.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _focus.unfocus();
            _text.clear();
          }
        });
      }
      return const _SessionChangedPage();
    }
    final p = CampusPalette.of(context);
    final peer = _store.peer(widget.peerId);
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final thread = _store.thread(widget.peerId);
        final available = thread != null && _initialized && !_busy;
        final canEdit =
            available &&
            _store.canContact &&
            thread.contact != DirectContact.blockedLocally &&
            thread.contact != DirectContact.declinedLocally;
        final canQueue =
            canEdit &&
            thread.contact == DirectContact.localRequest &&
            (_text.text.trim().isNotEmpty || thread.draftAttachment != null);
        final screen = MediaQuery.sizeOf(context);
        final remaining =
            screen.height - MediaQuery.viewInsetsOf(context).bottom;
        final short =
            remaining < 400 ||
            remaining < 460 && MediaQuery.textScalerOf(context).scale(16) > 24;
        return PopScope<void>(
          canPop: _allowPop || (!_dirty && !_busy),
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) unawaited(_leave());
          },
          child: Scaffold(
            backgroundColor: p.background,
            appBar: AppBar(
              backgroundColor: p.background,
              scrolledUnderElevation: 0,
              title: Text(
                peer?.name ?? '私聊',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                if (thread != null)
                  PopupMenuButton<_ThreadMenu>(
                    tooltip: '本机联系设置',
                    enabled: !_busy,
                    onSelected: (menu) => unawaited(_menu(menu)),
                    itemBuilder: (_) => [
                      if (thread.contact != DirectContact.blockedLocally &&
                          thread.contact != DirectContact.declinedLocally)
                        const PopupMenuItem(
                          value: _ThreadMenu.decline,
                          child: Text('拒绝联系（本机）'),
                        ),
                      if (thread.contact != DirectContact.blockedLocally)
                        const PopupMenuItem(
                          value: _ThreadMenu.block,
                          child: Text('屏蔽（本机）'),
                        ),
                      if (thread.contact == DirectContact.blockedLocally ||
                          thread.contact == DirectContact.declinedLocally)
                        const PopupMenuItem(
                          value: _ThreadMenu.restore,
                          child: Text('恢复联系设置'),
                        ),
                      const PopupMenuItem(
                        value: _ThreadMenu.report,
                        child: Text('举报／保存本机安全记录'),
                      ),
                      const PopupMenuItem(
                        value: _ThreadMenu.clear,
                        child: Text('清除本机记录'),
                      ),
                    ],
                  ),
              ],
            ),
            body: SafeArea(
              top: false,
              child: Column(
                children: [
                  _LocalOnlyStrip(compact: short),
                  if (widget.restrictionBuilder != null)
                    widget.restrictionBuilder!(context),
                  if (thread != null &&
                      (!short || thread.contact != DirectContact.localRequest))
                    _ContactBar(
                      thread: thread,
                      enabled: available && _store.canContact,
                      onRequest: _request,
                      onRestore: () => _menu(_ThreadMenu.restore),
                    ),
                  Expanded(
                    child: !_store.loaded
                        ? const Center(child: CircularProgressIndicator())
                        : _store.loadError != null
                        ? _ReadFailure(store: _store)
                        : thread == null
                        ? const Center(child: Text('该联系人不在本机目录中'))
                        : thread.messages.isEmpty
                        ? const _NoLocalMessages()
                        : ListView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                            itemCount: thread.messages.length,
                            itemBuilder: (context, index) => _OutgoingBubble(
                              key: ValueKey(thread.messages[index].id),
                              message: thread.messages[index],
                              store: _store,
                              onCancel: () =>
                                  _cancel(thread.messages[index].id),
                              enabled: !_busy,
                            ),
                          ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(_error!, style: TextStyle(color: p.danger)),
                      ),
                    ),
                  if (thread != null && _initialized) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          MotionAttachment(
                            identity: thread.draftAttachment?.id,
                            child: thread.draftAttachment == null
                                ? null
                                : _PrivateAttachmentTile(
                                    store: _store,
                                    attachment: thread.draftAttachment!,
                                    compact:
                                        remaining < 540 ||
                                        MediaQuery.textScalerOf(
                                              context,
                                            ).scale(16) >
                                            24,
                                    onRemove: !_busy
                                        ? _removeDraftAttachment
                                        : null,
                                  ),
                            onRemove: _removeDraftAttachment,
                            enabled: !_busy,
                            allowSwipeRemove:
                                thread.draftAttachment?.kind !=
                                AttachmentKind.video,
                            topSpacing: 4,
                          ),
                          AttachmentImportStatus(controller: _attachmentImport),
                        ],
                      ),
                    ),
                  ],
                  if (thread != null && _initialized)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: p.divider, width: .5),
                        ),
                        color: p.background,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            if (_store.attachmentStorage != null &&
                                canEdit &&
                                thread.draftAttachment == null)
                              MediaIconContact(
                                key: const ValueKey('direct-attachment-choose'),
                                tooltip: '添加本机附件',
                                onPressed: _chooseAttachment,
                                foreground: p.primaryText,
                                icon: const Icon(
                                  Icons.attach_file_rounded,
                                  size: 21,
                                ),
                              ),
                            Expanded(
                              child: DirectComposeInput(
                                editorKey: const ValueKey(
                                  'direct-message-draft',
                                ),
                                controller: _text,
                                focusNode: _focus,
                                enabled: canEdit,
                                maxLines: remaining < 350
                                    ? 1
                                    : MediaQuery.textScalerOf(
                                            context,
                                          ).scale(16) >
                                          24
                                    ? 2
                                    : 4,
                                maxLength: DirectMessageStore.maxText,
                                onChanged: _changed,
                                hintText: '本机草稿',
                              ),
                            ),
                            const SizedBox(width: 4),
                            SendFeedbackButton(
                              key: const ValueKey('direct-message-save-local'),
                              tooltip: '保存本机待连接消息（不会发送）',
                              onPressed: canQueue ? _queue : null,
                              phase: _sendPhase,
                              readyIcon: Icons.save_alt_rounded,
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
      },
    );
  }
}

class _SessionChangedPage extends StatelessWidget {
  const _SessionChangedPage();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('私聊')),
    body: const SafeArea(child: Center(child: Text('本机账户已切换，旧私聊已关闭。'))),
  );
}

class _LocalOnlyStrip extends StatelessWidget {
  const _LocalOnlyStrip({this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Semantics(
      label: '本机体验，未连接服务，任何消息均未发送。',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(Icons.lock_outline_rounded, size: 14, color: p.secondaryText),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                compact ? '仅本机 · 未发送' : '本机离线 · 未发送',
                style: TextStyle(
                  color: p.secondaryText,
                  fontSize: 13,
                  height: 1.22,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadFailure extends StatelessWidget {
  const _ReadFailure({required this.store});
  final DirectMessageStore store;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(store.loadError!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => store.ensureLoaded(retry: true),
            child: const Text('重试读取'),
          ),
        ],
      ),
    ),
  );
}

class _PeerAvatar extends StatelessWidget {
  const _PeerAvatar({required this.peer});
  final DirectPeer peer;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return CircleAvatar(
      radius: 21,
      backgroundColor: p.field,
      foregroundColor: p.primaryText,
      child: ExcludeSemantics(
        child: Text(
          peer.name.isEmpty ? '附' : String.fromCharCode(peer.name.runes.first),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

class _ConversationEmpty extends StatelessWidget {
  const _ConversationEmpty({required this.onPick});
  final VoidCallback onPick;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.chat_bubble_outline_rounded,
            size: 34,
            color: p.secondaryText,
          ),
          const SizedBox(height: 12),
          const Text('暂无本机私聊记录'),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onPick, child: const Text('选择示例联系人')),
        ],
      ),
    );
  }
}

class _ConversationRow extends StatelessWidget {
  const _ConversationRow({
    required this.peer,
    required this.thread,
    required this.onTap,
  });
  final DirectPeer peer;
  final DirectThread thread;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final subtitle = switch (thread.contact) {
      DirectContact.blockedLocally => '已在本机屏蔽',
      DirectContact.declinedLocally => '已在本机拒绝联系',
      _ when thread.draft.isNotEmpty || thread.draftAttachment != null =>
        '本机草稿',
      _ when thread.messages.isNotEmpty => '${thread.messages.length} 条本机记录',
      _ when thread.contact == DirectContact.localRequest => '联系请求未发送',
      _ => '本机安全记录',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: MediaContactRow(
        leading: _PeerAvatar(peer: peer),
        label: peer.name,
        subtitle: subtitle,
        trailing: Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: p.secondaryText,
        ),
        onTap: onTap,
      ),
    );
  }
}

class _ContactBar extends StatelessWidget {
  const _ContactBar({
    required this.thread,
    required this.enabled,
    required this.onRequest,
    required this.onRestore,
  });
  final DirectThread thread;
  final bool enabled;
  final VoidCallback onRequest, onRestore;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final (label, action, callback) = switch (thread.contact) {
      DirectContact.none => ('尚未记录联系请求', '记录请求', enabled ? onRequest : null),
      DirectContact.localRequest => ('本机联系请求 · 对方未收到、未同意', null, null),
      DirectContact.declinedLocally => ('已在本机拒绝联系', '恢复设置', onRestore),
      DirectContact.blockedLocally => ('已在本机屏蔽', '解除屏蔽', onRestore),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              label: label,
              excludeSemantics: true,
              child: Text(
                thread.contact == DirectContact.localRequest &&
                        MediaQuery.textScalerOf(context).scale(16) > 24
                    ? '联系请求未发送'
                    : label,
                style: TextStyle(
                  color: p.secondaryText,
                  fontSize: 13,
                  height: 1.22,
                ),
              ),
            ),
          ),
          if (action != null)
            TextButton(onPressed: callback, child: Text(action)),
        ],
      ),
    );
  }
}

class _NoLocalMessages extends StatelessWidget {
  const _NoLocalMessages();
  @override
  Widget build(BuildContext context) => Align(
    alignment: const Alignment(0, -.2),
    child: Text(
      '暂无本机消息',
      style: TextStyle(
        color: CampusPalette.of(context).secondaryText,
        fontSize: 14,
      ),
    ),
  );
}

class _OutgoingBubble extends StatelessWidget {
  const _OutgoingBubble({
    super.key,
    required this.message,
    required this.store,
    required this.onCancel,
    required this.enabled,
  });
  final DirectLocalMessage message;
  final DirectMessageStore store;
  final VoidCallback onCancel;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final cancelled = message.state == DirectMessageState.cancelledLocally;
    final maxWidth = math.min(340.0, MediaQuery.sizeOf(context).width * .84);
    final at = DateTime.fromMillisecondsSinceEpoch(message.at);
    final stamp =
        '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
        decoration: BoxDecoration(
          color: p.raisedSurface,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(5),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (message.text.isNotEmpty) SelectableText(message.text),
            if (message.attachment != null)
              _PrivateAttachmentTile(
                key: ValueKey(message.attachment!.id),
                store: store,
                attachment: message.attachment!,
                compact: cancelled,
                allowExport: !cancelled,
              ),
            Wrap(
              spacing: 8,
              runSpacing: 0,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '$stamp · ${cancelled ? '已取消' : '待连接 · 未发送'}',
                  style: TextStyle(color: p.secondaryText, fontSize: 12),
                ),
                if (!cancelled)
                  TextButton(
                    onPressed: enabled ? onCancel : null,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    child: const Text('取消'),
                  )
                else
                  const SizedBox(height: 26),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PrivateAttachmentTile extends StatefulWidget {
  const _PrivateAttachmentTile({
    super.key,
    required this.store,
    required this.attachment,
    this.compact = false,
    this.onRemove,
    this.allowExport = false,
  });
  final DirectMessageStore store;
  final PrivateAttachment attachment;
  final bool compact, allowExport;
  final VoidCallback? onRemove;
  @override
  State<_PrivateAttachmentTile> createState() => _PrivateAttachmentTileState();
}

class _PrivateAttachmentTileState extends State<_PrivateAttachmentTile> {
  late Future<String?> _resolved;
  void _resolve() {
    _resolved = widget.store
        .resolveAttachment(widget.attachment)
        .then((v) => v, onError: (Object _, StackTrace __) => null);
  }

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _PrivateAttachmentTile old) {
    super.didUpdateWidget(old);
    if (!identical(old.store, widget.store) ||
        old.attachment.id != widget.attachment.id)
      _resolve();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.attachment;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.compact && a.kind != AttachmentKind.file)
          FutureBuilder<String?>(
            future: _resolved,
            builder: (context, snapshot) {
              final path = snapshot.data;
              if (path == null) {
                final pending = AttachmentPreviewPlaceholder(
                  failed: snapshot.connectionState == ConnectionState.done,
                  video: a.kind == AttachmentKind.video,
                );
                return a.kind == AttachmentKind.video
                    ? AspectRatio(aspectRatio: 16 / 9, child: pending)
                    : SizedBox(height: 132, child: pending);
              }
              // Private draft video is manual-play only (no fullscreen public
              // post handoff). The route's session guard removes it on change.
              return ClipRRect(
                borderRadius: BorderRadius.circular(CampusShape.groupRadius),
                child: a.kind == AttachmentKind.video
                    ? InlineForumVideo(
                        filePath: path,
                        postId: 'private-${a.id}',
                        autoplay: false,
                      )
                    : SizedBox(
                        height: 132,
                        child: BoundedPhoto(
                          image: localMediaProvider(path),
                          height: 132,
                          fit: BoxFit.contain,
                          animateGif: widget.allowExport,
                          showGifControls: widget.allowExport,
                          loadingPlaceholder:
                              const AttachmentPreviewPlaceholder(),
                          errorBuilder: (_, __, ___) =>
                              const AttachmentPreviewPlaceholder(failed: true),
                        ),
                      ),
              );
            },
          ),
        ForumFileCard(
          name: a.name,
          bytes: a.bytes,
          onRemove: widget.onRemove,
          onSave:
              a.kind == AttachmentKind.file &&
                  widget.allowExport &&
                  !widget.compact
              ? () => showAttachmentExport(
                  context,
                  name: a.name,
                  mime: a.mime,
                  bytes: a.bytes,
                  account: widget.store.account,
                  privateId: a.id,
                  authorization: widget.store,
                  allowed: () => widget.store.hasAttachment(a),
                )
              : null,
          icon: switch (a.kind) {
            AttachmentKind.photo => Icons.image_outlined,
            AttachmentKind.video => Icons.videocam_outlined,
            AttachmentKind.file => Icons.insert_drive_file_outlined,
          },
        ),
      ],
    );
  }
}

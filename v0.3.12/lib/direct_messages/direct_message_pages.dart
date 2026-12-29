import 'package:tweaxy/widgets/visual/discovery.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/visual/forum_color.dart';
import 'package:tweaxy/widgets/motion/composer_input_growth.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/media/media_contact.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/media/attachment_feedback.dart';
import 'package:tweaxy/media/media_hero.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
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

enum _Folder {
  all('全部', Icons.forum_outlined),
  drafts('草稿', Icons.edit_note_rounded),
  pending('未发送', Icons.schedule_rounded),
  people('联系人', Icons.people_outline_rounded);

  const _Folder(this.label, this.icon);
  final String label;
  final IconData icon;
  bool includes(DirectThread t) => switch (this) {
    all => true,
    drafts => t.draft.isNotEmpty || t.draftAttachment != null,
    pending => t.messages.any(
      (m) => m.state == DirectMessageState.localPending,
    ),
    people => false,
  };
}

class _DirectMessagesPageState extends State<DirectMessagesPage> {
  bool _clearing = false;
  final _query = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  _Folder _folder = _Folder.all;

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _change(_Folder folder) {
    if (_scroll.hasClients && _scroll.offset != 0) _scroll.jumpTo(0);
    setState(() => _folder = folder);
  }

  Widget _inbox(BuildContext context, DirectMessageStore store) {
    final p = CampusPalette.of(context);
    final query = _query.text.trim().toLowerCase();
    final terms = query.split(RegExp(r'\s+'));
    // Only search the synthetic contact directory. No message/draft contents
    // or private filenames appear in suggestions or the conversation list.
    final people = store.peers.where((peer) {
      final key = '${peer.name} @${peer.id}'.toLowerCase();
      return terms.every(key.contains);
    }).toList();
    final ids = people.map((peer) => peer.id).toSet();
    final records = store.records.where((t) => ids.contains(t.peerId)).toList();
    final shown = records.where(_folder.includes).toList();
    final directory = _folder == _Folder.people;
    final showPeople = directory || (_folder == _Folder.all && shown.isEmpty);
    final empty = _folder == _Folder.all && query.isEmpty && shown.isEmpty;
    return CustomScrollView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: LocalFilterField(
              fieldKey: const Key('direct-search'),
              controller: _query,
              focus: _focus,
              hint: '搜索联系人或账号',
              onChanged: (_) => _change(_folder),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: FilterStrip<_Folder>(
            items: [
              for (final folder in _Folder.values)
                (
                  value: folder,
                  label: folder.label,
                  icon: folder.icon,
                  count: folder == _Folder.people
                      ? people.length
                      : records.where(folder.includes).length,
                ),
            ],
            value: _folder,
            onSelect: _change,
          ),
        ),
        if (empty) SliverToBoxAdapter(child: _ConversationEmpty(onPick: _pick)),
        if (shown.isNotEmpty) ...[
          const SliverToBoxAdapter(child: DiscoverySection('最近会话')),
          SliverList.builder(
            itemCount: shown.length,
            itemBuilder: (context, i) {
              final thread = shown[i];
              final peer = store.peer(thread.peerId)!;
              return Column(
                children: [
                  if (i > 0)
                    Divider(
                      indent: 78,
                      height: .5,
                      thickness: .5,
                      color: p.divider,
                    ),
                  _ConversationRow(
                    key: ValueKey(thread.peerId),
                    peer: peer,
                    thread: thread,
                    onTap: () => _open(peer.id),
                  ),
                ],
              );
            },
          ),
        ],
        if (showPeople && people.isNotEmpty) ...[
          const SliverToBoxAdapter(child: DiscoverySection('本机示例联系人')),
          SliverList.builder(
            itemCount: people.length,
            itemBuilder: (context, i) {
              final peer = people[i];
              return MediaContactRow(
                leading: _PeerAvatar(peer: peer),
                label: peer.name,
                labelIsIdentity: true,
                subtitle: '@${peer.id}',
                subtitleIsIdentity: true,
                trailing: Icon(
                  Icons.chat_bubble_outline_rounded,
                  color: p.selectionAccent,
                  size: 19,
                ),
                onTap: () => _open(peer.id),
              );
            },
          ),
        ] else if (shown.isEmpty && !empty)
          SliverToBoxAdapter(
            child: DiscoveryEmpty(
              query.isNotEmpty
                  ? '没有匹配的联系人'
                  : _folder == _Folder.drafts
                  ? '没有本机草稿'
                  : '没有待发送的消息',
              query.isNotEmpty ? '请检查昵称或账号。' : '可以在联系人里选择一位同学。',
              Icons.forum_outlined,
              ForumTone.sky,
              action: TextButton(
                onPressed: () {
                  _query.clear();
                  _change(_Folder.people);
                },
                child: const Text('查看联系人'),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    unawaited(widget.store.ensureLoaded());
  }

  Future<void> _open(String id) async {
    if (!mounted || widget.store.peer(id) == null) return;
    _focus.unfocus();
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
                        labelIsIdentity: true,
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
    setState(() {
      _clearing = false;
      if (result.ok) {
        _folder = _Folder.all;
        _query.clear();
      }
    });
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
          backgroundColor: p.canvas,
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
                icon: Icon(Icons.edit_square, color: p.selectionAccent),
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
                      : _inbox(context, store),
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
  final _feedbackRegion = SendOutcomeRegion();
  Timer? _draftTimer;
  Future<DirectResult>? _draftWrite;
  final _attachmentImport = AttachmentImportController();
  SendFeedbackPhase _sendPhase = SendFeedbackPhase.ready;
  SendOutcomeHandle? _sendOutcome;
  String? _justQueued;
  _DirectArrivalCue? _cue;
  final _inputOrigin = GlobalKey();
  bool _composing = false;
  TextEditingValue _committedDraft = TextEditingValue.empty;
  String? _preeditText;
  static const _finishNativeInput = '请先完成输入，再保存本机草稿';
  LocalReceipt? _lastReceipt;
  bool _recordingContact = false;
  bool _showContactSaveGuide = false;
  bool _awaitingStorageRead = false;
  (String, String)?
  _unconfirmedQueue; // exact candidate message ID + editor text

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
    _text.addListener(_nativeCompositionChanged);
    _store.addListener(_storeChanged);
    unawaited(_store.ensureLoaded().then((_) => _storeChanged()));
    _storeChanged();
  }

  // A higher-priority trusted restriction must never sit underneath a
  // stale success receipt from this conversation (especially at 200% text).
  // Dismiss only our own receipt handle, not a different route's feedback.
  void _storeChanged() {
    if (!mounted || _sessionClosed) return;
    if (_store.storageOutcomeUncertain) {
      _awaitingStorageRead = true;
    } else if (_awaitingStorageRead && _store.loadError == null) {
      final restored = _store.thread(widget.peerId);
      if (restored != null) {
        final candidate = _unconfirmedQueue;
        _unconfirmedQueue = null;
        _awaitingStorageRead = false;
        final knownSaved =
            candidate != null &&
            restored.messages.any(
              (message) =>
                  message.id == candidate.$1 &&
                  message.text == candidate.$2.trim(),
            );
        setState(() {
          // Only authoritative readback of the exact intended ID can
          // reconcile an uncertain queue. Never erase a different edit,
          // selection/composition, or a genuinely still unsaved draft.
          if (knownSaved &&
              _text.text == candidate.$2 &&
              !composerHasComposition(_text)) {
            _text.clear();
          }
          _hasText = _text.text.trim().isNotEmpty;
          _dirty =
              _text.text != restored.draft || composerHasComposition(_text);
          _error = null;
          _sendPhase = SendFeedbackPhase.ready;
        });
      }
    }
    final allowed = _store.canContact;
    if (_lastContactAllowed == true && !allowed) {
      _lastReceipt?.dismiss();
      _lastReceipt = null;
      _showContactSaveGuide = false;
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
    _committedDraft = _text.value.copyWith(composing: TextRange.empty);
    _hasText = t.draft.trim().isNotEmpty;
    setState(() {});
    _toEnd(animate: false);
  }

  bool _hasText = false;

  void _scheduleDraftFlush() {
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 220), () {
      _draftTimer = null;
      unawaited(_flushDraft());
    });
  }

  void _nativeCompositionChanged() {
    if (!mounted || _sessionClosed) return;
    final current = _text.value;
    final composing = composerHasComposition(_text);
    if (composing) {
      _preeditText = current.text;
    } else {
      // EditableText closes the actual native input connection on blur and
      // clears its composing range without confirming the candidate text.
      // Restore the last committed native value in that exact cancellation
      // (a real same-text IME confirmation while focused still commits).
      if (_composing && !_focus.hasFocus && current.text == _preeditText) {
        _preeditText = null;
        _composing = false;
        _text.value = _committedDraft;
        setState(() {
          _hasText = _committedDraft.text.trim().isNotEmpty;
          _dirty = _store.thread(widget.peerId)?.draft != _committedDraft.text;
        });
        if (_dirty && !_busy) _scheduleDraftFlush();
        return;
      }
      _committedDraft = current.copyWith(composing: TextRange.empty);
      _preeditText = null;
    }
    if (composing == _composing) return;
    // The editor may commit the very same text without onChanged. The
    // actual native composing range, not a string or a fake keyboard event,
    // controls eligibility and the deferred local draft write.
    setState(() => _composing = composing);
    if (composing) {
      _draftTimer?.cancel();
      _draftTimer = null;
    } else if (_dirty && !_busy) {
      _scheduleDraftFlush();
    }
  }

  Rect? _paintedInputRect() {
    final render = _inputOrigin.currentContext?.findRenderObject();
    if (render is! RenderBox || !render.attached || !render.hasSize)
      return null;
    final rect = render.localToGlobal(Offset.zero) & render.size;
    return rect.isFinite && !rect.isEmpty ? rect : null;
  }

  void _changed(String value) {
    if (!mounted || _sessionClosed) return;
    _draftTimer?.cancel();
    if (_sendOutcome?.isTerminal == true) _sendOutcome?.dismiss();
    // The editor owns text and selection. Rebuild the page only for
    // a change to navigation, validation or the save action.
    final hasText = value.trim().isNotEmpty;
    if (!_dirty ||
        _hasText != hasText ||
        _error != null ||
        _sendPhase != SendFeedbackPhase.ready) {
      setState(() {
        _hasText = hasText;
        _dirty = true;
        _error = null;
        _sendPhase = SendFeedbackPhase.ready;
      });
    }
    if (!composerHasComposition(_text)) _scheduleDraftFlush();
  }

  Future<DirectResult> _flushDraft({bool requireConfirmed = false}) async {
    _draftTimer?.cancel();
    _draftTimer = null;
    if (!mounted || _sessionClosed)
      return const DirectResult.failure('本机账户已切换');
    final existing = _draftWrite;
    if (existing != null) {
      final prior = await existing;
      if (!prior.ok || !mounted || _sessionClosed) return prior;
      if (!_dirty && !(requireConfirmed && composerHasComposition(_text)))
        return prior;
      return _flushDraft(requireConfirmed: requireConfirmed);
    }
    final composing = composerHasComposition(_text);
    if (!_dirty || !_initialized) {
      return requireConfirmed && composing
          ? const DirectResult.failure(_finishNativeInput)
          : const DirectResult.success();
    }
    // On suspend (including while another write was in flight), persist only
    // the last real confirmed snapshot. The active preedit remains visible
    // in its native editor and is never marked as a clean durable draft.
    final value = _committedDraft.text;
    final persisted = _store.thread(widget.peerId)?.draft;
    if (persisted == value) {
      if (!composing && _dirty) setState(() => _dirty = false);
      return requireConfirmed && composing
          ? const DirectResult.failure(_finishNativeInput)
          : const DirectResult.success();
    }
    final writing = _store.saveDraft(widget.peerId, value);
    _draftWrite = writing;
    final result = await writing;
    if (identical(_draftWrite, writing)) _draftWrite = null;
    if (mounted && !_sessionClosed) {
      setState(() {
        if (result.ok && !composerHasComposition(_text) && _text.text == value)
          _dirty = false;
        if (!result.ok) _error = result.error;
      });
      if (result.ok && requireConfirmed) {
        if (composerHasComposition(_text))
          return const DirectResult.failure(_finishNativeInput);
        // A real native commit may have arrived during the older write.
        if (_dirty && _committedDraft.text != value)
          return _flushDraft(requireConfirmed: true);
      }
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
    final saved = await _flushDraft(requireConfirmed: true);
    if (!mounted || _sessionClosed) return;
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
      // Reverse chat chronology is anchored at the real composer edge.
      // A new durable message or keyboard metric does not require a second
      // artificial scroll when the latest end is already visible.
      final latest = _scroll.position.minScrollExtent;
      if ((_scroll.offset - latest).abs() < .1) return;
      if (!animate || MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(latest);
      } else {
        unawaited(
          _scroll.animateTo(
            latest,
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
      deferLocalLoader: true,
      region: _feedbackRegion,
    );
    _setBusy(true);
    setState(() {
      _error = null; // A new genuine attempt supersedes only its old error.
      _sendPhase = SendFeedbackPhase.saving;
      _showContactSaveGuide = false;
    });
    _draftTimer?.cancel();
    _draftTimer = null;
    final draftResult = await _flushDraft(requireConfirmed: true);
    if (!mounted || _sessionClosed) {
      outcome?.dismiss();
      return;
    }
    if (!draftResult.ok) {
      _setBusy(false);
      final confirming = draftResult.error == _finishNativeInput;
      setState(
        () => _sendPhase = draftResult.commitUncertain || confirming
            ? SendFeedbackPhase.ready
            : SendFeedbackPhase.failed,
      );
      _showResult(draftResult, '');
      if (draftResult.commitUncertain || confirming) {
        // An unknown native result uses the existing read-error surface.
        // Waiting for native IME confirmation is also not a completed send
        // failure: neither case may show a fabricated terminal outcome.
        outcome?.dismiss();
      } else {
        outcome?.fail(draftResult.error ?? '保存失败，草稿仍在');
      }
      return;
    }
    if (composerHasComposition(_text)) {
      _setBusy(false);
      setState(() {
        _sendPhase = SendFeedbackPhase.ready;
        _error = _finishNativeInput;
      });
      outcome?.dismiss();
      return;
    }
    final value = _text.text;
    final result = await _store.queueLocal(widget.peerId, value);
    if (!mounted || _sessionClosed) {
      outcome?.dismiss();
      return;
    }
    _setBusy(false);
    if (result.commitUncertain) {
      final id = result.unconfirmedMessageId;
      if (id != null) _unconfirmedQueue = (id, value);
      setState(() {
        _dirty = true;
        _error = result.error;
        _sendPhase = SendFeedbackPhase.ready;
      });
      outcome?.dismiss();
      return;
    }
    final committed = _store.thread(widget.peerId)?.messages;
    if (result.ok &&
        committed != null &&
        committed.length > thread.messages.length) {
      _justQueued = committed.last.id;
      _cue?.cancel();
      // Sample the *currently painted* editor after real durability and
      // before clearing the draft. Only geometry (no text/image copy) is kept.
      _cue = _DirectArrivalCue(_paintedInputRect());
    }
    if (result.ok && _text.text == value) {
      setState(() {
        _text.clear();
        _hasText = false;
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
    setState(() {
      _busy = true;
      _recordingContact = true;
      _error = null;
    });
    final result = await _store.requestContact(widget.peerId);
    if (!mounted || _sessionClosed) return;
    final contact = _store.thread(widget.peerId);
    final recorded =
        result.ok &&
        result.warning == null &&
        contact?.contact == DirectContact.localRequest &&
        _store.canContact;
    setState(() {
      _busy = false;
      _recordingContact = false;
      // This is the real committed state, not a second overlay. The
      // existing header keeps truthful not-sent/not-accepted status.
      _showContactSaveGuide =
          recorded &&
          (_text.text.trim().isNotEmpty || contact?.draftAttachment != null);
    });
    if (!recorded) {
      if (!result.ok || result.warning != null) _showResult(result, '');
    }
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
        _hasText = false;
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
    _cue?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _sendOutcome?.dismiss();
    _feedbackRegion.dispose();
    _attachmentImport.dispose();
    _store.removeListener(_storeChanged);
    _draftTimer?.cancel();
    // Ordinary exits use PopScope and await persistence; lifecycle flushes
    // handle suspension. Do not start a stale write from a disposed route.
    _text.removeListener(_nativeCompositionChanged);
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
        _committedDraft = TextEditingValue.empty;
        _preeditText = null;
        _unconfirmedQueue = null;
        _awaitingStorageRead = false;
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
            _hasText = false;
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
        final hasContent =
            _text.text.trim().isNotEmpty || thread?.draftAttachment != null;
        final composing = composerHasComposition(_text);
        final needsRequest =
            canEdit &&
            !composing &&
            thread.contact == DirectContact.none &&
            hasContent;
        final canQueue =
            canEdit &&
            !composing &&
            thread.contact == DirectContact.localRequest &&
            hasContent;
        final screen = MediaQuery.sizeOf(context);
        final remaining =
            screen.height - MediaQuery.viewInsetsOf(context).bottom;
        final short =
            remaining < 400 ||
            remaining < 460 && MediaQuery.textScalerOf(context).scale(16) > 24;
        final compactSaveError =
            short && _error != null && _sendPhase == SendFeedbackPhase.failed;
        return PopScope<void>(
          canPop: _allowPop || (!_dirty && !_busy),
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) unawaited(_leave());
          },
          child: Scaffold(
            backgroundColor: p.canvas,
            appBar: AppBar(
              backgroundColor: p.background,
              scrolledUnderElevation: 0,
              titleSpacing: 0,
              title: Row(
                children: [
                  if (peer != null && screen.width >= 340) ...[
                    _PeerAvatar(peer: peer),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Text(
                      peer?.name ?? '私聊',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.identityText,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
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
                  _LocalOnlyStrip(
                    compact: short,
                    contactRecorded:
                        thread?.contact == DirectContact.localRequest,
                  ),
                  if (widget.restrictionBuilder != null)
                    widget.restrictionBuilder!(context),
                  if (thread != null &&
                      (!short || thread.contact != DirectContact.localRequest))
                    _ContactBar(
                      thread: thread,
                      enabled: available && _store.canContact,
                      recording: _recordingContact,
                      showSaveGuide:
                          _showContactSaveGuide && canEdit && hasContent,
                      onRequest: _request,
                      onRestore: () => _menu(_ThreadMenu.restore),
                    ),
                  Expanded(
                    child: SendOutcomeViewport(
                      key: const ValueKey('direct-feedback-content'),
                      region: _feedbackRegion,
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
                              // Latest message lives alongside the actual
                              // composer, even for a one-message conversation.
                              // Chronology is still oldest above newest.
                              reverse: true,
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                              itemCount: thread.messages.length,
                              findChildIndexCallback: (key) {
                                if (key is! ValueKey<String>) return null;
                                final i = thread.messages.indexWhere(
                                  (m) => m.id == key.value,
                                );
                                return i < 0
                                    ? null
                                    : thread.messages.length - 1 - i;
                              },
                              itemBuilder: (context, reverseIndex) {
                                final index =
                                    thread.messages.length - 1 - reverseIndex;
                                final message = thread.messages[index];
                                return _OutgoingBubble(
                                  key: ValueKey(message.id),
                                  cue: message.id == _justQueued ? _cue : null,
                                  showDate:
                                      index == 0 ||
                                      !DateUtils.isSameDay(
                                        DateTime.fromMillisecondsSinceEpoch(
                                          thread.messages[index - 1].at,
                                        ),
                                        DateTime.fromMillisecondsSinceEpoch(
                                          message.at,
                                        ),
                                      ),
                                  message: message,
                                  peerId: thread.peerId,
                                  store: _store,
                                  onCancel: () => _cancel(message.id),
                                  enabled: !_busy,
                                );
                              },
                            ),
                    ),
                  ),
                  if (_error != null && !_store.storageOutcomeUncertain)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                      child: Semantics(
                        liveRegion: true,
                        label: compactSaveError ? _error : null,
                        excludeSemantics: compactSaveError,
                        child: Text(
                          compactSaveError ? '未保存，草稿仍在' : _error!,
                          style: TextStyle(color: p.danger),
                        ),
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
                                key: _inputOrigin,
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
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: canQueue || needsRequest || _busy
                                  ? null
                                  : () {
                                      if (canEdit) _focus.requestFocus();
                                      LocalReceipt.capture(context)?.show(
                                        !_store.canContact
                                            ? '当前暂不可联系'
                                            : !canEdit
                                            ? '请先恢复联系设置'
                                            : composing
                                            ? '请先确认输入法选词'
                                            : '请输入内容或添加附件',
                                      );
                                    },
                              child: SendFeedbackButton(
                                key: const ValueKey(
                                  'direct-message-save-local',
                                ),
                                tooltip: needsRequest
                                    ? '先记录联系请求，保留草稿'
                                    : _sendPhase == SendFeedbackPhase.saving
                                    ? '正在保存本机记录'
                                    : compactSaveError
                                    ? '重试保存 · ${_error!}'
                                    : _showContactSaveGuide
                                    ? '请求已记录，保存本机待连接消息（不会发送）'
                                    : '保存本机待连接消息（不会发送）',
                                onPressed: canQueue
                                    ? _queue
                                    : needsRequest
                                    ? _request
                                    : null,
                                phase: _sendPhase,
                                // Genuine busy state is immediate. The top
                                // truthful HUD owns the only loading loop.
                                // Offline save keeps its own glyph, not an
                                // arrow that implies a remote delivery.
                                animatePending: false,
                                readyIcon: needsRequest
                                    ? Icons.person_add_alt_1_rounded
                                    : Icons.save_alt_rounded,
                              ),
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
  const _LocalOnlyStrip({this.compact = false, this.contactRecorded = false});
  final bool compact, contactRecorded;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Semantics(
      label: compact && contactRecorded
          ? '本机体验，未连接服务，联系请求已记录，对方未收到、未同意，任何消息均未发送。'
          : '本机体验，未连接服务，任何消息均未发送。',
      liveRegion: compact && contactRecorded,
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
                compact && contactRecorded
                    ? '本机请求 · 未发送'
                    : compact
                    ? '仅本机 · 未发送'
                    : '本机离线 · 未发送',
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
    return ExcludeSemantics(
      child: ForumAvatar(identity: peer.id, size: 42, label: peer.name),
    );
  }
}

class _ConversationEmpty extends StatelessWidget {
  const _ConversationEmpty({required this.onPick});
  final VoidCallback onPick;
  @override
  Widget build(BuildContext context) => ShellContentReveal(
    child: DiscoveryPanel(
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const FunctionMark(Icons.forum_rounded, ForumTone.sky, size: 50),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '暂无本机私聊记录',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  TextButton(
                    onPressed: onPick,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      foregroundColor: CampusPalette.of(
                        context,
                      ).selectionAccent,
                    ),
                    child: const Text('选择示例联系人'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ConversationRow extends StatelessWidget {
  const _ConversationRow({
    super.key,
    required this.peer,
    required this.thread,
    required this.onTap,
  });
  final DirectPeer peer;
  final DirectThread thread;
  final VoidCallback onTap;
  String _stamp(int epoch) {
    final date = DateTime.fromMillisecondsSinceEpoch(epoch);
    if (!DateUtils.isSameDay(DateTime.now(), date))
      return '${date.month}/${date.day}';
    return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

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
    final reflow =
        MediaQuery.sizeOf(context).width <= 360 &&
        MediaQuery.textScalerOf(context).scale(13) > 20;
    final stamp = thread.changedAt > 0
        ? Text(
            _stamp(thread.changedAt),
            style: TextStyle(color: p.secondaryText, fontSize: 12),
          )
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: MediaContactRow(
        leading: _PeerAvatar(peer: peer),
        label: peer.name,
        labelIsIdentity: true,
        subtitle: subtitle,
        metaLine: reflow ? stamp : null,
        trailing: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (!reflow) ...[
              if (stamp != null) stamp,
              const SizedBox(height: 4),
            ],
            if (_Folder.drafts.includes(thread))
              Icon(
                Icons.edit_note_rounded,
                color: ForumTone.orange.ink(p),
                size: 21,
              )
            else if (_Folder.pending.includes(thread))
              Icon(Icons.schedule_rounded, color: p.selectionAccent, size: 17)
            else
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: p.secondaryText,
              ),
          ],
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
    required this.recording,
    required this.showSaveGuide,
    required this.onRequest,
    required this.onRestore,
  });
  final DirectThread thread;
  final bool enabled, recording, showSaveGuide;
  final VoidCallback onRequest, onRestore;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final (label, action, callback) = switch (thread.contact) {
      DirectContact.none => (
        '尚未记录联系请求',
        recording ? '正在记录' : '记录请求',
        enabled ? onRequest : null,
      ),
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
              label:
                  showSaveGuide && thread.contact == DirectContact.localRequest
                  ? '$label。再点下方保存草稿'
                  : label,
              liveRegion: thread.contact == DirectContact.localRequest,
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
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
                  if (showSaveGuide &&
                      thread.contact == DirectContact.localRequest)
                    Text(
                      '再点下方保存草稿',
                      style: TextStyle(
                        color: p.primaryText,
                        fontSize: 13,
                        height: 1.22,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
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
    this.cue,
    required this.message,
    required this.peerId,
    required this.showDate,
    required this.store,
    required this.onCancel,
    required this.enabled,
  });
  final _DirectArrivalCue? cue;
  final DirectLocalMessage message;
  final String peerId;
  final bool showDate;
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
    final status = cancelled ? '已取消' : '待连接 · 未发送';
    final reflow =
        MediaQuery.sizeOf(context).width <= 360 &&
        MediaQuery.textScalerOf(context).scale(12) > 20;
    final metaStyle = TextStyle(color: p.secondaryText, fontSize: 12);
    return Column(
      children: [
        if (showDate)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 12),
            child: Text(
              '${at.year} 年 ${at.month} 月 ${at.day} 日',
              style: TextStyle(fontSize: 12, color: p.secondaryText),
            ),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: _BubbleEntry(
            key: ValueKey('direct-bubble-body-${message.id}'),
            cue: cue,
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              constraints: BoxConstraints(maxWidth: maxWidth),
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
              decoration: BoxDecoration(
                color: cancelled
                    ? p.raisedSurface
                    : Color.alphaBlend(
                        p.selectionAccent.withValues(
                          alpha: p.isDark ? .19 : .10,
                        ),
                        p.background,
                      ),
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
                      savedPeerId: peerId,
                      savedMessageId: message.id,
                      compact: cancelled,
                      allowExport: !cancelled,
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 0,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (reflow) ...[
                        Text(stamp, style: metaStyle),
                        Text(status, style: metaStyle),
                      ] else
                        Text('$stamp · $status', style: metaStyle),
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
          ),
        ),
      ],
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
    this.savedPeerId,
    this.savedMessageId,
  }) : assert((savedPeerId == null) == (savedMessageId == null));
  final DirectMessageStore store;
  final PrivateAttachment attachment;
  final bool compact, allowExport;
  final String? savedPeerId, savedMessageId;
  final VoidCallback? onRemove;
  @override
  State<_PrivateAttachmentTile> createState() => _PrivateAttachmentTileState();
}

class _PrivateAttachmentTileState extends State<_PrivateAttachmentTile> {
  late Future<String?> _resolved;
  late ForumPrivateVideoAccess _access;
  void _resolve() {
    final store = widget.store;
    final attachment = widget.attachment;
    final peerId = widget.savedPeerId, messageId = widget.savedMessageId;
    // Capture the exact saved record, not a moving widget field. Its
    // fullscreen player, photo viewer and pending native exporter observe
    // the same live capability even if this inline tile is replaced.
    _access = ForumPrivateVideoAccess(
      changes: store,
      allowed: () {
        if (peerId == null && messageId == null) {
          return store.hasAttachment(attachment); // draft inline only
        }
        if (peerId == null || messageId == null) return false;
        return store.canOpenSavedAttachment(
          peerId: peerId,
          messageId: messageId,
          attachmentId: attachment.id,
        );
      },
    );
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
        old.attachment.id != widget.attachment.id ||
        old.savedPeerId != widget.savedPeerId ||
        old.savedMessageId != widget.savedMessageId)
      _resolve();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.attachment;
    final store = widget.store;
    final access = _access;
    final canOpenSaved =
        widget.allowExport &&
        widget.savedPeerId != null &&
        widget.savedMessageId != null &&
        access.permits;
    final smallImage =
        a.kind == AttachmentKind.photo ||
        (a.kind == AttachmentKind.file &&
            a.bytes <= 12 * 1024 * 1024 &&
            const {
              'image/jpeg',
              'image/png',
              'image/webp',
            }.contains(a.mime.toLowerCase()));
    final compactImage =
        smallImage &&
        (widget.compact || a.kind == AttachmentKind.file) &&
        (widget.allowExport ||
            MediaQuery.sizeOf(context).height -
                    MediaQuery.viewInsetsOf(context).bottom >=
                420);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (compactImage)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
              child: SizedBox.square(
                dimension: 54,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: FutureBuilder<String?>(
                    future: _resolved,
                    builder: (_, snap) {
                      // Retained owner history remains readable, but a stale
                      // resolved path is not permission after session loss.
                      if (!store.hasAttachment(a)) {
                        return const SizedBox.shrink();
                      }
                      if (snap.connectionState != ConnectionState.done) {
                        return const AttachmentPreviewPlaceholder(
                          compact: true,
                        );
                      }
                      if (snap.data == null) {
                        return const AttachmentPreviewPlaceholder(
                          compact: true,
                          failed: true,
                        );
                      }
                      return BoundedPhoto(
                        image: localMediaProvider(snap.data!),
                        width: 54,
                        height: 54,
                        fit: BoxFit.cover,
                        animateGif: false,
                        showGifControls: false,
                        // Same reserved 54dp, truthful compact loading/error
                        // symbol. Once real pixels decode, no extra fade
                        // delays their visibility or adds a second cue.
                        loadingPlaceholder: const AttachmentPreviewPlaceholder(
                          compact: true,
                        ),
                        errorBuilder: (_, __, ___) =>
                            const AttachmentPreviewPlaceholder(
                              compact: true,
                              failed: true,
                            ),
                      );
                    },
                  ),
                ),
              ),
            ),
          )
        else if (!widget.compact && a.kind != AttachmentKind.file)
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
              // A private draft remains manual inline. A saved video may enter
              // the same explicitly leased fullscreen route, never the
              // public post action path.
              // FutureBuilder can hold an earlier successful resolution.
              // Never turn that stale path into a new media lease.
              if (!store.hasAttachment(a)) return const SizedBox.shrink();
              final provider = localMediaProvider(path);
              Widget preview = SizedBox(
                height: 132,
                child: BoundedPhoto(
                  image: provider,
                  height: 132,
                  fit: BoxFit.contain,
                  animateGif: widget.allowExport,
                  showGifControls: widget.allowExport,
                  loadingPlaceholder: const AttachmentPreviewPlaceholder(),
                  errorBuilder: (_, __, ___) =>
                      const AttachmentPreviewPlaceholder(failed: true),
                ),
              );
              // Only a saved, uncancelled message gets a private viewer.
              // Drafts remain in the editor and no public post controls,
              // export grant, or cross-account path is synthesized.
              if (a.kind == AttachmentKind.photo && canOpenSaved) {
                final stillPhoto =
                    const {
                      'image/jpeg',
                      'image/png',
                      'image/webp',
                    }.contains(a.mime.toLowerCase()) &&
                    RegExp(
                      r'[.](jpg|jpeg|png|webp)$',
                      caseSensitive: false,
                    ).hasMatch(path);
                preview = Semantics(
                  button: true,
                  label: '查看图片',
                  child: MediaPhotoAnchor(
                    image: provider,
                    radius: CampusShape.groupRadius,
                    fit: BoxFit.contain,
                    maxHeight: 132,
                    adaptiveContainBuilder: stillPhoto
                        ? (bounded, alignment, fitted) => SizedBox(
                            height: 132,
                            child: Align(
                              alignment: alignment,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  CampusShape.groupRadius,
                                ),
                                child: SizedBox.fromSize(
                                  size: fitted,
                                  child: BoundedPhoto(
                                    image: bounded,
                                    width: fitted.width,
                                    height: fitted.height,
                                    fit: BoxFit.contain,
                                    animateGif: false,
                                    showGifControls: false,
                                    loadingPlaceholder:
                                        const AttachmentPreviewPlaceholder(),
                                    errorBuilder: (_, __, ___) =>
                                        const AttachmentPreviewPlaceholder(
                                          failed: true,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                          )
                        : null,
                    onOpen: (tag) {
                      if (!access.permits) return;
                      unawaited(
                        XImageViewer.open(
                          context,
                          images: [path],
                          heroTag: tag,
                          authorization: access.changes,
                          allowed: () => access.permits,
                        ),
                      );
                    },
                    child: preview,
                  ),
                );
              }
              return ClipRRect(
                borderRadius: BorderRadius.circular(CampusShape.groupRadius),
                child: a.kind == AttachmentKind.video
                    ? InlineForumVideo(
                        filePath: path,
                        postId: 'private-${a.id}',
                        autoplay: false,
                        allowFullscreen: canOpenSaved,
                        privateAccount: store.account,
                        privateAccess: access,
                      )
                    : preview,
              );
            },
          ),
        ForumFileCard(
          name: a.name,
          bytes: a.bytes,
          onRemove: widget.onRemove,
          onSave:
              a.kind == AttachmentKind.file && canOpenSaved && !widget.compact
              ? () => showAttachmentExport(
                  context,
                  name: a.name,
                  mime: a.mime,
                  bytes: a.bytes,
                  account: store.account,
                  privateId: a.id,
                  authorization: access.changes,
                  allowed: () => access.permits,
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

/// A single durable local record receives one short visual continuation.
/// The source is the live editor's actual painted bounds, never cached text.
class _DirectArrivalCue {
  _DirectArrivalCue(this.source) {
    _expiry = Timer(const Duration(milliseconds: 460), cancel);
  }
  final Rect? source;
  Timer? _expiry;
  bool _available = true;
  bool take() {
    if (!_available) return false;
    cancel();
    return true;
  }

  void cancel() {
    _available = false;
    _expiry?.cancel();
    _expiry = null;
  }
}

/// Only the actual newly saved bubble travels. Date grouping, other messages,
/// and final row sizes do not scale or re-enter. The real viewport clips the
/// arrival at its ordinary edge, not through letters inside the bubble.
class _BubbleEntry extends StatefulWidget {
  const _BubbleEntry({super.key, required this.cue, required this.child});
  final _DirectArrivalCue? cue;
  final Widget child;
  @override
  State<_BubbleEntry> createState() => _BubbleEntryState();
}

class _BubbleEntryState extends State<_BubbleEntry>
    with SingleTickerProviderStateMixin {
  AnimationController? _clock;
  _DirectArrivalCue? _considered;
  void _animate() {
    final allow =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.of(context) &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (!allow || widget.cue == null) {
      _clock?.stop();
      if (_clock != null) _clock!.value = 1;
    }
    final cue = widget.cue;
    if (cue == null || identical(cue, _considered)) return;
    _considered = cue;
    if (!cue.take() || !allow || cue.source == null) return;
    _clock ??= AnimationController(
      vsync: this,
      duration: AppearanceScope.maybeOf(context)?.motion == MotionStyle.quick
          ? const Duration(milliseconds: 170)
          : SceneMotion.arrival,
    );
    _clock!.forward(from: 0);
  }

  @override
  void didUpdateWidget(_BubbleEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cue != widget.cue) _animate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate();
  }

  @override
  void dispose() {
    _clock?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _BubbleArrivalPaint(
    progress: _clock?.view,
    source: _considered?.source,
    child: widget.child,
  );
}

class _BubbleArrivalPaint extends SingleChildRenderObjectWidget {
  const _BubbleArrivalPaint({
    required this.progress,
    required this.source,
    required super.child,
  });
  final Animation<double>? progress;
  final Rect? source;
  @override
  _RenderBubbleArrival createRenderObject(BuildContext context) =>
      _RenderBubbleArrival(progress, source);
  @override
  void updateRenderObject(
    BuildContext context,
    _RenderBubbleArrival renderObject,
  ) {
    renderObject
      ..progress = progress
      ..source = source;
  }
}

class _RenderBubbleArrival extends RenderProxyBox {
  _RenderBubbleArrival(this._progress, this._source);
  Animation<double>? _progress;
  Rect? _source;
  Offset? _start;
  set progress(Animation<double>? next) {
    if (identical(next, _progress)) return;
    if (attached) _progress?.removeListener(_changed);
    _progress = next;
    if (attached) _progress?.addListener(_changed);
    _changed();
  }

  set source(Rect? next) {
    if (next == _source) return;
    _source = next;
    _start = null;
    _changed();
  }

  Offset get _travel {
    final p = _progress?.value ?? 1;
    if (p >= 1 || !hasSize || _source == null) return Offset.zero;
    // Resolve the destination on its *real first layout*. A current input
    // below the last message gives a directed, bounded continuation. The
    // chosen local offset then rides the list's own scrolling, rather than
    // a screen-space overlay that would detach during a swipe.
    final target = localToGlobal(Offset(size.width, size.height));
    final delta = _source!.bottomRight - target;
    _start ??= !delta.isFinite
        ? Offset.zero
        : Offset(
            delta.dx.clamp(-12.0, 12.0).toDouble(),
            // The latest real row is already beside the editor. A small
            // directed movement stays inside the list's bottom breathing
            // space; no long fly-in or hidden action below the viewport.
            delta.dy.clamp(0.0, math.min(12.0, size.height * .65)).toDouble(),
          );
    return _start! * (1 - SceneMotion.settle.transform(p));
  }

  void _changed() {
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress?.addListener(_changed);
  }

  @override
  void detach() {
    _progress?.removeListener(_changed);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      super.paint(context, offset + _travel);
  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    super.applyPaintTransform(child, transform);
    final d = _travel;
    transform.translate(d.dx, d.dy);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: _travel,
        position: position,
        hitTest: (result, local) =>
            super.hitTestChildren(result, position: local),
      );
}

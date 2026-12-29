// In-memory drafts follow the exact authorized Post and ForumStore identity.
// Each reader keeps its *own* native focus and editing controller. UI drafts
// are never serialized into the forum snapshot or copied to another store.
import 'package:flutter/material.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'package:tweaxy/widgets/motion/composer_input_growth.dart';

final _drafts = Expando<Expando<_ReplyDraft>>('discussion-store');

class _ReplyDraft extends ChangeNotifier {
  _ReplyDraft(this.store, this.post);
  final ForumStore store;
  final Post post;
  TextEditingValue value = TextEditingValue.empty;
  bool sending = false;
  SendFeedbackPhase phase = SendFeedbackPhase.ready;
  String? pendingId, committedId, notice;

  bool get available =>
      identical(store.postById(post.id), post) && store.canDiscuss(post);

  void revoke() {
    value = TextEditingValue.empty;
    pendingId = null;
    committedId = null;
    notice = null;
    phase = SendFeedbackPhase.ready;
    notifyListeners();
  }

  void edit(TextEditingValue next) {
    // A composing range belongs only to its native EditableText. Storing the
    // same characters with that range stripped would turn them into an
    // implicitly confirmed draft for the next editor/route.
    if (!available || (next.composing.isValid && !next.composing.isCollapsed))
      return;
    final clean = next.copyWith(composing: TextRange.empty);
    if (value == clean) return;
    if (value.text != clean.text && !sending) {
      notice = null;
      phase = SendFeedbackPhase.ready;
    }
    value = clean;
    notifyListeners();
  }

  bool get canSend =>
      available &&
      !store.saveOutcomeUncertain &&
      store.allowsCampusAction(CampusAction.replyPost) &&
      !sending &&
      value.text.trim().isNotEmpty &&
      value.text.characters.length <= 280;

  Future<String?> send() async {
    if (!canSend) return null;
    final body = value.text.trim();
    sending = true;
    phase = SendFeedbackPhase.saving;
    notice = null;
    notifyListeners();
    Reply? r;
    try {
      r = await store.publishReplyReceipt(
        post.id,
        body,
        onCreated: (reply) {
          pendingId = reply.id;
          notifyListeners();
        },
      );
    } catch (_) {}
    sending = false;
    pendingId = null;
    if (!available) {
      revoke();
      return null;
    }
    if (r == null) {
      // The factual restriction notice is already shown by the composer.
      // Do not leave a stale failed/blocked message after the service clears it.
      final mayRetry =
          !store.saveOutcomeUncertain &&
          store.allowsCampusAction(CampusAction.replyPost);
      phase = mayRetry ? SendFeedbackPhase.failed : SendFeedbackPhase.ready;
      notice = mayRetry ? '回复保存失败，草稿已保留' : null;
    } else {
      if (value.text.trim() == body) value = TextEditingValue.empty;
      committedId = r.id;
      // A new draft may have been entered while the previous write ran.
      // Keep its input state intact; the route owns the timed success message.
      phase = value.text.isEmpty
          ? SendFeedbackPhase.saved
          : SendFeedbackPhase.ready;
      notice = null;
    }
    notifyListeners();
    return r?.id;
  }
}

class CdReplySession extends ChangeNotifier {
  CdReplySession(this._store, this.postId) {
    controller.addListener(_edited);
    focus.addListener(_focusChanged);
    _store.addListener(_refresh);
    _refresh();
  }
  final ForumStore _store;
  final String postId;
  final TextEditingController controller = TextEditingController();
  final FocusNode focus = FocusNode();
  _ReplyDraft? _draft;
  bool _synchronizing = false, _editing = false, _wasComposing = false;
  String _previousNativeText = '';
  bool get allowed => _draft?.available ?? false;
  bool get sending => _draft?.sending ?? false;
  bool get canSend =>
      (_draft?.canSend ?? false) && !composerHasComposition(controller);
  SendFeedbackPhase get phase => _draft?.phase ?? SendFeedbackPhase.ready;
  String? get notice => _draft?.notice;
  String? get pendingId => _draft?.pendingId;
  String? get committedId => _draft?.committedId;
  Future<String?> send() async {
    if (!canSend) return null;
    return await _draft?.send();
  }

  void _focusChanged() => notifyListeners();
  void _edited() {
    if (_synchronizing) return;
    final current = controller.value;
    final textChanged = _previousNativeText != current.text;
    final composing = composerHasComposition(controller);
    final compositionChanged = composing != _wasComposing;
    // Flutter's EditableText explicitly clearComposing()s when its native
    // connection closes on focus loss. Same text + lost focus in that event
    // is cancellation, not an IME candidate confirmation.
    final abandoned =
        _wasComposing && !composing && !focus.hasFocus && !textChanged;
    _wasComposing = composing;
    _previousNativeText = current.text;
    if (abandoned) {
      // The connection is already closed. Restore the last actual committed
      // text and selection; a reopening editor must not inherit preedit.
      _syncValue();
      notifyListeners();
      return;
    }
    _editing = true;
    try {
      _draft?.edit(current);
    } finally {
      _editing = false;
    }
    if (textChanged || compositionChanged) notifyListeners();
  }

  void _draftChanged() {
    // The active controller already got the native value. Avoid a duplicate
    // page rebuild, especially on selection-only edits; other views sync.
    if (_editing) return;
    // A real asynchronous saved reply must not erase new native composition
    // in the active editor. A genuine read-permission revocation still
    // clears the old draft and native pixels immediately.
    if (!composerHasComposition(controller) || !allowed) _syncValue();
    notifyListeners();
  }

  void _syncValue() {
    final next = _draft?.value ?? TextEditingValue.empty;
    if (controller.value != next) {
      _synchronizing = true;
      try {
        controller.value = next;
      } finally {
        _synchronizing = false;
      }
    }
    _wasComposing = composerHasComposition(controller);
    _previousNativeText = controller.text;
  }

  void _refresh() {
    final post = _store.postById(postId);
    _ReplyDraft? next;
    if (post != null && _store.canDiscuss(post)) {
      final map = _drafts[_store] ??= Expando<_ReplyDraft>('discussion-post');
      next = map[post] ??= _ReplyDraft(_store, post);
    }
    if (identical(next, _draft)) return;
    final old = _draft;
    old?.removeListener(_draftChanged);
    if (old != null && !old.available) old.revoke();
    _draft = next;
    _draft?.addListener(_draftChanged);
    if (next == null) focus.unfocus();
    _syncValue();
    notifyListeners();
  }

  @override
  void dispose() {
    _store.removeListener(_refresh);
    _draft?.removeListener(_draftChanged);
    controller.removeListener(_edited);
    focus.removeListener(_focusChanged);
    controller.dispose();
    focus.dispose();
    super.dispose();
  }
}

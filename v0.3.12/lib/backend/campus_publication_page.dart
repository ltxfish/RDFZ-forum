// Reusable production composer. The caller retains one draft per account/
// target and refreshes authoritative feed/detail after a typed server ACK.
// This page never calls the legacy local ForumStore or fabricates a post.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:tweaxy/compose_detail/cd_common.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/composer_input_growth.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'campus_backend.dart';
import 'campus_feed_projection.dart';
import 'campus_publication_repository.dart';

/// Caller-owned, session-bound editing state. An unknown result retains the
/// exact mutation and payload; returning to the composer must reuse this
/// draft rather than silently create a different request. It contains no
/// credential and is wiped on rebinding to another account generation.
class CampusServerPublicationDraft {
  CampusServerPublicationDraft.post({
    CampusPublishTarget target = const CampusPublishTarget.classRoom(),
    String text = '',
  }) : _target = target,
       _reply = null,
       _body = text;
  CampusServerPublicationDraft.reply(
    CampusReplyTarget target, {
    String text = '',
  }) : _reply = target,
       _target = null,
       _body = text;
  CampusPublishTarget? _target;
  CampusPublishTarget? get target => _target;
  CampusReplyTarget? _reply;
  CampusReplyTarget? get reply => _reply;
  String _body;
  String get text => _body;
  set text(String value) {
    if (!unresolved) _body = value;
  }

  List<String> _mediaIds = const [];
  bool attachmentsPending = false;
  List<String> get mediaIds => _mediaIds;
  CampusPublicationIntent? _attempt;
  CampusPublicationIssue? _issue;
  CampusPublicationIssue? get issue => _issue;
  String? _owner;
  int? _epoch;
  bool get unresolved => _attempt != null && _issue?.ambiguous == true;

  void bind(CampusSessionController controller) {
    final owner = controller.session?.memberId;
    if (_epoch != null && (_epoch != controller.epoch || _owner != owner)) {
      clear();
    }
    _epoch = controller.epoch;
    _owner = owner;
  }

  void clear() {
    _body = '';
    _mediaIds = const [];
    attachmentsPending = false;
    _attempt = null;
    _issue = null;
  }

  void updateReplyTarget(CampusReplyTarget value) {
    if (!unresolved && _reply?.post.id == value.post.id) _reply = value;
  }

  void selectAudience(CampusPublishTarget target) {
    if (reply != null || unresolved) return;
    _target = target;
    _attempt = null;
    _issue = null;
  }

  /// Only actual finalized server media IDs from CampusMediaRepository.
  /// The repository itself still validates these and the server ACK order.
  void setMediaIds(List<String> ids) {
    if (reply != null || unresolved) return;
    _mediaIds = List.unmodifiable(ids);
    _attempt = null;
    _issue = null;
  }
}

/// Reusable short inline issue; does not shift the entire route or overlay
/// the input/footer. Keep authorization/uncertainty accessible and avoid
/// duplicating a lengthy error in the central animation.
class CampusPublicationIssueView extends StatelessWidget {
  const CampusPublicationIssueView({
    super.key,
    required this.message,
    this.detail,
    this.action,
    this.onAction,
  });
  final String message;
  final String? detail, action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message,
                    style: TextStyle(
                      color: p.primaryText,
                      fontSize: 14,
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (detail != null && detail!.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        detail!,
                        style: TextStyle(
                          color: p.secondaryText,
                          fontSize: 13,
                          fontFamily: kXFont,
                          fontFamilyFallback: kXFontFallback,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (action != null && onAction != null)
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: p.blue,
                  shape: const StadiumBorder(),
                ),
                child: Text(action!),
              ),
          ],
        ),
      ),
    );
  }
}

/// Host may supply actual media picker/uploader controls. The callback
/// accepts finalized server IDs only, not a local Uri or synthetic preview.
/// The caller keeps any unresolved draft for this session after back.
typedef CampusServerAttachmentBuilder =
    Widget Function(
      BuildContext context,
      List<String> mediaIds,
      bool editable,
      ValueChanged<List<String>> onFinalizedIds,
      ValueChanged<bool> onBlockingChanged,
    );

class CampusServerComposePage extends StatefulWidget {
  const CampusServerComposePage({
    super.key,
    required this.repository,
    required this.draft,
    this.attachmentBuilder,
  });
  final CampusPublicationRepository repository;
  final CampusServerPublicationDraft draft;
  final CampusServerAttachmentBuilder? attachmentBuilder;

  static Future<CampusPublicationAck?> open(
    BuildContext context, {
    required CampusPublicationRepository repository,
    required CampusServerPublicationDraft draft,
    CampusServerAttachmentBuilder? attachmentBuilder,
  }) => Navigator.of(context).push<CampusPublicationAck>(
    ForumMaterialPageRoute<CampusPublicationAck>(
      fullscreenDialog: true,
      builder: (_) => CampusServerComposePage(
        repository: repository,
        draft: draft,
        attachmentBuilder: attachmentBuilder,
      ),
    ),
  );

  @override
  State<CampusServerComposePage> createState() =>
      _CampusServerComposePageState();
}

class _CampusServerComposePageState extends State<CampusServerComposePage> {
  late final TextEditingController _text;
  final FocusNode _focus = FocusNode();
  late final int _generation;
  late final String? _owner;
  CampusRemoteRestrictions? _restrictions;
  CampusCancellation? _permissionRequest, _writeRequest;
  SendOutcomeHandle? _outcome;
  CampusPublicationIssue? _permissionIssue;
  bool _closed = false, _checking = false, _busy = false, _completed = false;
  String _seenText = '';
  bool _composing = false;
  CampusPublicationRepository get _repo => widget.repository;
  CampusServerPublicationDraft get _draft => widget.draft;
  bool get _reply => _draft.reply != null;
  CampusServerAction get _action =>
      _reply ? CampusServerAction.publishReply : CampusServerAction.publishPost;
  bool get _sameOwner =>
      _repo.session.isCurrent(_generation) &&
      _repo.session.session?.memberId == _owner &&
      _owner != null;
  bool get _editable => !_busy && !_closed && !_draft.unresolved;
  bool get _hasPayload =>
      _draft.text.trim().isNotEmpty || (!_reply && _draft.mediaIds.isNotEmpty);
  bool get _canWrite =>
      _sameOwner &&
      _restrictions?.allows(_action) == true &&
      (!_reply || _draft.reply!.post.access.reply);
  bool get _canSubmit {
    final composing = _text.value.composing;
    return !_busy &&
        !_checking &&
        !_draft.attachmentsPending &&
        _canWrite &&
        _hasPayload &&
        _text.text.trim().characters.length <= 280 &&
        !(composing.isValid && !composing.isCollapsed);
  }

  @override
  void initState() {
    super.initState();
    _generation = _repo.session.epoch;
    _owner = _repo.session.session?.memberId;
    _draft.bind(_repo.session);
    _text = TextEditingController(text: _draft.text);
    _seenText = _text.text;
    _text.addListener(_changed);
    _repo.session.addListener(_sessionChanged);
    unawaited(_refreshPermissions());
  }

  void _changed() {
    if (_closed) return;
    final composing = _text.value.composing;
    final active = composing.isValid && !composing.isCollapsed;
    var changed = active != _composing;
    _composing = active;
    if (_editable && _seenText != _text.text) {
      changed = true;
      _seenText = _text.text;
      _draft.text = _text.text;
      _draft._attempt = null;
      if (_draft._issue?.kind == CampusPublicationIssueKind.rejected) {
        _draft._issue = null;
      }
    }
    if (mounted && changed) setState(() {});
  }

  void _sessionChanged() {
    if (_sameOwner || _closed) return;
    _closed = true;
    _permissionRequest?.cancel();
    _writeRequest?.cancel();
    _outcome?.dismiss();
    // A route that happens to survive account replacement exposes no draft,
    // name, media, previous response or error from the old session.
    _draft.clear();
    _text.clear();
    if (mounted) setState(() {});
  }

  CampusPublicationIssue _permissionFailure(Object error) {
    return CampusPublicationIssue(switch (error) {
      CampusApiFailure(kind: CampusFailureKind.unauthenticated) =>
        CampusPublicationIssueKind.authentication,
      CampusApiFailure(kind: CampusFailureKind.forbidden) =>
        CampusPublicationIssueKind.restricted,
      _ => CampusPublicationIssueKind.unavailable,
    });
  }

  Future<void> _refreshPermissions() async {
    if (_closed || _checking || _busy) return;
    final signal = _permissionRequest = CampusCancellation();
    setState(() {
      _checking = true;
      _permissionIssue = null;
      _restrictions = null;
    });
    try {
      final result = await _repo.restrictions(cancellation: signal);
      if (!mounted || _closed || !_sameOwner || signal.isCancelled) return;
      setState(() {
        _restrictions = result;
        if (result.allows(_action) &&
            _draft._issue?.kind == CampusPublicationIssueKind.restricted) {
          _draft._issue = null;
        }
        _permissionIssue = result.allows(_action)
            ? null
            : const CampusPublicationIssue(
                CampusPublicationIssueKind.restricted,
              );
      });
    } catch (e) {
      if (!mounted || _closed || signal.isCancelled) return;
      setState(() {
        _permissionIssue = _permissionFailure(e);
      });
    } finally {
      if (mounted && !_closed && identical(_permissionRequest, signal)) {
        setState(() {
          _checking = false;
          _permissionRequest = null;
        });
      }
    }
  }

  String get _actionLabel => _reply
      ? '回复'
      : _draft.target!.isApplication
      ? '提交'
      : '发布';

  Future<void> _submit() async {
    if (!_canSubmit) return;
    CampusPublicationIntent intent;
    try {
      intent =
          _draft._attempt ??
          (_reply
              ? _repo.prepareReply(target: _draft.reply!, text: _draft.text)
              : _repo.preparePost(
                  target: _draft.target!,
                  text: _draft.text,
                  mediaIds: _draft.mediaIds,
                ));
    } catch (e) {
      setState(() {
        _draft._issue = _permissionFailure(e);
      });
      return;
    }
    final signal = _writeRequest = CampusCancellation();
    _draft._attempt = intent;
    _outcome?.dismiss();
    final verb = _actionLabel;
    final resultIntent = _reply
        ? SendOutcomeIntent.reply
        : _draft.target!.isApplication
        ? SendOutcomeIntent.applicationSubmit
        : SendOutcomeIntent.publish;
    final handle = _outcome = SendOutcomeHandle.begin(
      context,
      message: '正在加载',
      semanticLabel: '正在$verb',
      intent: resultIntent,
      localReceipt: true,
    );
    setState(() {
      _busy = true;
      _draft._issue = null;
    });
    final result = await _repo.execute(intent, cancellation: signal);
    if (!mounted ||
        _closed ||
        !_sameOwner ||
        !identical(_writeRequest, signal)) {
      handle?.dismiss();
      return;
    }
    final ack = result.ack;
    if (ack != null) {
      _completed = true;
      _focus.unfocus();
      _draft.clear();
      _outcome = null;
      setState(() {
        _busy = false;
        _writeRequest = null;
      });
      // ACK is typed, bound to the same authenticated intent, and actually
      // accepted by the service. Only here may success be presented.
      if (handle?.completeAndPop(context, ack, '$verb成功') != true &&
          (ModalRoute.isCurrentOf(context) ?? true)) {
        Navigator.of(context).pop(ack);
      }
      return;
    }
    final issue = result.issue!;
    setState(() {
      _busy = false;
      _writeRequest = null;
      _draft._issue = issue;
      // Old payload remains frozen only for uncertain network completion.
      // A definitive rejection allows the user to edit a new intent.
      if (!issue.ambiguous) _draft._attempt = null;
      if (issue.kind == CampusPublicationIssueKind.restricted) {
        _restrictions = null;
        _permissionIssue = issue;
      }
    });
    if (issue.ambiguous ||
        issue.kind == CampusPublicationIssueKind.authentication ||
        issue.kind == CampusPublicationIssueKind.unavailable) {
      // An unknown server outcome is not a fabricated failure. Keep the
      // draft and exact idempotency key, with a short retry action nearby.
      handle?.dismiss();
    } else {
      handle?.fail('$verb失败', semanticLabel: issue.message);
    }
  }

  Future<void> _selectAudience() async {
    if (!_editable ||
        _reply ||
        _draft.target!.kind == CampusAudienceKind.community)
      return;
    final p = CampusPalette.of(context);
    final value = await showModalBottomSheet<CampusPublishTarget>(
      context: context,
      backgroundColor: p.raisedSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final target in [
              const CampusPublishTarget.classRoom(),
              const CampusPublishTarget.wholeSchool(),
            ])
              ListTile(
                minTileHeight: 48,
                title: Text(target.isApplication ? '申请全校' : '本班'),
                trailing: _draft.target!.kind == target.kind
                    ? Icon(Icons.check, color: p.blue)
                    : null,
                onTap: () => Navigator.pop(c, target),
              ),
          ],
        ),
      ),
    );
    if (mounted && !_closed && value != null && _editable) {
      setState(() => _draft.selectAudience(value));
    }
  }

  @override
  void dispose() {
    _repo.session.removeListener(_sessionChanged);
    _permissionRequest?.cancel();
    _writeRequest?.cancel();
    if (!_completed) _outcome?.dismiss();
    // A write forcibly unmounted (e.g. router/account replacement) must
    // never erase a possibly accepted request while the same owner exists.
    if (_busy && _sameOwner && _draft._attempt != null) {
      _draft._issue = const CampusPublicationIssue(
        CampusPublicationIssueKind.unknown,
      );
    }
    _text.removeListener(_changed);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    if (_closed || !_sameOwner) {
      return Scaffold(
        backgroundColor: p.background,
        body: const Center(child: Text('请重新登录')),
      );
    }
    final issue = _draft._issue ?? _permissionIssue;
    final target = _draft.target;
    return PopScope(
      canPop: true,
      child: Scaffold(
        backgroundColor: p.background,
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 52,
                child: Row(
                  children: [
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.maybePop(context),
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      icon: const Icon(Icons.close_rounded),
                    ),
                    Expanded(
                      child: Text(
                        _reply ? '回复' : '发帖',
                        style: TextStyle(
                          color: p.primaryText,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          fontFamily: kXFont,
                          fontFamilyFallback: kXFontFallback,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: CdPill(
                        label:
                            !_busy &&
                                (_draft.unresolved ||
                                    _draft.issue?.kind ==
                                        CampusPublicationIssueKind.rejected)
                            ? '重试'
                            : _actionLabel,
                        // The actual central loading is the only pending
                        // indicator. Retain a disabled truthful action verb.
                        onTap: _canSubmit ? _submit : null,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (target != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed:
                                _editable &&
                                    target.kind != CampusAudienceKind.community
                                ? _selectAudience
                                : null,
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              foregroundColor: p.primaryText,
                              shape: const StadiumBorder(),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(switch (target.kind) {
                                  CampusAudienceKind.classRoom => '本班',
                                  CampusAudienceKind.wholeSchool => '申请全校',
                                  CampusAudienceKind.community => '社群',
                                }),
                                if (target.kind != CampusAudienceKind.community)
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 17,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      if (target?.isApplication == true)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            '通过审核后公开',
                            style: TextStyle(
                              color: p.secondaryText,
                              fontSize: 13,
                              fontFamily: kXFont,
                              fontFamilyFallback: kXFontFallback,
                            ),
                          ),
                        ),
                      ComposerInputGrowth(
                        controller: _text,
                        child: MotionTextField(
                          key: const ValueKey('server-publication-text'),
                          controller: _text,
                          focusNode: _focus,
                          readOnly: !_editable,
                          minLines: 1,
                          maxLines: null,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          cursorColor: p.blue,
                          style: TextStyle(
                            color: p.primaryText,
                            fontSize: 18,
                            height: 1.45,
                            fontFamily: kXFont,
                            fontFamilyFallback: kXFontFallback,
                          ),
                          decoration: InputDecoration(
                            isCollapsed: true,
                            contentPadding: EdgeInsets.zero,
                            filled: false,
                            border: InputBorder.none,
                            hintText: _reply ? '写下你的回复…' : '附中有什么新鲜事？',
                            hintStyle: TextStyle(color: p.secondaryText),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (!_reply && widget.attachmentBuilder != null)
                        widget.attachmentBuilder!(
                          context,
                          _draft.mediaIds,
                          _editable,
                          (ids) {
                            if (_editable && mounted)
                              setState(() => _draft.setMediaIds(ids));
                          },
                          (blocking) {
                            if (_editable &&
                                mounted &&
                                _draft.attachmentsPending != blocking) {
                              setState(
                                () => _draft.attachmentsPending = blocking,
                              );
                            }
                          },
                        ),
                      if (issue != null)
                        CampusPublicationIssueView(
                          key: const ValueKey('server-publication-issue'),
                          message: issue.message,
                          detail:
                              issue.kind ==
                                  CampusPublicationIssueKind.restricted
                              ? _restrictions?.reason
                              : null,
                          // A send retry already has one stable top action.
                          // Only a separate permission refresh gets a link.
                          action:
                              issue.ambiguous ||
                                  issue.kind ==
                                      CampusPublicationIssueKind.rejected
                              ? null
                              : '刷新',
                          onAction:
                              issue.ambiguous ||
                                  issue.kind ==
                                      CampusPublicationIssueKind.rejected
                              ? null
                              : (_checking ? null : _refreshPermissions),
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
}

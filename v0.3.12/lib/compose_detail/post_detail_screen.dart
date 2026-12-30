import 'package:tweaxy/widgets/motion/motion_frame_audit.dart';
import 'package:tweaxy/theme/forum_backdrop.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/media/attachment_feedback.dart';
import 'dart:math' as math;
import 'dart:async';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/media/gif_geometry.dart';
import 'package:tweaxy/media/gif_handoff.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/media/media_hero.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
// Campus discussion: show the actual audience once, then only authorized replies.

import 'package:flutter/material.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/data/models.dart' show ForumStore, Reply;
import 'package:tweaxy/widgets/visual/campus_restriction_notice.dart';
import 'package:tweaxy/widgets/visual/campus_spacing.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:flutter/services.dart';

import 'cd_common.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'cd_store.dart';
import 'cd_style.dart';
import 'discussion_motion.dart';
import 'package:tweaxy/media/photo_mosaic.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'package:tweaxy/widgets/motion/composer_input_growth.dart';
import 'package:tweaxy/widgets/motion/reaction_motion.dart';
import 'review_feedback.dart';
import 'reply_session.dart';
import 'compose_screen.dart';
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

part 'discussion_sheet.dart';

class PostDetailScreen extends StatefulWidget {
  const PostDetailScreen({
    super.key,
    required this.postId,
    this.focusReply = false,
    this.mediaHeroTag,
    this.videoHandoff,
  });

  final String postId;
  final PhotoHeroTag? mediaHeroTag;
  final ForumVideoHandoff? videoHandoff;

  /// Open with the reply bar focused (tapping the reply icon in the feed).
  final bool focusReply;

  static Future<void> open(
    BuildContext context,
    String postId, {
    bool focusReply = false,
    PhotoHeroTag? mediaHeroTag,
    ForumVideoAnchor? videoAnchor,
  }) async {
    if (focusReply && CdStore.of(context).canDiscuss(postId)) {
      final full = await _showDiscussionSheet(context, postId);
      if (!context.mounted ||
          full != true ||
          !CdStore.of(context).exists(postId))
        return;
    }
    if (!context.mounted || !CdStore.of(context).exists(postId)) return;
    final transfer = videoAnchor?.beginDetail(postId);
    final captured = mediaHeroTag?.inlineGif.capture();
    final seed = captured == null ? null : (GifFrameHandoff(captured)..claim());
    if (seed != null) mediaHeroTag!.detailGif = seed;
    try {
      final route = ForumMaterialPageRoute<void>(
        threadEntrance: true,
        allowSnapshotting: transfer == null && mediaHeroTag == null,
        retainMediaRouteTiming: transfer != null,
        allowIncomingTakeOver: transfer == null && mediaHeroTag == null,
        builder: (_) => PostDetailScreen(
          postId: postId,
          mediaHeroTag: mediaHeroTag,
          videoHandoff: transfer,
        ),
      );
      final trip = Navigator.of(context).push<void>(route);
      transfer?.observeRoute(route);
      await trip;
      if (transfer != null || seed != null) await route.completed;
    } finally {
      if (seed != null) {
        if (identical(mediaHeroTag?.detailGif, seed))
          mediaHeroTag!.detailGif = null;
        seed.dispose();
      }
      transfer?.finish();
    }
  }

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  CdReplySession? _session;
  CdReplySession get _editor => _session!;
  TextEditingController get _reply => _editor.controller;
  FocusNode get _focus => _editor.focus;
  final ScrollController _scroll = ScrollController();
  final GlobalKey _anchor = GlobalKey();
  String? _seen;
  DiscussionArrivalCue? _arrival;
  SendOutcomeHandle? _sendOutcome;
  int _locateEpoch = 0;
  int _sendLocateEpoch = 0;
  bool _wasSending = false;
  bool _expandedReply = false;
  final _scrolled = ValueNotifier<bool>(false);
  @override
  void initState() {
    super.initState();
    MotionFrameAudit.mark(NavigationFrame.thread);
    _scroll.addListener(() {
      final s = _scroll.offset > 0.5;
      _scrolled.value = s;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final store = CdStore.of(context);
      // This notification only increments the view count. Other screens
      // still receive it. The options sheet reads the current count on open.
      // Never swallow a nested change (including a permission revocation).
      _ownViewRevision = store.forum.changeRevision + 1;
      try {
        store.markViewed(widget.postId);
      } finally {
        _ownViewRevision = null;
      }
    });
    if (widget.focusReply) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  ForumStore? _observed;
  int? _ownViewRevision;

  void _postChanged() {
    if (_ownViewRevision != _observed!.changeRevision) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = CdStore.of(context).forum;
    if (!identical(_observed, store)) {
      _observed?.removeListener(_postChanged);
      _observed = store..addListener(_postChanged);
    }
    if (_session == null) {
      _session = CdReplySession(CdStore.of(context).forum, widget.postId);
      _seen = _editor.committedId;
      _editor.addListener(_changed);
    }
  }

  (bool, String?, String?)? _visibleState;

  void _changed() {
    if (!mounted) return;
    // A request to see the sent reply belongs to the moment of submission,
    // not the moment its disk acknowledgement eventually arrives.
    if (_editor.sending && !_wasSending) _sendLocateEpoch = _locateEpoch;
    _wasSending = _editor.sending;
    final id = _editor.committedId;
    if (_editor.phase == SendFeedbackPhase.ready &&
        _sendOutcome?.isTerminal == true) {
      _sendOutcome?.dismiss();
      _sendOutcome = null;
    }
    if (!_editor.allowed) {
      _sendOutcome?.dismiss();
      _sendOutcome = null;
      _arrival?.cancel();
      _arrival = null;
      _locateEpoch++;
    } else if (id != null && id != _seen && !_expandedReply) {
      _seen = id;
      _arrival?.cancel();
      final follow = _sendLocateEpoch == _locateEpoch;
      _arrival = follow ? DiscussionArrivalCue() : null;
      if (follow) {
        final epoch = ++_locateEpoch;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _editor.allowed && epoch == _locateEpoch) {
            unawaited(_locate(epoch));
          }
        });
      }
    }
    final state = (_editor.allowed, _editor.pendingId, _editor.committedId);
    if (state != _visibleState) {
      _visibleState = state;
      setState(() {});
    }
  }

  Future<void> _locate(int epoch) async {
    if (!_scroll.hasClients || epoch != _locateEpoch) return;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final target = _scroll.position.maxScrollExtent;
    if (reduced) {
      _scroll.jumpTo(target);
    } else {
      await _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 260),
        curve: SceneMotion.settle,
      );
    }
    if (!mounted ||
        !_editor.allowed ||
        epoch != _locateEpoch ||
        !_scroll.hasClients ||
        _scroll.position.isScrollingNotifier.value) {
      return;
    }
    final c = _anchor.currentContext;
    if (c != null) {
      // An existing final-height layout usually needs no second adjustment.
      // If a lazy row was just realized, reveal only the still-current end.
      await Scrollable.ensureVisible(
        c,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        curve: SceneMotion.settle,
        duration: reduced ? Duration.zero : const Duration(milliseconds: 150),
      );
    }
  }

  @override
  void dispose() {
    _sendOutcome?.dismiss();
    _arrival?.cancel();
    _observed?.removeListener(_postChanged);
    _session?.removeListener(_changed);
    _session?.dispose();
    _scroll.dispose();
    _scrolled.dispose();
    super.dispose();
  }

  Future<void> _sendReply(CdPost p) async {
    if (!_editor.canSend) return;
    final outcome = _sendOutcome = SendOutcomeHandle.begin(
      context,
      message: '正在本机保存…',
      deferLocalLoader: true,
      semanticLabel: '正在保存回复',
      intent: SendOutcomeIntent.reply,
    );
    final id = await _editor.send();
    if (!mounted || !_editor.allowed) {
      outcome?.dismiss();
      return;
    }
    if (id == null && CdStore.of(context).forum.saveOutcomeUncertain) {
      outcome?.dismiss();
      LocalReceipt.capture(context)?.show(
        ForumStore.storageUncertainEditorNotice,
        tone: LocalReceiptTone.error,
      );
      return;
    }
    if (id != null) {
      outcome?.succeed('已保存在本机', semanticLabel: '回复已保存在本机');
      HapticFeedback.lightImpact();
    } else {
      outcome?.fail(
        _editor.phase == SendFeedbackPhase.failed
            ? '保存失败 · 草稿已保留'
            : '回复未保存 · 当前受限',
      );
    }
  }

  Future<void> _expandReply(CdPost post) async {
    if (_expandedReply ||
        _editor.sending ||
        !_editor.allowed ||
        composerHasComposition(_reply))
      return;
    final restoreFocus = _focus.hasFocus;
    _expandedReply = true;
    _focus.unfocus();
    try {
      await ComposeScreen.open(
        context,
        replyTo: post,
        collapseToReply: true,
        onReplyCollapseSettled: restoreFocus
            ? () {
                if (mounted &&
                    !_expandedReply &&
                    _editor.allowed &&
                    (ModalRoute.isCurrentOf(context) ?? true)) {
                  _focus.requestFocus();
                }
              }
            : null,
      );
    } finally {
      if (mounted) {
        _expandedReply = false;
        // Actual Navigator pop-start returns the authoritative result.
        // Do not hold committed content or controls until the exit finishes.
        _changed();
        setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = CdStore.of(context).post(widget.postId);
    return Scaffold(
      backgroundColor: CdColors.of(context).palette.canvas,
      appBar: AppBar(
        backgroundColor: CdColors.of(context).bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: CdColors.of(context).text,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 4,
        title: Text('帖子', style: CdText.of(context).title),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0.6),
          child: ValueListenableBuilder<bool>(
            valueListenable: _scrolled,
            builder: (context, scrolled, _) => Container(
              height: 0.6,
              color: scrolled
                  ? CdColors.of(context).divider
                  : Colors.transparent,
            ),
          ),
        ),
      ),
      body: post == null
          ? Center(child: Text('这条帖子已不存在', style: CdText.of(context).muted))
          : _body(post),
    );
  }

  Widget _body(CdPost p) {
    final store = CdStore.of(context);
    final canDiscuss = store.canDiscuss(p.id) && _editor.allowed;
    var replies = canDiscuss ? store.replyRows(p.id) : const <Reply>[];
    final pending = _editor.pendingId;
    final held = _expandedReply ? _editor.committedId : null;
    if (canDiscuss && (pending != null || (held != null && held != _seen))) {
      // Use a filtered copy only during the send/expanded-editor handoff.
      replies = replies
          .where((r) => r.id != pending && (r.id != held || held == _seen))
          .toList(growable: false);
    }
    late final replyIndexes = <String, int>{
      for (var i = 0; i < replies.length; i++) replies[i].id: i + 2,
    };
    return Column(
      children: <Widget>[
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => _focus.unfocus(),
            child: NotificationListener<ScrollStartNotification>(
              onNotification: (notification) {
                // A real reader's drag wins over the automatic scroll
                // following a just-committed reply.
                if (notification.depth == 0 &&
                    notification.dragDetails != null) {
                  _locateEpoch++;
                }
                return false;
              },
              child: ListView.builder(
                cacheExtent: 8,
                controller: _scroll,
                padding: EdgeInsets.zero,
                itemCount:
                    2 + (canDiscuss && replies.isEmpty ? 1 : replies.length),
                findChildIndexCallback: (key) =>
                    key is ValueKey<String> ? replyIndexes[key.value] : null,
                itemBuilder: (c, i) {
                  if (i == 0) {
                    return _Header(
                      post: p,
                      pendingReply: _editor.pendingId != null,
                      onReply: () => _focus.requestFocus(),
                      mediaHeroTag: widget.mediaHeroTag,
                      videoHandoff: widget.videoHandoff,
                    );
                  }
                  if (!canDiscuss) {
                    // No class-comment count, author, body or empty-thread prompt
                    // may be rendered for a reader from another class.
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(
                        CdDims.sidePad,
                        CampusSpacing.inset,
                        CdDims.sidePad,
                        CampusSpacing.related,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.lock_outline,
                            size: 16,
                            color: CdColors.of(context).muted,
                          ),
                          const SizedBox(width: CampusSpacing.micro),
                          Expanded(
                            child: Text(
                              '班内讨论仅原班可见',
                              style: CdText.of(context).muted,
                            ),
                          ),
                        ],
                      ),
                    );
                  }
                  if (i == 1) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(
                        CdDims.sidePad,
                        CampusSpacing.inset,
                        CdDims.sidePad,
                        CampusSpacing.micro,
                      ),
                      child: Row(
                        children: [
                          Text(
                            p.board == null ? '群组讨论' : '班内讨论',
                            style: CdText.of(
                              context,
                            ).name.copyWith(fontSize: 17),
                          ),
                          if (replies.isNotEmpty) ...[
                            const SizedBox(width: CampusSpacing.related),
                            DiscussionValue(
                              value: cdCount(replies.length),
                              style: CdText.of(context).muted,
                            ),
                          ],
                        ],
                      ),
                    );
                  }
                  if (replies.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: CampusSpacing.section,
                      ),
                      child: const Center(child: CdEmptyDiscussion()),
                    );
                  }
                  final r = store.reply(replies[i - 2]);
                  return _ReplyTile(
                    key: ValueKey(r.id),
                    reply: r,
                    cue: r.id == _seen ? _arrival : null,
                    endAnchor: r.id == _seen ? _anchor : null,
                  );
                },
              ),
            ),
          ),
        ),
        if (canDiscuss)
          ListenableBuilder(
            listenable: _editor,
            builder: (context, _) => _ReplyBar(
              controller: _reply,
              focus: _focus,
              sending: _editor.sending,
              phase: _editor.phase,
              notice: _editor.notice,
              restriction: store.forum.campusRestriction,
              storageUncertain: store.forum.saveOutcomeUncertain,
              restrictionUpdates: store.listenable,
              readRestriction: () => store.forum.campusRestriction,
              onSend: () => _sendReply(p),
              onExpand: () => _expandReply(p),
            ),
          ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.post,
    required this.onReply,
    this.mediaHeroTag,
    this.videoHandoff,
    this.pendingReply = false,
  });
  final bool pendingReply;
  final CdPost post;
  final PhotoHeroTag? mediaHeroTag;
  final ForumVideoHandoff? videoHandoff;
  final VoidCallback onReply;

  Widget _photo(BuildContext context, String path) => GifGeometryBuilder(
    source: path,
    builder: (context, wholeGif, naturalAspect) {
      if (!wholeGif) return _stillPhoto(context, path);
      final provider = localMediaProvider(path);
      final owner = context.getInheritedWidgetOfExactType<ForumScope>()?.store;
      final session = owner?.campusSession;
      bool allowed() {
        final actual = context
            .getInheritedWidgetOfExactType<ForumScope>()
            ?.store;
        return identical(actual, owner) &&
            owner != null &&
            identical(owner.campusSession, session) &&
            !owner.hidden.contains(post.id) &&
            (owner.postById(post.id)?.images.contains(path) ?? false);
      }

      final tag = mediaHeroTag;
      final matches = tag?.source == provider;
      if (matches && naturalAspect != null) tag!.naturalAspect = naturalAspect;
      return LayoutBuilder(
        builder: (context, constraints) {
          final size = gifPreviewSize(constraints.maxWidth, 510, naturalAspect);
          return Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: MediaPhotoAnchor(
                image: provider,
                radius: CdDims.imageRadius,
                maxHeight: size.height,
                fit: BoxFit.contain,
                sharedTag: matches ? tag : null,
                captureNaturalAspect: false,
                authority: publicPostPhotoAuthority(context, post.id, path),
                onOpen: (tag) => XImageViewer.open(
                  context,
                  images: [path],
                  postId: post.id,
                  heroTag: tag,
                ),
                child: CdMedia(
                  path,
                  maxHeight: size.height,
                  imageChild: BoundedPhoto(
                    image: provider,
                    fit: BoxFit.contain,
                    width: size.width,
                    height: size.height,
                    openingGif: matches ? tag!.detailGif : null,
                    retainAuthorizedGifFrameWhileCovered: owner != null,
                    gifAuthorization: owner,
                    gifAllowed: owner == null ? null : allowed,
                    errorBuilder: (c, __, ___) => Center(
                      child: Text('图片读取失败', style: CdText.of(c).small),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );

  Widget _stillPhoto(BuildContext context, String path) {
    final provider = localMediaProvider(path);
    final tag = mediaHeroTag;
    final matches = tag?.source == provider;
    final aspect = matches ? tag?.naturalAspect : null;
    Widget anchor(double maxHeight) => MediaPhotoAnchor(
      image: provider,
      radius: CdDims.imageRadius,
      maxHeight: maxHeight,
      sharedTag: matches ? tag : null,
      authority: publicPostPhotoAuthority(context, post.id, path),
      onOpen: (tag) => XImageViewer.open(
        context,
        images: [path],
        postId: post.id,
        heroTag: tag,
      ),
      child: CdMedia(
        path,
        maxHeight: maxHeight,
        imageChild: aspect == null
            ? null
            : MediaArrivalPhoto(
                image: provider,
                preview: tag!.thumbnail,
                errorBuilder: (c, __, ___) =>
                    Center(child: Text('图片读取失败', style: CdText.of(c).small)),
              ),
      ),
    );
    // A cached thumbnail determines the real aspect before route push. Reserve
    // the destination geometry even while its new-size decode is pending.
    if (aspect == null || !aspect.isFinite || aspect <= 0) return anchor(510);
    return LayoutBuilder(
      builder: (_, constraints) {
        final width = constraints.maxWidth;
        final height = math.min(510.0, width / aspect);
        return SizedBox(width: width, height: height, child: anchor(height));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = post;
    final store = CdStore.of(context);
    final mine = store.isMine(p.id);
    final school = store.canShare(p.id);
    final canDiscuss = store.canDiscuss(p.id);
    final audience = store.audience(p.id);
    final roomyIdentity =
        MediaQuery.sizeOf(context).width < 340 ||
        MediaQuery.textScalerOf(context).scale(16) > 22;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        CdDims.sidePad,
        CampusSpacing.related,
        CdDims.sidePad,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (roomyIdentity)
            // On narrow / large-text reading surfaces the real identity is
            // more important than squeezing actions into its name row.
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _AuthorLink(author: p.author, child: CdAvatar(p.author)),
                    const SizedBox(width: CampusSpacing.related),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: _AuthorLink(
                                  author: p.author,
                                  child: Text(
                                    p.author.name,
                                    style: CdText.of(context).identity,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              CampusIdentityBadge(authorId: p.author.id),
                            ],
                          ),
                          const SizedBox(height: CampusSpacing.micro),
                          Tooltip(
                            message: cdStamp(p.at),
                            child: Text(
                              '· ${p.ago}',
                              style: CdText.of(context).small,
                            ),
                          ),
                          if (audience.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: CampusSpacing.micro,
                              ),
                              child: DiscussionAudience(
                                label: audience,
                                public: school,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (!mine) _FollowButton(userId: p.author.id),
                    IconButton(
                      tooltip: '更多',
                      onPressed: () => _more(context, p),
                      icon: Icon(
                        Icons.more_vert,
                        color: CdColors.of(context).muted,
                        size: 20,
                      ),
                      constraints: const BoxConstraints(
                        minWidth: CampusSpacing.minTouch,
                        minHeight: CampusSpacing.minTouch,
                      ),
                      visualDensity: VisualDensity.standard,
                    ),
                  ],
                ),
              ],
            )
          else
            Row(
              children: <Widget>[
                _AuthorLink(author: p.author, child: CdAvatar(p.author)),
                const SizedBox(width: CampusSpacing.related),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: _AuthorLink(
                              author: p.author,
                              child: Text(
                                p.author.name,
                                style: CdText.of(context).identity,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          CampusIdentityBadge(authorId: p.author.id),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Tooltip(
                              message: cdStamp(p.at),
                              child: Text(
                                '· ${p.ago}',
                                style: CdText.of(context).small,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (audience.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(
                            top: CampusSpacing.micro,
                          ),
                          child: DiscussionAudience(
                            label: audience,
                            public: school,
                          ),
                        ),
                    ],
                  ),
                ),
                if (!mine) _FollowButton(userId: p.author.id),
                IconButton(
                  tooltip: '更多',
                  onPressed: () => _more(context, p),
                  icon: Icon(
                    Icons.more_vert,
                    color: CdColors.of(context).muted,
                    size: 20,
                  ),
                  constraints: const BoxConstraints(
                    minWidth: CampusSpacing.minTouch,
                    minHeight: CampusSpacing.minTouch,
                  ),
                  visualDensity: VisualDensity.standard,
                ),
              ],
            ),
          if (p.text.isNotEmpty) ...[
            const SizedBox(height: CampusSpacing.inset),
            if (store.canCopy(p.id))
              SelectableText(p.text, style: CdText.of(context).detailBody)
            else
              Text(p.text, style: CdText.of(context).detailBody),
          ],
          if (p.photos.length > 1) ...<Widget>[
            const SizedBox(height: CampusSpacing.related),
            ForumPhotoMosaic(
              sources: p.photos,
              firstTag: mediaHeroTag,
              authorityFor: (source) =>
                  publicPostPhotoAuthority(context, p.id, source),
              maxHeight: 390,
              onOpen: (index, tag) => XImageViewer.open(
                context,
                images: p.photos,
                postId: p.id,
                initialIndex: index,
                heroTag: tag,
              ),
            ),
          ] else if (p.image != null) ...<Widget>[
            const SizedBox(height: CampusSpacing.related),
            _photo(context, p.image!),
          ],
          if (p.videoFile != null) ...<Widget>[
            const SizedBox(height: CampusSpacing.related),
            InlineForumVideo(
              key: ValueKey('detail-video-${p.id}'),
              filePath: p.videoFile!,
              postId: p.id,
              inDetail: true,
              detailHandoff: videoHandoff,
            ),
          ],
          for (final file in p.files) ...[
            const SizedBox(height: CampusSpacing.related),
            ForumFileCard(
              name: file.name,
              bytes: file.bytes,
              onSave: () => showAttachmentExport(
                context,
                name: file.name,
                mime: file.mime,
                bytes: file.bytes,
                path: file.path,
                authorization: store.listenable,
                allowed: () =>
                    store.post(p.id)?.files.any((f) => f.path == file.path) ??
                    false,
              ),
            ),
          ],
          const SizedBox(height: CampusSpacing.micro),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceAround,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (canDiscuss)
                  _Act(
                    icon: Icons.chat_bubble_outline_rounded,
                    label: cdCount(
                      math.max(0, p.replies - (pendingReply ? 1 : 0)),
                    ),
                    tooltip: '回复',
                    onTap: onReply,
                  ),
                if (store.canRepost(p.id))
                  _Act(
                    icon: Icons.repeat_rounded,
                    label: cdCount(p.reposts),
                    tooltip: p.reposted ? '取消转发' : '转发',
                    active: p.reposted,
                    activeColor: CdColors.of(context).repost,
                    onTap: () {
                      if (!store.canRepost(p.id)) return;
                      final on = store.toggleRepost(p.id);
                      if (on != null) cdToast(context, on ? '你已转发' : '已取消转发');
                    },
                  ),
                _Act(
                  key: const ValueKey('detail-like'),
                  reaction: _DiscussionReaction.heart,
                  realCount: p.likes,
                  icon: Icons.favorite_border,
                  label: cdCount(p.likes),
                  tooltip: p.liked ? '取消喜欢' : '喜欢',
                  active: p.liked,
                  activeColor: CdColors.of(context).like,
                  onTap: () => store.toggleLike(p.id),
                ),
                _Act(
                  key: const ValueKey('detail-bookmark'),
                  reaction: _DiscussionReaction.bookmark,
                  icon: Icons.bookmark_border,
                  tooltip: p.bookmarked ? '取消收藏' : '收藏',
                  active: p.bookmarked,
                  activeColor: CdColors.of(context).blue,
                  onTap: () {
                    final on = store.toggleBookmark(p.id);
                    if (on != null) cdToast(context, on ? '已收藏' : '已移出收藏');
                  },
                ),
                if (school)
                  _Act(
                    icon: Icons.ios_share,
                    tooltip: '分享',
                    onTap: () => store.share(p.id),
                  ),
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 0.6,
            color: CdColors.of(context).divider,
          ),
        ],
      ),
    );
  }

  static void _more(BuildContext context, CdPost original) {
    final p = CdStore.of(context).post(original.id);
    if (p == null) return;
    showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: SceneMotion.sheet(context),
      backgroundColor: CdColors.of(context).sheet,
      barrierColor: CdColors.of(context).sheetScrim,
      shape: CdColors.of(context).sheetShape,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  CampusSpacing.inset,
                  20,
                  CampusSpacing.micro,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('帖子选项', style: CdText.of(context).title),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.schedule),
                title: Text(cdStamp(p.at)),
                subtitle: p.views > 0 ? Text('${cdCount(p.views)} 浏览') : null,
              ),
              if (CdStore.of(context).canCopy(p.id))
                ListTile(
                  leading: Icon(
                    Icons.copy_rounded,
                    color: CdColors.of(context).text,
                  ),
                  title: Text(
                    '复制文字',
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: CdColors.of(context).text,
                    ),
                  ),
                  onTap: () {
                    final store = CdStore.of(context);
                    final current = store.post(p.id);
                    if (current != null && store.canCopy(p.id)) {
                      Clipboard.setData(ClipboardData(text: current.text));
                    }
                    Navigator.pop(c);
                  },
                ),
              if (p.board != null)
                ListTile(
                  leading: const Icon(Icons.flag_outlined),
                  title: Text(
                    CdStore.of(context).canAppeal(p.id)
                        ? '本机记录复核申请'
                        : '本机标记待复核',
                  ),
                  onTap: () {
                    final store = CdStore.of(context);
                    final appeal = store.canAppeal(p.id);
                    Navigator.pop(c);
                    unawaited(
                      presentLocalReviewFeedback(
                        context,
                        store.forum,
                        p.id,
                        appeal: appeal,
                      ),
                    );
                  },
                ),
              if (CdStore.of(context).canShare(p.id))
                ListTile(
                  leading: Icon(
                    Icons.ios_share,
                    color: CdColors.of(context).text,
                  ),
                  title: Text(
                    '分享帖子',
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: CdColors.of(context).text,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(c);
                    CdStore.of(context).share(p.id);
                  },
                ),
              if (CdStore.of(context).isMine(p.id))
                ListTile(
                  leading: Icon(
                    Icons.delete_outline,
                    color: CdColors.of(context).error,
                  ),
                  title: Text(
                    '删除帖子',
                    style: TextStyle(color: CdColors.of(context).error),
                  ),
                  onTap: () {
                    Navigator.pop(c);
                    _confirmDelete(
                      context,
                      '删除这条帖子？',
                      () => CdStore.of(context).deletePost(p.id),
                    );
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _FollowButton extends StatelessWidget {
  const _FollowButton({required this.userId});
  final String userId;

  @override
  Widget build(BuildContext context) {
    final store = CdStore.of(context);
    final on = store.isFollowing(userId);
    final allowed = on || store.forum.allowsCampusAction(CampusAction.follow);
    final button = TextButton(
      onPressed: allowed ? () => store.toggleFollow(userId) : null,
      style: TextButton.styleFrom(
        foregroundColor: on
            ? CdColors.of(context).muted
            : CdColors.of(context).blue,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        minimumSize: const Size(CampusSpacing.minTouch, CampusSpacing.minTouch),
      ),
      child: Text(on ? '已关注' : '关注'),
    );
    return allowed ? button : Tooltip(message: '当前关注受限', child: button);
  }
}

enum _DiscussionReaction { heart, bookmark }

class _Act extends StatelessWidget {
  const _Act({
    super.key,
    this.reaction,
    this.realCount,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.activeColor,
    this.tooltip,
    this.label,
    this.size = 22,
  });
  final _DiscussionReaction? reaction;
  final int? realCount;
  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final Color? activeColor;
  final String? label, tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = active
        ? (activeColor ?? CdColors.of(context).blue)
        : CdColors.of(context).muted;
    final button = Tooltip(
      message: tooltip ?? '喜欢',
      child: ShellContact(
        radius: 20,
        feedbackInsets: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        scale: .96,
        child: InkResponse(
          onTap: onTap,
          radius: 24,
          containedInkWell: true,
          customBorder: const StadiumBorder(),
          highlightColor: Colors.transparent,
          splashColor: Colors.transparent,
          child: Container(
            constraints: const BoxConstraints(
              minWidth: CampusSpacing.minTouch,
              minHeight: CampusSpacing.minTouch,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: CampusSpacing.related,
              vertical: CampusSpacing.related,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (reaction != null)
                  ReactionGlyph(
                    active: active,
                    bookmark: reaction == _DiscussionReaction.bookmark,
                    trailingCount:
                        reaction == _DiscussionReaction.heart &&
                        (realCount ?? 0) > 0,
                    size: size,
                    neutral: CdColors.of(context).muted,
                    accent: activeColor ?? CdColors.of(context).blue,
                  )
                else
                  Icon(icon, size: size, color: color),
                if (label != null && label!.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 4),
                  if (reaction == _DiscussionReaction.heart &&
                      realCount != null)
                    ReactionCount(
                      count: realCount!,
                      style: TextStyle(
                        fontFamily: kXFont,
                        fontFamilyFallback: kXFontFallback,
                        color: color,
                        fontSize: 13,
                      ),
                    )
                  else
                    DiscussionValue(
                      value: label!,
                      style: TextStyle(
                        fontFamily: kXFont,
                        fontFamilyFallback: kXFontFallback,
                        color: color,
                        fontSize: 13,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    // The model already owns the real authorization and toggle; expose its
    // actual current state rather than the in-flight paint progress.
    return reaction == null
        ? button
        : Semantics(
            container: true,
            button: true,
            toggled: active,
            label: [
              tooltip ?? '喜欢',
              if (label != null && label!.isNotEmpty) label!,
            ].join('，'),
            onTap: onTap,
            excludeSemantics: true,
            child: button,
          );
  }
}

class _ReplyTile extends StatelessWidget {
  const _ReplyTile({super.key, required this.reply, this.cue, this.endAnchor});
  final CdReply reply;
  final DiscussionArrivalCue? cue;
  final GlobalKey? endAnchor;

  @override
  Widget build(BuildContext context) {
    final r = reply;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        CdDims.sidePad,
        CampusSpacing.related,
        CdDims.sidePad,
        CampusSpacing.micro,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _AuthorLink(author: r.author, child: CdAvatar(r.author, size: 36)),
          const SizedBox(width: CampusSpacing.related),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                DiscussionArrival(
                  key: ValueKey('reply-arrival-${r.id}'),
                  cue: cue,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: _AuthorLink(
                              author: r.author,
                              child: Text(
                                r.author.name,
                                style: CdText.of(context).identity,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          CampusIdentityBadge(authorId: r.author.id, size: 15),
                          Flexible(
                            child: Text(
                              ' · ${r.ago}',
                              style: CdText.of(context).muted,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(r.text, style: CdText.of(context).body),
                    ],
                  ),
                ),
                Row(
                  children: <Widget>[
                    if (r.author.isMe)
                      IconButton(
                        tooltip: '删除回复',
                        constraints: const BoxConstraints(
                          minWidth: CampusSpacing.minTouch,
                          minHeight: CampusSpacing.minTouch,
                        ),
                        visualDensity: VisualDensity.standard,
                        icon: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: CdColors.of(context).muted,
                        ),
                        onPressed: () => _confirmDelete(
                          context,
                          '删除这条回复？',
                          () => CdStore.of(context).deleteReply(r.id),
                        ),
                      ),

                    _Act(
                      key: ValueKey('reply-like-${r.id}'),
                      reaction: _DiscussionReaction.heart,
                      realCount: r.likes,
                      icon: Icons.favorite_border,
                      tooltip: r.liked ? '取消喜欢' : '喜欢',
                      size: 18,
                      active: r.liked,
                      activeColor: CdColors.of(context).like,
                      label: cdCount(r.likes),
                      onTap: () => CdStore.of(context).toggleReplyLike(r.id),
                    ),
                    const Spacer(),
                  ],
                ),
                // Never re-key the actual reply tile just to locate its end.
                if (endAnchor != null) SizedBox(key: endAnchor, height: 0),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReplyBar extends StatelessWidget {
  const _ReplyBar({
    required this.controller,
    required this.focus,
    required this.sending,
    required this.phase,
    required this.onSend,
    required this.onExpand,
    this.notice,
    this.surface,
    this.restriction,
    this.storageUncertain = false,
    this.restrictionUpdates,
    this.readRestriction,
  });
  final Color? surface;
  final CampusRestriction? restriction;
  final bool storageUncertain;
  final Listenable? restrictionUpdates;
  final CampusRestriction? Function()? readRestriction;
  final TextEditingController controller;
  final FocusNode focus;
  final bool sending;
  final SendFeedbackPhase phase;
  final VoidCallback onSend, onExpand;
  final String? notice;
  @override
  Widget build(BuildContext context) {
    final len = controller.text.characters.length;
    final restricted = restriction?.denies(CampusAction.replyPost) ?? false;
    final can =
        !sending &&
        !restricted &&
        !storageUncertain &&
        !composerHasComposition(controller) &&
        controller.text.trim().isNotEmpty &&
        len <= CdDims.charLimit;
    final c = CdColors.of(context);
    final currentPhase = sending
        ? SendFeedbackPhase.saving
        : restricted || storageUncertain || phase == SendFeedbackPhase.saved
        ? SendFeedbackPhase.ready
        : phase;
    final remaining =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final maxLines =
        remaining < 350 || MediaQuery.textScalerOf(context).scale(16) > 22
        ? 2
        : 4;
    final p = c.palette;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final composing = composerHasComposition(controller);
    final radius = p.minimal ? 12.0 : 24.0;
    return ColoredBox(
      color: surface ?? p.canvas,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DiscussionResize(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (restricted)
                      CampusRestrictionNotice(
                        restriction: restriction,
                        action: CampusAction.replyPost,
                        compact: true,
                        preservesDraft: true,
                        updates: restrictionUpdates,
                        readCurrent: readRestriction,
                      ),
                    notice == null ||
                            restricted ||
                            currentPhase != SendFeedbackPhase.failed
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(
                              CampusSpacing.inset,
                              CampusSpacing.micro,
                              CampusSpacing.inset,
                              CampusSpacing.micro,
                            ),
                            child: Semantics(
                              liveRegion: true,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: DiscussionValue(
                                  value: notice!,
                                  style: CdText.of(context).muted.copyWith(
                                    // The center X is the primary failure mark;
                                    // the persistent local note remains readable
                                    // without a third full red surface.
                                    color: c.muted,
                                    fontSize:
                                        currentPhase == SendFeedbackPhase.failed
                                        ? 13
                                        : 15,
                                  ),
                                ),
                              ),
                            ),
                          ),
                    len > CdDims.charLimit - CdDims.ringWarnAt
                        ? Padding(
                            padding: const EdgeInsets.only(
                              right: 48,
                              bottom: 4,
                            ),
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: CdCharRing(length: len),
                            ),
                          )
                        : const SizedBox(width: double.infinity),
                  ],
                ),
              ),
              // One native editor and two 48 dp targets share a single
              // surface. The success overlay is the only success receipt.
              AnimatedContainer(
                key: const ValueKey('discussion-input-outline'),
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 175),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: focus.hasFocus
                      ? Color.lerp(
                          p.field,
                          p.selectionAccent,
                          p.soft ? .12 : .055,
                        )
                      : p.field,
                  borderRadius: BorderRadius.circular(radius),
                  boxShadow: p.soft && focus.hasFocus
                      ? [
                          BoxShadow(
                            color: p.selectionAccent.withValues(alpha: .12),
                            blurRadius: 12,
                          ),
                        ]
                      : const [],
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(
                    color: focus.hasFocus
                        ? p.selectionAccent.withValues(alpha: .62)
                        : p.divider.withValues(alpha: .52),
                    width: .85,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: '全屏回复',
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      visualDensity: VisualDensity.standard,
                      onPressed: sending || composing ? null : onExpand,
                      icon: Icon(
                        Icons.open_in_full_rounded,
                        color: c.muted,
                        size: 18,
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        onTap: focus.requestFocus,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Center(
                            heightFactor: 1,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              child: ComposerInputGrowth(
                                controller: controller,
                                child: MotionTextField(
                                  key: const ValueKey('discussion-input'),
                                  controller: controller,
                                  focusNode: focus,
                                  maxLines: maxLines,
                                  minLines: 1,
                                  keyboardType: TextInputType.multiline,
                                  cursorColor: p.selectionAccent,
                                  cursorRadius: const Radius.circular(2),
                                  textAlignVertical: TextAlignVertical.center,
                                  style: CdText.of(context).body,
                                  textInputAction: TextInputAction.newline,
                                  decoration: InputDecoration(
                                    isCollapsed: true,
                                    contentPadding: EdgeInsets.zero,
                                    filled: false,
                                    border: InputBorder.none,
                                    hintText: '写下你的回复…',
                                    hintStyle: CdText.of(
                                      context,
                                    ).body.copyWith(color: c.muted),
                                    hintMaxLines: 1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: can || sending
                          ? null
                          : () {
                              if (!restricted && !storageUncertain)
                                focus.requestFocus();
                              LocalReceipt.capture(context)?.show(
                                storageUncertain
                                    ? ForumStore.storageUncertainEditorNotice
                                    : restricted
                                    ? '当前回复受限'
                                    : composing
                                    ? '请先确认输入法选词'
                                    : len > CdDims.charLimit
                                    ? '回复超出字数限制'
                                    : '请输入回复',
                              );
                            },
                      child: SendFeedbackButton(
                        phase: currentPhase,
                        onPressed: can ? onSend : null,
                        tooltip: '保存回复',
                        diameter: 34,
                        animatePending: false,
                        color: c.actionFill,
                        idleColor: p.secondaryText,
                        errorColor: c.error,
                      ),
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
}

Future<void> _confirmDelete(
  BuildContext context,
  String title,
  Future<bool> Function() remove,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: const Text('删除后无法恢复。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: Text(
            '删除',
            style: TextStyle(color: CdColors.of(context).error),
          ),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final saved = await remove();
  if (context.mounted) cdToast(context, saved ? '已删除' : '删除未保存，请重试');
}

class _AuthorLink extends StatelessWidget {
  const _AuthorLink({required this.author, required this.child});
  final CdUser author;
  final Widget child;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      borderRadius: BorderRadius.circular(15),
      onTap: () => Navigator.pushNamed(
        context,
        AppRoutes.profile,
        arguments: ProfileArgs(handle: author.id),
      ),
      child: child,
    ),
  );
}

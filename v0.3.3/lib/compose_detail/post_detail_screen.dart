import 'package:tweaxy/media/attachment_feedback.dart';
import 'dart:math' as math;
import 'dart:async';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/media/media_hero.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
// Campus discussion: show the actual audience once, then only authorized replies.

import 'package:flutter/material.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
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
    try {
      final route = ForumMaterialPageRoute<void>(
        allowSnapshotting: transfer == null,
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
      if (transfer != null) await route.completed;
    } finally {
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
  bool _scrolled = false;
  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final s = _scroll.offset > 0.5;
      if (s != _scrolled) setState(() => _scrolled = s);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) CdStore.of(context).markViewed(widget.postId);
    });
    if (widget.focusReply) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_session == null) {
      _session = CdReplySession(CdStore.of(context).forum, widget.postId);
      _seen = _editor.committedId;
      _editor.addListener(_changed);
    }
  }

  void _changed() {
    if (!mounted) return;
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
    } else if (id != null && id != _seen) {
      _seen = id;
      _arrival?.cancel();
      _arrival = DiscussionArrivalCue();
      final epoch = ++_locateEpoch;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _editor.allowed && epoch == _locateEpoch) {
          unawaited(_locate(epoch));
        }
      });
    }
    setState(() {});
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
    _session?.removeListener(_changed);
    _session?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _sendReply(CdPost p) async {
    if (!_editor.canSend) return;
    final outcome = _sendOutcome = SendOutcomeHandle.begin(
      context,
      message: '正在本机保存…',
      semanticLabel: '正在保存回复',
      intent: SendOutcomeIntent.reply,
    );
    final id = await _editor.send();
    if (!mounted || !_editor.allowed) {
      outcome?.dismiss();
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CdStore.of(context).listenable,
      builder: (context, _) {
        final post = CdStore.of(context).post(widget.postId);
        return Scaffold(
          backgroundColor: CdColors.of(context).bg,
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
              child: Container(
                height: 0.6,
                color: _scrolled
                    ? CdColors.of(context).divider
                    : Colors.transparent,
              ),
            ),
          ),
          body: post == null
              ? Center(child: Text('这条帖子已不存在', style: CdText.of(context).muted))
              : _body(post),
        );
      },
    );
  }

  Widget _body(CdPost p) {
    final store = CdStore.of(context);
    final canDiscuss = store.canDiscuss(p.id) && _editor.allowed;
    final replies = canDiscuss
        ? store.replies(p.id).where((r) => r.id != _editor.pendingId).toList()
        : const <CdReply>[];
    final replyIndexes = <String, int>{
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
                if (notification.dragDetails != null) _locateEpoch++;
                return false;
              },
              child: ListView.builder(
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
                  final r = replies[i - 2];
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
          _ReplyBar(
            controller: _reply,
            focus: _focus,
            sending: _editor.sending,
            phase: _editor.phase,
            notice: _editor.notice,
            restriction: store.forum.campusRestriction,
            restrictionUpdates: store.listenable,
            readRestriction: () => store.forum.campusRestriction,
            onSend: () => _sendReply(p),
            onExpand: () async {
              if (_editor.sending) return;
              _focus.unfocus();
              final draft = _reply.text;
              final published = await ComposeScreen.open(
                context,
                replyTo: p,
                initialText: draft,
              );
              if (published && mounted && _reply.text == draft) _reply.clear();
            },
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

  Widget _photo(BuildContext context, String path) {
    final provider = localMediaProvider(path);
    final tag = mediaHeroTag;
    final matches = tag?.source == provider;
    final aspect = matches ? tag?.naturalAspect : null;
    Widget anchor(double maxHeight) => MediaPhotoAnchor(
      image: provider,
      radius: CdDims.imageRadius,
      maxHeight: maxHeight,
      sharedTag: matches ? tag : null,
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
                    CdAvatar(p.author),
                    const SizedBox(width: CampusSpacing.related),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  p.author.name,
                                  style: CdText.of(context).name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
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
                CdAvatar(p.author),
                const SizedBox(width: CampusSpacing.related),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              p.author.name,
                              style: CdText.of(context).name,
                              overflow: TextOverflow.ellipsis,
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

  static void _more(BuildContext context, CdPost p) {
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
    required this.icon,
    required this.onTap,
    this.active = false,
    this.activeColor,
    this.tooltip,
    this.label,
    this.size = 22,
  });
  final _DiscussionReaction? reaction;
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
                    size: size,
                    neutral: CdColors.of(context).muted,
                    accent: activeColor ?? CdColors.of(context).blue,
                  )
                else
                  Icon(icon, size: size, color: color),
                if (label != null && label!.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 4),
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
          CdAvatar(r.author, size: 36),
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
                            child: Text(
                              r.author.name,
                              style: CdText.of(context).name,
                              overflow: TextOverflow.ellipsis,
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
    this.restrictionUpdates,
    this.readRestriction,
  });
  final Color? surface;
  final CampusRestriction? restriction;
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
        !composerHasComposition(controller) &&
        controller.text.trim().isNotEmpty &&
        len <= CdDims.charLimit;
    final c = CdColors.of(context);
    final currentPhase = sending
        ? SendFeedbackPhase.saving
        : restricted || (phase == SendFeedbackPhase.saved && can)
        ? SendFeedbackPhase.ready
        : phase;
    final remaining =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final maxLines =
        remaining < 350 || MediaQuery.textScalerOf(context).scale(16) > 22
        ? 2
        : 4;
    // Match the visible capsule to the real text line, while its 48dp
    // transparent target and bottom anchor remain stable across Enter.
    final oneLine = MediaQuery.textScalerOf(context).scale(16) * 1.45 + 8;
    final bottomGap = math.max(5.0, (48 - oneLine) / 2);
    return Container(
      decoration: BoxDecoration(
        color: surface ?? c.bg,
        border: Border(top: BorderSide(color: c.divider, width: .6)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            CampusSpacing.related,
            CampusSpacing.micro,
            CampusSpacing.related,
            CampusSpacing.micro,
          ),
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
                    notice == null || restricted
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
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: '全屏回复',
                    constraints: const BoxConstraints(
                      minWidth: CampusSpacing.minTouch,
                      minHeight: CampusSpacing.minTouch,
                    ),
                    visualDensity: VisualDensity.standard,
                    onPressed: sending || composerHasComposition(controller)
                        ? null
                        : onExpand,
                    icon: Icon(Icons.open_in_full, color: c.muted, size: 20),
                  ),
                  Expanded(
                    // The visual outline is compact; the entire 48dp slot
                    // still focuses the real native field on a tap.
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: focus.requestFocus,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          heightFactor: 1,
                          child: Padding(
                            padding: EdgeInsets.only(top: 5, bottom: bottomGap),
                            child: SizedBox(
                              width: double.infinity,
                              child: CdInputFrame(
                                key: const ValueKey('discussion-input-outline'),
                                focus: focus,
                                radius: 18,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                child: ComposerInputGrowth(
                                  controller: controller,
                                  child: MotionTextField(
                                    key: const ValueKey('discussion-input'),
                                    controller: controller,
                                    focusNode: focus,
                                    maxLines: maxLines,
                                    minLines: 1,
                                    keyboardType: TextInputType.multiline,
                                    cursorColor: c.blue,
                                    style: CdText.of(context).body,
                                    textInputAction: TextInputAction.newline,
                                    decoration: InputDecoration(
                                      isCollapsed: true,
                                      contentPadding: EdgeInsets.zero,
                                      filled: false,
                                      border: InputBorder.none,
                                      hintText: '写下你的回复…',
                                      hintStyle: CdText.of(context).muted,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SendFeedbackButton(
                    phase: currentPhase,
                    onPressed: can ? onSend : null,
                    tooltip: '保存回复',
                    animatePending: false,
                    color: c.text,
                    idleColor: c.muted,
                    errorColor: c.error,
                  ),
                ],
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

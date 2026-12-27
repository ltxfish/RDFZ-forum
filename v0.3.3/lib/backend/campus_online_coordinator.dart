import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:tweaxy/direct_messages/server_direct_pages.dart';
import 'package:tweaxy/media/attachment_feedback.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/pages/campus_community_page.dart';
import 'package:tweaxy/settings/campus_service_status_page.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/pull_motion_scope.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';

import 'campus_authorized_media.dart';
import 'campus_authorized_file.dart';
import 'campus_backend.dart';
import 'campus_community_repository.dart';
import 'campus_feed_repository.dart';
import 'campus_media_repository.dart';
import 'campus_native_attachment.dart';
import 'campus_online_feed_page.dart';
import 'campus_online_home.dart';
import 'campus_online_profile.dart';
import 'campus_publication_page.dart';
import 'campus_publication_repository.dart';
import 'campus_server_replies.dart';

/// Only mounted after verified authentication. Repositories, drafts, and
/// temporary media are scoped to this exact session epoch and never reach a
/// fixture account or survive logout into another account.
class CampusOnlineCoordinator extends StatefulWidget {
  const CampusOnlineCoordinator({super.key, required this.session});
  final CampusSessionController session;
  @override
  State<CampusOnlineCoordinator> createState() =>
      _CampusOnlineCoordinatorState();
}

class _CampusOnlineCoordinatorState extends State<CampusOnlineCoordinator> {
  final _codec = const ProposedCampusFeedCodec();
  late final CampusFeedRepository _feed = CampusFeedRepository(
    session: widget.session,
    codec: _codec,
  );
  late final CampusPublicationRepository _publication =
      CampusPublicationRepository(widget.session, codec: _codec);
  late final CampusCommunityRepository _community = CampusCommunityRepository(
    widget.session,
  );
  late final CampusMediaRepository _media = CampusMediaRepository(
    widget.session,
  );
  late final int _epoch = widget.session.epoch;
  final _drafts = <String, CampusServerPublicationDraft>{};
  final _attachments = <String, _DraftAttachmentState>{};
  final _profilePicks = <String, _DraftAttachmentState>{};
  CampusFeedScope _activeScope = const CampusFeedScope(
    CampusFeedKind.recommended,
  );
  bool get _authorized =>
      widget.session.isCurrent(_epoch) && widget.session.session != null;

  @override
  void dispose() {
    _feed.dispose();
    for (final draft in _drafts.values) draft.clear();
    for (final state in [..._attachments.values, ..._profilePicks.values])
      state.clear();
    super.dispose();
  }

  Widget _profileImage(BuildContext context, String id, BoxFit fit) =>
      CampusAuthorizedImage.fromId(
        session: widget.session,
        mediaId: id,
        fit: fit,
        allowed: () => _authorized,
        accessChanges: widget.session,
      );

  Widget _postMedia(
    BuildContext context,
    CampusPostProjection post,
    CampusFeedScope scope,
  ) {
    bool allowed(String mediaId) {
      if (!_authorized) return false;
      final current = _feed.post(scope, post.id);
      return current != null &&
          current.access.read &&
          current.media.any((media) => media.id == mediaId);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final media in post.media)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: switch (media.kind) {
              CampusMediaKind.image || CampusMediaKind.gif => ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: (media.aspect ?? 16 / 9)
                      .clamp(.5, 3.0)
                      .toDouble(),
                  child: CampusAuthorizedImage.fromId(
                    session: widget.session,
                    mediaId: media.id,
                    fit: BoxFit.contain,
                    allowed: () => allowed(media.id),
                    accessChanges: _feed,
                  ),
                ),
              ),
              CampusMediaKind.video => ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CampusAuthorizedVideo(
                  session: widget.session,
                  mediaId: media.id,
                  aspectRatio: media.aspect ?? 16 / 9,
                  allowed: () => allowed(media.id),
                  accessChanges: _feed,
                ),
              ),
              CampusMediaKind.file => CampusAuthorizedFile(
                session: widget.session,
                mediaId: media.id,
                name: media.name,
                allowed: () => allowed(media.id),
                accessChanges: _feed,
              ),
            },
          ),
      ],
    );
  }

  CampusFeedScope _scope(String channel) =>
      CampusFeedScope(CampusFeedKind.values.byName(channel));
  Widget _feedPage(
    BuildContext context,
    CampusFeedScope scope, {
    ScrollController? controller,
    bool active = true,
  }) => CampusOnlineFeedPage(
    repository: _feed,
    scope: scope,
    controller: controller,
    active: active,
    onOpenPost: (post) => _openPost(context, post.id),
    onOpenProfile: (id) => _openProfile(context, id),
    mediaBuilder: (context, post) => _postMedia(context, post, scope),
  );

  Future<void> _openPost(BuildContext context, String id) async {
    if (!_authorized) return;
    await Navigator.of(context).push(
      ForumMaterialPageRoute<void>(
        builder: (_) => _OnlinePostDetail(
          repository: _feed,
          publication: _publication,
          id: id,
          mediaBuilder: (context, post) =>
              _postMedia(context, post, CampusFeedRepository.detailScope(id)),
          openProfile: _openProfile,
          replyDraft: (post) => _drafts.putIfAbsent(
            'reply:${post.id}',
            () => CampusServerPublicationDraft.reply(CampusReplyTarget(post)),
          ),
          onPublication: (_) {
            /* the detail component refreshes its own server read */
          },
        ),
      ),
    );
  }

  Widget _follow(BuildContext context, Map<String, Object?> raw) {
    final data = raw['profile'];
    if (data is! Map) return const SizedBox.shrink();
    CampusAuthorProjection author;
    try {
      author = _codec.decodeAuthor(Map<String, Object?>.from(data));
    } on CampusApiFailure {
      return const SizedBox.shrink();
    }
    return _RemoteFollowButton(repository: _feed, author: author);
  }

  Future<String?> _pickProfile(BuildContext context, String slot) async {
    if (!_authorized) return null;
    final owner = widget.session.session!.memberId;
    final purpose = slot == 'cover' ? 'banner' : slot;
    final state = _profilePicks.putIfAbsent(purpose, _DraftAttachmentState.new);
    final signal = CampusCancellation();
    state.signal = signal;
    final progress = AttachmentImportController();
    try {
      state.candidate ??= await pickCampusProfilePhoto(
        context,
        widget.session,
        progress: progress,
        cancellation: signal,
      );
      if (state.candidate == null) return null;
      state.mutationId ??= newCampusMutationId();
      final ref = await _media.upload(
        state.candidate!,
        purpose: CampusUploadPurpose.profile,
        targetId: owner,
        profileSlot: purpose,
        mutationId: state.mutationId!,
        cancellation: signal,
      );
      if (!_authorized || signal.isCancelled) return null;
      await state.clear();
      return ref.id;
    } finally {
      progress.dispose();
    }
  }

  Widget _profile(BuildContext context, String id, {bool embedded = false}) =>
      CampusOnlineProfilePage(
        session: widget.session,
        memberId: id,
        embedded: embedded,
        imageBuilder: _profileImage,
        pickImage: _pickProfile,
        onEditorClosed: () {
          for (final state in _profilePicks.values) unawaited(state.clear());
          _profilePicks.clear();
        },
        followBuilder: _follow,
        onMessage: () => Navigator.of(context).push(
          ForumMaterialPageRoute<void>(
            builder: (_) => ServerDirectMessagesPage(
              controller: widget.session,
              peerId: id,
            ),
          ),
        ),
        postsBuilder: (context, id) => _feedPage(
          context,
          CampusFeedScope(CampusFeedKind.profile, resourceId: id),
        ),
      );

  Future<void> _openProfile(BuildContext context, String id) async {
    if (!_authorized) return;
    await Navigator.of(context).push(
      ForumMaterialPageRoute<void>(builder: (context) => _profile(context, id)),
    );
  }

  Future<void> _openCommunity(BuildContext context, String id) async {
    if (!_authorized) return;
    await Navigator.of(context).push(
      ForumMaterialPageRoute<void>(
        builder: (_) => CampusCommunityDetailPage(
          repository: _community,
          communityId: id,
          onOpenPost: (context, post) => _openPost(context, post.id),
          onCompose: (context, id) => _compose(context, community: id),
        ),
      ),
    );
  }

  Future<void> _compose(BuildContext context, {String? community}) async {
    if (!_authorized) return;
    final key = community == null ? 'post' : 'community:$community';
    final draft = _drafts.putIfAbsent(
      key,
      () => CampusServerPublicationDraft.post(
        target: community == null
            ? const CampusPublishTarget.classRoom()
            : CampusPublishTarget.community(community),
      ),
    );
    final state = _attachments.putIfAbsent(key, _DraftAttachmentState.new);
    final result = await CampusServerComposePage.open(
      context,
      repository: _publication,
      draft: draft,
      attachmentBuilder: (context, ids, editable, finalized, blocking) =>
          _RemoteAttachmentTray(
            session: widget.session,
            state: state,
            media: _media,
            ids: ids,
            editable: editable,
            finalized: finalized,
            blocking: blocking,
            targetId: community,
          ),
    );
    if (result != null && _authorized) {
      await state.clear();
      state.uploaded.clear();
      // Server controls the resulting order, visibility, and arrival marker.
      await _feed.refresh(
        community == null
            ? _activeScope
            : CampusFeedScope(CampusFeedKind.community, resourceId: community),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session.session;
    if (!_authorized || session == null) return const SizedBox.shrink();
    return CampusOnlineHome(
      session: widget.session,
      feedBuilder: (context, channel, controller, active) {
        final scope = _scope(channel);
        if (active) _activeScope = scope;
        return _feedPage(
          context,
          scope,
          controller: controller,
          active: active,
        );
      },
      openPost: _openPost,
      openProfile: _openProfile,
      openCommunity: _openCommunity,
      onCompose: (context) => _compose(context),
      communityBuilder: (context) => CampusCommunityPage(
        onOpenPost: (context, post) => _openPost(context, post.id),
        onCompose: (context, id) => _compose(context, community: id),
      ),
      messagesBuilder: (_) =>
          ServerDirectMessagesPage(controller: widget.session),
      profileBuilder: (context) =>
          _profile(context, session.memberId, embedded: true),
      serviceBuilder: (_) => const CampusServiceStatusPage(),
    );
  }
}

class _OnlinePostDetail extends StatefulWidget {
  const _OnlinePostDetail({
    required this.repository,
    required this.publication,
    required this.id,
    required this.mediaBuilder,
    required this.openProfile,
    required this.replyDraft,
    required this.onPublication,
  });
  final CampusFeedRepository repository;
  final CampusPublicationRepository publication;
  final String id;
  final CampusOnlineMediaBuilder mediaBuilder;
  final CampusOpenEntity openProfile;
  final CampusServerPublicationDraft Function(CampusPostProjection) replyDraft;
  final ValueChanged<CampusPublicationAck> onPublication;
  @override
  State<_OnlinePostDetail> createState() => _OnlinePostDetailState();
}

class _OnlinePostDetailState extends State<_OnlinePostDetail> {
  CampusFeedScope get _scope => CampusFeedRepository.detailScope(widget.id);
  bool _loading = true;
  String? _error;
  @override
  void initState() {
    super.initState();
    // A detail request publishes a shared repository loading state.
    // Start after this route's first build, so the old mounted feed is not
    // marked dirty while its sibling route is being constructed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _load({bool propagate = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.repository.getPostDetail(widget.id);
    } on CampusApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
      if (propagate) rethrow;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('帖子')),
      body: ListenableBuilder(
        listenable: widget.repository,
        builder: (context, _) {
          final post = widget.repository.post(_scope, widget.id);
          if (post == null)
            return Center(
              child: _loading
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _error ?? '内容不可用',
                          style: TextStyle(color: p.secondaryText),
                        ),
                        TextButton(onPressed: _load, child: const Text('重试')),
                      ],
                    ),
            );
          return XPullToRefresh(
            onRefresh: () => _load(propagate: true),
            child: Builder(
              builder: (context) => ListView(
                physics: PullPocketPhysics(
                  parent: const AlwaysScrollableScrollPhysics(),
                  consumeReverse: PullMotionScope.scopeOf(
                    context,
                  )?.consumeReverse,
                ),
                children: [
                  CampusOnlinePostCard(
                    repository: widget.repository,
                    scope: _scope,
                    postId: widget.id,
                    onOpenProfile: (id) => widget.openProfile(context, id),
                    mediaBuilder: widget.mediaBuilder,
                  ),
                  if (post.access.readReplies)
                    CampusServerReplies(
                      repository: widget.publication,
                      post: post,
                      replyDraft: widget.replyDraft(post),
                      onPublication: (ack) {
                        widget.onPublication(ack);
                        unawaited(_load());
                      },
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RemoteFollowButton extends StatefulWidget {
  const _RemoteFollowButton({required this.repository, required this.author});
  final CampusFeedRepository repository;
  final CampusAuthorProjection author;
  @override
  State<_RemoteFollowButton> createState() => _RemoteFollowButtonState();
}

class _RemoteFollowButtonState extends State<_RemoteFollowButton> {
  @override
  void initState() {
    super.initState();
    _observe();
  }

  @override
  void didUpdateWidget(covariant _RemoteFollowButton old) {
    super.didUpdateWidget(old);
    if (old.author.following.revision != widget.author.following.revision ||
        old.author.id != widget.author.id ||
        old.author.canFollow != widget.author.canFollow ||
        old.author.canUnfollow != widget.author.canUnfollow)
      _observe();
  }

  void _observe() {
    final author = widget.author;
    final epoch = widget.repository.session.epoch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.repository.observeProfileAuthor(author, epoch: epoch);
    });
  }

  @override
  void dispose() {
    final repository = widget.repository;
    final id = widget.author.id;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => repository.forgetProfileAuthor(id),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.repository,
    builder: (context, _) {
      final repo = widget.repository;
      final author = repo.profileAuthor(widget.author.id) ?? widget.author;
      final uncertain = repo.isUncertain(
        CampusFeedMutationKind.following,
        author.id,
      );
      final pending = repo.pendingDesired(
        CampusFeedMutationKind.following,
        author.id,
      );
      final active = pending ?? author.following.active;
      final can = active ? author.canUnfollow : author.canFollow;
      final scope = CampusFeedScope(
        CampusFeedKind.profile,
        resourceId: author.id,
      );
      final p = CampusPalette.of(context);
      return OutlinedButton(
        onPressed: can
            ? () async {
                final result = uncertain
                    ? await repo.retryMutation(
                        CampusFeedMutationKind.following,
                        author.id,
                      )
                    : await repo.mutate(
                        scope,
                        CampusFeedMutationKind.following,
                        author.id,
                        !active,
                      );
                if (mounted && result.status == CampusMutationStatus.rejected)
                  LocalReceipt.capture(context)?.show('操作失败');
              }
            : null,
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          foregroundColor: p.primaryText,
          minimumSize: const Size(76, 48),
        ),
        child: Text(
          uncertain
              ? '待确认'
              : pending != null
              ? '正在加载'
              : author.following.active
              ? '已关注'
              : '关注',
        ),
      );
    },
  );
}

class _DraftAttachmentState {
  CampusUploadCandidate? candidate;
  final uploaded = <String, CampusMediaRef>{};
  String? mutationId;
  CampusCancellation? signal;
  Future<void> clear() async {
    signal?.cancel();
    signal = null;
    final previous = candidate;
    candidate = null;
    mutationId = null;
    if (previous != null)
      try {
        await previous.discard();
      } catch (_) {}
  }
}

class _RemoteAttachmentTray extends StatefulWidget {
  const _RemoteAttachmentTray({
    required this.session,
    required this.state,
    required this.media,
    required this.ids,
    required this.editable,
    required this.finalized,
    required this.blocking,
    this.targetId,
  });
  final CampusSessionController session;
  final _DraftAttachmentState state;
  final CampusMediaRepository media;
  final List<String> ids;
  final bool editable;
  final ValueChanged<List<String>> finalized;
  final ValueChanged<bool> blocking;
  final String? targetId;
  @override
  State<_RemoteAttachmentTray> createState() => _RemoteAttachmentTrayState();
}

class _RemoteAttachmentTrayState extends State<_RemoteAttachmentTray> {
  final _import = AttachmentImportController();
  bool _busy = false;
  String? _error;
  CampusTransferProgress? _progress;
  bool get _blocked => _busy || widget.state.candidate != null;
  void _updateBlock() => widget.blocking(_blocked);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateBlock();
    });
  }

  Future<void> _pick(AttachmentKind kind) async {
    if (_blocked || !widget.editable) return;
    final signal = CampusCancellation();
    widget.state.signal = signal;
    setState(() {
      _busy = true;
      _error = null;
    });
    _updateBlock();
    try {
      final selected = await pickCampusForumAttachment(
        widget.session,
        kind,
        progress: _import,
        cancellation: signal,
      );
      if (!mounted || signal.isCancelled) {
        await selected?.discard();
        return;
      }
      widget.state.candidate = selected;
      widget.state.mutationId = selected == null ? null : newCampusMutationId();
      if (selected != null) await _upload(signal);
    } on CampusApiFailure catch (error) {
      if (mounted && !signal.isCancelled)
        setState(() => _error = error.message);
    } catch (_) {
      if (mounted && !signal.isCancelled) setState(() => _error = '选择附件失败');
    } finally {
      if (mounted &&
          (identical(widget.state.signal, signal) ||
              widget.state.signal == null)) {
        setState(() => _busy = false);
        _updateBlock();
      }
    }
  }

  Future<void> _retry() async {
    if (_busy || !widget.editable || widget.state.candidate == null) return;
    final signal = CampusCancellation();
    widget.state.signal = signal;
    setState(() {
      _busy = true;
      _error = null;
    });
    _updateBlock();
    try {
      await _upload(signal);
    } on CampusApiFailure catch (error) {
      if (mounted && !signal.isCancelled)
        setState(() => _error = error.message);
    } catch (_) {
      if (mounted && !signal.isCancelled) setState(() => _error = '上传失败');
    } finally {
      if (mounted &&
          (identical(widget.state.signal, signal) ||
              widget.state.signal == null)) {
        setState(() => _busy = false);
        _updateBlock();
      }
    }
  }

  Future<void> _upload(CampusCancellation signal) async {
    final candidate = widget.state.candidate!;
    final ref = await widget.media.upload(
      candidate,
      purpose: CampusUploadPurpose.post,
      targetId: widget.targetId,
      mutationId: widget.state.mutationId!,
      cancellation: signal,
      onProgress: (value) {
        if (mounted && !signal.isCancelled) setState(() => _progress = value);
      },
    );
    if (!mounted || signal.isCancelled) return;
    // One finalized media ID becomes visible only after verified upload receipt.
    widget.state.uploaded[ref.id] = ref;
    widget.finalized([...widget.ids, ref.id]);
    await widget.state.clear();
    if (mounted) setState(() => _progress = null);
  }

  @override
  void dispose() {
    widget.state.signal?.cancel();
    _import.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.ids.isNotEmpty)
          for (final id in widget.ids)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  if (widget.state.uploaded[id]?.kind == AttachmentKind.photo)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: CampusAuthorizedImage.fromId(
                        session: widget.session,
                        mediaId: id,
                        width: 64,
                        height: 64,
                        fit: BoxFit.cover,
                      ),
                    )
                  else
                    Icon(
                      widget.state.uploaded[id]?.kind == AttachmentKind.video
                          ? Icons.videocam_outlined
                          : Icons.attach_file,
                      color: p.secondaryText,
                      size: 22,
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.state.uploaded[id]?.name ?? '附件',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ShellContact(
                    radius: 18,
                    feedbackSize: const Size.square(36),
                    scale: 1,
                    child: IconButton(
                      tooltip: '移除附件',
                      onPressed: widget.editable && !_busy
                          ? () {
                              widget.state.uploaded.remove(id);
                              widget.finalized([...widget.ids]..remove(id));
                            }
                          : null,
                      splashColor: Colors.transparent,
                      highlightColor: Colors.transparent,
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ),
                ],
              ),
            ),
        if (widget.state.candidate != null)
          Row(
            children: [
              if (widget.state.candidate!.kind == AttachmentKind.photo) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: BoundedPhoto(
                    image: FileImage(File(widget.state.candidate!.previewPath)),
                    width: 64,
                    height: 64,
                    fit: BoxFit.cover,
                    animateGif: false,
                    showGifControls: false,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  widget.state.candidate!.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (!_busy)
                TextButton(
                  onPressed: widget.editable ? _retry : null,
                  child: const Text('重试'),
                ),
              IconButton(
                tooltip: _busy ? '取消上传' : '移除附件',
                onPressed: () async {
                  await widget.state.clear();
                  if (mounted) {
                    setState(() {
                      _progress = null;
                      _busy = false;
                      _error = null;
                    });
                    _updateBlock();
                  }
                },
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        AttachmentImportStatus(controller: _import),
        if (_busy && _progress != null)
          LinearProgressIndicator(value: _progress!.fraction, minHeight: 2),
        if (_error != null)
          Text(_error!, style: TextStyle(color: p.secondaryText)),
        if (widget.ids.length < 8)
          Wrap(
            children: [
              for (final item in [
                (AttachmentKind.photo, Icons.image_outlined, '图片'),
                (AttachmentKind.video, Icons.videocam_outlined, '视频'),
                (AttachmentKind.file, Icons.attach_file_rounded, '文件'),
              ])
                ShellContact(
                  radius: 18,
                  feedbackInsets: const EdgeInsets.symmetric(vertical: 6),
                  scale: 1,
                  child: TextButton.icon(
                    onPressed: widget.editable && !_blocked
                        ? () => _pick(item.$1)
                        : null,
                    style: TextButton.styleFrom(
                      foregroundColor: p.primaryText,
                      minimumSize: const Size(48, 48),
                      shape: const StadiumBorder(),
                      overlayColor: Colors.transparent,
                    ),
                    icon: Icon(item.$2, size: 20),
                    label: Text(item.$3),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

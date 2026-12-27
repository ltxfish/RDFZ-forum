import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/feed_arrival.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/pull_motion_scope.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/post_tile.dart';

import 'campus_backend.dart';
import 'campus_feed_repository.dart';

typedef CampusOnlineMediaBuilder =
    Widget Function(BuildContext context, CampusPostProjection post);

/// The production timeline deliberately bypasses legacy seeded ForumStore.
/// Scope and controller belong to the authenticated shell. All action
/// callbacks resolve a fresh permitted projection again immediately.
class CampusOnlineFeedPage extends StatefulWidget {
  const CampusOnlineFeedPage({
    super.key,
    required this.repository,
    required this.scope,
    required this.onOpenPost,
    required this.onOpenProfile,
    this.mediaBuilder,
    this.controller,
    this.padding = EdgeInsets.zero,
    this.active = true,
  });
  final CampusFeedRepository repository;
  final CampusFeedScope scope;
  final ValueChanged<CampusPostProjection> onOpenPost;
  final ValueChanged<String> onOpenProfile;
  final CampusOnlineMediaBuilder? mediaBuilder;
  final ScrollController? controller;
  final EdgeInsets padding;
  final bool active;
  @override
  State<CampusOnlineFeedPage> createState() => _CampusOnlineFeedPageState();
}

class _CampusOnlineFeedPageState extends State<CampusOnlineFeedPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _own = ScrollController(
    initialScrollOffset: widget.repository.readingPixels(widget.scope),
    keepScrollOffset: false,
  );
  ScrollController get _scroll => widget.controller ?? _own;
  CampusFeedSnapshot _state = const CampusFeedSnapshot();
  List<CampusPostProjection> _display = const [];
  int _pending = 0;
  FeedArrivalClock? _arrival;
  bool _routeVisible = false;
  bool _requestedMore = false;
  bool _loadingScheduled = false;
  bool get _atTop => !_scroll.hasClients || !_scroll.position.hasPixels
      ? widget.repository.readingPixels(widget.scope) <= 1
      : _scroll.offset <= _scroll.position.minScrollExtent + 1;
  bool get _visible =>
      widget.active &&
      _routeVisible &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);

  @override
  void initState() {
    super.initState();
    widget.repository.addListener(_changed);
    _scroll.addListener(_scrolled);
    WidgetsBinding.instance.addObserver(this);
    _state = widget.repository.state(widget.scope);
    _restoreReading();
    // Historical or unseen off-route events are only a baseline on mount.
    widget.repository.consumeArrivals(
      widget.scope,
      _state.arrivals.map((a) => a.sequence),
    );
    _scheduleFirst();
  }

  void _scheduleFirst() {
    if (_loadingScheduled ||
        !widget.active ||
        _state.loaded ||
        _state.loading != null)
      return;
    _loadingScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadingScheduled = false;
      if (mounted && widget.active && !_state.loaded && _state.loading == null)
        unawaited(_first());
    });
  }

  Future<void> _first() async {
    try {
      await widget.repository.loadFirst(widget.scope);
    } on CampusApiFailure {
      /* real state owns retry */
    }
  }

  Future<void> _refresh() async {
    await widget.repository.refresh(widget.scope);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeVisible =
        TickerMode.of(context) &&
        !MediaQuery.disableAnimationsOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (!_visible) _arrival?.cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_visible) _arrival?.cancel();
  }

  @override
  void didUpdateWidget(covariant CampusOnlineFeedPage old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      (old.controller ?? _own).removeListener(_scrolled);
      _scroll.addListener(_scrolled);
    }
    if (old.repository != widget.repository || old.scope != widget.scope) {
      if (old.repository != widget.repository) {
        old.repository.removeListener(_changed);
        widget.repository.addListener(_changed);
      }
      _arrival?.cancel();
      _pending = 0;
      _state = widget.repository.state(widget.scope);
      _restoreReading();
      widget.repository.consumeArrivals(
        widget.scope,
        _state.arrivals.map((a) => a.sequence),
      );
      _scheduleFirst();
    }
    if (!widget.active) _arrival?.cancel();
    if (!old.active && widget.active) _scheduleFirst();
  }

  void _restoreReading() {
    final prior = widget.repository.readingIds(widget.scope);
    final index = _prefixBefore(_state.posts, prior);
    _pending = widget.repository.readingPixels(widget.scope) > 1 ? index : 0;
    _display = _pending > 0 ? _state.posts.sublist(_pending) : _state.posts;
  }

  int _prefixBefore(List<CampusPostProjection> all, List<String> prior) {
    if (prior.isEmpty || all.isEmpty) return 0;
    final index = all.indexWhere((p) => p.id == prior.first);
    if (index <= 0 || index + prior.length > all.length) return 0;
    for (var k = 0; k < prior.length; k++) {
      if (all[index + k].id != prior[k]) return 0;
    }
    return index;
  }

  void _remember() {
    if (_scroll.hasClients && _scroll.position.hasContentDimensions) {
      widget.repository.recordReading(
        widget.scope,
        _display.map((p) => p.id),
        _scroll.offset,
      );
    }
  }

  /// For a pure prepend (including a simultaneous tail append), preserve
  /// the existing reader coordinate and previously visible row identities.
  /// Never hold old projection objects: permission changes/deletions and
  /// updated reaction fields are immediately sourced from the current page.
  int _leadingWhileReading(List<CampusPostProjection> all) => _atTop
      ? 0
      : _prefixBefore(all, _display.map((p) => p.id).toList(growable: false));

  void _changed() {
    if (!mounted) return;
    final next = widget.repository.state(widget.scope);
    final leading = _leadingWhileReading(next.posts);
    final display = leading > 0 ? next.posts.sublist(leading) : next.posts;
    final priorIds = _display.map((p) => p.id).toSet();
    if (!_visible ||
        !_atTop ||
        display.isEmpty ||
        !widget.repository.authorized) {
      _arrival?.cancel();
    } else {
      final cues = next.arrivals
          .where(
            (a) => !priorIds.contains(a.id) && display.any((p) => p.id == a.id),
          )
          .map((a) => a.id);
      if (cues.isNotEmpty) (_arrival ??= FeedArrivalClock(this)).announce(cues);
    }
    widget.repository.consumeArrivals(
      widget.scope,
      next.arrivals.map((a) => a.sequence),
    );
    setState(() {
      _state = next;
      _pending = leading;
      _display = display;
    });
    _remember();
  }

  void _scrolled() {
    if (!mounted || !_scroll.hasClients) return;
    if (!_atTop) _arrival?.cancel();
    if (_pending > 0 && _atTop) {
      setState(() {
        _display = _state.posts;
        _pending = 0;
      });
    }
    _remember();
    final pos = _scroll.position;
    if (widget.active &&
        pos.hasContentDimensions &&
        pos.extentAfter < 400 &&
        _state.hasMore &&
        _state.loading == null &&
        _state.failure == null &&
        !_requestedMore &&
        pos.isScrollingNotifier.value) {
      _requestedMore = true;
      unawaited(_more());
    }
  }

  Future<void> _retryFeed() async {
    try {
      await _refresh();
    } on CampusApiFailure {
      /* visible current error */
    }
  }

  Future<void> _more() async {
    try {
      await widget.repository.loadMore(widget.scope);
    } on CampusApiFailure {
      /* inline retry */
    } finally {
      _requestedMore = false;
    }
  }

  @override
  void dispose() {
    _remember();
    widget.repository.removeListener(_changed);
    _scroll.removeListener(_scrolled);
    WidgetsBinding.instance.removeObserver(this);
    _arrival?.dispose();
    _own.dispose();
    super.dispose();
  }

  Widget _row(BuildContext context, CampusPostProjection p) =>
      CampusOnlinePostCard(
        key: ValueKey('server-post-${p.id}'),
        repository: widget.repository,
        scope: widget.scope,
        postId: p.id,
        onOpenProfile: widget.onOpenProfile,
        onOpenPost: widget.onOpenPost,
        mediaBuilder: widget.mediaBuilder,
        active: widget.active,
        arrivalSignal: _arrival?.signalFor(p.id),
        listen: false,
      );

  Widget _message(
    BuildContext context, {
    required String text,
    VoidCallback? retry,
    bool loading = false,
  }) {
    final p = CampusPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading && !MediaQuery.disableAnimationsOf(context))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 1.9,
                  color: p.link,
                ),
              ),
            ),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: p.secondaryText,
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              fontSize: 15,
            ),
          ),
          if (retry != null)
            TextButton(
              onPressed: retry,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: const Text('重试'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.repository.authorized) return const SizedBox.shrink();
    final indexes = {
      for (var i = 0; i < _display.length; i++)
        'server-post-${_display[i].id}': i,
    };
    final footer =
        _state.loading == CampusFeedReadKind.append ||
        _state.failure != null ||
        _state.hasMore;
    return XPullToRefresh(
      onRefresh: _refresh,
      child: Builder(
        builder: (ctx) {
          final pull = PullMotionScope.scopeOf(ctx);
          final physics = PullPocketPhysics(
            parent: const AlwaysScrollableScrollPhysics(),
            consumeReverse: pull?.consumeReverse,
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              if (_display.isEmpty)
                ListView(
                  controller: _scroll,
                  physics: physics,
                  padding: widget.padding,
                  children: [
                    _message(
                      ctx,
                      text:
                          _state.failure?.message ??
                          (_state.loaded ? '暂无动态' : '正在加载'),
                      retry: _state.failure != null
                          ? () => unawaited(_retryFeed())
                          : null,
                      loading: !_state.loaded && _state.failure == null,
                    ),
                  ],
                )
              else
                ListView.builder(
                  key: PageStorageKey(widget.scope),
                  controller: _scroll,
                  physics: physics,
                  padding: widget.padding,
                  itemCount: _display.length + (footer ? 1 : 0),
                  findChildIndexCallback: (key) =>
                      key is ValueKey<String> ? indexes[key.value] : null,
                  itemBuilder: (ctx, i) => i < _display.length
                      ? _row(ctx, _display[i])
                      : _state.loading == CampusFeedReadKind.append
                      ? _message(ctx, text: '正在加载', loading: true)
                      : _state.failure != null
                      ? _message(
                          ctx,
                          text: _state.failure!.message,
                          retry: () => unawaited(_retryFeed()),
                        )
                      : Center(
                          child: TextButton(
                            onPressed: () => unawaited(_more()),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            child: const Text('加载更多'),
                          ),
                        ),
                ),
              NewPostsPill(
                visible: _pending > 0,
                label: '查看更新',
                top: widget.padding.top,
                onTap: () => unawaited(
                  ScrollToTop.animate(
                    _scroll,
                    reduced: MediaQuery.disableAnimationsOf(context),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Shared authenticated post card. Detail pages render the same controlled
/// counters, permissions, server ACK cue and menu as the timeline without
/// embedding another scroll view or entering the legacy ForumStore.
class CampusOnlinePostCard extends StatefulWidget {
  const CampusOnlinePostCard({
    super.key,
    required this.repository,
    required this.scope,
    required this.postId,
    required this.onOpenProfile,
    this.onOpenPost,
    this.onOpenReplies,
    this.mediaBuilder,
    this.active = true,
    this.showDivider = true,
    this.listen = true,
    this.arrivalSignal,
  });
  final CampusFeedRepository repository;
  final CampusFeedScope scope;
  final String postId;
  final ValueChanged<String> onOpenProfile;
  final ValueChanged<CampusPostProjection>? onOpenPost;
  final VoidCallback? onOpenReplies;
  final CampusOnlineMediaBuilder? mediaBuilder;
  final bool active, showDivider, listen;
  final ValueListenable<double>? arrivalSignal;
  @override
  State<CampusOnlinePostCard> createState() => _CampusOnlinePostCardState();
}

class _CampusOnlinePostCardState extends State<CampusOnlinePostCard> {
  @override
  Widget build(BuildContext context) {
    Widget current(BuildContext context) {
      final p = widget.repository.post(widget.scope, widget.postId);
      if (p == null) return const SizedBox.shrink();
      return _row(context, p);
    }

    return widget.listen
        ? ListenableBuilder(
            listenable: widget.repository,
            builder: (ctx, _) => current(ctx),
          )
        : current(context);
  }

  void _open(String id) {
    final p = widget.repository.post(widget.scope, id);
    if (p != null && widget.active) widget.onOpenPost?.call(p);
  }

  Future<void> _mutate(
    String id,
    CampusFeedMutationKind kind,
    bool desired,
  ) async {
    final host = LocalReceipt.capture(context);
    final result = await widget.repository.mutate(
      widget.scope,
      kind,
      id,
      desired,
    );
    if (!mounted || !widget.active) return;
    if (result.status == CampusMutationStatus.rejected)
      host?.show(result.failure?.message ?? '操作失败');
    if (result.status == CampusMutationStatus.uncertain) {
      final repo = widget.repository;
      host?.show(
        '待确认',
        action: LocalReceiptAction('重试', () {
          final pending = repo.pendingDesired(kind, id);
          if (mounted && widget.active && repo.authorized && pending != null)
            unawaited(_mutate(id, kind, pending));
        }),
      );
    }
  }

  Future<void> _menu(String id) async {
    final item = widget.repository.post(widget.scope, id);
    if (item == null) return;
    final p = CampusPalette.of(context);
    final repo = widget.repository;
    final author = item.author;
    final followPending = repo.pendingDesired(
      CampusFeedMutationKind.following,
      author.id,
    );
    final repostPending = repo.pendingDesired(
      CampusFeedMutationKind.repost,
      id,
    );
    final desired =
        repo.isUncertain(CampusFeedMutationKind.following, author.id)
        ? followPending ?? !author.following.active
        : !(followPending ?? author.following.active);
    final repost = repo.isUncertain(CampusFeedMutationKind.repost, id)
        ? repostPending ?? !item.reposted
        : !(repostPending ?? item.reposted);
    final actions = <String>[
      if (item.allows(CampusFeedMutationKind.following, desired) &&
          repo.session.session?.memberId != author.id)
        'follow',
      if (item.allows(CampusFeedMutationKind.repost, repost)) 'repost',
      if (item.access.share) 'copy',
    ];
    if (actions.isEmpty) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      sheetAnimationStyle: SceneMotion.sheet(context),
      backgroundColor: p.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            for (final a in actions)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ShellContact(
                  radius: 12,
                  feedbackInsets: const EdgeInsets.symmetric(vertical: 3),
                  paintInkOverChild: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    splashFactory: NoSplash.splashFactory,
                    highlightColor: Colors.transparent,
                    splashColor: Colors.transparent,
                    onTap: () => Navigator.pop(ctx, a),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Icon(
                              switch (a) {
                                'follow' =>
                                  desired
                                      ? Icons.person_add_outlined
                                      : Icons.person_remove_outlined,
                                'repost' => Icons.repeat_rounded,
                                _ => Icons.copy_outlined,
                              },
                              size: 20,
                              color: p.primaryText,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(switch (a) {
                                'follow' => desired ? '关注' : '取消关注',
                                'repost' => repost ? '转发' : '取消转发',
                                _ => '复制正文',
                              }, style: TextStyle(color: p.primaryText)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (!mounted || !widget.active) return;
    final latest = repo.post(widget.scope, id);
    if (latest == null) return;
    if (selected == 'follow' && latest.author.id == author.id)
      await _mutate(author.id, CampusFeedMutationKind.following, desired);
    if (selected == 'repost')
      await _mutate(id, CampusFeedMutationKind.repost, repost);
    if (selected == 'copy' && latest.access.share) {
      try {
        await Clipboard.setData(ClipboardData(text: latest.text));
        if (mounted) LocalReceipt.capture(context)?.show('已复制');
      } catch (_) {
        if (mounted)
          LocalReceipt.capture(
            context,
          )?.show('复制失败', tone: LocalReceiptTone.error);
      }
    }
  }

  Widget _media(BuildContext context, CampusPostProjection p) {
    final builder = widget.mediaBuilder;
    if (builder != null) return builder(context, p);
    // A real server attachment is navigable, not a fake decoded thumbnail.
    // The authenticated media owner supplies the preview/player when wired.
    final palette = CampusPalette.of(context);
    final label = p.media.length == 1
        ? switch (p.media.first.kind) {
            CampusMediaKind.image => '图片',
            CampusMediaKind.gif => 'GIF',
            CampusMediaKind.video => '视频',
            CampusMediaKind.file => p.media.first.name ?? '附件',
          }
        : '${p.media.length} 个附件';
    return ShellContact(
      radius: 12,
      child: InkWell(
        onTap: widget.onOpenPost == null ? null : () => _open(p.id),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.divider),
          ),
          child: Row(
            children: [
              Expanded(child: Text(label)),
              Icon(Icons.chevron_right, size: 20, color: palette.secondaryText),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, CampusPostProjection p) {
    final repo = widget.repository;
    final more =
        p.access.share ||
        p.access.repost ||
        (repo.session.session?.memberId != p.author.id &&
            (p.author.canFollow || p.author.canUnfollow));
    return PostTile(
      key: ValueKey('tile-${p.id}'),
      showDivider: widget.showDivider,
      style: PostTileStyle.adaptive(context, compact: true),
      compactActions: true,
      controlledReactions: true,
      data: PostTileData(
        id: p.id,
        authorId: p.author.id,
        authorName: p.author.name,
        handle: p.author.handle,
        verifiedRole: p.author.role,
        text: p.text,
        time: p.createdAt,
        likes: p.likes,
        reposts: p.reposts,
        replies: p.replyCount ?? 0,
        views: p.views,
        liked: p.liked,
        reposted: p.reposted,
        bookmarked: p.bookmarked,
      ),
      remoteMedia: p.media.isEmpty ? null : _media(context, p),
      onTap: widget.onOpenPost == null ? null : () => _open(p.id),
      onAvatarTap: () {
        final current = repo.post(widget.scope, p.id);
        if (current != null) widget.onOpenProfile(current.author.id);
      },
      onReply:
          p.access.readReplies &&
              (widget.onOpenReplies != null || widget.onOpenPost != null)
          ? () {
              final current = repo.post(widget.scope, p.id);
              if (current?.access.readReplies != true) return;
              if (widget.onOpenReplies != null)
                widget.onOpenReplies!();
              else
                _open(p.id);
            }
          : null,
      onLike: p.access.like
          ? (desired) =>
                unawaited(_mutate(p.id, CampusFeedMutationKind.like, desired))
          : null,
      onBookmark: p.access.bookmark
          ? (desired) => unawaited(
              _mutate(p.id, CampusFeedMutationKind.bookmark, desired),
            )
          : null,
      onRepost: p.access.repost
          ? (desired) =>
                unawaited(_mutate(p.id, CampusFeedMutationKind.repost, desired))
          : null,
      onMore: more ? () => unawaited(_menu(p.id)) : null,
      confirmedLikeReceipt: repo.likeReceipt(p.id),
      pendingLike: repo.pendingDesired(CampusFeedMutationKind.like, p.id),
      pendingBookmark: repo.pendingDesired(
        CampusFeedMutationKind.bookmark,
        p.id,
      ),
      pendingRepost: repo.pendingDesired(CampusFeedMutationKind.repost, p.id),
      uncertainLike: repo.isUncertain(CampusFeedMutationKind.like, p.id),
      uncertainBookmark: repo.isUncertain(
        CampusFeedMutationKind.bookmark,
        p.id,
      ),
      uncertainRepost: repo.isUncertain(CampusFeedMutationKind.repost, p.id),
      arrivalSignal: widget.arrivalSignal,
    );
  }
}

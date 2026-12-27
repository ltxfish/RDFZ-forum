import 'package:tweaxy/profile/profile_image.dart';
// X (Twitter) Android style profile page for 人大附中论坛.
//
// Collapsing header like X:
//  * banner (campus.jpg, full colour) runs under the translucent status bar;
//    its height is width/3 (X uses a 3:1 banner).
//  * round back / search / more buttons float on the banner (black 50%).
//  * the 80dp avatar (4dp black ring) overlaps the banner bottom by half. While
//    the banner collapses to the 53dp toolbar the avatar shrinks to 62% around
//    its bottom-left corner; once the banner is collapsed the avatar keeps
//    scrolling and slides UNDER the banner (as in X).
//  * after the name scrolls under the toolbar the banner blurs + darkens and
//    the toolbar title (name + 'N 帖子') slides up into view.
//  * tabs 帖子 / 回复 / 媒体 / 喜欢 pin under the toolbar; blue 4dp indicator
//    as wide as the label.
// Scroll notifications bubble up untouched so the shell can hide the bottom
// bar / move the FAB exactly like on the home feed.
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';
import 'package:tweaxy/media/bounded_image.dart';

import 'package:flutter/material.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'dart:math' as math;

import 'sp_common.dart';
import 'sp_post_tile.dart';
import 'package:tweaxy/theme/x_theme.dart'
    show CampusPalette, XDims, XSelectionStroke, kXFont, kXFontFallback;

class XProfilePage extends StatefulWidget {
  const XProfilePage({
    super.key,
    this.name = '附中同学',
    this.userId,
    this.handle = 'rdfzer',
    this.bio = '',
    this.joined, // e.g. '2026年12月' → shows '2026年12月 加入'
    this.following = 0,
    this.followers = 0,
    this.followingAvailable = true,
    this.followersAvailable = true,
    this.verified = false,
    this.isMe = true,
    this.isFollowing = false,
    this.canFollow = true,
    this.avatarGlyph = Icons.person,
    this.avatarLabel,
    this.avatarFile,
    this.bannerAsset,
    this.bannerFile,
    this.posts = const [],
    this.replies = const [],
    this.likes = const [],
    this.tabBuilder,
    this.postBuilder,
    this.onBack,
    this.onSearch,
    this.onMore,
    this.onEditProfile,
    this.onFollowToggle,
    this.onMessageTap,
    this.onFollowingTap,
    this.onFollowersTap,
    this.onPostTap,
    this.initialTab = 0,
  });

  final String name, handle, bio;
  final String? userId;
  final String? joined;
  final int following, followers;
  final bool followingAvailable, followersAvailable;
  final bool verified, isMe, isFollowing, canFollow;
  final IconData avatarGlyph;
  final String? avatarLabel, avatarFile;
  final String? bannerAsset, bannerFile;

  /// Data for the default tab contents (帖子 / 回复 / 喜欢; 媒体 = posts with images).
  final List<SpPost> posts, replies, likes;

  /// Optional full override of a tab's rows (index 0..3). Return null to use default.
  final List<Widget>? Function(BuildContext context, int tab)? tabBuilder;

  /// Builds one post row; pass the shared home PostTile here.
  final Widget Function(BuildContext context, SpPost post)? postBuilder;

  /// Back button shows when [onBack] is set or the route can pop.
  final VoidCallback? onBack,
      onSearch,
      onMore,
      onEditProfile,
      onFollowToggle,
      onMessageTap,
      onFollowingTap,
      onFollowersTap;
  final ValueChanged<SpPost>? onPostTap;
  final int initialTab;

  @override
  State<XProfilePage> createState() => _XProfilePageState();
}

class _XProfilePageState extends State<XProfilePage>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  late int _tab = widget.initialTab < 0
      ? 0
      : (widget.initialTab > 3 ? 3 : widget.initialTab);

  late final AnimationController _tabMotion;
  final GlobalKey _infoKey = GlobalKey();
  final Map<int, double> _tabOffsets = {};
  double _bannerRange = 0;
  bool _reduce = false, _restoring = false;
  int _restoreSerial = 0;

  @override
  void initState() {
    super.initState();
    _tabMotion = AnimationController(
      vsync: this,
      lowerBound: 0,
      upperBound: 3,
      value: _tab.toDouble(),
      duration: SceneMotion.tab,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
    if (_reduce) {
      _tabMotion.stop();
      _tabMotion.value = _tab.toDouble();
    }
  }

  static const _tabs = ['帖子', '回复', '媒体', '喜欢'];
  static const double _toolbar = XDims.toolbarHeight;
  static const double _avatarD = 80, _ring = 4;
  static const double _avatarS = _avatarD + 2 * _ring; // 88
  static const double _avatarMinScale = 0.62;
  static const double _nameTop = 60; // y of the name line inside the info block

  @override
  void dispose() {
    _tabMotion.dispose();
    _scroll.dispose();
    super.dispose();
  }

  double _offset() => _scroll.hasClients ? _scroll.offset : 0;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final top = mq.padding.top;
    final w = mq.size.width;
    final hasBanner = widget.bannerFile != null || widget.bannerAsset != null;
    final textScaler = mq.textScaler;
    // Keep the 48 dp physical controls; at enlarged text, the collapsed
    // two-line title is allocated its real height instead of overflowing.
    final toolbar = math.max(
      _toolbar,
      (textScaler.scale(18) + textScaler.scale(13)) * 1.2 + 6,
    );
    final bannerH = math.max(
      hasBanner ? (w / 3).clamp(110.0, 220.0) : 76.0,
      toolbar + 8,
    );
    final maxExt = top + bannerH;
    final minExt = top + toolbar;
    final range = maxExt - minExt;
    _bannerRange = range;
    final canBack =
        widget.onBack != null || (ModalRoute.of(context)?.canPop ?? false);

    double collapse() => (_offset() / range).clamp(0.0, 1.0);
    double titleT() => ((_offset() - range - _nameTop) / 28).clamp(0.0, 1.0);
    double scale() => _reduce ? 1 : 1 - (1 - _avatarMinScale) * collapse();

    // This page is both a HomeShell destination and an independent named
    // route. Its interactive pinned tabs need a real Material in both.
    return Material(
      color: CampusPalette.of(context).background,
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverPersistentHeader(
            pinned: true,
            delegate: _BannerDelegate(
              maxExt: maxExt,
              minExt: minExt,
              topPad: top,
              listen: _scroll,
              titleT: titleT,
              scale: scale,
              collapse: collapse,
              banner: _banner(),
              hasBanner: hasBanner,
              avatar: _avatar(),
              canBack: canBack,
              onBack: widget.onBack ?? () => Navigator.of(context).maybePop(),
              onSearch: widget.onSearch,
              onMore: widget.onMore,
              name: widget.name,
              postCount: widget.posts.length,
            ),
          ),
          SliverToBoxAdapter(
            child: KeyedSubtree(key: _infoKey, child: _info(scale)),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: _TabsDelegate(
              tabs: _tabs,
              index: _tab,
              amount: _tabMotion,
              onTap: _setTab,
            ),
          ),
          _contentSliver(context, _tab),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }

  void _setTab(int i) {
    if (i == _tab) return;
    final current = _offset();
    if (!_restoring) _tabOffsets[_tab] = current;
    final info = _infoKey.currentContext?.findRenderObject();
    final anchor =
        _bannerRange +
        (info is RenderBox && info.hasSize ? info.size.height : 0);
    // An unvisited list starts just below the shared profile header; revisits
    // restore that list's actual last position, clamped if its contents changed.
    final target = _tabOffsets[i] ?? math.min(current, anchor);
    _tabOffsets[i] = target;
    final serial = ++_restoreSerial;
    _restoring = true;
    if (_scroll.hasClients && target <= _scroll.position.maxScrollExtent) {
      _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
    }
    setState(() => _tab = i);
    if (_reduce) {
      _tabMotion.value = i.toDouble();
    } else {
      _tabMotion.animateTo(i.toDouble(), curve: SceneMotion.snap);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || serial != _restoreSerial) return;
      _restoring = false;
      if (_scroll.hasClients) {
        _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
      }
    });
  }

  // ------------------------------------------------------------ pieces
  Widget _banner() {
    if (widget.bannerFile != null && widget.bannerFile!.startsWith('/')) {
      return ProfilePhoto(
        path: widget.bannerFile!,
        placeholder: Icons.photo_outlined,
      );
    }
    final source = widget.bannerFile ?? widget.bannerAsset;
    if (source != null) {
      return BoundedPhoto(
        image: localMediaProvider(source),
        animateGif: false,
        showGifControls: false,
        fit: BoxFit.cover,
        errorBuilder: (c, e, s) =>
            ColoredBox(color: CampusPalette.of(context).field),
      );
    }
    // No invented decorative cover: the profile itself is the content.
    return ColoredBox(color: CampusPalette.of(context).background);
  }

  Widget _avatar() => Container(
    width: _avatarS,
    height: _avatarS,
    padding: const EdgeInsets.all(_ring),
    decoration: BoxDecoration(
      color: CampusPalette.of(context).background,
      shape: BoxShape.circle,
    ),
    child: SpAvatar(
      glyph: widget.avatarGlyph,
      file: widget.avatarFile,
      label: widget.avatarLabel,
      size: _avatarD,
    ),
  );

  Widget _info(double Function() scale) {
    final w = widget;
    final followWidth = (MediaQuery.textScalerOf(context).scale(15) * 3 + 32)
        .clamp(86.0, 160.0);
    final followRestricted = !w.isMe && !w.isFollowing && !w.canFollow;
    final button = w.isMe
        ? OutlinedButton(
            onPressed: w.onEditProfile,
            style: OutlinedButton.styleFrom(
              overlayColor: Colors.transparent,
              foregroundColor: CampusPalette.of(context).primaryText,
              side: BorderSide(color: CampusPalette.of(context).strongBorder),
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              minimumSize: const Size(86, 48),
              textStyle: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('编辑资料'),
          )
        : TextButton(
            onPressed: followRestricted ? null : w.onFollowToggle,
            style: TextButton.styleFrom(
              overlayColor: Colors.transparent,
              backgroundColor: w.isFollowing || followRestricted
                  ? Colors.transparent
                  : CampusPalette.of(context).primaryText,
              foregroundColor: w.isFollowing
                  ? CampusPalette.of(context).primaryText
                  : CampusPalette.of(context).background,
              disabledBackgroundColor: Colors.transparent,
              disabledForegroundColor: CampusPalette.of(context).secondaryText,
              shape: StadiumBorder(
                side: w.isFollowing || followRestricted
                    ? BorderSide(color: CampusPalette.of(context).strongBorder)
                    : BorderSide.none,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              minimumSize: Size(followWidth, 48),
              textStyle: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: followRestricted
                ? Text(
                    '关注',
                    style: TextStyle(
                      color: CampusPalette.of(context).secondaryText,
                    ),
                  )
                : ShellStateLabel(
                    value: w.isFollowing ? '已关注' : '关注',
                    style: const TextStyle(),
                  ),
          );

    final message = w.onMessageTap == null
        ? null
        : ShellContact(
            radius: 24,
            feedbackSize: const Size.square(48),
            scale: 1,
            paintInkOverChild: true,
            child: IconButton(
              key: const ValueKey('profile-private-message'),
              tooltip: '私聊',
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
              onPressed: w.onMessageTap,
              icon: const Icon(Icons.chat_bubble_outline, size: 21),
              style: IconButton.styleFrom(
                minimumSize: const Size.square(48),
                maximumSize: const Size.square(48),
                padding: EdgeInsets.zero,
                side: BorderSide(color: CampusPalette.of(context).strongBorder),
                shape: const CircleBorder(),
              ),
            ),
          );
    final followAction = ShellContact(
      enabled: w.isMe
          ? w.onEditProfile != null
          : !followRestricted && w.onFollowToggle != null,
      radius: 24,
      scale: 1,
      paintInkOverChild: !w.isMe && !w.isFollowing,
      child: followRestricted
          ? Tooltip(message: '当前关注受限', child: button)
          : button,
    );
    // Keep the real avatar and 48dp actions disjoint on narrow / large text.
    final messageNextToFollow =
        message != null &&
        MediaQuery.sizeOf(context).width >= followWidth + 155;

    final count = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: CampusPalette.of(context).primaryText,
      fontSize: 14,
      fontWeight: FontWeight.w600,
    );
    final label = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: CampusPalette.of(context).secondaryText,
      fontSize: 14,
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Align(
                alignment: Alignment.topRight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 12, 0),
                  child: messageNextToFollow
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            message,
                            const SizedBox(width: 8),
                            followAction,
                          ],
                        )
                      : followAction,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          w.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: kXFont,
                            fontFamilyFallback: kXFontFallback,
                            color: CampusPalette.of(context).primaryText,
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      CampusIdentityBadge(
                        authorId: w.userId,
                        size: 20,
                        showLabel: true,
                      ),
                    ],
                  ),
                  Text(
                    '@${w.handle}',
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: CampusPalette.of(context).secondaryText,
                      fontSize: 15,
                    ),
                  ),
                  if (message != null && !messageNextToFollow) ...[
                    const SizedBox(height: 4),
                    message,
                  ],
                  if (w.bio.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      w.bio,
                      style: TextStyle(
                        fontFamily: kXFont,
                        fontFamilyFallback: kXFontFallback,
                        color: CampusPalette.of(context).primaryText,
                        fontSize: 15,
                        height: 1.33,
                      ),
                    ),
                  ],
                  if (w.joined != null) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          Icons.calendar_month_outlined,
                          size: 17,
                          color: CampusPalette.of(context).secondaryText,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            '${w.joined} 加入',
                            style: TextStyle(
                              fontFamily: kXFont,
                              fontFamilyFallback: kXFontFallback,
                              color: CampusPalette.of(context).secondaryText,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (w.followingAvailable ||
                      w.followersAvailable ||
                      w.onFollowersTap != null) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 12,
                      children: [
                        if (w.followingAvailable)
                          _profileCount(
                            w.following,
                            ' 正在关注',
                            count,
                            label,
                            w.onFollowingTap,
                          ),
                        if (w.followersAvailable || w.onFollowersTap != null)
                          _profileCount(
                            w.followersAvailable ? w.followers : null,
                            ' 关注者',
                            count,
                            label,
                            w.onFollowersTap,
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                  ],
                ],
              ),
            ),
          ],
        ),
        // Same avatar, painted UNDER the pinned banner: becomes the visible one
        // once the banner has fully collapsed and slides beneath it.
        Positioned(
          left: 12,
          top: -_avatarS / 2,
          child: AnimatedBuilder(
            animation: _scroll,
            builder: (c, child) => Transform.scale(
              scale: scale(),
              alignment: Alignment.bottomLeft,
              child: child,
            ),
            child: _avatar(),
          ),
        ),
      ],
    );
  }

  Widget _profileCount(
    int? value,
    String title,
    TextStyle count,
    TextStyle label,
    VoidCallback? onTap,
  ) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    child: ShellContact(
      enabled: onTap != null,
      radius: 14,
      feedbackInsets: const EdgeInsets.symmetric(vertical: 4),
      scale: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          child: Text.rich(
            TextSpan(
              children: [
                if (value != null) TextSpan(text: '$value', style: count),
                TextSpan(
                  text: value == null ? title.trimLeft() : title,
                  style: label,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _contentSliver(BuildContext context, int tab) {
    final custom = widget.tabBuilder?.call(context, tab);
    if (custom != null) {
      return custom.isEmpty
          ? SliverToBoxAdapter(child: _empty(tab))
          : SliverList(delegate: SliverChildListDelegate(custom));
    }
    final list = switch (tab) {
      0 => widget.posts,
      1 => widget.replies,
      2 => widget.posts.where((p) => p.hasMedia).toList(),
      _ => widget.likes,
    };
    if (list.isEmpty) return SliverToBoxAdapter(child: _empty(tab));
    if (tab == 2) {
      // Only visible grid cells are built. Video grid cells open the actual
      // post/player; they never start many decoders while scrolling.
      return SliverPadding(
        padding: const EdgeInsets.all(2),
        sliver: SliverGrid(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, i) => GestureDetector(
              onTap: () => widget.onPostTap?.call(list[i]),
              child: SpMediaCell(post: list[i]),
            ),
            childCount: list.length,
          ),
        ),
      );
    }
    return SliverList(
      delegate: SliverChildBuilderDelegate((context, i) {
        final p = list[i];
        return widget.postBuilder?.call(context, p) ??
            SpPostTile(
              post: p,
              onTap: widget.onPostTap == null
                  ? null
                  : () => widget.onPostTap!(p),
            );
      }, childCount: list.length),
    );
  }

  Widget _empty(int tab) {
    final me = widget.isMe;
    final (title, sub) = switch (tab) {
      0 => (me ? '还没有帖子' : '@${widget.handle} 还没有发帖', ''),
      1 => ('还没有回复', me ? '你回复过的帖子会显示在这里。' : ''),
      2 => ('还没有媒体', me ? '带图片、视频或文件的帖子会显示在这里。' : ''),
      _ => ('还没有喜欢的帖子', me ? '轻触帖子下方的爱心，喜欢的帖子会显示在这里。' : ''),
    };
    return ShellContentReveal(
      key: ValueKey(tab),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
        child: Column(
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: tab == 0 && me
                    ? CampusPalette.of(context).secondaryText
                    : CampusPalette.of(context).primaryText,
                fontSize: tab == 0 && me ? 15 : 22,
                fontWeight: tab == 0 && me ? FontWeight.w400 : FontWeight.w800,
              ),
            ),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                sub,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: CampusPalette.of(context).secondaryText,
                  fontSize: 15,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// =================================================================== banner
class _BannerDelegate extends SliverPersistentHeaderDelegate {
  _BannerDelegate({
    required this.maxExt,
    required this.minExt,
    required this.topPad,
    required this.listen,
    required this.titleT,
    required this.scale,
    required this.collapse,
    required this.banner,
    required this.hasBanner,
    required this.avatar,
    required this.canBack,
    required this.onBack,
    required this.onSearch,
    required this.onMore,
    required this.name,
    required this.postCount,
  });

  final double maxExt, minExt, topPad;
  final ScrollController listen;
  final double Function() titleT, scale, collapse;
  final Widget banner, avatar;
  final bool hasBanner;
  final bool canBack;
  final VoidCallback onBack;
  final VoidCallback? onSearch, onMore;
  final String name;
  final int postCount;

  @override
  double get maxExtent => maxExt;
  @override
  double get minExtent => minExt;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final h = (maxExt - shrinkOffset).clamp(minExt, maxExt);
    return AnimatedBuilder(
      animation: listen,
      builder: (context, _) {
        final tt = titleT();
        final t = collapse();
        return SizedBox(
          height: h,
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              // banner stays anchored to the top like X (it is cropped, not squeezed)
              ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  maxHeight: maxExt,
                  minHeight: maxExt,
                  child: SizedBox(
                    height: maxExt,
                    width: double.infinity,
                    child: banner,
                  ),
                ),
              ),
              if (hasBanner)
                IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: .55 * tt),
                  ),
                ),
              // avatar on top of the banner while it is still collapsing
              if (t < 1)
                Positioned(
                  left: 12,
                  top: h - _XProfilePageState._avatarS / 2,
                  child: Transform.scale(
                    scale: scale(),
                    alignment: Alignment.bottomLeft,
                    child: avatar,
                  ),
                ),
              // toolbar
              Positioned(
                left: 0,
                right: 0,
                top: topPad,
                height: minExt - topPad,
                child: Row(
                  children: [
                    const SizedBox(width: 12),
                    if (canBack)
                      _circle(context, Icons.arrow_back, onBack)
                    else
                      const SizedBox(width: 36),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ClipRect(
                        child: Opacity(
                          opacity: tt,
                          child: Transform.translate(
                            offset: Offset(0, 18 * (1 - tt)),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: kXFont,
                                    fontFamilyFallback: kXFontFallback,
                                    color: hasBanner
                                        ? Colors.white
                                        : CampusPalette.of(context).primaryText,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                    height: 1.2,
                                  ),
                                ),
                                Text(
                                  '$postCount 帖子',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: kXFont,
                                    fontFamilyFallback: kXFontFallback,
                                    color: hasBanner
                                        ? Colors.white
                                        : CampusPalette.of(context).primaryText,
                                    fontSize: 13,
                                    height: 1.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    _circle(context, Icons.search, onSearch),
                    const SizedBox(width: 4),
                    _circle(context, Icons.more_vert, onMore),
                    const SizedBox(width: 12),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _circle(BuildContext context, IconData i, VoidCallback? f) =>
      Semantics(
        button: true,
        label: i == Icons.arrow_back ? '返回' : (i == Icons.search ? '搜索' : '更多'),
        child: GestureDetector(
          onTap: f,
          child: ShellContact(
            enabled: f != null,
            radius: 16,
            feedbackSize: const Size.square(32),
            paintInkOverChild: true,
            scale: 1,
            child: SizedBox.square(
              dimension: 48,
              child: Center(
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: hasBanner
                        ? Colors.black.withValues(alpha: .5)
                        : CampusPalette.of(context).raisedSurface,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    i,
                    size: 19,
                    color: hasBanner
                        ? Colors.white
                        : CampusPalette.of(context).primaryText,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  @override
  bool shouldRebuild(covariant _BannerDelegate old) =>
      old.maxExt != maxExt ||
      old.minExt != minExt ||
      old.name != name ||
      old.postCount != postCount ||
      old.canBack != canBack ||
      old.banner != banner ||
      old.hasBanner != hasBanner;
}

// ===================================================================== tabs
class _TabsDelegate extends SliverPersistentHeaderDelegate {
  _TabsDelegate({
    required this.tabs,
    required this.index,
    required this.amount,
    required this.onTap,
  });
  final List<String> tabs;
  final int index;
  final Animation<double> amount;
  final ValueChanged<int> onTap;
  static const double _h = 49;
  @override
  double get maxExtent => _h;
  @override
  double get minExtent => _h;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final p = CampusPalette.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Container(
      height: _h,
      decoration: BoxDecoration(
        color: p.background,
        border: Border(bottom: BorderSide(color: p.divider, width: .5)),
      ),
      child: AnimatedBuilder(
        animation: amount,
        builder: (context, _) => LayoutBuilder(
          builder: (context, c) {
            final value = amount.value.clamp(0.0, tabs.length - 1.0);
            final slot = c.maxWidth / tabs.length;
            final width = math.min(
              slot - 4,
              XSelectionStroke.maxWidth +
                  (reduce ? 0 : 8 * math.sin(math.pi * (value % 1))),
            );
            return Stack(
              children: [
                Row(
                  children: [
                    for (var i = 0; i < tabs.length; i++)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: i == index,
                          excludeSemantics: true,
                          label: tabs[i],
                          onTap: () => onTap(i),
                          child: InkWell(
                            onTap: () => onTap(i),
                            splashColor: Colors.transparent,
                            highlightColor: Colors.transparent,
                            child: ShellContact(
                              radius: 14,
                              feedbackInsets: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 6,
                              ),
                              scale: 1,
                              child: Center(
                                child: Text(
                                  tabs[i],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: kXFont,
                                    fontFamilyFallback: kXFontFallback,
                                    color: Color.lerp(
                                      p.primaryText,
                                      p.secondaryText,
                                      (value - i).abs().clamp(0.0, 1.0),
                                    ),
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                Positioned(
                  key: const Key('profile-tab-indicator'),
                  left: slot * (value + .5) - width / 2,
                  bottom: XSelectionStroke.bottomInset,
                  width: width,
                  height: XSelectionStroke.height,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: p.schoolAccent,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _TabsDelegate old) =>
      old.index != index || old.tabs != tabs || old.amount != amount;
}

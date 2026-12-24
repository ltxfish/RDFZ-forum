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
import 'dart:io' show File;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'sp_common.dart';
import 'sp_post_tile.dart';
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

class XProfilePage extends StatefulWidget {
  const XProfilePage({
    super.key,
    this.name = '附中同学',
    this.handle = 'rdfzer',
    this.bio = '',
    this.joined, // e.g. '2026年12月' → shows '2026年12月 加入'
    this.following = 0,
    this.followers = 0,
    this.verified = false,
    this.isMe = true,
    this.isFollowing = false,
    this.avatarGlyph = Icons.person,
    this.avatarLabel,
    this.bannerAsset = 'assets/campus.jpg',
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
    this.onFollowingTap,
    this.onFollowersTap,
    this.onPostTap,
    this.initialTab = 0,
  });

  final String name, handle, bio;
  final String? joined;
  final int following, followers;
  final bool verified, isMe, isFollowing;
  final IconData avatarGlyph;
  final String? avatarLabel;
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
      onFollowingTap,
      onFollowersTap;
  final ValueChanged<SpPost>? onPostTap;
  final int initialTab;

  @override
  State<XProfilePage> createState() => _XProfilePageState();
}

class _XProfilePageState extends State<XProfilePage> {
  final _scroll = ScrollController();
  late int _tab = widget.initialTab < 0 ? 0 : (widget.initialTab > 3 ? 3 : widget.initialTab);

  static const _tabs = ['帖子', '回复', '媒体', '喜欢'];
  static const double _toolbar = 53;
  static const double _avatarD = 80, _ring = 4;
  static const double _avatarS = _avatarD + 2 * _ring; // 88
  static const double _avatarMinScale = 0.62;
  static const double _nameTop = 64; // y of the name line inside the info block

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  double _offset() => _scroll.hasClients ? _scroll.offset : 0;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final top = mq.padding.top;
    final w = mq.size.width;
    final bannerH = (w / 3).clamp(110.0, 220.0);
    final maxExt = top + bannerH;
    final minExt = top + _toolbar;
    final range = maxExt - minExt;
    final canBack = widget.onBack != null || (ModalRoute.of(context)?.canPop ?? false);

    double collapse() => (_offset() / range).clamp(0.0, 1.0);
    double titleT() => ((_offset() - range - _nameTop) / 28).clamp(0.0, 1.0);
    double scale() => 1 - (1 - _avatarMinScale) * collapse();

    final rows = _rowsFor(context, _tab);

    return ColoredBox(
      color: SpColors.bg,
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
              avatar: _avatar(),
              canBack: canBack,
              onBack: widget.onBack ?? () => Navigator.of(context).maybePop(),
              onSearch: widget.onSearch,
              onMore: widget.onMore,
              name: widget.name,
              postCount: widget.posts.length,
            ),
          ),
          SliverToBoxAdapter(child: _info(scale)),
          SliverPersistentHeader(
            pinned: true,
            delegate: _TabsDelegate(tabs: _tabs, index: _tab, onTap: _setTab),
          ),
          if (rows.isEmpty)
            SliverToBoxAdapter(child: _empty(_tab))
          else
            SliverList(delegate: SliverChildListDelegate(rows)),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }

  void _setTab(int i) {
    if (i == _tab) return;
    setState(() => _tab = i);
  }

  // ------------------------------------------------------------ pieces
  Widget _banner() {
    if (widget.bannerFile != null) {
      return Image.file(
        File(widget.bannerFile!),
        cacheWidth: 1080,
        fit: BoxFit.cover,
        errorBuilder: (c, e, s) => const ColoredBox(color: Color(0xFF333639)),
      );
    }
    if (widget.bannerAsset != null) {
      return Image.asset(
        widget.bannerAsset!,
        fit: BoxFit.cover,
        errorBuilder: (c, e, s) => const ColoredBox(color: Color(0xFF333639)),
      );
    }
    return const ColoredBox(color: Color(0xFF333639)); // X's empty banner grey
  }

  Widget _avatar() => Container(
    width: _avatarS,
    height: _avatarS,
    padding: const EdgeInsets.all(_ring),
    decoration: const BoxDecoration(color: SpColors.bg, shape: BoxShape.circle),
    child: SpAvatar(glyph: widget.avatarGlyph, label: widget.avatarLabel, size: _avatarD),
  );

  Widget _info(double Function() scale) {
    final w = widget;
    final button = w.isMe
        ? OutlinedButton(
            onPressed: w.onEditProfile,
            style: OutlinedButton.styleFrom(
              foregroundColor: SpColors.text,
              side: const BorderSide(color: SpColors.buttonBorder),
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              minimumSize: const Size(0, 36),
              textStyle: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: const Text('编辑资料'),
          )
        : TextButton(
            onPressed: w.onFollowToggle,
            style: TextButton.styleFrom(
              backgroundColor: w.isFollowing ? Colors.transparent : SpColors.text,
              foregroundColor: w.isFollowing ? SpColors.text : Colors.black,
              shape: StadiumBorder(
                side: w.isFollowing
                    ? const BorderSide(color: SpColors.buttonBorder)
                    : BorderSide.none,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              minimumSize: const Size(0, 36),
              textStyle: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(w.isFollowing ? '已关注' : '关注'),
          );

    const count = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: SpColors.text,
      fontSize: 14,
      fontWeight: FontWeight.w700,
    );
    const label = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: SpColors.muted,
      fontSize: 14,
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 60,
              child: Align(
                alignment: Alignment.topRight,
                child: Padding(padding: const EdgeInsets.fromLTRB(0, 12, 16, 0), child: button),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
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
                          style: const TextStyle(
                            fontFamily: kXFont,
                            fontFamilyFallback: kXFontFallback,
                            color: SpColors.text,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (w.verified) const SpVerified(size: 20),
                    ],
                  ),
                  Text(
                    '@${w.handle}',
                    style: const TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: SpColors.muted,
                      fontSize: 15,
                    ),
                  ),
                  if (w.bio.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      w.bio,
                      style: const TextStyle(
                        fontFamily: kXFont,
                        fontFamilyFallback: kXFontFallback,
                        color: SpColors.text,
                        fontSize: 15,
                        height: 1.33,
                      ),
                    ),
                  ],
                  if (w.joined != null) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(Icons.calendar_month_outlined, size: 17, color: SpColors.muted),
                        const SizedBox(width: 4),
                        Text(
                          '${w.joined} 加入',
                          style: const TextStyle(
                            fontFamily: kXFont,
                            fontFamilyFallback: kXFontFallback,
                            color: SpColors.muted,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      GestureDetector(
                        onTap: w.onFollowingTap,
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: '${w.following}', style: count),
                              const TextSpan(text: ' 正在关注', style: label),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 20),
                      GestureDetector(
                        onTap: w.onFollowersTap,
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: '${w.followers}', style: count),
                              const TextSpan(text: ' 关注者', style: label),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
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
            builder: (c, child) =>
                Transform.scale(scale: scale(), alignment: Alignment.bottomLeft, child: child),
            child: _avatar(),
          ),
        ),
      ],
    );
  }

  List<Widget> _rowsFor(BuildContext context, int tab) {
    final custom = widget.tabBuilder?.call(context, tab);
    if (custom != null) return custom;
    final list = switch (tab) {
      0 => widget.posts,
      1 => widget.replies,
      2 => widget.posts.where((p) => p.hasMedia).toList(),
      _ => widget.likes,
    };
    if (tab == 2) {
      // X shows media as a 3-column square grid.
      if (list.isEmpty) return const [];
      final rows = <Widget>[];
      for (var i = 0; i < list.length; i += 3) {
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 2, 2, 0),
            child: Row(
              children: [
                for (var j = i; j < i + 3; j++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: j < list.length
                          ? GestureDetector(
                              onTap: () => widget.onPostTap?.call(list[j]),
                              child: SpImage(
                                asset: list[j].imageAsset,
                                file: list[j].imageFile,
                                radius: 0,
                                aspect: 1,
                              ),
                            )
                          : const SizedBox(),
                    ),
                  ),
              ],
            ),
          ),
        );
      }
      return rows;
    }
    return [
      for (final p in list)
        widget.postBuilder?.call(context, p) ??
            SpPostTile(
              post: p,
              onTap: widget.onPostTap == null ? null : () => widget.onPostTap!(p),
            ),
    ];
  }

  Widget _empty(int tab) {
    final me = widget.isMe;
    final (title, sub) = switch (tab) {
      0 => (me ? '还没有帖子，点右下角的加号写一条吧。' : '@${widget.handle} 还没有发帖', ''),
      1 => ('还没有回复', me ? '你回复过的帖子会显示在这里。' : ''),
      2 => ('还没有媒体', me ? '带图片的帖子会显示在这里。' : ''),
      _ => ('还没有喜欢的帖子', me ? '轻触帖子下方的爱心，喜欢的帖子会显示在这里。' : ''),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 40, 32, 0),
      child: Column(
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: tab == 0 && me ? SpColors.muted : SpColors.text,
              fontSize: tab == 0 && me ? 15 : 22,
              fontWeight: tab == 0 && me ? FontWeight.w400 : FontWeight.w800,
            ),
          ),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              sub,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: SpColors.muted,
                fontSize: 15,
              ),
            ),
          ],
        ],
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
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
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
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 14 * tt + 0.001, sigmaY: 14 * tt + 0.001),
                    child: SizedBox(height: maxExt, width: double.infinity, child: banner),
                  ),
                ),
              ),
              IgnorePointer(
                child: ColoredBox(color: Colors.black.withValues(alpha: 0.38 * tt)),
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
                height: _XProfilePageState._toolbar,
                child: Row(
                  children: [
                    const SizedBox(width: 12),
                    if (canBack) _circle(Icons.arrow_back, onBack) else const SizedBox(width: 34),
                    const SizedBox(width: 20),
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
                                  style: const TextStyle(
                                    fontFamily: kXFont,
                                    fontFamilyFallback: kXFontFallback,
                                    color: SpColors.text,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    height: 1.2,
                                  ),
                                ),
                                Text(
                                  '$postCount 帖子',
                                  style: const TextStyle(
                                    fontFamily: kXFont,
                                    fontFamilyFallback: kXFontFallback,
                                    color: SpColors.text,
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
                    _circle(Icons.search, onSearch),
                    const SizedBox(width: 12),
                    _circle(Icons.more_vert, onMore),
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

  Widget _circle(IconData i, VoidCallback? f) => Semantics(
    button: true,
    label: i == Icons.arrow_back ? '返回' : (i == Icons.search ? '搜索' : '更多'),
    child: GestureDetector(
      onTap: f,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.5),
          shape: BoxShape.circle,
        ),
        child: Icon(i, size: 20, color: Colors.white),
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
      old.banner != banner;
}

// ===================================================================== tabs
class _TabsDelegate extends SliverPersistentHeaderDelegate {
  _TabsDelegate({required this.tabs, required this.index, required this.onTap});
  final List<String> tabs;
  final int index;
  final ValueChanged<int> onTap;

  static const double _h = 49;
  @override
  double get maxExtent => _h;
  @override
  double get minExtent => _h;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      height: _h,
      decoration: const BoxDecoration(
        color: SpColors.bg,
        border: Border(bottom: BorderSide(color: SpColors.divider, width: 0.5)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++)
            Expanded(
              child: InkWell(
                onTap: () => onTap(i),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Center(
                        child: Text(
                          tabs[i],
                          style: TextStyle(
                            fontFamily: kXFont,
                            fontFamilyFallback: kXFontFallback,
                            color: i == index ? SpColors.text : SpColors.muted,
                            fontSize: 15,
                            fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                    // indicator as wide as the label (approx 15px per CJK char + padding)
                    Container(
                      height: 4,
                      width: tabs[i].length * 15.0 + 12,
                      decoration: BoxDecoration(
                        color: i == index ? SpColors.blue : Colors.transparent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _TabsDelegate old) => old.index != index || old.tabs != tabs;
}

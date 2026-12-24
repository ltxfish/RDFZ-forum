// RDFZ Forum 0.3.0 — part "tabs-header".
// X (Twitter) Android style home header row + scrollable tab bar + left drawer.
// Drop at: lib/components/home/tabs_header.dart
//
// Self-contained (flutter SDK only). Colors/dims are local constants that mirror
// the shared theme (XColors/XDims); see README for the mapping. Numbers measured
// at dpr 2.625 (1080px recording of a 411dp-wide screen) from
// ref/v2full/f001.png (X) and ref/v3home/home.png (his original app).

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

/// Local design tokens (mirror of XColors / XDims; integration may swap these
/// for `package:tweaxy/theme/x_theme.dart`).
class HeaderTokens {
  HeaderTokens._();

  // Colors
  static const Color text = Color(0xFFE7E9EA); // X primary text (dark)
  static const Color selected = Color(0xFFFFFFFF); // measured 255 (selected tab)
  static const Color unselected = Color(0xFFA8A8A8); // measured 160–168
  static const Color plusIcon = Color(0xFF8C8C8C); // measured ~130 (antialiased)
  static const Color muted = Color(0xFF71767B); // X secondary text
  static const Color divider = Color(0xFF2F3336); // X border
  static const Color indicator = Color(0xFFFFFFFF); // measured 255 in X dark (f001 y422–427)
  static const Color blue = Color(0xFF1D9BF0); // X accent
  static const Color drawerBg = Color(0xFF000000);

  // Dims (dp)
  static const double headerHeight = 53; // row centre 77px below status bar → 56dp row
  static const double tabBarHeight = 48; // 283→428px ≈ 55dp; X spec 53
  static const double avatarSize = 32; // X 89px tall / orig 84px = 32dp
  static const double sidePadding = 16;
  static const double markWidth = 30; // orig mark 85px = 32dp wide (X logo 65px = 25dp)
  static const double actionIconSize = 24; // orig search 50px glyph ≈ 24dp icon box
  static const double tabFontSize = 15; // 0.3.1: orig 正在关注 165px/4 chars = 15dp per glyph
  static const double tabHPadding = 11; // 0.3.1: orig label gap 81px = 29.5dp → ~14.5dp each side
  static const double tabMinWidth = 0; // 0.3.1: no min width — orig fits 5 tabs before +
  static const double tabListLead = 4; // 0.3.1: lead+pad = 15dp = orig first label x (42px) // first tab starts at 46px = 17.5dp
  static const double indicatorHeight = 2.5; // 6px incl. AA = 2.3dp
  static const double plusAreaWidth = 52; // 0.3.1: orig divider at 943px → + area ≈ 50dp; // list stops at 925px; "+" centred in last 59dp
  static const double fadeWidth = 24; // 0.3.1 (was 32); // tab labels fade out before "+" (美 at 890px)
}

/// His original 人/A mark, path verbatim from the APK vector drawable
/// (viewport 223×162 after translate). No ring (ring is splash-only).
class HeaderMark extends StatelessWidget {
  const HeaderMark({super.key, this.width = HeaderTokens.markWidth, this.color = Colors.white});

  final double width;
  final Color color;

  static const double aspect = 162 / 223;

  static Path path() {
    return Path()
      ..moveTo(0, 162)
      ..lineTo(117, 0)
      ..lineTo(138, 32)
      ..lineTo(44, 162)
      ..close()
      ..moveTo(94, 112)
      ..lineTo(143, 44)
      ..quadraticBezierTo(144.5, 42, 146, 44)
      ..lineTo(223, 162)
      ..lineTo(168, 162)
      ..cubicTo(168, 126, 132, 99, 94, 112)
      ..close();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: width * aspect,
      child: CustomPaint(painter: _MarkPainter(color)),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 223.0);
    canvas.drawPath(HeaderMark.path(), Paint()..color = color..isAntiAlias = true);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}

/// Default avatar used by the original app: white circle with a black person glyph
/// (orig header 36–120px). Pass your own [avatar] to override.
class DefaultHeaderAvatar extends StatelessWidget {
  const DefaultHeaderAvatar({super.key, this.size = HeaderTokens.avatarSize});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Icon(Icons.person, size: size * 0.62, color: Colors.black),
    );
  }
}

/// X-style header row: avatar (opens drawer) · mark (tap = scroll to top) · search.
class XHomeHeader extends StatelessWidget implements PreferredSizeWidget {
  const XHomeHeader({
    super.key,
    this.avatar,
    this.onAvatarTap,
    this.onMarkTap,
    this.onSearchTap,
    this.backgroundColor = Colors.transparent,
  });

  /// Avatar widget (32dp circle). Defaults to [DefaultHeaderAvatar].
  final Widget? avatar;

  /// Defaults to `Scaffold.of(context).openDrawer()` when null.
  final VoidCallback? onAvatarTap;

  /// Scroll feed to top (X behaviour on logo tap).
  final VoidCallback? onMarkTap;
  final VoidCallback? onSearchTap;
  final Color backgroundColor;

  @override
  Size get preferredSize => const Size.fromHeight(HeaderTokens.headerHeight);

  @override
  Widget build(BuildContext context) {
    return Container(
      color: backgroundColor,
      height: HeaderTokens.headerHeight,
      padding: const EdgeInsets.symmetric(horizontal: HeaderTokens.sidePadding - 4),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              button: true,
              label: '打开个人菜单',
              child: InkResponse(
                radius: 24,
                onTap: onAvatarTap ?? () => Scaffold.maybeOf(context)?.openDrawer(),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: ClipOval(
                    child: SizedBox.square(
                      dimension: HeaderTokens.avatarSize,
                      child: avatar ?? const DefaultHeaderAvatar(),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: '人大附中论坛 · 回到顶部',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onMarkTap,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: HeaderMark(),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: '搜索',
              onPressed: onSearchTap,
              iconSize: HeaderTokens.actionIconSize,
              color: HeaderTokens.text,
              icon: const _SearchGlyph(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Thin-stroke magnifier like X / his original (Material search is too heavy).
class _SearchGlyph extends StatelessWidget {
  const _SearchGlyph();
  @override
  Widget build(BuildContext context) {
    final c = IconTheme.of(context).color ?? HeaderTokens.text;
    return SizedBox.square(
      dimension: HeaderTokens.actionIconSize,
      child: CustomPaint(painter: _SearchPainter(c)),
    );
  }
}

class _SearchPainter extends CustomPainter {
  _SearchPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * s
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(Offset(10.5 * s, 10.5 * s), 7.5 * s, p);
    canvas.drawLine(Offset(16 * s, 16 * s), Offset(21 * s, 21 * s), p);
  }

  @override
  bool shouldRepaint(_SearchPainter old) => old.color != color;
}

/// Default tab labels from his original app.
const List<String> kRdfzHomeTabs = <String>['为你推荐', '正在关注', '本班级', '全校', '校园', '社团'];

/// X-style scrollable tab bar with a fixed "+" at the right edge.
///
/// Uses the ambient [DefaultTabController] unless [controller] is given.
class XHomeTabBar extends StatelessWidget implements PreferredSizeWidget {
  const XHomeTabBar({
    super.key,
    this.tabs = kRdfzHomeTabs,
    this.controller,
    this.onTabTap,
    this.onFeedMenuTap,
    this.onAddTap,
    this.showFeedChevron = true,
    this.indicatorColor = HeaderTokens.indicator,
    this.backgroundColor = Colors.transparent,
    this.showDivider = true,
  });

  final List<String> tabs;
  final TabController? controller;
  final ValueChanged<int>? onTabTap;

  /// Tapping the already-selected first tab (with ▾) opens the feed menu, like X.
  final VoidCallback? onFeedMenuTap;

  /// The fixed "+" (add/manage channels; map to 创建群组 or a tab picker).
  final VoidCallback? onAddTap;
  final bool showFeedChevron;

  /// Measured white in X dark mode; pass HeaderTokens.blue for the classic X blue.
  final Color indicatorColor;
  final Color backgroundColor;
  final bool showDivider;

  @override
  Size get preferredSize => const Size.fromHeight(HeaderTokens.tabBarHeight);

  @override
  Widget build(BuildContext context) {
    final ctrl = controller ?? DefaultTabController.of(context);
    return Container(
      height: HeaderTokens.tabBarHeight,
      color: backgroundColor,
      child: Row(
        children: [
          Expanded(
            child: Stack(
              children: [
                ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (rect) => LinearGradient(
                    colors: const [Colors.white, Colors.white, Colors.transparent],
                    stops: [0, math.max(0, 1 - HeaderTokens.fadeWidth / rect.width), 1],
                  ).createShader(rect),
                  child: AnimatedBuilder(
                    animation: ctrl,
                    builder: (context, _) => TabBar(
                      controller: ctrl,
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      padding: const EdgeInsets.only(
                          left: HeaderTokens.tabListLead, right: HeaderTokens.fadeWidth),
                      labelPadding: EdgeInsets.zero,
                      dividerColor: Colors.transparent,
                      dividerHeight: 0,
                      overlayColor: WidgetStateProperty.all(Colors.white10),
                      splashFactory: NoSplash.splashFactory,
                      indicatorSize: TabBarIndicatorSize.tab,
                      indicator: _PillIndicator(color: indicatorColor),
                      labelColor: HeaderTokens.selected,
                      unselectedLabelColor: HeaderTokens.unselected,
                      labelStyle: (Theme.of(context).textTheme.titleSmall ?? const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, )).copyWith(
                          fontSize: HeaderTokens.tabFontSize, fontWeight: FontWeight.w700, height: 1.2),
                      unselectedLabelStyle: (Theme.of(context).textTheme.titleSmall ?? const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, )).copyWith(
                          fontSize: HeaderTokens.tabFontSize, fontWeight: FontWeight.w600, height: 1.2),
                      onTap: (i) {
                        if (i == 0 && ctrl.index == 0 && !ctrl.indexIsChanging) {
                          onFeedMenuTap?.call();
                        }
                        onTabTap?.call(i);
                      },
                      tabs: [
                        for (var i = 0; i < tabs.length; i++)
                          _XTab(
                            label: tabs[i],
                            chevron: showFeedChevron && i == 0,
                          ),
                      ],
                    ),
                  ),
                ),
                if (showDivider)
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Divider(height: 0.5, thickness: 0.5, color: HeaderTokens.divider),
                  ),
              ],
            ),
          ),
          // 0.3.1: thin grey separator before "+" as in his original (943px).
          Container(width: 1, height: 22, color: HeaderTokens.divider),
          SizedBox(
            width: HeaderTokens.plusAreaWidth - 1,
            child: IconButton(
              tooltip: '管理分区',
              onPressed: onAddTap,
              icon: const Icon(Icons.add, size: 22, color: HeaderTokens.plusIcon, weight: 300),
            ),
          ),
        ],
      ),
    );
  }
}

class _XTab extends StatelessWidget {
  const _XTab({required this.label, required this.chevron});
  final String label;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: HeaderTokens.tabMinWidth),
      child: Tab(
        height: HeaderTokens.tabBarHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: HeaderTokens.tabHPadding),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(label, maxLines: 1, softWrap: false),
              if (chevron) ...const [
                SizedBox(width: 4),
                // X: grey thin chevron (285–311px, mid-grey 160)
                Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: HeaderTokens.unselected),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Rounded pill indicator at the bottom edge, full tab width (X: 46–354px for a
/// 94–311px label → label + 16dp each side).
class _PillIndicator extends Decoration {
  const _PillIndicator({required this.color});
  final Color color;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _PillPainter(color);
}

class _PillPainter extends BoxPainter {
  _PillPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration cfg) {
    final size = cfg.size!;
    const h = HeaderTokens.indicatorHeight;
    final r = Rect.fromLTWH(offset.dx, offset.dy + size.height - h, size.width, h);
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, const Radius.circular(h / 2)),
      Paint()..color = color,
    );
  }
}

/// Convenience: header + tab bar stacked (for scroll-scaffold to translate as one
/// block, or to use separately — X hides the header first, then the tabs).
class XHomeTopBar extends StatelessWidget {
  const XHomeTopBar({
    super.key,
    this.header = const XHomeHeader(),
    this.tabBar = const XHomeTabBar(),
    this.backgroundColor = const Color(0xD9000000), // translucent black under blur
  });

  final XHomeHeader header;
  final XHomeTabBar tabBar;
  final Color backgroundColor;

  static const double height = HeaderTokens.headerHeight + HeaderTokens.tabBarHeight;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: backgroundColor,
      child: Column(mainAxisSize: MainAxisSize.min, children: [header, tabBar]),
    );
  }
}

// ───────────────────────────── Drawer ─────────────────────────────

class XDrawerItem {
  const XDrawerItem({required this.icon, required this.label, this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
}

/// X-style left drawer: avatar, name, @handle, follow counts, big menu items,
/// then a divider and secondary items.
class XHomeDrawer extends StatelessWidget {
  const XHomeDrawer({
    super.key,
    this.displayName = '附中同学',
    this.handle = '@rdfzer',
    this.followingCount = 0,
    this.followersCount = 0,
    this.avatar,
    this.onProfileTap,
    this.onFollowingTap,
    this.onFollowersTap,
    this.onProfile,
    this.onBookmarks,
    this.onGroups,
    this.onCreateGroup,
    this.onFollowingFeed,
    this.onLicenses,
    this.onAbout,
    this.extraItems = const [],
  });

  final String displayName;
  final String handle;
  final int followingCount;
  final int followersCount;
  final Widget? avatar;
  final VoidCallback? onProfileTap;
  final VoidCallback? onFollowingTap;
  final VoidCallback? onFollowersTap;

  // Menu mapped to his app's features (X: 个人资料 / 书签 / 列表 / 社群 …).
  final VoidCallback? onProfile; // 个人主页
  final VoidCallback? onBookmarks; // 我的收藏
  final VoidCallback? onGroups; // 本机群组
  final VoidCallback? onCreateGroup; // 创建群组
  final VoidCallback? onFollowingFeed; // 正在关注
  final VoidCallback? onLicenses; // 开源许可
  final VoidCallback? onAbout; // 关于本机体验版
  final List<XDrawerItem> extraItems;

  @override
  Widget build(BuildContext context) {
    final w = math.min(MediaQuery.sizeOf(context).width * 0.82, 320.0); // X ≈ 80% width
    final nav = Navigator.of(context);
    void close(VoidCallback? f) {
      nav.maybePop();
      if (f != null) f();
    }

    final main = <XDrawerItem>[
      XDrawerItem(icon: Icons.person_outline, label: '个人主页', onTap: () => close(onProfile)),
      XDrawerItem(icon: Icons.bookmark_border, label: '我的收藏', onTap: () => close(onBookmarks)),
      XDrawerItem(icon: Icons.groups_outlined, label: '本机群组', onTap: () => close(onGroups)),
      XDrawerItem(icon: Icons.group_add_outlined, label: '创建群组', onTap: () => close(onCreateGroup)),
      XDrawerItem(icon: Icons.people_outline, label: '正在关注', onTap: () => close(onFollowingFeed)),
      ...extraItems,
    ];

    return Drawer(
      width: w,
      backgroundColor: HeaderTokens.drawerBg,
      shape: const RoundedRectangleBorder(),
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: () => close(onProfileTap ?? onProfile),
                    child: ClipOval(
                      child: SizedBox.square(
                        dimension: 40,
                        child: avatar ?? const DefaultHeaderAvatar(size: 40),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(displayName,
                      style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                          color: HeaderTokens.text, fontSize: 17, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(handle, style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: HeaderTokens.muted, fontSize: 15)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _Count(n: followingCount, label: '正在关注', onTap: () => close(onFollowingTap)),
                      const SizedBox(width: 20),
                      _Count(n: followersCount, label: '关注者', onTap: () => close(onFollowersTap)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            for (final it in main) _BigItem(item: it),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Divider(height: 1, thickness: 0.5, color: HeaderTokens.divider),
            ),
            _SmallItem(label: '开源许可', onTap: () => close(onLicenses ?? () => showLicensePage(context: nav.context, applicationName: '人大附中论坛'))),
            _SmallItem(label: '关于本机体验版', onTap: () => close(onAbout)),
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 16, 24, 24),
              child: Text(
                '非官方校园社区 · 本机体验版\n内含示例动态，内容仅存于此设备。',
                style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: HeaderTokens.muted, fontSize: 13, height: 1.4),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({required this.n, required this.label, this.onTap});
  final int n;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Text.rich(TextSpan(children: [
        TextSpan(
            text: '$n ',
            style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: HeaderTokens.text, fontWeight: FontWeight.w700, fontSize: 14)),
        TextSpan(text: label, style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: HeaderTokens.muted, fontSize: 14)),
      ])),
    );
  }
}

class _BigItem extends StatelessWidget {
  const _BigItem({required this.item});
  final XDrawerItem item;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: item.onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        child: Row(children: [
          Icon(item.icon, size: 26, color: HeaderTokens.text),
          const SizedBox(width: 24),
          Text(item.label,
              style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: HeaderTokens.text, fontSize: 20, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}

class _SmallItem extends StatelessWidget {
  const _SmallItem({required this.label, this.onTap});
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        child: Text(label,
            style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: HeaderTokens.text, fontSize: 16, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

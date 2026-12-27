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
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/splash/splash_reveal.dart' show SplashBrandAnchor;
import 'package:tweaxy/theme/x_theme.dart'
    show
        XColors,
        XDims,
        XSelectionStroke,
        CampusPalette,
        kXFont,
        kXFontFallback;

/// Local design tokens (mirror of XColors / XDims; integration may swap these
/// for `package:tweaxy/theme/x_theme.dart`).
class HeaderTokens {
  HeaderTokens._();

  // Colors
  static const Color text = XColors.primaryText;
  static const Color selected = Color(
    0xFFFFFFFF,
  ); // measured 255 (selected tab)
  static const Color unselected = Color(
    0xFF989CA1,
  ); // softer secondary hierarchy
  static const Color plusIcon = Color(
    0xFF8C8C8C,
  ); // measured ~130 (antialiased)
  static const Color muted = XColors.secondaryText;
  static const Color divider = XColors.divider;
  static const Color indicator = XColors.schoolAccent;
  static const Color blue = XColors.blue;
  static const Color drawerBg = Color(0xFF000000);

  // Dims (dp)
  static const double headerHeight = XDims.toolbarHeight;
  static const double tabBarHeight = XDims.tabBarHeight;
  static const double avatarSize = 30; // optical balance with the center mark
  static const double sidePadding = 16;
  static const double markWidth = 28; // optical, without changing mark geometry
  static const double actionIconSize =
      24; // orig search 50px glyph ≈ 24dp icon box
  static const double tabFontSize =
      14; // 0.3.1: orig 正在关注 165px/4 chars = 15dp per glyph
  static const double tabHPadding =
      11; // 0.3.1: orig label gap 81px = 29.5dp → ~14.5dp each side
  static const double tabMinWidth =
      0; // 0.3.1: no min width — orig fits 5 tabs before +
  static const double tabListLead =
      4; // 0.3.1: lead+pad = 15dp = orig first label x (42px) // first tab starts at 46px = 17.5dp
  static const double indicatorHeight =
      2; // a deliberate short selection stroke
  static const double plusAreaWidth =
      52; // 0.3.1: orig divider at 943px → + area ≈ 50dp; // list stops at 925px; "+" centred in last 59dp
  static const double fadeWidth = 14; // retain a subtle scrolling affordance
}

/// His original 人/A mark, path verbatim from the APK vector drawable
/// (viewport 223×162 after translate). No ring (ring is splash-only).
class HeaderMark extends StatelessWidget {
  const HeaderMark({
    super.key,
    this.width = HeaderTokens.markWidth,
    this.color = Colors.white,
    this.pulse,
  });

  final double width;
  final Color color;
  final Animation<double>? pulse;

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
      child: CustomPaint(painter: _MarkPainter(color, pulse)),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.color, this.pulse) : super(repaint: pulse);
  final Color color;
  final Animation<double>? pulse;
  static final Path _left = Path()
    ..moveTo(0, 162)
    ..lineTo(117, 0)
    ..lineTo(138, 32)
    ..lineTo(44, 162)
    ..close();
  static final Path _right = Path()
    ..moveTo(94, 112)
    ..lineTo(143, 44)
    ..quadraticBezierTo(144.5, 42, 146, 44)
    ..lineTo(223, 162)
    ..lineTo(168, 162)
    ..cubicTo(168, 126, 132, 99, 94, 112)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 223.0);
    final p = Paint()
      ..color = color
      ..isAntiAlias = true;
    final amount = (pulse?.value ?? 0).clamp(0.0, 1.0);
    // Two authentic strokes separate and resolve, only inside the logo's
    // local paint bounds. The original rest silhouette never changes.
    canvas.save();
    canvas.translate(-12 * amount, -13 * amount);
    canvas.drawPath(_left, p);
    canvas.restore();
    canvas.save();
    canvas.translate(12 * amount, 3 * amount);
    canvas.drawPath(_right, p);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.color != color || old.pulse != pulse;
}

/// Even at the very top, a completed tap gets an honest local response.
/// Repeat taps retarget the same clock; no fake refresh, route, haptic, or
/// endless logo animation. Press/cancel remains standard IconButton feedback.
class _HeaderMarkButton extends StatefulWidget {
  const _HeaderMarkButton({required this.onTap});
  final VoidCallback? onTap;
  @override
  State<_HeaderMarkButton> createState() => _HeaderMarkButtonState();
}

class _HeaderMarkButtonState extends State<_HeaderMarkButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 100),
  );
  var _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      ++_generation;
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  void _tap() {
    if (!MediaQuery.disableAnimationsOf(context)) {
      final generation = ++_generation;
      _pulse.animateTo(1, curve: Curves.easeOutCubic).then((_) {
        if (mounted && generation == _generation) {
          _pulse.animateBack(
            0,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
    widget.onTap?.call();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ShellContact(
    scale: 1,
    radius: 18,
    feedbackSize: const Size.square(36),
    child: IconButton(
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      splashRadius: 18,
      key: const Key('home-mark-tap'),
      tooltip: widget.onTap == null ? '人大附中论坛' : '人大附中论坛，回到顶部',
      onPressed: _tap,
      icon: SplashBrandAnchor(
        child: HeaderMark(
          key: const Key('home-animated-mark'),
          width: 23,
          color: CampusPalette.of(context).primaryText,
          pulse: _pulse,
        ),
      ),
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
    ),
  );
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
      decoration: BoxDecoration(
        color: CampusPalette.of(context).field,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.person_outline,
        size: size * 0.62,
        color: CampusPalette.of(context).secondaryText,
      ),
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
    final p = CampusPalette.of(context);
    final openProfile =
        onAvatarTap ?? () => Scaffold.maybeOf(context)?.openDrawer();
    return ColoredBox(
      color: backgroundColor,
      child: SizedBox(
        height: HeaderTokens.headerHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              _HeaderMarkButton(onTap: onMarkTap),
              Expanded(
                child: Text(
                  '附中论坛',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: kXFont,
                    fontFamilyFallback: kXFontFallback,
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                    color: p.primaryText,
                  ),
                ),
              ),
              ShellContact(
                enabled: onSearchTap != null,
                scale: .96,
                radius: 18,
                feedbackSize: const Size.square(36),
                child: IconButton(
                  splashColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  splashRadius: 18,
                  tooltip: '搜索',
                  onPressed: onSearchTap,
                  iconSize: HeaderTokens.actionIconSize,
                  color: p.primaryText,
                  icon: const _SearchGlyph(),
                ),
              ),
              ShellContact(
                scale: .96,
                radius: 18,
                feedbackSize: const Size.square(36),
                child: IconButton(
                  splashColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  splashRadius: 18,
                  tooltip: '打开个人菜单',
                  onPressed: openProfile,
                  icon: ClipOval(
                    child: SizedBox.square(
                      dimension: 28,
                      child: avatar ?? const DefaultHeaderAvatar(size: 28),
                    ),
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

/// Thin-stroke magnifier like X / his original (Material search is too heavy).
class _SearchGlyph extends StatelessWidget {
  const _SearchGlyph();
  @override
  Widget build(BuildContext context) {
    final c =
        IconTheme.of(context).color ?? CampusPalette.of(context).primaryText;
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
const List<String> kRdfzHomeTabs = <String>[
  '为你推荐',
  '正在关注',
  '本班级',
  '全校',
  '校园',
  '社团',
];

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
    this.compactChannels = false,
    this.allChannels = false,
    this.tabIds,
    this.groupTabIds = const {},
    this.onChannelIdTap,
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

  /// Two primary audiences; other real channel IDs stay accessible in the menu.
  final bool compactChannels;

  /// Real home: all destinations are reachable from the horizontally
  /// scrollable row and the fixed full index. Stable IDs are independent
  /// of names, including local communities with a name identical to a board.
  final bool allChannels;
  final List<String>? tabIds;
  final Set<String> groupTabIds;
  final ValueChanged<String>? onChannelIdTap;

  /// Measured white in X dark mode; pass HeaderTokens.blue for the classic X blue.
  final Color indicatorColor;
  final Color backgroundColor;
  final bool showDivider;

  @override
  Size get preferredSize => const Size.fromHeight(HeaderTokens.tabBarHeight);

  @override
  Widget build(BuildContext context) {
    final ctrl = controller ?? DefaultTabController.of(context);
    final p = CampusPalette.of(context);
    if (allChannels) {
      return _AllChannelBar(
        labels: tabs,
        ids: tabIds ?? tabs,
        groupIds: groupTabIds,
        controller: ctrl,
        onTabTap: onTabTap,
        onChannelIdTap: onChannelIdTap,
        onAddTap: onAddTap,
        background: backgroundColor,
        showDivider: showDivider,
      );
    }
    final classIndex = tabs.indexOf('本班级');
    final schoolIndex = tabs.indexOf('全校');
    if (compactChannels && classIndex >= 0 && schoolIndex >= 0) {
      return _CompactChannelBar(
        tabs: tabs,
        controller: ctrl,
        classIndex: classIndex,
        schoolIndex: schoolIndex,
        onTabTap: onTabTap,
        onAddTap: onAddTap,
        background: backgroundColor,
        showDivider: showDivider,
      );
    }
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
                    colors: const [
                      Colors.white,
                      Colors.white,
                      Colors.transparent,
                    ],
                    stops: [
                      0,
                      math.max(0, 1 - HeaderTokens.fadeWidth / rect.width),
                      1,
                    ],
                  ).createShader(rect),
                  child: AnimatedBuilder(
                    animation: ctrl,
                    builder: (context, _) => TabBar(
                      controller: ctrl,
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      padding: const EdgeInsets.only(
                        left: HeaderTokens.tabListLead,
                        right: HeaderTokens.fadeWidth,
                      ),
                      labelPadding: EdgeInsets.zero,
                      dividerColor: Colors.transparent,
                      dividerHeight: 0,
                      overlayColor: WidgetStateProperty.resolveWith(
                        (states) =>
                            states.contains(WidgetState.focused) ||
                                states.contains(WidgetState.hovered)
                            ? p.pressed
                            : Colors.transparent,
                      ),
                      splashBorderRadius: BorderRadius.circular(20),
                      splashFactory: NoSplash.splashFactory,
                      indicatorSize: TabBarIndicatorSize.tab,
                      indicatorAnimation:
                          MediaQuery.disableAnimationsOf(context)
                          ? TabIndicatorAnimation.linear
                          : TabIndicatorAnimation.elastic,
                      indicator: XSelectionStroke(
                        color: indicatorColor == HeaderTokens.indicator
                            ? p.schoolAccent
                            : indicatorColor,
                        position: ctrl.animation,
                        sectionColors: indicatorColor == HeaderTokens.indicator
                            ? tabs.map(p.boardAccent).toList(growable: false)
                            : null,
                        elastic: !MediaQuery.disableAnimationsOf(context),
                      ),
                      labelColor: p.primaryText,
                      unselectedLabelColor: p.secondaryText,
                      labelStyle:
                          (Theme.of(context).textTheme.titleSmall ??
                                  const TextStyle(
                                    fontFamily: kXFont,
                                    fontFamilyFallback: kXFontFallback,
                                  ))
                              .copyWith(
                                fontSize: HeaderTokens.tabFontSize,
                                fontWeight: FontWeight.w700,
                                height: 1.2,
                              ),
                      unselectedLabelStyle:
                          (Theme.of(context).textTheme.titleSmall ??
                                  const TextStyle(
                                    fontFamily: kXFont,
                                    fontFamilyFallback: kXFontFallback,
                                  ))
                              .copyWith(
                                fontSize: HeaderTokens.tabFontSize,
                                fontWeight: FontWeight.w500,
                                height: 1.2,
                              ),
                      onTap: (i) {
                        if (i == 0 &&
                            ctrl.index == 0 &&
                            !ctrl.indexIsChanging) {
                          onFeedMenuTap?.call();
                        }
                        onTabTap?.call(i);
                      },
                      tabs: [
                        for (var i = 0; i < tabs.length; i++)
                          _XTab(
                            label: tabs[i],
                            chevron:
                                showFeedChevron &&
                                onFeedMenuTap != null &&
                                i == 0,
                          ),
                      ],
                    ),
                  ),
                ),
                if (showDivider)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Divider(
                      height: 0.5,
                      thickness: 0.5,
                      color: p.divider,
                    ),
                  ),
              ],
            ),
          ),
          // 0.3.1: thin grey separator before "+" as in his original (943px).
          Container(width: 1, height: 22, color: p.divider),
          SizedBox(
            width: HeaderTokens.plusAreaWidth - 1,
            child: IconButton(
              tooltip: '管理分区',
              onPressed: onAddTap,
              icon: Icon(
                Icons.add,
                size: 22,
                color: p.secondaryText,
                weight: 300,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A hardware-width-aware strip with no mask that fades/cuts the last
/// label. On ordinary phones all six compact board names fit; when there
/// are joined groups or larger text the user can swipe and the fixed
/// index always exposes the complete full names.
class _AllChannelBar extends StatelessWidget {
  const _AllChannelBar({
    required this.labels,
    required this.ids,
    required this.groupIds,
    required this.controller,
    required this.onTabTap,
    required this.onChannelIdTap,
    required this.onAddTap,
    required this.background,
    required this.showDivider,
  });
  final List<String> labels, ids;
  final Set<String> groupIds;
  final TabController controller;
  final ValueChanged<int>? onTabTap;
  final ValueChanged<String>? onChannelIdTap;
  final VoidCallback? onAddTap;
  final Color background;
  final bool showDivider;

  static const _manage = 'action:manage-communities';
  void _choose(int index) {
    if (index < 0 || index >= ids.length) return;
    _chooseId(ids[index]);
  }

  void _chooseId(String id) {
    if (id == _manage) {
      onAddTap?.call();
      return;
    }
    // PopupMenuButtonState uses the *latest* widget callback when an open
    // menu closes. Its result must itself be the stable ID, not an old
    // integer index that could refer to a different group after a rebuild.
    if (!ids.contains(id)) return;
    if (onChannelIdTap != null) {
      onChannelIdTap!(id);
      return;
    }
    final index = ids.indexOf(id);
    if (index < 0 || index >= controller.length) return;
    controller.animateTo(index);
    onTabTap?.call(index);
  }

  String _display(int i) => groupIds.contains(ids[i])
      ? labels[i]
      : switch (ids[i]) {
          '为你推荐' => '推荐',
          '正在关注' => '关注',
          '本班级' => '本班',
          _ => labels[i],
        };
  String _spoken(int i) => groupIds.contains(ids[i])
      ? '${labels[i]}，已加入社群，仅成员可见'
      : ids[i] == '本班级'
      ? '本班级，仅本班可见'
      : labels[i];

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final textStyle =
        (Theme.of(context).textTheme.titleSmall ??
                const TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                ))
            .copyWith(
              fontSize: HeaderTokens.tabFontSize,
              fontWeight: FontWeight.w600,
              height: 1.2,
            );
    return ColoredBox(
      color: background,
      child: SizedBox(
        height: HeaderTokens.tabBarHeight,
        child: Stack(
          children: [
            Row(
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      TabBar(
                        key: const Key('channel-scroll-strip'),
                        controller: controller,
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        padding: const EdgeInsets.only(left: 4, right: 4),
                        labelPadding: EdgeInsets.zero,
                        dividerColor: Colors.transparent,
                        dividerHeight: 0,
                        overlayColor: WidgetStateProperty.resolveWith(
                          (states) =>
                              states.contains(WidgetState.focused) ||
                                  states.contains(WidgetState.hovered)
                              ? p.pressed
                              : Colors.transparent,
                        ),
                        splashBorderRadius: BorderRadius.circular(20),
                        splashFactory: NoSplash.splashFactory,
                        // Custom stroke paints inside this row. Flutter's default
                        // extra 2dp bottom padding would otherwise reduce the
                        // semantic button itself to 46dp.
                        indicatorWeight: 0,
                        enableFeedback: false,
                        indicatorSize: TabBarIndicatorSize.tab,
                        indicatorAnimation: reduced
                            ? TabIndicatorAnimation.linear
                            : TabIndicatorAnimation.elastic,
                        indicator: XSelectionStroke(
                          color: p.schoolAccent,
                          position: controller.animation,
                          sectionColors: [
                            for (var i = 0; i < labels.length; i++)
                              p.boardAccent(
                                groupIds.contains(ids[i]) ? '群组' : ids[i],
                              ),
                          ],
                          elastic: !reduced,
                        ),
                        labelColor: p.primaryText,
                        unselectedLabelColor: p.secondaryText,
                        labelStyle: textStyle,
                        unselectedLabelStyle: textStyle.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                        onTap: onTabTap,
                        tabs: [
                          for (var i = 0; i < labels.length; i++)
                            _CompleteChannelTab(
                              key: ValueKey('home-channel-${ids[i]}'),
                              text: _display(i),
                              group: groupIds.contains(ids[i]),
                              locked: ids[i] == '本班级',
                              semantics: _spoken(i),
                              onTap: () => _choose(i),
                            ),
                        ],
                      ),
                      Positioned(
                        top: 0,
                        bottom: 0,
                        right: 0,
                        width: 9,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [background.withAlpha(0), background],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // The fixed overflow arrow sits on the same paper as the
                // horizontally moving titles. No hard divider cuts a glyph.
                SizedBox.square(
                  dimension: 48,
                  child: PopupMenuButton<String>(
                    key: const Key('all-home-channels'),
                    splashRadius: 18,
                    tooltip: '其他分区与排序',
                    color: p.raisedSurface,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: p.divider, width: .5),
                    ),
                    icon: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 23,
                    ),
                    onSelected: _chooseId,
                    itemBuilder: (context) => [
                      for (var i = 0; i < labels.length; i++) ...[
                        if (groupIds.contains(ids[i]) &&
                            (i == 0 || !groupIds.contains(ids[i - 1])))
                          const PopupMenuDivider(height: 8),
                        PopupMenuItem<String>(
                          value: ids[i],
                          child: Semantics(
                            label: _spoken(i),
                            excludeSemantics: true,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    labels[i],
                                    style: const TextStyle(fontSize: 15),
                                  ),
                                ),
                                if (groupIds.contains(ids[i])) ...[
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.groups_outlined,
                                    size: 17,
                                    color: p.secondaryText,
                                  ),
                                ],
                                if (i == controller.index)
                                  Icon(
                                    Icons.check,
                                    size: 18,
                                    color: p.schoolAccent,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (onAddTap != null) ...[
                        const PopupMenuDivider(),
                        const PopupMenuItem<String>(
                          value: _manage,
                          child: Row(
                            children: [
                              Expanded(child: Text('管理分区')),
                              SizedBox(width: 8),
                              Icon(Icons.tune_rounded, size: 18),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (showDivider)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Divider(height: .5, thickness: .5, color: p.divider),
              ),
          ],
        ),
      ),
    );
  }
}

class _CompleteChannelTab extends StatelessWidget
    implements PreferredSizeWidget {
  const _CompleteChannelTab({
    super.key,
    required this.text,
    required this.group,
    required this.locked,
    required this.semantics,
    required this.onTap,
  });
  final String text, semantics;
  final bool group, locked;
  final VoidCallback onTap;
  @override
  Size get preferredSize => const Size.fromHeight(HeaderTokens.tabBarHeight);
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: semantics,
    onTap: onTap,
    excludeSemantics: true,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 48, maxWidth: 210),
      child: ShellContact(
        scale: 1,
        radius: 18,
        feedbackInsets: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        child: Tab(
          height: HeaderTokens.tabBarHeight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (group) ...[
                  Icon(
                    Icons.groups_outlined,
                    size: 14,
                    color: CampusPalette.of(context).secondaryText,
                  ),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
                if (locked) ...[
                  const SizedBox(width: 3),
                  Icon(
                    Icons.lock_outline,
                    size: 12,
                    color: CampusPalette.of(context).secondaryText,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The two audience tabs use the original controller and page IDs. No second
/// navigation state or filtered list can drift away from the actual feed.
class _CompactChannelBar extends StatelessWidget {
  const _CompactChannelBar({
    required this.tabs,
    required this.controller,
    required this.classIndex,
    required this.schoolIndex,
    required this.onTabTap,
    required this.onAddTap,
    required this.background,
    required this.showDivider,
  });
  final List<String> tabs;
  final TabController controller;
  final int classIndex, schoolIndex;
  final ValueChanged<int>? onTabTap;
  final VoidCallback? onAddTap;
  final Color background;
  final bool showDivider;
  void _pick(int index) {
    if (index == -1) {
      onAddTap?.call();
      return;
    }
    controller.animateTo(index);
    onTabTap?.call(index);
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final animation = controller.animation ?? controller;
    double amount() =>
        controller.animation?.value ?? controller.index.toDouble();

    return SizedBox(
      height: HeaderTokens.tabBarHeight,
      child: ColoredBox(
        color: background,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final slot = math.min(100.0, (constraints.maxWidth - 96) / 2);
            return AnimatedBuilder(
              // Route/semantics only update when the selected index changes.
              // The continuous swipe clock below only animates the ink and
              // two text colours. The menu and hit-target row remain mounted.
              animation: controller,
              builder: (context, _) {
                final inPrimary =
                    controller.index == classIndex ||
                    controller.index == schoolIndex;
                Widget entry(int index, String label, bool locked) => SizedBox(
                  width: slot,
                  height: HeaderTokens.tabBarHeight,
                  child: Semantics(
                    button: true,
                    selected: controller.index == index,
                    label: locked ? '本班级，仅本班可见' : '全校',
                    onTap: () => _pick(index),
                    excludeSemantics: true,
                    child: InkWell(
                      onTap: () => _pick(index),
                      splashColor: Colors.transparent,
                      highlightColor: Colors.transparent,
                      child: ShellContact(
                        radius: 18,
                        scale: 1,
                        feedbackInsets: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: AnimatedBuilder(
                                  animation: animation,
                                  builder: (_, _) => Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: kXFont,
                                      fontFamilyFallback: kXFontFallback,
                                      fontSize: 16,
                                      height: 1.15,
                                      color: Color.lerp(
                                        p.primaryText,
                                        p.secondaryText,
                                        (amount() - index).abs().clamp(
                                          0.0,
                                          1.0,
                                        ),
                                      ),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              if (locked && scale < 1.5) ...[
                                const SizedBox(width: 3),
                                Icon(
                                  Icons.lock_outline,
                                  size: 12,
                                  color: p.secondaryText,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
                return AnimatedBuilder(
                  animation: animation,
                  // Keep the concrete row/menu/gesture targets as the child.
                  // Indicator geometry stays a real render box for drag and
                  // accessibility tests; no offscreen surface or snapshot.
                  child: Row(
                    children: [
                      const SizedBox(width: 4),
                      entry(classIndex, '本班', true),
                      entry(schoolIndex, '全校', false),
                      const Spacer(),
                      PopupMenuButton<int>(
                        tooltip: '其他分区与排序',
                        onSelected: _pick,
                        itemBuilder: (context) => [
                          for (var i = 0; i < tabs.length; i++)
                            if (i != classIndex && i != schoolIndex)
                              PopupMenuItem(
                                value: i,
                                child: Row(
                                  children: [
                                    Expanded(child: Text(tabs[i])),
                                    if (i == controller.index)
                                      Icon(Icons.check, color: p.blue),
                                  ],
                                ),
                              ),
                          if (onAddTap != null) ...[
                            const PopupMenuDivider(),
                            const PopupMenuItem(value: -1, child: Text('管理分区')),
                          ],
                        ],
                        child: SizedBox(
                          width: inPrimary ? 48 : 88,
                          height: 48,
                          child: Center(
                            child: inPrimary
                                ? Icon(
                                    Icons.tune_rounded,
                                    color: p.secondaryText,
                                    size: 22,
                                  )
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          tabs[controller.index],
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: p.primaryText,
                                          ),
                                        ),
                                      ),
                                      Icon(
                                        Icons.keyboard_arrow_down,
                                        size: 16,
                                        color: p.secondaryText,
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
                  builder: (context, row) {
                    final current = amount();
                    final slide =
                        ((current - classIndex) / (schoolIndex - classIndex))
                            .clamp(0.0, 1.0);
                    final inkWidth =
                        44.0 + (reduced ? 0 : 10 * math.sin(math.pi * slide));
                    final primaryAlpha =
                        (1 -
                                (current -
                                        (classIndex +
                                            slide * (schoolIndex - classIndex)))
                                    .abs())
                            .clamp(0.0, 1.0);
                    return Stack(
                      children: [
                        row!,
                        if (showDivider)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: Divider(
                              height: .5,
                              thickness: .5,
                              color: p.divider,
                            ),
                          ),
                        if (primaryAlpha > .001)
                          Positioned(
                            key: const Key('home-channel-indicator'),
                            left: 4 + slot / 2 - inkWidth / 2 + slot * slide,
                            bottom: 1,
                            width: inkWidth,
                            height: 2.5,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: p.blue.withValues(alpha: primaryAlpha),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            );
          },
        ),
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
      child: ShellContact(
        scale: 1,
        radius: 18,
        feedbackInsets: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        child: Tab(
          height: HeaderTokens.tabBarHeight,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: HeaderTokens.tabHPadding,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(label, maxLines: 1, softWrap: false),
                if (chevron) ...[
                  SizedBox(width: 4),
                  // X: grey thin chevron (285–311px, mid-grey 160)
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: CampusPalette.of(context).secondaryText,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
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
    this.backgroundColor,
  });

  final XHomeHeader header;
  final XHomeTabBar tabBar;
  final Color? backgroundColor;

  static const double height =
      HeaderTokens.headerHeight + HeaderTokens.tabBarHeight;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: backgroundColor ?? CampusPalette.of(context).headerBg,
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
    this.onJoinGroup,
    this.onFollowingFeed,
    this.onLicenses,
    this.onAbout,
    this.extraItems = const [],
  });

  final String displayName;
  final String handle;
  final int followingCount;
  final int? followersCount;
  final Widget? avatar;
  final VoidCallback? onProfileTap;
  final VoidCallback? onFollowingTap;
  final VoidCallback? onFollowersTap;

  // Menu mapped to his app's features (X: 个人资料 / 书签 / 列表 / 社群 …).
  final VoidCallback? onProfile; // 个人主页
  final VoidCallback? onBookmarks; // 我的收藏
  final VoidCallback? onGroups; // 本机群组
  final VoidCallback? onCreateGroup; // 创建社群
  final VoidCallback? onJoinGroup; // 加入社群
  final VoidCallback? onFollowingFeed; // 正在关注
  final VoidCallback? onLicenses; // 开源许可
  final VoidCallback? onAbout; // 关于本机体验版
  final List<XDrawerItem> extraItems;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final w = math.min(
      MediaQuery.sizeOf(context).width * 0.82,
      320.0,
    ); // X ≈ 80% width
    final nav = Navigator.of(context);
    Future<void> close(VoidCallback? f) async {
      await nav.maybePop();
      if (f != null && nav.mounted) f();
    }

    final main = <XDrawerItem>[
      XDrawerItem(
        icon: Icons.person_outline,
        label: '个人主页',
        onTap: () => close(onProfile),
      ),
      XDrawerItem(
        icon: Icons.bookmark_border,
        label: '我的收藏',
        onTap: () => close(onBookmarks),
      ),
      XDrawerItem(
        icon: Icons.people_outline,
        label: '正在关注',
        onTap: () => close(onFollowingFeed),
      ),
      XDrawerItem(
        icon: Icons.groups_outlined,
        label: '本机社群',
        onTap: () => close(onGroups),
      ),
      XDrawerItem(
        icon: Icons.group_add_outlined,
        label: '创建社群',
        onTap: () => close(onCreateGroup),
      ),
      if (onJoinGroup != null)
        XDrawerItem(
          icon: Icons.explore_outlined,
          label: '加入社群',
          onTap: () => close(onJoinGroup),
        ),
      for (final item in extraItems)
        XDrawerItem(
          icon: item.icon,
          label: item.label,
          onTap: () => close(item.onTap),
        ),
    ];

    return Drawer(
      width: w,
      backgroundColor: p.background,
      shape: const RoundedRectangleBorder(),
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: () => close(onProfileTap ?? onProfile),
                    behavior: HitTestBehavior.opaque,
                    child: SizedBox.square(
                      dimension: 48,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: ClipOval(
                          child: SizedBox.square(
                            dimension: 40,
                            child:
                                avatar ?? const DefaultHeaderAvatar(size: 40),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    displayName,
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: p.primaryText,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    handle,
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: p.secondaryText,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 12,
                    children: [
                      _Count(
                        n: followingCount,
                        label: '正在关注',
                        onTap: () => close(onFollowingTap),
                      ),
                      if (followersCount != null || onFollowersTap != null)
                        _Count(
                          n: followersCount,
                          label: '关注者',
                          onTap: onFollowersTap == null
                              ? null
                              : () => close(onFollowersTap),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < main.length; i++) ...[
              if (i == 3 ||
                  (i == main.length - extraItems.length &&
                      extraItems.isNotEmpty))
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 5,
                  ),
                  child: Divider(height: .5, thickness: .5, color: p.divider),
                ),
              _BigItem(item: main[i]),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Divider(height: 1, thickness: 0.5, color: p.divider),
            ),
            _SmallItem(
              label: '开源许可',
              onTap: () => close(
                onLicenses ??
                    () => showLicensePage(
                      context: nav.context,
                      applicationName: '人大附中论坛',
                    ),
              ),
            ),
            _SmallItem(label: '关于本机体验版', onTap: () => close(onAbout)),
          ],
        ),
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({required this.n, required this.label, this.onTap});
  final int? n;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: ShellContact(
        enabled: onTap != null,
        radius: 18,
        feedbackInsets: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            child: Text.rich(
              TextSpan(
                children: [
                  if (n != null)
                    TextSpan(
                      text: '$n ',
                      style: TextStyle(
                        fontFamily: kXFont,
                        fontFamilyFallback: kXFontFallback,
                        color: CampusPalette.of(context).primaryText,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  TextSpan(
                    text: label,
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: CampusPalette.of(context).secondaryText,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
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
      borderRadius: BorderRadius.circular(12),
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      child: ShellContact(
        enabled: item.onTap != null,
        radius: 12,
        feedbackInsets: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        scale: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Icon(
                  item.icon,
                  size: 20,
                  color: CampusPalette.of(context).primaryText,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    item.label,
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: CampusPalette.of(context).primaryText,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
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
      borderRadius: BorderRadius.circular(12),
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      child: ShellContact(
        enabled: onTap != null,
        radius: 12,
        scale: 1,
        feedbackInsets: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: CampusPalette.of(context).secondaryText,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

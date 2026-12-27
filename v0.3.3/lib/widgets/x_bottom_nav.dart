// X-style bottom navigation for 人大附中论坛 (RDFZ Forum 0.3.0).
// Drop at: lib/widgets/x_bottom_nav.dart
//
// Measured from X Android scroll recording (1080x2400, DPR ≈ 2.75 → 393dp wide),
// frame ref/v2full/f001.png — see README.md for numbers.
//
// Self-contained (flutter SDK only). Colours are local constants mirroring the
// X dark palette; the integrator may swap them for XColors from
// package:tweaxy/theme/x_theme.dart once that part lands.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:tweaxy/widgets/x_icons.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/theme/x_theme.dart'
    show CampusPalette, XDims, kXFont, kXFontFallback;

/// Glyphs drawn by [XNavIconPainter], close to X's line icons.
enum XNavGlyph { home, search, bookmark, profile, notifications, messages }

class XBottomNavItem {
  const XBottomNavItem({
    required this.glyph,
    required this.label,
    this.badgeCount = 0,
    this.showDot = false,
  });

  final XNavGlyph glyph;

  /// Used for semantics/tooltips only — X shows no visible labels.
  final String label;

  /// Number badge (blue circle, white digits) at icon top-right. 0 = none.
  final int badgeCount;

  /// Small blue dot without number (X uses it for "new posts" on home).
  final bool showDot;

  XBottomNavItem copyWith({int? badgeCount, bool? showDot}) => XBottomNavItem(
    glyph: glyph,
    label: label,
    badgeCount: badgeCount ?? this.badgeCount,
    showDot: showDot ?? this.showDot,
  );
}

/// Default 4 tabs from the original app: 首页 / 搜索 / 收藏 / 我的.
const List<XBottomNavItem> kForumNavItems = <XBottomNavItem>[
  XBottomNavItem(glyph: XNavGlyph.home, label: '首页'),
  XBottomNavItem(glyph: XNavGlyph.search, label: '搜索'),
  XBottomNavItem(glyph: XNavGlyph.bookmark, label: '收藏'),
  XBottomNavItem(glyph: XNavGlyph.profile, label: '我的'),
];

class XNavDims {
  XNavDims._();

  /// Bar content height above the system gesture inset (158px/2.75 ≈ 57.5dp
  /// measured incl. a ~4dp inset on the recording device → 53dp content).
  static const double barHeight = XDims.navBarHeight;

  /// Icon box (glyph drawn inside ~21–22dp, measured 58px/2.75).
  static const double iconSize = 24;
  static const double badgeDiameter = 16; // 44px / 2.75
  static const double badgeFontSize = 11;
  static const double dotDiameter = 6;
  static const double dividerWidth = 0.5;
}

class _NavColors {
  static const Color icon = Color(0xFFE7E9EA); // X primary text
}

/// X-style bottom navigation bar.
///
/// [visibility] 1.0 = fully shown, 0.0 = slid fully below the screen. Drive
/// it from the scroll scaffold (X hides the bar progressively while scrolling
/// down and brings it back progressively while scrolling up; frames f005→f008
/// show the bar sliding down and fading in ~3 frames ≈ 120 ms).
class XBottomNav extends StatelessWidget {
  const XBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.items = kForumNavItems,
    this.visibility = 1.0,
    this.onReselect,
    this.onCompose,
    this.bare = false,
  });

  /// true → icons row only (host draws the frosted bar + handles hiding).
  final bool bare;

  final int currentIndex;
  final ValueChanged<int> onTap;

  /// Called when the already-selected tab is tapped again (X scrolls to top).
  final ValueChanged<int>? onReselect;

  /// Action (not a destination); original four destination indices remain stable.
  final VoidCallback? onCompose;
  final List<XBottomNavItem> items;
  final double visibility;

  /// Total height including the bottom system inset.
  static double fullHeight(BuildContext context) =>
      XNavDims.barHeight + MediaQuery.paddingOf(context).bottom;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final double inset = MediaQuery.paddingOf(context).bottom;
    final double h = XNavDims.barHeight + inset;
    final motion = ShellNavMotion.maybeOf(context);
    final ime = motion?.keyboardInset ?? 0;
    final double raw = MediaQuery.disableAnimationsOf(context)
        ? (visibility > .5 ? 1 : 0)
        : visibility.clamp(0.0, 1.0);
    // When the real keyboard moves in, the bar follows the available travel
    // instead of sitting over suggestion rows above the keyboard.
    final keyboardVisibility = 1 - (ime / math.max(h, 1)).clamp(0.0, 1.0);
    final double v = raw * keyboardVisibility;
    final connected =
        motion != null &&
        motion.selected == currentIndex &&
        items.length == motion.from.length;
    final buttons = Row(
      children: <Widget>[
        for (int i = 0; i < items.length; i++) ...[
          if (onCompose != null && i == items.length ~/ 2)
            Expanded(child: _ComposeButton(onTap: onCompose!)),
          Expanded(
            child: _NavButton(
              item: items[i],
              selectionMotion: connected ? motion : null,
              index: i,
              selected: i == currentIndex,
              onTap: () {
                if (i == currentIndex) {
                  onReselect?.call(i);
                } else {
                  onTap(i);
                }
              },
            ),
          ),
        ],
      ],
    );
    // A single sliding selection surface under the real button row.
    // AnimatedAlign starts from the currently painted location on retarget.
    final index = currentIndex.clamp(0, math.max(0, items.length - 1));
    final alignment = Alignment(
      items.length <= 1 ? 0 : -1 + 2 * index / (items.length - 1),
      0,
    );
    final Widget row = SizedBox(
      height: XNavDims.barHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (items.isNotEmpty && onCompose == null)
            IgnorePointer(
              child: AnimatedAlign(
                alignment: alignment,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: SceneMotion.snap,
                child: FractionallySizedBox(
                  widthFactor: 1 / items.length,
                  child: Center(
                    child: Container(
                      width: 38,
                      height: 30,
                      decoration: BoxDecoration(
                        color: p.accentFill.withValues(alpha: .20),
                        borderRadius: BorderRadius.circular(15),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          buttons,
        ],
      ),
    );
    if (bare) {
      return DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: p.divider, width: .5)),
        ),
        child: row,
      );
    }
    final Widget bar = Container(
      height: h,
      padding: EdgeInsets.only(bottom: inset),
      decoration: BoxDecoration(color: p.background),
      // Paint the hairline without consuming 0.5 dp of the 48 dp touch row.
      foregroundDecoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: p.divider, width: XNavDims.dividerWidth),
        ),
      ),
      child: row,
    );

    // Keep the same focus/interaction subtree at all visibility values.
    return Transform.translate(
      offset: Offset(0, h * (1 - v)),
      child: ExcludeFocus(
        excluding: v < .05,
        child: ExcludeSemantics(
          excluding: v < .05,
          child: IgnorePointer(ignoring: v < .05, child: bar),
        ),
      ),
    );
  }
}

class _ComposeButton extends StatelessWidget {
  const _ComposeButton({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Semantics(
      key: const Key('nav-compose'),
      button: true,
      label: '发帖',
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: '发帖',
        excludeFromSemantics: true,
        child: InkResponse(
          onTap: onTap,
          containedInkWell: true,
          excludeFromSemantics: true,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          radius: 24,
          child: ElasticPress(
            tint: p.background.withAlpha(38),
            radius: 16,
            feedbackSize: const Size.square(32),
            paintInkOverChild: true,
            scale: 1,
            child: Center(
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: p.primaryText,
                  shape: BoxShape.circle,
                ),
                child: XIcon(XIcons.plus, color: p.background, size: 22),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
    required this.index,
    this.selectionMotion,
  });

  final XBottomNavItem item;
  final ShellNavMotion? selectionMotion;
  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: item.label,
        excludeFromSemantics: true,
        child: InkResponse(
          onTap: onTap,
          excludeFromSemantics: true,
          containedInkWell: true,
          highlightShape: BoxShape.circle,
          radius: 18,
          highlightColor: Colors.transparent,
          splashColor: Colors.transparent,
          child: ElasticPress(
            tint: p.pressed,
            radius: 18,
            feedbackSize: const Size.square(36),
            scale: 1,
            child: Center(
              child: SizedBox(
                width: XNavDims.iconSize + 16,
                height: XNavDims.iconSize + 12,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: <Widget>[
                    if (selectionMotion != null)
                      // Only icons whose painted weight is changing listen to
                      // the existing shell clock. A tap updates route semantics
                      // immediately; its tiny, reversible ink response is paint.
                      if (selectionMotion!.from[index] ==
                          (index == selectionMotion!.selected ? 1.0 : 0.0))
                        XIcon(
                          _sharedNavIcon(item.glyph, selected),
                          size: 22,
                          color: selected ? p.schoolAccent : p.secondaryText,
                        )
                      else
                        RepaintBoundary(
                          child: CustomPaint(
                            key: ValueKey('shell-nav-ink-$index'),
                            size: const Size.square(22),
                            painter: ShellNavInkPainter(
                              motion: selectionMotion!,
                              index: index,
                              glyph: item.glyph,
                              inactiveColor: p.secondaryText,
                              activeColor: p.schoolAccent,
                            ),
                          ),
                        )
                    else
                      AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : SceneMotion.feedback,
                        switchInCurve: SceneMotion.snap,
                        switchOutCurve: Curves.easeIn,
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.center,
                          children: [
                            if (previous.isNotEmpty) previous.last,
                            if (current != null) current,
                          ],
                        ),
                        child: XIcon(
                          _sharedNavIcon(item.glyph, selected),
                          key: ValueKey<bool>(selected),
                          size: 22,
                          color: selected ? p.schoolAccent : p.secondaryText,
                        ),
                      ),
                    if (item.badgeCount > 0)
                      Positioned(
                        left: 20 + 2,
                        top: -2,
                        child: _Badge(count: item.badgeCount),
                      )
                    else if (item.showDot)
                      const Positioned(left: 20 + 6, top: 2, child: _Dot()),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A single paint-only transition on the shell's existing selection clock.
/// The endpoint vectors are unchanged. At intermediate weights the selected
/// ink grows into a fixed outline: no glyph scaling or bar translation.
/// There is no animated layout, second ticker, or broad opacity compositor.
class ShellNavInkPainter extends CustomPainter {
  ShellNavInkPainter({
    required this.motion,
    required this.index,
    required this.glyph,
    required this.inactiveColor,
    required this.activeColor,
  }) : super(repaint: motion.progress);

  final ShellNavMotion motion;
  final int index;
  final XNavGlyph glyph;
  final Color inactiveColor, activeColor;

  double get weight => motion.weight(index).clamp(0.0, 1.0);
  double get inkScale => 1;

  @override
  void paint(Canvas canvas, Size size) {
    final w = weight;
    final stroke = size.shortestSide * XIconSizes.strokeRatio;
    final inactive = _sharedNavIcon(glyph, false);
    final active = _sharedNavIcon(glyph, true);
    void draw(XIcons icon, Color color, [double? width]) {
      XIconPainter(
        icon,
        color: color,
        strokeWidth: width ?? stroke,
      ).paint(canvas, size);
    }

    if (w <= 0) {
      draw(inactive, inactiveColor);
      return;
    }
    if (w >= 1) {
      draw(active, activeColor);
      return;
    }
    final color = Color.lerp(inactiveColor, activeColor, w)!;
    if (glyph == XNavGlyph.search) {
      // The search states share identical geometry; thicken one live stroke.
      draw(inactive, color, stroke * (1 + .35 * w));
    } else if (inactive == active) {
      draw(inactive, color);
    } else if (glyph == XNavGlyph.home) {
      // Preserve both unique door shapes and the existing glyph-local cutout.
      // The underlying icon may use its original tiny mask; no widget-level
      // Opacity layers or new broad saveLayer are introduced here.
      draw(inactive, color.withValues(alpha: 1 - w));
      draw(active, color.withValues(alpha: w));
    } else {
      // Bookmark/person/bell share their outlines. Keep one solid contour
      // while the matching selected fill grows, instead of two ghost icons.
      draw(active, color.withValues(alpha: w));
      draw(inactive, color);
    }
  }

  @override
  bool shouldRepaint(ShellNavInkPainter old) =>
      old.motion != motion ||
      old.index != index ||
      old.glyph != glyph ||
      old.inactiveColor != inactiveColor ||
      old.activeColor != activeColor;
}

class _Badge extends StatelessWidget {
  const _Badge({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final String text = count > 99 ? '99+' : '$count';
    return Container(
      constraints: const BoxConstraints(
        minWidth: XNavDims.badgeDiameter,
        minHeight: XNavDims.badgeDiameter,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: p.badge,
        borderRadius: BorderRadius.circular(XNavDims.badgeDiameter / 2),
        border: Border.all(color: p.raisedSurface, width: 1.5),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        style: TextStyle(
          fontFamily: kXFont,
          fontFamilyFallback: kXFontFallback,
          color: p.onAccent,
          fontSize: XNavDims.badgeFontSize,
          fontWeight: FontWeight.w700,
          height: 1.1,
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot();
  @override
  Widget build(BuildContext context) => Container(
    width: XNavDims.dotDiameter,
    height: XNavDims.dotDiameter,
    decoration: BoxDecoration(
      color: CampusPalette.of(context).badge,
      shape: BoxShape.circle,
    ),
  );
}

/// Line icon in X's style; [filled] = selected state.
class XNavIcon extends StatelessWidget {
  const XNavIcon({
    super.key,
    required this.glyph,
    required this.filled,
    this.size = XNavDims.iconSize,
    this.color = _NavColors.icon,
  });

  final XNavGlyph glyph;
  final bool filled;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: XNavIconPainter(glyph: glyph, filled: filled, color: color),
  );
}

/// Draws glyphs on a 24×24 design grid, scaled to the canvas.
class XNavIconPainter extends CustomPainter {
  XNavIconPainter({
    required this.glyph,
    required this.filled,
    required this.color,
  });

  final XNavGlyph glyph;
  final bool filled;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = filled ? 2.6 : 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Paint fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    switch (glyph) {
      case XNavGlyph.home:
        _home(canvas, stroke, fill);
      case XNavGlyph.search:
        _search(canvas, stroke);
      case XNavGlyph.bookmark:
        _bookmark(canvas, stroke, fill);
      case XNavGlyph.profile:
        _profile(canvas, stroke, fill);
      case XNavGlyph.notifications:
        _bell(canvas, stroke, fill);
      case XNavGlyph.messages:
        _bubble(canvas, stroke, fill);
    }
    canvas.restore();
  }

  void _home(Canvas c, Paint s, Paint f) {
    // Rounded house, X style: roof peak, flat base, door notch when outlined.
    final Path p = Path()
      ..moveTo(3.2, 10.4)
      ..lineTo(12, 3.4)
      ..lineTo(20.8, 10.4)
      ..lineTo(20.8, 19.2)
      ..quadraticBezierTo(20.8, 20.8, 19.2, 20.8)
      ..lineTo(4.8, 20.8)
      ..quadraticBezierTo(3.2, 20.8, 3.2, 19.2)
      ..close();
    if (filled) {
      c.drawPath(p, f);
      c.drawPath(p, s..strokeWidth = 1.2);
    } else {
      c.drawPath(p, s);
      final Path door = Path()
        ..moveTo(9.4, 20.8)
        ..lineTo(9.4, 15.2)
        ..quadraticBezierTo(9.4, 14, 10.6, 14)
        ..lineTo(13.4, 14)
        ..quadraticBezierTo(14.6, 14, 14.6, 15.2)
        ..lineTo(14.6, 20.8);
      c.drawPath(door, s);
    }
  }

  void _search(Canvas c, Paint s) {
    // X fills nothing for search; selection = heavier stroke.
    c.drawCircle(const Offset(10.6, 10.6), 6.9, s);
    c.drawLine(const Offset(15.7, 15.7), const Offset(20.6, 20.6), s);
  }

  void _bookmark(Canvas c, Paint s, Paint f) {
    final Path p = Path()
      ..moveTo(5.5, 4.8)
      ..quadraticBezierTo(5.5, 3, 7.3, 3)
      ..lineTo(16.7, 3)
      ..quadraticBezierTo(18.5, 3, 18.5, 4.8)
      ..lineTo(18.5, 21)
      ..lineTo(12, 16.6)
      ..lineTo(5.5, 21)
      ..close();
    if (filled) c.drawPath(p, f);
    c.drawPath(p, s);
  }

  void _profile(Canvas c, Paint s, Paint f) {
    final Rect head = Rect.fromCircle(
      center: const Offset(12, 7.8),
      radius: 4.2,
    );
    final Path body = Path()
      ..moveTo(3.8, 20.6)
      ..quadraticBezierTo(4.4, 13.8, 12, 13.8)
      ..quadraticBezierTo(19.6, 13.8, 20.2, 20.6)
      ..close();
    if (filled) {
      c.drawOval(head, f);
      c.drawPath(body, f);
    }
    c.drawOval(head, s);
    c.drawPath(body, s);
  }

  void _bell(Canvas c, Paint s, Paint f) {
    final Path p = Path()
      ..moveTo(4.5, 17.5)
      ..lineTo(6, 15.4)
      ..lineTo(6, 10.2)
      ..cubicTo(6, 6.6, 8.7, 4, 12, 4)
      ..cubicTo(15.3, 4, 18, 6.6, 18, 10.2)
      ..lineTo(18, 15.4)
      ..lineTo(19.5, 17.5)
      ..close();
    if (filled) c.drawPath(p, f);
    c.drawPath(p, s);
    c.drawArc(
      Rect.fromCircle(center: const Offset(12, 18.2), radius: 2.6),
      0,
      math.pi,
      false,
      s,
    );
  }

  void _bubble(Canvas c, Paint s, Paint f) {
    final Path p = Path()
      ..addOval(Rect.fromCircle(center: const Offset(12.6, 11.2), radius: 8.2));
    final Path tail = Path()
      ..moveTo(6.3, 16.2)
      ..lineTo(3.6, 20.6)
      ..lineTo(8.6, 18.6);
    if (filled) {
      c.drawPath(p, f);
      c.drawPath(tail..close(), f);
    }
    c.drawPath(p, s);
    c.drawPath(tail, s);
  }

  @override
  bool shouldRepaint(XNavIconPainter old) =>
      old.glyph != glyph || old.filled != filled || old.color != color;
}

XIcons _sharedNavIcon(XNavGlyph g, bool on) => switch (g) {
  XNavGlyph.home => on ? XIcons.homeFilled : XIcons.home,
  XNavGlyph.search => on ? XIcons.searchBold : XIcons.search,
  XNavGlyph.bookmark => on ? XIcons.bookmarkFilled : XIcons.bookmark,
  XNavGlyph.profile => on ? XIcons.profileFilled : XIcons.profile,
  XNavGlyph.notifications => on ? XIcons.bellFilled : XIcons.bell,
  XNavGlyph.messages => XIcons.more,
};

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
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:tweaxy/widgets/x_icons.dart';
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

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
  static const double barHeight = 53;

  /// Icon box (glyph drawn inside ~21–22dp, measured 58px/2.75).
  static const double iconSize = 24;
  static const double badgeDiameter = 16; // 44px / 2.75
  static const double badgeFontSize = 11;
  static const double dotDiameter = 6;
  static const double dividerWidth = 0.5;
}

class _NavColors {
  static const Color barTint = Color(0xD9000000); // black @85 %, blurred
  static const Color divider = Color(0xFF2F3336); // X dark divider
  static const Color icon = Color(0xFFE7E9EA); // X primary text
  static const Color badge = Color(0xFF1D9BF0); // X blue
  static const Color badgeText = Colors.white;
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
    this.bare = false,
  });

  /// true → icons row only (host draws the frosted bar + handles hiding).
  final bool bare;

  final int currentIndex;
  final ValueChanged<int> onTap;

  /// Called when the already-selected tab is tapped again (X scrolls to top).
  final ValueChanged<int>? onReselect;
  final List<XBottomNavItem> items;
  final double visibility;

  /// Total height including the bottom system inset.
  static double fullHeight(BuildContext context) =>
      XNavDims.barHeight + MediaQuery.paddingOf(context).bottom;

  @override
  Widget build(BuildContext context) {
    final double inset = MediaQuery.paddingOf(context).bottom;
    final double h = XNavDims.barHeight + inset;
    final double v = visibility.clamp(0.0, 1.0);

    final Widget row = Row(
      children: <Widget>[
        for (int i = 0; i < items.length; i++)
          Expanded(
            child: _NavButton(
              item: items[i],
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
    );
    if (bare) return row;
    final Widget bar = ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          height: h,
          padding: EdgeInsets.only(bottom: inset),
          decoration: const BoxDecoration(
            color: _NavColors.barTint,
            border: Border(
              top: BorderSide(
                color: _NavColors.divider,
                width: XNavDims.dividerWidth,
              ),
            ),
          ),
          child: Row(
            children: <Widget>[
              for (int i = 0; i < items.length; i++)
                Expanded(
                  child: _NavButton(
                    item: items[i],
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
          ),
        ),
      ),
    );

    // Slide down by the hidden fraction and fade (X fades icons as it slides).
    return IgnorePointer(
      ignoring: v < 0.05,
      child: Transform.translate(
        offset: Offset(0, h * (1 - v)),
        child: Opacity(opacity: (0.25 + 0.75 * v).clamp(0.0, 1.0), child: bar),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final XBottomNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: InkResponse(
        onTap: onTap,
        radius: 26,
        highlightColor: Colors.transparent,
        splashColor: Colors.white12,
        child: Center(
          child: SizedBox(
            width: XNavDims.iconSize + 16,
            height: XNavDims.iconSize + 12,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: <Widget>[
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 120),
                  child: XIcon(
                    _sharedNavIcon(item.glyph, selected),
                    key: ValueKey<bool>(selected),
                    size: XIconSizes.nav,
                  ),
                ),
                if (item.badgeCount > 0)
                  Positioned(
                    // badge centre ≈ icon top-right (measured: +9dp x, −8dp y)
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
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final String text = count > 99 ? '99+' : '$count';
    return Container(
      constraints: const BoxConstraints(
        minWidth: XNavDims.badgeDiameter,
        minHeight: XNavDims.badgeDiameter,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: _NavColors.badge,
        borderRadius: BorderRadius.circular(XNavDims.badgeDiameter / 2),
        border: Border.all(color: Colors.black, width: 1.5),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
          color: _NavColors.badgeText,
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
    decoration: const BoxDecoration(
      color: _NavColors.badge,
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

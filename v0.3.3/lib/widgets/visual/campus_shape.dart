// RDFZ visual language: paper, layers, mark.
// Geometry tokens are opt-in, not a new theme or compulsory card template.
// Keep existing semantics, gesture targets, disclosure and media crop rules.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart';

/// A compact geometry family shared by the actual app's controls.
///
/// Use [contactRadius] for paint-only contact surfaces, [groupRadius] for
/// *one* outer outline around related rows, [mediaRadius] for actual media,
/// [inputRadius] for fields, and [sheetRadius] only on a true floating sheet.
/// Do not wrap every post or action in another coloured rounded rectangle.
abstract final class CampusShape {
  static const double contactRadius = 10;
  static const double chipRadius = 12;
  static const double groupRadius = 14;
  static const double receiptRadius = 16;
  static const double mediaRadius = 20;
  static const double inputRadius = 22;
  static const double drawerRadius = 24;
  static const double sheetRadius = 28;

  /// Hairlines separate related content, never the sole signal for a button.
  static const double hairline = .5;

  /// Actual control outlines need a readable stroke; active ink is slightly
  /// heavier, and its geometry follows the real interaction rather than a loop.
  static const double outlineStroke = 1;
  static const double iconStroke = 1.8;
  static const double inkStroke = 2.3;

  /// Approximate complementary arm angles of the existing 人 brand mark.
  /// The short stroke is 2/3 of its partner: an original campus visual cue,
  /// not an extra logo to repeat behind every screen.
  static const double inkAngleDegrees = 54;
  static const double inkLongToShort = 1.5;
  static const double _angle = inkAngleDegrees * math.pi / 180;

  static BorderRadius radius(double value) => BorderRadius.circular(value);

  /// Keep the attached edge straight; round only the actual sheet edge.
  static BorderRadius sheetTop() =>
      const BorderRadius.vertical(top: Radius.circular(sheetRadius));

  /// Native drawers remain attached to their opening edge, rather than
  /// turning into independent floating cards.
  static BorderRadiusDirectional drawerOuter({bool endDrawer = false}) =>
      BorderRadiusDirectional.only(
        topStart: Radius.circular(endDrawer ? drawerRadius : 0),
        bottomStart: Radius.circular(endDrawer ? drawerRadius : 0),
        topEnd: Radius.circular(endDrawer ? 0 : drawerRadius),
        bottomEnd: Radius.circular(endDrawer ? 0 : drawerRadius),
      );

  /// Use the established palette: a reading canvas has no unnecessary tint,
  /// a true floating surface may use its raised neutral tone. No new hue
  /// encodes a permission, state or school affiliation.
  static Color paper(CampusPalette palette) => palette.background;
  static Color layer(CampusPalette palette) => palette.raisedSurface;
  static Color separator(CampusPalette palette) => palette.divider;

  /// A user-facing outline/focus signal has contrast supplied by the
  /// existing palette, not a decorative low-alpha line.
  static Color border(CampusPalette palette, {bool focused = false}) =>
      focused ? palette.schoolAccent : palette.strongBorder;

  /// Decorative strokes for an *otherwise empty* background only. This
  /// colour must never be used for text, a focus indicator, or essential state.
  static Color quietInk(CampusPalette palette) =>
      palette.primaryText.withValues(alpha: palette.isDark ? .14 : .095);

  /// A small asymmetric two-stroke gesture of the existing brand geometry.
  /// It fits inside any supplied rect; neither its bounds nor its stroke
  /// establish a hit target or accessibility object.
  static Path inkPath(Rect bounds) {
    final path = Path();
    if (bounds.isEmpty) return path;
    final u = math.min(bounds.width, bounds.height);
    final centre = bounds.center;
    final longEnd = centre + Offset(.03 * u, -.32 * u);
    final longLength = .72 * u;
    final shortStart = centre + Offset(.105 * u, -.245 * u);
    final shortLength = longLength / inkLongToShort;
    final dx = math.cos(_angle);
    final dy = math.sin(_angle);
    return path
      ..moveTo(longEnd.dx - longLength * dx, longEnd.dy + longLength * dy)
      ..lineTo(longEnd.dx, longEnd.dy)
      ..moveTo(shortStart.dx, shortStart.dy)
      ..lineTo(
        shortStart.dx + shortLength * dx,
        shortStart.dy + shortLength * dy,
      );
  }

  /// Two opposed short diagonal framing marks for a real media focus or
  /// selection. Keep this out of idle thumbnails and ordinary separators.
  /// Pass an already-inset rect where the media's clipping and actual crop
  /// permit the marks. This does not alter the crop or clip region.
  static Path finderPath(Rect bounds, {double extent = 12}) {
    final path = Path();
    if (bounds.isEmpty || extent <= 0) return path;
    final long = math.min(extent, math.min(bounds.width, bounds.height) / 3);
    final short = long / inkLongToShort;
    final cos = math.cos(_angle);
    final sin = math.sin(_angle);
    return path
      ..moveTo(bounds.left, bounds.top + long * sin)
      ..lineTo(bounds.left + long * cos, bounds.top)
      ..moveTo(bounds.right - short * cos, bounds.bottom)
      ..lineTo(bounds.right, bounds.bottom - short * sin);
  }
}

/// An optional decorative mark, for a single empty state or brand accent.
/// The action, its text and its semantic label must belong to the caller.
class CampusInkMark extends StatelessWidget {
  const CampusInkMark({
    super.key,
    required this.color,
    this.size = 32,
    this.strokeWidth = CampusShape.inkStroke,
  }) : assert(size >= 0),
       assert(strokeWidth >= 0);

  final Color color;
  final double size, strokeWidth;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: CustomPaint(
        size: Size.square(size),
        painter: CampusInkPainter(color: color, strokeWidth: strokeWidth),
      ),
    ),
  );
}

/// Pure paint for the same geometry: no timers, animation controllers,
/// widget traversal, intrinsic relayout, blending layer, or asset reads.
class CampusInkPainter extends CustomPainter {
  const CampusInkPainter({
    required this.color,
    this.strokeWidth = CampusShape.inkStroke,
    this.finder = false,
    this.finderExtent = 12,
  }) : assert(strokeWidth >= 0);

  final Color color;
  final double strokeWidth;
  final bool finder;
  final double finderExtent;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || strokeWidth <= 0) return;
    // Keep the paint—including round caps—inside the caller's valid
    // geometry even for a very small accent beside a text label.
    final rect = (Offset.zero & size).deflate(strokeWidth / 2);
    if (rect.isEmpty) return;
    canvas.drawPath(
      finder
          ? CampusShape.finderPath(rect, extent: finderExtent)
          : CampusShape.inkPath(rect),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(covariant CampusInkPainter oldDelegate) =>
      color != oldDelegate.color ||
      strokeWidth != oldDelegate.strokeWidth ||
      finder != oldDelegate.finder ||
      finderExtent != oldDelegate.finderExtent;
}

// RDFZ Forum (人大附中论坛) logo geometry — exact from the original APK
// (res/drawable/foreground.xml, res/drawable/splash_mark.xml).
//
// The mark ("人"/A) lives in its own 223 x 162 design box. The ring is
// described relative to the mark box so mark and ring can be drawn and
// animated independently (splash: mark scales, ring stays fixed behind it).
import 'package:flutter/widgets.dart';

class RdfzMark {
  RdfzMark._();

  /// Mark design box (original path units).
  static const double markW = 223;
  static const double markH = 162;

  /// Original splash drawable: 618 x 618 viewport rendered at 288dp.
  static const double splashViewport = 618;
  static const Offset ringCenterVp = Offset(309, 309);
  static const double ringRadiusVp = 150;
  static const double ringStrokeVp = 4.72;
  static const Offset markOriginVp = Offset(197, 213); // top-left of mark box

  /// Ring geometry relative to mark width (markW = 1.0).
  static const double ringRadiusPerMarkW = ringRadiusVp / markW; // 0.6726
  static const double ringStrokePerMarkW = ringStrokeVp / markW; // 0.02117
  /// Mark-box center relative to ring center, in mark widths (x ~0, y up).
  static const Offset markCenterFromRingPerMarkW = Offset(
      (197 + markW / 2 - 309) / markW, // -0.0022
      (213 + markH / 2 - 309) / markW); // -0.0673 (mark sits slightly high)

  /// In-app (Flutter) splash as seen in Ramirez's original-app recording
  /// (video 79b6…, frame f014, 1080x2400, static hold before the zoom):
  /// mark width 205px, ring centerline radius 194px, ring stroke 7.2px,
  /// mark center 14px above ring center. The ring here is relatively LARGER
  /// than in the native splash_mark.xml. Use these for the animated splash.
  static const double videoRingRadiusPerMarkW = 194.0 / 205.0; // 0.946
  static const double videoRingStrokePerMarkW = 7.2 / 205.0; // 0.0351
  static const double videoMarkWidthPerScreenW = 205.0 / 1080.0; // 0.190
  // Mark offset in video (-14/205 = -0.068 markW) equals the native value
  // markCenterFromRingPerMarkW.dy, so reuse that.

  /// Mark path in its 223x162 box, scaled so the box is [size] wide,
  /// with the box's top-left at [origin].
  static Path markPath({double width = markW, Offset origin = Offset.zero}) {
    final s = width / markW;
    Offset p(double x, double y) => origin + Offset(x * s, y * s);
    final path = Path()..fillType = PathFillType.nonZero;
    // Left stroke.
    var a = p(0, 162);
    path.moveTo(a.dx, a.dy);
    a = p(117, 0); path.lineTo(a.dx, a.dy);
    a = p(138, 32); path.lineTo(a.dx, a.dy);
    a = p(44, 162); path.lineTo(a.dx, a.dy);
    path.close();
    // Right arch with curved inner cut.
    a = p(94, 112); path.moveTo(a.dx, a.dy);
    a = p(143, 44); path.lineTo(a.dx, a.dy);
    final q1 = p(144.5, 42), q2 = p(146, 44);
    path.quadraticBezierTo(q1.dx, q1.dy, q2.dx, q2.dy);
    a = p(223, 162); path.lineTo(a.dx, a.dy);
    a = p(168, 162); path.lineTo(a.dx, a.dy);
    final c1 = p(168, 126), c2 = p(132, 99), c3 = p(94, 112);
    path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, c3.dx, c3.dy);
    path.close();
    return path;
  }

  /// Mark path centered on [center] with the given box width.
  static Path markPathCentered(Offset center, double width) {
    final h = width * markH / markW;
    return markPath(width: width, origin: center - Offset(width / 2, h / 2));
  }
}

/// Draws only the 人 mark, centered, fitted to [markWidth] (or 70% of the
/// shortest side when null).
class RdfzMarkPainter extends CustomPainter {
  const RdfzMarkPainter({this.color = const Color(0xFFFFFFFF), this.markWidth});
  final Color color;
  final double? markWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final w = markWidth ?? size.shortestSide * 0.7;
    canvas.drawPath(RdfzMark.markPathCentered(size.center(Offset.zero), w),
        Paint()..color = color..isAntiAlias = true);
  }

  @override
  bool shouldRepaint(RdfzMarkPainter old) =>
      old.color != color || old.markWidth != markWidth;
}

/// Draws only the ring, centered. [radius] is the stroke centerline radius;
/// [strokeWidth] defaults to the original ratio (4.72/150 of radius).
class RdfzRingPainter extends CustomPainter {
  const RdfzRingPainter({
    this.color = const Color(0xFFFFFFFF),
    required this.radius,
    this.strokeWidth,
  });
  final Color color;
  final double radius;
  final double? strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(
        size.center(Offset.zero),
        radius,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth ??
              radius * RdfzMark.ringStrokeVp / RdfzMark.ringRadiusVp
          ..isAntiAlias = true);
  }

  @override
  bool shouldRepaint(RdfzRingPainter old) =>
      old.color != color || old.radius != radius || old.strokeWidth != strokeWidth;
}

/// Static composite exactly like the original splash_mark.xml, scaled so the
/// 618-unit viewport spans [extent] logical pixels (original: 288dp).
class RdfzSplashMarkPainter extends CustomPainter {
  const RdfzSplashMarkPainter({this.extent = 288, this.color = const Color(0xFFFFFFFF)});
  final double extent;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final k = extent / RdfzMark.splashViewport;
    final c = size.center(Offset.zero);
    RdfzRingPainter(color: color, radius: RdfzMark.ringRadiusVp * k,
            strokeWidth: RdfzMark.ringStrokeVp * k)
        .paint(canvas, size);
    final markCenter = c +
        RdfzMark.markCenterFromRingPerMarkW * (RdfzMark.markW * k);
    canvas.drawPath(RdfzMark.markPathCentered(markCenter, RdfzMark.markW * k),
        Paint()..color = color..isAntiAlias = true);
  }

  @override
  bool shouldRepaint(RdfzSplashMarkPainter old) =>
      old.extent != extent || old.color != color;
}

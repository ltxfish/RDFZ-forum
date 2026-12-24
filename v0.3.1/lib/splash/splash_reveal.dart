// SplashReveal — 人大附中论坛 0.3.0 开屏镂空动画.
//
// Numbers from parts/splash-measure/SPEC.md (his ORIGINAL app recording,
// 79b6…mp4, 1080×2400, ≈41 ms frames):
//   - static: black, white 人 mark (0.187 W wide) centred inside a thin white
//     ring (outer Ø 0.365 W, stroke 0.0065 W), exact screen centre.
//   - short hold (~100 ms app-visible), then a 370 ms zoom about the centre:
//     mark 1→40× with Cubic(0.54,0.02,0.45,0.18).
//   - inside the ring is a transparent hole onto the home feed; outside black.
//     The ring stays put BEHIND the growing mark (镂空) and only in the last
//     ~200 ms (option B, as in his original) grows to open the feed.
//   - overlay removed hard at the end (no fade), like the original.
// Option A (ring never grows, black layer fades out) = ringGrowsAtEnd=false.
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:tweaxy/brand/rdfz_mark.dart';

class SplashTiming {
  SplashTiming._();

  static const bool ringGrowsAtEnd = true;

  static const Duration hold = Duration(milliseconds: 100);
  static const Duration zoom = Duration(milliseconds: 370);
  static Duration get total => hold + zoom;

  static const double markMaxScale = 40.0;
  static const Curve markCurve = Cubic(0.54, 0.02, 0.45, 0.18);

  static const double ringHoldFraction = 165 / 370;
  static const double ringMaxScale = 10.0;
  static const Curve ringCurve = Cubic(0.58, 0.06, 1.00, 0.95);

  static const double fadeFrom = 0.72;

  /// Ring interior opens onto the feed ≈80 ms into the zoom (critic, O #21).
  static const double holeOpensAt = 80 / 370;

  static const double ringOuterDiameterOfWidth = 0.365;
  static const double ringStrokeOfWidth = 0.0065;
  static const double markWidthOfWidth = 0.187;
  static const double markLiftOfWidth = 4 / 1080;
}

class SplashReveal extends StatefulWidget {
  const SplashReveal({
    super.key,
    required this.child,
    this.enabled = true,
    this.onFinished,
    this.background = Colors.black,
    this.foreground = Colors.white,
  });

  final Widget child;
  final bool enabled;
  final VoidCallback? onFinished;
  final Color background;
  final Color foreground;

  @override
  State<SplashReveal> createState() => _SplashRevealState();
}

class _SplashRevealState extends State<SplashReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _done = !widget.enabled;
    _c = AnimationController(vsync: this, duration: SplashTiming.total);
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) {
        setState(() => _done = true);
        widget.onFinished?.call();
      }
    });
    if (!_done) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (!_done)
          IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _c,
                builder: (_, __) => CustomPaint(
                  size: Size.infinite,
                  painter: SplashRevealPainter(
                    elapsed: _c.value * SplashTiming.total.inMicroseconds,
                    background: widget.background,
                    foreground: widget.foreground,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Paints the overlay at [elapsed] microseconds since start (golden tests).
class SplashRevealPainter extends CustomPainter {
  SplashRevealPainter({
    required this.elapsed,
    this.background = Colors.black,
    this.foreground = Colors.white,
  });

  final double elapsed;
  final Color background;
  final Color foreground;

  double get zoomT {
    final t = (elapsed - SplashTiming.hold.inMicroseconds) /
        SplashTiming.zoom.inMicroseconds;
    return t.clamp(0.0, 1.0);
  }

  double get markScale =>
      1.0 +
      (SplashTiming.markMaxScale - 1.0) * SplashTiming.markCurve.transform(zoomT);

  double get ringScale {
    if (!SplashTiming.ringGrowsAtEnd) return 1.0;
    final t = zoomT;
    if (t <= SplashTiming.ringHoldFraction) return 1.0;
    final u =
        (t - SplashTiming.ringHoldFraction) / (1 - SplashTiming.ringHoldFraction);
    return 1.0 +
        (SplashTiming.ringMaxScale - 1.0) * SplashTiming.ringCurve.transform(u);
  }

  double get opacity {
    if (SplashTiming.ringGrowsAtEnd) return zoomT >= 1.0 ? 0.0 : 1.0;
    final t = zoomT;
    if (t <= SplashTiming.fadeFrom) return 1.0;
    return (1 - (t - SplashTiming.fadeFrom) / (1 - SplashTiming.fadeFrom))
        .clamp(0.0, 1.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final op = opacity;
    if (op <= 0) return;
    final w = size.width;
    final full = Offset.zero & size;
    final center = size.center(Offset.zero);

    final rs = ringScale;
    final stroke = w * SplashTiming.ringStrokeOfWidth * rs;
    final ringR =
        (w * SplashTiming.ringOuterDiameterOfWidth / 2) * rs - stroke / 2;

    canvas.saveLayer(full, Paint()..color = Color.fromRGBO(0, 0, 0, op));

    canvas.drawRect(full, Paint()..color = background);
    if (zoomT > SplashTiming.holeOpensAt) {
      canvas.drawCircle(
          center,
          ringR,
          Paint()
            ..blendMode = BlendMode.dstOut
            ..isAntiAlias = true);
    }

    canvas.drawCircle(
        center,
        ringR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = foreground
          ..isAntiAlias = true);

    final mw = w * SplashTiming.markWidthOfWidth * markScale;
    final mc = center - Offset(0, w * SplashTiming.markLiftOfWidth * markScale);
    canvas.drawPath(
        RdfzMark.markPathCentered(mc, mw),
        Paint()
          ..color = foreground
          ..isAntiAlias = true);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant SplashRevealPainter old) =>
      old.elapsed != elapsed ||
      old.background != background ||
      old.foreground != foreground;
}

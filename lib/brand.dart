// Brand mark + opening animation.
//
// Exact from snapshot: library contains `_LaunchState`, `_Opening`, and mixes in
// `SingleTickerProviderStateMixin`; identifier `orbit` exists in the app.
// Exact from APK resources: the mark geometry (path below is copied verbatim
// from res/drawable/splash_mark.xml: a ring r=150 in a 618 viewport, stroke 4.72,
// and the "A"-shaped mark translated by (197,213)), white on black.
// Widget names `Launch` / `BrandMark` and the timing are inferred.

import 'package:flutter/material.dart';

/// Wraps the first screen with a short opening animation that continues the
/// Android 12+ splash (the native side removes the system splash view
/// immediately in MainActivity.onCreate, so Flutter draws the same mark).
class Launch extends StatefulWidget {
  const Launch({super.key, required this.child});

  final Widget child;

  @override
  State<Launch> createState() => _LaunchState();
}

class _LaunchState extends State<Launch> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..forward();

  bool _done = false;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _done = true);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (!_done) _Opening(animation: _controller),
      ],
    );
  }
}

class _Opening extends AnimatedWidget {
  const _Opening({required Animation<double> animation})
      : super(listenable: animation);

  @override
  Widget build(BuildContext context) {
    final t = (listenable as Animation<double>).value;
    final fade = t < 0.55 ? 1.0 : 1.0 - Curves.easeOut.transform((t - 0.55) / 0.45);
    return IgnorePointer(
      child: Opacity(
        opacity: fade.clamp(0.0, 1.0),
        child: ColoredBox(
          color: Colors.black,
          child: Center(
            child: Transform.scale(
              scale: 1.0 + 0.25 * Curves.easeIn.transform(t),
              // 288dp is the exact splash size from res/drawable/launch.xml.
              child: BrandMark(size: 288, orbit: 1.0 - t),
            ),
          ),
        ),
      ),
    );
  }
}

/// The forum logo. [orbit] (0..1) is how much of the surrounding ring is drawn.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 40, this.orbit = 1, this.color = Colors.white});

  final double size;
  final double orbit;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _MarkPainter(orbit: orbit, color: color)),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter({required this.orbit, required this.color});

  final double orbit;
  final Color color;

  /// Mark path, verbatim from the APK vector drawable (viewport units).
  static Path _mark() {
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
  void paint(Canvas canvas, Size size) {
    final s = size.width / 618.0;
    canvas.scale(s);
    if (orbit > 0) {
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.72
        ..color = color;
      canvas.drawArc(
        Rect.fromCircle(center: const Offset(309, 309), radius: 150),
        -1.5707963,
        6.2831853 * orbit.clamp(0.0, 1.0),
        false,
        ring,
      );
    }
    canvas.translate(197, 213);
    canvas.drawPath(_mark(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.orbit != orbit || old.color != color;
}

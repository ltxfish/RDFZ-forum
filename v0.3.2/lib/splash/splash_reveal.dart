// SplashReveal — 开屏：停顿 -> 轻微收缩 -> 放大穿出，首页同时归位。
// 第 0 帧与原生启动图 (res/drawable/splash_mark.xml, 288dp / 618) 完全一致。
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:tweaxy/brand/rdfz_mark.dart';

class SplashTiming {
  SplashTiming._();

  static const Duration hold = Duration(milliseconds: 150);
  static const Duration shrink = Duration(milliseconds: 200);
  static const Duration burst = Duration(milliseconds: 380);
  static Duration get total => hold + shrink + burst;

  static const double shrinkTo = 0.86;
  static const double markMaxScale = 16.0;
  static const double homeFromScale = 1.06;

  /// 放大阶段进度 0..1
  static double burstT(double us) =>
      ((us - (hold + shrink).inMicroseconds) / burst.inMicroseconds)
          .clamp(0.0, 1.0);

  static double homeScale(double us) =>
      homeFromScale -
      (homeFromScale - 1) * const Interval(0.3, 1.0, curve: Curves.easeOutCubic).transform(burstT(us));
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
        AnimatedBuilder(
          animation: _c,
          child: widget.child,
          builder: (_, child) => Transform.scale(
            scale: _done
                ? 1.0
                : SplashTiming.homeScale(
                    _c.value * SplashTiming.total.inMicroseconds),
            child: child,
          ),
        ),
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

  // 与 splash_mark.xml 相同的固定 dp 尺寸，避免交接时跳一下。
  static const double _k = 288 / RdfzMark.splashViewport;
  static const double _ringR = RdfzMark.ringRadiusVp * _k;
  static const double _stroke = RdfzMark.ringStrokeVp * _k;
  static const double _markW = RdfzMark.markW * 0.73 * _k;

  @override
  void paint(Canvas canvas, Size size) {
    final b = SplashTiming.burstT(elapsed);
    final shrinkT = Curves.easeInOutCubic.transform(
        ((elapsed - SplashTiming.hold.inMicroseconds) /
                SplashTiming.shrink.inMicroseconds)
            .clamp(0.0, 1.0));
    final base = 1 - (1 - SplashTiming.shrinkTo) * shrinkT;
    // 对数插值：放大速度在视觉上更均匀。
    final scale = base *
        math.pow(SplashTiming.markMaxScale / SplashTiming.shrinkTo,
            Curves.easeInQuad.transform(b));

    double fade(double from, double to) =>
        1 - Interval(from, to, curve: Curves.easeOut).transform(b);

    final center = size.center(Offset.zero);
    canvas.drawRect(
        Offset.zero & size,
        Paint()..color = background.withAlpha((255 * fade(0.3, 0.9)).round()));

    final ringScale = base + 3.5 * Curves.easeOutCubic.transform(b);
    canvas.drawCircle(
        center,
        _ringR * ringScale,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke
          ..color = foreground.withAlpha((255 * fade(0.0, 0.5)).round()));

    // 白色在铺满屏幕前就淡掉，不会闪白。
    final mc = center +
        RdfzMark.markCenterFromRingPerMarkW * (_markW * scale);
    canvas.drawPath(
        RdfzMark.markPathCentered(mc, _markW * scale),
        Paint()
          ..color = foreground.withAlpha((255 * fade(0.3, 0.8)).round()));
  }

  @override
  bool shouldRepaint(covariant SplashRevealPainter old) =>
      old.elapsed != elapsed ||
      old.background != background ||
      old.foreground != foreground;
}

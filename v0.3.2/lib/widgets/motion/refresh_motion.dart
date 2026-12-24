// X-style pull-to-refresh, "new posts" pill, and tap-logo scroll-to-top.
// Drop at: lib/widgets/motion/refresh_motion.dart
//
// XPullToRefresh   – wraps the feed scroll view; draws an X-blue spinner that
//                    fills as you pull (arc 0→300°), spins while refreshing.
//                    `useMark: true` swaps the arc for his 人 mark that rotates
//                    in and pulses (X Android itself uses the plain spinner,
//                    so default is false).
// NewPostsPill     – blue rounded pill "↑ [avatars] 已发帖" that slides down
//                    under the header when new posts arrive and the user is
//                    scrolled away from the top; tap → scroll to top.
// ScrollToTop      – helper: animate a controller to 0 with X's feel
//                    (jump close first when far, then ease the last screen).
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

const _xBlue = Color(0xFF1D9BF0);

/// Timings (ms) – estimates matched to X Android feel, not frame-measured.
class RefreshMotion {
  static const triggerDistance = 80.0; // dp of pull to arm
  static const maxPull = 130.0;
  static const indicatorSize = 28.0;
  static const spinMs = 900; // one revolution while refreshing
  static const settleMs = 250; // indicator retract
  static const pillInMs = 260;
  static const pillOutMs = 180;
  static const scrollTopMs = 450;
}

// ------------------------------------------------------------- Pull refresh
class XPullToRefresh extends StatefulWidget {
  const XPullToRefresh({
    super.key,
    required this.child,
    required this.onRefresh,
    this.topInset = 0,
    this.useMark = false,
    this.markPainter,
  });

  /// A scroll view (ListView / CustomScrollView). Use
  /// AlwaysScrollableScrollPhysics so it can be dragged when content is short.
  final Widget child;
  final Future<void> Function() onRefresh;

  /// Distance from the top of this widget to where the spinner should sit
  /// (= header + tab bar height currently shown).
  final double topInset;

  final bool useMark;

  /// Paints the 人 mark into the given rect (white). Supplied by part `logo`
  /// (e.g. (c, r) => c.drawPath(RdfzMark.markPath(r.size).shift(r.topLeft), p)).
  final void Function(Canvas canvas, Rect rect)? markPainter;

  @override
  State<XPullToRefresh> createState() => _XPullToRefreshState();
}

enum _Mode { idle, drag, armed, refreshing, done }

class _XPullToRefreshState extends State<XPullToRefresh>
    with TickerProviderStateMixin {
  double _pull = 0;
  _Mode _mode = _Mode.idle;
  late final AnimationController _spin = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: RefreshMotion.spinMs));
  late final AnimationController _settle = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: RefreshMotion.settleMs));
  double _settleFrom = 0;

  @override
  void initState() {
    super.initState();
    _settle.addListener(() {
      setState(() => _pull = _settleFrom * (1 - _settle.value));
    });
  }

  @override
  void dispose() {
    _spin.dispose();
    _settle.dispose();
    super.dispose();
  }

  bool _onNotification(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (_mode == _Mode.refreshing || _mode == _Mode.done) return false;
    final atTop = n.metrics.pixels <= n.metrics.minScrollExtent + 0.5;

    if (n is OverscrollNotification && n.dragDetails != null && atTop &&
        n.overscroll < 0) {
      _addPull(-n.overscroll);
    } else if (n is ScrollUpdateNotification &&
        n.dragDetails != null &&
        _pull > 0) {
      // user drags back up while indicator visible: shrink it, content pinned
      final d = n.scrollDelta ?? 0;
      if (d > 0) _addPull(-d);
    } else if (n is ScrollEndNotification ||
        (n is UserScrollNotification && n.direction.name == 'idle')) {
      _release();
    }
    return false;
  }

  void _addPull(double d) {
    _settle.stop();
    setState(() {
      // rubber band: resistance grows near max
      final k = 1 - (_pull / RefreshMotion.maxPull).clamp(0.0, 1.0) * 0.6;
      _pull = (_pull + d * 0.55 * k).clamp(0.0, RefreshMotion.maxPull);
      _mode = _pull >= RefreshMotion.triggerDistance
          ? _Mode.armed
          : (_pull > 0 ? _Mode.drag : _Mode.idle);
    });
  }

  Future<void> _release() async {
    if (_mode == _Mode.armed) {
      setState(() {
        _mode = _Mode.refreshing;
        _pull = RefreshMotion.triggerDistance * 0.75;
      });
      _spin.repeat();
      try {
        await widget.onRefresh();
      } finally {
        if (mounted) {
          _spin.stop();
          setState(() => _mode = _Mode.done);
          _retract();
        }
      }
    } else if (_pull > 0) {
      _retract();
    }
  }

  void _retract() {
    _settleFrom = _pull;
    _settle.forward(from: 0).whenComplete(() {
      if (mounted) setState(() => _mode = _Mode.idle);
    });
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_pull / RefreshMotion.triggerDistance).clamp(0.0, 1.0);
    final visible = _pull > 0.5 || _mode == _Mode.refreshing;
    return NotificationListener<ScrollNotification>(
      onNotification: _onNotification,
      child: Stack(children: [
        widget.child,
        if (visible)
          Positioned(
            top: widget.topInset + _pull * 0.5 - RefreshMotion.indicatorSize / 2,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: Opacity(
                  opacity: (progress * 1.4).clamp(0.0, 1.0),
                  child: SizedBox.square(
                    dimension: RefreshMotion.indicatorSize,
                    child: AnimatedBuilder(
                      animation: _spin,
                      builder: (_, __) => CustomPaint(
                        painter: _SpinnerPainter(
                          progress: progress,
                          spinning: _mode == _Mode.refreshing,
                          spin: _spin.value,
                          useMark: widget.useMark,
                          markPainter: widget.markPainter,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

class _SpinnerPainter extends CustomPainter {
  _SpinnerPainter({
    required this.progress,
    required this.spinning,
    required this.spin,
    required this.useMark,
    this.markPainter,
  });
  final double progress, spin;
  final bool spinning, useMark;
  final void Function(Canvas, Rect)? markPainter;

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final r = s.shortestSide / 2 - 2;
    if (useMark && markPainter != null) {
      // 人 mark: rotates in with pull, pulses while refreshing
      final scale = spinning
          ? 0.85 + 0.15 * math.sin(spin * 2 * math.pi).abs()
          : 0.5 + 0.5 * progress;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(spinning ? 0 : (1 - progress) * -math.pi / 2);
      canvas.scale(scale);
      markPainter!(canvas, Rect.fromCircle(center: Offset.zero, radius: r));
      canvas.restore();
      return;
    }
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = _xBlue.withValues(alpha: 0.25);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = _xBlue;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(c, r, track);
    if (spinning) {
      final start = spin * 2 * math.pi - math.pi / 2;
      final sweep = math.pi * (0.6 + 0.5 * math.sin(spin * 2 * math.pi).abs());
      canvas.drawArc(rect, start, sweep, false, arc);
    } else {
      canvas.drawArc(rect, -math.pi / 2 + progress * math.pi * 0.5,
          progress * math.pi * 2 * (300 / 360), false, arc);
    }
  }

  @override
  bool shouldRepaint(_SpinnerPainter o) =>
      o.progress != progress || o.spin != spin || o.spinning != spinning;
}

// ------------------------------------------------------------- New posts pill
class NewPostsPill extends StatelessWidget {
  const NewPostsPill({
    super.key,
    required this.visible,
    required this.onTap,
    this.avatars = const [],
    this.label = '已发帖',
    this.top = 0,
  });

  final bool visible;
  final VoidCallback onTap;

  /// Up to 3 small avatar widgets (24dp circles) of the new posts' authors.
  final List<Widget> avatars;
  final String label;

  /// y position (below the currently visible header).
  final double top;

  @override
  Widget build(BuildContext context) {
    final shown = avatars.take(3).toList();
    return AnimatedPositioned(
      duration: Duration(
          milliseconds:
              visible ? RefreshMotion.pillInMs : RefreshMotion.pillOutMs),
      curve: visible ? Curves.easeOutBack : Curves.easeIn,
      top: visible ? top + 12 : top - 56,
      left: 0,
      right: 0,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: RefreshMotion.pillOutMs),
        opacity: visible ? 1 : 0,
        child: Center(
          child: Material(
            color: _xBlue,
            shape: const StadiumBorder(),
            elevation: 3,
            shadowColor: Colors.black54,
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: onTap,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.arrow_upward_rounded,
                      size: 18, color: Colors.white),
                  const SizedBox(width: 6),
                  if (shown.isNotEmpty)
                    SizedBox(
                      width: 24 + (shown.length - 1) * 16.0,
                      height: 24,
                      child: Stack(children: [
                        for (var i = 0; i < shown.length; i++)
                          Positioned(
                            left: i * 16.0,
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: _xBlue, width: 1.5),
                              ),
                              child: ClipOval(child: shown[i]),
                            ),
                          ),
                      ]),
                    ),
                  if (shown.isNotEmpty) const SizedBox(width: 6),
                  Text(label,
                      style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small controller tying the pill to a feed: call [notifyNew] when new posts
/// arrive; it shows the pill only while the feed is scrolled away from top and
/// hides it once the user reaches the top or taps it.
class NewPostsController extends ChangeNotifier {
  NewPostsController(this.scroll) {
    scroll.addListener(_onScroll);
  }
  final ScrollController scroll;
  bool _pending = false;
  List<String> authorIds = const [];

  bool get visible =>
      _pending && scroll.hasClients && scroll.offset > 200;

  void notifyNew(List<String> authors) {
    authorIds = authors;
    _pending = true;
    notifyListeners();
  }

  Future<void> tap() async {
    _pending = false;
    notifyListeners();
    await ScrollToTop.animate(scroll);
  }

  void _onScroll() {
    if (_pending && scroll.offset <= 0) {
      _pending = false;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    scroll.removeListener(_onScroll);
    super.dispose();
  }
}

// ------------------------------------------------------------- Scroll to top
class ScrollToTop {
  /// X behaviour: tapping the logo (or the home tab when already on home)
  /// returns to the top. When far away, jump to ~1.5 screens first so the
  /// animation stays short, then ease out.
  static Future<void> animate(ScrollController c) async {
    if (!c.hasClients) return;
    final vp = c.position.viewportDimension;
    if (c.offset > vp * 1.5) c.jumpTo(vp * 1.5);
    await c.animateTo(0,
        duration: const Duration(milliseconds: RefreshMotion.scrollTopMs),
        curve: Curves.easeOutCubic);
  }
}

/// Wrap the centre 人 mark in the header with this to get tap-to-top.
class TapToTop extends StatelessWidget {
  const TapToTop({super.key, required this.controller, required this.child});
  final ScrollController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => ScrollToTop.animate(controller),
        child: child,
      );
}

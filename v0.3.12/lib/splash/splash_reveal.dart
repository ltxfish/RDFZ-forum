// Spatial, monochrome launch: preserve the native first frame, erase its
// ring, then move the original mark onto the actual header as home settles.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:tweaxy/widgets/motion/surface_chrome.dart';
import 'package:tweaxy/brand/rdfz_mark.dart';

class SplashTiming {
  SplashTiming._();

  static const hold = Duration(milliseconds: 80);
  static const reveal = Duration(milliseconds: 560);
  // Native splash already showed the mark; no artificial second hold.
  static const nativeReveal = Duration(milliseconds: 420);
  static Duration get total => hold + reveal;

  static double progress(double us) =>
      ((us - hold.inMicroseconds) / reveal.inMicroseconds).clamp(0.0, 1.0);

  static double _planeT(double t) =>
      const Interval(.15, .90, curve: Curves.easeInOutCubic).transform(t);
  static double planeScale(double t) => 1 - .06 * (1 - _planeT(t));
  static double planeOffset(double t) => 18 * (1 - _planeT(t));

  // The brand travels and scales independently of the home plane.
  static Rect brandRect(Rect from, Rect target, double t) {
    final position = const Interval(
      .05,
      .95,
      curve: Cubic(.55, .06, .22, 1),
    ).transform(t);
    final size = const Interval(
      .04,
      .91,
      curve: Curves.easeInOutCubic,
    ).transform(t);
    final center = Offset.lerp(from.center, target.center, position)!;
    return Rect.fromCenter(
      center: center,
      width: from.width + (target.width - from.width) * size,
      height: from.height + (target.height - from.height) * size,
    );
  }
}

class _SplashDock {
  final anchorKey = GlobalKey(debugLabel: 'splash-anchor');
  Rect? target;
}

/// The header's *actual mark*, not an approximate destination computed from
/// screen dimensions. Outside SplashReveal this simply returns its child.
class SplashBrandAnchor extends StatelessWidget {
  const SplashBrandAnchor({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final entry = context
        .dependOnInheritedWidgetOfExactType<_BrandEntryScope>();
    if (entry != null) {
      return Opacity(
        key: entry.anchor,
        opacity: entry.hiding ? 0 : 1,
        child: child,
      );
    }
    final scope = context.dependOnInheritedWidgetOfExactType<_SplashScope>();
    if (scope == null) return child;
    return AnimatedBuilder(
      animation: scope.animation,
      child: child,
      builder: (_, mark) => Opacity(
        key: scope.dock.anchorKey,
        // Hide only if a destination was measured and chosen. The moving
        // painting is exactly at the target before the real mark is shown.
        opacity: scope.active && scope.dock.target != null ? 0 : 1,
        child: mark,
      ),
    );
  }
}

/// Geometry only, captured from the actual locally authenticated form. It
/// contains no profile data, screenshots, or private outgoing widgets.
class BrandEntryOrigin {
  const BrandEntryOrigin(this.rect, this.viewport, this.color);
  final Rect rect;
  final Size viewport;
  final Color color;

  static BrandEntryOrigin? capture(
    GlobalKey key,
    BuildContext context,
    Color color,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return null;
    final r = key.currentContext?.findRenderObject();
    if (r is! RenderBox || !r.attached || !r.hasSize) return null;
    final rect = Rect.fromPoints(
      r.localToGlobal(Offset.zero),
      r.localToGlobal(r.size.bottomRight(Offset.zero)),
    );
    final viewport = MediaQuery.sizeOf(context);
    if (!rect.isFinite ||
        rect.isEmpty ||
        !(Offset.zero & viewport).contains(rect.topLeft) ||
        !(Offset.zero & viewport).contains(rect.bottomRight))
      return null;
    return BrandEntryOrigin(rect, viewport, color);
  }
}

/// Keep the real title quiet only while the traveling logo could cover it.
/// This is the existing header label, not a second copy of text or a cover.
class BrandEntryTitle extends StatelessWidget {
  const BrandEntryTitle({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_BrandEntryScope>();
    if (scope == null) return child;
    return AnimatedBuilder(
      animation: scope.clock,
      child: KeyedSubtree(key: scope.title, child: child),
      builder: (_, content) {
        final start = scope.titleStart;
        final end = (start + .32).clamp(0.0, 1.0);
        final value = !scope.hiding
            ? 1.0
            : start >= 1
            ? 0.0
            : Interval(
                start,
                end,
                curve: Curves.easeOutCubic,
              ).transform(scope.clock.value);
        return Opacity(
          key: const Key('offline-brand-title'),
          opacity: value,
          child: content,
        );
      },
    );
  }
}

class _BrandEntryScope extends InheritedWidget {
  const _BrandEntryScope({
    required this.anchor,
    required this.title,
    required this.hiding,
    required this.clock,
    required this.titleStart,
    required super.child,
  });
  final GlobalKey anchor, title;
  final Animation<double> clock;
  final bool hiding;
  final double titleStart;
  @override
  bool updateShouldNotify(_BrandEntryScope old) =>
      hiding != old.hiding ||
      anchor != old.anchor ||
      title != old.title ||
      titleStart != old.titleStart ||
      clock != old.clock;
}

/// A real container handoff between the two existing school marks. Only the
/// mark is carried across the Navigator reset, never the previous page.
/// The original mark alone travels to the measured live home header. Content
/// is already readable and actionable rather than following a second plane.
class BrandEntryHandoff extends StatefulWidget {
  const BrandEntryHandoff({
    super.key,
    required this.origin,
    required this.duration,
    required this.foreground,
    required this.child,
  });
  final BrandEntryOrigin origin;
  final Duration duration;
  final Color foreground;
  final Widget child;

  @override
  State<BrandEntryHandoff> createState() => _BrandEntryHandoffState();
}

class _BrandEntryHandoffState extends State<BrandEntryHandoff>
    with SingleTickerProviderStateMixin {
  final _anchor = GlobalKey(debugLabel: 'local-entry-anchor');
  final _title = GlobalKey(debugLabel: 'local-entry-title');
  double _titleStart = 1;
  final _plane = GlobalKey(debugLabel: 'local-entry-plane');
  final _surface = GlobalKey(debugLabel: 'local-entry-surface');
  late final AnimationController _clock =
      AnimationController(vsync: this, duration: widget.duration)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _complete();
        });
  Rect? _source, _target;
  bool _done = false, _measured = false;
  bool _usable = true;

  void _complete() {
    if (!mounted || _done) return;
    _clock.stop();
    setState(() => _done = true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    if (media.disableAnimations || media.size != widget.origin.viewport) {
      _usable = false;
      _done = true;
      _clock.stop();
    }
  }

  @override
  void didUpdateWidget(covariant BrandEntryHandoff oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_done && oldWidget.foreground != widget.foreground) {
      _done = true;
      _clock.stop();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _done) return;
      final surface = _surface.currentContext?.findRenderObject();
      final plane = _plane.currentContext?.findRenderObject();
      final target = _anchor.currentContext?.findRenderObject();
      if (surface is RenderBox &&
          surface.attached &&
          surface.hasSize &&
          plane is RenderBox &&
          plane.attached &&
          plane.hasSize &&
          target is RenderBox &&
          target.attached &&
          target.hasSize) {
        final origin = widget.origin.rect;
        _source = Rect.fromPoints(
          surface.globalToLocal(origin.topLeft),
          surface.globalToLocal(origin.bottomRight),
        );
        _target = Rect.fromPoints(
          target.localToGlobal(Offset.zero, ancestor: plane),
          target.localToGlobal(
            target.size.bottomRight(Offset.zero),
            ancestor: plane,
          ),
        );
        if (!_target!.isFinite ||
            _target!.isEmpty ||
            !(Offset.zero & surface.size).contains(_target!.center)) {
          _target = null;
        }
        final title = _title.currentContext?.findRenderObject();
        if (_target != null &&
            title is RenderBox &&
            title.attached &&
            title.hasSize) {
          final titleLeft = title
              .localToGlobal(Offset.zero, ancestor: plane)
              .dx;
          final clear = titleLeft - 2;
          if (_source!.right <= clear) {
            _titleStart = 0;
          } else if (_target!.right <= clear) {
            // Exact geometry from the moving mark and the existing title,
            // not an assumed screen width or a guessed delay.
            var lo = 0.0, hi = 1.0;
            for (var i = 0; i < 20; i++) {
              final mid = (lo + hi) / 2;
              final r = Rect.lerp(
                _source,
                _target,
                Curves.easeInOutCubic.transform(mid),
              )!;
              if (r.right > clear) {
                lo = mid;
              } else {
                hi = mid;
              }
            }
            _titleStart = hi;
          }
        }
      }
      setState(() {
        _measured = true;
      });
      _clock.forward();
    });
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showMark = _usable && !_done && (!_measured || _target != null);
    final source = _source ?? widget.origin.rect;
    // Retain only the small swept logo region; never raster-cache another
    // full-screen boundary solely for this one school mark.
    final brandBounds = source.expandToInclude(_target ?? source).inflate(2);
    return Listener(
      onPointerDown: (_) {
        if (!_done) _complete();
      },
      child: Stack(
        key: _surface,
        fit: StackFit.expand,
        children: [
          _BrandEntryScope(
            anchor: _anchor,
            title: _title,
            hiding: showMark,
            clock: _clock,
            titleStart: _titleStart,
            child: SizedBox.expand(key: _plane, child: widget.child),
          ),
          if (showMark)
            Positioned.fromRect(
              rect: brandBounds,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      key: const Key('offline-brand-flight'),
                      painter: BrandEntryPainter(
                        clock: _clock,
                        source: source,
                        target: _target,
                        paintOrigin: brandBounds.topLeft,
                        from: widget.origin.color,
                        to: widget.foreground,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class BrandEntryPainter extends CustomPainter {
  BrandEntryPainter({
    required this.clock,
    required this.source,
    required this.target,
    required this.paintOrigin,
    required this.from,
    required this.to,
  }) : super(repaint: clock);
  final Animation<double> clock;
  final Rect source;
  final Rect? target;
  final Offset paintOrigin;
  final Color from, to;
  final Paint _ink = Paint();
  Rect get paintedRect => Rect.lerp(
    source,
    target ?? source,
    Curves.easeInOutCubic.transform(clock.value),
  )!;
  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeInOutCubic.transform(clock.value);
    final rect = paintedRect;
    _ink.color = Color.lerp(from, to, t)!;
    canvas.drawPath(
      RdfzMark.markPathCentered(rect.center - paintOrigin, rect.width),
      _ink,
    );
  }

  @override
  bool shouldRepaint(BrandEntryPainter old) =>
      source != old.source ||
      target != old.target ||
      paintOrigin != old.paintOrigin ||
      from != old.from ||
      to != old.to ||
      clock != old.clock;
}

class _SplashScope extends InheritedWidget {
  const _SplashScope({
    required super.child,
    required this.dock,
    required this.animation,
    required this.active,
  });
  final _SplashDock dock;
  final Animation<double> animation;
  final bool active;

  @override
  bool updateShouldNotify(_SplashScope oldWidget) =>
      active != oldWidget.active ||
      dock != oldWidget.dock ||
      animation != oldWidget.animation;
}

class SplashReveal extends StatefulWidget {
  const SplashReveal({
    super.key,
    required this.child,
    this.enabled = true,
    this.ready = true,
    this.nativeHandoff = false,
    this.onFinished,
    this.background = Colors.black,
    this.exposeCanvas = false,
    this.foreground = Colors.white,
  });

  final Widget child;
  final bool enabled;

  /// Native startup waits for the real destination; a bounded fallback exposes
  /// the actual loading/error screen instead of trapping the user behind art.
  final bool ready;

  /// Android's launch drawable is deliberately black on every persisted theme.
  /// The first Flutter frame must match that drawable before revealing white
  /// or dark UI. Embeds remain free to use their own background.
  final bool nativeHandoff;
  final VoidCallback? onFinished;
  final Color background;
  final bool exposeCanvas;
  final Color foreground;

  @override
  State<SplashReveal> createState() => _SplashRevealState();
}

class _SplashRevealState extends State<SplashReveal>
    with SingleTickerProviderStateMixin {
  final _dock = _SplashDock();
  final _planeKey = GlobalKey(debugLabel: 'splash-home-plane');
  late final AnimationController _animation =
      AnimationController(
          vsync: this,
          duration: widget.nativeHandoff
              ? SplashTiming.nativeReveal
              : SplashTiming.total,
        )
        ..addListener(_resolveDock)
        ..addStatusListener(_onStatus);
  bool _done = false;
  bool _scheduled = false;
  bool _notified = false;
  bool _dockResolved = false;
  Timer? _waitBudget;
  Size? _viewportSize;
  EdgeInsets? _viewportPadding;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    // If the OS resizes or moves insets after the anchor is frozen, finish
    // rather than fly towards coordinates that are no longer on screen.
    if (!_done &&
        _dockResolved &&
        (_viewportSize != media.size || _viewportPadding != media.padding)) {
      _done = true;
      _animation.stop();
      WidgetsBinding.instance.addPostFrameCallback((_) => _notify());
    }
    _viewportSize = media.size;
    _viewportPadding = media.padding;
    _configure();
  }

  @override
  void didUpdateWidget(SplashReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled || oldWidget.ready != widget.ready)
      _configure();
  }

  void _configure() {
    if (_done) return;
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) {
      _done = true;
      _animation.stop();
      _waitBudget?.cancel();
      WidgetsBinding.instance.addPostFrameCallback((_) => _notify());
      return;
    }
    if (_scheduled) return;
    if (!widget.ready) {
      // Local persistence usually finishes before the first frame. Give a
      // slow disk or large import an opportunity to mount the true header,
      // but keep the loading UI and tap-to-skip reachable.
      _waitBudget ??= Timer(
        const Duration(milliseconds: 1200),
        _scheduleReveal,
      );
      return;
    }
    _scheduleReveal();
  }

  void _scheduleReveal() {
    if (!mounted || _done || _scheduled) return;
    _waitBudget?.cancel();
    _waitBudget = null;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _done) return;
      if (widget.nativeHandoff) _resolveDock(force: true);
      _animation.forward();
    });
  }

  void _resolveDock({bool force = false}) {
    if (_done ||
        _dockResolved ||
        (!force &&
            _animation.value * SplashTiming.total.inMicroseconds <
                SplashTiming.hold.inMicroseconds))
      return;
    // Freeze one destination when the launch hold ends. Slow initial data
    // load/error screens can have no header; in that case use a centered
    // fallback throughout this launch rather than jumping to a late anchor.
    _dockResolved = true;
    final anchor = _dock.anchorKey.currentContext?.findRenderObject();
    final plane = _planeKey.currentContext?.findRenderObject();
    if (anchor is! RenderBox ||
        plane is! RenderBox ||
        !anchor.attached ||
        !anchor.hasSize ||
        !plane.attached ||
        !plane.hasSize)
      return;
    // Relative to the *untransformed* home plane. Its outer scale/translation
    // are excluded by the ancestor transform, so the logo lands exactly at
    // the final layout position, including the device's actual status inset.
    final topLeft = anchor.localToGlobal(Offset.zero, ancestor: plane);
    final bottomRight = anchor.localToGlobal(
      anchor.size.bottomRight(Offset.zero),
      ancestor: plane,
    );
    final target = Rect.fromPoints(topLeft, bottomRight);
    if (target.isFinite &&
        !target.isEmpty &&
        (Offset.zero & plane.size).contains(target.center)) {
      _dock.target = target;
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _finish();
  }

  void _notify() {
    if (!mounted || _notified) return;
    _notified = true;
    widget.onFinished?.call();
  }

  void _finish() {
    if (!mounted || _done) return;
    _animation.stop();
    _waitBudget?.cancel();
    setState(() => _done = true);
    _notify();
  }

  @override
  void dispose() {
    _waitBudget?.cancel();
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _done && widget.exposeCanvas
          ? Colors.transparent
          : widget.background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _animation,
            // Retain the same tree and state before, during, and after launch.
            child: _SplashScope(
              dock: _dock,
              animation: _animation,
              active: !_done,
              child: ExcludeFocus(
                excluding: !_done,
                child: ExcludeSemantics(
                  excluding: !_done,
                  child: AbsorbPointer(absorbing: !_done, child: widget.child),
                ),
              ),
            ),
            builder: (_, child) {
              final t = _done
                  ? 1.0
                  : widget.nativeHandoff
                  ? _animation.value
                  : SplashTiming.progress(
                      _animation.value * SplashTiming.total.inMicroseconds,
                    );
              final plane = SizedBox.expand(key: _planeKey, child: child);
              // Native launch already has a real measured destination. Do
              // not scale/translate the entire live scene under its veil:
              // the brand travels, while the readable first screen stays put.
              if (widget.nativeHandoff) return plane;
              return Transform.translate(
                offset: Offset(0, SplashTiming.planeOffset(t)),
                child: Transform.scale(
                  scale: SplashTiming.planeScale(t),
                  child: plane,
                ),
              );
            },
          ),
          if (!_done)
            Semantics(
              label: '人大附中论坛，跳过开屏',
              button: true,
              onTap: _finish,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: _finish,
                child: MotionSystemBars(
                  animation: _animation,
                  darkAt: (size, point, raw) {
                    if (!widget.nativeHandoff)
                      return widget.background.computeLuminance() < .5;
                    return Color.alphaBlend(
                          Colors.black.withValues(
                            alpha: SplashRevealPainter.nativeVeil(raw),
                          ),
                          widget.background,
                        ).computeLuminance() <
                        .5;
                  },
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: SplashRevealPainter(
                        elapsed: 0,
                        animation: _animation,
                        destination: () => _dock.target,
                        background: widget.background,
                        foreground: widget.foreground,
                        nativeHandoff: widget.nativeHandoff,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Paint-only foreground, no new raster assets or full-screen opacity layer.
/// A fixed [elapsed] is still useful for standalone golden tests.
class SplashRevealPainter extends CustomPainter {
  SplashRevealPainter({
    required this.elapsed,
    this.animation,
    this.destination,
    this.background = Colors.black,
    this.foreground = Colors.white,
    this.nativeHandoff = false,
  }) : super(repaint: animation);

  final double elapsed;
  final Animation<double>? animation;
  final bool nativeHandoff;
  final Rect? Function()? destination;
  final Color background;
  final Color foreground;

  static const double _k = 288 / RdfzMark.splashViewport;
  static const double _ringR = RdfzMark.ringRadiusVp * _k;
  static const double _stroke = RdfzMark.ringStrokeVp * _k;
  static const double _markW = RdfzMark.markW * .73 * _k;

  static Rect initialMarkRect(Size size) {
    final center =
        size.center(Offset.zero) + RdfzMark.markCenterFromRingPerMarkW * _markW;
    return Rect.fromCenter(
      center: center,
      width: _markW,
      height: _markW * RdfzMark.markH / RdfzMark.markW,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final us = animation == null
        ? elapsed
        : animation!.value * SplashTiming.total.inMicroseconds;
    final t = nativeHandoff
        ? (animation?.value ??
              (elapsed / SplashTiming.nativeReveal.inMicroseconds).clamp(
                0.0,
                1.0,
              ))
        : SplashTiming.progress(us);
    final target = destination?.call();
    // The final ticker value can reach 1 before the status callback removes
    // this paint layer. Keep the landed mark visible until the real header
    // becomes visible on that same handoff; otherwise one frame is blank.
    if (t >= 1 && target == null) return;
    if (nativeHandoff) {
      _paintNative(canvas, size, t, target);
      return;
    }

    final bgFade =
        1 - const Interval(.16, .94, curve: Curves.easeInOutCubic).transform(t);
    final ringFade =
        1 - const Interval(0, .28, curve: Curves.easeOutCubic).transform(t);
    Color withOpacity(Color color, double fraction) =>
        color.withAlpha((255 * color.a * fraction).round());

    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = withOpacity(background, bgFade),
    );
    if (ringFade > 0) {
      canvas.drawCircle(
        size.center(Offset.zero),
        _ringR * (1 + .035 * Curves.easeOutCubic.transform(t)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke
          ..color = withOpacity(foreground, ringFade),
      );
    }

    final start = initialMarkRect(size);
    if (target != null) {
      final mark = SplashTiming.brandRect(start, target, t);
      canvas.drawPath(
        RdfzMark.markPathCentered(mark.center, mark.width),
        Paint()..color = foreground,
      );
    } else {
      // No visible brand anchor at the end of the hold: use the same gentle
      // plane reveal with a center fade, without inventing a destination.
      final markFade =
          1 -
          const Interval(.16, .78, curve: Curves.easeInOutCubic).transform(t);
      final scale = 1 - .10 * Curves.easeInOutCubic.transform(t);
      canvas.drawPath(
        RdfzMark.markPathCentered(start.center, start.width * scale),
        Paint()..color = withOpacity(foreground, markFade),
      );
    }
  }

  // The live screen stays geometrically still. The brand moves first; a
  // direct paint-only veil recedes only once the travelling mark clears the
  // heading. A brief ink-to-paper beat, not a prolonged grey overlay, giant
  // white ball, or arc cutting across unrelated controls.
  static double nativeVeil(double t) =>
      1 - const Interval(.64, .96, curve: Curves.easeInOutCubic).transform(t);

  void _paintNative(Canvas canvas, Size size, double t, Rect? target) {
    final veil = nativeVeil(t);
    if (veil > 0) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = Colors.black.withValues(alpha: veil),
      );
    }

    final ringFade =
        1 - const Interval(0, .31, curve: Curves.easeOutCubic).transform(t);
    if (ringFade > 0) {
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke
        ..color = Colors.white.withValues(alpha: ringFade);
      if (t == 0) {
        // Exact Android launch drawable endpoint (black, circle, 人 mark).
        canvas.drawCircle(size.center(Offset.zero), _ringR, ring);
      } else {
        // Open that existing ring into two quiet ends as the real brand docks.
        // A finite geometric stroke, not a spinner or fake loading progress.
        final opening = const Interval(
          0,
          .31,
          curve: Curves.easeOutCubic,
        ).transform(t);
        final rect = Rect.fromCircle(
          center: size.center(Offset.zero),
          radius: _ringR * (1 + .025 * opening),
        );
        final gap = .62 * opening;
        final turn = -.18 * opening;
        ring.strokeCap = StrokeCap.round;
        canvas.drawArc(
          rect,
          -math.pi / 2 + gap / 2 + turn,
          math.pi - gap,
          false,
          ring,
        );
        canvas.drawArc(
          rect,
          math.pi / 2 + gap / 2 + turn,
          math.pi - gap,
          false,
          ring,
        );
      }
    }
    final start = initialMarkRect(size);
    final mark = target != null
        ? SplashTiming.brandRect(start, target, t)
        : Rect.fromCenter(
            center: start.center,
            width: start.width * (1 - .06 * t),
            height: start.height * (1 - .06 * t),
          );
    final glyph = RdfzMark.markPathCentered(mark.center, mark.width);
    final opacity = target == null
        ? 1 -
              const Interval(
                .10,
                .84,
                curve: Curves.easeInOutCubic,
              ).transform(t)
        : 1.0;
    if (opacity <= 0) return;
    // On a light-paper destination the original white mark gains ink along
    // its own diagonal stroke axis. At the midpoint both contrasting inks
    // occupy one exact brand silhouette; a whole-image grey crossfade could
    // otherwise briefly erase that silhouette against the receding veil.
    final ink = ((1 - veil - .24) / .52).clamp(0.0, 1.0);
    if (target == null || foreground == Colors.white) {
      canvas.drawPath(
        glyph,
        Paint()
          ..color = Color.lerp(
            Colors.white,
            foreground,
            ink,
          )!.withValues(alpha: opacity),
      );
      return;
    }
    if (ink >= 1) {
      canvas.drawPath(glyph, Paint()..color = foreground);
      return;
    }
    canvas.drawPath(glyph, Paint()..color = Colors.white);
    if (ink <= 0) return;
    final skew = mark.height * .35;
    final edge = mark.left - skew + (mark.width + skew * 2) * ink;
    final clip = Path()
      ..moveTo(mark.left - 1, mark.top - 1)
      ..lineTo(edge + skew, mark.top - 1)
      ..lineTo(edge - skew, mark.bottom + 1)
      ..lineTo(mark.left - 1, mark.bottom + 1)
      ..close();
    canvas.save();
    canvas.clipPath(clip);
    canvas.drawPath(glyph, Paint()..color = foreground);
    canvas.restore();
  }

  @override
  bool shouldRepaint(SplashRevealPainter old) =>
      old.elapsed != elapsed ||
      old.animation != animation ||
      old.destination != destination ||
      old.nativeHandoff != nativeHandoff ||
      old.background != background ||
      old.foreground != foreground;
}

/// The first screen follows the existing launch clock, without extra timers.
Animation<double>? launchProgressOf(BuildContext context) {
  final scope = context.dependOnInheritedWidgetOfExactType<_SplashScope>();
  return scope != null && scope.active ? scope.animation : null;
}

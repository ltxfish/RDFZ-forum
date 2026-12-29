// X (Twitter) Android home scaffold with scroll-aware header/tabs/bottom nav.
// Drop at: lib/widgets/x_home_scaffold.dart
//
// v2 — follows parts/scroll-measure/SPEC.md (all 156 frames of the X scroll
// recording video/34/34dcc48e…mp4, density 2.75 from FAB 152px = 56dp):
//  * Header (toolbar ≈53dp + tab row ≈48dp, one rigid block) moves 1:1 with the
//    content: offset = clamp(offset − Δscroll, −H, 0), H = status bar + 53 + 48
//    (≈157dp). Reverses immediately, no need to reach the top. NO snap
//    (never seen stopping half-way; SPEC §1). Slides under the status bar.
//  * Status-bar strip: painted top-down scrim, no scrolling backdrop readback.
//  * Bottom nav follows direct scroll after a tiny directional dead zone.
//    On release/fling it settles toward an edge with a velocity-continuous
//    spring; it can be interrupted by the next drag. Force show at the top.
//  * FAB: translates by exactly the nav height, always opaque, no scale.
//  * No visible divider under the tab row or above the nav (SPEC §1/§3).
//
// Self-contained (flutter SDK only). Colours can be swapped for XColors later.

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart' show ScrollToTop;
import 'package:flutter/services.dart';
import 'package:tweaxy/theme/x_theme.dart';

/// Tunable constants (source: parts/scroll-measure/SPEC.md).
class XScrollSpec {
  XScrollSpec._();

  /// Toolbar row (avatar · logo · search). 44→≈150 px540 ≈ 53dp (SPEC §1 f1).
  static const double toolbarHeight = XDims.toolbarHeight;

  /// Tab row incl. 2dp white indicator. ≈150→216 px540 ≈ 48dp (SPEC §1 f1).
  static const double tabBarHeight = XDims.tabBarHeight;

  /// Bottom nav content height (excl. system gesture inset). Total travel
  /// measured 79 px540 = 57.5dp incl. inset; with a ~5dp inset ≈ 52dp content.
  static const double navHeight = XDims.navBarHeight;

  /// FAB: 56dp, 16dp from right edge (measured 18 incl. shadow), 16dp above
  /// nav (measured 22.5 incl. shadow; tune by eye) — SPEC §4.
  static const double fabSize = 56;
  static const double fabMargin = 16;

  /// Near-opaque chrome gives the feed its own plane without re-filtering
  /// content on every scroll frame. No backdrop readback for the system inset.
  static const Color barColor = Color(0xFA050607);

  /// Kept for API compatibility; no divider is drawn (none visible in video).
  static const Color divider = Color(0xFF2F3336);

  /// Header snap: OFF by default (SPEC §1). If enabled, |offset|<H/2 → 0.
  static const bool snap = false;
  static const Duration snapDuration = Duration(milliseconds: 150);

  /// Bottom nav / FAB timed animation (SPEC §3).
  static const Duration navDuration = Duration(milliseconds: 180);
  static const Curve navCurve = Curves.easeOutCubic;
  static const double navHideThreshold = 24; // dp of downward scroll
  static const double navShowThreshold = 16; // dp of upward scroll

  static const double navDragDeadZone = 8;

  /// Duration used by [XHomeScaffoldState.showBars] for the header.
  static const Duration showDuration = Duration(milliseconds: 220);
}

typedef XHomeBodyBuilder =
    Widget Function(
      BuildContext context,
      ScrollController controller,
      EdgeInsets contentPadding,
    );

class XHomeScaffold extends StatefulWidget {
  const XHomeScaffold({
    super.key,
    required this.header,
    this.tabBar,
    required this.body,
    required this.bottomNav,
    this.fab,
    this.controller,
    this.snap = XScrollSpec.snap,
    this.backgroundColor,
  });

  /// Toolbar content (laid out in [XScrollSpec.toolbarHeight]).
  final Widget header;

  /// Tab row (laid out in [XScrollSpec.tabBarHeight]); null = no tab row.
  final Widget? tabBar;

  /// Builds the scrolling feed. Apply [contentPadding] to the list (top =
  /// status bar + header + tabs, bottom = nav + inset) so the first/last item
  /// isn't hidden. Any vertical scrollable below (e.g. per-tab lists inside a
  /// TabBarView) drives the bars; [controller] is for the primary list.
  final XHomeBodyBuilder body;

  /// Bottom nav row content (laid out in [XScrollSpec.navHeight]).
  final Widget bottomNav;

  final Widget? fab;
  final ScrollController? controller;
  final bool snap;
  final Color? backgroundColor;

  /// Header progress: 0 = fully shown, 1 = fully hidden (1:1 with scroll).
  static ValueListenable<double>? progressOf(BuildContext context) =>
      context.findAncestorStateOfType<XHomeScaffoldState>()?.progress;

  /// Bottom-nav/FAB progress: 0 = shown, 1 = hidden.
  static ValueListenable<double>? navProgressOf(BuildContext context) =>
      context.findAncestorStateOfType<XHomeScaffoldState>()?.navProgress;

  static XHomeScaffoldState? of(BuildContext context) =>
      context.findAncestorStateOfType<XHomeScaffoldState>();

  @override
  State<XHomeScaffold> createState() => XHomeScaffoldState();
}

/// The visible chrome belongs to a channel's reading position. Store only
/// normalized geometry, never its posts, widgets, or a retained screenshot.
class XChannelChromePose {
  const XChannelChromePose(
    this.header,
    this.nav,
    this.navTarget,
    this.headerTarget,
  );
  static const visible = XChannelChromePose(0, 0, 0, null);
  final double header, nav, navTarget;
  final double? headerTarget;
}

/// Starting geometry for a real horizontal channel motion. The existing
/// vertical controllers own these coordinates; there is no second ticker.
class XChannelChromeTravel {
  const XChannelChromeTravel._(this.header, this.nav);
  final double header, nav;
}

class XHomeScaffoldState extends State<XHomeScaffold>
    with TickerProviderStateMixin {
  late ScrollController _controller;
  bool _ownsController = false;

  // ---- Header (1:1) ----
  /// Header offset in dp: 0 (shown) … _extent (hidden).
  double _offset = 0;

  /// Header progress 0..1.
  final ValueNotifier<double> progress = ValueNotifier<double>(0);
  final _headerHidden = ValueNotifier<bool>(false);
  final _navHidden = ValueNotifier<bool>(false);

  late final AnimationController _headerAnim = AnimationController(
    vsync: this,
    duration: XScrollSpec.snapDuration,
  )..addListener(_onHeaderAnim);
  double _animFrom = 0, _animTo = 0;

  // ---- Bottom nav + FAB (finger-follow + spring) ----
  late final AnimationController _navAnim = AnimationController(
    vsync: this,
    duration: XScrollSpec.navDuration,
  );

  /// Actual visual progress. Never curve this a second time: direct drag
  /// and release simulation edit the same coordinate.
  Animation<double> get navProgress => _navAnim;

  bool _draggingNav = false;
  double _navTarget = 0;
  double _navTravel = XScrollSpec.navHeight;
  double _dragVelocity = 0;
  Duration? _lastDragSample;

  bool _reduceMotion = false;
  XChannelChromeTravel? _channelChromeTravel;
  int _lastDir = 0;
  double _dirAccum = 0;

  /// Status-bar inset, cached from the last build.
  double _topInset = 0;

  double get _barsHeight =>
      XScrollSpec.toolbarHeight +
      (widget.tabBar != null ? XScrollSpec.tabBarHeight : 0);

  /// Distance the header block travels until fully off-screen (includes the
  /// area behind the status bar — SPEC §1, H ≈ 157dp).
  double get _extent => _topInset + _barsHeight;

  @override
  void initState() {
    super.initState();
    _attachController();
    progress.addListener(_updateHeaderGate);
    _navAnim.addListener(_updateNavGate);
  }

  // Focus/semantics change only at the visibility boundary, not every
  // animation tick. The same child remains mounted through a drag.
  void _updateHeaderGate() => _headerHidden.value = progress.value >= .999;
  void _updateNavGate() => _navHidden.value = _navAnim.value >= .995;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (!_reduceMotion && reduce) {
      // Revealing the stable navigation does not change the scroll anchor.
      _navAnim.stop();
      _headerAnim.stop();
      _channelChromeTravel = null;
      _navTarget = 0;
      _draggingNav = false;
      _dragVelocity = 0;
      _navAnim.value = 0;
      _setOffset(0);
    }
    _reduceMotion = reduce;
  }

  void _attachController() {
    if (widget.controller != null) {
      _controller = widget.controller!;
      _ownsController = false;
    } else {
      _controller = ScrollController();
      _ownsController = true;
    }
  }

  @override
  void didUpdateWidget(covariant XHomeScaffold old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      if (_ownsController) _controller.dispose();
      _attachController();
    }
    _setOffset(_offset); // re-clamp if tab row appeared/disappeared
  }

  @override
  void dispose() {
    progress.removeListener(_updateHeaderGate);
    _navAnim.removeListener(_updateNavGate);
    _headerAnim.dispose();
    _navAnim.dispose();
    _headerHidden.dispose();
    _navHidden.dispose();
    progress.dispose();
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  // ---- header helpers ----
  void _setOffset(double v) {
    final e = _extent;
    final nv = v.clamp(0.0, e);
    final np = e == 0 ? 0.0 : nv / e;
    if (nv == _offset && progress.value == np) return;
    _offset = nv;
    progress.value = np;
  }

  void _onHeaderAnim() {
    final t = SceneMotion.snap.transform(_headerAnim.value);
    _setOffset(ui.lerpDouble(_animFrom, _animTo, t)!);
  }

  void _animateHeaderTo(double target, Duration d) {
    _headerAnim.stop();
    if (_reduceMotion || (target - _offset).abs() < 0.5) {
      _setOffset(target);
      return;
    }
    _animFrom = _offset;
    _animTo = target;
    _headerAnim.duration = d;
    _headerAnim.forward(from: 0);
  }

  // ---- nav helpers ----
  void _settleNav(double target, {double? velocity}) {
    final position = _navAnim.value;
    if (_reduceMotion) {
      _navTarget = 0;
      _navAnim.value = 0;
      return;
    }
    if (_navAnim.isAnimating && _navTarget == target) return;
    _navTarget = target;
    final speed = (velocity ?? _navAnim.velocity).clamp(-7.0, 7.0);
    if ((position - target).abs() < .002 &&
        (target == 0 ? speed <= 0 : speed >= 0)) {
      if (_navAnim.isAnimating) _navAnim.stop();
      if (position != target) _navAnim.value = target;
      return;
    }
    _navAnim.animateWith(
      ScrollSpringSimulation(
        SceneMotion.release,
        position,
        target,
        speed,
        tolerance: const Tolerance(distance: .001, velocity: .015),
      ),
    );
  }

  void _followNav(ScrollUpdateNotification update, double delta) {
    if (!_draggingNav && _dirAccum < XScrollSpec.navDragDeadZone) return;
    _draggingNav = true;
    if (_navAnim.isAnimating) _navAnim.stop();
    final previous = _navAnim.value;
    // Once the finger owns the toolbar, reversing direction does not need
    // to pass another threshold. The exact same progress drives the FAB.
    final next = (previous + delta / _navTravel).clamp(0.0, 1.0);
    // AnimationController.value always notifies, even for equal values.
    // Long drags at either limit therefore must not rewrite the same value.
    if (next != previous) _navAnim.value = next;
    final time = update.dragDetails?.sourceTimeStamp;
    final previousTime = _lastDragSample;
    _lastDragSample = time;
    if (time != null && previousTime != null) {
      final dt = (time - previousTime).inMicroseconds / 1000000;
      if (dt > 0 && dt < .12) {
        _dragVelocity = ((_navAnim.value - previous) / dt).clamp(-7.0, 7.0);
      } else {
        _dragVelocity = 0;
      }
    } else {
      _dragVelocity = 0;
    }
  }

  void _releaseNav() {
    if (_draggingNav) {
      // Settle in the user's clear recent direction. Small corrections
      // under the hysteresis threshold still choose the nearest endpoint.
      final target = _lastDir < 0 && _dirAccum >= XScrollSpec.navShowThreshold
          ? 0.0
          : _lastDir > 0 && _dirAccum >= XScrollSpec.navHideThreshold
          ? 1.0
          : _navAnim.value >= .5
          ? 1.0
          : 0.0;
      _draggingNav = false;
      // A paused finger no longer carries velocity. The concrete drag
      // velocity is supplied only by the first ballistic notification.
      _dragVelocity = 0;
      _settleNav(target, velocity: 0);
    } else if (!_navAnim.isAnimating) {
      _settleNav(_navAnim.value >= .5 ? 1 : 0);
    }
  }

  /// Bring header/tabs/nav back (e.g. when home tab is tapped).
  void showBars() {
    _channelChromeTravel = null;
    _animateHeaderTo(0, XScrollSpec.showDuration);
    _lastDir = 0;
    _dirAccum = 0;
    _draggingNav = false;
    _dragVelocity = 0;
    _settleNav(0);
  }

  XChannelChromePose get channelChromePose => XChannelChromePose(
    progress.value,
    _navAnim.value,
    _navAnim.isAnimating ? _navTarget : (_navAnim.value < .5 ? 0 : 1),
    _headerAnim.isAnimating && _extent > 0 ? _animTo / _extent : null,
  );

  /// Borrow the exact painted chrome position while a horizontal channel
  /// gesture travels. A destination restores its own last visible chrome,
  /// clamped by its real reading depth. Reversals use the same clock.
  XChannelChromeTravel beginChannelChrome() {
    _headerAnim.stop();
    _navAnim.stop();
    _draggingNav = false;
    _dragVelocity = 0;
    _lastDir = 0;
    _dirAccum = 0;
    return _channelChromeTravel = XChannelChromeTravel._(
      progress.value,
      _navAnim.value,
    );
  }

  void followChannelChrome(
    XChannelChromeTravel origin, {
    required double targetDepth,
    required XChannelChromePose targetPose,
    required double fraction,
  }) {
    if (!identical(_channelChromeTravel, origin) || _reduceMotion) return;
    final t = fraction.clamp(0.0, 1.0);
    final limit = targetDepth.clamp(0.0, _extent);
    final headerTarget = (targetPose.header * _extent).clamp(0.0, limit);
    _setOffset(ui.lerpDouble(origin.header * _extent, headerTarget, t)!);
    final nav = ui.lerpDouble(
      origin.nav,
      targetDepth <= 1 ? 0.0 : targetPose.nav,
      t,
    )!;
    if ((_navAnim.value - nav).abs() > .000001) _navAnim.value = nav;
  }

  void finishChannelChrome(
    XChannelChromeTravel origin, {
    required double targetDepth,
    required XChannelChromePose targetPose,
  }) {
    if (!identical(_channelChromeTravel, origin)) return;
    followChannelChrome(
      origin,
      targetDepth: targetDepth,
      targetPose: targetPose,
      fraction: 1,
    );
    _channelChromeTravel = null;
    if (_reduceMotion) return;
    if (targetDepth <= 1) {
      _navTarget = 0;
    } else if (_navAnim.value > .001 && _navAnim.value < .999) {
      _settleNav(targetPose.navTarget);
    } else {
      _navTarget = _navAnim.value < .5 ? 0 : 1;
    }
    // Restore the actual old chrome, not just the old list pixels. If the
    // destination had a real vertical snap still in progress, resume it;
    // otherwise retain the exact viewing window until the user scrolls.
    final pending = targetPose.headerTarget;
    if (pending != null && _offset > 0 && _offset < _extent) {
      final limit = targetDepth.clamp(0.0, _extent);
      _animateHeaderTo(
        (pending * _extent).clamp(0.0, limit),
        XScrollSpec.snapDuration,
      );
    }
  }

  void reconcileChannelChrome(
    double targetDepth,
    XChannelChromePose targetPose,
  ) {
    final origin = beginChannelChrome();
    finishChannelChrome(
      origin,
      targetDepth: targetDepth,
      targetPose: targetPose,
    );
  }

  /// Scroll primary list to top and show bars.
  Future<void> scrollToTop() async {
    showBars();
    await ScrollToTop.animate(_controller, reduced: _reduceMotion);
  }

  bool _onNotification(ScrollNotification n) {
    if (_reduceMotion || n.metrics.axis != Axis.vertical) return false;
    if (_channelChromeTravel != null) {
      // A ballistic scroll on the leaving list cannot fight the horizontal
      // transition. An actual new vertical finger still takes ownership.
      if (n is ScrollStartNotification && n.dragDetails != null) {
        _channelChromeTravel = null;
      } else {
        return false;
      }
    }
    final m = n.metrics;
    if (n is ScrollStartNotification) {
      if (n.dragDetails != null) {
        _headerAnim.stop();
        _lastDir = 0;
        _dirAccum = 0;
        _draggingNav =
            _navAnim.isAnimating || (_navAnim.value > 0 && _navAnim.value < 1);
        _navAnim.stop();
        _dragVelocity = 0;
        _lastDragSample = n.dragDetails?.sourceTimeStamp;
      }
    } else if (n is ScrollUpdateNotification) {
      final delta = n.scrollDelta ?? 0; // > 0 = reading down
      if (m.pixels <= m.minScrollExtent) {
        // At (or overscrolled past) the top: everything fully shown.
        if (_offset != 0) {
          _headerAnim.stop();
          _setOffset(0);
        }
        _lastDir = 0;
        _dirAccum = 0;
        _draggingNav = false;
        _dragVelocity = 0;
        _settleNav(0, velocity: _navAnim.velocity.clamp(-7.0, 0.0));
      } else if (m.pixels >= m.maxScrollExtent && delta > 0) {
        // Bottom overscroll / bounce: ignore so bars don't jitter.
      } else if (delta != 0) {
        // Header: 1:1 quick-return. It can never be hidden more than the
        // content already scrolled away (first item stays reachable).
        _headerAnim.stop();
        final limit = (m.pixels - m.minScrollExtent).clamp(0.0, _extent);
        _setOffset((_offset + delta).clamp(0.0, limit));

        // Direct-drag geometry and ballistic direction share one coordinate;
        // no timed curve is layered over another on a direction change.
        final dir = delta > 0 ? 1 : -1;
        if (dir != _lastDir) {
          _lastDir = dir;
          _dirAccum = 0;
        }
        _dirAccum += delta.abs();
        if (n.dragDetails != null) {
          _followNav(n, delta);
        } else if (_draggingNav ||
            _dirAccum >=
                (dir > 0
                    ? XScrollSpec.navHideThreshold
                    : XScrollSpec.navShowThreshold)) {
          final velocity = _draggingNav ? _dragVelocity : null;
          _draggingNav = false;
          _dragVelocity = 0;
          _settleNav(dir > 0 ? 1 : 0, velocity: velocity);
        }
      }
    } else if (n is ScrollEndNotification) {
      _releaseNav();
      if (widget.snap && _offset > 0 && _offset < _extent) {
        final nearTop = (m.pixels - m.minScrollExtent) < _extent;
        final target = (nearTop || _offset < _extent / 2) ? 0.0 : _extent;
        _animateHeaderTo(target, XScrollSpec.snapDuration);
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    final top = insets.top;
    if (top != _topInset) {
      final p = progress.value;
      _topInset = top;
      _offset = p * _extent; // keep same visual progress
    }
    final bottom = insets.bottom;
    final navTotal = XScrollSpec.navHeight + bottom;
    _navTravel = navTotal;
    final headerTotal = top + _barsHeight;

    final contentPadding = EdgeInsets.only(top: headerTotal, bottom: navTotal);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: CampusPalette.of(context).systemOverlay,
      child: Material(
        color: widget.backgroundColor ?? CampusPalette.of(context).canvas,
        child: NotificationListener<ScrollNotification>(
          onNotification: _onNotification,
          child: Stack(
            children: [
              // Feed (full screen, under all bars).
              Positioned.fill(
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  removeBottom: true,
                  child: widget.body(context, _controller, contentPadding),
                ),
              ),

              // The stack, list and pinned slot constraints do not change as
              // the header slides. Only the paint/hit-test transform changes.
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: headerTotal,
                child: _MotionTranslate(
                  progress: progress,
                  travel: -headerTotal,
                  child: _HiddenChrome(
                    hidden: _headerHidden,
                    child: RepaintBoundary(
                      child: ColoredBox(
                        color: CampusPalette.of(context).headerBg,
                        child: Padding(
                          padding: EdgeInsets.only(top: top),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                height: XScrollSpec.toolbarHeight,
                                child: widget.header,
                              ),
                              if (widget.tabBar != null)
                                SizedBox(
                                  height: XScrollSpec.tabBarHeight,
                                  child: widget.tabBar,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              if (top > 0)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: top,
                  child: const IgnorePointer(child: _StatusScrim()),
                ),

              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: navTotal,
                child: _MotionTranslate(
                  progress: _navAnim,
                  travel: navTotal,
                  child: _HiddenChrome(
                    hidden: _navHidden,
                    child: RepaintBoundary(
                      child: ColoredBox(
                        color: CampusPalette.of(context).navBarBg,
                        child: Padding(
                          padding: EdgeInsets.only(bottom: bottom),
                          child: SizedBox(
                            height: XScrollSpec.navHeight,
                            child: widget.bottomNav,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              if (widget.fab != null)
                Positioned(
                  right: XScrollSpec.fabMargin,
                  bottom: XScrollSpec.fabMargin + bottom,
                  child: _MotionTranslate(
                    progress: _navAnim,
                    // Keep gestures / system inset clear even when nav hides.
                    origin: -XScrollSpec.navHeight,
                    travel: XScrollSpec.navHeight,
                    child: RepaintBoundary(child: widget.fab!),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reuse Flutter's pure-translation render path, including its translated
/// hit-testing/localToGlobal/semantics transforms. The listener updates only
/// paint and semantics, never a widget or layout. No filter or snapshot.
class _MotionTranslate extends SingleChildRenderObjectWidget {
  const _MotionTranslate({
    required this.progress,
    this.origin = 0,
    required this.travel,
    required super.child,
  });

  final ValueListenable<double> progress;
  final double origin;
  final double travel;

  @override
  _RenderMotionTranslate createRenderObject(BuildContext context) =>
      _RenderMotionTranslate(progress, origin, travel);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderMotionTranslate renderObject,
  ) => renderObject.configure(progress, origin, travel);
}

class _RenderMotionTranslate extends RenderTransform {
  _RenderMotionTranslate(this._progress, this._origin, this._travel)
    : _lastY = _origin + _progress.value * _travel,
      super(
        transform: Matrix4.translationValues(
          0,
          _origin + _progress.value * _travel,
          0,
        ),
      );

  ValueListenable<double> _progress;
  double _origin;
  double _travel;
  double _lastY;

  void configure(
    ValueListenable<double> progress,
    double origin,
    double travel,
  ) {
    if (progress != _progress) {
      if (attached) _progress.removeListener(_onProgress);
      _progress = progress;
      if (attached) _progress.addListener(_onProgress);
    }
    _origin = origin;
    _travel = travel;
    _onProgress();
  }

  void _onProgress() {
    final y = _origin + _progress.value * _travel;
    if (_lastY == y) return;
    _lastY = y;
    transform = Matrix4.translationValues(0, y, 0);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(_onProgress);
    _onProgress();
  }

  @override
  void detach() {
    _progress.removeListener(_onProgress);
    super.detach();
  }
}

/// Focus and semantics stay stable while the paint transform ticks; only an
/// actual visible/hidden boundary reconfigures this small gate subtree.
class _HiddenChrome extends StatelessWidget {
  const _HiddenChrome({required this.hidden, required this.child});
  final ValueListenable<bool> hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: hidden,
    child: child,
    builder: (_, hidden, child) => ExcludeFocus(
      excluding: hidden,
      child: ExcludeSemantics(
        excluding: hidden,
        child: IgnorePointer(ignoring: hidden, child: child!),
      ),
    ),
  );
}

/// A single painted system-inset scrim replaces four stacked filters.
class _StatusScrim extends StatelessWidget {
  const _StatusScrim();
  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: CampusPalette.of(context).background);
}

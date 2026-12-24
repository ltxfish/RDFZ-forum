// X (Twitter) Android home scaffold with scroll-aware header/tabs/bottom nav.
// Drop at: lib/widgets/x_home_scaffold.dart
//
// v2 — follows parts/scroll-measure/SPEC.md (all 156 frames of the X scroll
// recording video/34/34dcc48e…mp4, density 2.75 from FAB 152px = 56dp):
//  * Header (toolbar ≈53dp + tab row ≈48dp, one rigid block) moves 1:1 with the
//    content: offset = clamp(offset − Δscroll, −H, 0), H = status bar + 53 + 48
//    (≈157dp). Reverses immediately, no need to reach the top. NO snap
//    (never seen stopping half-way; SPEC §1). Slides under the status bar.
//  * Status-bar strip: ALWAYS a top-down fading blur + dim (SPEC §2).
//  * Bottom nav: NOT 1:1. Direction-triggered timed animation, 180ms
//    easeOutCubic; translates down its own height while fading (SPEC §3).
//    Hide after ≥24dp cumulative downward scroll, show after ≥48dp upward,
//    force show at the top of the list.
//  * FAB: translates by exactly the nav height, always opaque, no scale.
//  * No visible divider under the tab row or above the nav (SPEC §1/§3).
//
// Self-contained (flutter SDK only). Colours can be swapped for XColors later.

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Tunable constants (source: parts/scroll-measure/SPEC.md).
class XScrollSpec {
  XScrollSpec._();

  /// Toolbar row (avatar · logo · search). 44→≈150 px540 ≈ 53dp (SPEC §1 f1).
  static const double toolbarHeight = 53;

  /// Tab row incl. 2dp white indicator. ≈150→216 px540 ≈ 48dp (SPEC §1 f1).
  static const double tabBarHeight = 48;

  /// Bottom nav content height (excl. system gesture inset). Total travel
  /// measured 79 px540 = 57.5dp incl. inset; with a ~5dp inset ≈ 52dp content.
  static const double navHeight = 52;

  /// FAB: 56dp, 16dp from right edge (measured 18 incl. shadow), 16dp above
  /// nav (measured 22.5 incl. shadow; tune by eye) — SPEC §4.
  static const double fabSize = 56;
  static const double fabMargin = 16;

  /// Frosted bars (header + nav): blur σ≈20 + black 85% (SPEC §1/§3).
  static const Color barColor = Color(0xD9000000);
  static const double blurSigma = 20;

  /// Status-bar strip: top-down fading blur (max σ) + dim (top alpha) (§2).
  static const double statusBlurSigma = 6;
  static const double statusDimTop = 0.45;

  /// Kept for API compatibility; no divider is drawn (none visible in video).
  static const Color divider = Color(0xFF2F3336);

  /// Header snap: OFF by default (SPEC §1). If enabled, |offset|<H/2 → 0.
  static const bool snap = false;
  static const Duration snapDuration = Duration(milliseconds: 150);

  /// Bottom nav / FAB timed animation (SPEC §3).
  static const Duration navDuration = Duration(milliseconds: 180);
  static const Curve navCurve = Curves.easeOutCubic;
  static const double navHideThreshold = 24; // dp of downward scroll
  static const double navShowThreshold = 48; // dp of upward scroll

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
    this.backgroundColor = Colors.black,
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
  final Color backgroundColor;

  /// Header progress: 0 = fully shown, 1 = fully hidden (1:1 with scroll).
  static ValueListenable<double>? progressOf(BuildContext context) =>
      context.findAncestorStateOfType<XHomeScaffoldState>()?.progress;

  /// Bottom-nav/FAB progress (curved): 0 = shown, 1 = hidden (timed anim).
  static ValueListenable<double>? navProgressOf(BuildContext context) =>
      context.findAncestorStateOfType<XHomeScaffoldState>()?.navProgress;

  static XHomeScaffoldState? of(BuildContext context) =>
      context.findAncestorStateOfType<XHomeScaffoldState>();

  @override
  State<XHomeScaffold> createState() => XHomeScaffoldState();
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

  late final AnimationController _headerAnim = AnimationController(
    vsync: this,
    duration: XScrollSpec.snapDuration,
  )..addListener(_onHeaderAnim);
  double _animFrom = 0, _animTo = 0;

  // ---- Bottom nav + FAB (timed) ----
  late final AnimationController _navAnim = AnimationController(
    vsync: this,
    duration: XScrollSpec.navDuration,
  );
  late final CurvedAnimation _navCurved = CurvedAnimation(
    parent: _navAnim,
    curve: XScrollSpec.navCurve,
    // Decelerating in both directions (measured show/hide curves match).
    reverseCurve: XScrollSpec.navCurve.flipped,
  );

  /// Curved nav progress 0 (shown) .. 1 (hidden).
  Animation<double> get navProgress => _navCurved;

  bool _navHidden = false;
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
    _headerAnim.dispose();
    _navCurved.dispose();
    _navAnim.dispose();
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
    final t = Curves.easeOut.transform(_headerAnim.value);
    _setOffset(ui.lerpDouble(_animFrom, _animTo, t)!);
  }

  void _animateHeaderTo(double target, Duration d) {
    _headerAnim.stop();
    if ((target - _offset).abs() < 0.5) {
      _setOffset(target);
      return;
    }
    _animFrom = _offset;
    _animTo = target;
    _headerAnim.duration = d;
    _headerAnim.forward(from: 0);
  }

  // ---- nav helpers ----
  void _setNavHidden(bool hidden) {
    if (_navHidden == hidden) return;
    _navHidden = hidden;
    if (hidden) {
      _navAnim.forward();
    } else {
      _navAnim.reverse();
    }
  }

  /// Bring header/tabs/nav back (e.g. when home tab is tapped).
  void showBars() {
    _animateHeaderTo(0, XScrollSpec.showDuration);
    _lastDir = 0;
    _dirAccum = 0;
    _setNavHidden(false);
  }

  /// Scroll primary list to top and show bars.
  Future<void> scrollToTop() async {
    showBars();
    if (_controller.hasClients) {
      await _controller.animateTo(
        0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
      );
    }
  }

  bool _onNotification(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final m = n.metrics;
    if (n is ScrollStartNotification) {
      if (n.dragDetails != null) _headerAnim.stop();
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
        _setNavHidden(false);
      } else if (m.pixels >= m.maxScrollExtent && delta > 0) {
        // Bottom overscroll / bounce: ignore so bars don't jitter.
      } else if (delta != 0) {
        // Header: 1:1 quick-return. It can never be hidden more than the
        // content already scrolled away (first item stays reachable).
        _headerAnim.stop();
        final limit = (m.pixels - m.minScrollExtent).clamp(0.0, _extent);
        _setOffset((_offset + delta).clamp(0.0, limit));

        // Nav/FAB: direction-triggered after cumulative distance.
        final dir = delta > 0 ? 1 : -1;
        if (dir != _lastDir) {
          _lastDir = dir;
          _dirAccum = 0;
        }
        _dirAccum += delta.abs();
        if (dir > 0 &&
            !_navHidden &&
            _dirAccum >= XScrollSpec.navHideThreshold) {
          _setNavHidden(true);
        } else if (dir < 0 &&
            _navHidden &&
            _dirAccum >= XScrollSpec.navShowThreshold) {
          _setNavHidden(false);
        }
      }
    } else if (n is ScrollEndNotification) {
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
    final mq = MediaQuery.of(context);
    final top = mq.padding.top;
    if (top != _topInset) {
      final p = progress.value;
      _topInset = top;
      _offset = p * _extent; // keep same visual progress
    }
    final bottom = mq.padding.bottom;
    final navTotal = XScrollSpec.navHeight + bottom;
    final headerTotal = top + _barsHeight;

    final contentPadding = EdgeInsets.only(top: headerTotal, bottom: navTotal);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Material(
        color: widget.backgroundColor,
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

              // Header + tabs: one rigid block, 1:1, slides under status bar.
              ValueListenableBuilder<double>(
                valueListenable: progress,
                builder: (context, p, child) => Positioned(
                  top: -p * headerTotal,
                  left: 0,
                  right: 0,
                  height: headerTotal,
                  child: IgnorePointer(ignoring: p >= 0.999, child: child),
                ),
                child: _Frosted(
                  color: XScrollSpec.barColor,
                  sigma: XScrollSpec.blurSigma,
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

              // Status-bar strip: always-on top-down fading blur + dim.
              if (top > 0)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: top,
                  child: const IgnorePointer(child: _StatusScrim()),
                ),

              // Bottom nav: timed slide-down by its own height + fade.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: navTotal,
                child: AnimatedBuilder(
                  animation: _navCurved,
                  builder: (context, child) {
                    final p = _navCurved.value;
                    final o = (1 - Curves.easeOut.transform(p.clamp(0.0, 1.0)))
                        .clamp(0.0, 1.0);
                    if (p >= 0.999) return const SizedBox.shrink();
                    return IgnorePointer(
                      ignoring: _navHidden,
                      child: Transform.translate(
                        offset: Offset(0, p * navTotal),
                        child: Opacity(opacity: o, child: child),
                      ),
                    );
                  },
                  child: _Frosted(
                    color: XScrollSpec.barColor,
                    sigma: XScrollSpec.blurSigma,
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

              // FAB: translates by exactly the nav height, always opaque.
              if (widget.fab != null)
                AnimatedBuilder(
                  animation: _navCurved,
                  builder: (context, child) {
                    final p = _navCurved.value;
                    return Positioned(
                      right: XScrollSpec.fabMargin,
                      bottom: navTotal + XScrollSpec.fabMargin - p * navTotal,
                      child: child!,
                    );
                  },
                  child: widget.fab!,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Translucent dark bar over blurred content.
class _Frosted extends StatelessWidget {
  const _Frosted({
    required this.color,
    required this.child,
    required this.sigma,
  });
  final Color color;
  final Widget child;
  final double sigma;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: ColoredBox(color: color, child: child),
      ),
    );
  }
}

/// Status-bar strip: blur strongest at the top fading to none at the bottom
/// (approximated with 4 stacked bands of decreasing σ, robust on Skia and
/// Impeller), plus a black gradient dim (statusDimTop → 0). SPEC §2.
class _StatusScrim extends StatelessWidget {
  const _StatusScrim();

  static const int _bands = 4;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final h = c.maxHeight;
        final bandH = h / _bands;
        return Stack(
          children: [
            for (var i = 0; i < _bands; i++)
              Positioned(
                top: i * bandH,
                left: 0,
                right: 0,
                height: bandH,
                child: ClipRect(
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(
                      sigmaX: XScrollSpec.statusBlurSigma * (1 - i / _bands),
                      sigmaY: XScrollSpec.statusBlurSigma * (1 - i / _bands),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: XScrollSpec.statusDimTop),
                      Colors.black.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

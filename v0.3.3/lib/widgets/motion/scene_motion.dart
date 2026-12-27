import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

/// Shared response and release timings. Reversible animations remain on the
/// same curve until an endpoint, so changing direction never teleports.
abstract final class SceneMotion {
  static const feedback = Duration(milliseconds: 120);
  static const count = Duration(milliseconds: 160);
  static const tab = Duration(milliseconds: 220);
  static const arrival = Duration(milliseconds: 180);
  static const enter = Duration(milliseconds: 300);
  static const exit = Duration(milliseconds: 240);
  static const settle = Curves.easeOutCubic;
  static const snap = Cubic(.18, .93, .32, 1);
  // Page-sized changes should gather velocity less abruptly than a tiny
  // button release. Gesture progress itself stays completely uncurved.
  static const routeTravel = Cubic(.22, .45, .30, 1);
  static const release = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 36,
  );

  /// App-owned custom transitions (e.g. a video Hero/fade) share the same
  /// single SDK predictive-back observer as ordinary pages. The OS owns
  /// its real gesture; this wrapper does not add a competing drag detector.
  static Widget predictiveBackHost<T>(PageRoute<T> route, Widget child) =>
      _ForumBackHost<T>(
        route: route,
        child: child,
        fallback: (_, content) => content,
      );

  /// Keep native modal drag, scrim and route result ownership.
  static AnimationStyle sheet(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: Duration(milliseconds: 260),
          reverseDuration: Duration(milliseconds: 200),
        );
}

/// App-owned routes can hand entering animation directly to system back.
class ForumMaterialPageRoute<T> extends MaterialPageRoute<T> {
  ForumMaterialPageRoute({
    required super.builder,
    super.settings,
    super.fullscreenDialog,
    super.allowSnapshotting = true,
    this.allowIncomingTakeOver = true,
  });
  // Flutter Hero cannot divert an active push flight to a predictive gesture
  // until the route direction is reverse. Media routes with a live Hero opt
  // out of pre-settle takeover; ordinary completed-route prediction is intact.
  final bool allowIncomingTakeOver;
  bool get canTakeOverIncoming =>
      allowIncomingTakeOver &&
      isCurrent &&
      !isFirst &&
      !willHandlePopInternally &&
      // ignore: deprecated_member_use
      !hasScopedWillPopCallback &&
      popDisposition == RoutePopDisposition.pop &&
      animation?.status == AnimationStatus.forward &&
      (animation?.value ?? 0) > 0 &&
      (secondaryAnimation?.isDismissed ?? false) &&
      !popGestureInProgress;
}

/// A single, coordinated foreground / background trajectory. The SDK still
/// owns edge recognition, cancellation, dirty-form guards, route lifecycles,
/// keyboard focus and pop results. No screenshots, filters or animated layout.
class ForumPageTransitionsBuilder extends CupertinoPageTransitionsBuilder {
  const ForumPageTransitionsBuilder();

  @override
  Duration get transitionDuration => SceneMotion.enter;
  @override
  Duration get reverseTransitionDuration => SceneMotion.exit;

  @override
  DelegatedTransitionBuilder get delegatedTransition => _coveredPage;

  static Widget _coveredPage(
    BuildContext context,
    Animation<double> entering,
    Animation<double> covering,
    bool allowSnapshotting,
    Widget? child,
  ) => _SceneTrack(
    key: const ValueKey('forum-covered-track'),
    amount: covering,
    reducedValue: 0,
    builder: (context, progress, content) =>
        _CoveredPlane(progress: progress, child: content),
    child: child ?? const SizedBox.shrink(),
  );

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final scene = _SceneTrack(
      amount: animation,
      reducedValue: 1,
      builder: (context, progress, content) {
        // Keep the active page opaque even during prediction. The moving
        // edge reveals the real underlying route, never a second ghost of its
        // text and images. Only its thin leading shadow changes with progress.
        return _RoutePlaneTransform(
          progress: progress,
          covered: false,
          vertical: route.fullscreenDialog,
          mirrored: Directionality.of(context) == TextDirection.rtl,
          child: _MovingPlaneEdge(
            progress: progress,
            vertical: route.fullscreenDialog,
            child: content,
          ),
        );
      },
      child: _coveredPage(context, animation, secondaryAnimation, false, child),
    );
    // Flutter 3.32 has a real Android predictive-back channel, but does not
    // dispatch its animation to a custom Cupertino builder automatically.
    // Bridge those events to the public PageRoute gesture lifecycle. Keep
    // the existing app-side edge detector ONLY where the OS has not reserved
    // a system gesture edge (e.g. three-button navigation).
    return _ForumBackHost<T>(
      route: route,
      child: scene,
      fallback: (context, content) => super.buildTransitions<T>(
        route,
        context,
        kAlwaysCompleteAnimation,
        kAlwaysDismissedAnimation,
        content,
      ),
    );
  }
}

/// One SDK route owner for Android's actual platform back events. We do not
/// draw the system arrow, infer motion from a fake touch, or bypass PopScope.
class _ForumBackHost<T> extends StatefulWidget {
  const _ForumBackHost({
    required this.route,
    required this.child,
    required this.fallback,
  });
  final PageRoute<T> route;
  final Widget child;
  final Widget Function(BuildContext, Widget) fallback;

  @override
  State<_ForumBackHost<T>> createState() => _ForumBackHostState<T>();
}

class _ForumBackHostState<T> extends State<_ForumBackHost<T>>
    with WidgetsBindingObserver {
  final _contentKey = GlobalKey();
  bool _ownsGesture = false;
  double _startRouteValue = 1, _startSystemProgress = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent event) {
    final route = widget.route;
    if (!mounted ||
        _ownsGesture ||
        event.isButtonEvent ||
        Theme.of(context).platform != TargetPlatform.android ||
        !route.isCurrent ||
        MediaQuery.viewInsetsOf(context).bottom > 0 ||
        !(route.popGestureEnabled ||
            (route is ForumMaterialPageRoute<T> &&
                route.canTakeOverIncoming))) {
      return false;
    }
    // Both system swipe edges travel the route's normal exit axis, preserving
    // navigation history while the OS handles its own directional affordance.
    _ownsGesture = true;
    _startRouteValue = route.animation?.value ?? 1;
    _startSystemProgress = event.progress;
    route.handleStartBackGesture(progress: _startRouteValue);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent event) {
    if (mounted && _ownsGesture) {
      if (!widget.route.isCurrent || widget.route.navigator == null) {
        handleCancelBackGesture();
        return;
      }
      widget.route.handleUpdateBackGestureProgress(
        progress:
            (_startRouteValue * (1 - event.progress + _startSystemProgress))
                .clamp(0.0, 1.0),
      );
    }
  }

  @override
  void handleCancelBackGesture() {
    if (!_ownsGesture) return;
    _ownsGesture = false;
    if (mounted && widget.route.navigator != null) {
      widget.route.handleCancelBackGesture();
    }
  }

  @override
  void handleCommitBackGesture() {
    if (!_ownsGesture) return;
    _ownsGesture = false;
    if (!mounted || widget.route.navigator == null) return;
    final route = widget.route;
    // Respect a veto that appeared while the finger was down (e.g. changed
    // draft state or an intervening route). The SDK's ordinary maybePop
    // path invokes guards instead of unconditionally popping protected data.
    if (!route.isCurrent ||
        route.popDisposition != RoutePopDisposition.pop ||
        route.willHandlePopInternally) {
      route.handleCancelBackGesture();
      if (route.isCurrent) unawaited(route.navigator!.maybePop());
    } else {
      route.handleCommitBackGesture();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_ownsGesture &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached ||
            state == AppLifecycleState.hidden)) {
      handleCancelBackGesture();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // If a route vanished by some other means during a native gesture,
    // release only our own gesture accounting. A completed/cancelled SDK
    // gesture has already taken responsibility for the settle animation.
    if (_ownsGesture) {
      final navigator = widget.route.navigator;
      if (navigator?.userGestureInProgress ?? false) {
        navigator!.didStopUserGesture();
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = KeyedSubtree(key: _contentKey, child: widget.child);
    final system = MediaQuery.systemGestureInsetsOf(context);
    final osEdges =
        Theme.of(context).platform == TargetPlatform.android &&
        (system.left > 0 || system.right > 0);
    // A system swipe in its reserved inset must never simultaneously start
    // our Cupertino recognizer. If navigation mode changes, the stable key
    // keeps the real page (including input and scroll position) mounted.
    return osEdges ? content : widget.fallback(context, content);
  }
}

typedef _SceneTrackBuilder =
    Widget Function(BuildContext, Animation<double>, Widget);

/// CurvedAnimation remembers the active direction until an endpoint. A press
/// of Back during a push therefore reverses from its current visual position;
/// a completed page under the finger follows the raw Navigator progress.
class _SceneTrack extends StatefulWidget {
  const _SceneTrack({
    super.key,
    required this.amount,
    required this.reducedValue,
    required this.builder,
    required this.child,
  });

  final Animation<double> amount;
  final double reducedValue;
  final _SceneTrackBuilder builder;
  final Widget child;

  @override
  State<_SceneTrack> createState() => _SceneTrackState();
}

class _SceneTrackState extends State<_SceneTrack> {
  late CurvedAnimation _curve;
  ValueListenable<bool>? _gestures;
  Animation<double>? _gestureCurve;
  void _gestureChanged() {
    // Preserve actual raw controller value so shared media flights continue.
    // Capture the current curved geometry before a second event can arrive.
    _gestureCurve = (_gestures?.value ?? false)
        ? widget.amount.drive(
            CurveTween(
              curve: _GestureContinuityCurve(widget.amount.value, _curve.value),
            ),
          )
        : null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final gestures = Navigator.of(context).userGestureInProgressNotifier;
    if (!identical(gestures, _gestures)) {
      _gestures?.removeListener(_gestureChanged);
      _gestures = gestures;
      gestures.addListener(_gestureChanged);
      _gestureChanged();
    }
  }

  @override
  void initState() {
    super.initState();
    _curve = _makeCurve();
  }

  CurvedAnimation _makeCurve() => CurvedAnimation(
    parent: widget.amount,
    curve: SceneMotion.routeTravel,
    reverseCurve: SceneMotion.routeTravel.flipped,
  );

  @override
  void didUpdateWidget(covariant _SceneTrack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.amount != widget.amount) {
      _curve.dispose();
      _curve = _makeCurve();
      _gestureChanged();
    }
  }

  @override
  void dispose() {
    _gestures?.removeListener(_gestureChanged);
    _curve.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: Navigator.of(context).userGestureInProgressNotifier,
    builder: (context, followingFinger, child) {
      final reduced = MediaQuery.disableAnimationsOf(context);
      final progress = reduced
          ? (widget.reducedValue == 0
                ? kAlwaysDismissedAnimation
                : kAlwaysCompleteAnimation)
          : (followingFinger ? (_gestureCurve ?? widget.amount) : _curve);
      return widget.builder(context, progress, child!);
    },
    child: widget.child,
  );
}

/// The finger curve passes through the exact currently painted coordinate.
class _GestureContinuityCurve extends Curve {
  const _GestureContinuityCurve(this.raw, this.visual);
  final double raw, visual;
  @override
  double transformInternal(double t) {
    if (raw <= .00001 || raw >= .99999) return t;
    return t <= raw
        ? visual * t / raw
        : visual + (1 - visual) * (t - raw) / (1 - raw);
  }
}

/// The covered page uses the same original shift, minute depth scale and
/// shade, but coordinate updates no longer rebuild widget/stack/layout trees.
class _CoveredPlane extends StatelessWidget {
  const _CoveredPlane({required this.progress, required this.child});
  final Animation<double> progress;
  final Widget child;

  @override
  Widget build(BuildContext context) => _RoutePlaneTransform(
    progress: progress,
    covered: true,
    vertical: false,
    mirrored: Directionality.of(context) == TextDirection.rtl,
    child: CustomPaint(foregroundPainter: _CoverShade(progress), child: child),
  );
}

/// A single render listener handles both scene axes. Use the SDK
/// RenderTransform's native painting, hit testing and semantic transform
/// implementation: the active route follows its pixels; the background
/// plane retains its original hit-testing convention.
class _RoutePlaneTransform extends SingleChildRenderObjectWidget {
  const _RoutePlaneTransform({
    required this.progress,
    required this.covered,
    required this.vertical,
    required this.mirrored,
    required super.child,
  });
  final Animation<double> progress;
  final bool covered, vertical, mirrored;

  @override
  _RenderRoutePlane createRenderObject(BuildContext context) =>
      _RenderRoutePlane(progress, covered, vertical, mirrored);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderRoutePlane renderObject,
  ) => renderObject.configure(progress, covered, vertical, mirrored);
}

class _RenderRoutePlane extends RenderTransform {
  _RenderRoutePlane(
    this._progress,
    this._covered,
    this._vertical,
    this._mirrored,
  ) : super(
        transform: Matrix4.identity(),
        alignment: Alignment.center,
        transformHitTests: !_covered,
      );
  Animation<double> _progress;
  bool _covered, _vertical, _mirrored;
  double? _lastProgress;
  Size? _lastSize;

  void configure(
    Animation<double> progress,
    bool covered,
    bool vertical,
    bool mirrored,
  ) {
    if (!identical(progress, _progress)) {
      if (attached) _progress.removeListener(_sync);
      _progress = progress;
      if (attached) _progress.addListener(_sync);
      _lastProgress = null;
    }
    if (_covered != covered || _vertical != vertical || _mirrored != mirrored) {
      _covered = covered;
      _vertical = vertical;
      _mirrored = mirrored;
      transformHitTests = !covered;
      _lastProgress = null;
    }
    _sync();
  }

  void _sync() {
    if (!hasSize) return;
    final p = _progress.value.clamp(0.0, 1.0);
    if (_lastProgress == p && _lastSize == size) return;
    _lastProgress = p;
    _lastSize = size;
    final direction = _mirrored ? -1.0 : 1.0;
    final dx = _covered
        ? -direction * size.width * .09 * p
        : _vertical
        ? 0.0
        : direction * size.width * (1 - p);
    final dy = !_covered && _vertical ? size.height * (1 - p) : 0.0;
    final scale = _covered ? 1 - .006 * p : 1.0;
    // RenderTransform aligns the scale around the page center, while the
    // translation stays in logical pixels. At rest this is exactly identity.
    transform = Matrix4.diagonal3Values(scale, scale, 1)
      ..setEntry(0, 3, dx)
      ..setEntry(1, 3, dy);
  }

  @override
  void performLayout() {
    super.performLayout();
    _sync();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(_sync);
    _sync();
  }

  @override
  void detach() {
    _progress.removeListener(_sync);
    super.detach();
  }
}

class _CoverShade extends CustomPainter {
  _CoverShade(this.progress) : super(repaint: progress);
  final Animation<double> progress;
  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.value.clamp(0.0, 1.0);
    if (p > 0) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = Colors.black.withValues(alpha: p * .14),
      );
    }
  }

  @override
  bool shouldRepaint(_CoverShade old) => old.progress != progress;
}

/// The old 18dp leading shadow is now a retained, paint-only strip. No
/// animated layout, blur, screenshot, opacity group or page rebuild.
class _MovingPlaneEdge extends StatelessWidget {
  const _MovingPlaneEdge({
    required this.progress,
    required this.vertical,
    required this.child,
  });
  final Animation<double> progress;
  final bool vertical;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        child,
        if (!reduced)
          Positioned(
            top: vertical ? -18 : 0,
            bottom: vertical ? null : 0,
            left: vertical
                ? 0
                : rtl
                ? null
                : -18,
            right: vertical
                ? 0
                : rtl
                ? -18
                : null,
            width: vertical ? null : 18,
            height: vertical ? 18 : null,
            child: IgnorePointer(
              child: CustomPaint(
                painter: _PlaneLeadingShade(progress, vertical, rtl),
              ),
            ),
          ),
      ],
    );
  }
}

class _PlaneLeadingShade extends CustomPainter {
  _PlaneLeadingShade(this.progress, this.vertical, this.rtl)
    : super(repaint: progress);
  final Animation<double> progress;
  final bool vertical, rtl;
  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.value.clamp(0.0, 1.0);
    if (p >= .9999 || p <= .0001 || size.isEmpty) return;
    final bounds = Offset.zero & size;
    final gradient = LinearGradient(
      begin: vertical
          ? Alignment.bottomCenter
          : rtl
          ? Alignment.centerLeft
          : Alignment.centerRight,
      end: vertical
          ? Alignment.topCenter
          : rtl
          ? Alignment.centerRight
          : Alignment.centerLeft,
      colors: [
        Colors.black.withValues(alpha: .22 * (1 - p)),
        Colors.transparent,
      ],
    );
    canvas.drawRect(bounds, Paint()..shader = gradient.createShader(bounds));
  }

  @override
  bool shouldRepaint(_PlaneLeadingShade old) =>
      old.progress != progress || old.vertical != vertical || old.rtl != rtl;
}

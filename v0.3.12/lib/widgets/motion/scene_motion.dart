import 'package:tweaxy/widgets/motion/motion_frame_audit.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'compose_portal.dart';
import 'page_return.dart';
import 'package:tweaxy/theme/x_theme.dart' show CampusPalette;
import 'package:tweaxy/theme/forum_backdrop.dart';
import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';

/// Shared response and release timings. Reversible animations remain on the
/// same curve until an endpoint, so changing direction never teleports.
abstract final class SceneMotion {
  static const feedback = Duration(milliseconds: 120);
  static const count = Duration(milliseconds: 160);
  static const tab = Duration(milliseconds: 300);
  static const arrival = Duration(milliseconds: 235);
  static const enter = Duration(milliseconds: 260);
  static const exit = Duration(milliseconds: 220);
  // Keep the accepted responsive forward clock, but restore the original
  // 0.3.12 return's exact 220ms release and predictive cancel/commit budget.
  // Editor and media routes retain their independent timing.
  static const readingEnter = Duration(milliseconds: 210);
  static const readingExit = exit;
  static const settle = Curves.easeOutCubic;
  static const glide = Cubic(.2, .72, .22, 1);
  static const snap = Cubic(.18, .93, .32, 1);
  // Page-sized changes should gather velocity less abruptly than a tiny
  // button release. The live back gesture has its own travel mapping.
  static const routeTravel = Cubic(.21, .56, .24, 1);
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
      : AppearanceScope.maybeOf(context)?.motion == MotionStyle.quick
      ? const AnimationStyle(
          duration: Duration(milliseconds: 170),
          reverseDuration: Duration(milliseconds: 145),
        )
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
    this.retainMediaRouteTiming = false,
    this.threadEntrance = false,
  });
  // Flutter Hero cannot divert an active push flight to a predictive gesture
  // until the route direction is reverse. Media routes with a live Hero opt
  // out of pre-settle takeover; ordinary completed-route prediction is intact.
  final bool allowIncomingTakeOver;

  /// A continuing video lease keeps its independently verified journey.
  /// A photo Hero may share this shorter ordinary detail turn; the
  /// fullscreen image/video routes provide their own durations.
  final bool retainMediaRouteTiming;
  // Only the detail route, never a delegated cover, owns the focus-in.
  final bool threadEntrance;

  Route<dynamic>? _actualPrevious;

  // The SDK supplies the same mounted body on successive transition ticks.
  // Keep the canvas and its Stack stable, including on delegated transitions.
  RepaintBoundary? _paper;
  ForumNativeReturnBackdrop? _backdrop;

  Widget _wrapSurface(Widget surface, bool visible) {
    final cached = _backdrop;
    if (cached != null &&
        cached.visible == visible &&
        identical(cached.child, surface))
      return cached;
    final result = ForumNativeReturnBackdrop(visible: visible, child: surface);
    // A delegated cover can have a different child on the same frame.
    if (identical(surface, _paper)) _backdrop = result;
    return result;
  }

  Widget _retain(Widget body) {
    final cached = _paper;
    if (cached != null &&
        identical((cached.child! as ForumCanvas).child, body)) {
      return cached;
    }
    return _paper = RepaintBoundary(child: ForumCanvas(child: body));
  }

  @override
  void dispose() {
    _paper = null;
    _backdrop = null;
    super.dispose();
  }

  @override
  void didChangePrevious(Route<dynamic>? previousRoute) {
    super.didChangePrevious(previousRoute);
    _actualPrevious = previousRoute;
  }

  bool get _shortReadingTurn {
    if (fullscreenDialog ||
        settings.name == ComposePortal.routeName ||
        retainMediaRouteTiming) {
      return false;
    }
    final theme = Theme.of(navigator!.context);
    final builder = theme.pageTransitionsTheme.builders[theme.platform];
    return builder is ForumPageTransitionsBuilder &&
        builder.motion == MotionStyle.vivid;
  }

  bool get _iosReduced {
    final context = navigator?.context;
    return context != null &&
        Theme.of(context).platform == TargetPlatform.iOS &&
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
  }

  @override
  Duration get transitionDuration => _iosReduced
      ? Duration.zero
      : _shortReadingTurn
      ? SceneMotion.readingEnter
      : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration => _iosReduced
      ? Duration.zero
      : _shortReadingTurn
      ? SceneMotion.readingExit
      : super.reverseTransitionDuration;

  // Preserve the SDK's pop, result, gesture ownership and status listener.
  // Replace only the default long settle on the same route controller,
  // before its first vsync. Never restart at a synthetic start position.
  void _finishPreview(bool commit) {
    final c = controller;
    if (fullscreenDialog || c == null || !c.isAnimating) return;
    final expected = commit ? AnimationStatus.reverse : AnimationStatus.forward;
    if (c.status != expected) return;
    final remaining = commit ? c.value : 1.0 - c.value;
    final full = reverseTransitionDuration.inMilliseconds;
    final ms =
        (full *
                (commit
                    ? .32 + .68 * remaining
                    : .30 + .48 * (remaining / .34).clamp(0.0, 1.0)))
            .round();
    final card = commit && _NativeCardSession.committedFor(this);
    final returningCard = !commit && _NativeCardSession.cancellingFor(this);
    final d = Duration(
      // The card release has a strong initial launch and a short visible
      // tail. Scale its observed 214ms vivid clock with the existing motion
      // preference; do not change ordinary Back or introduce a delay.
      milliseconds: remaining < .0001
          ? 0
          : card
          ? (full * .973).round()
          : ms,
    );
    if (commit) {
      c.animateBack(
        0,
        duration: d,
        curve: card
            ? ForumNativeCardMotion.commitTravel
            : const Cubic(.25, .27, .57, 1),
      );
    } else {
      // The tab glide spends most of a card's return in its first few
      // frames. Distribute the movement across the actual release budget.
      c.animateTo(
        1,
        duration: d,
        curve: returningCard
            ? const Cubic(.27, .25, .32, 1)
            : SceneMotion.glide,
      );
    }
  }

  @override
  void handleCommitBackGesture() {
    final settle = isCurrent;
    super.handleCommitBackGesture();
    if (settle) _finishPreview(true);
  }

  @override
  void handleCancelBackGesture() {
    final settle = isCurrent;
    super.handleCancelBackGesture();
    if (settle) _finishPreview(false);
  }

  bool get _allowsInteractiveReturn =>
      !isFirst &&
      !willHandlePopInternally &&
      // ignore: deprecated_member_use
      !hasScopedWillPopCallback &&
      popDisposition == RoutePopDisposition.pop;

  bool get canTakeOverIncoming =>
      allowIncomingTakeOver &&
      isCurrent &&
      _allowsInteractiveReturn &&
      animation?.status == AnimationStatus.forward &&
      (animation?.value ?? 0) > 0 &&
      (secondaryAnimation?.isDismissed ?? false) &&
      !popGestureInProgress;
}

/// One transaction for the SDK's currently owned predictive swipe, keyed
/// by the actual Navigator and its real adjacent routes. The existing route
/// animation is the sole timebase (including the commit/cancel settle). No
/// gesture, extra controller, delayed pop, or fake system affordance.
class _NativeCardSession {
  _NativeCardSession(
    this.route,
    this.previous,
    this.navigator,
    this.rightEdge,
  ) {
    _sessions[navigator]?.close();
    _sessions[navigator] = this;
    route.animation!.addStatusListener(_status);
  }

  static final _sessions = Expando<_NativeCardSession>();
  final ForumMaterialPageRoute<dynamic> route;
  final MaterialPageRoute<dynamic> previous;
  final NavigatorState navigator;
  final bool rightEdge;
  double? committedAt;
  bool _closed = false;
  bool _released = false;

  // Only the same live, permitted pair may intercept its own cancelled
  // return. A commit, an overlay, another edge or an OS/button fallback
  // is not a continuation of this card.
  bool canRegrasp(PageRoute<dynamic> owner, PredictiveBackEvent event) =>
      !_closed &&
      _released &&
      committedAt == null &&
      identical(_sessions[navigator], this) &&
      identical(route, owner) &&
      identical(route._actualPrevious, previous) &&
      identical(previous.navigator, navigator) &&
      previous.isActive &&
      navigator.userGestureInProgress &&
      route.animation?.status == AnimationStatus.forward &&
      (route.animation?.value ?? 0) > 0 &&
      (route.animation?.value ?? 1) < 1 &&
      (route.secondaryAnimation?.isDismissed ?? false) &&
      route._allowsInteractiveReturn &&
      (event.swipeEdge == SwipeEdge.right) == rightEdge;

  void regrasp() => _released = false;

  static bool cancellingFor(ForumMaterialPageRoute<dynamic> route) {
    final nav = route.navigator;
    final state = nav == null ? null : _sessions[nav];
    return state != null &&
        identical(state.route, route) &&
        state._released &&
        state.committedAt == null;
  }

  static bool committedFor(ForumMaterialPageRoute<dynamic> route) {
    final nav = route.navigator;
    final state = nav == null ? null : _sessions[nav];
    return state != null &&
        !state._closed &&
        identical(state.route, route) &&
        state.committedAt != null;
  }

  void commit() {
    _released = true;
    final value = route.animation!.value;
    // A committed swipe without any rendered preview is still the accepted
    // ordinary Back. Do not invent a card with zero preview movement.
    if (value >= 1) {
      close();
    } else {
      committedAt = value;
    }
  }

  void cancel() {
    _released = true;
    if (route.animation?.value == 1) close();
  }

  void _status(AnimationStatus status) {
    // The actual finger may return exactly to the screen edge, then pull
    // again without releasing. Only the released transaction may end.
    if (_released &&
        (status == AnimationStatus.dismissed ||
            status == AnimationStatus.completed)) {
      close();
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    route.animation?.removeStatusListener(_status);
    if (identical(_sessions[navigator], this)) _sessions[navigator] = null;
  }

  static ForumNativeCardPose? forRoute(
    ModalRoute<dynamic>? owner,
    bool covered,
    double progress,
  ) {
    final nav = owner?.navigator;
    final state = nav == null ? null : _sessions[nav];
    if (state == null ||
        state._closed ||
        state.route.navigator != nav ||
        state.previous.navigator != nav ||
        !(state.route.isCurrent ||
            (state.committedAt != null && state.previous.isCurrent))) {
      return null;
    }
    if (covered
        ? !identical(owner, state.previous)
        : !identical(owner, state.route)) {
      return null;
    }
    // At either endpoint this must behave and hit exactly like the ordinary
    // scene. A delegated covered route with zero cover is no longer covered.
    if (progress <= 0 || progress >= 1) return null;
    return ForumNativeCardMotion.pose(
      progress: progress,
      foreground: !covered,
      rightEdge: state.rightEdge,
      committedAt: state.committedAt,
    );
  }
}

/// A single, coordinated foreground / background trajectory. The SDK still
/// owns edge recognition, cancellation, dirty-form guards, route lifecycles,
/// keyboard focus and pop results. No screenshots, filters or animated layout.
class ForumPageTransitionsBuilder extends CupertinoPageTransitionsBuilder {
  const ForumPageTransitionsBuilder({this.motion = MotionStyle.vivid});
  final MotionStyle motion;

  @override
  Duration get transitionDuration => switch (motion) {
    MotionStyle.off => Duration.zero,
    MotionStyle.quick => const Duration(milliseconds: 190),
    MotionStyle.vivid => SceneMotion.enter,
  };
  @override
  Duration get reverseTransitionDuration => switch (motion) {
    MotionStyle.off => Duration.zero,
    MotionStyle.quick => const Duration(milliseconds: 160),
    MotionStyle.vivid => SceneMotion.exit,
  };

  @override
  DelegatedTransitionBuilder get delegatedTransition => _coveredPage;

  static Widget _coveredPage(
    BuildContext context,
    Animation<double> entering,
    Animation<double> covering,
    bool allowSnapshotting,
    Widget? child,
  ) => _turn(
    context,
    1,
    covering.value,
    child ?? const SizedBox.shrink(),
    sampleReturnPhase: ModalRoute.of(context)?.offstage != true,
    delegatedCover: true,
  );

  static Widget _turn(
    BuildContext context,
    double page,
    double cover,
    Widget child, {
    required bool sampleReturnPhase,
    bool delegatedCover = false,
  }) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final route = ModalRoute.of(context);
    final covering = delegatedCover || cover > 0;
    final appearance = AppearanceScope.maybeOf(context);
    final reading =
        !reduced &&
        appearance?.localExperienceActive == true &&
        appearance?.motion != MotionStyle.off;
    final nativeCard = reduced || !sampleReturnPhase
        ? null
        : _NativeCardSession.forRoute(route, covering, covering ? cover : page);
    final exposed =
        covering &&
        (nativeCard != null ||
            (reading && sampleReturnPhase && cover > 0 && cover < 1));
    return ForumPageTurn(
      page: reduced ? 1 : page,
      cover: reduced ? 0 : cover,
      background: CampusPalette.of(context).background,
      rtl: Directionality.of(context) == TextDirection.rtl,
      sampleReturnPhase: sampleReturnPhase && !reduced,
      nativeCard: nativeCard,
      reading: reading,
      threadEntrance:
          reading &&
          !delegatedCover &&
          route is ForumMaterialPageRoute &&
          route.threadEntrance,
      child: route is ForumMaterialPageRoute
          ? route._wrapSurface(child, exposed)
          : ForumNativeReturnBackdrop(visible: exposed, child: child),
    );
  }

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final retained = route is ForumMaterialPageRoute<T>
        ? route._retain(child)
        : RepaintBoundary(child: ForumCanvas(child: child));
    final modal =
        route.fullscreenDialog ||
        route.settings.name == ComposePortal.routeName;
    // Ordinary pages share one short horizontal handoff. The compose portal
    // and fullscreen forms retain their own vertical geometry and guards.
    final scene = !modal
        ? _turn(
            context,
            animation.value,
            secondaryAnimation.value,
            retained,
            sampleReturnPhase: !route.offstage,
          )
        : _SceneTrack(
            amount: animation,
            reducedValue: 1,
            builder: (context, progress, content) {
              if (route.settings.name == ComposePortal.routeName &&
                  (AppearanceScope.maybeOf(context)?.motion ??
                          MotionStyle.vivid) ==
                      MotionStyle.vivid &&
                  !MediaQuery.disableAnimationsOf(context)) {
                return ComposePortal(progress: progress, child: content);
              }
              return SlideTransition(
                position: progress.drive(
                  Tween(begin: const Offset(0, 1), end: Offset.zero),
                ),
                child: content,
              );
            },
            child: _turn(
              context,
              1,
              secondaryAnimation.value,
              retained,
              sampleReturnPhase: !route.offstage,
            ),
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

/// Keep the SDK's actual iOS transition and native leading-edge recognizer.
/// The missing explicit builder previously left the normal front transition
/// as Cupertino, but omitted this app's route canvas and covered data-only
/// observation, and ignored its own reduced-motion setting.
class ForumIosPageTransitionsBuilder extends CupertinoPageTransitionsBuilder {
  const ForumIosPageTransitionsBuilder({this.motion = MotionStyle.vivid});

  final MotionStyle motion;

  @override
  Duration get transitionDuration => switch (motion) {
    MotionStyle.off => Duration.zero,
    MotionStyle.quick => const Duration(milliseconds: 190),
    MotionStyle.vivid => super.transitionDuration,
  };

  @override
  Duration get reverseTransitionDuration => switch (motion) {
    MotionStyle.off => Duration.zero,
    MotionStyle.quick => const Duration(milliseconds: 160),
    MotionStyle.vivid => super.reverseTransitionDuration,
  };

  bool _reduced(BuildContext context) =>
      motion == MotionStyle.off || MediaQuery.disableAnimationsOf(context);

  // A real SDK secondary animation exposes actual previous-page pixels
  // while it is between endpoints, including the tail after a committed
  // swipe. The root may observe current permission data during that paint,
  // never acquire pointer, focus, semantics or media until cover is zero.
  bool _exposed(ModalRoute<dynamic>? route, double cover, bool reduced) =>
      !reduced && route != null && !route.offstage && cover > 0 && cover < 1;

  @override
  DelegatedTransitionBuilder get delegatedTransition => _delegate;

  Widget? _delegate(
    BuildContext context,
    Animation<double> animation,
    Animation<double> covering,
    bool allowSnapshotting,
    Widget? child,
  ) {
    final reduced = _reduced(context);
    final live = ForumNativeReturnBackdrop(
      visible: _exposed(ModalRoute.of(context), covering.value, reduced),
      child: child ?? const SizedBox.shrink(),
    );
    if (reduced) return live;
    // Cross-route delegated geometry belongs to the same public Cupertino
    // implementation; do not fall back to the omitted-map Android Zoom.
    return super.delegatedTransition?.call(
          context,
          animation,
          covering,
          allowSnapshotting,
          live,
        ) ??
        live;
  }

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final reduced = _reduced(context);
    final live = ForumNativeReturnBackdrop(
      visible: _exposed(
        route,
        route.secondaryAnimation?.value ?? secondaryAnimation.value,
        reduced,
      ),
      child: RepaintBoundary(child: ForumCanvas(child: child)),
    );
    // Retain the SDK's real pointer recognizer and route controller even
    // when reducing the visual transition. No substitute gesture, snapshot,
    // delay or Android predictive card is added on Apple.
    return super.buildTransitions<T>(
      route,
      context,
      reduced ? kAlwaysCompleteAnimation : animation,
      reduced ? kAlwaysDismissedAnimation : secondaryAnimation,
      live,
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
  double? _lastValue;
  int? _frameId;
  double? _pendingValue;
  _NativeCardSession? _nativeCard;

  // Platform events can outnumber display frames. Only notify the route
  // once at the start of each frame, using the most recent finger position.
  Duration? _lastInputFrame;
  double _displayPeriodUs = 0;
  bool _hasNewSample = false;
  double _segmentOrigin = 0;
  int _segmentTicks = 1;
  bool _markedBack = false;

  void _follow(Duration stamp) {
    _frameId = null;
    var value = _pendingValue;
    final newSample = _hasNewSample;
    _hasNewSample = false;
    _pendingValue = null;
    if (!mounted || !_ownsGesture || value == null) return;
    final card = _nativeCard;
    final last = _lastInputFrame;
    if (newSample) _lastInputFrame = stamp;
    if (value == _lastValue) {
      return;
    }
    if (!widget.route.isCurrent || widget.route.navigator == null) {
      handleCancelBackGesture();
      return;
    }
    // One input step may span multiple display ticks. Distribute the
    // distance in route space (after mapping the gesture), anchored to
    // frame timestamps. A missed tick consumes time, never extra callbacks.
    // A long pause is a new movement. Never replay an old queue of samples.
    if (card != null && _displayPeriodUs > 0) {
      if (newSample) {
        final gap = last == null
            ? 1
            : ((stamp - last).inMicroseconds / _displayPeriodUs).round();
        _segmentTicks = gap >= 2 && gap <= 4 ? gap : 1;
        _segmentOrigin = _lastValue!;
      }
      if (_segmentTicks > 1) {
        final elapsed = (stamp - _lastInputFrame!).inMicroseconds;
        final step = 1 + (elapsed / _displayPeriodUs).round();
        if (step < _segmentTicks) {
          _pendingValue = value;
          value =
              _segmentOrigin + (value - _segmentOrigin) * step / _segmentTicks;
          _frameId = SchedulerBinding.instance.scheduleFrameCallback(_follow);
        }
      }
    }
    if (!_markedBack) {
      _markedBack = true;
      MotionFrameAudit.mark(NavigationFrame.back);
    }
    _lastValue = value;
    widget.route.handleUpdateBackGestureProgress(progress: value);
  }

  void _stopFollowing() {
    // Release at the last rendered position. A late update must never
    // fight the SDK's cancel animation or move a subsequent route.
    _lastInputFrame = null;
    _segmentTicks = 1;
    _hasNewSample = false;
    final id = _frameId;
    if (id != null) SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    _frameId = null;
    _pendingValue = null;
  }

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
        MediaQuery.viewInsetsOf(context).bottom > 0) {
      return false;
    }
    final appearance = AppearanceScope.maybeOf(context);
    final card = _nativeCard;
    final regrasp =
        card != null &&
        appearance?.localExperienceActive == true &&
        appearance?.motion != MotionStyle.off &&
        !MediaQuery.disableAnimationsOf(context) &&
        card.canRegrasp(route, event);
    if (!regrasp &&
        !route.popGestureEnabled &&
        !(route is ForumMaterialPageRoute<T> && route.canTakeOverIncoming)) {
      return false;
    }
    // Both system swipe edges travel the route's normal exit axis, preserving
    // navigation history while the OS handles its own directional affordance.
    _ownsGesture = true;
    _startRouteValue = route.animation?.value ?? 1;
    _startSystemProgress = event.progress;
    _markedBack = false;
    _lastValue = _startRouteValue;
    final hz = View.of(context).display.refreshRate;
    _displayPeriodUs = hz.isFinite && hz >= 90 ? 1000000 / hz : 0;
    if (regrasp) {
      // Resume the current pose without adopting any new touch coordinates.
      card.regrasp();
      route.handleStartBackGesture(progress: _startRouteValue);
      return true;
    }
    card?.close();
    _nativeCard = null;
    // The original short path remains for modal/forms, in-flight pushes,
    // photo Hero, video leases, reduced motion and non-local/account routes.
    // Only ordinary, settled, real adjacent routes expose a live underlay.
    if (route is ForumMaterialPageRoute<T> &&
        route.opaque &&
        !route.fullscreenDialog &&
        route.settings.name != ComposePortal.routeName &&
        route.allowIncomingTakeOver &&
        !route.retainMediaRouteTiming &&
        _startRouteValue == 1 &&
        appearance?.localExperienceActive == true &&
        appearance?.motion != MotionStyle.off &&
        !MediaQuery.disableAnimationsOf(context) &&
        route._actualPrevious is MaterialPageRoute<dynamic>) {
      final previous = route._actualPrevious! as MaterialPageRoute<dynamic>;
      if (previous.opaque &&
          previous.maintainState &&
          !previous.fullscreenDialog &&
          previous.animation?.value == 1 &&
          previous.settings.name != ComposePortal.routeName &&
          (previous is! ForumMaterialPageRoute<dynamic> ||
              (previous.allowIncomingTakeOver &&
                  !previous.retainMediaRouteTiming))) {
        _nativeCard = _NativeCardSession(
          route,
          previous,
          route.navigator!,
          event.swipeEdge == SwipeEdge.right,
        );
      }
    }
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
      // Android can report 1.0 while the finger is still down, then reverse
      // it. Keep the route away from dismissed until handleCommitBackGesture.
      final delta = (event.progress - _startSystemProgress).clamp(0.0, 1.0);
      final tail = (delta - .60).clamp(0.0, .4);
      final route = widget.route;
      final short = route is MaterialPageRoute<T> && !route.fullscreenDialog;
      final card = _nativeCard;
      final travel = card != null
          ? ForumNativeCardMotion.preview(delta)
          : short
          ? PageReturnMotion.preview(delta)
          : delta - 1.25 * tail * tail;
      // A reclaimed card travels from the visible pose to its usual hold,
      // not a second full shrink. All untouched gesture paths are unchanged.
      final next = card != null && _startRouteValue < 1
          ? _startRouteValue -
                (_startRouteValue - (1 - ForumNativeCardMotion.previewTravel)) *
                    (travel / ForumNativeCardMotion.previewTravel)
          : _startRouteValue * (1 - travel);
      if ((_pendingValue ?? _lastValue) == next) return;
      _hasNewSample = true;
      _pendingValue = next;
      _frameId ??= SchedulerBinding.instance.scheduleFrameCallback(_follow);
    }
  }

  @override
  void handleCancelBackGesture() {
    if (!_ownsGesture) return;
    _stopFollowing();
    _ownsGesture = false;
    if (mounted && widget.route.navigator != null) {
      if (!widget.route.isCurrent) {
        _nativeCard?.close();
      } else {
        _nativeCard?.cancel();
      }
      widget.route.handleCancelBackGesture();
    } else {
      _nativeCard?.close();
    }
  }

  @override
  void handleCommitBackGesture() {
    if (!_ownsGesture) return;
    _stopFollowing();
    _ownsGesture = false;
    if (!mounted || widget.route.navigator == null) return;
    final route = widget.route;
    // Respect a veto that appeared while the finger was down (e.g. changed
    // draft state or an intervening route). The SDK's ordinary maybePop
    // path invokes guards instead of unconditionally popping protected data.
    if (!route.isCurrent ||
        route.popDisposition != RoutePopDisposition.pop ||
        route.willHandlePopInternally) {
      if (route.isCurrent) {
        _nativeCard?.cancel();
      } else {
        _nativeCard?.close();
      }
      route.handleCancelBackGesture();
      if (route.isCurrent) unawaited(route.navigator!.maybePop());
    } else {
      MotionFrameAudit.markNext(NavigationFrame.release);
      _nativeCard?.commit();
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
    _stopFollowing();
    _nativeCard?.close();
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

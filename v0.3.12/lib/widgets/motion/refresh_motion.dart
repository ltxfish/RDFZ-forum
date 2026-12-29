import 'package:tweaxy/media/media_geometry_scope.dart';
// X-style pull-to-refresh, "new posts" pill, and tap-logo scroll-to-top.
// Drop at: lib/widgets/motion/refresh_motion.dart
//
// XPullToRefresh – a compact indicator in the actual pull area. The
//   original 人 mark's two contours respond to distance and reunite at the
//   armed threshold. The header logo remains a separate fixed anchor.
//   This is our own geometry, not a reproduction of another app's logo.
// NewPostsPill     – blue rounded pill "↑ [avatars] 已发帖" that slides down
//                    under the header when new posts arrive and the user is
//                    scrolled away from the top; tap → scroll to top.
// ScrollToTop      – helper: animate a controller to 0 with X's feel
//                    (jump close first when far, then ease the last screen).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/brand/rdfz_mark.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/pull_motion_scope.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';
import 'package:tweaxy/theme/x_theme.dart'
    show CampusPalette, kXFont, kXFontFallback;

/// Local gesture and visual response timings; not claimed as measured X timings.
class RefreshMotion {
  static const triggerDistance = 80.0; // dp of pull to arm
  static const maxPull = 130.0;
  static const indicatorSize = 44.0;
  static const markWidth = 28.0;
  static const _maxGap = 6.0;
  static const _maxTilt = 13 * math.pi / 180;
  static const spinMs = 900; // legacy spinner period
  static const markResponseMs = 420; // one bounded brand-mark response
  static const settleMs = 250; // indicator retract
  static const pillInMs = 260;
  static const pillOutMs = 180;
  static const scrollTopMs = 450;
}

// ------------------------------------------------------------- Pull refresh
// The actual home can capture a status destination at accepted refresh
// time. The returned handler executes only on a true failure and owns its
// route/channel lifetime. Returning true means no navigator overlay is due.
typedef RefreshFailurePresentation = bool Function();

class XPullToRefresh extends StatefulWidget {
  const XPullToRefresh({
    super.key,
    required this.child,
    required this.onRefresh,
    this.topInset = 0,
    this.useMark = true,
    this.markPainter,
    this.captureFailurePresentation,
  });

  /// A scroll view using AlwaysScrollableScrollPhysics when content is short.
  final Widget child;
  final Future<void> Function() onRefresh;

  /// Fixed header/tab-bar clearance; the cue moves below this anchor.
  final double topInset;

  /// Keep the legacy custom mark/spinner escape hatch for other consumers;
  /// the forum's default uses the actual original two-contour RDFZ mark.
  final bool useMark;
  final void Function(Canvas canvas, Rect rect)? markPainter;

  /// Optional caller-specific status captured synchronously at acceptance.
  /// Other scroll surfaces retain the original receipt and behavior.
  final RefreshFailurePresentation? Function()? captureFailurePresentation;

  @override
  State<XPullToRefresh> createState() => XPullToRefreshState();
}

enum _Mode { idle, drag, armed, refreshing, done, failed }

/// A single reversible rubber-band coordinate. Reversing the same raw drag
/// by the same distance returns precisely to its prior frame.
abstract final class PullResistance {
  static const double resistance = 205;
  static const double maxRaw = 780;
  static double visual(double raw) =>
      RefreshMotion.maxPull *
      (1 - math.exp(-raw.clamp(0.0, maxRaw) / resistance));
  static double raw(double visual) =>
      (-resistance *
              math.log((1 - visual / RefreshMotion.maxPull).clamp(.022, 1.0)))
          .clamp(0.0, maxRaw);
  static double slope(double raw) =>
      RefreshMotion.maxPull / resistance * math.exp(-raw / resistance);
}

/// Keep native clamping and ballistic fling; only reverse at the leading
/// pocket consumes its outstanding raw displacement before normal scrolling.
class PullPocketPhysics extends ClampingScrollPhysics {
  const PullPocketPhysics({super.parent, this.consumeReverse});
  final double Function(double)? consumeReverse;
  @override
  PullPocketPhysics applyTo(ScrollPhysics? ancestor) => PullPocketPhysics(
    parent: buildParent(ancestor),
    consumeReverse: consumeReverse,
  );
  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if (offset < 0 && position.pixels <= position.minScrollExtent + .5) {
      offset = consumeReverse?.call(offset) ?? offset;
    }
    return super.applyPhysicsToUserOffset(position, offset);
  }
}

class XPullToRefreshState extends State<XPullToRefresh>
    with TickerProviderStateMixin {
  late final AnimationController _spin;
  late final AnimationController _settle;
  final _modeSignal = ValueNotifier<_Mode>(_Mode.idle);
  final _cueAnchor = ValueNotifier<double>(0);
  // Capture the real pocket at the result boundary. The result's two strokes
  // use its physical retreat; there is no extra timer or artificial wait.
  final _resultStart = ValueNotifier<double>(0);
  double _scrollOffset = 0;
  final _pointers = <int>{};
  bool _invalidPull = false;
  bool _atTop = true;
  bool _hapticSent = false;
  bool _reduceMotion = false;
  bool _failurePresented = false;
  double _rawPull = 0;
  double _fingerVelocity = 0;
  VelocityTracker? _velocityTracker;
  LocalReceipt? _lastFailureReceipt;
  bool get _finishing => _mode == _Mode.done || _mode == _Mode.failed;
  static const _restingPull = RefreshMotion.triggerDistance * .75;

  _Mode get _mode => _modeSignal.value;
  set _mode(_Mode value) => _modeSignal.value = value;
  double get _pull => _settle.value;

  @visibleForTesting
  double get pullDistance => _pull;
  @visibleForTesting
  bool get armed => _mode == _Mode.armed;
  @visibleForTesting
  bool get refreshing => _mode == _Mode.refreshing;
  @visibleForTesting
  double get rawPullDistance => _rawPull;

  @override
  void initState() {
    super.initState();
    _settle = AnimationController(
      vsync: this,
      upperBound: RefreshMotion.maxPull,
    );
    _spin = AnimationController(
      vsync: this,
      duration: Duration(
        milliseconds: widget.useMark
            ? RefreshMotion.markResponseMs
            : RefreshMotion.spinMs,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _spin.stop();
      if (_mode == _Mode.refreshing) {
        _settle.value = _restingPull;
      } else if (_settle.isAnimating || _finishing) {
        _mode = _Mode.idle;
        _settle.value = 0;
      }
    } else if (_mode == _Mode.refreshing &&
        !_spin.isAnimating &&
        (!widget.useMark || _spin.value == 0)) {
      _animatePending();
    }
  }

  @override
  void dispose() {
    _lastFailureReceipt?.dismiss();
    _spin.dispose();
    _settle.dispose();
    _modeSignal.dispose();
    _cueAnchor.dispose();
    _resultStart.dispose();
    super.dispose();
  }

  void _pointerDown(PointerDownEvent event) {
    if (_pointers.isEmpty) {
      _invalidPull = false;
      _hapticSent = false;
      // An actual completed request can be interrupted by a new pull;
      // in-flight refreshes are still strictly single-request.
      _velocityTracker = VelocityTracker.withKind(event.kind)
        ..addPosition(event.timeStamp, event.position);
      _fingerVelocity = 0;
      if (_mode != _Mode.refreshing) {
        _settle.stop();
        _rawPull = PullResistance.raw(_pull);
        if (_pull > .5) {
          _mode = _Mode.drag;
        } else if (_finishing) {
          // stop() above cancels the spring's completion callback. A new
          // real finger at a nearly settled result must be able to arm
          // immediately, not strand done/failed forever at zero pull.
          _mode = _Mode.idle;
        }
      }
    }
    _pointers.add(event.pointer);
    if (_pointers.length > 1) {
      _invalidPull = true;
      _cancelPull();
    }
  }

  void _pointerMove(PointerMoveEvent event) {
    if (_pointers.length == 1 && _pointers.contains(event.pointer)) {
      _velocityTracker?.addPosition(event.timeStamp, event.position);
    }
  }

  void _pointerUp(PointerUpEvent event) {
    if (!_pointers.remove(event.pointer) || _pointers.isNotEmpty) return;
    _velocityTracker?.addPosition(event.timeStamp, event.position);
    _fingerVelocity =
        (_velocityTracker?.getVelocity().pixelsPerSecond.dy ?? 0) *
        PullResistance.slope(_rawPull);
    _velocityTracker = null;
    if (_invalidPull) {
      _cancelPull();
    } else {
      unawaited(_release());
    }
  }

  void _pointerCancel(PointerCancelEvent event) {
    if (!_pointers.remove(event.pointer)) return;
    _invalidPull = true;
    _fingerVelocity = 0;
    _velocityTracker = null;
    _cancelPull();
  }

  bool _onNotification(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    _scrollOffset = math.max(0, n.metrics.pixels - n.metrics.minScrollExtent);
    _atTop = _scrollOffset <= .5;
    if (_pull > 0) _updateCueAnchor();
    if (_mode == _Mode.refreshing || _finishing) return false;

    if (n is OverscrollNotification &&
        n.dragDetails != null &&
        _atTop &&
        !_invalidPull &&
        n.overscroll < 0) {
      _addPull(-n.overscroll);
    } else if (n is ScrollUpdateNotification &&
        n.dragDetails != null &&
        _pull > 0) {
      final d = n.scrollDelta ?? 0;
      // A reversal can reduce/undo even an armed pull; leaving the list's
      // top must never trigger a refresh on the following release.
      if (d > 0) _addPull(-d, allowArm: _atTop);
    } else if ((n is ScrollEndNotification ||
            (n is UserScrollNotification && n.direction.name == 'idle')) &&
        _pointers.isEmpty) {
      // A ScrollEnd can be dispatched before PointerCancel reaches this
      // Listener. When a real finger is down, only its up event commits.
      if (!_invalidPull) unawaited(_release());
    }
    return false;
  }

  // The list has padding under the fixed header at its natural top. If an
  // accessible refresh starts farther down or a pointer reverses into normal
  // scroll, follow only the padding that remains visible. Never place the
  // mark over an already-scrolled item.
  void _updateCueAnchor() {
    final next = math.max(0.0, widget.topInset - _scrollOffset);
    if (_cueAnchor.value != next) _cueAnchor.value = next;
  }

  @override
  void didUpdateWidget(covariant XPullToRefresh oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.topInset != oldWidget.topInset && _pull > 0) _updateCueAnchor();
  }

  double _consumeReverse(double delta) {
    if (delta >= 0 ||
        _mode == _Mode.refreshing ||
        _finishing ||
        _invalidPull ||
        _pointers.isEmpty ||
        !_atTop ||
        _rawPull <= 0) {
      return delta;
    }
    final used = math.min(-delta, _rawPull);
    _addPull(-used);
    return delta + used;
  }

  void _addPull(double delta, {bool allowArm = true}) {
    if (_invalidPull) return;
    _updateCueAnchor();
    if (_settle.isAnimating) {
      _settle.stop();
      _rawPull = PullResistance.raw(_pull);
    }
    _rawPull = (_rawPull + delta).clamp(0.0, PullResistance.maxRaw);
    final next = PullResistance.visual(_rawPull);
    final nextMode = allowArm && next >= RefreshMotion.triggerDistance
        ? _Mode.armed
        : next > .5
        ? _Mode.drag
        : _Mode.idle;
    if (nextMode == _Mode.armed && !_hapticSent) {
      _hapticSent = true;
      unawaited(HapticFeedback.selectionClick());
    }
    _mode = nextMode;
    if (_settle.value != next) _settle.value = next;
  }

  void _cancelPull() {
    if (_mode == _Mode.refreshing) return;
    _fingerVelocity = 0;
    if (_pull > 0) {
      _mode = _Mode.drag;
      _retract();
    } else {
      _mode = _Mode.idle;
    }
  }

  Future<void> _release({bool accessibility = false}) async {
    if (_mode == _Mode.refreshing || _finishing) return;
    if (_mode != _Mode.armed || (!_atTop && !accessibility)) {
      if (_pull > 0) _retract();
      return;
    }
    _mode = _Mode.refreshing;
    // Dismiss only this refresh's former failure. Never clear a newer
    // report/undo receipt belonging to another operation.
    _lastFailureReceipt?.dismiss();
    _lastFailureReceipt = null;
    final receipt = LocalReceipt.capture(context);
    final presentFailure = widget.captureFailurePresentation?.call();
    _failurePresented = false;
    _spin.value = 0;
    bool succeeded = false;
    _settleTo(_restingPull);
    if (!_reduceMotion) _animatePending();
    try {
      await widget.onRefresh();
      succeeded = true;
    } catch (_) {
      // A real failure never occupies the bottom navigation or IME lane.
      // Capture the route owner before the await; the feed may be rebuilt
      // or replaced while the reviewer is in flight.
      if (mounted) {
        _failurePresented = presentFailure?.call() ?? false;
        if (!_failurePresented) {
          _lastFailureReceipt = receipt;
          receipt?.show('刷新未完成，请重试');
        }
      }
    } finally {
      if (mounted) {
        _spin.stop();
        _resultStart.value = _pull;
        _mode = succeeded ? _Mode.done : _Mode.failed;
        _retract();
      }
    }
  }

  void _animatePending() {
    if (widget.useMark) {
      // A single bounded breath, then a stable mark for a longer request.
      // Earlier completion cancels immediately; never keep a brand logo
      // looping for a minimum duration or continue ticking offscreen.
      _spin.forward();
    } else {
      _spin.repeat();
    }
  }

  void _accessibleRefresh() {
    if (_mode == _Mode.refreshing || _finishing) return;
    _invalidPull = false;
    _updateCueAnchor();
    _settle.value = RefreshMotion.triggerDistance;
    _mode = _Mode.armed;
    unawaited(_release(accessibility: true));
  }

  void _settleTo(double target, {VoidCallback? onComplete}) {
    if (_reduceMotion || (_settle.value - target).abs() < .1) {
      _settle.value = target;
      onComplete?.call();
      return;
    }
    final velocity = _fingerVelocity != 0
        ? _fingerVelocity.clamp(-500.0, 500.0)
        : _settle.velocity;
    _fingerVelocity = 0;
    _settle
        .animateWith(
          ScrollSpringSimulation(
            SceneMotion.release,
            _pull,
            target,
            velocity,
            tolerance: const Tolerance(distance: .15, velocity: .5),
          ),
        )
        .then((_) {
          if (mounted) onComplete?.call();
        });
  }

  void _retract() {
    _settleTo(
      0,
      onComplete: () {
        _rawPull = 0;
        _mode = _Mode.idle;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // Only the mode/semantics boundary rebuilds. Moving the indicator uses
    // RenderTransform and the mark painter listens directly to the clocks.
    // The fixed viewport clips a paint-only displacement of the stable
    // scrolling child. That creates a real pocket above the first item
    // without changing layout, keys, scroll offset or rebuilding feed rows.
    return Listener(
      onPointerDown: _pointerDown,
      onPointerUp: _pointerUp,
      onPointerMove: _pointerMove,
      onPointerCancel: _pointerCancel,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onNotification,
        child: Stack(
          children: [
            Semantics(
              customSemanticsActions: {
                const CustomSemanticsAction(label: '刷新动态'): _accessibleRefresh,
              },
              child: ClipRect(
                child: PullMotionScope(
                  translation: _settle,
                  consumeReverse: _consumeReverse,
                  child: _PullPosition(
                    pull: _settle,
                    child:
                        NotificationListener<OverscrollIndicatorNotification>(
                          // This specific leading edge already has a physical
                          // response. The SDK stretch/glow would apply another
                          // transform on top of the pocket. Keep other edges.
                          onNotification: (notification) {
                            if (notification.depth == 0 &&
                                notification.leading) {
                              notification.disallowIndicator();
                              return true;
                            }
                            return false;
                          },
                          child: MediaGeometryViewport(child: widget.child),
                        ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: _PullPosition(
                    pull: _settle,
                    anchor: _cueAnchor,
                    child: ValueListenableBuilder<_Mode>(
                      valueListenable: _modeSignal,
                      child: RepaintBoundary(
                        child: SizedBox.square(
                          dimension: RefreshMotion.indicatorSize,
                          child: CustomPaint(
                            key: const ValueKey('rdfz-pull-mark'),
                            painter: _RefreshPainter(
                              pull: _settle,
                              phase: _spin,
                              mode: _modeSignal,
                              resultStart: _resultStart,
                              reduced: _reduceMotion,
                              useMark: widget.useMark,
                              markPainter: widget.markPainter,
                              neutral: colors.onSurface,
                              accent: colors.primary,
                              error: CampusPalette.of(context).danger,
                              success: CampusPalette.of(context).success,
                            ),
                          ),
                        ),
                      ),
                      builder: (_, mode, child) {
                        if (mode == _Mode.idle ||
                            (mode == _Mode.failed && _failurePresented)) {
                          return ExcludeSemantics(child: child!);
                        }
                        return Semantics(
                          label: switch (mode) {
                            _Mode.armed => '松手刷新',
                            _Mode.refreshing => '正在刷新',
                            _Mode.done => '刷新完成',
                            _Mode.failed => '刷新未完成',
                            _ => '下拉刷新',
                          },
                          liveRegion:
                              mode == _Mode.armed ||
                              mode == _Mode.refreshing ||
                              mode == _Mode.done ||
                              mode == _Mode.failed,
                          child: child!,
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PullPosition extends SingleChildRenderObjectWidget {
  const _PullPosition({required this.pull, this.anchor, required super.child});
  final ValueListenable<double> pull;

  /// A null anchor is the whole feed. Otherwise center the cue in the pocket.
  final ValueListenable<double>? anchor;
  @override
  _RenderPullPosition createRenderObject(BuildContext context) =>
      _RenderPullPosition(pull, anchor);
  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderPullPosition renderObject,
  ) => renderObject.configure(pull, anchor);
}

/// SDK paint/hit-test/semantics transforms, not a per-frame widget or layout
/// update. Direct finger displacement remains available in reduced motion;
/// settling jumps rather than animates and the decorative shape stays still.
class _RenderPullPosition extends RenderTransform {
  _RenderPullPosition(this._pull, this._anchor)
    : _last = _translation(_pull.value, _anchor?.value),
      super(
        transform: Matrix4.translationValues(
          0,
          _translation(_pull.value, _anchor?.value),
          0,
        ),
      );
  ValueListenable<double> _pull;
  ValueListenable<double>? _anchor;
  double _last;

  static double _translation(double p, double? anchor) =>
      anchor == null ? p : anchor + p * .5 - RefreshMotion.indicatorSize / 2;

  void configure(
    ValueListenable<double> pull,
    ValueListenable<double>? anchor,
  ) {
    if (pull != _pull || anchor != _anchor) {
      if (attached) _unlisten();
      _pull = pull;
      _anchor = anchor;
      if (attached) _listen();
    }
    _update();
  }

  void _update() {
    final next = _translation(_pull.value, _anchor?.value);
    if (next == _last) return;
    _last = next;
    transform = Matrix4.translationValues(0, next, 0);
  }

  void _listen() {
    _pull.addListener(_update);
    _anchor?.addListener(_update);
  }

  void _unlisten() {
    _pull.removeListener(_update);
    _anchor?.removeListener(_update);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listen();
    _update();
  }

  @override
  void detach() {
    _unlisten();
    super.detach();
  }
}

class _RefreshPainter extends CustomPainter {
  _RefreshPainter({
    required this.pull,
    required this.phase,
    required this.mode,
    required this.resultStart,
    required this.reduced,
    required this.useMark,
    required this.markPainter,
    required this.neutral,
    required this.accent,
    required this.error,
    required this.success,
  }) : super(repaint: Listenable.merge([pull, phase, mode, resultStart]));

  final Animation<double> pull, phase;
  final ValueListenable<_Mode> mode;
  final ValueListenable<double> resultStart;
  final bool reduced, useMark;
  final void Function(Canvas, Rect)? markPainter;
  final Color neutral, accent, error, success;

  // The logo itself is unchanged. Split its existing two closed contours
  // once, using original geometry, not a recreation of a third-party mark.
  static final Path _full = RdfzMark.markPathCentered(
    Offset.zero,
    RefreshMotion.markWidth,
  );
  static final List<Path> _contours = _full
      .computeMetrics(forceClosed: true)
      .map((metric) => metric.extractPath(0, metric.length)..close())
      .toList(growable: false);

  // Sample the two existing brand contours once, then interpolate between
  // those closed silhouettes and two rounded result strokes. Align each
  // target's starting vertex/winding by minimum travel, not by fading a
  // second icon over the first. Only the true result changes the shape.
  static const _samples = 48;
  static List<Offset> _sample(Path path) {
    final metric = path.computeMetrics(forceClosed: true).first;
    return [
      for (var i = 0; i < _samples; i++)
        metric.getTangentForOffset(metric.length * i / _samples)!.position,
    ];
  }

  static Path _capsule(Offset from, Offset to, double width) {
    final delta = to - from;
    final local = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            -width / 2,
            -width / 2,
            delta.distance + width / 2,
            width / 2,
          ),
          Radius.circular(width / 2),
        ),
      );
    final transform = Matrix4.translationValues(from.dx, from.dy, 0)
      ..rotateZ(math.atan2(delta.dy, delta.dx));
    return local.transform(transform.storage);
  }

  static List<Offset> _alignTarget(List<Offset> source, Path target) {
    final points = _sample(target);
    var best = double.infinity;
    var chosen = points;
    for (final reverse in [false, true]) {
      final sequence = reverse ? points.reversed.toList() : points;
      for (var shift = 0; shift < _samples; shift++) {
        var cost = 0.0;
        for (var i = 0; i < _samples; i++) {
          cost +=
              (source[i] - sequence[(i + shift) % _samples]).distanceSquared;
        }
        if (cost < best) {
          best = cost;
          chosen = List.generate(
            _samples,
            (i) => sequence[(i + shift) % _samples],
          );
        }
      }
    }
    return chosen;
  }

  static final _sourcePoints = _contours.map(_sample).toList(growable: false);
  // Keep each contour on its own visual side as it folds into the check.
  // Swapping the two centers made a real intermediate successful frame
  // resemble a crossing (failure) mark. The final geometry is unchanged.
  static final _checked = [
    _alignTarget(
      _sourcePoints[0],
      _capsule(const Offset(-9.5, -1), const Offset(-3, 5.5), 2.5),
    ),
    _alignTarget(
      _sourcePoints[1],
      _capsule(const Offset(-3, 5.5), const Offset(10, -7.5), 2.5),
    ),
  ];
  static final _crossed = [
    _alignTarget(
      _sourcePoints[0],
      _capsule(const Offset(-7.5, 7.5), const Offset(7.5, -7.5), 2.5),
    ),
    _alignTarget(
      _sourcePoints[1],
      _capsule(const Offset(-7.5, -7.5), const Offset(7.5, 7.5), 2.5),
    ),
  ];

  /// Actual result progress derived from the exact exposed space. No result
  /// is visible while the underlying request is pending, and a short
  /// completion need not wait for a minimum animation duration.
  double get resultMorphProgress {
    if (mode.value != _Mode.done && mode.value != _Mode.failed) return 0;
    final start = resultStart.value;
    if (start <= 0) return 1;
    final travel = math.max(8.0, start * .30);
    final fraction = ((start - pull.value) / travel).clamp(0.0, 1.0);
    return Curves.easeOutCubic.transform(fraction);
  }

  // A real result immediately has the true semantic hue. Geometry is
  // still the same brand contour at the ACK; purple wasn't a real state.
  // On a failed retreat only, avoid the temporary error receipt's lower
  // edge: after the whole cross was readable, dissolve it into the last
  // actual pocket. The real error explanation is never delayed.
  Color get resultInk {
    if (mode.value == _Mode.failed) {
      final alpha = ((pull.value - 16) / 14).clamp(0.0, 1.0);
      return error.withValues(alpha: alpha);
    }
    return success;
  }

  void _morphResult(
    Canvas canvas,
    Paint paint,
    double fraction,
    double gap,
    double tilt,
    bool failed,
  ) {
    final target = failed ? _crossed : _checked;
    for (var i = 0; i < 2; i++) {
      final sign = i == 0 ? -1.0 : 1.0;
      final bounds = _contours[i].getBounds();
      final foot = Offset(
        i == 0
            ? bounds.left + bounds.width * .17
            : bounds.right - bounds.width * .17,
        bounds.bottom,
      );
      final radians = sign * tilt;
      final cos = math.cos(radians), sin = math.sin(radians);
      final path = Path();
      for (var j = 0; j < _samples; j++) {
        final offset = _sourcePoints[i][j] - foot;
        final transformed =
            foot +
            Offset(
              offset.dx * cos - offset.dy * sin + sign * gap,
              offset.dx * sin + offset.dy * cos,
            );
        final point = Offset.lerp(transformed, target[i][j], fraction)!;
        if (j == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      canvas.drawPath(path..close(), paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final m = mode.value;
    final distance = pull.value;
    if (m == _Mode.idle || distance <= .5) return;
    final pending = m == _Mode.refreshing;
    final finishing = m == _Mode.done || m == _Mode.failed;
    final p = (distance / RefreshMotion.triggerDistance).clamp(0.0, 1.0);
    final shaped = pending || finishing ? 1.0 : p;
    final morph = reduced || markPainter != null || !useMark
        ? 0.0
        : resultMorphProgress;
    final c = size.center(Offset.zero);
    final pulse = reduced
        ? 0.0
        : math.pow(math.sin(math.pi * phase.value), 2).toDouble();
    // Tiny breathing motion only while an actual refresh is pending; a quick
    // completion is never held to make the decorative animation visible.
    final amplitude = pending
        ? pulse
        : finishing
        ? pulse * (1 - morph)
        : 0.0;
    final brandInk = Color.lerp(neutral.withValues(alpha: .8), accent, shaped)!;
    final paint = Paint()
      ..isAntiAlias = true
      ..color = finishing ? resultInk : brandInk;
    if (paint.color.a <= .001) return;
    // Even a 1dp pull must not paint across the header or the first item.
    // Scale only to fit a small actual pocket and clip its exact vertical
    // bounds, rather than drawing a badge on top of readable content.
    final fit = (distance / (RefreshMotion.indicatorSize - 22 * morph)).clamp(
      0.0,
      1.0,
    );
    canvas.save();
    canvas.clipRect(
      Rect.fromCenter(center: c, width: size.width, height: distance),
    );
    canvas.translate(c.dx, c.dy);
    canvas.scale(fit);
    if (!useMark) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: 10),
        -math.pi / 2 + (pending && !reduced ? phase.value * math.pi * 2 : 0),
        math.pi * 2 * (pending ? .68 : .15 + .75 * shaped),
        false,
        paint,
      );
      canvas.restore();
      return;
    }
    final scale = reduced ? 1.0 : .78 + .22 * shaped + amplitude * .055;
    canvas.scale(scale);
    if (markPainter != null) {
      markPainter!(
        canvas,
        Rect.fromCircle(
          center: Offset.zero,
          radius: RefreshMotion.markWidth / 2,
        ),
      );
    } else {
      // "Imprint": the two exact original contours are hinged around
      // their lower feet. At a small/middle pull the upper tips open into
      // two restrained diagonal brackets, with a fine round-ended outline.
      // At the threshold the original filled mark is reassembled exactly.
      // The single raw resistance coordinate drives both directions; there
      // is no timed "finish" while the finger is still moving.
      final arc = reduced ? 0.0 : math.sin(math.pi * shaped).abs();
      final gap = arc * RefreshMotion._maxGap * .46 + amplitude * 1.05;
      final tilt = arc * (RefreshMotion._maxTilt * 1.28) + amplitude * .018;
      final outlineAlpha = reduced ? 0.0 : arc * .82;
      if (morph > 0 && _contours.length == 2) {
        _morphResult(canvas, paint, morph, gap, tilt, m == _Mode.failed);
      } else if ((gap < .01 && tilt < .001 && outlineAlpha < .001) ||
          _contours.length != 2) {
        canvas.drawPath(_full, paint);
      } else {
        final contourInk = Paint()
          ..isAntiAlias = true
          ..color = paint.color.withValues(
            alpha: paint.color.a * (1 - arc * .56),
          );
        final contourEdge = Paint()
          ..isAntiAlias = true
          ..color = paint.color.withValues(alpha: paint.color.a * outlineAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = CampusShape.outlineStroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        for (var i = 0; i < 2; i++) {
          final sign = i == 0 ? -1.0 : 1.0;
          final path = _contours[i];
          final bounds = path.getBounds();
          final foot = Offset(
            i == 0
                ? bounds.left + bounds.width * .17
                : bounds.right - bounds.width * .17,
            bounds.bottom,
          );
          canvas.save();
          canvas.translate(foot.dx + sign * gap, foot.dy);
          canvas.rotate(sign * tilt);
          canvas.translate(-foot.dx, -foot.dy);
          canvas.drawPath(path, contourInk);
          if (outlineAlpha > .001) canvas.drawPath(path, contourEdge);
          canvas.restore();
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RefreshPainter old) =>
      pull != old.pull ||
      phase != old.phase ||
      mode != old.mode ||
      resultStart != old.resultStart ||
      reduced != old.reduced ||
      useMark != old.useMark ||
      markPainter != old.markPainter ||
      neutral != old.neutral ||
      accent != old.accent ||
      error != old.error ||
      success != old.success;
}

// ------------------------------------------------------------- New posts pill
class NewPostsPill extends StatefulWidget {
  const NewPostsPill({
    super.key,
    required this.visible,
    required this.onTap,
    this.avatars = const [],
    this.label = '有新动态',
    this.top = 0,
    this.headerProgress,
  });

  final bool visible;
  final VoidCallback onTap;
  final List<Widget> avatars;
  final String label;
  final double top;
  final ValueListenable<double>? headerProgress;

  @override
  State<NewPostsPill> createState() => _NewPostsPillState();
}

class _NewPostsPillState extends State<NewPostsPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _presence;
  bool _reduced = false, _quick = false;

  @override
  void initState() {
    super.initState();
    _presence = AnimationController.unbounded(
      vsync: this,
      value: widget.visible ? 1.0 : 0.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    _quick = AppearanceScope.maybeOf(context)?.motion == MotionStyle.quick;
    if (_reduced != reduced) {
      _reduced = reduced;
      if (_reduced) {
        _presence.stop();
        _presence.value = widget.visible ? 1 : 0;
      }
    }
  }

  @override
  void didUpdateWidget(NewPostsPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible == widget.visible) return;
    final target = widget.visible ? 1.0 : 0.0;
    if (_reduced) {
      _presence.stop();
      _presence.value = target;
    } else {
      // Paired slide/opacity/scale share exactly the same live physical
      // coordinate. Interrupting return-to-top reverses from current position
      // and velocity. The separate actual 48dp input region does not shrink.
      _presence.animateWith(
        SpringSimulation(
          !widget.visible
              // Leave the reading surface promptly while scrolling has
              // already begun. Enter and exit still retarget the live state.
              ? const SpringDescription(mass: 1, stiffness: 1500, damping: 78)
              : _quick
              ? const SpringDescription(mass: 1, stiffness: 720, damping: 54)
              : const SpringDescription(mass: 1, stiffness: 550, damping: 47),
          _presence.value,
          target,
          _presence.velocity.clamp(-10.0, 10.0),
          tolerance: const Tolerance(distance: .002, velocity: .03),
          snapToEnd: true,
        ),
      );
    }
  }

  @override
  void dispose() {
    _presence.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context).top;
    final palette = CampusPalette.of(context);
    final outline = ContinuousRectangleBorder(
      borderRadius: CampusShape.radius(CampusShape.receiptRadius),
      side: BorderSide(
        color: CampusShape.separator(palette),
        width: CampusShape.outlineStroke,
      ),
    );
    final paper = Center(
      child: Material(
        color: CampusShape.layer(palette),
        shape: outline,
        elevation: 0,
        child: InkWell(
          customBorder: outline,
          onTap: widget.visible ? widget.onTap : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: 18,
                    child: CustomPaint(
                      painter: _FeedImprintArrow(palette.blue),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 2,
                      style: TextStyle(
                        fontFamily: kXFont,
                        fontFamilyFallback: kXFontFallback,
                        color: palette.primaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final content = IgnorePointer(
      ignoring: !widget.visible,
      child: ExcludeSemantics(
        excluding: !widget.visible,
        child: AnimatedBuilder(
          animation: _presence,
          child: paper,
          builder: (_, child) {
            final p = _presence.value.clamp(0.0, 1.0);
            return Opacity(
              opacity: p,
              child: Transform.translate(
                offset: Offset(0, -18 * (1 - p)),
                child: Transform.scale(
                  scale: .97 + .03 * p,
                  // The shape may settle but its real contact remains full.
                  transformHitTests: false,
                  alignment: Alignment.topCenter,
                  child: child,
                ),
              ),
            );
          },
        ),
      ),
    );
    final progress = widget.headerProgress;
    return Positioned(
      top: widget.top + 8,
      left: 0,
      right: 0,
      child: progress == null
          ? content
          : ValueListenableBuilder<double>(
              valueListenable: progress,
              child: content,
              builder: (_, p, child) => Transform.translate(
                offset: Offset(
                  0,
                  -math.max(0, widget.top - safe) * p.clamp(0.0, 1.0),
                ),
                child: child,
              ),
            ),
    );
  }
}

/// The upper arms use the 人 mark's 117:162 slope with a rounded end;
/// it still reads as an arrow, not another decorative stock badge.
class _FeedImprintArrow extends CustomPainter {
  const _FeedImprintArrow(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = CampusShape.iconStroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final cx = size.width * .5;
    final top = size.height * .21;
    final wing = size.height * .43;
    final angle = CampusShape.inkAngleDegrees * math.pi / 180;
    final run = wing * math.cos(angle) / math.sin(angle);
    final shape = Path()
      ..moveTo(cx - run, top + wing)
      ..lineTo(cx, top)
      ..lineTo(cx + run, top + wing)
      ..moveTo(cx, top)
      ..lineTo(cx, size.height * .86);
    canvas.drawPath(shape, p);
  }

  @override
  bool shouldRepaint(covariant _FeedImprintArrow old) => color != old.color;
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

  bool get visible => _pending && scroll.hasClients && scroll.offset > 200;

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
  /// Return continuously from the actual reader position. A ScrollPosition's
  /// driven activity yields to a native pointer drag (including cancellation).
  static Future<void> animate(
    ScrollController c, {
    bool reduced = false,
    bool immediateDrive = false,
  }) async {
    if (!c.hasClients || c.positions.length != 1) return;
    final position = c.position;
    final target = position.minScrollExtent;
    final distance = (position.pixels - target).abs();
    if (distance < .5) return;
    if (reduced) {
      c.jumpTo(target);
      return;
    }
    final screens = distance / math.max(1, position.viewportDimension);
    final duration = (230 + 175 * math.log(1 + screens)).round().clamp(
      260,
      850,
    );
    await position.animateTo(
      target,
      duration: Duration(milliseconds: duration),
      // A tapped new-post notice responds in the first visible frame.
      // Preserve the duration/interruptible native activity; the original
      // leading edge still uses the legacy curve for other callers.
      curve: immediateDrive
          ? const Cubic(.24, .18, .42, 1)
          : Curves.easeInOutCubic,
    );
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

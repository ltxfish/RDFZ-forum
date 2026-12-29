import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Animate explicitly opened/folded reading content from the last displayed
/// height. A framework AnimatedSize follows suddenly unstable children
/// directly; repeated user commands would then jump to the target height.
/// This wrapper measures the one live child, retaining its current physical
/// height/velocity across explicit reversals. Passive changes in constraints,
/// typography or text snap to their real new geometry, not an invented
/// animation between unrelated content. There is no second content tree.
class RetargetableRevealSize extends SingleChildRenderObjectWidget {
  const RetargetableRevealSize({
    super.key,
    required this.expanded,
    required this.reduced,
    required this.vsync,
    super.child,
  });

  final bool expanded, reduced;
  final TickerProvider vsync;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderRevealSize(expanded: expanded, reduced: reduced, vsync: vsync);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderRevealSize renderObject,
  ) {
    renderObject
      ..vsync = vsync
      ..expanded = expanded
      ..reduced = reduced;
  }
}

class _RenderRevealSize extends RenderProxyBox {
  _RenderRevealSize({
    required bool expanded,
    required bool reduced,
    required TickerProvider vsync,
  }) : _expanded = expanded,
       _reduced = reduced,
       _vsync = vsync;

  bool _expanded, _reduced;
  TickerProvider _vsync;
  AnimationController? _clock;
  bool _explicit = false, _inLayout = false, _resnap = true, _clip = false;
  Size? _target;
  BoxConstraints? _lastConstraints;
  double _lower = 0, _upper = 0;
  final LayerHandle<ClipRectLayer> _clipLayer = LayerHandle<ClipRectLayer>();

  set vsync(TickerProvider value) {
    if (identical(value, _vsync)) return;
    _vsync = value;
    _clock?.resync(value);
  }

  set expanded(bool value) {
    if (_expanded == value) return;
    _expanded = value;
    _explicit = true;
    markNeedsLayout();
  }

  set reduced(bool value) {
    if (_reduced == value) return;
    _reduced = value;
    if (value) _resnap = true;
    markNeedsLayout();
  }

  void _tick() {
    // animateWith publishes its exact starting value synchronously, during
    // this same layout. The measured dimensions below already consume it.
    if (!_inLayout && attached) markNeedsLayout();
  }

  void _snap(Size target) {
    _clock?.stop();
    _clock?.value = target.height;
    _lower = _upper = target.height;
  }

  void _retarget(Size previous, Size next) {
    final from = hasSize ? size.height : previous.height;
    final oldClock = _clock;
    final velocity =
        oldClock?.isAnimating == true && (oldClock!.value - from).abs() < .001
        ? oldClock.velocity
        : 0.0;
    _lower = math.min(from, math.min(previous.height, next.height));
    _upper = math.max(from, math.max(previous.height, next.height));
    if (_clock == null) {
      _clock = AnimationController.unbounded(vsync: _vsync);
      _clock!.addListener(_tick);
    }
    final clock = _clock!;
    // Moderately progressive first step (~10% at 60Hz from rest rather
    // than the previous ~22%). A real new line appears promptly, while
    // subsequent rows no longer lurch. Retarget the same height and its
    // actual velocity rather than restarting an easing curve at each tap.
    final speed = velocity.isFinite ? velocity : 0.0;
    final remaining = next.height - from;
    final opposing = speed * remaining < 0;
    // If a new explicit intent reverses a rapidly moving boundary, retain
    // its actual velocity at time zero but dissipate opposing momentum
    // sooner. Otherwise the very next visible frame can still enlarge
    // an already folded paragraph by a conspicuous amount. The critical
    // spring stays continuous and the coefficient grows only with actual
    // speed relative to remaining distance; no delay or staged command.
    final opposition = opposing
        ? (speed.abs() / math.max(1.0, remaining.abs()) / 40).clamp(0.0, 1.0)
        : 0.0;
    // When the fully presented paragraph is actually folded, the live
    // text switches to its short state at once. A long exit tail would
    // leave that now-empty reading space open. Only a fold from rest gets
    // a slightly stronger return; opening and genuinely interrupted
    // movements retain their existing adaptive response/velocity.
    final foldingFromRest = next.height < from && oldClock?.isAnimating != true;
    final omega = (foldingFromRest ? 42.0 : 32.0) + 56.0 * opposition;
    clock.animateWith(
      SpringSimulation(
        SpringDescription(
          mass: 1,
          stiffness: omega * omega,
          damping: 2 * omega,
        ),
        from,
        next.height,
        speed,
        tolerance: const Tolerance(distance: .36, velocity: 15),
        snapToEnd: true,
      ),
    );
  }

  @override
  void performLayout() {
    _inLayout = true;
    try {
      final currentChild = child;
      if (currentChild == null) {
        _clock?.stop();
        _target = null;
        _lastConstraints = null;
        size = constraints.smallest;
        _clip = false;
        return;
      }
      currentChild.layout(constraints, parentUsesSize: true);
      final next = constraints.constrain(currentChild.size);
      final previous = _target;
      final changed = previous != next;
      final constraintsChanged = _lastConstraints != constraints;
      if (previous == null ||
          _resnap ||
          _reduced ||
          constraintsChanged ||
          (changed && !_explicit)) {
        _snap(next);
      } else if (changed && _explicit) {
        _retarget(previous, next);
      }
      _resnap = false;
      _explicit = false;
      _lastConstraints = constraints;
      _target = next;
      final active = _clock?.isAnimating == true;
      final height = active
          ? _clock!.value.clamp(_lower, _upper).toDouble()
          : next.height;
      size = constraints.constrain(Size(next.width, height));
      _clip =
          currentChild.size.height > size.height + .001 ||
          currentChild.size.width > size.width + .001;
    } finally {
      _inLayout = false;
    }
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final currentChild = child;
    if (currentChild == null) return constraints.smallest;
    final natural = constraints.constrain(
      currentChild.getDryLayout(constraints),
    );
    if (!_reduced &&
        !_resnap &&
        _target == natural &&
        _lastConstraints == constraints &&
        _clock?.isAnimating == true) {
      return constraints.constrain(
        Size(natural.width, _clock!.value.clamp(_lower, _upper).toDouble()),
      );
    }
    return natural;
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) =>
      _clip ? Offset.zero & size : null;

  @override
  Rect? describeSemanticsClip(RenderObject? child) =>
      _clip ? Offset.zero & size : null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_clip) {
      _clipLayer.layer = context.pushClipRect(
        needsCompositing,
        offset,
        Offset.zero & size,
        super.paint,
        clipBehavior: Clip.hardEdge,
        oldLayer: _clipLayer.layer,
      );
    } else {
      _clipLayer.layer = null;
      super.paint(context, offset);
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (_resnap && hasSize) markNeedsLayout();
  }

  @override
  void detach() {
    _clock?.stop();
    _resnap = true;
    super.detach();
  }

  @override
  void dispose() {
    _clipLayer.layer = null;
    _clock?.removeListener(_tick);
    _clock?.dispose();
    super.dispose();
  }
}

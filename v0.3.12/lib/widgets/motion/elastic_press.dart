import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';

import 'scene_motion.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';

/// Paint-only, interruptible contact feedback. Tap recognition, focus,
/// keyboard actions and semantics still belong to the owner. No ticker is
/// allocated for untouched controls, and active frames never rebuild widgets.
class ElasticPress extends StatefulWidget {
  const ElasticPress({
    super.key,
    required this.child,
    required this.tint,
    this.enabled = true,
    this.focused = false,
    this.pressed = false,
    this.radius = 8,
    this.scale = .96,
    this.feedbackSize,
    this.feedbackInsets = EdgeInsets.zero,
    this.feedbackAlignment = Alignment.center,
    this.paintInkOverChild = false,
    this.wholeStateLayer = false,
  });

  final Widget child;
  final Color tint;
  final bool enabled, focused, pressed;
  final double radius, scale;

  /// Paint geometry is independent from the owner's full-size hit target.
  final Size? feedbackSize;
  final EdgeInsets feedbackInsets;
  final Alignment feedbackAlignment;

  /// For a solid control whose own fill would otherwise hide the ink.
  final bool paintInkOverChild;

  /// A broad textual row can acknowledge contact with its bounded shape,
  /// rather than a large clipped moving circle disconnected from its label.
  /// Uses the same existing contact amount; compact controls keep the ink.
  final bool wholeStateLayer;

  @override
  State<ElasticPress> createState() => _ElasticPressState();
}

class _ElasticPressState extends State<ElasticPress>
    with SingleTickerProviderStateMixin {
  AnimationController? _contact;
  late final ValueNotifier<double> _amount = ValueNotifier(
    widget.pressed ? 1.0 : 0.0,
  );
  int? _pointer;
  Offset? _origin;
  bool _reduced = false, _vivid = false;
  bool get _held => _pointer != null || widget.pressed;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final mode = AppearanceScope.maybeOf(context)?.motion;
    _vivid = mode == MotionStyle.vivid;
    final reduce =
        MediaQuery.disableAnimationsOf(context) || mode == MotionStyle.off;
    if (_reduced == reduce) return;
    _reduced = reduce;
    _contact?.stop();
    final level = _held ? 1.0 : 0.0;
    if (_contact != null) _contact!.value = level;
    _amount.value = level;
  }

  @override
  void didUpdateWidget(ElasticPress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pointer == null && oldWidget.pressed != widget.pressed) _drive();
  }

  AnimationController _makeContact() {
    final c = AnimationController.unbounded(vsync: this, value: _amount.value);
    c.addListener(() => _amount.value = c.value);
    return c;
  }

  void _drive({bool tap = false}) {
    if (_reduced) {
      _amount.value = _held ? 1 : 0;
      return;
    }
    // A fresh contact gets a small same-frame tactile compression. During
    // a return/re-press never force the spring value to this floor: keep its
    // exact current position and velocity even when the finger changes mind.
    final c = _contact ??= _makeContact();
    if (_held) {
      final fresh = !c.isAnimating && c.value.abs() < .003;
      if (fresh) c.value = .20;
      c.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 610, damping: 42),
          c.value,
          1,
          c.velocity.clamp(-12.0, 12.0),
          tolerance: const Tolerance(distance: .003, velocity: .03),
          snapToEnd: true,
        ),
      );
    } else {
      c.animateWith(
        SpringSimulation(
          _vivid
              ? const SpringDescription(mass: 1, stiffness: 510, damping: 29)
              : SceneMotion.release,
          c.value,
          0,
          // A tap can arrive and leave before the first vsync. Preserve a
          // short impulse for these taps, but never for a cancelled scroll.
          tap && _vivid && c.value < .46
              ? math.max(10.5, c.velocity.clamp(-12.0, 12.0))
              : c.velocity.clamp(-12.0, 12.0),
          snapToEnd: true,
        ),
      );
    }
  }

  // Raw pointer feedback is independent of the parent's gesture recognizer.
  // A scroll/cancel releases paint only and cannot activate the control.
  void _handlePointer(PointerEvent event) {
    // A held row/command can be removed before its original hit-test
    // sequence delivers up or cancel. There is no live state left to drive.
    if (!mounted) return;
    if (event is PointerDownEvent) {
      if (!widget.enabled ||
          _pointer != null ||
          (event.buttons & kPrimaryButton) == 0)
        return;
      final wasHeld = _held;
      _pointer = event.pointer;
      _origin = event.position;
      if (!wasHeld) _drive();
    } else if (_pointer == event.pointer &&
        (event is PointerUpEvent ||
            event is PointerCancelEvent ||
            (event is PointerMoveEvent &&
                _origin != null &&
                (event.position - _origin!).distance > kTouchSlop))) {
      _pointer = null;
      _origin = null;
      if (!_held) _drive(tap: event is PointerUpEvent);
    }
  }

  @override
  void dispose() {
    _contact?.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ElasticSurface(
    amount: _amount,
    onPointer: _handlePointer,
    tint: widget.tint,
    radius: widget.radius,
    scale: _reduced ? 1 : widget.scale,
    focused: widget.focused,
    feedbackSize: widget.feedbackSize,
    feedbackInsets: widget.feedbackInsets,
    feedbackAlignment: widget.feedbackAlignment,
    paintInkOverChild: widget.paintInkOverChild,
    wholeStateLayer: widget.wholeStateLayer,
    child: widget.child,
  );
}

class _ElasticSurface extends SingleChildRenderObjectWidget {
  const _ElasticSurface({
    required this.amount,
    required this.onPointer,
    required this.tint,
    required this.radius,
    required this.scale,
    required this.focused,
    required this.feedbackSize,
    required this.feedbackInsets,
    required this.feedbackAlignment,
    required this.paintInkOverChild,
    required this.wholeStateLayer,
    required super.child,
  });
  final ValueListenable<double> amount;
  final ValueChanged<PointerEvent> onPointer;
  final Color tint;
  final double radius, scale;
  final bool focused;
  final Size? feedbackSize;
  final EdgeInsets feedbackInsets;
  final Alignment feedbackAlignment;
  final bool paintInkOverChild, wholeStateLayer;

  @override
  RenderElasticPress createRenderObject(BuildContext context) =>
      RenderElasticPress(
        amount,
        onPointer,
        tint,
        radius,
        scale,
        focused,
        feedbackSize,
        feedbackInsets,
        feedbackAlignment,
        paintInkOverChild,
        wholeStateLayer,
      );

  @override
  void updateRenderObject(BuildContext context, RenderElasticPress render) {
    render.update(
      amount,
      onPointer,
      tint,
      radius,
      scale,
      focused,
      feedbackSize,
      feedbackInsets,
      feedbackAlignment,
      paintInkOverChild,
      wholeStateLayer,
    );
  }
}

/// One render box handles hit testing and paints only the active contact.
/// Inactive controls have no drawing/compositing cost beyond their child.
/// Scale is paint-only: neither the 48dp target nor spoken accessibility
/// bounds shrink while a finger is in contact.
class RenderElasticPress extends RenderProxyBoxWithHitTestBehavior {
  RenderElasticPress(
    this._amount,
    this._onPointer,
    this._tint,
    this._radius,
    this._scale,
    this._focused,
    this._feedbackSize,
    this._feedbackInsets,
    this._feedbackAlignment,
    this._paintInkOverChild,
    this._wholeStateLayer,
  ) : super(behavior: HitTestBehavior.opaque);

  ValueListenable<double> _amount;
  ValueChanged<PointerEvent> _onPointer;
  Color _tint;
  double _radius, _scale;
  bool _focused;
  Size? _feedbackSize;
  EdgeInsets _feedbackInsets;
  Alignment _feedbackAlignment;
  bool _paintInkOverChild, _wholeStateLayer;

  /// Exact painted footprint; does not change size, hit testing or semantics.
  Rect get feedbackRect {
    final l = _feedbackInsets.left.clamp(0.0, size.width);
    final t = _feedbackInsets.top.clamp(0.0, size.height);
    final r = (size.width - _feedbackInsets.right).clamp(l, size.width);
    final b = (size.height - _feedbackInsets.bottom).clamp(t, size.height);
    final available = Rect.fromLTRB(l, t, r, b);
    final requested = _feedbackSize;
    if (requested == null) return available;
    return _feedbackAlignment.inscribe(
      Size(
        requested.width.clamp(0.0, available.width),
        requested.height.clamp(0.0, available.height),
      ),
      available,
    );
  }

  // Local to this render box, captured from the real primary press. Keep
  // the same origin through a cancel/re-press while the spring is moving.
  Offset? _inkAnchor;

  // Read-only paint state also lets regression tests inspect the actual
  // rendering primitive without depending on obsolete widget structure.
  Color get contactColor {
    final p = _amount.value.clamp(0.0, 1.0);
    return p <= 0
        ? Colors.transparent
        : p >= 1
        ? _tint
        : _tint.withValues(alpha: _tint.a * p);
  }

  double get contactScale => 1 - (1 - _scale) * _amount.value.clamp(-.12, 1.0);
  bool get hasFocusOutline => _focused;

  void update(
    ValueListenable<double> amount,
    ValueChanged<PointerEvent> pointer,
    Color tint,
    double radius,
    double scale,
    bool focused,
    Size? feedbackSize,
    EdgeInsets feedbackInsets,
    Alignment feedbackAlignment,
    bool paintInkOverChild,
    bool wholeStateLayer,
  ) {
    _onPointer = pointer;
    var changed = false;
    if (_amount != amount) {
      if (attached) _amount.removeListener(_onAmountChanged);
      _amount = amount;
      if (attached) _amount.addListener(_onAmountChanged);
      changed = true;
    }
    if (_tint != tint ||
        _radius != radius ||
        _scale != scale ||
        _focused != focused ||
        _feedbackSize != feedbackSize ||
        _feedbackInsets != feedbackInsets ||
        _feedbackAlignment != feedbackAlignment ||
        _paintInkOverChild != paintInkOverChild ||
        _wholeStateLayer != wholeStateLayer) {
      _tint = tint;
      _radius = radius;
      _scale = scale;
      _focused = focused;
      _feedbackSize = feedbackSize;
      _feedbackInsets = feedbackInsets;
      _feedbackAlignment = feedbackAlignment;
      _paintInkOverChild = paintInkOverChild;
      _wholeStateLayer = wholeStateLayer;
      changed = true;
    }
    if (changed) markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _amount.addListener(_onAmountChanged);
  }

  @override
  void detach() {
    _amount.removeListener(_onAmountChanged);
    super.detach();
  }

  void _onAmountChanged() {
    if (_amount.value <= 0) _inkAnchor = null;
    markNeedsPaint();
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (!attached) return;
    if (event is PointerDownEvent &&
        (event.buttons & kPrimaryButton) != 0 &&
        _amount.value.abs() < .003) {
      // Record the real pointer; clamp only paint coordinates to the
      // rendered silhouette rather than synthesising a new press target.
      _inkAnchor = event.localPosition;
    }
    _onPointer(event);
  }

  void _paintInk(Canvas canvas, RRect rounded, Offset offset, Color color) {
    final p = _amount.value.clamp(0.0, 1.0);
    if (_wholeStateLayer || p >= 1 || size.isEmpty) {
      canvas.drawRRect(rounded, Paint()..color = color);
      return;
    }
    final visual = rounded.outerRect.shift(-offset);
    final rawAnchor = _inkAnchor ?? visual.center;
    final anchor = Offset(
      rawAnchor.dx.clamp(visual.left, visual.right),
      rawAnchor.dy.clamp(visual.top, visual.bottom),
    );
    // The existing one spring drives opacity, coverage and compression.
    // A touch at one edge expands toward its farthest corner; keyboard
    // focus/activation falls back to the center. Retargets keep both the
    // spring position and origin, so the feedback never leaps across a cell.
    final dx = math.max(anchor.dx - visual.left, visual.right - anchor.dx);
    final dy = math.max(anchor.dy - visual.top, visual.bottom - anchor.dy);
    final farthest = math.sqrt(dx * dx + dy * dy);
    final radius = farthest * math.sqrt(p);
    canvas.save();
    // Plain clip + circle, no saveLayer and no extra retained opacity layer.
    canvas.clipRRect(rounded);
    canvas.drawCircle(offset + anchor, radius, Paint()..color = color);
    canvas.restore();
  }

  RRect _visualRRect(Offset offset) {
    final visual = feedbackRect;
    return RRect.fromRectAndRadius(
      visual.shift(offset),
      Radius.circular(_radius.clamp(0.0, visual.shortestSide / 2)),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final color = contactColor;
    if (color.a > 0 && !_paintInkOverChild) {
      final bounds = _visualRRect(offset);
      if (!bounds.isEmpty) _paintInk(context.canvas, bounds, offset, color);
    }
    final scale = contactScale;
    if (scale == 1 || child == null) {
      layer = null;
      super.paint(context, offset);
    } else {
      final center = size.center(Offset.zero);
      final transform = Matrix4.diagonal3Values(scale, scale, 1)
        ..setEntry(0, 3, center.dx * (1 - scale))
        ..setEntry(1, 3, center.dy * (1 - scale));
      layer = context.pushTransform(
        needsCompositing,
        offset,
        transform,
        super.paint,
        oldLayer: layer as TransformLayer?,
      );
    }
    // Only opt-in solid controls draw their very light press ink above
    // their own fill. The keyboard focus contour is always visible.
    if (_focused || (color.a > 0 && _paintInkOverChild)) {
      final bounds = _visualRRect(offset);
      if (bounds.isEmpty) return;
      if (color.a > 0 && _paintInkOverChild) {
        _paintInk(context.canvas, bounds, offset, color);
      }
      if (_focused)
        context.canvas.drawRRect(
          bounds.deflate(.6),
          Paint()
            ..color = const Color(0xFF99ACBE)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
    }
  }
}

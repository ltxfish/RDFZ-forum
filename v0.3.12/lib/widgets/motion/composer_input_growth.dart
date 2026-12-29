import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Whether an IME still owns candidate/preedit text. Never commit that value
/// as a forum post or a private message just because a send affordance exists.
bool composerHasComposition(TextEditingController controller) {
  final r = controller.value.composing;
  return r.isValid && !r.isCollapsed;
}

/// The one native EditableText owns every actual laid-out line. A new line
/// must be fully usable and painted in the very first frame, not clipped by
/// a wrapper easing from the former height. Only unused space from deletion
/// may settle back. No other text tree, caret, keyboard or selection changes.
class ComposerInputGrowth extends StatefulWidget {
  const ComposerInputGrowth({
    super.key,
    required this.controller,
    required this.child,
    this.alignment = Alignment.bottomCenter,
  });

  final TextEditingController controller;
  final Widget child;
  final AlignmentGeometry alignment;

  @override
  State<ComposerInputGrowth> createState() => _ComposerInputGrowthState();
}

class _ComposerInputGrowthState extends State<ComposerInputGrowth>
    with TickerProviderStateMixin {
  // Preserve the actual native editor across composing, selection and reduce.
  final _nativeKey = GlobalKey();

  bool get _allowsUnusedSpaceSettle {
    final v = widget.controller.value;
    return !composerHasComposition(widget.controller) &&
        (v.text.isEmpty ||
            (v.selection.isValid &&
                v.selection.isCollapsed &&
                v.selection.extentOffset == v.text.length));
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      child: KeyedSubtree(key: _nativeKey, child: widget.child),
      builder: (context, _, child) => _MeasuredComposerSpace(
        vsync: this,
        settle:
            !MediaQuery.disableAnimationsOf(context) &&
            TickerMode.of(context) &&
            _allowsUnusedSpaceSettle,
        typography: MediaQuery.textScalerOf(context),
        alignment: widget.alignment.resolve(Directionality.of(context)),
        child: child!,
      ),
    );
  }
}

class _MeasuredComposerSpace extends SingleChildRenderObjectWidget {
  const _MeasuredComposerSpace({
    required this.vsync,
    required this.settle,
    required this.typography,
    required this.alignment,
    required super.child,
  });
  final TickerProvider vsync;
  final bool settle;
  final TextScaler typography;
  final Alignment alignment;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderComposerSpace(
    vsync: vsync,
    settle: settle,
    typography: typography,
    alignment: alignment,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderComposerSpace renderObject,
  ) {
    renderObject
      ..vsync = vsync
      ..settle = settle
      ..typography = typography
      ..alignment = alignment;
  }
}

class _RenderComposerSpace extends RenderShiftedBox {
  _RenderComposerSpace({
    required TickerProvider vsync,
    required bool settle,
    required TextScaler typography,
    required Alignment alignment,
  }) : _vsync = vsync,
       _settle = settle,
       _typography = typography,
       _alignment = alignment,
       super(null);

  TickerProvider _vsync;
  bool _settle;
  TextScaler _typography;
  Alignment _alignment;
  AnimationController? _clock;
  Size? _target;
  BoxConstraints? _lastConstraints;
  bool _inLayout = false, _reset = true;

  set vsync(TickerProvider next) {
    if (identical(_vsync, next)) return;
    _vsync = next;
    _clock?.resync(next);
  }

  set settle(bool next) {
    if (_settle == next) return;
    _settle = next;
    _reset = true;
    markNeedsLayout();
  }

  set typography(TextScaler next) {
    if (_typography == next) return;
    _typography = next;
    _reset = true;
    markNeedsLayout();
  }

  set alignment(Alignment next) {
    if (_alignment == next) return;
    _alignment = next;
    markNeedsLayout();
  }

  void _tick() {
    // animateTo/value may notify once synchronously during performLayout.
    // That layout already consumes the value; never re-enter/mutate itself.
    if (attached && !_inLayout) markNeedsLayout();
  }

  void _snap(double height) {
    _clock?.stop();
    _clock?.value = height;
  }

  void _contract(double from, double to) {
    if (from <= to + .001) {
      _snap(to);
      return;
    }
    final clock = _clock ??= AnimationController.unbounded(
      vsync: _vsync,
      value: from,
    )..addListener(_tick);
    clock.stop();
    clock.value = from;
    clock.animateTo(
      to,
      duration: const Duration(milliseconds: 145),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void performLayout() {
    _inLayout = true;
    try {
      final actual = child;
      if (actual == null) {
        _clock?.stop();
        _target = null;
        _lastConstraints = null;
        size = constraints.smallest;
        return;
      }
      actual.layout(constraints, parentUsesSize: true);
      final next = constraints.constrain(actual.size);
      final previous = _target;
      final from = hasSize ? size.height : next.height;
      final changed = previous != next;
      if (previous == null ||
          _reset ||
          !_settle ||
          _lastConstraints != constraints ||
          previous.width != next.width ||
          next.height >= from) {
        // Growth, wrap, resized native viewport, accessibility typography,
        // composition/caret positioning all take their actual space now.
        _snap(next.height);
      } else if (changed) {
        // Shrinking only the surplus, from the last real displayed extent.
        _contract(from, next.height);
      }
      _reset = false;
      _target = next;
      _lastConstraints = constraints;
      final current = _clock?.isAnimating == true ? _clock!.value : next.height;
      // The wrapper is never smaller than the native child, even when the
      // user immediately types again during a deletion's space settling.
      size = constraints.constrain(
        Size(next.width, math.max(next.height, current)),
      );
      final parent = actual.parentData! as BoxParentData;
      parent.offset = _alignment.alongOffset(
        Offset(
          size.width - actual.size.width,
          size.height - actual.size.height,
        ),
      );
    } finally {
      _inLayout = false;
    }
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final actual = child;
    if (actual == null) return constraints.smallest;
    final natural = constraints.constrain(actual.getDryLayout(constraints));
    if (_settle &&
        !_reset &&
        _target == natural &&
        _lastConstraints == constraints &&
        _clock?.isAnimating == true) {
      return constraints.constrain(
        Size(natural.width, math.max(natural.height, _clock!.value)),
      );
    }
    return natural;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (_reset && hasSize) markNeedsLayout();
  }

  @override
  void detach() {
    _clock?.stop();
    _reset = true;
    super.detach();
  }

  @override
  void dispose() {
    _clock?.dispose();
    super.dispose();
  }
}

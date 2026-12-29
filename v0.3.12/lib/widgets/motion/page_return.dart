import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Two adjacent routes read the same Navigator value. One relinquishes paint
/// at exactly the point the other takes it. The short sideways movement is
/// reversible at every position, including a Back pressed during a push.
abstract final class PageReturnMotion {
  static const handoff = .56;
  static const travel = .14;
  // Restore the supplied 0.3.12 shade during a completed page's return,
  // without undoing the verified readable R6 forward entry or local Search.
  static const originalShade = .94;
  static const localModeShade = .24;

  // Remain on the current side of the handoff until the OS commits. Holding
  // the gesture should leave a readable preview, never an empty screen.
  static double preview(double progress) {
    final p = progress.clamp(0.0, 1.0);
    return p * (.55 - .21 * p);
  }

  static double _ease(double x) => x * (.57 + .43 * x);

  // page = progress of this page, cover = progress of the next page.
  // A positive offset denotes the incoming page, negative its predecessor.
  static ({bool visible, double shift, double shade}) pose(
    double page,
    double cover, {
    double shadeStrength = localModeShade,
  }) {
    final right = ((1 - page) / (1 - handoff)).clamp(0.0, 1.0);
    final left = (cover / handoff).clamp(0.0, 1.0);
    final distance = (right + left).clamp(0.0, 1.0);
    return (
      visible: page >= handoff && cover < handoff,
      shift: travel * (right * (.90 + .10 * right) - _ease(left)),
      // The render owner retains its chosen strength across a reversal or
      // cancelled predictive gesture, so no visible ink jumps at one point.
      shade: shadeStrength * distance * (1.48 - .48 * distance),
    );
  }
}

/// Physical pose of a live Android predictive-back card. Geometry is in
/// viewport fractions, so the same reference proportion works at 320dp or
/// a wide device. It never creates a screen snapshot or a controller.
typedef ForumNativeCardPose = ({
  bool foreground,
  double scale,
  double x,
  double y,
  double radius,
  double dim,
});

/// Only a genuinely exposed retained route follows store updates while its
/// pointer, media, focus and semantics remain independently disabled.
class ForumNativeReturnBackdrop extends StatelessWidget {
  const ForumNativeReturnBackdrop({
    required this.visible,
    required this.child,
    super.key,
  });

  final bool visible;
  final Widget child;

  static bool visibleOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_NativeBackdropScope>()
          ?.visible ??
      false;

  @override
  Widget build(BuildContext context) => _NativeBackdropScope(
    // Flutter sometimes delegates the covering transition and sometimes
    // uses the previous route's own builder. A nested ordinary wrapper must
    // not erase the outer route's actual exposure.
    visible: visible || visibleOf(context),
    child: child,
  );
}

class _NativeBackdropScope extends InheritedWidget {
  const _NativeBackdropScope({required this.visible, required super.child});
  final bool visible;

  @override
  bool updateShouldNotify(_NativeBackdropScope oldWidget) =>
      visible != oldWidget.visible;
}

abstract final class ForumNativeCardMotion {
  static const double minimumScale = .90;
  static const double previewTravel = .34;
  static const double maxDim = .38;
  static const commitTravel = Cubic(.32, .74, .38, .90);

  // The observed TG card gathers most of its shrink early, then resists
  // further travel at the held endpoint. Keep the app's usual return clock
  // unchanged for every route that does not own this native card.
  static double preview(double progress) {
    final p = progress.clamp(0.0, 1.0);
    // A quadratic with zero terminal slope looks parked while the finger
    // is still moving. Keep some travel for the final part of the drag.
    // Keep the initial response and the slope at the join unchanged.
    final tail = (p - .4).clamp(0.0, .6);
    return previewTravel * (p * (2 - p) - .46 * tail * tail * (1 - p));
  }

  // Android supplies physical screen coordinates. A change in the actual
  // touch height moves the card with resistance within its exposed margins,
  // rather than pulling it off the screen or demanding a second clock.
  static double verticalDelta(double normalizedMovement, {double origin = 0}) =>
      (origin + .24 * normalizedMovement).clamp(-.04, .026);

  static ForumNativeCardPose pose({
    required double progress,
    required bool foreground,
    required bool rightEdge,
    double? committedAt,
    double vertical = 0,
  }) {
    final held = committedAt ?? progress;
    final amount = ((1 - held) / previewTravel).clamp(0.0, 1.0);
    final scale = 1 - (1 - minimumScale) * amount;
    final release = committedAt == null
        ? 0.0
        : ((committedAt - progress) / committedAt).clamp(0.0, 1.0);
    // The real reference holds the scaled, rounded current page in place;
    // a committed swipe then takes that same card out towards its source
    // edge while the previous page remains registered to the reading axis.
    final originX = (.05 + (rightEdge ? -.028 : .028)) * amount;
    final exitX = rightEdge ? 1.0 : -scale;
    // In the recorded exit the card retains its round shoulders at the
    // first movement, then straightens before passing the screen midpoint.
    // The stationary backdrop initially retains its held dim before
    // lightening with the actual travel.
    final rounding = ((release - .08) / .40).clamp(0.0, 1.0);
    final dimRelease = ((release - .05) / .95).clamp(0.0, 1.0);
    return (
      foreground: foreground,
      scale: foreground ? scale : 1,
      x: foreground ? originX + (exitX - originX) * release : 0,
      y: foreground ? (.064 + vertical) * amount : 0,
      radius: foreground
          ? .069 * amount * (1 - rounding * rounding * (3 - 2 * rounding))
          : 0,
      dim: foreground ? 0 : maxDim * amount * (1 - dimRelease),
    );
  }
}

/// The SDK has already subscribed to both route clocks in ModalScope.
/// Consume that frame directly. No extra controller, layout, snapshot,
/// opacity group, shadow shader or animation listener per endpoint.
class ForumPageTurn extends SingleChildRenderObjectWidget {
  const ForumPageTurn({
    super.key,
    required this.page,
    required this.cover,
    required this.background,
    required this.rtl,
    this.shadeStrength = PageReturnMotion.localModeShade,
    this.restoreSettledReturn = true,
    this.sampleReturnPhase = true,
    this.nativeCard,
    required super.child,
  });

  final double page, cover;
  final Color background;
  final bool rtl;
  final double shadeStrength;
  final bool restoreSettledReturn;

  /// Hero's offstage layout deliberately supplies a synthetic completed
  /// page. It may paint/layout, but must not change the real direction.
  final bool sampleReturnPhase;

  /// Null for all forwards, toolbar/system buttons and protected routes.
  final ForumNativeCardPose? nativeCard;

  /// The resolved strength of the actual paint owner, including its
  /// direction latch (useful for deterministic motion diagnostics).
  static double paintedShadeStrength(RenderObject object) =>
      (object as _RenderPageTurn)._effectiveShadeStrength;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPageTurn()..update(
        page,
        cover,
        background,
        rtl,
        shadeStrength,
        restoreSettledReturn,
        sampleReturnPhase,
        nativeCard,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderPageTurn renderObject,
  ) => renderObject.update(
    page,
    cover,
    background,
    rtl,
    shadeStrength,
    restoreSettledReturn,
    sampleReturnPhase,
    nativeCard,
  );
}

class _RenderPageTurn extends RenderProxyBox {
  double _page = -1, _cover = -1, _shadeStrength = -1;
  double _effectiveShadeStrength = PageReturnMotion.localModeShade;
  bool _restoreSettledReturn = false, _sampleReturnPhase = false;
  double _lastRealPage = -1, _lastRealCover = -1;
  bool _primaryReachedFull = false, _secondaryReachedFull = false;
  bool _primaryReturning = false, _secondaryReturning = false;
  double _shift = 0, _shade = 0;
  bool _visible = true, _rtl = false;
  Color _background = Colors.black;
  final Paint _fill = Paint();
  ForumNativeCardPose? _nativeCard;
  // A gesture changes only this route's compositing instructions. Keep the
  // surrounding overlay (and a stationary sibling) out of that paint pass.
  @override
  bool get isRepaintBoundary => true;

  final _cardTransformLayer = LayerHandle<TransformLayer>();
  final _cardClipLayer = LayerHandle<ClipRRectLayer>();
  bool get _interactive => _visible && _nativeCard == null;

  void update(
    double page,
    double cover,
    Color background,
    bool rtl,
    double shadeStrength,
    bool restoreSettledReturn,
    bool sampleReturnPhase,
    ForumNativeCardPose? nativeCard,
  ) {
    if (_page == page &&
        _cover == cover &&
        _background == background &&
        _rtl == rtl &&
        _shadeStrength == shadeStrength &&
        _restoreSettledReturn == restoreSettledReturn &&
        _sampleReturnPhase == sampleReturnPhase &&
        _nativeCard == nativeCard)
      return;
    if (!restoreSettledReturn) {
      _primaryReachedFull = _secondaryReachedFull = false;
      _primaryReturning = _secondaryReturning = false;
      _lastRealPage = _lastRealCover = -1;
    } else if (sampleReturnPhase) {
      // A real route or cover must have completed before its return takes
      // the original stronger paper shade. A Back interrupting a forward
      // transition keeps that transition's light ink; predictive cancel
      // retains the return ink until its endpoint (no visible discontinuity).
      if (page >= 1) {
        _primaryReachedFull = true;
        _primaryReturning = false;
      } else if (page <= 0) {
        _primaryReachedFull = _primaryReturning = false;
      } else if (_primaryReachedFull && page < _lastRealPage) {
        _primaryReturning = true;
      }
      if (cover >= 1) {
        _secondaryReachedFull = true;
        _secondaryReturning = false;
      } else if (cover <= 0) {
        _secondaryReachedFull = _secondaryReturning = false;
      } else if (_secondaryReachedFull && cover < _lastRealCover) {
        _secondaryReturning = true;
      }
      _lastRealPage = page;
      _lastRealCover = cover;
    }
    _sampleReturnPhase = sampleReturnPhase;
    _restoreSettledReturn = restoreSettledReturn;
    _effectiveShadeStrength = _primaryReturning || _secondaryReturning
        ? PageReturnMotion.originalShade
        : shadeStrength;
    _page = page;
    _cover = cover;
    _background = background;
    _rtl = rtl;
    _shadeStrength = shadeStrength;
    final pose = PageReturnMotion.pose(
      page,
      cover,
      shadeStrength: _effectiveShadeStrength,
    );
    final previouslyInteractive = _interactive;
    final previousCard = _nativeCard;
    _nativeCard = nativeCard;
    final visibleChanged = _visible != (nativeCard != null || pose.visible);
    _visible = nativeCard != null || pose.visible;
    _shift = rtl ? -pose.shift : pose.shift;
    _shade = pose.shade;
    if (visibleChanged || previouslyInteractive != _interactive) {
      markNeedsSemanticsUpdate();
    }
    if (visibleChanged || _visible || previousCard != nativeCard) {
      markNeedsPaint();
    }
  }

  Offset get _offset => Offset(_shift * size.width.clamp(0.0, 520.0), 0);

  Matrix4 _cardTransform(ForumNativeCardPose pose) => Matrix4.identity()
    ..translate(pose.x * size.width, pose.y * size.height)
    ..scale(pose.scale, pose.scale, 1.0);

  void _paintCard(
    PaintingContext context,
    Offset offset,
    ForumNativeCardPose pose,
  ) {
    if (!pose.foreground) {
      _cardTransformLayer.layer = null;
      _cardClipLayer.layer = null;
      context.paintChild(child!, offset);
      if (pose.dim > 0) {
        _fill.color = Colors.black.withValues(alpha: pose.dim);
        context.canvas.drawRect(offset & size, _fill);
      }
      return;
    }
    final transform = _cardTransform(pose);
    if (pose.scale == 1 && pose.x == 0 && pose.y == 0) {
      _cardTransformLayer.layer = null;
      _cardClipLayer.layer = null;
      context.paintChild(child!, offset);
      return;
    }
    // No fill of the exposed margin: it belongs to the genuine previous
    // Navigator page. Clip solely this moving card, preserving its live
    // repaint boundary and one display list (not a screenshot or ghost).
    _cardTransformLayer.layer = context.pushTransform(
      needsCompositing,
      offset,
      transform,
      (inner, at) {
        final bounds = Offset.zero & size;
        final clip = RRect.fromRectAndRadius(
          bounds,
          Radius.circular(pose.radius * size.width),
        );
        _cardClipLayer.layer = inner.pushClipRRect(
          needsCompositing,
          at,
          bounds,
          clip,
          (clipped, childOffset) => clipped.paintChild(child!, childOffset),
          clipBehavior: Clip.antiAlias,
          oldLayer: _cardClipLayer.layer,
        );
      },
      oldLayer: _cardTransformLayer.layer,
    );
  }

  bool _firstPaint = true;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    if (_firstPaint) {
      _firstPaint = false;
      // Record the incoming boundary once during its initial layout frame.
      // A detached container never enters the scene or needs a GPU texture.
      // The boundary retains the display list for the first visible frame.
      if (!_visible &&
          _page < PageReturnMotion.handoff &&
          child!.isRepaintBoundary) {
        final staging = LayerHandle<ContainerLayer>(ContainerLayer());
        try {
          PaintingContext(
            staging.layer!,
            child!.paintBounds,
          ).paintChild(child!, Offset.zero);
        } finally {
          staging.layer = null;
        }
      }
    }
    if (!_visible) return;
    final nativeCard = _nativeCard;
    if (nativeCard != null) {
      _paintCard(context, offset, nativeCard);
      return;
    }
    _cardTransformLayer.layer = null;
    _cardClipLayer.layer = null;
    if (_shift == 0 && _shade == 0) {
      context.paintChild(child!, offset);
      return;
    }
    final delta = _offset;
    final gap = delta.dx;
    // Paint only the newly exposed edge. The retained ForumCanvas already
    // supplies an opaque background under the rest of the moving page.
    if (gap != 0) {
      _fill.color = _background;
      context.canvas.drawRect(
        Rect.fromLTWH(
          offset.dx + (gap < 0 ? size.width + gap : 0),
          offset.dy,
          gap.abs() + .5,
          size.height,
        ),
        _fill,
      );
    }
    context.paintChild(child!, offset + delta);
    if (_shade > 0) {
      _fill.color = _background.withValues(alpha: _shade);
      context.canvas.drawRect(offset & size, _fill);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _interactive &&
      result.addWithPaintOffset(
        offset: _offset,
        position: position,
        hitTest: (result, local) =>
            super.hitTestChildren(result, position: local),
      );

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final card = _nativeCard;
    if (card != null) {
      if (card.foreground) transform.multiply(_cardTransform(card));
    } else {
      transform.translate(_offset.dx, 0.0);
    }
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_interactive) super.visitChildrenForSemantics(visitor);
  }

  @override
  void dispose() {
    _cardTransformLayer.layer = null;
    _cardClipLayer.layer = null;
    super.dispose();
  }
}

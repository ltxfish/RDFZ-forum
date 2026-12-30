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

  // Progress determines the whole pose. Neither touch height nor its
  // initial value participates in the scale anchor, cancel or commit.
  static ForumNativeCardPose pose({
    required double progress,
    required bool foreground,
    required bool rightEdge,
    double? committedAt,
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
      y: foreground ? (1 - scale) * .5 : 0,
      radius: foreground
          ? .069 * amount * (1 - rounding * rounding * (3 - 2 * rounding))
          : 0,
      dim: foreground ? 0 : maxDim * amount * (1 - dimRelease),
    );
  }
}

/// The SDK has already subscribed to both route clocks in ModalScope.
/// Consume that frame directly. A reading turn reuses an opacity layer
/// and narrow edge gradient, with no second controller or page snapshot.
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
    this.reading = false,
    this.threadEntrance = false,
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
  // Real forum pages move together from the first nonzero tick. Search
  // and non-forum surfaces keep their independent local transitions.
  final bool reading, threadEntrance;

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
        reading,
        threadEntrance,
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
    reading,
    threadEntrance,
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
  bool _visible = true, _rtl = false, _reading = false;
  int _alpha = 255;
  bool _threadEntrance = false;
  double _zoom = 1;
  final _zoomLayer = LayerHandle<TransformLayer>();
  final _opacityLayer = LayerHandle<OpacityLayer>();
  final Paint _edge = Paint();
  bool? _edgeRtl;
  static const _shadowWidth = 12.0;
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
    bool reading,
    bool threadEntrance,
  ) {
    if (_page == page &&
        _cover == cover &&
        _background == background &&
        _rtl == rtl &&
        _shadeStrength == shadeStrength &&
        _restoreSettledReturn == restoreSettledReturn &&
        _sampleReturnPhase == sampleReturnPhase &&
        _reading == reading &&
        _threadEntrance == threadEntrance &&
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
    final previouslyInteractive = _interactive;
    final previousCard = _nativeCard;
    final wasVisible = _visible;
    _nativeCard = nativeCard;
    _reading = reading;
    _threadEntrance = threadEntrance;
    _zoom = 1;
    _alpha = 255;
    if (reading) {
      // One route clock drives translation and opacity. Keep the source
      // still. A pop during the push retraces that push with no jump.
      final t = page.clamp(0.0, 1.0);
      final presence = _primaryReturning ? t * t : t * (2 - t);
      _visible = nativeCard != null || (page > 0 && cover < 1);
      _shift = (rtl ? -1.0 : 1.0) * (1 - presence);
      // Finish blending before the edge settles. During a short return
      // hold the opaque foreground through the first part of the slide.
      // Both curves meet fully opaque with zero slope, in either direction.
      final blend = _primaryReturning
          ? ((t - .08) / .78).clamp(0.0, 1.0)
          : (t / .67).clamp(0.0, 1.0);
      final opacity = _primaryReturning
          ? blend * blend * (3 - 2 * blend)
          : blend * (2 - blend);
      _alpha = (255 * opacity).round().clamp(0, 255);
      // X-style thread entry: the list stays registered, while the new
      // surface resolves from slightly closer to the reader. Both poses
      // meet at identity. An interrupted entry reverses this exact curve.
      // A settled Back retains the shadow and system gesture geometry.
      if (threadEntrance && !_primaryReturning && nativeCard == null) {
        _shift = 0;
        // Resolve the text in the first half of the push (about 100 ms
        // for a normal thread). Keep one clock for an interrupted Back.
        final fade = (t / .48).clamp(0.0, 1.0);
        _alpha = (255 * fade * fade * (3 - 2 * fade)).round();
        // Take up most of the overscan while the page is still faint.
        // This brings the reply field inside the viewport earlier.
        final remaining = 1 - t;
        _zoom = 1 + .15 * remaining * remaining * remaining;
      }
      // Keep the old page readable while the destination arrives. This
      // veil and the moving edge disappear with the same animation.
      _shade = cover > 0 ? .18 * cover * (2 - cover) : 0;
    } else {
      final pose = PageReturnMotion.pose(
        page,
        cover,
        shadeStrength: _effectiveShadeStrength,
      );
      _visible = nativeCard != null || pose.visible;
      _shift = rtl ? -pose.shift : pose.shift;
      _shade = pose.shade;
    }
    final visibleChanged = wasVisible != _visible;
    if (visibleChanged || previouslyInteractive != _interactive) {
      markNeedsSemanticsUpdate();
    }
    if (visibleChanged || _visible || previousCard != nativeCard) {
      markNeedsPaint();
    }
  }

  Offset get _offset => Offset(
    _shift *
        (_reading
            ? (size.width * .14).clamp(0.0, 48.0)
            : size.width.clamp(0.0, 520.0)),
    0,
  );

  Matrix4 _focusTransform() => Matrix4.diagonal3Values(_zoom, _zoom, 1)
    ..setEntry(0, 3, size.width * (1 - _zoom) * .5)
    ..setEntry(1, 3, size.height * (1 - _zoom) * .5);

  void _paintReading(PaintingContext context, Offset offset) {
    if (_alpha == 0) {
      _opacityLayer.layer = null;
      return;
    }
    final delta = _offset;
    if (delta.dx != 0) {
      final x = offset.dx + delta.dx + (_rtl ? size.width : 0);
      final region = Rect.fromLTWH(
        x - (_rtl ? 0 : _shadowWidth),
        offset.dy,
        _shadowWidth,
        size.height,
      );
      // Reuse a narrow shader in local coordinates. Never blur a full page.
      if (_edgeRtl != _rtl) {
        _edgeRtl = _rtl;
        _edge.shader = LinearGradient(
          begin: _rtl ? Alignment.centerRight : Alignment.centerLeft,
          end: _rtl ? Alignment.centerLeft : Alignment.centerRight,
          colors: const [Colors.transparent, Color(0x44000000)],
        ).createShader(const Rect.fromLTWH(0, 0, _shadowWidth, 1));
      }
      final canvas = context.canvas;
      _edge.color = Color.fromARGB(_alpha, 255, 255, 255);
      canvas.save();
      canvas.translate(region.left, region.top);
      canvas.drawRect(Offset.zero & region.size, _edge);
      canvas.restore();
    }
    if (_alpha == 255) {
      _opacityLayer.layer = null;
      context.paintChild(child!, offset + delta);
    } else {
      _opacityLayer.layer = context.pushOpacity(
        offset + delta,
        _alpha,
        (inner, at) => inner.paintChild(child!, at),
        oldLayer: _opacityLayer.layer,
      );
    }
    if (_shade > 0) {
      _fill.color = Colors.black.withValues(alpha: _shade);
      context.canvas.drawRect(offset & size, _fill);
    }
  }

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
    if (_zoom == 1 || !_visible || _alpha == 0) _zoomLayer.layer = null;
    if (!_visible) {
      _opacityLayer.layer = null;
      return;
    }
    final nativeCard = _nativeCard;
    if (!_reading || nativeCard != null) _opacityLayer.layer = null;
    if (nativeCard != null) {
      _paintCard(context, offset, nativeCard);
      return;
    }
    _cardTransformLayer.layer = null;
    _cardClipLayer.layer = null;
    if (_reading) {
      if (_zoom != 1 && _alpha > 0) {
        _zoomLayer.layer = context.pushTransform(
          true,
          offset,
          _focusTransform(),
          _paintReading,
          oldLayer: _zoomLayer.layer,
        );
      } else {
        _paintReading(context, offset);
      }
      return;
    }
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
      result.addWithPaintTransform(
        transform: _zoom != 1
            ? _focusTransform()
            : Matrix4.translationValues(_offset.dx, 0, 0),
        position: position,
        hitTest: (result, local) =>
            super.hitTestChildren(result, position: local),
      );

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final card = _nativeCard;
    if (card != null) {
      if (card.foreground) transform.multiply(_cardTransform(card));
    } else if (_zoom != 1) {
      transform.multiply(_focusTransform());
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
    _zoomLayer.layer = null;
    _opacityLayer.layer = null;
    _cardTransformLayer.layer = null;
    _cardClipLayer.layer = null;
    super.dispose();
  }
}

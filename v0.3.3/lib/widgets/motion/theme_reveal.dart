import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'surface_chrome.dart';

/// Coordinates the real app theme with an anchored circular reveal.
///
/// Place once around the MaterialApp's builder child (the existing Navigator),
/// and keep MaterialApp.themeAnimationDuration at zero. Only an explicit
/// theme change captures a short-lived picture of the outgoing live surface.
/// The new theme, Navigator, scroll positions and input state stay real and
/// mounted underneath. No duplicate routes or persistent filter layers.
/// The owner of a credential form opts out of outgoing pixel capture even
/// if its keyboard is dismissed. No text/credential values are inspected.
class SensitiveThemeSurface extends StatelessWidget {
  const SensitiveThemeSurface({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

class ThemeRevealHost extends StatefulWidget {
  const ThemeRevealHost({super.key, required this.child});
  final Widget child;

  /// Switch to the other appearance. Pass a button context or the actual
  /// global tap location; the circle is anchored to the control.
  static Future<void> toggle(
    BuildContext context, {
    required bool currentDark,
    required ValueChanged<bool> apply,
    Offset? globalOrigin,
  }) {
    final host = context.findAncestorStateOfType<ThemeRevealHostState>();
    final target = !(host?._requestedDark ?? currentDark);
    return setMode(
      context,
      toDark: target,
      currentDark: currentDark,
      apply: apply,
      globalOrigin: globalOrigin,
    );
  }

  /// Select a specific appearance (e.g. a settings radio option).
  static Future<void> setMode(
    BuildContext context, {
    required bool toDark,
    required bool currentDark,
    required ValueChanged<bool> apply,
    Offset? globalOrigin,
  }) async {
    final host = context.findAncestorStateOfType<ThemeRevealHostState>();
    if (host == null) {
      if (toDark != currentDark) apply(toDark);
      return;
    }
    final box = context.findRenderObject();
    final anchor =
        globalOrigin ??
        (box is RenderBox && box.hasSize
            ? box.localToGlobal(box.size.center(Offset.zero))
            : null);
    await host._request(
      toDark: toDark,
      currentDark: currentDark,
      apply: apply,
      globalOrigin: anchor,
    );
  }

  @override
  ThemeRevealHostState createState() => ThemeRevealHostState();
}

class ThemeRevealHostState extends State<ThemeRevealHost>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _revealDuration = Duration(milliseconds: 340);

  final _surfaceKey = GlobalKey();
  final _retiredImages = <ui.Image>{};
  late final AnimationController _radius;

  @override
  void initState() {
    super.initState();
    _radius = AnimationController(vsync: this);
    WidgetsBinding.instance.addObserver(this);
  }

  ui.Image? _outgoing;
  Offset _origin = Offset.zero;
  Size? _viewport;
  EdgeInsets? _viewInsets, _viewPadding;
  Offset? _pointerOrigin;
  int? _pointer;
  bool _awaitingNewPaint = false;
  bool _targetDark = true;
  // The origin's interior belongs to whichever theme started this reveal.
  // Both directions expand from their tap; reversing a running reveal swaps
  // which live/snapshot surface is inside without re-anchoring or teleporting.
  bool _insideDark = true;
  bool _reduce = false;
  bool? _requestedDark;
  bool? _appliedDark;
  ValueChanged<bool>? _requestedApply;
  int _generation = 0;

  /// Fraction of the maximum corner radius occupied by the opening appearance.
  @visibleForTesting
  double get revealProgress => _radius.value;

  @visibleForTesting
  bool get hasReveal => _outgoing != null;

  @visibleForTesting
  Offset get revealOrigin => _origin;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    final viewport = MediaQuery.sizeOf(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final changedGeometry =
        _viewport != null &&
        (viewport != _viewport ||
            viewInsets != _viewInsets ||
            viewPadding != _viewPadding);
    if ((reduce && !_reduce) || changedGeometry) {
      // Don't stretch a stale screenshot across an orientation/viewport
      // change. A pending choice still applies, but immediately.
      if (_outgoing != null || _requestedDark != null) {
        final pending = _requestedDark;
        final apply = _requestedApply;
        final actual = _appliedDark;
        final generation = ++_generation;
        _clear();
        if (pending != null && apply != null && pending != actual) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && generation == _generation) apply(pending);
          });
        }
      }
    }
    _viewport = viewport;
    _viewInsets = viewInsets;
    _viewPadding = viewPadding;
    _reduce = reduce;
  }

  Future<void> requestAmbientTheme({
    required bool toDark,
    required bool currentDark,
    required ValueChanged<bool> apply,
  }) => _request(
    toDark: toDark,
    currentDark: currentDark,
    apply: apply,
    globalOrigin: null,
    ambient: true,
  );

  Future<void> _request({
    required bool toDark,
    required bool currentDark,
    required ValueChanged<bool> apply,
    required Offset? globalOrigin,
    bool ambient = false,
  }) async {
    final generation = ++_generation;
    final actual = _appliedDark ?? currentDark;
    _appliedDark = actual;
    _requestedDark = toDark;
    _requestedApply = apply;

    // A second toggle while waiting for the first paint can cancel the
    // pending choice. If the old reveal was paused, resume it continuously.
    if (toDark == actual) {
      if (_outgoing != null && !_reduce) {
        _runToEndpoint(generation, toDark);
      } else {
        _clear();
      }
      return;
    }
    if (_reduce) {
      _clear();
      apply(toDark);
      return;
    }

    // Reversing the same reveal preserves the current circle, including its
    // origin and dark-area radius. Capture the now-live opposite appearance,
    // then swap which appearance is under the mask.
    final reversing = _outgoing != null;
    if (reversing) _radius.stop();

    final boundary =
        _surfaceKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null || !boundary.attached || !boundary.hasSize) {
      if (mounted && generation == _generation) {
        _clear();
        apply(toDark);
      }
      return;
    }

    // A tap can dirty a pressed control immediately before capture. Wait for
    // that actual frame rather than attempting to capture a dirty surface.
    if (boundary.debugNeedsPaint || _awaitingNewPaint) {
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted || generation != _generation) return;
    if (_reduce ||
        !boundary.attached ||
        boundary.debugNeedsPaint ||
        boundary.size.isEmpty) {
      _clear();
      apply(toDark);
      return;
    }

    // Flutter raster captures cannot guarantee pixels from a live external
    // video texture or embedded platform view. Never replace those with a
    // black/frozen rectangle during a decorative transition. The actual
    // appearance still changes immediately and the live player is untouched.
    if ((_viewInsets?.bottom ?? 0) > 0 ||
        _captureUnsafeSurface(boundary, ambient: ambient)) {
      _clear();
      apply(toDark);
      return;
    }

    final size = boundary.size;
    final point = globalOrigin == null
        ? size.center(Offset.zero)
        : boundary.globalToLocal(globalOrigin);
    final anchor = Offset(
      point.dx.clamp(0.0, size.width),
      point.dy.clamp(0.0, size.height),
    );
    // One short-lived bounded capture, even on large high-DPI displays.
    // Ordinary scroll, media playback and route motion never capture.
    final ratio = math.min(
      math.min(MediaQuery.devicePixelRatioOf(context), ambient ? 1.2 : 2.0),
      math.sqrt((ambient ? 750000 : 1600000) / (size.width * size.height)),
    );
    ui.Image image;
    try {
      image = boundary.toImageSync(pixelRatio: ratio);
    } catch (_) {
      // A platform surface can fail capture (e.g. while backgrounding).
      // Appearance is the real outcome; the decorative effect is optional.
      if (mounted && generation == _generation) {
        _clear();
        apply(toDark);
      }
      return;
    }
    if (!mounted || generation != _generation) {
      image.dispose();
      return;
    }

    final previous = _outgoing;
    setState(() {
      if (!reversing) {
        _origin = anchor;
        _insideDark = toDark;
        _radius.value = 0;
      }
      _outgoing = image;
      _targetDark = toDark;
      _appliedDark = toDark;
    });
    if (previous != null) _retire(previous);
    // Paint of the actual new theme and the new outgoing mask happens in the
    // same Flutter frame. Do not delay the theme state until animation end.
    _awaitingNewPaint = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _awaitingNewPaint = false;
    });
    apply(toDark);
    if (mounted && generation == _generation) {
      _runToEndpoint(generation, toDark);
    }
  }

  bool _captureUnsafeSurface(
    RenderRepaintBoundary boundary, {
    required bool ambient,
  }) {
    final rootContext = _surfaceKey.currentContext;
    if (rootContext == null) return false;
    final viewport = boundary.localToGlobal(Offset.zero) & boundary.size;
    var visible = false;
    void visit(Element e) {
      if (visible) return;
      final w = e.widget;
      if (w is Offstage && w.offstage) return;
      if (w is SensitiveThemeSurface ||
          // Private editing while an OS appearance changes must keep its
          // actual EditableText, selection and pixels, never a frozen copy.
          (ambient &&
              w is EditableText &&
              (w.focusNode.hasFocus || w.controller.text.isNotEmpty)) ||
          w is Texture ||
          w is AndroidView ||
          w is UiKitView ||
          w is PlatformViewLink) {
        final r = e.findRenderObject();
        if (r is RenderBox &&
            r.attached &&
            r.hasSize &&
            (r.localToGlobal(Offset.zero) & r.size).overlaps(viewport)) {
          visible = true;
          return;
        }
      }
      e.visitChildElements(visit);
    }

    rootContext.visitChildElements(visit);
    return visible;
  }

  void _runToEndpoint(int generation, bool dark) {
    final endpoint = dark == _insideDark ? 1.0 : 0.0;
    final distance = (endpoint - _radius.value).abs();
    if (distance < .001 || _reduce) {
      _clear();
      return;
    }
    final duration = Duration(
      milliseconds: (_revealDuration.inMilliseconds * distance).round().clamp(
        85,
        _revealDuration.inMilliseconds,
      ),
    );
    final future = endpoint == 1
        ? _radius.animateTo(
            endpoint,
            duration: duration,
            curve: Curves.easeInOutCubic,
          )
        : _radius.animateBack(
            endpoint,
            duration: duration,
            curve: Curves.easeInOutCubic,
          );
    future.whenCompleteOrCancel(() {
      if (mounted &&
          generation == _generation &&
          (_radius.value - endpoint).abs() < .001) {
        _clear();
      }
    });
  }

  void _clear() {
    _radius.stop();
    final image = _outgoing;
    final needsBuild = image != null;
    _outgoing = null;
    _requestedDark = null;
    _requestedApply = null;
    _appliedDark = null;
    _awaitingNewPaint = false;
    if (image != null) _retire(image);
    if (mounted && needsBuild) setState(() {});
  }

  /// Navigation, keyboard movement and actual scrolling take priority over a
  /// decorative screenshot. Commit the most recent requested appearance,
  /// discard the outgoing picture, and let the real scene respond immediately.
  /// A tap alone is not an interruption: another theme tap can reverse it.
  void finishForInteraction() {
    if (!mounted || (_outgoing == null && _requestedDark == null)) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) finishForInteraction();
      });
      return;
    }
    final requested = _requestedDark;
    final apply = _requestedApply;
    final actual = _appliedDark;
    ++_generation;
    _clear();
    if (requested != null && requested != actual && apply != null)
      apply(requested);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached)
      finishForInteraction();
  }

  // Dispose after the replacement painter has had a chance to paint. The
  // outgoing image is never written to disk, retained in state or uploaded.
  void _retire(ui.Image image) {
    _retiredImages.add(image);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_retiredImages.remove(image)) image.dispose();
    });
  }

  @override
  void dispose() {
    ++_generation;
    WidgetsBinding.instance.removeObserver(this);
    _radius.dispose();
    _outgoing?.dispose();
    for (final image in _retiredImages) {
      image.dispose();
    }
    _retiredImages.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (event) {
      _pointerOrigin = event.position;
      _pointer = event.pointer;
    },
    onPointerMove: (event) {
      if (_pointer == event.pointer &&
          _pointerOrigin != null &&
          (event.position - _pointerOrigin!).distance > 8) {
        finishForInteraction();
        _pointerOrigin = null;
      }
    },
    onPointerSignal: (_) => finishForInteraction(),
    onPointerUp: (_) {
      _pointerOrigin = null;
      _pointer = null;
    },
    onPointerCancel: (_) {
      _pointerOrigin = null;
      _pointer = null;
    },
    child: Stack(
      fit: StackFit.passthrough,
      children: [
        RepaintBoundary(key: _surfaceKey, child: widget.child),
        if (_outgoing case final image?)
          Positioned.fill(
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: MotionSystemBars(
                  animation: _radius,
                  darkAt: (size, point, progress) {
                    final inside =
                        (_origin - point).distance <=
                        revealRadius(size, _origin) * progress;
                    return inside ? _insideDark : !_insideDark;
                  },
                  child: CustomPaint(
                    key: const ValueKey('forum-theme-reveal-overlay'),
                    painter: _ThemeRevealPainter(
                      oldSurface: image,
                      progress: _radius,
                      origin: _origin,
                      paintOutside: _targetDark == _insideDark,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// The mask and system chrome share exactly the same radius.
double revealRadius(Size size, Offset origin) {
  final bounds = Offset.zero & size;
  return math.max(
        math.max(origin.distance, (origin - bounds.topRight).distance),
        math.max(
          (origin - bounds.bottomLeft).distance,
          (origin - bounds.bottomRight).distance,
        ),
      ) +
      1;
}

/// Keep the surrounding light/dark layout fixed, while revealing the real
/// new paint through one circular mask. A radius always covers the furthest
/// corner, regardless of aspect ratio or the exact tap position.
class _ThemeRevealPainter extends CustomPainter {
  _ThemeRevealPainter({
    required this.oldSurface,
    required this.progress,
    required this.origin,
    required this.paintOutside,
  }) : super(repaint: progress);

  final ui.Image oldSurface;
  final Animation<double> progress;
  final Offset origin;
  final bool paintOutside;
  final Paint _imagePaint = Paint()..filterQuality = FilterQuality.low;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final radius = revealRadius(size, origin);
    final t = progress.value.clamp(0.0, 1.0);
    final r = radius * t;
    // A continuous narrow alpha mask, rather than the four banded clips
    // that produced a visible stair-step rim in the first actual raster.
    // A single transient layer is used only during the rare, bounded theme
    // snapshot. Ordinary scrolling, navigation, caret and reduced motion do
    // not allocate it. No blur, no whole-page grey crossfade.
    final half = math.min(2.0, math.min(r * .18, (radius - r) * .18));
    final src = Rect.fromLTWH(
      0,
      0,
      oldSurface.width.toDouble(),
      oldSurface.height.toDouble(),
    );
    if (half < .15) {
      final path = Path();
      if (paintOutside) {
        path
          ..fillType = PathFillType.evenOdd
          ..addRect(bounds);
      }
      path.addOval(Rect.fromCircle(center: origin, radius: r));
      canvas.save();
      canvas.clipPath(path);
      canvas.drawImageRect(oldSurface, src, bounds, _imagePaint);
      canvas.restore();
      return;
    }
    final outer = r + half;
    final inside = ((r - half) / outer).clamp(0.0, 1.0);
    final solid = paintOutside ? Colors.transparent : Colors.white;
    final edge = paintOutside ? Colors.white : Colors.transparent;
    canvas.saveLayer(bounds, Paint());
    canvas.drawImageRect(oldSurface, src, bounds, _imagePaint);
    canvas.drawRect(
      bounds,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.radial(
          origin,
          outer,
          [solid, solid, edge],
          [0, inside, 1],
        ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ThemeRevealPainter oldDelegate) =>
      oldSurface != oldDelegate.oldSurface ||
      progress != oldDelegate.progress ||
      origin != oldDelegate.origin ||
      paintOutside != oldDelegate.paintOutside;
}

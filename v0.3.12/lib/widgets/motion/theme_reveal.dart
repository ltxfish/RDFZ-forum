import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'surface_chrome.dart';
import 'page_return.dart' show PageReturnMotion;
import 'theme_accent_motion.dart';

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

/// This is a real repaint boundary, not a second rendered route. Its
/// render object owns access to the last painted OffsetLayer. Keeping that
/// access here rather than reaching into another render object's protected
/// layer also preserves the public RenderRepaintBoundary capture contract.
typedef _PresentedGeometry = (Size, EdgeInsets, EdgeInsets, double, double);

_PresentedGeometry _geometryOf(BuildContext context) {
  final media = MediaQuery.of(context);
  return (
    media.size,
    media.viewPadding,
    media.viewInsets,
    media.devicePixelRatio,
    media.textScaler.scale(14),
  );
}

class _PresentedRepaintBoundary extends RepaintBoundary {
  const _PresentedRepaintBoundary({
    required super.child,
    super.key,
    this.localGeometry,
  });

  final _PresentedGeometry? localGeometry;
  @override
  RenderRepaintBoundary createRenderObject(BuildContext context) =>
      _RenderPresentedBoundary()..localGeometry = localGeometry;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderRepaintBoundary renderObject,
  ) {
    (renderObject as _RenderPresentedBoundary).localGeometry = localGeometry;
  }
}

class _RenderPresentedBoundary extends RenderRepaintBoundary {
  _PresentedGeometry? localGeometry, lastPaintedGeometry;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    lastPaintedGeometry = localGeometry;
  }

  ui.Image? capturePresented(double ratio) {
    final current = layer;
    if (current is! OffsetLayer || !hasSize || size.isEmpty) return null;
    return current.toImageSync(Offset.zero & size, pixelRatio: ratio);
  }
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

  /// A genuine palette choice in the existing appearance screen uses the
  /// same circular reveal as light/dark. The model write happens in this
  /// very callback; it never waits for a capture frame or animation finish.
  static void accent(
    BuildContext context, {
    required bool changed,
    required VoidCallback apply,
    bool returningEditor = false,
    AccentReturnAnchor? localEditorAnchor,
    List<Rect> previousSelectionDiscs = const [],
  }) {
    if (!changed) return;
    final host = context.findAncestorStateOfType<ThemeRevealHostState>();
    if (host == null) {
      apply();
      return;
    }
    final box = context.findRenderObject();
    final globalOrigin = box is RenderBox && box.hasSize
        ? box.localToGlobal(box.size.center(Offset.zero))
        : null;
    if (returningEditor) {
      // The live parent is the only eligible image while the colour editor
      // is closing. Never photograph the outgoing input/keyboard route.
      final local = context.findAncestorStateOfType<AccentReturnSurfaceState>();
      if (local != null && local._begin(host, localEditorAnchor, apply)) {
        return;
      }
      host.finishForInteraction();
      apply(); // existing safe live-RGB fallback; no bogus parent bitmap
      return;
    }
    host._requestAccent(
      globalOrigin: globalOrigin,
      previousSelectionDiscs: previousSelectionDiscs,
      apply: apply,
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
  List<Rect> _instantDiscs = const [];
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
  bool _accentGlobal = false;
  bool _compositeOrigin = false;
  bool _oldTopDark = true, _oldBottomDark = true;
  Object? _localAccentOwner;
  VoidCallback? _finishLocalAccent;
  bool _applyingAccent = false;
  bool _observedAppearance = false;
  AppearanceController? _observedOwner;
  bool? _observedSession;
  String? _observedSaveError;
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

  bool get _hasAccentSurface => _accentGlobal || _localAccentOwner != null;

  bool _paintOutside() => _accentGlobal || _targetDark == _insideDark;

  bool _visibleDarkAt(Size size, Offset point) {
    if (_outgoing == null) {
      return Theme.of(context).brightness == Brightness.dark;
    }
    final inside =
        (_origin - point).distance <=
        revealRadius(size, _origin) * _radius.value;
    if (_accentGlobal || _compositeOrigin) {
      return inside
          ? _targetDark
          : point.dy <= size.height / 2
          ? _oldTopDark
          : _oldBottomDark;
    }
    return inside ? _insideDark : !_insideDark;
  }

  (bool, bool) _visibleBars(Size size) => (
    _visibleDarkAt(size, Offset(size.width / 2, (_viewPadding?.top ?? 0) / 2)),
    _visibleDarkAt(
      size,
      Offset(size.width / 2, size.height - (_viewPadding?.bottom ?? 0) / 2),
    ),
  );

  // The retained OffsetLayer holds the *last actually presented* pixels even
  // when the contact just dirtied the RenderRepaintBoundary. Unlike waiting
  // for another paint, using its public capture API keeps an explicit palette
  // choice synchronous with pointer release. If there is no layer, fall back.
  ui.Image? _capturePresented(
    RenderRepaintBoundary boundary, {
    required bool composite,
    double? ratioLimit,
  }) {
    final size = boundary.size;
    if (size.isEmpty) return null;
    if (boundary is! _RenderPresentedBoundary) return null;
    final ratio = math.min(
      math.min(MediaQuery.devicePixelRatioOf(context), ratioLimit ?? 2.0),
      math.sqrt(1600000 / (size.width * size.height)),
    );
    ui.Image? live;
    ui.Picture? picture;
    try {
      live = boundary.capturePresented(ratio);
      if (live == null) return null;
      final old = _outgoing;
      if (!composite || old == null) {
        final image = live;
        live = null;
        return image;
      }
      // The same real live display list and existing reveal painter reproduce
      // exactly the displayed mixed surface (A/B/C palette changes). No
      // third arbitrary colour, screenshot of an editor, or frozen ghost.
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..scale(live.width / size.width, live.height / size.height);
      canvas.drawImageRect(
        live,
        Rect.fromLTWH(0, 0, live.width.toDouble(), live.height.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.low,
      );
      _ThemeRevealPainter(
        oldSurface: old,
        progress: AlwaysStoppedAnimation(_radius.value),
        origin: _origin,
        paintOutside: _paintOutside(),
        instantDiscs: _instantDiscs,
      ).paint(canvas, size);
      picture = recorder.endRecording();
      return picture.toImageSync(live.width, live.height);
    } catch (_) {
      return null;
    } finally {
      picture?.dispose();
      live?.dispose();
    }
  }

  static List<Rect> _selectionIn(RenderBox surface, List<Rect> global) {
    final bounds = Offset.zero & surface.size;
    return [
      for (final rect in global)
        if (Rect.fromPoints(
          surface.globalToLocal(rect.topLeft),
          surface.globalToLocal(rect.bottomRight),
        ).overlaps(bounds))
          Rect.fromPoints(
            surface.globalToLocal(rect.topLeft),
            surface.globalToLocal(rect.bottomRight),
          ),
    ];
  }

  void _applyAccentNow(VoidCallback apply) {
    // The shared app change observer intentionally settles stale theme
    // pictures on arbitrary preference changes. This exact synchronous
    // palette commit already owns a freshly captured safe picture.
    _applyingAccent = true;
    try {
      apply();
    } finally {
      _applyingAccent = false;
    }
  }

  void _beginLocalAccent(Object owner, VoidCallback finish) {
    _finishLocal();
    setState(() {
      _localAccentOwner = owner;
      _finishLocalAccent = finish;
    });
  }

  void _localAccentEnded(Object owner) {
    if (!identical(owner, _localAccentOwner)) return;
    _localAccentOwner = null;
    _finishLocalAccent = null;
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  void _finishLocal() {
    final finish = _finishLocalAccent;
    final owner = _localAccentOwner;
    if (owner != null) _localAccentEnded(owner);
    finish?.call();
  }

  void _requestAccent({
    required Offset? globalOrigin,
    required List<Rect> previousSelectionDiscs,
    required VoidCallback apply,
  }) {
    final boundary =
        _surfaceKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (_reduce ||
        boundary == null ||
        !boundary.attached ||
        !boundary.hasSize ||
        boundary.size.isEmpty ||
        (_viewInsets?.bottom ?? 0) > 0 ||
        _captureUnsafeSurface(boundary, ambient: true)) {
      finishForInteraction();
      apply();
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
    final bars = _visibleBars(size);
    final image = _capturePresented(boundary, composite: true);
    if (image == null || !mounted) {
      image?.dispose();
      finishForInteraction();
      apply();
      return;
    }

    final pendingDark = _requestedDark;
    final pendingApply = _requestedApply;
    final actualDark =
        _appliedDark ?? (Theme.of(context).brightness == Brightness.dark);
    final targetDark = pendingDark ?? actualDark;
    final previous = _outgoing;
    final generation = ++_generation;
    _radius.stop();
    _finishLocal();
    setState(() {
      _accentGlobal = true;
      _compositeOrigin = true;
      _outgoing = image;
      _origin = anchor;
      _instantDiscs = _selectionIn(boundary, previousSelectionDiscs);
      _insideDark = _targetDark = targetDark;
      _oldTopDark = bars.$1;
      _oldBottomDark = bars.$2;
      // Show the chosen, independently actionable control on the very
      // first frame. The rest of the same 340ms radial mask expands from it.
      _radius.value = (36 / revealRadius(size, anchor)).clamp(0.0, .32);
      _requestedDark = null;
      _requestedApply = null;
      _appliedDark = targetDark;
    });
    if (previous != null) _retire(previous);
    _applyAccentNow(() {
      if (pendingDark != null &&
          pendingDark != actualDark &&
          pendingApply != null) {
        pendingApply(pendingDark);
      }
      apply();
    });
    if (mounted && generation == _generation)
      _runToEndpoint(generation, targetDark);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final owner = AppearanceScope.maybeOf(context);
    final ownerChanged =
        _observedAppearance &&
        (!identical(owner, _observedOwner) ||
            owner?.localExperienceActive != _observedSession);
    final receiptChanged =
        _observedAppearance && owner?.saveError != _observedSaveError;
    _observedAppearance = true;
    _observedOwner = owner;
    _observedSession = owner?.localExperienceActive;
    _observedSaveError = owner?.saveError;
    if ((ownerChanged || receiptChanged) &&
        (_outgoing != null ||
            _requestedDark != null ||
            _localAccentOwner != null)) {
      // The real account or failed-write receipt must never be concealed by
      // an old picture. Only a pending choice for the *same* owner survives.
      final pending = _requestedDark, actual = _appliedDark;
      final apply = _requestedApply;
      final generation = ++_generation;
      _finishLocal();
      _clear();
      if (!ownerChanged &&
          pending != null &&
          apply != null &&
          pending != actual) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && generation == _generation) apply(pending);
        });
      }
    }
    final reduce = MediaQuery.disableAnimationsOf(context);
    final viewport = MediaQuery.sizeOf(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final changedGeometry =
        _viewport != null &&
        (viewport != _viewport ||
            viewInsets != _viewInsets ||
            viewPadding != _viewPadding);
    // A local custom-colour parent may be waiting for the genuine editor
    // keyboard to hide. Its own immutable full-page geometry is checked
    // by that surface; orientation, size, padding and reduced motion cut it.
    if ((reduce && !_reduce) ||
        (_viewport != null &&
            (viewport != _viewport || viewPadding != _viewPadding))) {
      _finishLocal();
    }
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
      _finishLocal();
      _clear();
      apply(toDark);
      return;
    }

    // Reversing the same reveal preserves the current circle, including its
    // origin and dark-area radius. Capture the now-live opposite appearance,
    // then swap which appearance is under the mask.
    final replacingComposite =
        _accentGlobal || _compositeOrigin || _hasAccentSurface;
    final reversing = _outgoing != null && !replacingComposite;
    if (_outgoing != null) _radius.stop();

    final boundary =
        _surfaceKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null || !boundary.attached || !boundary.hasSize) {
      if (mounted && generation == _generation) {
        _finishLocal();
        _clear();
        apply(toDark);
      }
      return;
    }

    // A tap can dirty a pressed control immediately before capture. Wait for
    // that actual frame rather than attempting to capture a dirty surface.
    // On Flutter 3.32 debugNeedsPaint depends on assertions. In profile and
    // release it throws. Use the scheduler there, never that debug getter.
    final clock = SchedulerBinding.instance;
    if (_awaitingNewPaint ||
        (kDebugMode
            ? boundary.debugNeedsPaint
            : clock.hasScheduledFrame ||
                  clock.schedulerPhase != SchedulerPhase.idle)) {
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted || generation != _generation) return;
    if (_reduce ||
        !boundary.attached ||
        (kDebugMode && boundary.debugNeedsPaint) ||
        !boundary.hasSize ||
        boundary.size.isEmpty) {
      _finishLocal();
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
      _finishLocal();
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
    final bars = _visibleBars(size);
    ui.Image image;
    try {
      if (replacingComposite && _outgoing != null) {
        final composite = _capturePresented(boundary, composite: true);
        if (composite == null) throw StateError('Theme composite unavailable');
        image = composite;
      } else {
        image = boundary.toImageSync(pixelRatio: ratio);
      }
    } catch (_) {
      // A platform surface can fail capture (e.g. while backgrounding).
      // Appearance is the real outcome; the decorative effect is optional.
      if (mounted && generation == _generation) {
        _finishLocal();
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
    _finishLocal();
    setState(() {
      _accentGlobal = false;
      _instantDiscs = const [];
      _compositeOrigin = replacingComposite;
      if (replacingComposite) {
        _oldTopDark = bars.$1;
        _oldBottomDark = bars.$2;
      }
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
    BuildContext? localContext,
  }) {
    final rootContext = localContext ?? _surfaceKey.currentContext;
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
            curve: const Cubic(.29, .12, .26, 1),
          )
        : _radius.animateBack(
            endpoint,
            duration: duration,
            curve: const Cubic(.29, .12, .26, 1),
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
    _instantDiscs = const [];
    _accentGlobal = false;
    _compositeOrigin = false;
    _requestedDark = null;
    _requestedApply = null;
    _appliedDark = null;
    _awaitingNewPaint = false;
    if (image != null) _retire(image);
    if (mounted && needsBuild) setState(() {});
  }

  /// Only the actual preference-change observer uses this exception. A
  /// fresh palette reveal already owns that exact synchronous notification;
  /// generic account/navigation/permission/lifecycle finishing never skips.
  void finishForAppearancePreferenceChange() {
    if (!_applyingAccent) finishForInteraction();
  }

  /// Navigation, keyboard movement and actual scrolling take priority over a
  /// decorative screenshot. Commit the most recent requested appearance,
  /// discard the outgoing picture, and let the real scene respond immediately.
  /// A tap alone is not an interruption: another theme tap can reverse it.
  void finishForInteraction() {
    if (!mounted ||
        (_outgoing == null &&
            _requestedDark == null &&
            _localAccentOwner == null))
      return;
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
    _finishLocal();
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
    _localAccentOwner = null;
    _finishLocalAccent = null;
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
        _PresentedRepaintBoundary(
          key: _surfaceKey,
          child: AccentInkTheme(
            brightnessReveal: _outgoing != null || _localAccentOwner != null,
            child: widget.child,
          ),
        ),
        if (_outgoing case final image?)
          Positioned.fill(
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: MotionSystemBars(
                  animation: _radius,
                  darkAt: (size, point, progress) =>
                      _visibleDarkAt(size, point),
                  child: CustomPaint(
                    key: ValueKey(
                      _accentGlobal
                          ? 'forum-accent-reveal-overlay'
                          : 'forum-theme-reveal-overlay',
                    ),
                    painter: _ThemeRevealPainter(
                      oldSurface: image,
                      progress: _radius,
                      origin: _origin,
                      paintOutside: _paintOutside(),
                      instantDiscs: _instantDiscs,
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

/// Only this actual Appearance route may supply its last painted page while
/// the custom RGB editor returns. The layer never includes that editor,
/// any IME, or another retained route. A failed capture leaves the existing
/// live colour interpolation as the safe fallback.
/// The actual parent instance and its original viewport/theme are captured
/// as small values, not an image, on the editor entry. A resized/rotated or
/// re-themed/changed-owner page is not eligible for a stale retained layer.
class AccentReturnAnchor {
  const AccentReturnAnchor._(
    this.owner,
    this.point,
    this.size,
    this.padding,
    this.pixelRatio,
    this.theme,
    this.appearance,
    this.active,
    this.saveError,
    this.geometry,
    this.selectionDiscs,
  );
  final Object owner;
  final Offset point;
  final Size size;
  final EdgeInsets padding;
  final double pixelRatio;
  final ThemeData theme;
  final AppearanceController? appearance;
  final bool? active;
  final String? saveError;
  final _PresentedGeometry geometry;
  final List<Rect> selectionDiscs;
}

class AccentReturnSurface extends StatefulWidget {
  const AccentReturnSurface({super.key, required this.builder});
  final WidgetBuilder builder;

  static AccentReturnAnchor? anchorOf(
    BuildContext context, {
    List<Rect> previousSelectionDiscs = const [],
  }) {
    final state = context.findAncestorStateOfType<AccentReturnSurfaceState>();
    final anchor = context.findRenderObject();
    final surface = state?._boundary.currentContext?.findRenderObject();
    if (anchor is! RenderBox ||
        surface is! _RenderPresentedBoundary ||
        !anchor.hasSize ||
        !surface.hasSize)
      return null;
    final point = Offset(
      Directionality.of(context) == TextDirection.rtl
          ? anchor.size.width - 25
          : 25,
      anchor.size.height / 2,
    );
    // Use the same complete parent surface for geometry at entry and return.
    // The child button is inside Scaffold's padding-removing MediaQuery.
    final ownerContext = state!.context;
    final owner = AppearanceScope.maybeOf(ownerContext);
    final media = MediaQuery.of(ownerContext);
    final geometry = _geometryOf(ownerContext);
    if (media.viewInsets != EdgeInsets.zero ||
        surface.lastPaintedGeometry != geometry)
      return null;
    return AccentReturnAnchor._(
      state._token,
      surface.globalToLocal(anchor.localToGlobal(point)),
      surface.size,
      media.viewPadding,
      media.devicePixelRatio,
      Theme.of(ownerContext),
      owner,
      owner?.localExperienceActive,
      owner?.saveError,
      geometry,
      ThemeRevealHostState._selectionIn(surface, previousSelectionDiscs),
    );
  }

  @override
  AccentReturnSurfaceState createState() => AccentReturnSurfaceState();
}

class AccentReturnSurfaceState extends State<AccentReturnSurface>
    with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  final _token = Object();
  AnimationController? _clock;
  AnimationController get _progress =>
      _clock ??= AnimationController(vsync: this);
  ThemeRevealHostState? _host;
  ui.Image? _old;
  Offset _origin = Offset.zero;
  List<Rect> _instantDiscs = const [];

  Animation<double>? _cover;
  Size? _size;
  EdgeInsets? _padding;
  bool _observedAppearance = false;
  AppearanceController? _owner;
  bool? _sessionActive;
  String? _saveError;
  bool _waiting = false;
  bool _reduced = false;
  bool _keyboard = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final owner = AppearanceScope.maybeOf(context);
    final invalidated =
        _observedAppearance &&
        (!identical(owner, _owner) ||
            owner?.localExperienceActive != _sessionActive ||
            owner?.saveError != _saveError);
    _observedAppearance = true;
    _owner = owner;
    _sessionActive = owner?.localExperienceActive;
    _saveError = owner?.saveError;
    if (invalidated && _old != null) _clear();
    final query = MediaQuery.of(context);
    final route = ModalRoute.of(context);
    final changed =
        _size != null && (_size != query.size || _padding != query.viewPadding);
    _size = query.size;
    _padding = query.viewPadding;
    _reduced = query.disableAnimations;
    _keyboard = query.viewInsets.bottom > 0;
    final next = route?.secondaryAnimation;
    if (!identical(_cover, next)) {
      _cover?.removeListener(_tryStart);
      _cover = next;
      if (_waiting) _cover?.addListener(_tryStart);
    }
    if (_old != null && (changed || _reduced || (!_waiting && _keyboard))) {
      // Clear before this build paints. Disposal is still after paint.
      _clear();
    } else if (_waiting) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _tryStart();
      });
    }
  }

  bool _begin(
    ThemeRevealHostState host,
    AccentReturnAnchor? anchor,
    VoidCallback apply,
  ) {
    final b =
        _boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (_reduced ||
        b is! _RenderPresentedBoundary ||
        !b.attached ||
        !b.hasSize ||
        b.size.isEmpty ||
        anchor == null ||
        !identical(anchor.owner, _token) ||
        anchor.size != b.size ||
        b.lastPaintedGeometry != anchor.geometry ||
        anchor.geometry.$5 != _geometryOf(context).$5 ||
        anchor.padding != MediaQuery.viewPaddingOf(context) ||
        anchor.pixelRatio != MediaQuery.devicePixelRatioOf(context) ||
        anchor.theme != Theme.of(context) ||
        !identical(anchor.appearance, AppearanceScope.maybeOf(context)) ||
        anchor.active !=
            AppearanceScope.maybeOf(context)?.localExperienceActive ||
        anchor.saveError != AppearanceScope.maybeOf(context)?.saveError ||
        host._captureUnsafeSurface(
          b,
          ambient: true,
          localContext: _boundary.currentContext,
        )) {
      return false;
    }
    // The editor was dismissed by the real Navigator; the last retained
    // parent layer is still the old safe page, not the outgoing editor.
    final picture = host._capturePresented(b, composite: false);
    if (picture == null) return false;
    _clear();
    if (host._outgoing != null) host.finishForInteraction();
    _host = host;
    host._beginLocalAccent(_token, _clear);
    final size = b.size;
    setState(() {
      _old = picture;
      _instantDiscs = anchor.selectionDiscs;
      _origin = Offset(
        anchor.point.dx.clamp(0.0, size.width),
        anchor.point.dy.clamp(0.0, size.height),
      );
      // The confirmed HEX label and chip are a single meaningful receipt.
      // Let that actual leading content show immediately rather than
      // hiding the newly committed value behind the old safe page.
      final initialRadius = 34 + MediaQuery.textScalerOf(context).scale(13) * 7;
      _progress.value = (initialRadius / revealRadius(size, _origin)).clamp(
        0.0,
        .40,
      );
      _waiting = true;
    });
    _cover?.addListener(_tryStart);
    host._applyAccentNow(apply);
    _tryStart();
    return true;
  }

  void _tryStart() {
    if (!mounted || !_waiting || _old == null || _keyboard || _reduced) return;
    final cover = _cover?.value ?? 0;
    // The seed already shows the accepted chip/HEX on the first visible
    // parent paint. Start the expanding part once the genuine ordinary Back
    // paper is readable, instead of spending it behind the outgoing editor
    // or the almost-opaque return shade. No timer or additional hit gate.
    final platform = Theme.of(context).platform;
    if (platform == TargetPlatform.android) {
      final pose = PageReturnMotion.pose(
        1,
        cover,
        shadeStrength: PageReturnMotion.originalShade,
      );
      if (!pose.visible || pose.shade > .48) return;
    } else if (platform == TargetPlatform.iOS) {
      // The native Cupertino previous page moves behind the departing
      // editor. An early live input route does not mean that all its real
      // pixels are exposed. Keep the accepted seed/HEX visible immediately
      // wherever it is actually revealed, but expand once most of that live
      // parent has emerged and its true ink origin is on screen. This uses
      // the real covering animation and its paint geometry, not a timeout.
      final surface = _boundary.currentContext?.findRenderObject();
      if (cover > .18 ||
          surface is! RenderBox ||
          !surface.attached ||
          !surface.hasSize ||
          !(Offset.zero & MediaQuery.sizeOf(context)).contains(
            surface.localToGlobal(_origin),
          )) {
        return;
      }
    }
    _waiting = false;
    _cover?.removeListener(_tryStart);
    final remaining = (1 - _progress.value);
    _progress
        .animateTo(
          1,
          duration: Duration(
            milliseconds:
                (ThemeRevealHostState._revealDuration.inMilliseconds *
                        remaining)
                    .round()
                    .clamp(85, 340),
          ),
          curve: const Cubic(.29, .12, .26, 1),
        )
        .whenCompleteOrCancel(() {
          if (mounted && _progress.value >= .999) _clear();
        });
  }

  void _clear() {
    _cover?.removeListener(_tryStart);
    _waiting = false;
    final old = _old;
    _old = null;
    _instantDiscs = const [];
    _clock?.stop();
    final host = _host;
    _host = null;
    host?._localAccentEnded(_token);
    if (old != null) {
      if (mounted) {
        if (SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() {});
          });
        } else {
          setState(() {});
        }
        host?._retire(old);
        if (host == null)
          WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      } else {
        old.dispose();
      }
    }
  }

  @override
  void dispose() {
    _cover?.removeListener(_tryStart);
    _host?._localAccentEnded(_token);
    _clock?.dispose();
    _old?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      _PresentedRepaintBoundary(
        key: _boundary,
        localGeometry: _geometryOf(context),
        child: Builder(builder: widget.builder),
      ),
      if (_old case final old?)
        Positioned.fill(
          child: ExcludeSemantics(
            child: IgnorePointer(
              child: CustomPaint(
                key: const ValueKey('forum-accent-reveal-overlay'),
                painter: _ThemeRevealPainter(
                  oldSurface: old,
                  progress: _progress,
                  origin: _origin,
                  paintOutside: true,
                  instantDiscs: _instantDiscs,
                ),
              ),
            ),
          ),
        ),
    ],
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
    this.instantDiscs = const [],
  }) : super(repaint: progress);

  final ui.Image oldSurface;
  final Animation<double> progress;
  final Offset origin;
  final bool paintOutside;
  final List<Rect> instantDiscs;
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
    final half = math.min(
      2.0 + 4.0 * math.sin(math.pi * t),
      math.min(r * .18, (radius - r) * .18),
    );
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
      var mask = path;
      for (final disc in instantDiscs) {
        mask = Path.combine(
          PathOperation.difference,
          mask,
          Path()..addOval(disc),
        );
      }
      canvas.clipPath(mask);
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
          [
            solid,
            solid,
            Color.lerp(solid, edge, .15)!,
            Color.lerp(solid, edge, .85)!,
            edge,
          ],
          [
            0,
            inside,
            inside + (1 - inside) * .25,
            inside + (1 - inside) * .75,
            1,
          ],
        ),
    );
    for (final disc in instantDiscs) {
      // Only actual swatch circles: no opaque rectangle over label/controls.
      canvas.drawOval(disc, Paint()..blendMode = BlendMode.clear);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ThemeRevealPainter oldDelegate) =>
      oldSurface != oldDelegate.oldSurface ||
      progress != oldDelegate.progress ||
      origin != oldDelegate.origin ||
      paintOutside != oldDelegate.paintOutside ||
      instantDiscs != oldDelegate.instantDiscs;
}

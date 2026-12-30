import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/media/gif_handoff.dart';
import 'package:tweaxy/media/gif_geometry.dart';
import 'package:tweaxy/media/media_geometry_scope.dart';
import 'package:tweaxy/widgets/motion/pull_motion_scope.dart';
import 'package:tweaxy/widgets/motion/media_state_glyph.dart';

/// Local .img imports keep their native filename; a GIF is identified by its
/// six-byte header, not the suffix. A visible widget owns its bounded codec.
class ControlledGifPhoto extends StatefulWidget {
  const ControlledGifPhoto({
    super.key,
    required this.source,
    required this.asset,
    required this.fit,
    required this.decodeSize,
    required this.fallback,
    this.errorBuilder,
    this.loadingPlaceholder,
    this.openingGif,
    this.animate = true,
    this.showControls = true,
    this.viewerBottomInset,
    this.viewerTransition = false,
    this.retainAuthorizedFrameWhileCovered = false,
    this.authorization,
    this.allowed,
  });
  final String source;
  final bool asset, animate, showControls;

  /// The public post's mounted, authorized underlay may keep its last actual
  /// frame while a sheet/system gesture covers it. Never keep the codec or
  /// timers running. Other media/viewers retain the existing clear policy.
  final bool retainAuthorizedFrameWhileCovered;
  final Listenable? authorization;
  final bool Function()? allowed;
  final BoxFit fit;

  /// Null is the ordinary inline GIF. A fullscreen viewer supplies its real
  /// action/filmstrip safe region and owns the background scrim separately.
  final double? viewerBottomInset;
  final bool viewerTransition;
  final ui.TargetImageSize Function(int, int) decodeSize;
  final Widget fallback;
  final ImageErrorWidgetBuilder? errorBuilder;
  final Widget? loadingPlaceholder;
  final GifFrameHandoff? openingGif;
  @override
  State<ControlledGifPhoto> createState() => _GifState();
}

class _GifState extends State<ControlledGifPhoto>
    with WidgetsBindingObserver
    implements GifFrameOwner {
  bool? _gif;
  bool _manual = false,
      _paused = false,
      _ended = false,
      _active = false,
      _gate = true,
      _reduce = false,
      _foreground = true;
  bool _queued = false,
      _loading = false,
      _probeBusy = false,
      _frameBusy = false;
  double _fraction = 0, _physicalFraction = 0;
  bool _tickerEnabled = true,
      _routeCurrent = true,
      _detached = false,
      _allowed = true;
  bool _permission() {
    try {
      return widget.allowed?.call() ?? true;
    } catch (_) {
      return false;
    }
  }

  void _authorizationChanged() {
    if (!mounted) return;
    final allowed = _permission();
    if (_allowed == allowed) return;
    _allowed = allowed;
    if (!allowed) {
      _manual = false;
      _resumeVisible = false;
      _release(clear: true);
      widget.openingGif?.clear();
    }
    setState(() {});
    if (allowed) _schedule();
  }

  bool get _canRetainCoveredFrame =>
      widget.retainAuthorizedFrameWhileCovered &&
      widget.authorization != null &&
      widget.allowed != null &&
      _allowed &&
      _frame != null &&
      (_tickerEnabled || !_routeCurrent || _tabExpiry != null) &&
      !_routeOffstage &&
      !_detached &&
      _physicalFraction > .02;
  int _epoch = 0, _loops = 0, _index = 0, _displayIndex = 0;
  // Decoding a short already-visible GIF to its actual displayed frame avoids
  // a backwards jump after the arrival seed. Cap extra sequential decoding on
  // long animations; never create a second codec or retain a frame catalogue.
  static const _openingFrameLimit = 16;
  static const _openingPixelWorkLimit = 8 * 1024 * 1024;
  ui.Codec? _codec;
  bool _nativeSize = false;
  bool _transferred = false;
  Duration? _paintedAt;
  // A decoded GIF advances only its image leaf. Controls and semantics keep
  // their existing widget identities during steady playback.
  final _pixels = ValueNotifier<ui.Image?>(null);
  ui.Image? get _frame => _pixels.value;
  bool _hasDecodedOnce = false, _resumeVisible = false;
  // A one-frame GIF is still an image. Keep the actual frame rather than
  // an idle codec or an impossible Play command. Explicit finite replay
  // is distinct from route/viewport resume of a retained legal frame.
  bool _singleFrame = false, _restartFromBeginning = false;
  GifCaptureController? _capture;
  ValueListenable<double>? _pullMotion;
  Listenable? _geometryEvents;
  Object? _failure;
  Duration _delay = const Duration(milliseconds: 100);
  Timer? _timer, _settle, _tabExpiry;
  ui.FrameInfo? _nextFrame;
  final _scrolls = <ScrollPosition>{};
  final _routes = <Animation<double>>{};
  ModalRoute<dynamic>? _ownerRoute;
  // HeroController restores offstage after layout. The inherited route may
  // not rebuild at that point, so read it live when measuring visibility.
  bool get _routeOffstage => _ownerRoute?.offstage == true;
  String get _key => '${widget.asset}:${widget.source}';
  bool get _visible =>
      mounted &&
      _allowed &&
      _gate &&
      _foreground &&
      _fraction > .02 &&
      // A route can be pushed between the last layout and the next frame.
      // A prefetched frame must not advance the newly covered surface.
      _ownerRoute?.isCurrent != false;
  bool get _want =>
      widget.animate &&
      _visible &&
      !_singleFrame &&
      !_paused &&
      !_ended &&
      (_manual || !_reduce && MediaPlaybackPreferences.allowsAutoplay) &&
      _fraction >= (_manual ? .05 : (_active ? .45 : .60));
  bool get _staticMode =>
      !widget.animate ||
      !_manual && (_reduce || !MediaPlaybackPreferences.allowsAutoplay);
  // A real explicit play intent is cancellable before a codec starts. Don't
  // display the paused/Play glyph after that actual user command.
  bool get _manualPending =>
      _failure == null &&
      _manual &&
      !_paused &&
      !_active &&
      !_ended &&
      (_loading || _codec == null || _settle != null);
  @override
  void initState() {
    super.initState();
    _gif = GifHeaderProbe.cached(widget.source, asset: widget.asset)?.isGif;
    _allowed = _permission();
    widget.authorization?.addListener(_authorizationChanged);
    WidgetsBinding.instance.addObserver(this);
    MediaPlaybackPreferences.loaded.addListener(_schedule);
    MediaPlaybackPreferences.dataSaver.addListener(_schedule);
    unawaited(MediaPlaybackPreferences.ensureLoaded());
  }

  // While the viewer is leaving, keep painting its last legal frame. A
  // sheet, another route, lifecycle loss or revocation must still clear it.
  bool get _leavingViewer =>
      widget.viewerTransition &&
      _foreground &&
      _allowed &&
      _tickerEnabled &&
      !_routeOffstage &&
      _ownerRoute?.animation?.status == AnimationStatus.reverse;

  @override
  GifOpeningSnapshot? snapshot({bool departing = false}) {
    final frame = _frame;
    if (!mounted ||
        !(_visible ||
            (_foreground && _canRetainCoveredFrame) ||
            (departing && _foreground && widget.viewerTransition)) ||
        _gif != true ||
        frame == null ||
        !_permission())
      return null;
    return (
      image: frame.clone(),
      frameIndex: _displayIndex,
      sourceKey: _key,
      playing: _active,
    );
  }

  @override
  GifPlayback? takePlayback() {
    final codec = _codec, next = _nextFrame;
    if (!mounted ||
        !_foreground ||
        !_permission() ||
        !_nativeSize ||
        !_active ||
        _loading ||
        _frameBusy ||
        codec == null ||
        next == null) {
      return null;
    }
    _codec = null;
    _nextFrame = null;
    _transferred = true;
    _release(clear: false);
    final now = WidgetsBinding.instance.currentSystemFrameTimeStamp;
    return (
      codec: codec,
      next: next,
      index: _index,
      loops: _loops,
      deadline: (_paintedAt ?? now) + _delay,
    );
  }

  void _adopt(GifPlayback playback) {
    _codec = playback.codec;
    _nextFrame = playback.next;
    _loops = playback.loops;
    _index = playback.index;
    // Across navigation keep the portion of the frame that is still due.
    // Restarting the entire delay here visibly stalls a low frame rate GIF.
    _delay = _bounded(
      playback.deadline - WidgetsBinding.instance.currentSystemFrameTimeStamp,
    );
    _nativeSize = _hasDecodedOnce = true;
    _resumeVisible = false;
  }

  @override
  void restorePlayback(GifOpeningSnapshot frame, GifFrameOwner sender) {
    // Don't change an explicitly paused post, or put viewer-resolution
    // pixels in an inline widget that had a smaller decode budget.
    if (!mounted ||
        !_foreground ||
        !_canRetainCoveredFrame ||
        !_permission() ||
        _paused ||
        _ended ||
        _singleFrame ||
        _key != frame.sourceKey ||
        _frame!.width != frame.image.width ||
        _frame!.height != frame.image.height) {
      return;
    }
    _release(clear: false);
    _replace(frame.image.clone(), frame.frameIndex);
    final playback = _staticMode ? null : sender.takePlayback();
    if (playback != null) _adopt(playback);
    // The post can restart only after Navigator makes it current again.
    _resumeVisible = true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final capture = GifCaptureScope.maybeOf(context);
    if (!identical(capture, _capture)) {
      _capture?.unbind(this);
      _capture = capture;
      capture?.bind(this);
    }
    final pull = PullMotionScope.maybeOf(context);
    if (!identical(_pullMotion, pull)) {
      _pullMotion?.removeListener(_schedule);
      _pullMotion = pull;
      pull?.addListener(_schedule);
    }
    final geometry = MediaGeometryViewport.maybeOf(context);
    if (!identical(_geometryEvents, geometry)) {
      _geometryEvents?.removeListener(_schedule);
      _geometryEvents = geometry;
      geometry?.addListener(_schedule);
    }
    final previousGate = _gate;
    _tickerEnabled = TickerMode.of(context);
    _routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
    _gate = _tickerEnabled && _routeCurrent;
    if (_gate) _transferred = false;
    // A known mounted source returning to the current route need not wait
    // another settling delay once sufficiently visible. Public authorized
    // underlays may keep one pixels-only frame, never their decoder/timer.
    if (!previousGate && _gate && _hasDecodedOnce && _foreground) {
      _resumeVisible = true;
    }
    _reduce = MediaQuery.disableAnimationsOf(context);
    final life = WidgetsBinding.instance.lifecycleState;
    _foreground = life == null || life == AppLifecycleState.resumed;
    _detached = life == AppLifecycleState.detached;
    final route = ModalRoute.of(context), found = <ScrollPosition>{};
    _ownerRoute = route;
    final now = <Animation<double>>{
      if (route?.animation != null) route!.animation!,
      if (route?.secondaryAnimation != null) route!.secondaryAnimation!,
    };
    for (final a in _routes.difference(now))
      a.removeStatusListener(_routeChanged);
    for (final a in now.difference(_routes)) a.addStatusListener(_routeChanged);
    _routes
      ..clear()
      ..addAll(now);
    context.visitAncestorElements((e) {
      if (e is StatefulElement && e.state is ScrollableState)
        found.add((e.state as ScrollableState).position);
      return true;
    });
    for (final p in _scrolls.difference(found)) p.removeListener(_schedule);
    for (final p in found.difference(_scrolls)) p.addListener(_schedule);
    _scrolls
      ..clear()
      ..addAll(found);
    // A quick tab round trip should not flash an empty placeholder. Keep
    // only the last already visible authorized pixels, never a live codec.
    // Expire even when the retained tab is not rebuilding.
    if (_gate || !_foreground) {
      _tabExpiry?.cancel();
      _tabExpiry = null;
    } else if (!_tickerEnabled &&
        _routeCurrent &&
        _frame != null &&
        widget.retainAuthorizedFrameWhileCovered &&
        _physicalFraction > .02) {
      _tabExpiry ??= Timer(const Duration(seconds: 2), () {
        _tabExpiry = null;
        if (mounted && !_gate && !_tickerEnabled) {
          _release(clear: true);
          setState(() {});
        }
      });
    }
    if (!_gate || !_foreground) {
      _release(clear: !_canRetainCoveredFrame && !_leavingViewer);
      // Hero may briefly lay out the incoming route Offstage to measure it.
      // That is not a real cover event. Clear only on actual cover/background.
      if (!_leavingViewer && (!_foreground || route?.offstage != true)) {
        widget.openingGif?.clear();
      }
    }
    _schedule();
  }

  @override
  void didUpdateWidget(ControlledGifPhoto old) {
    super.didUpdateWidget(old);
    if (old.authorization != widget.authorization) {
      old.authorization?.removeListener(_authorizationChanged);
      widget.authorization?.addListener(_authorizationChanged);
      _release(clear: true); // A new owner must never inherit decoded pixels.
    }
    if (old.source != widget.source || old.asset != widget.asset) {
      _release(clear: true);
      _gif = GifHeaderProbe.cached(widget.source, asset: widget.asset)?.isGif;
      _probeBusy = false;
      _failure = null;
      _hasDecodedOnce = false;
      _resumeVisible = false;
      _manual = false;
      _paused = false;
      _ended = false;
      _singleFrame = false;
      _restartFromBeginning = false;
    }
    _allowed = _permission();
    if (!_allowed) _release(clear: true);
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    final wasForeground = _foreground;
    _foreground = s == AppLifecycleState.resumed;
    _detached = s == AppLifecycleState.detached;
    if (!_foreground) {
      _resumeVisible = false;
      _release(clear: !_canRetainCoveredFrame);
    } else if (!wasForeground && _frame != null && _hasDecodedOnce) {
      _resumeVisible = true;
    }
    if (mounted) setState(() {});
    _schedule();
  }

  @override
  void didChangeMetrics() => _schedule();
  void _routeChanged(AnimationStatus s) => _schedule();
  void _schedule() {
    if (!mounted || _queued || _gif == false) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted) _measure();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  // The active GIF still measures on every original visibility signal and
  // decoded frame. Reuse a single cumulative root-to-box transform for its
  // nested clip rectangles instead of allocating/traversing a new path from
  // each ancestor. This is the same paint-space approach as inline video.
  final _geometryPath = <RenderObject>[];
  final _geometryMatrix = Matrix4.identity();

  (Rect, Rect) _geometry(RenderBox box, Rect clip) {
    for (RenderObject? n = box; n != null; n = n.parent) {
      _geometryPath.add(n);
    }
    _geometryMatrix.setIdentity();
    try {
      final root = _geometryPath.last;
      if (!identical(root, box.owner?.rootNode)) {
        // The ordinary app viewport has the top-level owner root. Preserve
        // the exact original semantics for an unusual nested owner tree.
        final rect = MatrixUtils.transformRect(
          box.getTransformTo(null),
          box.paintBounds,
        );
        for (RenderObject? n = box.parent; n != null; n = n.parent) {
          if (n is RenderAbstractViewport || n is RenderClipRect) {
            clip = clip.intersect(
              MatrixUtils.transformRect(n.getTransformTo(null), n.paintBounds),
            );
          }
        }
        return (rect, clip);
      }
      if (_geometryPath.length > 1 &&
          (root is RenderAbstractViewport || root is RenderClipRect)) {
        clip = clip.intersect(
          MatrixUtils.transformRect(_geometryMatrix, root.paintBounds),
        );
      }
      // Match RenderObject.getTransformTo(null): omit the root's physical
      // pixel transform, and transform a clip before applying its child.
      // Even an empty intersection retains the exact final rect/clip values.
      for (int i = _geometryPath.length - 2; i > 0; i--) {
        final parent = _geometryPath[i];
        if (parent is RenderAbstractViewport || parent is RenderClipRect) {
          clip = clip.intersect(
            MatrixUtils.transformRect(_geometryMatrix, parent.paintBounds),
          );
        }
        parent.applyPaintTransform(_geometryPath[i - 1], _geometryMatrix);
      }
      return (
        MatrixUtils.transformRect(_geometryMatrix, box.paintBounds),
        clip,
      );
    } finally {
      _geometryPath.clear();
    }
  }

  void _measure() {
    final box = context.findRenderObject();
    var fraction = 0.0;
    if (box is RenderBox && box.attached && box.hasSize && !box.size.isEmpty) {
      final view = View.of(context);
      final viewport =
          Offset.zero & (view.physicalSize / view.devicePixelRatio);
      final (rect, clip) = _geometry(box, viewport);
      final seen = rect.intersect(clip);
      if (rect.isFinite && !rect.isEmpty && !seen.isEmpty)
        fraction = (seen.width * seen.height / (rect.width * rect.height))
            .clamp(0, 1)
            .toDouble();
    }
    _physicalFraction = fraction;
    if (_frame != null && _active) {
      _paintedAt ??= WidgetsBinding.instance.currentSystemFrameTimeStamp;
    }
    final routeSettled = _routes.every((a) => !a.isAnimating);
    final viewerInMotion =
        widget.viewerTransition &&
        !_routeOffstage &&
        _ownerRoute?.secondaryAnimation?.isDismissed == true &&
        (_frame != null ||
            (_ownerRoute?.animation?.status == AnimationStatus.forward &&
                widget.openingGif?.playing != false));
    _fraction = _gate && _foreground && (routeSettled || viewerInMotion)
        ? fraction
        : 0;
    if (!_visible) {
      final retain =
          _leavingViewer ||
          (_canRetainCoveredFrame && (!_gate || !_foreground || !routeSettled));
      final changed =
          _active ||
          _codec != null ||
          (!retain && _frame != null) ||
          _loading ||
          _settle != null;
      if (!retain) _manual = false;
      if (changed) {
        _release(clear: !retain);
        setState(() {});
      }
      return;
    }
    if (_gif == null && !_probeBusy) {
      unawaited(_probe());
      return;
    }
    if (_gif != true || _failure != null) return;
    final opening = widget.openingGif;
    if (widget.viewerTransition && _frame == null && opening != null) {
      final playback = opening.takePlayback(_key);
      if (playback != null) {
        _adopt(playback);
        _replace(opening.value!.clone(), opening.frameIndex);
        // Manual playback under Data Saver doesn't grant autoplay in a new
        // viewer. Keep the tapped pixels without starting a second codec.
        if (_staticMode) _release(clear: false);
      }
    }
    if (!_want && _active) {
      _timer?.cancel();
      _timer = null;
      _active = false;
      if (_staticMode) _release(clear: false);
      setState(() {});
    }
    if (_manual && _want) {
      // Only autoplay needs the stable-viewport delay. A user's explicit
      // play action is already a deliberate request on a visible GIF.
      if (_startManual()) setState(() {});
      return;
    }
    if (_frame == null || _want) {
      if (_codec == null && !_loading && _settle == null) {
        if ((_resumeVisible ||
                widget.openingGif?.value != null ||
                widget.viewerTransition) &&
            _fraction >= .60) {
          _resumeVisible = false;
          unawaited(_open());
        } else {
          _resumeVisible = false;
          _settle = Timer(const Duration(milliseconds: 100), () {
            _settle = null;
            if (_visible) unawaited(_open());
          });
        }
      } else if (_want && _codec != null && !_loading && !_active) {
        _active = true;
        _queue();
        setState(() {});
      }
    }
  }

  bool _startManual() {
    if (!_manual || !_want || _gif != true || _failure != null) return false;
    _settle?.cancel();
    _settle = null;
    _resumeVisible = false;
    if (_codec == null && !_loading) {
      unawaited(_open());
      return true;
    }
    if (_codec != null && !_loading && !_active && _codec!.frameCount > 1) {
      _active = true;
      _queue();
      return true;
    }
    return false;
  }

  Future<void> _probe() async {
    _probeBusy = true;
    final key = _key;
    try {
      final header = await GifHeaderProbe.read(
        widget.source,
        asset: widget.asset,
      );
      if (!mounted || key != _key) return;
      setState(() => _gif = header.isGif);
    } catch (_) {
      if (mounted && key == _key) setState(() => _gif = false);
    } finally {
      if (mounted && key == _key) {
        _probeBusy = false;
        _schedule();
      }
    }
  }

  Future<void> _open() async {
    if (!_visible || _loading) return;
    final generation = ++_epoch;
    _loading = true;
    try {
      if (!widget.asset &&
          await File(widget.source).length() > 12 * 1024 * 1024)
        throw StateError('GIF too large');
      if (!mounted || !_visible || generation != _epoch) return;
      // Load a local file through the engine instead of copying the full
      // file into a Dart Uint8List and then copying it into a native buffer.
      final buffer = widget.asset
          ? await rootBundle.loadBuffer(widget.source)
          : await ui.ImmutableBuffer.fromFilePath(widget.source);
      if (buffer.length > 12 * 1024 * 1024) {
        buffer.dispose();
        throw StateError('GIF too large');
      }
      if (!mounted || !_visible || generation != _epoch) {
        buffer.dispose();
        return;
      }
      int? nativeWidth, nativeHeight;
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          nativeWidth = width;
          nativeHeight = height;
          return widget.decodeSize(width, height);
        },
      );
      if (!mounted || !_visible || generation != _epoch) {
        codec.dispose();
        return;
      }
      _codec = codec;
      _loops = 0;
      _index = 0;
      final opening = widget.openingGif;
      final hasOpening = !_restartFromBeginning && opening?.value != null;
      final resumeRetained =
          !_restartFromBeginning &&
          !hasOpening &&
          widget.retainAuthorizedFrameWhileCovered &&
          _frame != null;
      final seedIndex = hasOpening
          ? opening!.frameIndex
          : resumeRetained
          ? _displayIndex
          : 0;
      final requestedIndex =
          seedIndex >= 0 &&
              seedIndex < _openingFrameLimit &&
              seedIndex < codec.frameCount
          ? seedIndex
          : 0;
      bool seedStillValid() =>
          hasOpening ? opening?.value != null : _frame != null;
      var first = await codec.getNextFrame();
      // Guard actual decoded image size as well as frame count. High-resolution
      // or long GIFs keep the already-painted handoff; they do not need an
      // expensive series of full-size predecode frames just to resume index.
      final index =
          first.image.width * first.image.height * (requestedIndex + 1) <=
              _openingPixelWorkLimit
          ? requestedIndex
          : 0;
      for (var i = 0; i < index; i++) {
        if (!mounted || !_visible || generation != _epoch || _codec != codec) {
          first.image.dispose();
          return;
        }
        // If the trip's authorization/visibility was lost during sequential
        // decode, abandon this codec instead of reading/publishing late pixels.
        if (!seedStillValid()) {
          first.image.dispose();
          _release(clear: false);
          return;
        }
        first.image.dispose();
        first = await codec.getNextFrame();
      }
      if (!mounted || !_visible || generation != _epoch || _codec != codec) {
        first.image.dispose();
        return;
      }
      if (index > 0 && !seedStillValid()) {
        first.image.dispose();
        _release(clear: false);
        return;
      }
      _hasDecodedOnce = true;
      _nativeSize =
          first.image.width == nativeWidth &&
          first.image.height == nativeHeight;
      _singleFrame = codec.frameCount == 1;
      _restartFromBeginning = false;
      _delay = _bounded(first.duration);
      _replace(first.image, index);
      _index = index + 1;
      _active = _want && codec.frameCount > 1;
      if (_active)
        _queue();
      else if (_singleFrame || _staticMode) {
        codec.dispose();
        _codec = null;
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted && generation == _epoch) {
        _release(clear: false);
        widget.openingGif?.clear();
        setState(() => _failure = e);
      }
    } finally {
      if (generation == _epoch) _loading = false;
    }
  }

  Duration _bounded(Duration v) =>
      Duration(milliseconds: v.inMilliseconds.clamp(20, 10000).toInt());

  // One presentation deadline and at most one decoded successor. A decoder
  // taking 8ms for a 40ms frame no longer stretches every frame to 48ms.
  void _queue() {
    _timer?.cancel();
    _timer = null;
    final codec = _codec;
    if (codec == null || !_active || !_want) return;
    final generation = _epoch;
    final terminal =
        _index >= codec.frameCount &&
        codec.repetitionCount >= 0 &&
        _loops >= codec.repetitionCount;
    _timer = Timer(_delay, () {
      if (!mounted || generation != _epoch || codec != _codec) return;
      _timer = null;
      if (!_want || !_active) {
        _active = false;
        setState(() {});
        return;
      }
      if (terminal) {
        _ended = true;
        _release(clear: false);
        setState(() {});
        return;
      }
      _presentNext();
    });
    if (terminal || _frameBusy || _nextFrame != null) return;
    if (_index >= codec.frameCount) {
      _index = 0;
      _loops++;
    }
    _frameBusy = true;
    unawaited(_decodeNext(codec, generation));
  }

  Future<void> _decodeNext(ui.Codec codec, int generation) async {
    try {
      final next = await codec.getNextFrame();
      if (!mounted || generation != _epoch || codec != _codec) {
        next.image.dispose();
        return;
      }
      _frameBusy = false;
      _nextFrame = next;
      // A late result can fill this deadline, never a different trip's.
      if (_timer == null) _presentNext();
    } catch (e) {
      if (mounted && generation == _epoch) {
        _release(clear: false);
        setState(() => _failure = e);
      }
    }
  }

  void _presentNext() {
    final next = _nextFrame;
    if (next == null || !_active || !_want) return;
    _nextFrame = null;
    _delay = _bounded(next.duration);
    _replace(next.image, _index++);
    _queue();
  }

  void _replace(ui.Image image, int displayedIndex) {
    final before = _frame;
    _paintedAt = null;
    _displayIndex = displayedIndex;
    _pixels.value = image;
    // Only arrival of the first actual pixel changes control availability.
    if (before == null && mounted) {
      setState(() {});
      final handoff = widget.openingGif;
      if (handoff?.value != null) {
        // New actual decoded pixels paint first; the seed is then released.
        // Revocation can independently clear it immediately before that frame.
        WidgetsBinding.instance.addPostFrameCallback((_) => handoff!.clear());
      }
    }
    if (before != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => before.dispose());
    }
    // Keep the original active-frame visibility observation, but do not
    // rebuild the complete GIF surface to do it.
    _schedule();
  }

  void _release({required bool clear}) {
    _epoch++;
    _timer?.cancel();
    _timer = null;
    _settle?.cancel();
    _settle = null;
    _active = false;
    _loading = false;
    _frameBusy = false;
    _nextFrame?.image.dispose();
    _nextFrame = null;
    if (clear) {
      _transferred = false;
      _tabExpiry?.cancel();
      _tabExpiry = null;
    }
    final codec = _codec;
    _codec = null;
    codec?.dispose();
    if (clear) {
      final old = _frame;
      _displayIndex = 0;
      _pixels.value = null;
      old?.dispose();
    }
  }

  void _toggle() {
    if (_singleFrame && _failure == null) return;
    if (_manualPending) {
      // Stop the real pending decode generation, but keep the already
      // authorized static image. A late codec/frame cannot restart it.
      _manual = false;
      _paused = true;
      _release(clear: false);
      setState(() {});
      _schedule();
      return;
    }
    if (_failure != null) {
      _failure = null;
      _release(clear: true);
      _manual = true;
      _paused = false;
      _ended = false;
    } else if (_active) {
      _manual = false;
      _paused = true;
      _active = false;
      _timer?.cancel();
      _timer = null;
    } else {
      _manual = true;
      _paused = false;
      if (_ended) {
        _ended = false;
        _restartFromBeginning = true;
        _release(clear: false);
      }
    }
    if (_manual && !_paused) _startManual();
    setState(() {});
    _schedule();
  }

  @override
  void dispose() {
    _capture?.unbind(this);
    widget.authorization?.removeListener(_authorizationChanged);
    WidgetsBinding.instance.removeObserver(this);
    MediaPlaybackPreferences.loaded.removeListener(_schedule);
    MediaPlaybackPreferences.dataSaver.removeListener(_schedule);
    _pullMotion?.removeListener(_schedule);
    _geometryEvents?.removeListener(_schedule);
    for (final p in _scrolls) p.removeListener(_schedule);
    for (final a in _routes) a.removeStatusListener(_routeChanged);
    _release(clear: true);
    _pixels.dispose();
    super.dispose();
  }

  Widget _tapControl(Widget child) {
    Widget target = child;
    if (widget.viewerBottomInset != null) {
      // The photo canvas also recognizes double-tap to zoom. An ordinary
      // nested InkWell's passive tap can be held in that arena for the 300ms
      // double-tap interval even after its button was actually released.
      // This is an explicit play/pause control, not a zoom surface. Accept
      // each completed primary tap immediately; a moved/cancelled pointer
      // still rejects and remains eligible for the viewer's real gestures.
      target = RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        gestures: <Type, GestureRecognizerFactory>{
          SerialTapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<SerialTapGestureRecognizer>(
                () => SerialTapGestureRecognizer(
                  allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
                ),
                (recognizer) => recognizer.onSerialTapUp = (_) => _toggle(),
              ),
        },
        child: child,
      );
    }
    return InkWell(
      onTap: _toggle,
      borderRadius: BorderRadius.circular(17),
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      // Keep the original InkWell keyboard/focus/Semantics behavior. For a
      // pointer tap the inner SerialTap wins explicitly; the other arena
      // members reject, so the playback command cannot dispatch twice.
      child: target,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_allowed) return const SizedBox.expand();
    if (_gif == false) return widget.fallback;
    _schedule();
    // The covered owner hands off its timer, not an explicit Pause command.
    // Keep its glyph still while the two surfaces are blended.
    final playing = _active || (_transferred && !_routeCurrent);
    final label = _failure != null
        ? '重试 GIF'
        : playing
        ? '暂停 GIF'
        : _manualPending
        ? '取消播放 GIF'
        : '播放 GIF';
    Widget content(double right, double bottom) => Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: widget.viewerBottomInset == null
              ? Theme.of(context).colorScheme.surfaceContainerHighest
              : Colors.transparent,
        ),
        RepaintBoundary(
          child: ValueListenableBuilder<ui.Image?>(
            valueListenable: _pixels,
            builder: (_, frame, __) {
              if (frame != null) {
                return RawImage(
                  image: frame,
                  fit: widget.fit,
                  filterQuality: FilterQuality.low,
                );
              }
              final placeholder =
                  (_failure == null ? widget.loadingPlaceholder : null) ??
                  const SizedBox.expand();
              final handoff = widget.openingGif;
              if (handoff == null ||
                  (!_gate && !_leavingViewer) ||
                  !_foreground ||
                  _failure != null)
                return placeholder;
              return ValueListenableBuilder<ui.Image?>(
                valueListenable: handoff,
                builder: (_, preview, __) => preview == null
                    ? placeholder
                    : RawImage(
                        key: const Key('forum-gif-opening-frame'),
                        image: preview,
                        fit: widget.fit,
                        filterQuality: FilterQuality.low,
                      ),
              );
            },
          ),
        ),
        if (_failure != null)
          Center(
            child:
                widget.errorBuilder?.call(context, _failure!, null) ??
                const Icon(Icons.broken_image_outlined),
          ),
        if (widget.showControls &&
            _gif == true &&
            (!_singleFrame || _failure != null) &&
            (_frame != null || _failure != null || _manualPending))
          Positioned(
            right: right,
            bottom: bottom,
            child: Semantics(
              button: true,
              label: label,
              onTap: _toggle,
              excludeSemantics: true,
              child: Tooltip(
                message: label,
                excludeFromSemantics: true,
                child: Material(
                  color: Colors.transparent,
                  child: _tapControl(
                    ShellContact(
                      tint: Colors.white.withValues(alpha: .17),
                      radius: 17,
                      feedbackInsets: const EdgeInsets.symmetric(vertical: 8),
                      paintInkOverChild: true,
                      child: SizedBox(
                        height: 48,
                        child: Center(
                          child: Container(
                            height: 32,
                            padding: const EdgeInsets.symmetric(horizontal: 9),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(17),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'GIF',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                MediaStateGlyph(
                                  _failure != null
                                      ? Icons.refresh
                                      : playing
                                      ? Icons.pause
                                      : _manualPending
                                      ? Icons.close_rounded
                                      : Icons.play_arrow,
                                  key: const Key('forum-gif-state-glyph'),
                                  color: Colors.white,
                                  size: 17,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    final inset = widget.viewerBottomInset;
    if (inset == null) return content(8, 8);
    // Tie the existing button to the actual contained frame, not the full
    // screen viewport where it used to overlap the share action. When there
    // is real unused space below a landscape image, keep its pixels entirely
    // uncovered. For tall images place the same 48dp target inside its lower
    // edge but never across the real post toolbar or filmstrip.
    return LayoutBuilder(
      builder: (_, bounds) {
        if (!bounds.hasBoundedWidth || !bounds.hasBoundedHeight) {
          return content(8, inset);
        }
        final size = bounds.biggest;
        final current = _frame ?? widget.openingGif?.value;
        final media = current == null
            ? Offset.zero & size
            : Alignment.center.inscribe(
                applyBoxFit(
                  widget.fit,
                  Size(current.width.toDouble(), current.height.toDouble()),
                  size,
                ).destination,
                Offset.zero & size,
              );
        final maxBottom = math.max(8.0, size.height - 48);
        final reserve = inset.clamp(8.0, maxBottom).toDouble();
        final below = size.height - reserve - media.bottom;
        final bottom =
            (below >= 56
                    ? size.height - media.bottom - 56
                    : math.max(reserve, size.height - media.bottom + 8))
                .clamp(8.0, maxBottom)
                .toDouble();
        final right = math
            .max(8.0, size.width - media.right + 8)
            .clamp(8.0, math.max(8.0, size.width - 48))
            .toDouble();
        return content(right, bottom);
      },
    );
  }
}

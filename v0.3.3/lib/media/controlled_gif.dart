import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/media/media_preferences.dart';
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
    this.animate = true,
    this.showControls = true,
  });
  final String source;
  final bool asset, animate, showControls;
  final BoxFit fit;
  final ui.TargetImageSize Function(int, int) decodeSize;
  final Widget fallback;
  final ImageErrorWidgetBuilder? errorBuilder;
  final Widget? loadingPlaceholder;
  @override
  State<ControlledGifPhoto> createState() => _GifState();
}

class _GifState extends State<ControlledGifPhoto> with WidgetsBindingObserver {
  static final _known = <String, bool>{};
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
  double _fraction = 0;
  int _epoch = 0, _loops = 0, _index = 0;
  ui.Codec? _codec;
  // A decoded GIF advances only its image leaf. Controls and semantics keep
  // their existing widget identities during steady playback.
  final _pixels = ValueNotifier<ui.Image?>(null);
  ui.Image? get _frame => _pixels.value;
  bool _hasDecodedOnce = false, _resumeVisible = false;
  ValueListenable<double>? _pullMotion;
  Object? _failure;
  Duration _delay = const Duration(milliseconds: 100);
  Timer? _timer, _settle;
  final _scrolls = <ScrollPosition>{};
  final _routes = <Animation<double>>{};
  String get _key => '${widget.asset}:${widget.source}';
  bool get _visible => mounted && _gate && _foreground && _fraction > .02;
  bool get _want =>
      widget.animate &&
      _visible &&
      !_paused &&
      !_ended &&
      (_manual || !_reduce && MediaPlaybackPreferences.allowsAutoplay) &&
      _fraction >= (_manual ? .05 : (_active ? .45 : .60));
  bool get _staticMode =>
      !widget.animate ||
      !_manual && (_reduce || !MediaPlaybackPreferences.allowsAutoplay);
  @override
  void initState() {
    super.initState();
    _gif = _known[_key];
    WidgetsBinding.instance.addObserver(this);
    MediaPlaybackPreferences.loaded.addListener(_schedule);
    MediaPlaybackPreferences.dataSaver.addListener(_schedule);
    unawaited(MediaPlaybackPreferences.ensureLoaded());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pull = PullMotionScope.maybeOf(context);
    if (!identical(_pullMotion, pull)) {
      _pullMotion?.removeListener(_schedule);
      _pullMotion = pull;
      pull?.addListener(_schedule);
    }
    final previousGate = _gate;
    _gate = TickerMode.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    // A known mounted source returning to the current route need not wait
    // another settling delay once sufficiently visible. No hidden pixels or
    // codec survive coverage; only this non-pixel fact is retained.
    if (!previousGate && _gate && _hasDecodedOnce && _foreground) {
      _resumeVisible = true;
    }
    _reduce = MediaQuery.disableAnimationsOf(context);
    final life = WidgetsBinding.instance.lifecycleState;
    _foreground = life == null || life == AppLifecycleState.resumed;
    final route = ModalRoute.of(context), found = <ScrollPosition>{};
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
    if (!_gate || !_foreground) _release(clear: true);
    _schedule();
  }

  @override
  void didUpdateWidget(ControlledGifPhoto old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source || old.asset != widget.asset) {
      _release(clear: true);
      _gif = _known[_key];
      _probeBusy = false;
      _failure = null;
      _hasDecodedOnce = false;
      _resumeVisible = false;
      _manual = false;
      _paused = false;
      _ended = false;
    }
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    _foreground = s == AppLifecycleState.resumed;
    if (!_foreground) {
      _resumeVisible = false;
      _release(clear: true);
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

  void _measure() {
    final box = context.findRenderObject();
    var fraction = 0.0;
    if (_gate &&
        _foreground &&
        _routes.every((a) => !a.isAnimating) &&
        box is RenderBox &&
        box.attached &&
        box.hasSize &&
        !box.size.isEmpty) {
      final view = View.of(context);
      var clip = Offset.zero & (view.physicalSize / view.devicePixelRatio);
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(null),
        box.paintBounds,
      );
      RenderObject? a = box.parent;
      while (a != null) {
        if (a is RenderAbstractViewport || a is RenderClipRect)
          clip = clip.intersect(
            MatrixUtils.transformRect(a.getTransformTo(null), a.paintBounds),
          );
        a = a.parent;
      }
      final seen = rect.intersect(clip);
      if (rect.isFinite && !rect.isEmpty && !seen.isEmpty)
        fraction = (seen.width * seen.height / (rect.width * rect.height))
            .clamp(0, 1)
            .toDouble();
    }
    _fraction = fraction;
    if (!_visible) {
      final changed =
          _active ||
          _codec != null ||
          _frame != null ||
          _loading ||
          _settle != null;
      _manual = false;
      if (changed) {
        _release(clear: true);
        setState(() {});
      }
      return;
    }
    if (_gif == null && !_probeBusy) {
      unawaited(_probe());
      return;
    }
    if (_gif != true || _failure != null) return;
    if (!_want && _active) {
      _timer?.cancel();
      _timer = null;
      _active = false;
      if (_staticMode) _release(clear: false);
      setState(() {});
    }
    if (_frame == null || _want) {
      if (_codec == null && !_loading && _settle == null) {
        if (_resumeVisible && _fraction >= .60) {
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

  Future<void> _probe() async {
    _probeBusy = true;
    final key = _key;
    try {
      final bytes = widget.asset
          ? (await rootBundle.load(widget.source)).buffer.asUint8List()
          : await File(widget.source).openRead(0, 6).first;
      if (!mounted || key != _key) return;
      final yes =
          bytes.length >= 6 &&
          bytes[0] == 71 &&
          bytes[1] == 73 &&
          bytes[2] == 70 &&
          bytes[3] == 56 &&
          (bytes[4] == 55 || bytes[4] == 57) &&
          bytes[5] == 97;
      _known[key] = yes;
      if (_known.length > 128) _known.remove(_known.keys.first);
      setState(() => _gif = yes);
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
      final bytes = widget.asset
          ? (await rootBundle.load(widget.source)).buffer.asUint8List()
          : await File(widget.source).readAsBytes();
      if (bytes.length > 12 * 1024 * 1024) throw StateError('GIF too large');
      if (!mounted || !_visible || generation != _epoch) return;
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      if (!mounted || !_visible || generation != _epoch) {
        buffer.dispose();
        return;
      }
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: widget.decodeSize,
      );
      if (!mounted || !_visible || generation != _epoch) {
        codec.dispose();
        return;
      }
      _codec = codec;
      _loops = 0;
      _index = 0;
      final first = await codec.getNextFrame();
      if (!mounted || !_visible || generation != _epoch) {
        first.image.dispose();
        return;
      }
      _hasDecodedOnce = true;
      _delay = _bounded(first.duration);
      _replace(first.image);
      _index = 1;
      _active = _want && codec.frameCount > 1;
      if (_active)
        _queue();
      else if (_staticMode) {
        codec.dispose();
        _codec = null;
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted && generation == _epoch) {
        _release(clear: false);
        setState(() => _failure = e);
      }
    } finally {
      if (generation == _epoch) _loading = false;
    }
  }

  Duration _bounded(Duration v) =>
      Duration(milliseconds: v.inMilliseconds.clamp(20, 10000).toInt());
  void _queue() {
    _timer?.cancel();
    _timer = null;
    final codec = _codec;
    if (codec == null || !_active || !_want || _frameBusy) return;
    final generation = _epoch;
    _timer = Timer(_delay, () async {
      _timer = null;
      if (!_want || generation != _epoch || _codec != codec) {
        _active = false;
        if (mounted) setState(() {});
        return;
      }
      if (_index >= codec.frameCount) {
        if (codec.repetitionCount >= 0 && _loops >= codec.repetitionCount) {
          _active = false;
          _ended = true;
          if (mounted) setState(() {});
          return;
        }
        _index = 0;
        _loops++;
      }
      _frameBusy = true;
      try {
        final next = await codec.getNextFrame();
        if (generation == _epoch) _frameBusy = false;
        if (!mounted ||
            generation != _epoch ||
            !_visible ||
            !_active ||
            _codec != codec) {
          next.image.dispose();
          if (generation == _epoch && _codec == codec) {
            _index++;
            if (_active) _queue();
          }
          return;
        }
        _index++;
        _delay = _bounded(next.duration);
        _replace(next.image);
        _queue();
      } catch (e) {
        if (mounted && generation == _epoch) {
          _release(clear: false);
          setState(() => _failure = e);
        }
      }
    });
  }

  void _replace(ui.Image image) {
    final before = _frame;
    _pixels.value = image;
    // Only arrival of the first actual pixel changes control availability.
    if (before == null && mounted) setState(() {});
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
    final codec = _codec;
    _codec = null;
    codec?.dispose();
    if (clear) {
      final old = _frame;
      _pixels.value = null;
      old?.dispose();
    }
  }

  void _toggle() {
    if (_failure != null) {
      _failure = null;
      _release(clear: true);
      _manual = true;
      _paused = false;
      _ended = false;
    } else if (_active) {
      _paused = true;
      _active = false;
      _timer?.cancel();
      _timer = null;
    } else {
      _manual = true;
      _paused = false;
      if (_ended) {
        _ended = false;
        _release(clear: false);
      }
    }
    setState(() {});
    _schedule();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    MediaPlaybackPreferences.loaded.removeListener(_schedule);
    MediaPlaybackPreferences.dataSaver.removeListener(_schedule);
    _pullMotion?.removeListener(_schedule);
    for (final p in _scrolls) p.removeListener(_schedule);
    for (final a in _routes) a.removeStatusListener(_routeChanged);
    _release(clear: true);
    _pixels.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_gif == false) return widget.fallback;
    _schedule();
    final label = _failure != null
        ? '重试 GIF'
        : _active
        ? '暂停 GIF'
        : '播放 GIF';
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
        ),
        RepaintBoundary(
          child: ValueListenableBuilder<ui.Image?>(
            valueListenable: _pixels,
            builder: (_, frame, __) => frame == null
                ? (_failure == null ? widget.loadingPlaceholder : null) ??
                      const SizedBox.expand()
                : RawImage(
                    image: frame,
                    fit: widget.fit,
                    filterQuality: FilterQuality.low,
                  ),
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
            (_frame != null || _failure != null))
          Positioned(
            right: 8,
            bottom: 8,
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
                  child: InkWell(
                    onTap: _toggle,
                    borderRadius: BorderRadius.circular(17),
                    splashColor: Colors.transparent,
                    highlightColor: Colors.transparent,
                    child: ShellContact(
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
                                      : _active
                                      ? Icons.pause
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
  }
}

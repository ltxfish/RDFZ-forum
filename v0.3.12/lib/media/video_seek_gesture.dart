import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

/// Only a real accepted seek request can produce this feedback. The player's
/// own status/position continues to drive the progress bar.
typedef VideoSeekAck = ({Duration target, int deltaMs});

/// X's documented full-screen interaction: double-tap a side for a five
/// second skip; subsequent taps on that side continue seeking. The center
/// remains the immediate controls toggle. Nothing here owns a decoder.
class VideoSeekTapSurface extends StatefulWidget {
  const VideoSeekTapSurface({
    super.key,
    required this.onToggleChrome,
    required this.onSeek,
    required this.enabled,
    required this.reduced,
  });
  final VoidCallback onToggleChrome;
  final Future<VideoSeekAck?> Function(int direction, Duration? previousTarget)
  onSeek;
  final bool enabled, reduced;
  @override
  State<VideoSeekTapSurface> createState() => _VideoSeekTapSurfaceState();
}

class _VideoSeekTapSurfaceState extends State<VideoSeekTapSurface>
    with SingleTickerProviderStateMixin {
  late final AnimationController _visibility;
  Animation<double>? _routeAnimation;
  ValueListenable<bool>? _navigationGesture;
  bool _routeBlocked = false;
  bool get _enabled => widget.enabled && !_routeBlocked;

  @override
  void initState() {
    super.initState();
    _visibility = AnimationController(vsync: this);
  }

  bool get _routeLeaving =>
      _routeAnimation?.status == AnimationStatus.reverse ||
      _navigationGesture?.value == true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animation = ModalRoute.of(context)?.animation;
    if (!identical(_routeAnimation, animation)) {
      _routeAnimation?.removeStatusListener(_routeStatusChanged);
      _routeAnimation = animation;
      animation?.addStatusListener(_routeStatusChanged);
    }
    final gesture = Navigator.maybeOf(context)?.userGestureInProgressNotifier;
    if (!identical(_navigationGesture, gesture)) {
      _navigationGesture?.removeListener(_routeGateChanged);
      _navigationGesture = gesture;
      gesture?.addListener(_routeGateChanged);
    }
    final leaving = _routeLeaving;
    if (leaving && !_routeBlocked) _reset();
    _routeBlocked = leaving;
  }

  void _routeStatusChanged(AnimationStatus _) => _routeGateChanged();

  void _routeGateChanged() {
    if (!mounted) return;
    final leaving = _routeLeaving;
    if (leaving == _routeBlocked) return;
    // Pop/predictive back starts before ModalRoute inherited consumers all
    // rebuild. Retire pending marks and generations at that actual route
    // boundary, not after the reverse animation or a delayed player ACK.
    if (leaving) _reset();
    setState(() => _routeBlocked = leaving);
  }

  Timer? _single, _repeat, _hide;
  int _pendingSide = 0, _repeatSide = 0, _cueSide = 0;
  int _queued = 0, _serial = 0, _cueDelta = 0;
  bool _busy = false, _cuePending = false;
  Duration? _lastTarget;

  int _side(Offset where, double width) => where.dx < width * .4
      ? -1
      : where.dx > width * .6
      ? 1
      : 0;

  void _cancelSingle() {
    _single?.cancel();
    _single = null;
    _pendingSide = 0;
  }

  void _endRepeat() {
    _repeat?.cancel();
    _repeat = null;
    _repeatSide = 0;
    _queued = 0;
    _lastTarget = null;
  }

  void _armRepeat(int side) {
    if (_repeatSide != side) {
      _endRepeat();
      _repeatSide = side;
    }
    _repeat?.cancel();
    _repeat = Timer(const Duration(milliseconds: 780), _endRepeat);
  }

  void _toggle() {
    _cancelSingle();
    _endRepeat();
    widget.onToggleChrome();
  }

  void _onTap(SerialTapUpDetails tap, double width) {
    if (!_enabled) return;
    final side = _side(tap.localPosition, width);
    if (side == 0) {
      _toggle();
    } else if (side == _repeatSide ||
        (tap.count >= 2 && side == _pendingSide)) {
      _cancelSingle();
      _request(side);
    } else {
      _cancelSingle();
      _endRepeat();
      _pendingSide = side;
      // The first accepted up event acts immediately, not after a
      // double-tap timeout or an entrance animation. Only retain the
      // classification window; a second up performs the seek immediately,
      // without toggling chrome again.
      widget.onToggleChrome();
      _single = Timer(kDoubleTapTimeout, _cancelSingle);
    }
  }

  void _request(int side) {
    if (!_enabled) return;
    _armRepeat(side);
    if (_busy) {
      // A bounded serial queue, not many simultaneous native commands.
      if (_queued.abs() < 2) {
        _queued += side;
        _beginCue(side);
      }
      return;
    }
    unawaited(_seek(side));
  }

  Future<void> _seek(int side) async {
    final generation = _serial;
    final target = _repeatSide == side ? _lastTarget : null;
    _busy = true;
    _beginCue(side);
    VideoSeekAck? ack;
    try {
      ack = await widget.onSeek(side, target);
    } catch (_) {
      // The playback coordinator already handles decoder errors. No
      // success mark may be drawn for an exception or invalidated source.
    } finally {
      if (mounted && generation == _serial) _busy = false;
    }
    if (!mounted || generation != _serial || !_enabled) return;
    if (ack == null) {
      _endRepeat();
      _clearCue();
      return;
    }
    if (_repeatSide == side) {
      _lastTarget = ack.target;
      _armRepeat(side);
    }
    // If a later opposite-side request is already queued, don't paint
    // stale confirmation over its active pending direction. For repeated
    // requests retain only actual acknowledged deltas.
    if (_cueSide == side) _cueDelta += ack.deltaMs;
    if (_queued != 0 && _repeatSide != 0) {
      final direction = _queued.sign;
      _queued -= direction;
      unawaited(_seek(direction));
      return;
    }
    if (_cueSide != side || _cueDelta == 0) {
      _clearCue();
      return;
    }
    _confirmCue();
  }

  // The accepted gesture has reached the real player request (or its
  // bounded serial queue). Show a neutral directional mark on the very
  // next paint; no number, progress or success is inferred before ACK.
  void _beginCue(int side) {
    final keep = _cueSide == side && (_cuePending || _hide?.isActive == true);
    _hide?.cancel();
    _hide = null;
    setState(() {
      _cueSide = side;
      _cueDelta = keep ? _cueDelta : 0;
      _cuePending = true;
    });
    _visibility.stop();
    _visibility.value = widget.reduced ? 1 : .86;
  }

  void _clearCue() {
    _hide?.cancel();
    _hide = null;
    setState(() {
      _cueSide = 0;
      _cueDelta = 0;
      _cuePending = false;
    });
    _visibility.stop();
    _visibility.value = 0;
  }

  void _confirmCue() {
    setState(() => _cuePending = false);
    _hide?.cancel();
    if (widget.reduced) {
      _visibility.value = 1;
    } else {
      _visibility.animateTo(
        1,
        duration: const Duration(milliseconds: 115),
        curve: Curves.easeOutCubic,
      );
    }
    _hide = Timer(const Duration(milliseconds: 720), () {
      if (!mounted) return;
      if (widget.reduced) {
        _visibility.value = 0;
      } else {
        _visibility.animateBack(
          0,
          duration: const Duration(milliseconds: 165),
          curve: Curves.easeInCubic,
        );
      }
    });
  }

  void _reset() {
    _serial++;
    _busy = false;
    _cancelSingle();
    _endRepeat();
    _hide?.cancel();
    _hide = null;
    _cueSide = 0;
    _cueDelta = 0;
    _cuePending = false;
    _visibility.stop();
    _visibility.value = 0;
  }

  @override
  void didUpdateWidget(VideoSeekTapSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && oldWidget.enabled) _reset();
    if (widget.reduced && !oldWidget.reduced) {
      final target = _cuePending || _hide?.isActive == true ? 1.0 : 0.0;
      _visibility.stop();
      _visibility.value = target;
    }
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_routeStatusChanged);
    _navigationGesture?.removeListener(_routeGateChanged);
    _single?.cancel();
    _repeat?.cancel();
    _hide?.cancel();
    _visibility.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, bounds) {
        final width = bounds.maxWidth;
        return Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              button: true,
              label: '视频画面',
              onTap: _routeBlocked ? null : _toggle,
              customSemanticsActions: _enabled
                  ? {
                      const CustomSemanticsAction(label: '后退五秒'): () =>
                          _request(-1),
                      const CustomSemanticsAction(label: '前进五秒'): () =>
                          _request(1),
                    }
                  : null,
              child: _enabled
                  ? RawGestureDetector(
                      key: const Key('forum-video-seek-surface'),
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      gestures: {
                        SerialTapGestureRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                              SerialTapGestureRecognizer
                            >(
                              () => SerialTapGestureRecognizer(
                                allowedButtonsFilter: (buttons) =>
                                    buttons == kPrimaryButton,
                              ),
                              (recognizer) {
                                recognizer.onSerialTapUp = (tap) =>
                                    _onTap(tap, width);
                                recognizer.onSerialTapCancel = (_) {
                                  _cancelSingle();
                                  _endRepeat();
                                };
                              },
                            ),
                      },
                      child: const SizedBox.expand(),
                    )
                  : GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: _routeBlocked ? null : _toggle,
                      child: const SizedBox.expand(),
                    ),
            ),
            if (_cueSide != 0)
              IgnorePointer(
                child: Align(
                  alignment: Alignment(_cueSide * .62, 0),
                  child: AnimatedBuilder(
                    animation: _visibility,
                    child: _SkipInk(
                      side: _cueSide,
                      deltaMs: _cueDelta,
                      pending: _cuePending,
                    ),
                    builder: (_, child) {
                      final t = _visibility.value;
                      return t <= 0
                          ? const SizedBox.shrink()
                          : Transform.translate(
                              offset: Offset(-_cueSide * 7 * (1 - t), 0),
                              child: Opacity(opacity: t, child: child),
                            );
                    },
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SkipInk extends StatelessWidget {
  const _SkipInk({
    required this.side,
    required this.deltaMs,
    required this.pending,
  });
  final int side, deltaMs;
  final bool pending;
  @override
  Widget build(BuildContext context) {
    final sec = deltaMs.abs() / 1000;
    final time = sec == sec.roundToDouble()
        ? sec.toStringAsFixed(0)
        : sec.toStringAsFixed(1);
    final description = pending
        ? '正在定位视频'
        : '${side < 0 ? '后退' : '前进'} $time 秒';
    const textStyle = TextStyle(
      color: Colors.white,
      fontSize: 13,
      fontWeight: FontWeight.w600,
      height: 1.2,
    );
    final label = '${side < 0 ? '−' : '+'}$time秒';
    final lineLift = pending
        ? 0.0
        : (MediaQuery.textScalerOf(context).scale(13) * 1.2 + 2) / 2;
    return Semantics(
      key: Key(pending ? 'forum-video-seek-pending' : 'forum-video-skip-cue'),
      liveRegion: true,
      label: description,
      excludeSemantics: true,
      child: Transform.translate(
        offset: Offset(0, lineLift),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: pending ? .36 : .56),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CustomPaint(
                  size: const Size(28, 20),
                  painter: _SeekChevrons(side, pending: pending),
                ),
                if (!pending) ...[
                  const SizedBox(height: 2),
                  Text(label, style: textStyle),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Two round-ended strokes keep directional feedback readable against video,
// without inserting the rounded filled Material fast-forward glyph.
class _SeekChevrons extends CustomPainter {
  const _SeekChevrons(this.side, {required this.pending});
  final int side;
  final bool pending;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    if (side < 0) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final mid = size.height / 2;
    for (var i = 0; i < 2; i++) {
      final x = 5.0 + i * 10;
      paint.color = Colors.white.withValues(
        alpha: pending ? (i == 0 ? .45 : .78) : (i == 0 ? .55 : 1),
      );
      canvas.drawPath(
        Path()
          ..moveTo(x, mid - 5.5)
          ..lineTo(x + 6, mid)
          ..lineTo(x, mid + 5.5),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SeekChevrons oldDelegate) =>
      oldDelegate.side != side || oldDelegate.pending != pending;
}

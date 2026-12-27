// A brief, causally tied indication of an actually newly displayed record.
// No sequence on initial load or recycling, no per-row controller, no image
// snapshot, no group opacity, and never any old post content in this clock.
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';

/// Owns at most three finite paint signals, from one lazily allocated ticker.
/// A signal never restarts after it has reached one. A lazy row which mounts
/// after the cue ended is ordinary content, not a second entrance animation.
class FeedArrivalClock {
  FeedArrivalClock(this._vsync);
  final TickerProvider _vsync;
  static const maxActive = 3;
  static const duration = Duration(milliseconds: 224);
  static const _stagger = Duration(milliseconds: 20);
  final _active = <String, _Arrival>{};
  Ticker? _ticker;
  Duration _elapsed = Duration.zero;

  bool get running => _ticker?.isActive ?? false;
  int get activeCount => _active.length;

  ValueListenable<double>? signalFor(String id) => _active[id]?.signal;

  void announce(Iterable<String> ids) {
    var rank = 0;
    for (final id in ids.take(maxActive)) {
      if (_active.containsKey(id)) continue;
      while (_active.length >= maxActive) {
        _active.remove(_active.keys.first)!.signal.value = 1;
      }
      _active[id] = _Arrival(_elapsed + _stagger * rank);
      rank++;
    }
    if (rank == 0 || running) return;
    _ticker ??= _vsync.createTicker(_tick);
    _ticker!.start();
  }

  void _tick(Duration elapsed) {
    _elapsed = elapsed;
    final complete = <String>[];
    for (final entry in _active.entries) {
      final item = entry.value;
      final p =
          ((elapsed - item.start).inMicroseconds / duration.inMicroseconds)
              .clamp(0.0, 1.0)
              .toDouble();
      item.signal.value = p;
      if (p >= 1) complete.add(entry.key);
    }
    for (final id in complete) {
      _active.remove(id);
    }
    if (_active.isEmpty) _stop();
  }

  void _stop() {
    if (running) _ticker!.stop(canceled: false);
    _elapsed = Duration.zero;
  }

  /// Cancel to the real, settled row rather than preserving old imagery.
  /// Signals remain valid for attached render objects; they never tick again.
  void cancel() {
    for (final item in _active.values) {
      item.signal.value = 1;
    }
    _active.clear();
    _stop();
  }

  void dispose() {
    cancel();
    _ticker?.dispose();
  }
}

class _Arrival {
  _Arrival(this.start);
  final Duration start;
  final ValueNotifier<double> signal = ValueNotifier(0);
}

/// Paint-only movement of the *decorative* avatar visual inside its original
/// target. The owner's 48dp InkWell, semantics bounds, text and player remain
/// unchanged. This small isolated paint boundary is used only by newly
/// displayed rows, never wrapped around all idle list items.
class FeedArrivalAvatar extends SingleChildRenderObjectWidget {
  const FeedArrivalAvatar({
    super.key,
    required this.signal,
    required this.color,
    required this.avatarSize,
    required super.child,
  });

  final ValueListenable<double> signal;
  final Color color;
  final double avatarSize;

  @override
  RenderFeedArrivalAvatar createRenderObject(BuildContext context) =>
      RenderFeedArrivalAvatar(signal, color, avatarSize);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderFeedArrivalAvatar renderObject,
  ) => renderObject.update(signal, color, avatarSize);
}

class RenderFeedArrivalAvatar extends RenderProxyBox {
  RenderFeedArrivalAvatar(this._signal, this._color, this._avatarSize);

  ValueListenable<double> _signal;
  Color _color;
  double _avatarSize;

  @override
  bool get isRepaintBoundary => true;

  double get progress => _signal.value.clamp(0.0, 1.0).toDouble();
  double get visualShift {
    if (!hasSize) return 0;
    final travel = math.min(
      3.0,
      math.max(0.0, (size.shortestSide - _avatarSize) / 4),
    );
    return travel * (1 - Curves.easeOutCubic.transform(progress));
  }

  double get inkAlpha => math.sin(math.pi * progress).clamp(0.0, 1.0) * .70;
  int debugPaints = 0;

  void update(ValueListenable<double> signal, Color color, double avatarSize) {
    if (!identical(signal, _signal)) {
      if (attached) _signal.removeListener(markNeedsPaint);
      _signal = signal;
      if (attached) _signal.addListener(markNeedsPaint);
      markNeedsPaint();
    }
    if (color != _color || avatarSize != _avatarSize) {
      _color = color;
      _avatarSize = avatarSize;
      markNeedsPaint();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _signal.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _signal.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    assert(() {
      debugPaints++;
      return true;
    }());
    final p = progress;
    final shift = Offset(0, visualShift);
    if (inkAlpha > .001) {
      // Two open, round-ended arcs derived from the established campus ink
      // angle. Paint direct alpha on the stroke, not on a child subtree.
      final radius = math.min(
        _avatarSize / 2 + 1.5 + 2.0 * p,
        size.shortestSide / 2 - visualShift - 1.2,
      );
      if (radius > 0) {
        final rect = Rect.fromCircle(
          center: offset + size.center(Offset.zero) + shift,
          radius: radius,
        );
        final sweep =
            (0.22 + 0.60 * Curves.easeOutCubic.transform(p)) * math.pi;
        final turn = p * .40;
        final tilt = CampusShape.inkAngleDegrees * math.pi / 180;
        final ink = Paint()
          ..color = _color.withValues(alpha: inkAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = CampusShape.iconStroke
          ..strokeCap = StrokeCap.round;
        context.canvas.drawArc(
          rect,
          -math.pi + turn - tilt / 3,
          sweep,
          false,
          ink,
        );
        context.canvas.drawArc(
          rect,
          turn + tilt / 2,
          sweep / CampusShape.inkLongToShort,
          false,
          ink,
        );
      }
    }
    // Hit testing uses the real unchanged 48dp target, not this 3dp visual
    // shift. The decorative child is already excluded by its owner semantics.
    super.paint(context, offset + shift);
  }
}

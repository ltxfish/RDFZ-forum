import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:tweaxy/util/format.dart' as fmt;
import 'package:tweaxy/widgets/x_icons.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';

/// One continuous visual coordinate for both directions of liking/saving.
/// Idle feed rows allocate no animation controller. An interrupted motion
/// retargets the live spring position/velocity; a real like may add one
/// short, local paint-only burst driven by that same spring clock.
class ReactionGlyph extends StatefulWidget {
  const ReactionGlyph({
    super.key,
    required this.active,
    required this.bookmark,
    required this.size,
    required this.neutral,
    required this.accent,
    this.cueActive,
    this.confirmedReceipt,
  });
  final bool active, bookmark;

  /// Optional actual store projection for the like cue. An optimistic tile
  /// may show contact/shape feedback before its authoritative local record
  /// changes. This does not claim that a disk or network save has completed.
  /// Direct store-backed glyphs use [active] for both.
  final bool? cueActive;

  /// For server-backed projections. A monotonically new accepted local
  /// mutation receipt is necessary for the celebratory cue; a remote update
  /// can still change the shape/count quietly. Initial mount never cues.
  final int? confirmedReceipt;
  final double size;
  final Color neutral, accent;

  @override
  State<ReactionGlyph> createState() => _ReactionGlyphState();
}

class _ReactionGlyphState extends State<ReactionGlyph>
    with SingleTickerProviderStateMixin {
  AnimationController? _spring;
  bool _reduced = false, _motionAllowed = true;
  bool _burst = false;
  Duration _burstStart = Duration.zero;
  double get _value => _spring?.value ?? (widget.active ? 1 : 0);

  void _clearBurst() {
    if (!_burst) return;
    _burst = false;
    _spring?.removeListener(_checkBurst);
  }

  void _endBurst() {
    if (!_burst) return;
    _clearBurst();
    // At most one local glyph rebuild at the cue's endpoint, never a
    // feed/row rebuild on animation frames.
    if (mounted) setState(() {});
  }

  void _checkBurst() {
    final c = _spring;
    if (!_burst || c == null) return;
    final elapsed = c.lastElapsedDuration;
    if (!c.isAnimating ||
        (elapsed != null &&
            elapsed - _burstStart >= LikeBurstPainter.duration)) {
      _endBurst();
    }
  }

  AnimationController _makeSpring(bool oldActive) {
    final c = AnimationController.unbounded(
      vsync: this,
      value: oldActive ? 1 : 0,
    );
    // A short reverse/re-like spring may hit its endpoint before the
    // decorative cue's limit. Never leave a blank active overlay behind.
    c.addStatusListener((_) {
      if (!c.isAnimating) _endBurst();
    });
    return c;
  }

  bool _visibleForMotion() =>
      !_reduced &&
      TickerMode.of(context) &&
      (ModalRoute.isCurrentOf(context) ?? true);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    // Untouched feed rows must not all subscribe to route/visibility
    // changes. Only a glyph that has actually animated needs that owner.
    _motionAllowed = !_reduced && (_spring == null || _visibleForMotion());
    if (!_motionAllowed) {
      _clearBurst();
      _spring?.stop();
      _spring?.value = widget.active ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(ReactionGlyph old) {
    super.didUpdateWidget(old);
    final wasProjected = old.cueActive ?? old.active;
    final projected = widget.cueActive ?? widget.active;
    final acceptedCue = widget.confirmedReceipt != null
        ? widget.confirmedReceipt! > (old.confirmedReceipt ?? 0)
        : !wasProjected && projected;
    if (_spring != null ||
        old.active != widget.active ||
        wasProjected != projected) {
      _motionAllowed = _visibleForMotion();
    }
    if (!_motionAllowed || widget.bookmark || !widget.active || !projected) {
      _clearBurst();
    }
    if (old.active != widget.active) {
      _clearBurst();
      final target = widget.active ? 1.0 : 0.0;
      if (!_motionAllowed) {
        _spring?.stop();
        _spring?.value = target;
        return;
      }
      final c = _spring ??= _makeSpring(old.active);
      final velocity = c.velocity.clamp(-12.0, 12.0);
      c.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 294, damping: 25),
          c.value,
          target,
          velocity,
          tolerance: const Tolerance(distance: .003, velocity: .02),
          snapToEnd: true,
        ),
      );
    }
    // Only an actual inactive → active local-store edge, not touch down,
    // initial mount, a recycled liked row, bookmark, or an optimistic state
    // that the store rejected. A rapid unlike first cancels any active cue.
    final c = _spring;
    if (!widget.bookmark &&
        widget.active &&
        acceptedCue &&
        projected &&
        _motionAllowed &&
        c != null &&
        c.isAnimating) {
      _clearBurst();
      _burstStart = c.lastElapsedDuration ?? Duration.zero;
      _burst = true;
      c.addListener(_checkBurst);
    }
  }

  @override
  void dispose() {
    _clearBurst();
    _spring?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glyph = RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(
          key: ValueKey(
            widget.bookmark ? 'bookmark-reaction' : 'heart-reaction',
          ),
          painter: ReactionShapePainter(
            position: _spring,
            restingProgress: _value,
            bookmark: widget.bookmark,
            neutral: widget.neutral,
            accent: widget.accent,
            reduced: _reduced,
          ),
        ),
      ),
    );
    if (!_burst || _spring == null) return glyph;
    // A real, bounded paint surface larger than the tiny icon. Positioned
    // children do not change the original icon/counter/48dp action geometry.
    // This additional layer exists ONLY for the finite successful-like cue.
    const padding = 9.0;
    return SizedBox.square(
      dimension: widget.size,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: -padding,
            top: -padding,
            width: widget.size + padding * 2,
            height: widget.size + padding * 2,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: RepaintBoundary(
                  child: CustomPaint(
                    key: const ValueKey('like-burst'),
                    painter: LikeBurstPainter(
                      clock: _spring!,
                      startedAt: _burstStart,
                      iconSize: widget.size,
                      ink: widget.accent,
                    ),
                  ),
                ),
              ),
            ),
          ),
          glyph,
        ],
      ),
    );
  }
}

/// Original campus ink: four asymmetric pinpoints/strokes, released only after
/// the heart begins its own shape movement. The fan stays above/left of the
/// contour rather than making an equal radial firework or dyeing the number.
/// Draw direct colour/alpha on one small canvas. No bitmaps, randomness,
/// masks, opacity layers, saveLayer, second ticker, or queued particles.
class LikeBurstPainter extends CustomPainter {
  LikeBurstPainter({
    required this.clock,
    required this.startedAt,
    required this.iconSize,
    required this.ink,
  }) : super(repaint: clock);

  static const duration = Duration(milliseconds: 205);
  static const _directions = [
    Offset(-.84, -.54),
    Offset(-.30, -.95),
    Offset(.26, -.97),
    Offset(-.72, .69),
  ];
  static const _lengths = [1.8, 0.0, 2.4, 0.0];
  static const _travel = [3.2, 2.0, 4.3, 2.6];
  static const particleLimit = 4;
  final AnimationController clock;
  final Duration startedAt;
  final double iconSize;
  final Color ink;
  int debugPaints = 0;

  double get progress {
    if (!clock.isAnimating) return 1;
    final age = (clock.lastElapsedDuration ?? startedAt) - startedAt;
    return (age.inMicroseconds / duration.inMicroseconds).clamp(0.0, 1.0);
  }

  double get inkAlpha {
    final p = progress;
    final wake = ((p - .08) / .16).clamp(0.0, 1.0);
    return wake * math.pow(1 - p, 1.45).toDouble() * .90;
  }

  int get visibleParticles => inkAlpha > .001 ? particleLimit : 0;

  @override
  void paint(Canvas canvas, Size size) {
    assert(() {
      debugPaints++;
      return true;
    }());
    final alpha = inkAlpha;
    if (alpha <= .001) return;
    final p = progress;
    final travel = Curves.easeOutCubic.transform(
      ((p - .08) / .92).clamp(0.0, 1.0),
    );
    final center = size.center(Offset.zero);
    final unit = (iconSize / 20).clamp(.8, 1.2);
    final start = iconSize * .48;
    final brush = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < _directions.length; i++) {
      final ray = _directions[i];
      final distance = math.min(
        start + _travel[i] * travel * unit,
        size.shortestSide / 2 - 2.1,
      );
      final at = center + ray * distance;
      brush.color = ink.withValues(alpha: alpha * ink.a * (i == 1 ? .72 : .95));
      if (_lengths[i] > 0) {
        brush
          ..style = PaintingStyle.stroke
          ..strokeWidth = (i == 0 ? 1.05 : .86) * unit;
        final dash = _lengths[i] * (1 - .32 * p) * unit;
        canvas.drawLine(at - ray * (dash / 2), at + ray * (dash / 2), brush);
      } else {
        brush.style = PaintingStyle.fill;
        canvas.drawCircle(
          at,
          (i == 1 ? .68 : .91) * (1 - .26 * p) * unit,
          brush,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant LikeBurstPainter old) =>
      old.clock != clock ||
      old.startedAt != startedAt ||
      old.iconSize != iconSize ||
      old.ink != ink;
}

class ReactionShapePainter extends CustomPainter {
  ReactionShapePainter({
    required this.position,
    required this.restingProgress,
    required this.bookmark,
    required this.neutral,
    required this.accent,
    required this.reduced,
  }) : super(repaint: position);

  final Animation<double>? position;
  final double restingProgress;
  final bool bookmark, reduced;
  final Color neutral, accent;

  /// Inspect the exact visual progress in widget tests rather than wait for
  /// an icon-type swap. Shares the original project's icon geometry.
  double get progress => (position?.value ?? restingProgress).clamp(0.0, 1.0);
  double get scale {
    if (reduced) return 1;
    final raw = position?.value ?? restingProgress;
    return 1 +
        math.sin(math.pi * progress) * .075 +
        (raw - progress).clamp(-.10, .10) * .4;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress;
    final outline = bookmark ? XIcons.bookmark : XIcons.heart;
    final filled = bookmark ? XIcons.bookmarkFilled : XIcons.heartFilled;
    final stroke = CampusShape.iconStroke * size.shortestSide / 20;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale, scale);
    canvas.translate(-size.width / 2, -size.height / 2);
    // The icon remains the same recognizable contour throughout. Keep
    // its line almost intact until the last few frames of filling; an
    // unfilled heart must not disappear while the ink is still moving.
    final edgeColor = Color.lerp(neutral, accent, p)!;
    final outlineAlpha = 1 - ((p - .80) / .20).clamp(0.0, 1.0);
    if (outlineAlpha > .001) {
      XIconPainter(
        outline,
        color: edgeColor.withValues(alpha: outlineAlpha),
        strokeWidth: stroke,
      ).paint(canvas, size);
    }
    if (p > 0) {
      canvas.save();
      if (p < 1) {
        // A single shallow, rounded slant inspired by the original 人
        // mark's 117:162 stroke inclination. It replaces the hard horizontal
        // seam. Endpoint geometry remains exact; reverse is the same path.
        final h = size.height;
        final w = size.width;
        final swing = math.sin(math.pi * p) * h * .13;
        final top = h * (bookmark ? 3 / 24 : 3.6 / 24);
        final bottom = h * (bookmark ? 21 / 24 : 20.6 / 24);
        final y = bookmark
            ? top + (bottom - top) * p
            : bottom - (bottom - top) * p;
        final lean = math.cos(CampusShape.inkAngleDegrees * math.pi / 180);
        final left = y - swing * lean;
        final right = y + swing * lean;
        final boundary = Path()
          ..moveTo(0, left)
          ..cubicTo(
            w * .33,
            left + swing * .12,
            w * .67,
            right - swing * .12,
            w,
            right,
          );
        if (bookmark) {
          boundary
            ..lineTo(w, -1)
            ..lineTo(0, -1)
            ..close();
        } else {
          boundary
            ..lineTo(w, h + 1)
            ..lineTo(0, h + 1)
            ..close();
        }
        canvas.clipPath(boundary, doAntiAlias: true);
      }
      XIconPainter(
        filled,
        color: accent,
        strokeWidth: stroke,
      ).paint(canvas, size);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant ReactionShapePainter old) =>
      old.position != position ||
      old.restingProgress != restingProgress ||
      old.bookmark != bookmark ||
      old.neutral != neutral ||
      old.accent != accent ||
      old.reduced != reduced;
}

/// A single continuous numeric coordinate, moving in the correct direction.
/// Fast successive +/- reactions reverse the same counter without an outgoing
/// stack of stale entries. Larger, nonlocal count changes simply resolve.
class ReactionCount extends StatefulWidget {
  const ReactionCount({super.key, required this.count, required this.style});
  final int count;
  final TextStyle style;

  @override
  State<ReactionCount> createState() => _ReactionCountState();
}

class _ReactionCountState extends State<ReactionCount>
    with SingleTickerProviderStateMixin {
  AnimationController? _roll;
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced && _roll != null) {
      _roll!.stop();
      _roll!.value = widget.count.toDouble();
    }
  }

  @override
  void didUpdateWidget(ReactionCount old) {
    super.didUpdateWidget(old);
    if (old.count == widget.count) return;
    final n = widget.count.toDouble();
    if (_reduced ||
        (widget.count - old.count).abs() > 1 ||
        fmt.xCount(widget.count) == fmt.xCount(old.count)) {
      _roll?.value = n;
      return;
    }
    final c = _roll ??= AnimationController.unbounded(
      vsync: this,
      value: old.count.toDouble(),
    );
    c.animateTo(
      n,
      duration: const Duration(milliseconds: 165),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _roll?.dispose();
    super.dispose();
  }

  Widget _text(int n) => Text(
    fmt.xCount(n),
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
    style: widget.style,
  );

  Widget _rolling(double value) {
    final lo = value.floor();
    final f = value - lo;
    final hi = lo + 1;
    if (f.abs() < .00001) return _text(lo);
    // A single continuous drum. Two clipped faces abut at exactly one
    // moving edge. Unlike translucent short translations, two numerals can
    // never ghost onto the same line of pixels; reverse uses this same value.
    return ClipRect(
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          FractionalTranslation(
            translation: Offset(0, -f),
            child: ClipRect(child: _text(lo)),
          ),
          FractionalTranslation(
            translation: Offset(0, 1 - f),
            child: ClipRect(child: _text(hi)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: _roll == null || _reduced
        ? _text(widget.count)
        : AnimatedBuilder(
            animation: _roll!,
            builder: (_, __) => _rolling(_roll!.value),
          ),
  );
}

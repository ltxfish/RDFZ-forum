import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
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
    this.trailingCount = false,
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

  /// Adjacent real number lives to the trailing side of the heart.
  final bool trailingCount;
  final double size;
  final Color neutral, accent;

  @override
  State<ReactionGlyph> createState() => _ReactionGlyphState();
}

class _ReactionGlyphState extends State<ReactionGlyph>
    with SingleTickerProviderStateMixin {
  AnimationController? _spring;
  bool _reduced = false, _motionAllowed = true, _vivid = true;
  bool _burst = false;
  ReactionScaleCarry? _carry;
  Duration _burstStart = Duration.zero;
  // Particles always start at the real new accepted action. The visible
  // already-compressed heart may resume its expansion independently on the
  // same spring clock, so a rapid re-like never squeezes a tiny heart again.
  Duration _shapePulseStart = Duration.zero;
  Duration _cueDuration = LikeBurstPainter.duration;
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
        (elapsed != null && elapsed - _burstStart >= _cueDuration)) {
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
    final vivid =
        (AppearanceScope.maybeOf(context)?.motion ?? MotionStyle.vivid) ==
        MotionStyle.vivid;
    if (_vivid != vivid) {
      _vivid = vivid;
      // An explicit setting change is not a new reaction.
      _clearBurst();
      _carry = null;
    }
    // Untouched feed rows must not all subscribe to route/visibility
    // changes. Only a glyph that has actually animated needs that owner.
    _motionAllowed = !_reduced && (_spring == null || _visibleForMotion());
    if (!_motionAllowed) {
      _clearBurst();
      _carry = null;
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
    final activeChanged = old.active != widget.active;
    if (_spring != null || activeChanged || wasProjected != projected) {
      _motionAllowed = _visibleForMotion();
    }
    final target = widget.active ? 1.0 : 0.0;
    if (!_motionAllowed) {
      _clearBurst();
      _carry = null;
      _spring?.stop();
      _spring?.value = target;
      return;
    }
    final startCue =
        !widget.bookmark && widget.active && projected && acceptedCue;
    final cancelCue =
        _burst && (widget.bookmark || !widget.active || !projected);
    if (!activeChanged && !startCue && !cancelCue) return;

    // Capture the actual painted pose, including the nearly collapsed
    // vivid heart. A mid-flight unlike must not jump from .26 straight to
    // the ordinary spring scale of ~1.2, or restart a fresh decorative pulse
    // from 1.0. Both the physical coordinate and its scale envelope hand off.
    final prior = _spring;
    final raw = prior?.value ?? (old.active ? 1.0 : 0.0);
    final velocity = prior?.velocity.clamp(-12.0, 12.0).toDouble() ?? 0.0;
    final age = prior?.lastElapsedDuration ?? Duration.zero;
    final previousPulse = _burst && prior?.isAnimating == true
        ? age - _shapePulseStart
        : null;
    final previousCarry = prior?.isAnimating == true ? _carry : null;
    final oldPose = _scaleValue(
      raw: raw,
      vivid: _vivid,
      bookmark: old.bookmark,
      pulseAge: previousPulse,
      carry: previousCarry,
      clockAge: age,
    );
    final oldSpeed = _scaleDerivative(
      raw: raw,
      velocity: velocity,
      vivid: _vivid,
      bookmark: old.bookmark,
      pulseAge: previousPulse,
      carry: previousCarry,
      clockAge: age,
      backward: true,
    );

    _clearBurst();
    _burst = startCue;
    _burstStart = Duration.zero;
    _cueDuration = _vivid
        ? LikeBurstPainter.duration
        : LikeBurstPainter.quickDuration;
    final resumeExpansion =
        _burst &&
        _vivid &&
        !old.active &&
        prior?.isAnimating == true &&
        oldPose < .98;
    final shapeAge = resumeExpansion
        ? _riseAgeForScale(oldPose)
        : Duration.zero;
    _shapePulseStart = Duration.zero - shapeAge;
    final newPulse = _burst ? shapeAge : null;
    final nominal = _scaleValue(
      raw: raw,
      vivid: _vivid,
      bookmark: widget.bookmark,
      pulseAge: newPulse,
    );
    final nominalSpeed = _scaleDerivative(
      raw: raw,
      velocity: velocity,
      vivid: _vivid,
      bookmark: widget.bookmark,
      pulseAge: newPulse,
    );
    final delta = oldPose - nominal;
    // Keep velocity at the handoff too, rather than visually snapping the
    // heart out of its compression. A finite Hermite residual converges to
    // exactly the new animation; it is sampled by the same clock.
    _carry = delta.abs() > .0001 || (oldSpeed - nominalSpeed).abs() > .03
        ? ReactionScaleCarry(delta, oldSpeed - nominalSpeed)
        : null;
    final c = _spring ??= _makeSpring(old.active);
    final minMs = math.max(
      _burst ? _cueDuration.inMilliseconds : 0,
      _carry != null ? ReactionScaleCarry.duration.inMilliseconds : 0,
    );
    c.animateWith(
      _ReactionSettlingSimulation(
        SpringSimulation(
          // Scale a heart's physical time, not its current pose. A
          // shorter causal confirmation keeps its continuous interruption
          // mechanics and approved shape/particle trajectory. Bookmarks
          // are unaffected.
          SpringDescription(
            mass: 1,
            stiffness: widget.bookmark
                ? 294
                : 294 / (_heartTimeScale * _heartTimeScale),
            damping: widget.bookmark ? 25 : 25 / _heartTimeScale,
          ),
          raw,
          target,
          velocity,
          tolerance: const Tolerance(distance: .003, velocity: .02),
          snapToEnd: true,
        ),
        minMs / 1000,
      ),
    );
    if (_burst) c.addListener(_checkBurst);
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
            pulseStart: _burst ? _shapePulseStart : null,
            restingProgress: _value,
            bookmark: widget.bookmark,
            neutral: widget.neutral,
            accent: widget.accent,
            reduced: _reduced,
            vivid: _vivid,
            continuity: _carry,
            projectedActive: widget.bookmark
                ? null
                : (widget.cueActive ?? widget.active),
          ),
        ),
      ),
    );
    if (!_burst || _spring == null) return glyph;
    // A real, bounded paint surface larger than the tiny icon. Positioned
    // children do not change the original icon/counter/48dp action geometry.
    // This additional layer exists ONLY for the finite successful-like cue.
    final padding = ((48 - widget.size) / 2).clamp(0.0, 14.0);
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
                      cueDuration: _cueDuration,
                      trailingCount: widget.trailingCount,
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

/// One finite correction to the nominal scale curve. Hermite interpolation
/// preserves the exact live scale and its tangent at a retarget, converges
/// to zero with a flat endpoint, and never needs a second ticker.
@immutable
class ReactionScaleCarry {
  const ReactionScaleCarry(this.delta, this.velocity);
  // Recover a pressed/reversed utility glyph quickly; the finite residue
  // joins the newly retargeted heart without an instantaneous pose change.
  static const duration = Duration(milliseconds: 90);
  final double delta, velocity;
  double value(Duration age) {
    final t = (age.inMicroseconds / duration.inMicroseconds).clamp(0.0, 1.0);
    final t2 = t * t, t3 = t2 * t;
    return (2 * t3 - 3 * t2 + 1) * delta +
        (t3 - 2 * t2 + t) * velocity * duration.inMicroseconds / 1000000;
  }
}

/// Let the same spring clock reach the finite paint endpoint even if a
/// re-like starts very near its target. No additional repeating controller.
class _ReactionSettlingSimulation extends Simulation {
  _ReactionSettlingSimulation(this.spring, this.minimum);
  final SpringSimulation spring;
  final double minimum;
  @override
  double x(double time) => spring.x(time);
  @override
  double dx(double time) => spring.dx(time);
  @override
  bool isDone(double time) => time >= minimum && spring.isDone(time);
}

double _smoothUnit(double t) {
  final p = t.clamp(0.0, 1.0);
  return p * p * (3 - 2 * p);
}

// The two phase curves keep the original X-inspired squash/rise ratios and
// extrema with a shorter bounded clock. A delayed squash and leading rise
// avoid a tiny heart lingering for a long portion of the effect.
double _squashUnit(double t) =>
    _smoothUnit(math.pow(t.clamp(0.0, 1.0), 1.65).toDouble());
double _riseUnit(double t) =>
    _smoothUnit(1 - math.pow(1 - t.clamp(0.0, 1.0), 2.65).toDouble());

const _heartTimeScale = .74;
const _heartCompression = 0.84;
const _heartExpansion = 1.34;

Duration _riseAgeForScale(double scale) {
  final target =
      ((scale - _heartCompression) / (_heartExpansion - _heartCompression))
          .clamp(0.0, 1.0);
  var lo = 0.0, hi = 1.0;
  for (var i = 0; i < 24; i++) {
    final mid = (lo + hi) / 2;
    if (_riseUnit(mid) < target) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return Duration(
    microseconds: ((56 + 118 * ((lo + hi) / 2)) * _heartTimeScale * 1000)
        .round(),
  );
}

double _scaleValue({
  required double raw,
  required bool vivid,
  required bool bookmark,
  Duration? pulseAge,
  ReactionScaleCarry? carry,
  Duration clockAge = Duration.zero,
}) {
  final p = raw.clamp(0.0, 1.0);
  var scale =
      1 +
      math.sin(math.pi * p) * (vivid ? (bookmark ? .16 : .24) : .075) +
      (raw - p).clamp(-.10, .10) * .4;
  if (vivid && !bookmark && pulseAge != null) {
    // Preserve the approved offline X-inspired extrema and relative timing;
    // every apex still joins with a zero tangent. No velocity kink between the
    // compression, rise, recoil and rest.
    final ms = pulseAge.inMicroseconds / (1000 * _heartTimeScale);
    if (ms < 56) {
      scale = 1 - (1 - _heartCompression) * _squashUnit(ms / 56);
    } else if (ms < 174) {
      scale =
          _heartCompression +
          (_heartExpansion - _heartCompression) * _riseUnit((ms - 56) / 118);
    } else if (ms < 280) {
      scale =
          _heartExpansion -
          (_heartExpansion - .93) * _smoothUnit((ms - 174) / 106);
    } else if (ms < 390) {
      scale = .93 + .07 * _smoothUnit((ms - 280) / 110);
    } else {
      scale = 1;
    }
  }
  return (scale + (carry?.value(clockAge) ?? 0)).clamp(
    bookmark ? .18 : _heartCompression,
    1.5,
  );
}

double _scaleDerivative({
  required double raw,
  required double velocity,
  required bool vivid,
  required bool bookmark,
  Duration? pulseAge,
  ReactionScaleCarry? carry,
  Duration clockAge = Duration.zero,
  bool backward = false,
}) {
  const dt = Duration(microseconds: 500);
  final sign = backward ? -1 : 1;
  final step = dt * sign;
  final a = _scaleValue(
    raw: raw,
    vivid: vivid,
    bookmark: bookmark,
    pulseAge: pulseAge,
    carry: carry,
    clockAge: clockAge,
  );
  final b = _scaleValue(
    raw: raw + velocity * sign * .0005,
    vivid: vivid,
    bookmark: bookmark,
    pulseAge: pulseAge == null ? null : pulseAge + step,
    carry: carry,
    clockAge: clockAge + step,
  );
  return (b - a) / (sign * .0005);
}

/// The ring opens into seven pairs of dots. The two orbits and heart
/// share a local clock. No particle widgets, timers or full-screen layers.
class LikeBurstPainter extends CustomPainter {
  LikeBurstPainter({
    required this.clock,
    required this.startedAt,
    required this.iconSize,
    required this.ink,
    this.cueDuration = duration,
    this.trailingCount = false,
  }) : super(repaint: clock);

  static const duration = Duration(milliseconds: 304);
  static const quickDuration = Duration(milliseconds: 190);
  static const particleLimit = 14;
  static const _colors = [
    Color(0xFFFF85C3),
    Color(0xFFFFB05C),
    Color(0xFF52DAB5),
    Color(0xFF43B9FF),
    Color(0xFFAA86FC),
    Color(0xFFE965D3),
    Color(0xFFFF648C),
  ];
  static final _rays = List.generate(particleLimit, (i) {
    final angle =
        (i ~/ 2) * 2 * math.pi / 7 - math.pi / 2 + (i.isOdd ? .16 : -.065);
    return Offset(math.cos(angle), math.sin(angle));
  }, growable: false);
  final AnimationController clock;
  final Duration startedAt;
  final double iconSize;
  final Color ink;
  final Duration cueDuration;
  final bool trailingCount;
  int debugPaints = 0;

  double get progress {
    if (!clock.isAnimating) return 1;
    final age = (clock.lastElapsedDuration ?? startedAt) - startedAt;
    return (age.inMicroseconds / cueDuration.inMicroseconds).clamp(0.0, 1.0);
  }

  double get inkAlpha {
    final p = progress;
    return ((p - .09) / .14).clamp(0.0, 1.0) *
        (1 - Curves.easeIn.transform(((p - .42) / .58).clamp(0.0, 1.0)));
  }

  int get visibleParticles => inkAlpha > .001 ? particleLimit : 0;

  /// Actual fourteen radii. Only rays that would reach the number bend
  /// gently around its leading edge, keeping their original radial timing.
  /// No clipped/discarded particle and no fabricated target position.
  List<Rect> visibleParticleBounds(Size size) {
    final p = progress, alpha = inkAlpha;
    if (alpha <= .001) return const [];
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final t = ((p - .09) / .91).clamp(0.0, 1.0);
    final lead = Curves.easeOutCubic.transform(t);
    final trail = Curves.easeOut.transform(t);
    return [
      for (var i = 0; i < particleLimit; i++)
        _particleBounds(i, center, radius, t, lead, trail),
    ];
  }

  Rect _particleBounds(
    int i,
    Offset center,
    double radius,
    double t,
    double lead,
    double trail,
  ) {
    final distance = radius * (i.isEven ? .32 + .60 * lead : .28 + .51 * trail);
    final dot = (i.isEven ? 1.85 : 1.32) * (1 - .68 * t * t);
    var ray = _rays[i];
    final allowed = iconSize / 2 + 2.45 - dot;
    if (trailingCount && ray.dx > 0 && ray.dx * distance > allowed) {
      final original = math.atan2(ray.dy, ray.dx);
      final limit = math.acos(
        (allowed / math.max(.01, distance)).clamp(0.0, 1.0),
      );
      final bend = (limit - original.abs()).clamp(0.0, math.pi / 2);
      // A tiny separation between the two original orbital tracks avoids
      // collapsing distinct particles onto one angular boundary.
      final angle = original.sign * (limit + bend * (i.isEven ? .04 : .13));
      ray = Offset(math.cos(angle), math.sin(angle));
    }
    return Rect.fromCircle(center: center + ray * distance, radius: dot);
  }

  @override
  void paint(Canvas canvas, Size size) {
    assert(() {
      debugPaints++;
      return true;
    }());
    final p = progress;
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final brush = Paint();
    if (p < .45) {
      final t = p / .45;
      final cap = trailingCount
          ? math.min(radius * .81, iconSize / 2 + 2.5)
          : radius * .81;
      final outer = cap * Curves.easeOutCubic.transform(t);
      if (outer > .08) {
        // Keep the source ring's radial expansion and duration; an opaque
        // filled disk hid the only important confirmation symbol.
        final width = math.min(outer, 1.0 + 1.1 * (1 - t));
        brush
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = Color.lerp(
            ink,
            const Color(0xFFC784FF),
            t,
          )!.withValues(alpha: .84 * (1 - t * t));
        canvas.drawCircle(center, math.max(0.0, outer - width / 2), brush);
      }
    }
    final alpha = inkAlpha;
    final bounds = visibleParticleBounds(size);
    brush.style = PaintingStyle.fill;
    for (var i = 0; i < bounds.length; i++) {
      brush.color = _colors[(i ~/ 2 + (i.isOdd ? 1 : 0)) % 7].withValues(
        alpha: alpha,
      );
      canvas.drawCircle(bounds[i].center, bounds[i].width / 2, brush);
    }
  }

  @override
  bool shouldRepaint(covariant LikeBurstPainter old) =>
      old.clock != clock ||
      old.startedAt != startedAt ||
      old.iconSize != iconSize ||
      old.ink != ink ||
      old.cueDuration != cueDuration ||
      old.trailingCount != trailingCount;
}

class ReactionShapePainter extends CustomPainter {
  ReactionShapePainter({
    required this.position,
    required this.restingProgress,
    required this.bookmark,
    required this.neutral,
    required this.accent,
    required this.reduced,
    this.vivid = true,
    this.pulseStart,
    this.continuity,
    this.projectedActive,
  }) : super(repaint: position);

  final Animation<double>? position;
  final Duration? pulseStart;
  final ReactionScaleCarry? continuity;
  final bool? projectedActive;
  final double restingProgress;
  final bool bookmark, reduced, vivid;
  final Color neutral, accent;

  /// Inspect the exact visual progress in widget tests rather than wait for
  /// an icon-type swap. Shares the original project's icon geometry.
  double get progress => (position?.value ?? restingProgress).clamp(0.0, 1.0);
  double get scale {
    if (reduced) return 1;
    final clock = position;
    final animated = clock is AnimationController && clock.isAnimating;
    final age = animated
        ? (clock.lastElapsedDuration ?? Duration.zero)
        : Duration.zero;
    return _scaleValue(
      raw: position?.value ?? restingProgress,
      vivid: vivid,
      bookmark: bookmark,
      pulseAge: animated && pulseStart != null ? age - pulseStart! : null,
      carry: animated ? continuity : null,
      clockAge: age,
    );
  }

  Color get outlineInk {
    final p = progress;
    // The actual local projection/ACK colours the recognizable outline
    // immediately; the short fill trajectory is decorative, not a wait.
    final ink = projectedActive == true
        ? math.max(p, .78)
        : projectedActive == false
        ? math.min(p, .22)
        : p;
    return Color.lerp(neutral, accent, ink)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress;
    final outline = bookmark ? XIcons.bookmark : XIcons.heart;
    final filled = bookmark ? XIcons.bookmarkFilled : XIcons.heartFilled;
    final stroke = CampusShape.iconStroke * size.shortestSide / 20;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    if (vivid && !reduced && p > 0 && p < 1) {
      final peak = math.sin(math.pi * p);
      canvas.translate(0, -size.height * (bookmark ? .18 : .11) * peak);
      canvas.rotate(
        (bookmark ? -.15 : .115) * math.sin(2 * math.pi * p) * peak,
      );
      canvas.scale(scale * (1 - .055 * peak), scale * (1 + .045 * peak));
    } else {
      canvas.scale(scale, scale);
    }
    canvas.translate(-size.width / 2, -size.height / 2);
    // The icon remains the same recognizable contour throughout. Keep
    // its line almost intact until the last few frames of filling; an
    // unfilled heart must not disappear while the ink is still moving.
    final edgeColor = outlineInk;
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
      old.pulseStart != pulseStart ||
      old.continuity != continuity ||
      old.projectedActive != projectedActive ||
      old.restingProgress != restingProgress ||
      old.vivid != vivid ||
      old.bookmark != bookmark ||
      old.neutral != neutral ||
      old.accent != accent ||
      old.reduced != reduced;
}

/// One immediately readable actual integer. The small, interruptible paint
/// pulse carries feedback without splitting old/new numbers across a clip.
class ReactionCount extends StatefulWidget {
  const ReactionCount({super.key, required this.count, required this.style});
  final int count;
  final TextStyle style;
  @override
  State<ReactionCount> createState() => _ReactionCountState();
}

class _ReactionCountState extends State<ReactionCount>
    with SingleTickerProviderStateMixin {
  AnimationController? _pulse;
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced && _pulse != null) {
      _pulse!.stop();
      _pulse!.value = 0;
    }
  }

  @override
  void didUpdateWidget(ReactionCount old) {
    super.didUpdateWidget(old);
    if (old.count == widget.count) return;
    if (_reduced ||
        (widget.count - old.count).abs() > 1 ||
        fmt.xCount(widget.count) == fmt.xCount(old.count)) {
      _pulse?.value = 0;
      return;
    }
    final c = _pulse ??= AnimationController.unbounded(vsync: this, value: 0);
    final sign = widget.count > old.count ? 1.0 : -1.0;
    // Do not reset the painted position on a quick reversal. A real change
    // supplies a small new impulse; the single existing paint clock settles.
    c.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 950, damping: 51),
        c.value,
        0,
        (c.velocity + sign * 18).clamp(-25.0, 25.0),
        tolerance: const Tolerance(distance: .002, velocity: .03),
        snapToEnd: true,
      ),
    );
  }

  @override
  void dispose() {
    _pulse?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = fmt.xCount(widget.count);
    final text = Text(
      label,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: widget.style,
    );
    return ExcludeSemantics(
      child: _pulse == null || _reduced || label.isEmpty
          ? text
          : AnimatedBuilder(
              animation: _pulse!,
              child: text,
              builder: (_, child) => Transform.scale(
                alignment: Alignment.bottomLeft,
                transformHitTests: false,
                scale:
                    1 +
                    (_pulse!.value.clamp(-1.0, 1.0)) *
                        (label.length >= 3 ? .025 : .045),
                child: child,
              ),
            ),
    );
  }
}

// Shared, bounded feedback for a real editor operation. This widget never
// performs a save, invents progress, or claims that a local record was sent.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'shell_motion.dart';

/// Parent-owned state, updated only from its actual persistence/queue result.
enum SendFeedbackPhase { ready, saving, saved, failed }

/// A visual 34dp mark inside a stable, genuine 48dp IconButton. The exact
/// same center is used for the circle, arrow, pending and terminal marks.
class SendFeedbackButton extends StatelessWidget {
  const SendFeedbackButton({
    super.key,
    required this.phase,
    required this.onPressed,
    required this.tooltip,
    this.color,
    this.idleColor,
    this.errorColor,
    this.diameter = 34,
    this.readyIcon,
    this.animatePending = true,
  });

  final SendFeedbackPhase phase;
  final VoidCallback? onPressed;
  final String tooltip;
  final Color? color, idleColor, errorColor;
  final double diameter;
  final IconData? readyIcon;
  final bool animatePending;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && phase != SendFeedbackPhase.saving;
    final p = CampusPalette.of(context);
    return ShellContact(
      enabled: enabled,
      radius: diameter / 2,
      feedbackSize: Size.square(diameter),
      scale: .86,
      paintInkOverChild: true,
      tint: p.isDark
          ? Colors.black.withValues(alpha: .13)
          : Colors.white.withValues(alpha: .17),
      child: SizedBox.square(
        dimension: 48,
        child: IconButton(
          tooltip: tooltip,
          onPressed: enabled ? onPressed : null,
          padding: EdgeInsets.zero,
          highlightColor: Colors.transparent,
          splashColor: Colors.transparent,
          focusColor: p.pressed,
          visualDensity: VisualDensity.standard,
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          icon: SendFeedbackGlyph(
            phase: phase,
            enabled: enabled,
            color: color,
            idleColor: idleColor,
            errorColor: errorColor,
            diameter: diameter,
            readyIcon: readyIcon,
            animatePending: animatePending,
          ),
        ),
      ),
    );
  }
}

/// Paint-only feedback. Every state shares its visual center and real
/// geometry; there is no outgoing copy of an editor or inaccessible message.
/// Only the genuine saving state may schedule an indeterminate spinner.
class SendFeedbackGlyph extends StatelessWidget {
  const SendFeedbackGlyph({
    super.key,
    required this.phase,
    this.enabled = true,
    this.color,
    this.idleColor,
    this.errorColor,
    this.diameter = 34,
    this.circular = true,
    this.readyIcon,
    this.animatePending = true,
  });

  final SendFeedbackPhase phase;
  final bool enabled, circular;
  final Color? color, idleColor, errorColor;
  final double diameter;
  final IconData? readyIcon;
  final bool animatePending;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final active = color ?? p.blue;
    final motion =
        !MediaQuery.disableAnimationsOf(context) && TickerMode.of(context);
    final waiting = phase == SendFeedbackPhase.saving;
    final achieved = phase == SendFeedbackPhase.saved;
    final staticCustomWaiting = waiting && !animatePending && readyIcon != null;
    // The custom local-save glyph was never an upward send arrow. On a
    // durable ACK let the header own the morph and make this small button's
    // truthful terminal check immediately legible.
    final staticCustomSaved = achieved && !animatePending && readyIcon != null;
    final solid =
        circular &&
        (phase == SendFeedbackPhase.ready && enabled ||
            waiting && !animatePending && !staticCustomWaiting ||
            achieved);
    final failure = phase == SendFeedbackPhase.failed;
    final fill = failure
        ? (errorColor ?? p.danger).withValues(alpha: .09)
        : solid
        ? active
        : circular
        ? p.field
        : Colors.transparent;
    final ink = failure
        ? errorColor ?? p.danger
        : staticCustomWaiting
        ? idleColor ?? p.secondaryText
        : solid
        ? (ThemeData.estimateBrightnessForColor(active) == Brightness.dark
              ? Colors.white
              : Colors.black)
        : waiting || achieved || enabled
        ? active
        : idleColor ?? p.secondaryText;
    final markSize = math.min(diameter, circular ? 20.0 : diameter);
    final mark = waiting && motion && animatePending
        ? SizedBox.square(
            dimension: markSize - 2,
            child: CircularProgressIndicator(strokeWidth: 2, color: ink),
          )
        : readyIcon != null &&
              (phase == SendFeedbackPhase.ready || staticCustomWaiting)
        ? Icon(readyIcon, size: markSize, color: ink)
        : staticCustomSaved
        ? CustomPaint(
            key: const ValueKey('send-feedback-mark'),
            size: Size.square(markSize),
            painter: _SendFeedbackPainter(phase, ink, 1),
          )
        : TweenAnimationBuilder<double>(
            tween: Tween(
              begin: motion ? 0.0 : (achieved ? 1.0 : 0.0),
              end: achieved ? 1.0 : 0.0,
            ),
            duration: motion
                ? const Duration(milliseconds: 320)
                : Duration.zero,
            curve: const Cubic(.22, .56, .22, 1),
            builder: (context, t, _) => CustomPaint(
              key: const ValueKey('send-feedback-mark'),
              size: Size.square(markSize),
              painter: _SendFeedbackPainter(
                waiting && motion && !animatePending
                    ? SendFeedbackPhase.ready
                    : phase,
                ink,
                t,
              ),
            ),
          );
    final content = SizedBox.square(
      key: const ValueKey('send-feedback-glyph'),
      dimension: diameter,
      child: TweenAnimationBuilder<double>(
        duration: motion ? const Duration(milliseconds: 270) : Duration.zero,
        tween: Tween(end: solid ? 1.0 : 0.0),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: motion && !staticCustomWaiting && !staticCustomSaved
              ? const Duration(milliseconds: 165)
              : Duration.zero,
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(shape: BoxShape.circle, color: fill),
          child: Center(child: mark),
        ),
        builder: (_, v, child) => Transform.scale(
          scale: 1 + .085 * math.sin(math.pi * v),
          child: child,
        ),
      ),
    );
    return ExcludeSemantics(child: RepaintBoundary(child: content));
  }
}

class _SendFeedbackPainter extends CustomPainter {
  const _SendFeedbackPainter(this.phase, this.ink, this.morph);
  final double morph;
  final SendFeedbackPhase phase;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final unit = size.shortestSide / 20;
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2 * unit
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Offset at(double x, double y) => center + Offset(x * unit, y * unit);
    final line = Path();
    switch (phase) {
      case SendFeedbackPhase.ready:
      case SendFeedbackPhase.saved:
        // The two sides of the arrow become the check. Fold the stem into
        // the joint before moving it through the lower half of the mark.
        final a = at(-6, -.6 * (1 - morph));
        final b = at(-1.7 * morph, -7 + 11.3 * morph);
        final d = at(6 + morph, -.6 - 3.7 * morph);
        final end = Offset.lerp(at(0, 7), b, (morph * 1.9).clamp(0, 1))!;
        line
          ..moveTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy)
          ..lineTo(d.dx, d.dy);
        if (morph < .53)
          line
            ..moveTo(b.dx, b.dy)
            ..lineTo(end.dx, end.dy);
      case SendFeedbackPhase.failed:
        // Retry is distinct from a save. The parent's factual status text
        // says whether a local draft remained and what can be retried.
        final arc = Rect.fromCircle(center: center, radius: 6.6 * unit);
        canvas.drawArc(arc, -.65, math.pi * 1.60, false, paint);
        line
          ..moveTo(at(6.1, -5.8).dx, at(6.1, -5.8).dy)
          ..lineTo(at(6.1, -.8).dx, at(6.1, -.8).dy)
          ..lineTo(at(1.1, -.8).dx, at(1.1, -.8).dy);
      case SendFeedbackPhase.saving:
        // Reduced-motion or hidden route: truthful static waiting mark.
        for (final x in [-5.0, 0.0, 5.0]) {
          canvas.drawCircle(at(x, 0), 1.2 * unit, Paint()..color = ink);
        }
    }
    canvas.drawPath(line, paint);
  }

  @override
  bool shouldRepaint(_SendFeedbackPainter old) =>
      old.phase != phase || old.ink != ink || old.morph != morph;
}

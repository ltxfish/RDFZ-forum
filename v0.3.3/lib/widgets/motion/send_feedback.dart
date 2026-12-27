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
      scale: .96,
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
    final solid = circular && phase == SendFeedbackPhase.ready && enabled;
    final showRing =
        circular &&
        (phase == SendFeedbackPhase.failed || phase == SendFeedbackPhase.saved);
    final ink = switch (phase) {
      SendFeedbackPhase.ready =>
        enabled
            ? (solid
                  ? (ThemeData.estimateBrightnessForColor(active) ==
                            Brightness.dark
                        ? Colors.white
                        : Colors.black)
                  : active)
            : (idleColor ?? p.secondaryText),
      SendFeedbackPhase.saving => active,
      SendFeedbackPhase.saved => color ?? p.success,
      SendFeedbackPhase.failed => errorColor ?? p.danger,
    };
    final markSize = math.min(diameter, circular ? 20.0 : diameter);
    final mark = phase == SendFeedbackPhase.saving && motion && animatePending
        ? SizedBox.square(
            dimension: markSize - 2,
            child: CircularProgressIndicator(strokeWidth: 2, color: ink),
          )
        : phase == SendFeedbackPhase.ready && readyIcon != null
        ? Icon(readyIcon, size: markSize, color: ink)
        : CustomPaint(
            key: const ValueKey('send-feedback-mark'),
            size: Size.square(markSize),
            painter: _SendFeedbackPainter(phase, ink),
          );
    final content = SizedBox.square(
      key: const ValueKey('send-feedback-glyph'),
      dimension: diameter,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: solid
              ? active
              : showRing
              ? ink.withValues(alpha: .065)
              : (circular ? p.field : Colors.transparent),
          border: showRing ? Border.all(color: ink, width: 1.15) : null,
        ),
        // IMPORTANT: the circle decoration is not layout padding. Padding
        // from a changing border would move its optical center.
        child: Center(
          child:
              motion &&
                  phase != SendFeedbackPhase.saving &&
                  (enabled || phase != SendFeedbackPhase.ready)
              ? TweenAnimationBuilder<double>(
                  key: ValueKey((phase, enabled)),
                  tween: Tween(begin: .82, end: 1),
                  duration: const Duration(milliseconds: 145),
                  curve: Curves.easeOutCubic,
                  child: mark,
                  builder: (_, t, child) => Transform.scale(
                    scale: t,
                    alignment: Alignment.center,
                    child: child,
                  ),
                )
              : mark,
        ),
      ),
    );
    return ExcludeSemantics(child: RepaintBoundary(child: content));
  }
}

class _SendFeedbackPainter extends CustomPainter {
  const _SendFeedbackPainter(this.phase, this.ink);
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
        // Symmetric bounding box around the ring's center; no vertical
        // arrow translation when enabled, pressed, or changing state.
        line
          ..moveTo(at(-6, -.6).dx, at(-6, -.6).dy)
          ..lineTo(at(0, -7).dx, at(0, -7).dy)
          ..lineTo(at(6, -.6).dx, at(6, -.6).dy)
          ..moveTo(at(0, -7).dx, at(0, -7).dy)
          ..lineTo(at(0, 7).dx, at(0, 7).dy);
      case SendFeedbackPhase.saved:
        line
          ..moveTo(at(-6, 0).dx, at(-6, 0).dy)
          ..lineTo(at(-1.7, 4.3).dx, at(-1.7, 4.3).dy)
          ..lineTo(at(7, -4.3).dx, at(7, -4.3).dy);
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
      old.phase != phase || old.ink != ink;
}

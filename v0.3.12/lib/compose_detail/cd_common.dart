import 'package:tweaxy/widgets/visual/forum_color.dart';
import 'package:tweaxy/profile/profile_image.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
// Small shared widgets/helpers for compose + post detail.

import 'package:tweaxy/media/bounded_image.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'cd_store.dart';
import 'cd_style.dart';
import 'package:tweaxy/util/format.dart' as fmt;
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

/// Count formatting matching the original app's feed ("128", "1.8k", "931")
/// and X Chinese for big numbers ("8.6万").
String cdCount(int n) {
  return fmt.xCount(n);
}

/// Detail timestamp (0.3.1): 24h like X's frame and fmt.xDetailTimestamp —
/// "13:48 · 2026年12月23日"; the " · N 浏览" tail is drawn by the detail page.
String cdStamp(DateTime t) => fmt.xDetailTimestamp(t);

class CdAvatar extends StatelessWidget {
  const CdAvatar(this.user, {super.key, this.size = CdDims.avatar});
  final CdUser user;
  final double size;

  @override
  Widget build(BuildContext context) {
    final path = user.avatarPath;
    if (path != null) {
      return ClipOval(
        child: ProfilePhoto(path: path, width: size, height: size),
      );
    }
    return ForumAvatar(
      identity: user.handle,
      size: size,
      glyph: user.glyph,
      label: user.glyph == null || user.glyph == Icons.person
          ? (user.isMe ? '我' : user.name)
          : null,
    );
  }
}

/// Image from asset or file, always in full colour, with X-style fallback.
class CdImage extends StatelessWidget {
  const CdImage(
    this.path, {
    super.key,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
  });
  final String path;
  final BoxFit fit;
  final double? width, height;

  @override
  Widget build(BuildContext context) {
    Widget err(BuildContext c, Object e, StackTrace? s) => Container(
      width: width,
      height: height ?? 160,
      color: CdColors.of(c).field,
      alignment: Alignment.center,
      child: Text('图片读取失败', style: CdText.of(c).small),
    );
    return BoundedPhoto(
      image: localMediaProvider(path),
      fit: fit,
      width: width,
      height: height,
      errorBuilder: err,
    );
  }
}

/// Rounded media card (X: radius 16, 1px divider border).
class CdMedia extends StatelessWidget {
  const CdMedia(
    this.path, {
    super.key,
    this.maxHeight = 510,
    this.onRemove,
    this.imageChild,
  });
  final String path;
  final double maxHeight;
  final VoidCallback? onRemove;
  final Widget? imageChild;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(CdDims.imageRadius),
              border: Border.all(
                color: CdColors.of(context).divider,
                width: 0.8,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(CdDims.imageRadius),
              child: SizedBox(
                width: double.infinity,
                child: imageChild ?? CdImage(path, fit: BoxFit.cover),
              ),
            ),
          ),
        ),
        if (onRemove != null)
          Positioned(
            top: 0,
            right: 0,
            // Keep the original small dark disc visually, with a real 48dp
            // transparent target and localized press feedback. The gesture
            // arena remains shared with the swipeable attachment, so a drag
            // cancel never becomes an accidental delete.
            child: Semantics(
              button: true,
              label: '移除图片',
              onTap: onRemove,
              excludeSemantics: true,
              child: Tooltip(
                message: '移除图片',
                excludeFromSemantics: true,
                child: Material(
                  type: MaterialType.transparency,
                  child: InkResponse(
                    onTap: onRemove,
                    excludeFromSemantics: true,
                    containedInkWell: true,
                    customBorder: const CircleBorder(),
                    radius: 24,
                    // Raw contact feedback starts before the tap recognizer
                    // resolves the horizontal drag arena; actual deletion
                    // remains InkResponse's release-only activation.
                    splashFactory: NoSplash.splashFactory,
                    highlightColor: Colors.transparent,
                    child: ElasticPress(
                      tint: const Color(0x33FFFFFF),
                      radius: 24,
                      child: SizedBox.square(
                        dimension: 48,
                        child: Center(
                          child: DecoratedBox(
                            decoration: const BoxDecoration(
                              color: Color(0xBF0F1419),
                              shape: BoxShape.circle,
                            ),
                            child: const SizedBox.square(
                              dimension: 30,
                              child: Icon(
                                Icons.close,
                                size: 18,
                                color: Colors.white,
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
          ),
      ],
    );
  }
}

class CdVerified extends StatelessWidget {
  const CdVerified({super.key, this.size = 16});
  final double size;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2),
    child: Icon(Icons.verified, size: size, color: CdColors.of(context).blue),
  );
}

/// X character-limit ring: grey track + blue progress; ≤20 left shows the
/// remaining number and turns yellow; over the limit turns red with a
/// negative number (and 发帖 disables).
class CdCharRing extends StatelessWidget {
  const CdCharRing({
    super.key,
    required this.length,
    this.limit = CdDims.charLimit,
  });
  final int length;
  final int limit;

  @override
  Widget build(BuildContext context) {
    if (length == 0) {
      return const SizedBox(width: CdDims.ring, height: CdDims.ring);
    }
    final left = limit - length;
    final showNum = left <= CdDims.ringWarnAt;
    final color = left < 0
        ? CdColors.of(context).error
        : (left <= CdDims.ringWarnAt
              ? CdColors.of(context).warn
              : CdColors.of(context).blue);
    final d = showNum
        ? CdDims.ring + 4
        : CdDims.ring - 4; // X grows the ring when counting down
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 150),
      width: d,
      height: d,
      child: CustomPaint(
        painter: _RingPainter(
          progress: math.min(1.0, length / limit),
          color: color,
          trackColor: CdColors.of(context).divider,
          hideArc: left <= -10, // X: past -10 only the number remains
        ),
        child: Center(
          child: showNum
              ? Text(
                  '$left',
                  style: TextStyle(
                    fontFamily: kXFont,
                    fontFamilyFallback: kXFontFallback,
                    fontSize: 12,
                    color: left < 0
                        ? CdColors.of(context).error
                        : CdColors.of(context).muted,
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.hideArc,
  });
  final double progress;
  final Color color, trackColor;
  final bool hideArc;

  @override
  void paint(Canvas canvas, Size size) {
    if (hideArc) return;
    final r = Rect.fromLTWH(1.5, 1.5, size.width - 3, size.height - 3);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = trackColor;
    canvas.drawArc(r, 0, math.pi * 2, false, track);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * progress, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter o) =>
      o.progress != progress ||
      o.color != color ||
      o.trackColor != trackColor ||
      o.hideArc != hideArc;
}

/// Primary text action in the composer top bar.
class CdPill extends StatelessWidget {
  const CdPill({
    super.key,
    required this.label,
    required this.onTap,
    this.busy = false,
    this.phase = SendFeedbackPhase.ready,
    this.compact = false,
  });
  final bool busy, compact;
  final SendFeedbackPhase phase;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = CdColors.of(context);
    final current = busy ? SendFeedbackPhase.saving : phase;
    final status = switch (current) {
      SendFeedbackPhase.ready => label,
      SendFeedbackPhase.saving => '保存中',
      SendFeedbackPhase.saved => '已保存',
      SendFeedbackPhase.failed => '重试',
    };
    final available = current != SendFeedbackPhase.saving && onTap != null;
    // On a tight page with system large text, use the same true reply action
    // in a 48dp contact rather than squeezing the page title into ellipsis.
    // Keep the native button and all state names accessible.
    if (compact) {
      return Tooltip(
        message: status,
        excludeFromSemantics: true,
        child: ShellContact(
          enabled: available,
          scale: .93,
          radius: 18,
          feedbackSize: const Size.square(36),
          paintInkOverChild: true,
          tint: c.palette.pressed,
          child: SizedBox.square(
            dimension: 48,
            child: TextButton(
              onPressed: available ? onTap : null,
              style:
                  TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: EdgeInsets.zero,
                    shape: const CircleBorder(),
                    splashFactory: NoSplash.splashFactory,
                  ).copyWith(
                    overlayColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.focused)
                          ? c.palette.pressed
                          : Colors.transparent,
                    ),
                  ),
              child: Semantics(
                label: status,
                liveRegion: current != SendFeedbackPhase.ready,
                child: SendFeedbackGlyph(
                  phase: current,
                  enabled: available,
                  color: c.actionFill,
                  idleColor: c.muted,
                  errorColor: c.error,
                  diameter: 36,
                  // In this compact large-text variant, use the actual
                  // arrow icon as the static local-action mark, so saving
                  // immediately takes the truthful muted appearance while
                  // the header HUD owns the only loading animation.
                  readyIcon: Icons.arrow_upward_rounded,
                  animatePending: false,
                ),
              ),
            ),
          ),
        ),
      );
    }
    final large = MediaQuery.textScalerOf(context).scale(15) > 22;
    final outerInset = large ? 0.0 : 5.0;
    final capsuleRadius = large ? 24.0 : 20.0;
    // The primary action's visible capsule is smaller than its transparent
    // 48dp target. The shared press is clipped to the visual silhouette.
    return ShellContact(
      enabled: !busy,
      scale: .93,
      radius: capsuleRadius,
      feedbackInsets: EdgeInsets.symmetric(vertical: outerInset),
      paintInkOverChild: true,
      tint: available
          ? c.palette.background.withValues(alpha: .18)
          : c.palette.pressed,
      child: TextButton(
        onPressed: available ? onTap : null,
        style:
            TextButton.styleFrom(
              foregroundColor: current == SendFeedbackPhase.failed
                  ? c.error
                  : c.onAccent,
              disabledForegroundColor: current == SendFeedbackPhase.ready
                  ? c.muted
                  : c.onAccent,
              backgroundColor: Colors.transparent,
              disabledBackgroundColor: Colors.transparent,
              shape: const StadiumBorder(),
              splashFactory: NoSplash.splashFactory,
              overlayColor: Colors.transparent,
              minimumSize: const Size(48, 48),
              padding: EdgeInsets.symmetric(vertical: outerInset),
              textStyle: const TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ).copyWith(
              overlayColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? c.palette.pressed
                    : Colors.transparent,
              ),
            ),
        child: Semantics(
          liveRegion: current != SendFeedbackPhase.ready,
          child: AnimatedContainer(
            duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 190,
            ),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(capsuleRadius),
              color: current == SendFeedbackPhase.failed
                  ? c.error.withValues(alpha: .08)
                  : current == SendFeedbackPhase.saved
                  ? c.actionFill
                  : available || busy
                  ? c.actionFill
                  : c.field,
              border: available && current == SendFeedbackPhase.failed
                  ? Border.all(color: c.error, width: 1)
                  : null,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: large ? 48 : 38,
                minWidth:
                    MediaQuery.textScalerOf(context).scale(15) *
                        (label.length > 3 ? 4 : 3) +
                    30,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: large ? 0 : 7,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (current == SendFeedbackPhase.failed) ...[
                      SendFeedbackGlyph(
                        phase: current,
                        circular: false,
                        diameter: 15,
                        color: c.blue,
                        errorColor: c.error,
                      ),
                      const SizedBox(width: 3),
                    ],
                    ShellStateLabel(value: status, style: const TextStyle()),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void cdToast(
  BuildContext context,
  String msg, {
  SnackBarAction? action,
  Duration duration = const Duration(seconds: 2),
  LocalReceiptTone tone = LocalReceiptTone.neutral,
}) {
  LocalReceipt.capture(context)?.show(
    msg,
    duration: duration,
    tone: tone,
    action: action == null
        ? null
        : LocalReceiptAction(action.label, action.onPressed),
  );
}

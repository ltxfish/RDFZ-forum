import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';

/// One media control has a true 48dp input target, a much smaller visible
/// symbol, and the same circular ink whether its background is video or paper.
/// The native IconButton still owns accessibility, focus and tap activation.
/// No raw listener is attached to the entire video/image surface.
class MediaIconContact extends StatelessWidget {
  const MediaIconContact({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.foreground,
    this.disc,
    this.onMedia = false,
    this.glyphSize = 21,
  });
  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? foreground, disc;
  final bool onMedia;
  final double glyphSize;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final ink = onMedia
        ? Colors.white.withValues(alpha: .17)
        : p.primaryText.withValues(alpha: p.isDark ? .12 : .075);
    final color = foreground ?? (onMedia ? Colors.white : p.secondaryText);
    final visual = IconTheme.merge(
      data: IconThemeData(
        size: glyphSize,
        color: onPressed == null ? color.withValues(alpha: .45) : color,
      ),
      child: Center(child: icon),
    );
    final child = disc == null
        ? visual
        : Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: disc, shape: BoxShape.circle),
            child: visual,
          );
    return SizedBox.square(
      dimension: 48,
      child: ShellContact(
        enabled: onPressed != null,
        radius: 18,
        feedbackSize: const Size.square(36),
        scale: .965,
        tint: ink,
        paintInkOverChild: true,
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          iconSize: glyphSize,
          color: color,
          disabledColor: color.withValues(alpha: .45),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.standard,
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          // The precise contact above is the only touch treatment. Native
          // focus remains visible for hardware keyboard/accessibility.
          highlightColor: Colors.transparent,
          splashColor: Colors.transparent,
          focusColor: ink,
          hoverColor: ink.withValues(alpha: .07),
          enableFeedback: false,
          icon: child,
        ),
      ),
    );
  }
}

/// A list/sheet action stays on the reading surface. Only while touched do
/// we draw an inset rounded mark. It is not a permanent new card. Since the
/// InkWell owns the row action and raw contact is its child, cancelled
/// scrolling still cannot open anything.
class MediaContactRow extends StatelessWidget {
  const MediaContactRow({
    super.key,
    required this.label,
    required this.onTap,
    this.leading,
    this.subtitle,
    this.trailing,
    this.metaLine,
    this.labelIsIdentity = false,
    this.subtitleIsIdentity = false,
  });
  final String label;
  final VoidCallback? onTap;
  final Widget? leading, trailing;
  final Widget? metaLine;
  final String? subtitle;
  // Opt in only for an actual author/contact, not file or action labels.
  final bool labelIsIdentity, subtitleIsIdentity;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        customBorder: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        focusColor: p.pressed,
        enableFeedback: false,
        child: ShellContact(
          enabled: onTap != null,
          scale: 1,
          radius: 12,
          feedbackInsets: const EdgeInsets.symmetric(
            horizontal: 3,
            vertical: 2,
          ),
          tint: p.primaryText.withValues(alpha: p.isDark ? .10 : .06),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 11)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            color: labelIsIdentity
                                ? p.identityText
                                : onTap == null
                                ? p.secondaryText
                                : p.primaryText,
                            fontSize: 15,
                            height: 1.22,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            subtitle!,
                            style: TextStyle(
                              color: subtitleIsIdentity
                                  ? p.identityText
                                  : p.secondaryText,
                              fontSize: 13,
                              height: 1.24,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        if (metaLine != null) ...[
                          const SizedBox(height: 3),
                          metaLine!,
                        ],
                      ],
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 8),
                    trailing!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

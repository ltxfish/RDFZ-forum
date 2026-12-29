// Context-based composer/detail visual tokens.
import 'package:flutter/material.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';
import 'package:tweaxy/widgets/visual/campus_spacing.dart';
import 'package:tweaxy/theme/x_theme.dart'
    show CampusPalette, kXFont, kXFontFallback;

/// Context-scoped palette. An open composer/detail follows theme changes
/// without global mutable state or stale cached TextStyles.
class CdColors {
  CdColors._(this.palette);
  final CampusPalette palette;
  static CdColors of(BuildContext context) =>
      CdColors._(CampusPalette.of(context));
  Color get bg => palette.background;
  Color get text => palette.primaryText;
  Color get muted => palette.secondaryText;
  Color get divider => palette.divider;
  Color get blue => palette.blue;
  Color get actionFill => palette.accentFill;
  Color get blueDisabled => palette.field;
  Color get onAccent => palette.onAccent;
  Color get like => palette.like;
  Color get repost => palette.repost;
  Color get warn => palette.pendingAccent;
  Color get ownClass => palette.classAccent;
  Color get school => palette.schoolAccent;
  Color get pending => palette.pendingAccent;
  Color get error => palette.danger;
  Color get chipBorder => palette.strongBorder;
  Color get field => palette.field;
  // Use the already shared neutral palette; no separate accent recipe.
  Color get paperField =>
      Color.lerp(CampusShape.paper(palette), CampusShape.layer(palette), .24)!;
  Color get sheet => CampusShape.layer(palette);
  Color get fieldOutline => CampusShape.border(palette);
  Color get sheetScrim =>
      Colors.black.withValues(alpha: palette.isDark ? .34 : .26);
  RoundedRectangleBorder get sheetShape => RoundedRectangleBorder(
    borderRadius: palette.minimal
        ? const BorderRadius.vertical(top: Radius.circular(12))
        : CampusShape.sheetTop(),
    side: BorderSide(
      color: CampusShape.separator(palette),
      width: CampusShape.hairline,
    ),
  );
}

class CdDims {
  CdDims._();
  static const double avatar = 40; // compose / detail author avatar
  static const double replyAvatar = 40; // reply tiles (same as feed)
  static const double barAvatar = 32; // reply composer bar avatar
  static const double sidePad = CampusSpacing.section;
  static const double imageRadius = 16; // X media corner radius
  static const double pillHeight = 44; // 发帖 / 回复 pill
  static const double ring = 26; // char-limit ring diameter
  static const int charLimit = 280; // X non-premium limit
  static const int ringWarnAt = 20; // number shows when ≤20 left
}

class CdText {
  CdText._(this.colors);
  final CdColors colors;
  static CdText of(BuildContext context) => CdText._(CdColors.of(context));
  TextStyle get body => TextStyle(
    fontFamily: kXFont,
    fontFamilyFallback: kXFontFallback,
    color: colors.text,
    fontSize: 16,
    height: 1.45,
    fontWeight: FontWeight.w400,
  );
  TextStyle get detailBody => TextStyle(
    fontFamily: kXFont,
    fontFamilyFallback: kXFontFallback,
    color: colors.text,
    fontSize: 17,
    height: 1.48,
    fontWeight: FontWeight.w400,
  );
  TextStyle get compose => TextStyle(
    fontFamily: kXFont,
    fontFamilyFallback: kXFontFallback,
    color: colors.text,
    fontSize: 19,
    height: 1.45,
    fontWeight: FontWeight.w400,
  );
  TextStyle get composeHint => TextStyle(
    fontFamily: kXFont,
    fontFamilyFallback: kXFontFallback,
    color: colors.muted,
    fontSize: 19,
    height: 1.45,
    fontWeight: FontWeight.w400,
  );
  TextStyle get name => TextStyle(
    fontFamily: kXFont,
    fontFamilyFallback: kXFontFallback,
    color: colors.text,
    fontSize: 15,
    fontWeight: FontWeight.w700,
  );
  // Actual user names/handles alone follow the neutral identity ink.
  // Section titles, post text, status and timestamps keep their own roles.
  TextStyle get identity => name.copyWith(color: colors.palette.identityText);
  TextStyle get identityMeta =>
      muted.copyWith(color: colors.palette.identityText);
  TextStyle get muted => TextStyle(
    fontFamily: kXFont,
    fontFamilyFallback: kXFontFallback,
    color: colors.muted,
    fontSize: 15,
    fontWeight: FontWeight.w400,
  );
  TextStyle get small => TextStyle(
    fontFamily: kXFont,
    fontFamilyFallback: kXFontFallback,
    color: colors.muted,
    fontSize: 13,
    fontWeight: FontWeight.w400,
  );
  TextStyle get title => TextStyle(
    fontFamily: kXFont,
    fontFamilyFallback: kXFontFallback,
    color: colors.text,
    fontSize: 20,
    fontWeight: FontWeight.w700,
  );
  TextStyle get stat => TextStyle(
    fontFamily: kXFont,
    fontFamilyFallback: kXFontFallback,
    color: colors.text,
    fontSize: 14,
    fontWeight: FontWeight.w700,
  );
}

/// The visible boundary never contributes padding. Switching focus only
/// changes paint, keeping the native editable, caret, selection and IME where
/// they were. Owned FocusNode remains the caller's.
class CdInputFrame extends StatelessWidget {
  const CdInputFrame({
    super.key,
    required this.focus,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    this.radius = CampusShape.inputRadius,
    this.openPaper = false,
  });

  final FocusNode focus;
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final bool openPaper;

  @override
  Widget build(BuildContext context) {
    final c = CdColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final corners = CampusShape.radius(radius);
    return ListenableBuilder(
      listenable: focus,
      child: child,
      builder: (context, child) => AnimatedContainer(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        padding: padding,
        decoration: BoxDecoration(
          color: openPaper ? c.bg : c.paperField,
          borderRadius: corners,
        ),
        foregroundDecoration: openPaper
            ? BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: c.divider,
                    width: CampusShape.hairline,
                  ),
                ),
              )
            : BoxDecoration(
                borderRadius: corners,
                border: Border.all(
                  color: focus.hasFocus
                      ? c.palette.strongBorder
                      : c.palette.divider,
                  width: CampusShape.outlineStroke,
                ),
              ),
        child: child,
      ),
    );
  }
}

/// An authorized empty conversation, never used in the permission-denied
/// branch. Artwork is deliberately tiny and excluded from semantics.
class CdEmptyDiscussion extends StatelessWidget {
  const CdEmptyDiscussion({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = CdColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Text(
            '(・ω・)',
            key: const Key('discussion-empty-face'),
            textDirection: TextDirection.ltr,
            style: TextStyle(
              color: c.muted,
              fontSize: compact ? 18 : 22,
              fontWeight: FontWeight.w500,
              height: 1.18,
            ),
          ),
        ),
        const SizedBox(height: CampusSpacing.related),
        Text(
          '还没有回复',
          style: CdText.of(context).muted,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

// X (Twitter) Android dark look for 人大附中论坛 (campus.rdfz.forum).
// Drop at: lib/theme/x_theme.dart  ->  import 'package:tweaxy/theme/x_theme.dart';
// Every number is measured from Ramirez's X screen recordings (1080x2400,
// dpr 2.75 => dp = px / 2.75); see parts/theme/README.md for the source frame
// of each value. Chrome is black/white; images keep FULL COLOR; X accents kept.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';

/// One font setting for the whole app (0.3.1). 'Roboto' is exactly what Material
/// already asks for on Android, so on the phone nothing changes: Chinese falls
/// back to the system CJK face (MiSans / Noto CJK). Every TextStyle in lib/
/// carries these so button / tab styles that bypass the theme can't fall to
/// the bare engine default (tofu in flutter_test).
const String kXFont = 'Roboto';
const List<String> kXFontFallback = [
  'MiSans',
  'Noto Sans CJK SC',
  'NotoSansSC',
  'sans-serif',
];

/// Two neutral reading palettes. Resolve them through the widget's Theme;
/// neither a process-global mode nor a static dark color is used by the
/// production surfaces. Media retains its original color.
class CampusPalette extends ThemeExtension<CampusPalette> {
  const CampusPalette._(
    this.isDark, [
    this.accent = CampusAccent.blue,
    this.customAccent,
    this._selection,
    this._fill,
    this.style = DockStyle.capsule,
    this.hasBackdrop = false,
    this._accentSample,
  ]);
  static const dark = CampusPalette._(true);
  static const light = CampusPalette._(false);
  final bool isDark;
  final CampusAccent accent;
  final DockStyle style;
  final bool hasBackdrop;
  final Color? customAccent, _selection, _fill, _accentSample;

  /// Raw confirmed chip colour, with the same live accent paint clock as the
  /// other emphasis tokens. The actual customAccent/label is never delayed.
  Color get accentSample => _accentSample ?? customAccent ?? accent.day;

  static CampusPalette forBrightness(
    Brightness brightness, {
    CampusAccent accent = CampusAccent.blue,
    Color? customAccent,
    DockStyle style = DockStyle.capsule,
    bool hasBackdrop = false,
  }) {
    final darkMode = brightness == Brightness.dark;
    if (customAccent == null) {
      return accent == CampusAccent.blue &&
              style == DockStyle.capsule &&
              !hasBackdrop
          ? (darkMode ? dark : light)
          : CampusPalette._(
              darkMode,
              accent,
              null,
              null,
              null,
              style,
              hasBackdrop,
            );
    }
    // Derive once per immutable palette, never per painted glyph.
    return CampusPalette._(
      darkMode,
      accent,
      customAccent,
      _readable(
        customAccent,
        darkMode ? const Color(0xFF161616) : const Color(0xFFF2F2F2),
        darkMode ? Colors.white : Colors.black,
      ),
      _readable(customAccent, Colors.white, Colors.black),
      style,
      hasBackdrop,
    );
  }

  static CampusPalette of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<CampusPalette>() ?? forBrightness(theme.brightness);
  }

  @override
  CampusPalette copyWith({
    bool? isDark,
    CampusAccent? accent,
    Color? customAccent,
  }) => forBrightness(
    (isDark ?? this.isDark) ? Brightness.dark : Brightness.light,
    accent: accent ?? this.accent,
    customAccent: customAccent ?? this.customAccent,
    style: style,
    hasBackdrop: hasBackdrop,
  );

  @override
  CampusPalette lerp(covariant CampusPalette? other, double t) =>
      // No intermediate low-contrast mixtures. The single theme reveal
      // owns the brief transition for explicit light/dark switches.
      other == null || t < .5 ? this : other;

  bool get soft => style == DockStyle.halo;
  bool get minimal => style == DockStyle.line;
  double get panelRadius => minimal
      ? 7
      : soft
      ? 22
      : 14;
  Color _wash(Color base, double alpha) =>
      soft ? Color.lerp(base, selectionAccent, alpha)! : base;
  // Only page bodies let their own route canvas through. Menus, app bars,
  // dialogs and the keyboard shelf must still cover the content behind them.
  Color get background =>
      _wash(isDark ? Colors.black : Colors.white, isDark ? .090 : .055);
  Color get canvas => hasBackdrop ? Colors.transparent : background;
  Color get surface => background;
  Color get raisedSurface =>
      _wash(isDark ? const Color(0xFF111111) : const Color(0xFFF8F8F8), .12);
  Color get field =>
      _wash(isDark ? const Color(0xFF161616) : const Color(0xFFF2F2F2), .15);
  Color get strongBorder =>
      isDark ? const Color(0xFF909090) : const Color(0xFF717171);
  Color get primaryText =>
      isDark ? const Color(0xFFF2F2F2) : const Color(0xFF202020);

  /// User IDs and display names are literal monochrome in this theme.
  /// Avatar art, trusted badges, time, review and action colors are separate.
  Color get identityText => isDark ? Colors.white : Colors.black;

  /// Selected text and brand foreground, not necessarily literal white.
  Color get white => primaryText;
  Color get secondaryText => hasBackdrop || soft
      ? (isDark ? const Color(0xFFC5C7CD) : const Color(0xFF454852))
      : isDark
      ? const Color(0xFFA0A0A0)
      : const Color(0xFF646464);
  Color get icon => secondaryText;
  Color get navIcon => primaryText;
  Color get divider =>
      _wash(isDark ? const Color(0xFF292929) : const Color(0xFFE2E2E2), .16);
  Color get cardBorder => divider;
  Color get pressed => primaryText.withAlpha(23);
  Color get blue => CampusAccent.blue.foregroundFor(
    isDark ? Brightness.dark : Brightness.light,
  );

  /// User hue affects emphasis/selection, never identity, danger or reaction.
  Color get selectionAccent =>
      _selection ??
      accent.foregroundFor(isDark ? Brightness.dark : Brightness.light);
  Color get schoolAccent => selectionAccent;

  static double _contrast(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
  }

  static Color _readable(
    Color original,
    Color backdrop,
    Color towards, {
    double minimum = 5.0,
  }) {
    final source = Color(original.toARGB32() | 0xFF000000);
    if (_contrast(source, backdrop) >= minimum) return source;
    double lo = 0, hi = 1;
    for (var i = 0; i < 12; i++) {
      final mid = (lo + hi) / 2;
      if (_contrast(Color.lerp(source, towards, mid)!, backdrop) >= minimum) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return Color.lerp(source, towards, hi)!;
  }

  /// Accent paint only. The target identity (preset/custom RGB) is already
  /// final even on the first paint, and black/white, badge, reaction and
  /// error tokens never interpolate. This is deliberately NOT ThemeExtension
  /// lerp: an actual light/dark change still owns its original reveal.
  CampusPalette accentInkFrom(CampusPalette visible, double progress) {
    if (visible.isDark != isDark ||
        visible.style != style ||
        visible.hasBackdrop != hasBackdrop ||
        progress >= 1) {
      return this;
    }
    final t = progress.clamp(0.0, 1.0).toDouble();
    final surface = isDark ? const Color(0xFF161616) : const Color(0xFFF2F2F2);
    double sharedMinimum(Color from, Color to, Color background) {
      final a = _contrast(from, background);
      final b = _contrast(to, background);
      return (a < b ? a : b).clamp(0.0, 5.0).toDouble();
    }

    // Respect both actual endpoints' existing contrast. An intermediate
    // light-on-dark interpolation can otherwise be darker than either end.
    // At t=0 the current pixels are exactly the preceding painted colour.
    final selection = t == 0
        ? visible.selectionAccent
        : _readable(
            Color.lerp(visible.selectionAccent, selectionAccent, t)!,
            surface,
            isDark ? Colors.white : Colors.black,
            minimum: sharedMinimum(
              visible.selectionAccent,
              selectionAccent,
              surface,
            ),
          );
    final fill = t == 0
        ? visible.accentFill
        : _readable(
            Color.lerp(visible.accentFill, accentFill, t)!,
            Colors.white,
            Colors.black,
            minimum: sharedMinimum(
              visible.accentFill,
              accentFill,
              Colors.white,
            ),
          );
    return CampusPalette._(
      isDark,
      accent,
      customAccent,
      selection,
      fill,
      style,
      hasBackdrop,
      Color.lerp(visible.accentSample, accentSample, t),
    );
  }

  /// Permissions and review state are expressed by their words and icons.
  Color get classAccent => secondaryText;
  Color get pendingAccent => secondaryText;
  Color get verified => CampusAccent.blue.foregroundFor(
    isDark ? Brightness.dark : Brightness.light,
  );
  Color get link => blue;
  Color get accentFill => _fill ?? accent.fill;
  Color get badge => CampusAccent.blue.fill;
  Color get onAccent => Colors.white;
  Color get like => isDark ? const Color(0xFFF18FA9) : const Color(0xFFB83464);
  Color get repost =>
      isDark ? const Color(0xFF7CC9AF) : const Color(0xFF176B58);
  Color get danger =>
      isDark ? const Color(0xFFFF8B91) : const Color(0xFFB32635);

  /// Durable local success, independent of user accent and repost semantics.
  Color get success =>
      isDark ? const Color(0xFF7CC9AF) : const Color(0xFF176B58);
  Color get likeSplash => like.withValues(alpha: .16);
  Color get repostSplash => repost.withValues(alpha: .16);
  Color get replySplash => blue.withValues(alpha: .16);
  Color boardAccent(String board) =>
      board == '本班级' || board == '群组' ? secondaryText : blue;
  Color get navBarBg => soft ? raisedSurface : background;
  Color get headerBg => soft ? raisedSurface : surface;
  Color get statusBarScrim => background;

  SystemUiOverlayStyle get systemOverlay => SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
    statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: isDark
        ? Brightness.light
        : Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );
}

/// Kept as compile-time dark defaults for external/standalone callers.
class CampusAccents {
  const CampusAccents({
    required this.school,
    required this.ownClass,
    required this.pending,
    required this.danger,
    required this.reaction,
  });
  final Color school, ownClass, pending, danger, reaction;
  static const darkSchool = Color(0xFF519DDD);
  static const darkClass = Color(0xFFA0A0A0);
  static const darkPending = darkClass;
  static const darkDanger = Color(0xFFFF8B91);
  static const darkReaction = Color(0xFFF18FA9);
  static const dark = CampusAccents(
    school: darkSchool,
    ownClass: darkClass,
    pending: darkPending,
    danger: darkDanger,
    reaction: darkReaction,
  );
  static const light = CampusAccents(
    school: Color(0xFF1767A8),
    ownClass: Color(0xFF646464),
    pending: Color(0xFF646464),
    danger: Color(0xFFB32635),
    reaction: Color(0xFFB83464),
  );
}

class XColors {
  XColors._();
  static const Color background = Color(0xFF000000);
  static const Color surface = background;
  static const Color raisedSurface = Color(0xFF111111);
  static const Color field = Color(0xFF161616);
  static const Color strongBorder = Color(0xFF909090);
  static const Color primaryText = Color(0xFFF2F2F2);
  static const Color white = primaryText;
  static const Color secondaryText = Color(0xFFA0A0A0);
  static const Color icon = secondaryText;
  static const Color navIcon = primaryText;
  static const Color divider = Color(0xFF292929);
  static const Color cardBorder = divider;
  static const Color pressed = Color(0x17F2F2F2);
  static const Color blue = CampusAccents.darkSchool;
  static const Color schoolAccent = blue;
  static const Color classAccent = secondaryText;
  static const Color pendingAccent = secondaryText;
  static const Color verified = blue;
  static const Color link = blue;
  static const Color accentFill = Color(0xFF1568AE);
  static const Color badge = accentFill;
  static const Color onAccent = Colors.white;
  static const Color like = CampusAccents.darkReaction;
  static const Color danger = CampusAccents.darkDanger;
  static const Color repost = Color(0xFF7CC9AF);
  static const Color likeSplash = Color(0x29F18FA9);
  static const Color repostSplash = Color(0x297CC9AF);
  static const Color replySplash = Color(0x29519DDD);
  static Color boardAccent(String board) =>
      board == '本班级' || board == '群组' ? classAccent : schoolAccent;
  static const Color navBarBg = background;
  static const Color headerBg = background;
  static const Color statusBarScrim = background;
  static const double barBlurSigma = 12;
}

/// Text styles (sp as seen on his phone, CJK glyph ≈ 0.92 em).
class XText {
  XText._();
  static const String _family =
      kXFont; // = Android Material default; CJK via fallback / system
  static const double bodyLineHeight = 1.40; // readable CJK line rhythm

  static const TextStyle name = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: kXFontFallback,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    color: XColors.primaryText,
    height: 1.28,
  );
  static const TextStyle handle = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: kXFontFallback,
    fontSize: 13.5,
    fontWeight: FontWeight.w400,
    color: XColors.secondaryText,
    height: 1.3,
  );
  static const TextStyle body = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: kXFontFallback,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    color: XColors.primaryText,
    height: bodyLineHeight,
  );
  static const TextStyle link = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: kXFontFallback,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    color: XColors.link,
    height: bodyLineHeight,
  );
  static const TextStyle meta = TextStyle(
    // 来自 校园 / 翻译自英语 line
    fontFamily: _family,
    fontFamilyFallback: kXFontFallback,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    color: XColors.secondaryText,
    height: 1.25,
  );
  static const TextStyle count = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: kXFontFallback,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    color: XColors.secondaryText,
  );
  static const TextStyle tabSelected = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: kXFontFallback,
    fontSize: 15,
    fontWeight: FontWeight.w700,
    color: XColors.white,
  );
  static const TextStyle tabUnselected = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: kXFontFallback,
    fontSize: 15,
    fontWeight: FontWeight.w500,
    color: XColors.secondaryText,
  );
  static const TextStyle badge = TextStyle(
    fontFamily: _family,
    fontFamilyFallback: kXFontFallback,
    fontSize: 11,
    fontWeight: FontWeight.w700,
    color: XColors.onAccent,
    height: 1.0,
  );
  static const TextStyle title = TextStyle(
    // profile name / page titles
    fontFamily: _family,
    fontFamilyFallback: kXFontFallback,
    fontSize: 20,
    fontWeight: FontWeight.w800,
    color: XColors.primaryText,
  );
}

class CampusTypography {
  const CampusTypography(this.palette);
  static CampusTypography of(BuildContext context) =>
      CampusTypography(CampusPalette.of(context));
  final CampusPalette palette;
  TextStyle get name => XText.name.copyWith(color: palette.primaryText);
  TextStyle get handle => XText.handle.copyWith(color: palette.secondaryText);
  TextStyle get body => XText.body.copyWith(color: palette.primaryText);
  TextStyle get link => XText.link.copyWith(color: palette.link);
  TextStyle get meta => XText.meta.copyWith(color: palette.secondaryText);
  TextStyle get count => XText.count.copyWith(color: palette.secondaryText);
  TextStyle get tabSelected => XText.tabSelected.copyWith(color: palette.white);
  TextStyle get tabUnselected =>
      XText.tabUnselected.copyWith(color: palette.secondaryText);
  TextStyle get badge => XText.badge.copyWith(color: palette.onAccent);
  TextStyle get title => XText.title.copyWith(color: palette.primaryText);
}

/// Dimensions in dp (px / 2.75), source frame in README.
class XDims {
  XDims._();
  // header (avatar · logo · right icon)
  static const double toolbarHeight = 48; // preserve a full touch row
  static const double headerAvatar = 32; // 88px
  static const double headerLogo = 24; // 64px wide mark
  static const double headerIcon = 24; // glyph 53px ≈ 20dp in a 24dp box
  static const double headerSidePadding =
      16; // right glyph edge 59px from screen edge

  // tab bar
  static const double tabBarHeight = 48; // one value app-wide (scroll-measure)
  static const double tabHPadding =
      16; // indicator overhangs text by 48px each side
  static const double tabIndicatorHeight = 2; // 6px
  static const double tabIndicatorRadius = 2;

  static const double divider = 0.5; // 1–2px line

  // post row
  static const double postPadTop = 16; // divider 431 → avatar top 475 = 44px
  static const double postPadLeft = 12; // avatar x 33px
  static const double postPadRight = 12; // card right edge 1045 → 35px
  static const double avatar = 42; // 118px
  static const double avatarGap = 12; // avatar right 151 → text 186
  static const double contentLeft =
      postPadLeft + avatar + avatarGap; // 66 (186px ≈ 67.6)
  static const double nameToBody =
      2; // name top 473, body top 535 (22.5dp pitch)
  static const double verifiedSize = 17;
  static const double moreIcon = 18; // ⋮ at right

  // image card
  static const double mediaTop = 12; // last text line → card 30px
  static const double mediaRadius =
      12; // corner fit ≈ 27–30px (10–11dp); rounded up
  static const double mediaBorder = 0.5;

  // action row
  static const double actionTop =
      10; // card bottom 1933 → icon top 1969 (13dp) minus box inset
  static const double actionIcon = 18; // glyph 38px ≈ 14dp
  static const double actionBottom = 10; // icon bottom 2005 → divider 2040
  static const double actionRowHeight = 38;
  static const double actionCountGap = 4; // icon right 221 → digit 238

  // FAB
  static const double fab = 56; // 158px circle
  static const double fabIcon = 28;
  static const double fabRight = 16; // 1080-1034 = 46px
  static const double fabAboveNav = 16; // fab bottom 2195 → nav top 2241

  // bottom nav
  static const double navBarHeight = 48; // + system gesture inset
  static const double navIcon = 26; // glyph 57px ≈ 21dp
  static const double badgeSize = 18; // 49px
  static const Offset badgeOffset = Offset(6, -7); // from icon centre
}

/// The actual measured paragraph relative to its complete touch target.
typedef XSelectionLabelGeometry = ({
  double width,
  double centerOffset,
  double tabWidth,
});

/// A continuously tracking selection stroke. TabBar owns location and
/// motion; this decoration only changes paint color and a small mid-travel
/// stretch, never scheduling widget builds on animated frames.
class XSelectionStroke extends Decoration {
  const XSelectionStroke({
    this.color = XColors.schoolAccent,
    this.position,
    this.sectionColors,
    this.elastic = true,
    this.pill = false,
    this.halo = false,
    this.decorateTravel = true,
    this.labelGeometry,
  });
  final Color color;
  final Animation<double>? position;
  final List<Color>? sectionColors;
  final bool elastic;
  final bool pill, halo;

  /// Native TabBar already supplies continuously stretched edges. On the
  /// home strip, do not add a second pulse at every intermediate index.
  final bool decorateTravel;

  /// Actual measured ink bounds relative to each full hit target.
  final XSelectionLabelGeometry? Function(int index)? labelGeometry;

  static const double height = 2;
  static const double maxWidth = 30;
  static const double bottomInset = 2;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _XSelectionPainter(
    color,
    position,
    sectionColors,
    elastic,
    pill,
    halo,
    decorateTravel,
    labelGeometry,
  );
}

class _XSelectionPainter extends BoxPainter {
  _XSelectionPainter(
    this.color,
    this.position,
    this.sectionColors,
    this.elastic,
    this.pill,
    this.halo,
    this.decorateTravel,
    this.labelGeometry,
  );
  final Color color;
  final Animation<double>? position;
  final List<Color>? sectionColors;
  final bool elastic;
  final bool pill, halo;
  final bool decorateTravel;
  final XSelectionLabelGeometry? Function(int index)? labelGeometry;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null || size.isEmpty) return;
    var accent = color;
    final colors = sectionColors;
    final raw = position?.value;
    double fraction = 0;
    XSelectionLabelGeometry? label;
    if (raw != null && raw.isFinite && colors != null && colors.isNotEmpty) {
      final value = raw.clamp(0.0, (colors.length - 1).toDouble());
      final lower = value.floor();
      final upper = value.ceil();
      fraction = value - lower;
      final a = labelGeometry?.call(lower);
      final b = labelGeometry?.call(upper);
      if (a != null && b != null) {
        label = (
          width: a.width + (b.width - a.width) * fraction,
          centerOffset:
              a.centerOffset + (b.centerOffset - a.centerOffset) * fraction,
          tabWidth: a.tabWidth + (b.tabWidth - a.tabWidth) * fraction,
        );
      } else {
        label = a ?? b;
      }
      accent = elastic
          ? Color.lerp(colors[lower], colors[upper], fraction)!
          : colors[value.round()];
    }
    if (halo) {
      final center = offset + size.center(Offset.zero);
      final bounds = Rect.fromCenter(
        center: center,
        width: size.width,
        height: size.height,
      );
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = RadialGradient(
            radius: .5,
            colors: [
              accent.withValues(alpha: .18),
              accent.withValues(alpha: 0),
            ],
          ).createShader(bounds),
      );
      canvas.drawCircle(
        Offset(center.dx, bounds.bottom - 6),
        2.2,
        Paint()..color = accent,
      );
      return;
    }
    if (pill) {
      // TabBar already supplies the elastic leading/trailing edges, including
      // live TabBarView swipes. Keep the actual label and hit target fixed.
      final t = elastic && decorateTravel ? 4 * fraction * (1 - fraction) : 0.0;
      final pillRect = Rect.fromCenter(
        center: offset + size.center(Offset.zero),
        width: (size.width - 4).clamp(0.0, size.width),
        height: (size.height - 14 - 3 * t).clamp(0.0, 36.0),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(pillRect, const Radius.circular(20)),
        Paint()..color = accent.withValues(alpha: .16 + .035 * t),
      );
      return;
    }
    final extension = elastic && decorateTravel
        ? 10 * (1 - (2 * fraction - 1).abs())
        : 0.0;
    // A simple underline belongs to the actual word, not the lock/group
    // glyph nor the enlarged 48dp target. Keep a short stretch derived from
    // the real native indicator rectangle while it moves; no extra clock.
    final width = label == null
        ? (size.width * .75).clamp(0.0, XSelectionStroke.maxWidth + extension)
        : (label.width + (size.width - label.tabWidth).clamp(0.0, 10.0)).clamp(
            0.0,
            size.width,
          );
    final rect = Rect.fromLTWH(
      offset.dx + (size.width - width) / 2 + (label?.centerOffset ?? 0),
      offset.dy +
          size.height -
          XSelectionStroke.height -
          XSelectionStroke.bottomInset,
      width,
      XSelectionStroke.height,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(1)),
      Paint()..color = accent,
    );
  }
}

/// Actual app-wide light and dark themes; changes preserve the Navigator,
/// route elements, scroll position and focus. A separate opt-in reveal owns
/// the brief visual transition instead of rebuilding a second live page.
ThemeData buildXTheme({
  Brightness brightness = Brightness.dark,
  CampusAccent accent = CampusAccent.blue,
  Color? customAccent,
  DockStyle style = DockStyle.capsule,
  bool hasBackdrop = false,
  MotionStyle motion = MotionStyle.vivid,
  CampusPalette? accentPaint,
}) {
  assert(
    accentPaint == null ||
        (accentPaint.isDark == (brightness == Brightness.dark) &&
            accentPaint.accent == accent &&
            accentPaint.customAccent == customAccent &&
            accentPaint.style == style &&
            accentPaint.hasBackdrop == hasBackdrop),
  );
  final p =
      accentPaint ??
      CampusPalette.forBrightness(
        brightness,
        accent: accent,
        customAccent: customAccent,
        style: style,
        hasBackdrop: hasBackdrop,
      );
  final type = CampusTypography(p);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: p.selectionAccent,
    onPrimary: p.isDark ? p.background : p.onAccent,
    secondary: p.selectionAccent,
    onSecondary: p.isDark ? p.background : p.onAccent,
    surface: p.surface,
    onSurface: p.primaryText,
    surfaceContainerLow: p.raisedSurface,
    surfaceContainer: p.raisedSurface,
    surfaceContainerHigh: p.field,
    onSurfaceVariant: p.secondaryText,
    outline: p.strongBorder,
    error: p.danger,
    onError: p.isDark ? p.background : Colors.white,
  );
  return ThemeData(
    useMaterial3: false,
    extensions: [p],
    fontFamily: kXFont,
    fontFamilyFallback: kXFontFallback,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.background,
    canvasColor: p.background,
    dividerColor: p.divider,
    splashColor: p.pressed,
    highlightColor: p.pressed,
    splashFactory: NoSplash.splashFactory,
    dividerTheme: DividerThemeData(
      color: p.divider,
      thickness: XDims.divider,
      space: XDims.divider,
    ),
    iconTheme: IconThemeData(color: p.navIcon, size: XDims.headerIcon),
    textTheme: TextTheme(
      bodyMedium: type.body,
      bodySmall: type.meta,
      titleMedium: type.name,
      titleLarge: type.title,
      labelLarge: type.tabSelected,
      labelSmall: type.count,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: p.headerBg,
      foregroundColor: p.primaryText,
      elevation: 0,
      centerTitle: false,
      toolbarHeight: XDims.toolbarHeight,
      iconTheme: IconThemeData(color: p.navIcon, size: XDims.headerIcon),
      systemOverlayStyle: p.systemOverlay,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: p.white,
      unselectedLabelColor: p.secondaryText,
      labelStyle: type.tabSelected,
      unselectedLabelStyle: type.tabUnselected,
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: p.divider,
      dividerHeight: XDims.divider,
      labelPadding: const EdgeInsets.symmetric(horizontal: XDims.tabHPadding),
      indicator: XSelectionStroke(color: p.selectionAccent),
      tabAlignment: TabAlignment.start,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: p.accentFill,
      foregroundColor: p.onAccent,
      elevation: 0,
      shape: const CircleBorder(),
      sizeConstraints: const BoxConstraints.tightFor(
        width: XDims.fab,
        height: XDims.fab,
      ),
      iconSize: XDims.fabIcon,
    ),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
      backgroundColor: p.navBarBg,
      selectedItemColor: p.schoolAccent,
      unselectedItemColor: p.secondaryText,
      showSelectedLabels: false,
      showUnselectedLabels: false,
      type: BottomNavigationBarType.fixed,
      elevation: 0,
      selectedIconTheme: const IconThemeData(size: XDims.navIcon),
      unselectedIconTheme: const IconThemeData(size: XDims.navIcon),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: p.selectionAccent,
      selectionColor: p.selectionAccent.withValues(alpha: .28),
      selectionHandleColor: p.selectionAccent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.field,
      hintStyle: TextStyle(color: p.secondaryText, fontSize: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(p.panelRadius)),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: p.background,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(shape: const CircleBorder()),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: const StadiumBorder()),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        backgroundColor: p.accentFill,
        foregroundColor: p.onAccent,
        disabledBackgroundColor: p.field,
        disabledForegroundColor: p.secondaryText,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        shape: const StadiumBorder(),
        backgroundColor: p.accentFill,
        foregroundColor: p.onAccent,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.raisedSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(
          Radius.circular(
            p.minimal
                ? 9
                : p.soft
                ? 25
                : 20,
          ),
        ),
        side: BorderSide(color: p.divider),
      ),
      titleTextStyle: type.title,
      contentTextStyle: type.body,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.raisedSurface,
      modalBackgroundColor: p.raisedSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(
            p.minimal
                ? 10
                : p.soft
                ? 28
                : 20,
          ),
        ),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.raisedSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: p.divider),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.raisedSurface,
      contentTextStyle: TextStyle(color: p.primaryText, fontSize: 15),
      actionTextColor: p.blue,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: p.divider),
      ),
      behavior: SnackBarBehavior.floating,
    ),
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        TargetPlatform.android: ForumPageTransitionsBuilder(motion: motion),
        TargetPlatform.iOS: ForumIosPageTransitionsBuilder(motion: motion),
      },
    ),
  );
}

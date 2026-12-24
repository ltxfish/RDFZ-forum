// X (Twitter) Android dark look for 人大附中论坛 (campus.rdfz.forum).
// Drop at: lib/theme/x_theme.dart  ->  import 'package:tweaxy/theme/x_theme.dart';
// Every number is measured from Ramirez's X screen recordings (1080x2400,
// dpr 2.75 => dp = px / 2.75); see parts/theme/README.md for the source frame
// of each value. Chrome is black/white; images keep FULL COLOR; X accents kept.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One font setting for the whole app (0.3.1). 'Roboto' is exactly what Material
/// already asks for on Android, so on the phone nothing changes: Chinese falls
/// back to the system CJK face (MiSans / Noto CJK). Every TextStyle in lib/
/// carries these so button / tab styles that bypass the theme can't fall to
/// the bare engine default (tofu in flutter_test).
const String kXFont = 'Roboto';
const List<String> kXFontFallback = ['MiSans', 'Noto Sans CJK SC', 'NotoSansSC', 'sans-serif'];

/// Colors. Measured values are noted; where H.264 compression dims thin lines
/// or the state never appears on screen, X's canonical dark value is used.
class XColors {
  XColors._();

  // --- chrome (black / white) ---
  static const Color background = Color(0xFF000000); // measured #030303 (codec black)
  static const Color surface = Color(0xFF000000);
  static const Color primaryText = Color(0xFFE7E9EA); // body/name text, near-white
  static const Color white = Color(0xFFFFFFFF); // selected tab, tab indicator, logo
  static const Color secondaryText = Color(0xFF71767B); // handle·time, counts, inactive tabs (AA peak measured #828386)
  static const Color icon = Color(0xFF71767B); // action-row icons
  static const Color navIcon = Color(0xFFE7E9EA); // bottom-nav + header icons (white)
  static const Color divider = Color(0xFF2F3336); // measured #181818..#2D2C2F on a 1–2px line
  static const Color cardBorder = Color(0xFF2F3336); // image card hairline, measured #333333
  static const Color pressed = Color(0x1AE7E9EA);

  // --- accents (keep colour: Ramirez "主题是黑白，但是要有其他颜色啊") ---
  static const Color blue = Color(0xFF1D9BF0); // FAB measured #1C99EE/#1E98EE
  static const Color verified = Color(0xFF1D9BF0); // badge measured #1C99EC
  static const Color link = Color(0xFF1D9BF0); // 显示更多 / URLs / 显示原文
  static const Color badge = Color(0xFF1D9BF0); // notification dot measured #1E9AF2
  static const Color onAccent = Color(0xFFFFFFFF);
  static const Color like = Color(0xFFF91880); // X canonical (liked state not in videos)
  static const Color likeSplash = Color(0x1AF91880);
  /// X destructive red (删除 / 取消关注 / 清除本机数据 / over-limit ring). 0.3.1.
  static const Color danger = Color(0xFFF4212E);
  static const Color repost = Color(0xFF00BA7C); // X canonical (reposted state not in videos)
  static const Color repostSplash = Color(0x1A00BA7C);
  static const Color replySplash = Color(0x1A1D9BF0);

  // --- translucent bars (measured in scroll video) ---
  /// Bottom nav: white card (L≈245) under it reads L≈95 => black at ~60% + blur.
  static const Color navBarBg = Color(0x99000000);
  /// Header + tab bar while scrolling over content: photo whites ~240 read ~110–180
  /// => ~45–55% black + blur; status-bar strip is darker (~85–90%).
  static const Color headerBg = Color(0xA6000000);
  static const Color statusBarScrim = Color(0xE0000000);
  static const double barBlurSigma = 12; // visual estimate, blur radius not measurable exactly
}

/// Text styles (sp as seen on his phone, CJK glyph ≈ 0.92 em).
class XText {
  XText._();
  static const String _family = kXFont; // = Android Material default; CJK via fallback / system
  static const double bodyLineHeight = 1.28; // 56px pitch / 16sp / 2.75

  static const TextStyle name = TextStyle(
      fontFamily: _family, fontFamilyFallback: kXFontFallback, fontSize: 16, fontWeight: FontWeight.w700, color: XColors.primaryText, height: 1.28);
  static const TextStyle handle = TextStyle(
      fontFamily: _family, fontFamilyFallback: kXFontFallback, fontSize: 16, fontWeight: FontWeight.w400, color: XColors.secondaryText, height: 1.28);
  static const TextStyle body = TextStyle(
      fontFamily: _family, fontFamilyFallback: kXFontFallback, fontSize: 16, fontWeight: FontWeight.w400, color: XColors.primaryText, height: bodyLineHeight);
  static const TextStyle link = TextStyle(
      fontFamily: _family, fontFamilyFallback: kXFontFallback, fontSize: 16, fontWeight: FontWeight.w400, color: XColors.link, height: bodyLineHeight);
  static const TextStyle meta = TextStyle( // 来自 校园 / 翻译自英语 line
      fontFamily: _family, fontFamilyFallback: kXFontFallback, fontSize: 14, fontWeight: FontWeight.w400, color: XColors.secondaryText, height: 1.25);
  static const TextStyle count = TextStyle(
      fontFamily: _family, fontFamilyFallback: kXFontFallback, fontSize: 13, fontWeight: FontWeight.w400, color: XColors.secondaryText);
  static const TextStyle tabSelected = TextStyle(
      fontFamily: _family, fontFamilyFallback: kXFontFallback, fontSize: 15, fontWeight: FontWeight.w700, color: XColors.white);
  static const TextStyle tabUnselected = TextStyle(
      fontFamily: _family, fontFamilyFallback: kXFontFallback, fontSize: 15, fontWeight: FontWeight.w700, color: XColors.secondaryText);
  static const TextStyle badge = TextStyle(
      fontFamily: _family, fontFamilyFallback: kXFontFallback, fontSize: 11, fontWeight: FontWeight.w700, color: XColors.onAccent, height: 1.0);
  static const TextStyle title = TextStyle( // profile name / page titles
      fontFamily: _family, fontFamilyFallback: kXFontFallback, fontSize: 20, fontWeight: FontWeight.w800, color: XColors.primaryText);
}

/// Dimensions in dp (px / 2.75), source frame in README.
class XDims {
  XDims._();
  // header (avatar · logo · right icon)
  static const double toolbarHeight = 53; // logo centre → tab text centre = 147px
  static const double headerAvatar = 32; // 88px
  static const double headerLogo = 24; // 64px wide mark
  static const double headerIcon = 24; // glyph 53px ≈ 20dp in a 24dp box
  static const double headerSidePadding = 16; // right glyph edge 59px from screen edge

  // tab bar
  static const double tabBarHeight = 48; // one value app-wide (scroll-measure)
  static const double tabHPadding = 16; // indicator overhangs text by 48px each side
  static const double tabIndicatorHeight = 2; // 6px
  static const double tabIndicatorRadius = 2;

  static const double divider = 0.5; // 1–2px line

  // post row
  static const double postPadTop = 16; // divider 431 → avatar top 475 = 44px
  static const double postPadLeft = 12; // avatar x 33px
  static const double postPadRight = 12; // card right edge 1045 → 35px
  static const double avatar = 42; // 118px
  static const double avatarGap = 12; // avatar right 151 → text 186
  static const double contentLeft = postPadLeft + avatar + avatarGap; // 66 (186px ≈ 67.6)
  static const double nameToBody = 2; // name top 473, body top 535 (22.5dp pitch)
  static const double verifiedSize = 17;
  static const double moreIcon = 18; // ⋮ at right

  // image card
  static const double mediaTop = 12; // last text line → card 30px
  static const double mediaRadius = 12; // corner fit ≈ 27–30px (10–11dp); rounded up
  static const double mediaBorder = 0.5;

  // action row
  static const double actionTop = 10; // card bottom 1933 → icon top 1969 (13dp) minus box inset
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
  static const double navBarHeight = 53; // + MediaQuery bottom inset (bar measured 159px incl. gesture inset)
  static const double navIcon = 26; // glyph 57px ≈ 21dp
  static const double badgeSize = 18; // 49px
  static const Offset badgeOffset = Offset(6, -7); // from icon centre
}

/// App-wide ThemeData (Material 3 off for X-like flat chrome).
ThemeData buildXTheme() {
  const scheme = ColorScheme.dark(
    primary: XColors.blue,
    onPrimary: XColors.onAccent,
    secondary: XColors.blue,
    onSecondary: XColors.onAccent,
    surface: XColors.surface,
    onSurface: XColors.primaryText,
    error: XColors.danger,
  );
  return ThemeData(
    useMaterial3: false,
    fontFamily: kXFont,
    fontFamilyFallback: kXFontFallback,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: XColors.background,
    canvasColor: XColors.background,
    dividerColor: XColors.divider,
    splashColor: XColors.pressed,
    highlightColor: XColors.pressed,
    splashFactory: NoSplash.splashFactory, // X 是按下变色，没有水波纹
    dividerTheme: const DividerThemeData(color: XColors.divider, thickness: XDims.divider, space: XDims.divider),
    iconTheme: const IconThemeData(color: XColors.navIcon, size: XDims.headerIcon),
    textTheme: const TextTheme(
      bodyMedium: XText.body,
      bodySmall: XText.meta,
      titleMedium: XText.name,
      titleLarge: XText.title,
      labelLarge: XText.tabSelected,
      labelSmall: XText.count,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: XColors.headerBg,
      elevation: 0,
      centerTitle: true,
      toolbarHeight: XDims.toolbarHeight,
      iconTheme: IconThemeData(color: XColors.navIcon, size: XDims.headerIcon),
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: XColors.white,
      unselectedLabelColor: XColors.secondaryText,
      labelStyle: XText.tabSelected,
      unselectedLabelStyle: XText.tabUnselected,
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: XColors.divider,
      dividerHeight: XDims.divider,
      labelPadding: EdgeInsets.symmetric(horizontal: XDims.tabHPadding),
      indicator: UnderlineTabIndicator(
        borderSide: BorderSide(color: XColors.white, width: XDims.tabIndicatorHeight),
        borderRadius: BorderRadius.all(Radius.circular(XDims.tabIndicatorRadius)),
      ),
      tabAlignment: TabAlignment.start,
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: XColors.blue,
      foregroundColor: XColors.onAccent,
      elevation: 4,
      shape: CircleBorder(),
      sizeConstraints: BoxConstraints.tightFor(width: XDims.fab, height: XDims.fab),
      iconSize: XDims.fabIcon,
    ),
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      backgroundColor: XColors.navBarBg,
      selectedItemColor: XColors.navIcon,
      unselectedItemColor: XColors.navIcon,
      showSelectedLabels: false,
      showUnselectedLabels: false,
      type: BottomNavigationBarType.fixed,
      elevation: 0,
      selectedIconTheme: IconThemeData(size: XDims.navIcon),
      unselectedIconTheme: IconThemeData(size: XDims.navIcon),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: XColors.blue,
      selectionColor: Color(0x551D9BF0),
      selectionHandleColor: XColors.blue,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Color(0xFF202327), // X search pill
      hintStyle: TextStyle(color: XColors.secondaryText, fontSize: 15),
      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(999)), borderSide: BorderSide.none),
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: XColors.blue,
      contentTextStyle: TextStyle(color: XColors.onAccent, fontSize: 15),
      behavior: SnackBarBehavior.floating,
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
    }),
  );
}

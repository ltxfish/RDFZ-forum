// Local style constants for the compose + post-detail part.
//
// These mirror X (Twitter) Android dark ("Lights out") values. When the shared
// `package:tweaxy/theme/x_theme.dart` lands, the integrator may point each
// constant at the matching XColors/XText/XDims member — every widget in this
// part reads colours/sizes ONLY through this file, so that is a one-file edit.

import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

class CdColors {
  CdColors._();
  static const Color bg = Color(0xFF000000); // X lights-out background
  static const Color text = Color(0xFFE7E9EA); // primary text
  static const Color muted = Color(0xFF71767B); // handle / time / icons
  static const Color divider = Color(0xFF2F3336); // hairlines
  static const Color blue = Color(0xFF1D9BF0); // 发帖 pill, links, verified
  static const Color blueDisabled = Color(0xFF0F4E78); // 发帖 pill disabled
  static const Color like = Color(0xFFF91880); // liked heart
  static const Color repost = Color(0xFF00BA7C); // reposted
  static const Color warn = Color(0xFFFFD400); // ring ≤20 left
  static const Color error = Color(0xFFF4212E); // ring over limit
  static const Color chipBorder = Color(0xFF536471);
  static const Color field = Color(0xFF202327); // reply bar field
}

class CdDims {
  CdDims._();
  static const double avatar = 40; // compose / detail author avatar
  static const double replyAvatar = 40; // reply tiles (same as feed)
  static const double barAvatar = 32; // reply composer bar avatar
  static const double sidePad = 16;
  static const double imageRadius = 16; // X media corner radius
  static const double pillHeight = 32; // 发帖 / 回复 pill
  static const double ring = 26; // char-limit ring diameter
  static const int charLimit = 280; // X non-premium limit
  static const int ringWarnAt = 20; // number shows when ≤20 left
}

class CdText {
  CdText._();
  static const TextStyle body = TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
    color: CdColors.text,
    fontSize: 15,
    height: 1.33,
  );
  static const TextStyle detailBody = TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
    color: CdColors.text,
    fontSize: 17,
    height: 1.35,
  );
  static const TextStyle compose = TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
    color: CdColors.text,
    fontSize: 19,
    height: 1.3,
  );
  static const TextStyle composeHint = TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
    color: CdColors.muted,
    fontSize: 19,
    height: 1.3,
  );
  static const TextStyle name = TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
    color: CdColors.text,
    fontSize: 15,
    fontWeight: FontWeight.w700,
  );
  static const TextStyle muted = TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: CdColors.muted, fontSize: 15);
  static const TextStyle small = TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: CdColors.muted, fontSize: 13);
  static const TextStyle title = TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
    color: CdColors.text,
    fontSize: 20,
    fontWeight: FontWeight.w700,
  );
  static const TextStyle stat = TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
    color: CdColors.text,
    fontSize: 14,
    fontWeight: FontWeight.w700,
  );
}

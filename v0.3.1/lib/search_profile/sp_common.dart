// Shared bits for the search + profile pages (part "search-profile").
// RDFZ Forum 0.3.0 – X (Twitter) Android look, dark "lights out" theme.
//
// Colours are kept local (SpColors) so this part compiles on its own. When the
// shared theme part lands, the integrator may alias these to XColors – the
// values below are the standard X dark-theme values.
import 'dart:io' show File;

import 'package:flutter/material.dart';
import 'package:tweaxy/util/format.dart' as fmt;
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

class SpColors {
  SpColors._();
  static const Color bg = Color(0xFF000000);
  static const Color text = Color(0xFFE7E9EA);
  static const Color muted = Color(0xFF71767B);
  static const Color divider = Color(0xFF2F3336);
  static const Color blue = Color(0xFF1D9BF0);
  static const Color field = Color(0xFF202327);
  static const Color like = Color(0xFFF91880);
  static const Color repost = Color(0xFF00BA7C);
  static const Color chip = Color(0xFF16181C);
  static const Color buttonBorder = Color(0xFF536471);
}

/// Lightweight view models. The integrator maps the shared `Post`,
/// `UserProfile` and `Group` from `package:tweaxy/data/models.dart` onto these
/// (prefixed `Sp` so they never clash with the shared names).
class SpPost {
  const SpPost({
    required this.id,
    required this.author,
    required this.handle,
    required this.text,
    this.glyph = Icons.person,
    this.timeLabel = '',
    this.section = '',
    this.imageAsset,
    this.imageFile,
    this.replies = 0,
    this.reposts = 0,
    this.likes = 0,
    this.views = 0,
    this.liked = false,
    this.reposted = false,
    this.bookmarked = false,
    this.verified = false,
    this.createdAt,
  });

  final String id;
  final String author;
  final String handle; // without the leading '@'
  final String text;
  final IconData glyph;
  final String timeLabel; // e.g. '12分钟'
  final String section; // 全校 / 本班级 / 校园 / 社团
  final String? imageAsset; // e.g. 'assets/campus.jpg' – shown in FULL colour
  final String? imageFile; // absolute path of a user photo (copied by MainActivity)
  final int replies, reposts, likes, views;
  final bool liked, reposted, bookmarked, verified;
  final DateTime? createdAt;

  bool get hasMedia => imageAsset != null || imageFile != null;
}

class SpPerson {
  const SpPerson({
    required this.name,
    required this.handle,
    this.bio = '',
    this.glyph = Icons.person,
    this.verified = false,
    this.following = false,
  });
  final String name, handle, bio;
  final IconData glyph;
  final bool verified, following;
}

class SpGroup {
  const SpGroup({required this.name, this.intro = '', this.members = 0, this.glyph = Icons.groups_outlined});
  final String name, intro;
  final int members;
  final IconData glyph;
}

/// One row of the X "trending" list.
class SpTopic {
  const SpTopic({
    required this.category, // small grey line, e.g. '全校 · 趋势'
    required this.title, // bold line, e.g. '观星小队'
    this.meta = '', // grey line, e.g. '36 帖子'
    this.query, // what to search when tapped (defaults to title)
  });
  final String category, title, meta;
  final String? query;
}

/// Counts as the original app / X zh-CN show them: plain below 1000,
/// '1.8k' style for thousands (the original feed shows 1.8k), 万 from 10000.
String spCount(int n) { return fmt.xCount(n); }

String _trim(double v) {
  final s = v.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// The original app's avatars: white disc with a black monochrome glyph.
class SpAvatar extends StatelessWidget {
  const SpAvatar({super.key, this.glyph = Icons.person, this.size = 40, this.label});
  final IconData glyph;
  final double size;
  final String? label; // optional single character instead of a glyph
  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: SpColors.text, shape: BoxShape.circle),
      child: label != null
          ? Text(
              label!,
              style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: Colors.black, fontSize: size * 0.46, fontWeight: FontWeight.w700, height: 1),
            )
          : Icon(glyph, color: Colors.black, size: size * 0.6),
    );
  }
}

/// Small blue verified badge used after names.
class SpVerified extends StatelessWidget {
  const SpVerified({super.key, this.size = 17});
  final double size;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2),
    child: Icon(Icons.verified, size: size, color: SpColors.blue),
  );
}

/// Generic full-colour image (asset or file) with X's 16px rounded corners and
/// 1px hairline border.
class SpImage extends StatelessWidget {
  const SpImage({super.key, this.asset, this.file, this.radius = 16, this.aspect = 16 / 9, this.fit = BoxFit.cover});
  final String? asset, file;
  final double radius, aspect;
  final BoxFit fit;
  @override
  Widget build(BuildContext context) {
    final Widget img = asset != null
        ? Image.asset(asset!, fit: fit, errorBuilder: _err)
        : Image.file(File(file!), fit: fit, cacheWidth: 1080, errorBuilder: _err);
    return AspectRatio(
      aspectRatio: aspect,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: SpColors.divider, width: 1),
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: img),
      ),
    );
  }

  static Widget _err(BuildContext c, Object e, StackTrace? s) => const ColoredBox(color: SpColors.chip);
}

import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart';

/// Identity and functional colours remain stable across accent changes.
/// The darker ink is used on light pages and vice versa.
enum ForumTone {
  sky(0xFF65CEFF, 0xFF2275DE, 0xFF135FA9, 0xFF84C8FF),
  mint(0xFF4BDCB2, 0xFF008975, 0xFF006F60, 0xFF65D7BC),
  violet(0xFFB2A0FF, 0xFF6855DA, 0xFF6543B8, 0xFFBBAAFF),
  coral(0xFFFF9283, 0xFFE23B54, 0xFFB33445, 0xFFFF938A),
  orange(0xFFFFC460, 0xFFF47921, 0xFF9B4A04, 0xFFFFBE73),
  pink(0xFFFF99C9, 0xFFD04186, 0xFFA22F70, 0xFFFFA2D2),
  cyan(0xFF53D7F5, 0xFF0095AF, 0xFF006D80, 0xFF71DEED),
  leaf(0xFF80E180, 0xFF23A256, 0xFF1A7238, 0xFF8ADA9E);

  const ForumTone(this.start, this.end, this.onLight, this.onDark);
  final int start, end, onLight, onDark;
  Color ink(CampusPalette p) => Color(p.isDark ? onDark : onLight);
  LinearGradient get gradient => LinearGradient(
    begin: const Alignment(-.32, -1),
    end: const Alignment(.32, 1),
    colors: [Color(start), Color(end)],
  );

  static ForumTone author(String handle) {
    final id = (handle.startsWith('@') ? handle.substring(1) : handle)
        .toLowerCase();
    return switch (id) {
      'rdfzer' => sky,
      'focus' => mint,
      'orbit' => violet,
      'radio' => coral,
      'read' => orange,
      'court' => cyan,
      _ =>
        values[id.codeUnits.fold<int>(0, (a, b) => (31 * a + b) & 0xffff) %
            values.length],
    };
  }
}

/// Only used for missing portraits. Uploaded images keep their own colours.
class ForumAvatar extends StatelessWidget {
  const ForumAvatar({
    super.key,
    required this.identity,
    required this.size,
    this.glyph,
    this.label,
  });
  final String identity;
  final double size;
  final IconData? glyph;
  final String? label;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: ForumTone.author(identity).gradient,
    ),
    child: label != null && label!.isNotEmpty
        ? Text(
            label!.characters.first,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              color: Colors.white,
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              height: 1.1,
              fontSize: size * .44,
              fontWeight: FontWeight.w700,
            ),
          )
        : Icon(
            glyph ?? Icons.person_rounded,
            size: size * .56,
            color: Colors.white,
          ),
  );
}

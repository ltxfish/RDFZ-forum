// Shared feed-action wrappers. The actual PostTile cells and these legacy
// entry points now use one reversible ink/number motion instead of confetti.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/util/format.dart' as fmt;
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/x_icons.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';
import 'package:tweaxy/widgets/motion/reaction_motion.dart';

abstract final class ActionMotion {
  static const likeMs = 240;
  static const repostMs = 185;
  static const bookmarkMs = 240;
  static const countMs = 165;
}

class LikeButton extends StatelessWidget {
  const LikeButton({
    super.key,
    required this.liked,
    required this.count,
    required this.onTap,
    this.iconSize = 18.75,
    this.showCount = true,
  });
  final bool liked, showCount;
  final int count;
  final VoidCallback onTap;
  final double iconSize;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return _ActionTap(
      label: '喜欢，$count',
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ReactionGlyph(
            active: liked,
            bookmark: false,
            size: iconSize,
            neutral: p.secondaryText,
            accent: p.like,
          ),
          if (showCount) ...[
            const SizedBox(width: 4),
            AnimatedCount(
              count: count,
              color: liked ? p.like : p.secondaryText,
            ),
          ],
        ],
      ),
    );
  }
}

class RepostButton extends StatelessWidget {
  const RepostButton({
    super.key,
    required this.reposted,
    required this.count,
    required this.onTap,
    this.iconSize = 18.75,
  });
  final bool reposted;
  final int count;
  final VoidCallback onTap;
  final double iconSize;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final c = reposted ? p.repost : p.secondaryText;
    return _ActionTap(
      label: '转发，$count',
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          XIcon(XIcons.repost, size: iconSize, color: c),
          const SizedBox(width: 4),
          AnimatedCount(count: count, color: c),
        ],
      ),
    );
  }
}

class BookmarkButton extends StatelessWidget {
  const BookmarkButton({
    super.key,
    required this.bookmarked,
    required this.onTap,
    this.iconSize = 18.75,
  });
  final bool bookmarked;
  final VoidCallback onTap;
  final double iconSize;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return _ActionTap(
      label: bookmarked ? '取消收藏' : '收藏',
      onTap: onTap,
      child: ReactionGlyph(
        active: bookmarked,
        bookmark: true,
        size: iconSize,
        neutral: p.secondaryText,
        accent: p.blue,
      ),
    );
  }
}

class AnimatedCount extends StatelessWidget {
  const AnimatedCount({
    super.key,
    required this.count,
    required this.color,
    this.fontSize = 13,
  });
  final int count;
  final Color color;
  final double fontSize;
  static String format(int n) => fmt.xCount(n);
  @override
  Widget build(BuildContext context) => ReactionCount(
    count: count,
    style: TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: color,
      fontSize: fontSize,
      height: 1.2,
    ),
  );
}

class _ActionTap extends StatelessWidget {
  const _ActionTap({
    required this.label,
    required this.child,
    required this.onTap,
  });
  final String label;
  final Widget child;
  final VoidCallback onTap;
  void _activate() {
    HapticFeedback.selectionClick();
    onTap();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    onTap: _activate,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: _activate,
      child: ElasticPress(
        tint: CampusPalette.of(context).pressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(child: child),
        ),
      ),
    ),
  );
}

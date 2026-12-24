// Tweet building blocks, adapted from TweaXy's components/HomePage/Tweet/tweet.dart
// (MIT, see LICENSE).
//
// Exact from snapshot: classes `Avatar`, `TweetInteractions`; identifier
// `photoView`; widget keys 'tweet_container_key', 'reply_button',
// 'repost_button'; labels '回复', '转发', '点赞', '收藏', '分享', '浏览量'.
// Layout/sizes/colors are inferred (X-style action row).

import 'dart:io';

import 'package:flutter/material.dart';

import '../../../models/tweet.dart';

const Color kMuted = Color(0xFF71767B);
const Color kRepost = Color(0xFF00BA7C);
const Color kLike = Color(0xFFF91880);
const Color kAccent = Color(0xFF1D9BF0);

/// Round letter avatar (local build: no remote images).
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.radius = 20});

  final String name;
  final double radius;

  static const _palette = <Color>[
    Color(0xFF1D9BF0),
    Color(0xFF7856FF),
    Color(0xFFFF7A00),
    Color(0xFF00BA7C),
    Color(0xFFF91880),
    Color(0xFFFFD400),
  ];

  @override
  Widget build(BuildContext context) {
    final letter = name.isEmpty ? '?' : String.fromCharCode(name.runes.first);
    final color = _palette[name.hashCode.abs() % _palette.length];
    return CircleAvatar(
      radius: radius,
      backgroundColor: color.withValues(alpha: 0.22),
      child: Text(
        letter,
        style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: radius * 0.9),
      ),
    );
  }
}

/// Picture attached to a post. Supports bundled assets and local files
/// (files come from the native "photo" picker copied into app storage).
Widget photoView(String path, {double radius = 16, VoidCallback? onTap}) {
  final Widget img = path.startsWith('assets/')
      ? Image.asset(path, fit: BoxFit.cover)
      : Image.file(
          File(path),
          fit: BoxFit.cover,
          errorBuilder: (context, error, stack) => Container(
            height: 120,
            alignment: Alignment.center,
            color: const Color(0xFF16181C),
            child: const Text('图片读取失败', style: TextStyle(color: kMuted)),
          ),
        );
  return GestureDetector(
    onTap: onTap,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: AspectRatio(aspectRatio: 2, child: img),
    ),
  );
}

/// Reply / repost / like / views / save / share row under a post.
class TweetInteractions extends StatelessWidget {
  const TweetInteractions({
    super.key,
    required this.tweet,
    this.onReply,
    this.onRepost,
    this.onLike,
    this.onSave,
    this.onShare,
  });

  final Tweet tweet;
  final VoidCallback? onReply;
  final VoidCallback? onRepost;
  final VoidCallback? onLike;
  final VoidCallback? onSave;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _Action(
            key: const ValueKey('reply_button'),
            tooltip: '回复',
            icon: Icons.chat_bubble_outline,
            count: tweet.commentsCount,
            active: tweet.isUserCommented,
            activeColor: kAccent,
            onTap: onReply,
          ),
          _Action(
            key: const ValueKey('repost_button'),
            tooltip: '转发',
            icon: Icons.repeat,
            count: tweet.retweetsCount,
            active: tweet.isUserRetweeted,
            activeColor: kRepost,
            onTap: onRepost,
          ),
          _Action(
            tooltip: '点赞',
            icon: tweet.isUserLiked ? Icons.favorite : Icons.favorite_border,
            count: tweet.likesCount,
            active: tweet.isUserLiked,
            activeColor: kLike,
            onTap: onLike,
          ),
          _Action(
            tooltip: '浏览量',
            icon: Icons.bar_chart,
            count: tweet.viewsCount,
            active: false,
            activeColor: kAccent,
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Action(
                tooltip: '收藏',
                icon: tweet.isUserSaved ? Icons.bookmark : Icons.bookmark_border,
                active: tweet.isUserSaved,
                activeColor: kAccent,
                onTap: onSave,
              ),
              _Action(
                tooltip: '分享',
                icon: Icons.ios_share,
                active: false,
                activeColor: kAccent,
                onTap: onShare,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.active,
    required this.activeColor,
    this.count,
    this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final bool active;
  final Color activeColor;
  final int? count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? activeColor : kMuted;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: color),
              if (count != null && count! > 0) ...[
                const SizedBox(width: 4),
                Text(compactCount(count!), style: TextStyle(color: color, fontSize: 13)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 1234 -> 1.2K (format inferred).
String compactCount(int n) {
  if (n >= 10000) return '${(n / 10000).toStringAsFixed(1)}万';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
  return '$n';
}

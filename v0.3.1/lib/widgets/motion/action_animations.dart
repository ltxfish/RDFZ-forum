// X-style micro animations for the post action row.
// Drop at: lib/widgets/motion/action_animations.dart
//
// Widgets:
//   LikeButton      – heart: pop + pink burst ring + 6 particle dots (like X)
//   RepostButton    – green colour + quick rotate/pop
//   BookmarkButton  – blue fill + vertical bounce
//   AnimatedCount   – count rolls up/down (old slides out, new slides in)
//
// All are stateless w.r.t. data: parent owns `active` + `count`, widget animates
// on the false->true transition only (unlike/unrepost just recolours instantly,
// as X does).
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:tweaxy/util/format.dart' as fmt;
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

class _C {
  static const like = Color(0xFFF91880); // X like pink
  static const repost = Color(0xFF00BA7C); // X repost green
  static const blue = Color(0xFF1D9BF0); // X blue
  static const idle = Color(0xFF71767B); // X secondary grey
}

/// Timings (ms). Estimates tuned to X Android feel; not frame-measured
/// (no reference video for these was provided).
class ActionMotion {
  static const likeMs = 700; // full heart burst
  static const repostMs = 350;
  static const bookmarkMs = 400;
  static const countMs = 220;
}

// ---------------------------------------------------------------- Like
class LikeButton extends StatefulWidget {
  const LikeButton({
    super.key,
    required this.liked,
    required this.count,
    required this.onTap,
    this.iconSize = 18.75,
    this.showCount = true,
  });

  final bool liked;
  final int count;
  final VoidCallback onTap;
  final double iconSize;
  final bool showCount;

  @override
  State<LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends State<LikeButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: ActionMotion.likeMs),
  );

  @override
  void didUpdateWidget(LikeButton old) {
    super.didUpdateWidget(old);
    if (!old.liked && widget.liked) {
      _c.forward(from: 0);
    } else if (!widget.liked) {
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.liked ? _C.like : _C.idle;
    return _ActionTap(
      onTap: widget.onTap,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: widget.iconSize + 4,
          height: widget.iconSize + 4,
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) {
              final t = _c.value;
              // heart: hidden 0–0.25 (burst ring), then pop 0→1.25→1
              double scale = 1;
              if (_c.isAnimating || (t > 0 && t < 1)) {
                if (t < 0.25) {
                  scale = 0.0;
                } else {
                  final p = ((t - 0.25) / 0.75).clamp(0.0, 1.0);
                  scale = Curves.elasticOut.transform(p).clamp(0.0, 1.3);
                }
              }
              return CustomPaint(
                painter: _BurstPainter(t, widget.liked),
                child: Center(
                  child: Transform.scale(
                    scale: widget.liked ? scale : 1,
                    child: Icon(
                      widget.liked ? Icons.favorite : Icons.favorite_border,
                      size: widget.iconSize,
                      color: color,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (widget.showCount) ...[
          const SizedBox(width: 2),
          AnimatedCount(count: widget.count, color: color),
        ],
      ]),
    );
  }
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.t, this.on);
  final double t;
  final bool on;

  @override
  void paint(Canvas canvas, Size size) {
    if (!on || t <= 0 || t >= 1) return;
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    // 1) ring: grows 0→1.1r and thins out during 0–0.35
    if (t < 0.35) {
      final p = t / 0.35;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (1 - p) * r * 0.9 + 0.5
        ..color = Color.lerp(_C.like.withValues(alpha: .9),
            const Color(0xFFCC8EF5), p)!;
      canvas.drawCircle(c, r * 1.1 * Curves.easeOut.transform(p), paint);
    }
    // 2) 6 particle pairs fly out 0.25–0.8 and fade
    if (t > 0.25 && t < 0.85) {
      final p = ((t - 0.25) / 0.6).clamp(0.0, 1.0);
      final dist = r * (0.9 + 0.9 * Curves.easeOut.transform(p));
      final dot = r * 0.16 * (1 - p);
      const colors = [
        Color(0xFFF91880), Color(0xFFFFB300), Color(0xFF1D9BF0),
        Color(0xFF00BA7C), Color(0xFFCC8EF5), Color(0xFFFF7A00),
      ];
      for (var i = 0; i < 6; i++) {
        final a = -math.pi / 2 + i * math.pi / 3;
        final paint = Paint()..color = colors[i];
        canvas.drawCircle(
            c + Offset(math.cos(a), math.sin(a)) * dist, dot, paint);
        final a2 = a + 0.35;
        canvas.drawCircle(
            c + Offset(math.cos(a2), math.sin(a2)) * dist * 0.85,
            dot * 0.8,
            paint..color = colors[(i + 2) % 6]);
      }
    }
  }

  @override
  bool shouldRepaint(_BurstPainter o) => o.t != t || o.on != on;
}

// ---------------------------------------------------------------- Repost
class RepostButton extends StatefulWidget {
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
  State<RepostButton> createState() => _RepostButtonState();
}

class _RepostButtonState extends State<RepostButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: ActionMotion.repostMs));

  @override
  void didUpdateWidget(RepostButton old) {
    super.didUpdateWidget(old);
    if (!old.reposted && widget.reposted) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.reposted ? _C.repost : _C.idle;
    return _ActionTap(
      onTap: widget.onTap,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        AnimatedBuilder(
          animation: _c,
          builder: (_, child) {
            final t = _c.value;
            final pop = 1 + 0.25 * math.sin(math.pi * t);
            return Transform.scale(scale: pop, child: child); // X: no spin
          },
          child: Icon(Icons.repeat_rounded, size: widget.iconSize, color: color),
        ),
        const SizedBox(width: 4),
        AnimatedCount(count: widget.count, color: color),
      ]),
    );
  }
}

// ---------------------------------------------------------------- Bookmark
class BookmarkButton extends StatefulWidget {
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
  State<BookmarkButton> createState() => _BookmarkButtonState();
}

class _BookmarkButtonState extends State<BookmarkButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: ActionMotion.bookmarkMs));

  @override
  void didUpdateWidget(BookmarkButton old) {
    super.didUpdateWidget(old);
    if (!old.bookmarked && widget.bookmarked) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _ActionTap(
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final t = _c.value;
          // drop down 3px then spring back, slight squash
          final dy = -3 * math.sin(math.pi * t) * (1 - t);
          final sy = 1 + 0.18 * math.sin(math.pi * t);
          return Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(scaleY: sy, scaleX: 2 - sy, child: child),
          );
        },
        child: Icon(
          widget.bookmarked ? Icons.bookmark : Icons.bookmark_border,
          size: widget.iconSize,
          color: widget.bookmarked ? _C.blue : _C.idle,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Count
/// Rolling counter. Uses X Chinese formatting (1234 -> 1,234; 12000 -> 1.2万).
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

  static String format(int n) { return fmt.xCount(n); }

  static String _trim(double v) {
    final s = v.toStringAsFixed(1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }

  @override
  Widget build(BuildContext context) {
    final text = format(count);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: ActionMotion.countMs),
      transitionBuilder: (child, anim) {
        final incoming = child.key == ValueKey(text);
        final begin = Offset(0, incoming ? 0.6 : -0.6);
        return ClipRect(
          child: SlideTransition(
            position: Tween(begin: begin, end: Offset.zero).animate(anim),
            child: FadeTransition(opacity: anim, child: child),
          ),
        );
      },
      child: Text(
        text,
        key: ValueKey(text),
        style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: color, fontSize: fontSize, height: 1.2),
      ),
    );
  }
}

class _ActionTap extends StatelessWidget {
  const _ActionTap({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: child,
        ),
      );
}

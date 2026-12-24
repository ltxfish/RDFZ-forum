// Fallback X-style post row used by search results and the profile tabs when
// the integrator does not pass its own `postBuilder` (normally the shared
// home-feed PostTile should be passed in so all lists look identical).
import 'package:flutter/material.dart';

import 'sp_common.dart';
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

class SpPostTile extends StatelessWidget {
  const SpPostTile({super.key, required this.post, this.onTap, this.onLike, this.onRepost, this.onBookmark});
  final SpPost post;
  final VoidCallback? onTap, onLike, onRepost, onBookmark;

  @override
  Widget build(BuildContext context) {
    final head = Row(
      children: [
        Flexible(
          child: Text(
            post.author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.text, fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
        if (post.verified) const SpVerified(),
        Flexible(
          child: Text(
            ' @${post.handle}${post.timeLabel.isEmpty ? '' : ' · ${post.timeLabel}'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.muted, fontSize: 15),
          ),
        ),
        const SizedBox(width: 4),
        const Icon(Icons.more_horiz, size: 18, color: SpColors.muted),
      ],
    );

    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: SpColors.divider, width: 0.5)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SpAvatar(glyph: post.glyph, size: 40),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  head,
                  const SizedBox(height: 2),
                  Text(post.text, style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: SpColors.text, fontSize: 15, height: 1.33)),
                  if (post.hasMedia) ...[
                    const SizedBox(height: 12),
                    SpImage(asset: post.imageAsset, file: post.imageFile),
                  ],
                  const SizedBox(height: 4),
                  _actions(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actions() {
    Widget a(IconData i, int n, Color c, VoidCallback? f) => Expanded(
      child: InkWell(
        onTap: f,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Icon(i, size: 18, color: c),
              const SizedBox(width: 4),
              Text(spCount(n), style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: c, fontSize: 13)),
            ],
          ),
        ),
      ),
    );
    return Row(
      children: [
        a(Icons.chat_bubble_outline, post.replies, SpColors.muted, onTap),
        a(Icons.repeat, post.reposts, post.reposted ? SpColors.repost : SpColors.muted, onRepost),
        a(
          post.liked ? Icons.favorite : Icons.favorite_border,
          post.likes,
          post.liked ? SpColors.like : SpColors.muted,
          onLike,
        ),
        a(Icons.bar_chart, post.views, SpColors.muted, null),
        InkWell(
          onTap: onBookmark,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(
              post.bookmarked ? Icons.bookmark : Icons.bookmark_border,
              size: 18,
              color: post.bookmarked ? SpColors.blue : SpColors.muted,
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.all(8),
          child: Icon(Icons.ios_share, size: 18, color: SpColors.muted),
        ),
      ],
    );
  }
}

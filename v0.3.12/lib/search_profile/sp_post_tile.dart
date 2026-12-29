import 'package:tweaxy/media/attachment_feedback.dart';
// Fallback X-style post row used by search results and the profile tabs when
// the integrator does not pass its own `postBuilder` (normally the shared
// home-feed PostTile should be passed in so all lists look identical).
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';
import 'package:flutter/material.dart';

import 'sp_common.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'package:tweaxy/theme/x_theme.dart'
    show CampusPalette, kXFont, kXFontFallback;

class SpPostTile extends StatelessWidget {
  const SpPostTile({
    super.key,
    required this.post,
    this.onTap,
    this.onLike,
    this.onRepost,
    this.onBookmark,
  });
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
            style: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: CampusPalette.of(context).identityText,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        CampusIdentityBadge(authorId: post.authorId),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: ' @${post.handle}',
                  style: TextStyle(
                    color: CampusPalette.of(context).identityText,
                  ),
                ),
                if (post.timeLabel.isNotEmpty)
                  TextSpan(text: ' · ${post.timeLabel}'),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: CampusPalette.of(context).secondaryText,
              fontSize: 15,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Icon(
          Icons.more_horiz,
          size: 18,
          color: CampusPalette.of(context).secondaryText,
        ),
      ],
    );

    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: CampusPalette.of(context).divider,
              width: 0.5,
            ),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SpAvatar(
              identity: post.handle,
              glyph: post.glyph,
              file: post.avatarFile,
              size: 40,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  head,
                  const SizedBox(height: 2),
                  Text(
                    post.text,
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: CampusPalette.of(context).primaryText,
                      fontSize: 15,
                      height: 1.33,
                    ),
                  ),
                  if (post.hasVideo ||
                      post.imageAsset != null ||
                      post.imageFile != null) ...[
                    const SizedBox(height: 12),
                    if (post.hasVideo)
                      InlineForumVideo(
                        filePath: post.videoFile!,
                        postId: post.id,
                      )
                    else
                      SpImage(asset: post.imageAsset, file: post.imageFile),
                  ],
                  for (final file in post.files) ...[
                    const SizedBox(height: 8),
                    ForumFileCard(name: file.name, bytes: file.bytes),
                  ],
                  const SizedBox(height: 4),
                  _actions(context),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actions(BuildContext context) {
    Widget a(IconData i, int n, Color c, VoidCallback? f) => Expanded(
      child: InkWell(
        onTap: f,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Icon(i, size: 18, color: c),
              const SizedBox(width: 4),
              Text(
                spCount(n),
                style: TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: c,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Row(
      children: [
        a(
          Icons.chat_bubble_outline,
          post.replies,
          CampusPalette.of(context).secondaryText,
          onTap,
        ),
        a(
          Icons.repeat,
          post.reposts,
          post.reposted
              ? CampusPalette.of(context).repost
              : CampusPalette.of(context).secondaryText,
          onRepost,
        ),
        a(
          post.liked ? Icons.favorite : Icons.favorite_border,
          post.likes,
          post.liked
              ? CampusPalette.of(context).like
              : CampusPalette.of(context).secondaryText,
          onLike,
        ),
        a(
          Icons.bar_chart,
          post.views,
          CampusPalette.of(context).secondaryText,
          null,
        ),
        InkWell(
          onTap: onBookmark,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(
              post.bookmarked ? Icons.bookmark : Icons.bookmark_border,
              size: 18,
              color: post.bookmarked
                  ? CampusPalette.of(context).blue
                  : CampusPalette.of(context).secondaryText,
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.all(8),
          child: Icon(
            Icons.ios_share,
            size: 18,
            color: CampusPalette.of(context).secondaryText,
          ),
        ),
      ],
    );
  }
}

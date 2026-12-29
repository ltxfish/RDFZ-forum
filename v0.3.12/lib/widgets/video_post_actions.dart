import 'package:flutter/material.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/media/media_contact.dart';
import 'package:tweaxy/widgets/motion/reaction_motion.dart';

/// A compact overlay for a readable forum post only. Drafts, private media
/// and players without a store have no public action surface.
class VideoPostActions extends StatelessWidget {
  const VideoPostActions({
    super.key,
    required this.store,
    required this.postId,
    required this.filePath,
    required this.onInteract,
  });
  final ForumStore store;
  final String postId, filePath;
  final VoidCallback onInteract;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (_, __) {
      final post = store.postById(postId);
      if (post == null || post.videoFile != filePath) {
        return const SizedBox.shrink();
      }
      void apply(void Function(Post) update) {
        final live = store.postById(postId);
        if (live == null || live.videoFile != filePath) return;
        onInteract();
        update(live);
      }

      const white = Color(0xfffafafa);
      const pink = Color(0xfff91880);
      final body = post.body.trim().replaceAll(RegExp(r'\s+'), ' ');
      return Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  store.user(post.authorId).name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    // Identity is literal white on the cinema surface,
                    // regardless of the app's light/dark accent.
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                if (body.isNotEmpty)
                  Text(
                    body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: white,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: const Color(0x902c333b),
            borderRadius: BorderRadius.circular(30),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  key: const Key('video-post-like'),
                  onPressed: () => apply(store.toggleLike),
                  style: TextButton.styleFrom(
                    foregroundColor: white,
                    minimumSize: const Size(52, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: Semantics(
                    label: post.liked
                        ? '取消喜欢，${post.likes}'
                        : '喜欢，${post.likes}',
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ReactionGlyph(
                          active: post.liked,
                          bookmark: false,
                          size: 21,
                          neutral: white,
                          accent: pink,
                        ),
                        const SizedBox(width: 6),
                        ReactionCount(
                          count: post.likes,
                          style: TextStyle(
                            color: post.liked ? pink : white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                MediaIconContact(
                  tooltip: post.bookmarked ? '取消收藏' : '收藏视频',
                  onMedia: true,
                  onPressed: () => apply(store.toggleBookmark),
                  icon: ReactionGlyph(
                    active: post.bookmarked,
                    bookmark: true,
                    size: 20,
                    neutral: white,
                    accent: const Color(0xff55b7ff),
                  ),
                ),
                if (store.inSchool(post) &&
                    MediaQuery.sizeOf(context).width >= 350)
                  MediaIconContact(
                    tooltip: '分享帖子',
                    onMedia: true,
                    icon: const Icon(Icons.ios_share_rounded),
                    onPressed: () => apply(store.share),
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

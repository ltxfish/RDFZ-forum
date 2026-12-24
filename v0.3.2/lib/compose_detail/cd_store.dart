// The ONLY file in this part that touches the shared data layer
// (`package:tweaxy/data/models.dart`, part `data`). Widgets in
// compose_screen.dart / post_detail_screen.dart work on the small view models
// below (CdUser, CdPost, CdReply) and call CdStore for actions, so a change in
// the data API is a one-file fix here.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tweaxy/data/models.dart';

/// Boards (分区) a post can go to. Real tab names from the original app
/// (recovered strings + v3 video): 全校 / 本班级 / 校园 / 社团.
const List<String> kCdBoards = ForumStore.boards;

@immutable
class CdUser {
  const CdUser({
    required this.id,
    required this.name,
    required this.handle,
    this.glyph,
    this.bg = const Color(0xFFE7E9EA),
    this.fg = const Color(0xFF0F1419),
    this.verified = false,
    this.isMe = false,
  });
  final String id;
  final String name;
  final String handle; // without '@'
  final IconData? glyph; // monochrome glyph avatar (original app style)
  final Color bg, fg; // avatar disc / glyph colours
  final bool verified;
  final bool isMe;
}

@immutable
class CdPost {
  const CdPost({
    required this.id,
    required this.author,
    required this.text,
    required this.ago,
    required this.at,
    this.image,
    this.board,
    this.replies = 0,
    this.reposts = 0,
    this.likes = 0,
    this.views = 0,
    this.liked = false,
    this.reposted = false,
    this.bookmarked = false,
  });
  final String id;
  final CdUser author;
  final String text;
  final String ago; // '12分钟' (fixed seed label or relative)
  final DateTime at; // for the detail timestamp line
  final String? image; // 'assets/...' or absolute file path — shown in COLOUR
  final String? board;
  final int replies, reposts, likes, views;
  final bool liked, reposted, bookmarked;
}

@immutable
class CdReply {
  const CdReply({
    required this.id,
    required this.author,
    required this.text,
    required this.ago,
    this.likes = 0,
    this.liked = false,
  });
  final String id;
  final CdUser author;
  final String text;
  final String ago;
  final int likes;
  final bool liked;
}

class CdStore {
  CdStore._();

  static ForumStore get _s => ForumStore.instance;

  /// Listenable to rebuild on data changes (ForumStore.save() notifies).
  static Listenable get listenable => _s;

  static CdUser get me => user(_s.me);

  static IconData glyphIcon(AvatarGlyph g) {
    switch (g) {
      case AvatarGlyph.aperture:
        return Icons.camera_outlined;
      case AvatarGlyph.moon:
        return Icons.nightlight_round;
      case AvatarGlyph.wave:
        return Icons.graphic_eq;
      case AvatarGlyph.book:
        return Icons.menu_book_outlined;
      case AvatarGlyph.ball:
        return Icons.sports_basketball_outlined;
      case AvatarGlyph.person:
        return Icons.person;
    }
  }

  static CdUser user(UserProfile u) => CdUser(
    id: u.id,
    name: u.name,
    handle: u.handle.startsWith('@') ? u.handle.substring(1) : u.handle,
    glyph: glyphIcon(u.glyph),
    bg: Color(u.avatarBg),
    fg: Color(u.avatarFg),
    verified: u.verified,
    isMe: u.isMe,
  );

  static Post? _post(String id) => _s.postById(id);
  static bool exists(String id) => _post(id) != null;

  static CdPost? post(String id) {
    final p = _post(id);
    if (p == null) return null;
    return CdPost(
      id: p.id,
      author: user(_s.user(p.authorId)),
      text: p.body,
      ago: p.time,
      at: DateTime.fromMillisecondsSinceEpoch(p.at),
      image: p.image,
      board: p.groupId == null ? p.board : null,
      replies: p.replyCount,
      reposts: p.reposts,
      likes: p.likes,
      views: p.views,
      liked: p.liked,
      reposted: p.reposted,
      bookmarked: p.bookmarked,
    );
  }

  static List<CdReply> replies(String postId) {
    final p = _post(postId);
    if (p == null) return const <CdReply>[];
    return _s
        .repliesTo(p)
        .map(
          (Reply r) => CdReply(
            id: r.id,
            author: user(_s.user(r.authorId)),
            text: r.body,
            ago: r.time,
            likes: r.likes,
            liked: r.liked,
          ),
        )
        .toList();
  }

  // ---- actions ----------------------------------------------------------

  static void addPost({
    required String text,
    required String board,
    String? image,
    String? groupId,
  }) => _s.addPost(text, board: board, image: image, groupId: groupId);

  static void addReply(String postId, String text) {
    final p = _post(postId);
    if (p != null) _s.addReply(p, text);
  }

  /// All toggles return the NEW state (null if the post vanished).
  static bool? toggleLike(String postId) {
    final p = _post(postId);
    return p == null ? null : _s.toggleLike(p);
  }

  static bool? toggleRepost(String postId) {
    final p = _post(postId);
    return p == null ? null : _s.toggleRepost(p);
  }

  static bool? toggleBookmark(String postId) {
    final p = _post(postId);
    return p == null ? null : _s.toggleBookmark(p);
  }

  static void toggleReplyLike(String replyId) {
    for (final r in _s.replies) {
      if (r.id == replyId) {
        _s.toggleReplyLike(r);
        return;
      }
    }
  }

  static void markViewed(String postId) {
    final p = _post(postId);
    if (p != null) _s.markViewed(p);
  }

  static bool isFollowing(String userId) => _s.isFollowing(userId);
  static bool toggleFollow(String userId) => _s.toggleFollow(userId);

  /// Native picker (MainActivity, channel `campus.local`, method `photo`):
  /// picks an image ≤12MB, copies it into app storage, returns its path, or
  /// null when cancelled. Throws PlatformException with a Chinese message.
  static Future<String?> pickPhoto() => _s.pickPhoto();

  /// Native share sheet (「分享帖子」 chooser).
  static Future<void> share(String postId) async {
    final p = _post(postId);
    if (p != null) await _s.share(p);
  }

  /// Removes a picked photo that was not posted.
  static void discardPhoto(String? path) {
    if (path == null || path.startsWith('assets/')) return;
    try {
      File(path).deleteSync();
    } catch (_) {}
  }
}

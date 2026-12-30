// The ONLY file in this part that touches the shared data layer
// (`package:tweaxy/data/models.dart`, part `data`). Widgets in
// compose_screen.dart / post_detail_screen.dart work on the small view models
// below (CdUser, CdPost, CdReply) and call CdStore for actions, so a change in
// the data API is a one-file fix here.

import 'package:flutter/material.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/campus_flow/audience_copy.dart';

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
    this.avatarPath,
    this.bg = const Color(0xFFE7E9EA),
    this.fg = const Color(0xFF0F1419),
    this.verified = false,
    this.isMe = false,
  });
  final String id;
  final String name;
  final String handle; // without '@'
  final String? avatarPath;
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
    this.photos = const [],
    this.videoFile,
    this.files = const [],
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
  final List<String> photos;
  final String? videoFile; // app-owned imported video only
  final List<ForumFileAttachment> files;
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
  CdStore(this._s);
  final ForumStore _s;
  static CdStore of(BuildContext context) => CdStore(ForumScope.read(context));

  /// Listenable to rebuild on data changes (ForumStore.save() notifies).
  Listenable get listenable => _s;
  ForumStore get forum => _s;

  CdUser get me => user(_s.me);

  IconData glyphIcon(AvatarGlyph g) {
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

  CdUser user(UserProfile u) => CdUser(
    id: u.id,
    name: u.name,
    handle: u.handle.startsWith('@') ? u.handle.substring(1) : u.handle,
    glyph: glyphIcon(u.glyph),
    avatarPath: u.avatarPath,
    bg: Color(u.avatarBg),
    fg: Color(u.avatarFg),
    verified: u.verified,
    isMe: u.id == _s.campusSession.memberId,
  );

  Post? _post(String id) => _s.postById(id);
  bool exists(String id) => _post(id) != null;
  bool canDiscuss(String id) {
    final p = _post(id);
    return p != null && _s.canDiscuss(p);
  }

  bool canShare(String id) {
    final p = _post(id);
    return p != null && _s.inSchool(p);
  }

  bool canRepost(String id) {
    final p = _post(id);
    return p != null &&
        _s.allowsCampusAction(CampusAction.publishPost) &&
        (_s.inSchool(p) || p.groupId != null);
  }

  bool isMine(String id) {
    final p = _post(id);
    return p != null && ownsCampusPost(_s, p);
  }

  bool canCopy(String id) {
    final p = _post(id);
    return p != null && (ownsCampusPost(_s, p) || _s.inSchool(p));
  }

  String audience(String id) {
    final p = _post(id);
    return p == null ? '' : detailAudience(_s, p);
  }

  // Read-only visual projection; authorization remains in ForumStore.
  CampusPhase? audiencePhase(String id) {
    final p = _post(id);
    return p == null ? null : _s.phaseOf(p);
  }

  bool canAppeal(String id) {
    final p = _post(id);
    return p != null &&
        ownsCampusPost(_s, p) &&
        _s.phaseOf(p) == CampusPhase.blocked;
  }

  void appeal(String id) {
    final p = _post(id);
    if (p != null) _s.appeal(p);
  }

  void report(String id) {
    final p = _post(id);
    if (p != null) _s.flagForReview(p);
  }

  bool get reviewConnected => _s.campusReviewer != null;

  String get dwellLabel => _s.classDwell.inMinutes % 60 == 0
      ? '${_s.classDwell.inHours} 小时'
      : '${_s.classDwell.inMinutes} 分钟';

  CdPost? post(String id) {
    final p = _post(id);
    if (p == null) return null;
    return CdPost(
      id: p.id,
      author: user(_s.user(p.authorId)),
      text: p.body,
      ago: p.time,
      at: DateTime.fromMillisecondsSinceEpoch(p.at),
      image: p.image,
      photos: p.images,
      videoFile: p.videoFile,
      files: p.files,
      board: p.groupId == null ? p.board : null,
      replies: _s.visibleReplyCount(p),
      reposts: p.reposts,
      likes: p.likes,
      views: p.views,
      liked: p.liked,
      reposted: p.reposted,
      bookmarked: p.bookmarked,
    );
  }

  // Keep the existing authorization and sort order. Only turn a reply into
  // a UI model when its row enters the list's layout window.
  List<Reply> replyRows(String postId) {
    final p = _post(postId);
    return p == null ? const [] : _s.repliesTo(p);
  }

  CdReply reply(Reply r) => CdReply(
    id: r.id,
    author: user(_s.user(r.authorId)),
    text: r.body,
    ago: r.time,
    likes: r.likes,
    liked: r.liked,
  );

  List<CdReply> replies(String postId) => replyRows(postId).map(reply).toList();

  // ---- actions ----------------------------------------------------------

  Future<bool> addPost({
    required String text,
    required String board,
    String? image,
    List<String> photos = const [],
    String? videoFile,
    List<ForumFileAttachment> files = const [],
    String? groupId,
  }) => _s.publishPost(
    text,
    board: board,
    image: image,
    photos: photos,
    videoFile: videoFile,
    files: files,
    groupId: groupId,
  );
  Future<bool> addReply(String postId, String text) =>
      _s.publishReply(postId, text);
  Future<bool> deletePost(String id) async {
    final p = _post(id);
    return p != null && ownsCampusPost(_s, p) && await _s.deletePost(p);
  }

  // Do not trust a stale reply callback after a post loses its audience.
  Reply? _allowedReply(String id) {
    for (final r in _s.replies) {
      if (r.id != id) continue;
      final p = _post(r.postId);
      if (p != null &&
          _s.canDiscuss(p) &&
          (p.groupId != null || r.classId == p.classId))
        return r;
    }
    return null;
  }

  Future<bool> deleteReply(String id) async {
    final r = _allowedReply(id);
    return r != null &&
        r.mine &&
        r.authorId == _s.campusSession.memberId &&
        await _s.deleteReply(r);
  }

  /// All toggles return the NEW state (null if the post vanished).
  bool? toggleLike(String postId) {
    final p = _post(postId);
    return p == null ? null : _s.toggleLike(p);
  }

  bool? toggleRepost(String postId) {
    final p = _post(postId);
    return p == null || !_s.allowsCampusAction(CampusAction.publishPost)
        ? null
        : _s.toggleRepost(p);
  }

  bool? toggleBookmark(String postId) {
    final p = _post(postId);
    return p == null ? null : _s.toggleBookmark(p);
  }

  void toggleReplyLike(String replyId) {
    final r = _allowedReply(replyId);
    if (r != null) _s.toggleReplyLike(r);
  }

  void markViewed(String postId) {
    final p = _post(postId);
    if (p != null) _s.markViewed(p);
  }

  bool isFollowing(String userId) => _s.isFollowing(userId);
  bool toggleFollow(String userId) => _s.toggleFollow(userId);

  /// Native picker (MainActivity, channel `campus.local`, method `photo`):
  /// picks an image ≤40 MiB, copies it into app storage, returns its path, or
  /// null when cancelled. Throws PlatformException with a Chinese message.
  Future<String?> pickPhoto({AttachmentImportController? progress}) =>
      _s.pickPhoto(progress: progress);

  /// Native bounded short-video picker; returned file is app-owned.
  Future<String?> pickVideo({AttachmentImportController? progress}) =>
      _s.pickVideo(progress: progress);
  Future<ForumFileAttachment?> pickFile({
    AttachmentImportController? progress,
  }) => _s.pickFile(progress: progress);

  /// Native share sheet (「分享帖子」 chooser).
  Future<void> share(String postId) async {
    final p = _post(postId);
    if (p != null) await _s.share(p);
  }

  Future<void> discardPhoto(String? path) => _s.discardPhoto(path);
}

// Glue: one ForumStore → every part's view models, so a post written anywhere
// shows up in the feed, search, profile, bookmarks and groups.
import 'package:flutter/material.dart';

import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/follow/follow_lists.dart';
import 'package:tweaxy/pages/groups_bookmarks.dart';
import 'package:tweaxy/search_profile/sp_common.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';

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

/// '12分钟' / '2小时' seed labels → a DateTime so X relative time renders them.
DateTime postTime(String? label, int at) {
  if (label != null) {
    final m = RegExp(r'^(\d+)(分钟|小时|秒)$').firstMatch(label);
    if (m != null) {
      final n = int.parse(m.group(1)!);
      final now = DateTime.now();
      switch (m.group(2)) {
        case '分钟':
          return now.subtract(Duration(minutes: n));
        case '小时':
          return now.subtract(Duration(hours: n));
        default:
          return now.subtract(Duration(seconds: n));
      }
    }
  }
  return DateTime.fromMillisecondsSinceEpoch(at);
}

String _bare(String handle) => handle.startsWith('@') ? handle.substring(1) : handle;

bool _isAsset(String? p) => p != null && (p.startsWith('assets/') || p.startsWith('asset:'));
String _assetPath(String p) => p.startsWith('asset:') ? p.substring(6) : p;

PostTileData toTile(ForumStore s, Post p) {
  final u = s.user(p.authorId);
  return PostTileData(
    id: p.id,
    authorName: u.name,
    handle: _bare(u.handle),
    text: p.body,
    time: postTime(p.timeLabel, p.at),
    verified: u.verified,
    avatarGlyph: glyphIcon(u.glyph),
    avatarColor: Color(u.avatarBg),
    avatarFg: Color(u.avatarFg),
    // no '来自 分区' line: neither his original feed nor X shows one
    imageAsset: _isAsset(p.image) ? _assetPath(p.image!) : null,
    imageFile: (p.image != null && !_isAsset(p.image)) ? p.image : null,
    // campus.jpg is 1920×960: show it uncropped like X does.
    imageAspect: (p.image != null && p.image!.endsWith('campus.jpg')) ? 2.0 : null,
    replies: p.replyCount,
    reposts: p.reposts,
    likes: p.likes,
    views: p.views,
    liked: p.liked,
    reposted: p.reposted,
    bookmarked: p.bookmarked,
  );
}

void openImage(BuildContext context, ForumStore s, Post p) {
  if (p.image == null) return;
  XImageViewer.open(
    context,
    images: [_isAsset(p.image) ? _assetPath(p.image!) : p.image!],
    postId: p.id,
    actions: XViewerActions(
      replyCount: p.replyCount,
      repostCount: p.reposts,
      likeCount: p.likes,
      viewCount: p.views,
      liked: p.liked,
      reposted: p.reposted,
      bookmarked: p.bookmarked,
      onLike: () => s.toggleLike(p),
      onRepost: () => s.toggleRepost(p),
      onBookmark: () => s.toggleBookmark(p),
      onShare: () => s.share(p),
      onReply: () => PostDetailScreen.open(context, p.id, focusReply: true),
    ),
  );
}

/// The one post row used by every list.
Widget postTileFor(BuildContext context, ForumStore s, Post p, {VoidCallback? onAuthor}) {
  return PostTile(
    key: ValueKey('post-${p.id}'),
    data: toTile(s, p),
    onTap: () => PostDetailScreen.open(context, p.id),
    onAvatarTap: onAuthor,
    onReply: () => PostDetailScreen.open(context, p.id, focusReply: true),
    onLike: (v) {
      if (p.liked != v) s.toggleLike(p);
    },
    onRepost: (v) {
      if (p.reposted != v) s.toggleRepost(p);
    },
    onBookmark: (v) {
      if (p.bookmarked != v) s.toggleBookmark(p);
    },
    onShare: () => s.share(p),
    onImageTap: () => openImage(context, s, p),
  );
}

Future<void> openCompose(BuildContext context,
    {String board = '全校', String? groupId, bool pickPhoto = false}) {
  String? name;
  if (groupId != null) {
    for (final g in ForumStore.instance.groups) {
      if (g.id == groupId) name = g.name;
    }
  }
  return ComposeScreen.open(context,
      board: board, groupId: groupId, groupName: name, pickPhotoOnOpen: pickPhoto);
}

// ---------------------------------------------------------------- search/profile

SpPost toSp(ForumStore s, Post p) {
  final u = s.user(p.authorId);
  return SpPost(
    id: p.id,
    author: u.name,
    handle: _bare(u.handle),
    text: p.body,
    glyph: glyphIcon(u.glyph),
    timeLabel: p.time,
    section: p.board,
    imageAsset: _isAsset(p.image) ? _assetPath(p.image!) : null,
    imageFile: (p.image != null && !_isAsset(p.image)) ? p.image : null,
    replies: p.replyCount,
    reposts: p.reposts,
    likes: p.likes,
    views: p.views,
    liked: p.liked,
    reposted: p.reposted,
    bookmarked: p.bookmarked,
    verified: u.verified,
    createdAt: postTime(p.timeLabel, p.at),
  );
}

SpPerson toSpPerson(ForumStore s, UserProfile u) => SpPerson(
      name: u.name,
      handle: _bare(u.handle),
      bio: u.bio,
      glyph: glyphIcon(u.glyph),
      verified: u.verified,
      following: s.isFollowing(u.id),
    );

SpGroup toSpGroup(Group g) => SpGroup(name: g.name, intro: g.intro, members: g.members.length);

/// Render an SpPost with the shared tile (looks the same as the feed).
Widget spPostTile(BuildContext context, ForumStore s, SpPost sp) {
  final p = s.postById(sp.id);
  if (p == null) return const SizedBox.shrink();
  return postTileFor(context, s, p);
}

UserProfile? userByHandle(ForumStore s, String handle) {
  final h = _bare(handle);
  for (final u in s.users.values) {
    if (_bare(u.handle) == h || u.id == h) return u;
  }
  return null;
}

FollowUser toFollowUser(ForumStore s, UserProfile u) => FollowUser(
      id: u.id,
      name: u.name,
      handle: _bare(u.handle),
      bio: u.bio,
      avatarGlyph: glyphIcon(u.glyph),
      verified: u.verified,
      isFollowing: s.isFollowing(u.id),
      isSelf: u.isMe,
    );

// ---------------------------------------------------------------- groups/bookmarks

class ForumGroupsAdapter extends ChangeNotifier implements GroupsBookmarksStore {
  ForumGroupsAdapter(this.s) {
    s.addListener(notifyListeners);
  }
  final ForumStore s;

  @override
  void dispose() {
    s.removeListener(notifyListeners);
    super.dispose();
  }

  String _name(String id) => s.users[id]?.name ?? id;

  GroupData _gd(Group g) => GroupData(
        id: g.id,
        name: g.name,
        intro: g.intro,
        members: g.members.map(_name).toList(),
        owner: _name(g.ownerId),
      );

  Group? _g(String id) {
    for (final g in s.groups) {
      if (g.id == id) return g;
    }
    return null;
  }

  @override
  String get me => s.me.name;

  @override
  String get handle => s.me.handle;

  @override
  List<GroupData> get groups => s.groups.map(_gd).toList();

  @override
  List<Object> get savedPosts => s.bookmarks;

  @override
  List<Object> postsInGroup(String groupId) {
    final g = _g(groupId);
    return g == null ? const [] : s.inGroup(g);
  }

  @override
  String? validateGroupName(String name, {String? editingId}) =>
      s.validateGroupName(name, editing: editingId == null ? null : _g(editingId));

  @override
  GroupData createGroup(String name, String intro) {
    final ids = <String>[s.me.id, ...ForumStore.sampleMembers];
    return _gd(s.createGroup(name.trim(), intro: intro.trim(), members: ids));
  }

  @override
  void updateGroup(String id, String name, String intro) {
    final g = _g(id);
    if (g != null) s.updateGroup(g, name: name.trim(), intro: intro.trim());
  }

  @override
  void deleteGroup(String id) {
    final g = _g(id);
    if (g != null) s.deleteGroup(g);
  }
}

Widget opaquePostTile(BuildContext context, ForumStore s, Object post) =>
    post is Post ? postTileFor(context, s, post) : const SizedBox.shrink();

Widget memberAvatar(BuildContext context, ForumStore s, String name, double size) {
  UserProfile? u;
  for (final x in s.users.values) {
    if (x.name == name) u = x;
  }
  if (u == null) return defaultMemberAvatar(context, name, size);
  return ClipOval(
    child: Container(
      width: size,
      height: size,
      color: Color(u.avatarBg),
      alignment: Alignment.center,
      child: Icon(glyphIcon(u.glyph), size: size * 0.5, color: Color(u.avatarFg)),
    ),
  );
}

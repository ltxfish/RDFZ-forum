import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/profile/profile_image.dart';
// Glue: one ForumStore → every part's view models, so a post written anywhere
// shows up in the feed, search, profile, bookmarks and groups.
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/app/forum_scope.dart';

import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/compose_detail/review_feedback.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/campus_flow/audience_copy.dart';
import 'package:tweaxy/follow/follow_lists.dart';
import 'package:tweaxy/pages/groups_bookmarks.dart';
import 'package:tweaxy/search_profile/sp_common.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/theme/x_theme.dart' show CampusPalette;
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

String _bare(String handle) =>
    handle.startsWith('@') ? handle.substring(1) : handle;

bool _isAsset(String? p) =>
    p != null && (p.startsWith('assets/') || p.startsWith('asset:'));
String _assetPath(String p) => p.startsWith('asset:') ? p.substring(6) : p;

PostTileData toTile(ForumStore s, Post p) {
  final u = s.user(p.authorId);
  return PostTileData(
    id: p.id,
    authorId: p.authorId,
    authorName: u.name,
    handle: _bare(u.handle),
    text: p.body,
    time: postTime(p.timeLabel, p.at),
    // Legacy local verified flags are not an identity credential.
    avatar: u.avatarPath == null ? null : ProfileStillProvider(u.avatarPath!),
    avatarGlyph: glyphIcon(u.glyph),
    avatarColor: Color(u.avatarBg),
    avatarFg: Color(u.avatarFg),
    // no '来自 分区' line: neither his original feed nor X shows one
    imageAsset: _isAsset(p.image) ? _assetPath(p.image!) : null,
    imageFile: (p.image != null && !_isAsset(p.image)) ? p.image : null,
    photos: p.images,
    videoFile: p.videoFile,
    files: p.files,
    reviewStatus: ownSubmissionStatus(s, p),
    // campus.jpg is 1920×960: show it uncropped like X does.
    imageAspect: (p.image != null && p.image!.endsWith('campus.jpg'))
        ? 2.0
        : null,
    replies: s.visibleReplyCount(p),
    reposts: p.reposts,
    likes: p.likes,
    views: p.views,
    liked: p.liked,
    reposted: p.reposted,
    bookmarked: p.bookmarked,
  );
}

Future<void> openImage(
  BuildContext context,
  ForumStore s,
  Post p, {
  Object? heroTag,
}) async {
  if (p.image == null) return;
  XViewerActions actionState() {
    final current = s.postById(p.id);
    if (current == null) return const XViewerActions();
    return XViewerActions(
      replyCount: s.visibleReplyCount(current),
      repostCount: current.reposts,
      likeCount: current.likes,
      viewCount: current.views,
      liked: current.liked,
      reposted: current.reposted,
      bookmarked: current.bookmarked,
      onLike: () => s.toggleLike(current),
      onRepost:
          s.allowsCampusAction(CampusAction.publishPost) &&
              (s.inSchool(current) || current.groupId != null)
          ? () => s.toggleRepost(current)
          : null,
      onBookmark: () => s.toggleBookmark(current),
      onShare: s.inSchool(current) ? () => s.share(current) : null,
      onReply: s.canDiscuss(current)
          ? () {
              if (context.mounted)
                PostDetailScreen.open(context, current.id, focusReply: true);
            }
          : null,
    );
  }

  final actions = ValueNotifier(actionState());
  void refresh() => actions.value = actionState();
  s.addListener(refresh);
  try {
    await XImageViewer.open(
      context,
      images: [
        for (final path in p.images) _isAsset(path) ? _assetPath(path) : path,
      ],
      postId: p.id,
      heroTag: heroTag,
      actionsListenable: actions,
    );
  } finally {
    s.removeListener(refresh);
    actions.dispose();
  }
}

Future<void> openPostOptions(
  BuildContext context,
  ForumStore s,
  Post post,
) async {
  final p = s.postById(post.id);
  if (p == null) return;
  final choice = await showModalBottomSheet<String>(
    context: context,
    sheetAnimationStyle: SceneMotion.sheet(context),
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (ownsCampusPost(s, p) || s.inSchool(p))
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('复制文字'),
              onTap: () => Navigator.pop(sheet, 'copy'),
            ),
          if (s.inSchool(p))
            ListTile(
              leading: const Icon(Icons.ios_share),
              title: const Text('分享帖子'),
              onTap: () => Navigator.pop(sheet, 'share'),
            ),
          if (s.inSchool(p) || p.groupId != null)
            ListTile(
              leading: const Icon(Icons.repeat_rounded),
              title: Text(p.reposted ? '取消转发' : '转发'),
              onTap: () => Navigator.pop(sheet, 'repost'),
            ),
          ListTile(
            leading: const Icon(Icons.flag_outlined),
            title: const Text('标记需人工复核（本机）'),
            onTap: () => Navigator.pop(sheet, 'report'),
          ),
          if (ownsCampusPost(s, p))
            ListTile(
              leading: const Icon(
                Icons.delete_outline,
                color: Colors.redAccent,
              ),
              title: const Text(
                '删除帖子',
                style: TextStyle(color: Colors.redAccent),
              ),
              onTap: () => Navigator.pop(sheet, 'delete'),
            ),
        ],
      ),
    ),
  );
  if (!context.mounted) return;
  final current = s.postById(p.id);
  if (current == null) return;
  if (choice == 'copy' && (ownsCampusPost(s, current) || s.inSchool(current))) {
    final receipt = LocalReceipt.capture(context);
    try {
      await Clipboard.setData(ClipboardData(text: current.body));
      receipt?.show('已复制文字', tone: LocalReceiptTone.saved);
    } catch (_) {
      receipt?.show('复制失败，请重试', tone: LocalReceiptTone.error);
    }
  }
  if (choice == 'share' && s.inSchool(current)) await s.share(current);
  if (choice == 'repost' && (s.inSchool(current) || current.groupId != null)) {
    s.toggleRepost(current);
  }
  if (choice == 'report') {
    await presentLocalReviewFeedback(context, s, current.id);
  }
  if (choice != 'delete' || !ownsCampusPost(s, current) || !context.mounted)
    return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('删除这条帖子？'),
      content: const Text('同时删除这条帖子的回复。删除后无法恢复。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: const Text('删除'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final target = s.postById(current.id);
  if (target == null || !ownsCampusPost(s, target)) return;
  // Deleting may synchronously remove this row's Element before the
  // asynchronous persistence result resolves. The receipt belongs to the
  // still-current route, not to that deleted projection.
  final receipt = LocalReceipt.capture(context);
  final saved = await s.deletePost(target);
  receipt?.show(saved ? '已删除' : '删除未保存，请重试');
}

/// The one post row used by every list. A retained projection keeps costly
/// card descendants unchanged when a different post is updated.
Widget postTileFor(
  BuildContext context,
  ForumStore s,
  Post p, {
  VoidCallback? onAuthor,
  ValueListenable<double>? arrivalSignal,
}) => _ProjectedPostRow(
  key: ValueKey('post-${p.id}'),
  store: s,
  postId: p.id,
  onAuthor: onAuthor,
  arrivalSignal: arrivalSignal,
);

class _ProjectedPostRow extends StatefulWidget {
  const _ProjectedPostRow({
    super.key,
    required this.store,
    required this.postId,
    this.onAuthor,
    this.arrivalSignal,
  });
  final ForumStore store;
  final String postId;
  final VoidCallback? onAuthor;
  final ValueListenable<double>? arrivalSignal;

  @override
  State<_ProjectedPostRow> createState() => _ProjectedPostRowState();
}

class _ProjectedPostRowState extends State<_ProjectedPostRow> {
  Object? _fingerprint;
  Widget? _card;

  // Callbacks always read the latest widget and authorized store record, not
  // the immutable projection from an earlier sort/review/reload.
  void _withPost(void Function(ForumStore, Post) action) {
    if (!mounted) return;
    final s = widget.store;
    final p = s.postById(widget.postId);
    if (p != null) action(s, p);
  }

  @override
  Widget build(BuildContext context) {
    // In a retained tab the nearest ForumScope is the gated notification
    // signal. Parent list shapes may stay unchanged while this row updates.
    // Stand-alone embedders can also drive it through parent rebuilds.
    context.dependOnInheritedWidgetOfExactType<ForumScope>();
    final s = widget.store;
    final p = s.postById(widget.postId);
    if (p == null) {
      // Review/visibility changes must remove rather than cache a stale card.
      _card = null;
      _fingerprint = null;
      return const SizedBox.shrink();
    }
    final d = toTile(s, p);
    final discussion = s.canDiscuss(p);
    final school = s.inSchool(p);
    final repost =
        s.allowsCampusAction(CampusAction.publishPost) &&
        (school || p.groupId != null);

    // Copy primitive display/authorization values. Comparing the mutable
    // Post alone would miss likes, reply changes and approval revocations.
    // Relative time uses the actual displayed label, not DateTime.now's
    // varying microseconds for static demo labels.
    final signature = (
      s,
      p,
      p.authorId,
      p.board,
      p.groupId,
      p.mine,
      d.id,
      d.authorName,
      d.handle,
      d.text,
      formatXTime(d.time),
      d.verified,
      d.avatar,
      d.avatarGlyph,
      d.avatarColor,
      d.avatarFg,
      d.section,
      d.imageAsset,
      d.imageFile,
      d.videoFile,
      d.reviewStatus,
      d.imageAspect,
      d.replies,
      d.reposts,
      d.likes,
      // This compact tile always has onMore and never draws a views count.
      // Its options and viewer resolve the current Post on demand. A view
      // increment alone must not rebuild the row under the back gesture.
      d.liked,
      d.reposted,
      d.bookmarked,
      d.repostedBy,
      d.quoted,
      discussion,
      school,
      repost,
      widget.onAuthor != null,
      widget.arrivalSignal,
    );
    if (_fingerprint == signature && _card != null) return _card!;
    _fingerprint = signature;
    return _card = PostTile(
      data: d,
      compactActions: true,
      arrivalSignal: widget.arrivalSignal,
      onTap: () => _withPost((_, p) => PostDetailScreen.open(context, p.id)),
      onAnchoredPostTap: (tag) => _withPost(
        (_, p) => PostDetailScreen.open(context, p.id, mediaHeroTag: tag),
      ),
      onVideoPostTap: (anchor) => _withPost(
        (_, p) => PostDetailScreen.open(context, p.id, videoAnchor: anchor),
      ),
      onAvatarTap: () => _withPost((s, p) {
        if (widget.onAuthor != null) {
          widget.onAuthor!();
        } else if (s.users.containsKey(p.authorId)) {
          Navigator.pushNamed(
            context,
            AppRoutes.profile,
            arguments: ProfileArgs(handle: p.authorId),
          );
        }
      }),
      onReply: discussion
          ? () => _withPost((s, p) {
              if (s.canDiscuss(p)) {
                PostDetailScreen.open(context, p.id, focusReply: true);
              }
            })
          : null,
      onLike: (v) => _withPost((s, p) {
        if (p.liked != v) s.toggleLike(p);
      }),
      onRepost: repost
          ? (v) => _withPost((s, p) {
              if (s.allowsCampusAction(CampusAction.publishPost) &&
                  (s.inSchool(p) || p.groupId != null) &&
                  p.reposted != v) {
                s.toggleRepost(p);
              }
            })
          : null,
      onBookmark: (v) => _withPost((s, p) {
        if (p.bookmarked == v) return;
        final receipt = v ? null : LocalReceipt.capture(context);
        if (!s.toggleBookmark(p)) {
          receipt?.show(
            '已移出收藏',
            duration: const Duration(seconds: 4),
            action: LocalReceiptAction('撤销', () {
              final current = s.postById(p.id);
              if (identical(current, p) &&
                  !p.bookmarked &&
                  !s.hidden.contains(p.id)) {
                s.toggleBookmark(p);
              }
            }),
          );
        }
      }),
      onShare: school
          ? () => _withPost((s, p) {
              if (s.inSchool(p)) s.share(p);
            })
          : null,
      onMore: () => _withPost((s, p) => openPostOptions(context, s, p)),
      onImageTap: () => _withPost((s, p) => openImage(context, s, p)),
      onAnchoredImageTap: (tag) =>
          _withPost((s, p) => openImage(context, s, p, heroTag: tag)),
    );
  }
}

Future<void> openCompose(
  BuildContext context, {
  String board = '本班级',
  String? groupId,
  bool pickPhoto = false,
  bool pickVideo = false,
  bool fromDock = false,
}) {
  String? name;
  if (groupId != null) {
    final store = ForumScope.read(context);
    if (!store.canReadGroupId(groupId)) {
      LocalReceipt.capture(context)?.show('仅社群成员可以发帖');
      return Future.value();
    }
    name = store.communityById(groupId)?.name;
  }
  return ComposeScreen.open(
    context,
    board: board,
    groupId: groupId,
    groupName: name,
    fromDock: fromDock,
    pickPhotoOnOpen: pickPhoto,
    pickVideoOnOpen: pickVideo,
  );
}

// ---------------------------------------------------------------- search/profile

SpPost toSp(ForumStore s, Post p) {
  final u = s.user(p.authorId);
  return SpPost(
    id: p.id,
    authorId: p.authorId,
    author: u.name,
    avatarFile: u.avatarPath,
    handle: _bare(u.handle),
    text: p.body,
    glyph: glyphIcon(u.glyph),
    timeLabel: p.time,
    section: p.board,
    imageAsset: _isAsset(p.image) ? _assetPath(p.image!) : null,
    imageFile: (p.image != null && !_isAsset(p.image)) ? p.image : null,
    videoFile: p.videoFile,
    files: p.files,
    replies: s.visibleReplyCount(p),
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
  avatarFile: u.avatarPath,
  userId: u.id,
  handle: _bare(u.handle),
  bio: u.bio,
  glyph: glyphIcon(u.glyph),
  verified: u.verified,
  following: s.isFollowing(u.id),
  canFollow: s.allowsCampusAction(CampusAction.follow),
);

SpGroup toSpGroup(ForumStore s, Group g) => SpGroup(
  id: g.id,
  name: g.name,
  intro: g.intro,
  members: s.canReadGroupId(g.id) ? g.members.length : 0,
  joined: s.canReadGroupId(g.id),
  isDemo: g.isDemo,
);

SpPost toSpReply(ForumStore s, Reply r) {
  final u = s.user(r.authorId);
  return SpPost(
    id: r.id,
    authorId: r.authorId,
    parentPostId: r.postId,
    author: u.name,
    avatarFile: u.avatarPath,
    handle: _bare(u.handle),
    text: r.body,
    glyph: glyphIcon(u.glyph),
    timeLabel: r.time,
    likes: r.likes,
    liked: r.liked,
    verified: u.verified,
    createdAt: DateTime.fromMillisecondsSinceEpoch(r.at),
  );
}

/// Render an SpPost with the shared tile (looks the same as the feed).
Widget spPostTile(BuildContext context, ForumStore s, SpPost sp) {
  if (sp.parentPostId != null) {
    final parent = s.postById(sp.parentPostId!);
    if (parent == null) return const SizedBox.shrink();
    return ListTile(
      leading: SpAvatar(
        identity: sp.handle,
        glyph: sp.glyph,
        file: sp.avatarFile,
      ),
      title: Text(sp.text),
      subtitle: Row(
        children: [
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '@${sp.handle}',
                    style: TextStyle(
                      color: CampusPalette.of(context).identityText,
                    ),
                  ),
                  TextSpan(text: ' · ${sp.timeLabel} · 回复帖子'),
                ],
              ),
            ),
          ),
          CampusIdentityBadge(authorId: sp.authorId),
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => PostDetailScreen.open(context, parent.id),
    );
  }
  final p = s.postById(sp.id);
  if (p == null) return const SizedBox.shrink();
  return postTileFor(context, s, p);
}

UserProfile? userByHandle(ForumStore s, String handle) {
  final h = _bare(handle);
  // Internal routes carry the stable identity, not a mutable @handle.
  final exact = s.users[h];
  if (exact != null) return exact;
  // A legacy handle route is safe only when it resolves uniquely.
  UserProfile? match;
  for (final u in s.users.values) {
    if (_bare(u.handle) != h) continue;
    if (match != null) return null;
    match = u;
  }
  return match;
}

FollowUser toFollowUser(ForumStore s, UserProfile u) => FollowUser(
  id: u.id,
  name: u.name,
  handle: _bare(u.handle),
  bio: u.bio,
  avatar: u.avatarPath == null ? null : ProfileStillProvider(u.avatarPath!),
  avatarGlyph: glyphIcon(u.glyph),
  verified: u.verified,
  isFollowing: s.isFollowing(u.id),
  isSelf: u.isMe,
);

// ---------------------------------------------------------------- groups/bookmarks

class ForumGroupsAdapter extends ChangeNotifier
    implements GroupsBookmarksStore {
  ForumGroupsAdapter(this.s) {
    s.addListener(notifyListeners);
  }
  final ForumStore s;

  @override
  void dispose() {
    s.removeListener(notifyListeners);
    super.dispose();
  }

  String _name(String id) =>
      s.users[id]?.name ?? (id == s.campusSession.memberId ? '本机用户' : '成员');

  GroupData _gd(Group g) {
    final joined = s.canReadGroupId(g.id);
    return GroupData(
      id: g.id,
      name: g.name,
      intro: g.intro,
      members: joined ? g.members.map(_name).toList() : const [],
      memberIds: joined ? List.of(g.members) : const [],
      owner: joined && !g.isDemo ? _name(g.ownerId) : '',
      ownerId: joined && !g.isDemo ? g.ownerId : '',
      joined: joined,
      isOwner: s.ownsCommunity(g),
      listed: g.listed,
      isDemo: g.isDemo,
    );
  }

  @override
  String get me => s.me.name;
  @override
  String get handle => s.me.handle;
  @override
  CampusRestriction? get campusRestriction => s.campusRestriction;
  @override
  bool allowsAction(CampusAction action) => s.allowsCampusAction(action);
  @override
  List<GroupData> get groups => s.joinedCommunities.map(_gd).toList();
  @override
  List<GroupData> get discoverable =>
      s.discoverableCommunities.map(_gd).toList();
  @override
  GroupData? groupFor(String id) {
    final g = s.communityById(id);
    return g == null ? null : _gd(g);
  }

  @override
  List<Object> get savedPosts => s.bookmarks;
  @override
  List<Object> postsInGroup(String groupId) {
    final g = s.communityById(groupId);
    return g == null ? const [] : s.inGroup(g);
  }

  @override
  String? validateGroupName(String name, {String? editingId}) =>
      s.validateGroupName(
        name,
        editing: editingId == null ? null : s.communityById(editingId),
      );
  @override
  Future<GroupData?> createCommunity(
    String name,
    String intro,
    bool listed,
  ) async {
    final g = await s.createCommunity(name, intro: intro, listed: listed);
    return g == null ? null : _gd(g);
  }

  @override
  Future<bool> updateCommunity(
    String id,
    String name,
    String intro,
    bool listed,
  ) => s.updateCommunity(id, name: name, intro: intro, listed: listed);
  @override
  Future<bool> joinCommunity(String id) => s.joinCommunity(id);
  @override
  Future<bool> leaveCommunity(String id) => s.leaveCommunity(id);
  @override
  Future<bool> deleteGroup(String id) async {
    final g = s.communityById(id);
    return g != null && await s.deleteGroup(g);
  }
}

Widget opaquePostTile(BuildContext context, ForumStore s, Object post) =>
    post is Post ? postTileFor(context, s, post) : const SizedBox.shrink();

Widget memberAvatar(
  BuildContext context,
  ForumStore s,
  String name,
  double size,
) {
  final u = s.users[name];
  if (u == null) return defaultMemberAvatar(context, '', size);
  if (u.avatarPath != null) {
    return ClipOval(
      child: ProfilePhoto(path: u.avatarPath!, width: size, height: size),
    );
  }
  return ClipOval(
    child: Container(
      width: size,
      height: size,
      color: Color(u.avatarBg),
      alignment: Alignment.center,
      child: Icon(
        glyphIcon(u.glyph),
        size: size * 0.5,
        color: Color(u.avatarFg),
      ),
    ),
  );
}

// Shared data layer for 人大附中论坛 0.3.0 (campus.rdfz.forum).
// Drop at: lib/data/models.dart  →  import 'package:tweaxy/data/models.dart';
//
// Everything is local. Persistence goes through the same native channel the
// original app used: MethodChannel('campus.local'), methods
//   'read'  -> String JSON (SharedPreferences "forum"/"feed", "{}" when empty)
//   'save'  <- String JSON
//   'photo' -> String? local file path of a picked image (<=12 MB) or null
//   'share' <- String text, opens the system share sheet
// The JSON layout written by the 0.2.0 reconstruction (keys mine / groups /
// likes / saved / reposts / hidden / following) is read back, and so are the
// alternative key spellings that exist in the original snapshot string pool
// (id, group, image, time, at, likes, replies, saved, hidden, members,
// groups), so data written by either build loads.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/util/format.dart' as fmt;

// ============================================================== avatars

/// Which glyph an avatar shows. UI maps these to icons (no network images).
enum AvatarGlyph {
  /// 光影社: camera aperture, black glyph on light disc.
  aperture,

  /// 晚风与星轨: crescent moon + cloud, white glyph on dark slate disc.
  moon,

  /// 课间电台: audio waveform bars, white glyph on mid-grey disc.
  wave,

  /// 翻页的人: open book, dark glyph on light disc.
  book,

  /// 球场边见: basketball (not seen in video; guessed).
  ball,

  /// The local user (附中同学): generic person, black glyph on white disc.
  person,
}

// ============================================================== profiles

class UserProfile {
  const UserProfile({
    required this.id,
    required this.name,
    required this.handle,
    required this.glyph,
    this.avatarBg = 0xFFE7E9EA,
    this.avatarFg = 0xFF0F1419,
    this.bio = '',
    this.verified = false,
    this.isMe = false,
  });

  /// Stable key; equals the handle without '@'.
  final String id;

  /// Display name, e.g. 光影社.
  final String name;

  /// With leading '@', e.g. '@focus'.
  final String handle;
  final AvatarGlyph glyph;

  /// ARGB of the avatar disc and glyph (measured from his original app,
  /// ref/v3home/home.png).
  final int avatarBg;
  final int avatarFg;
  final String bio;

  /// X-style blue badge. Off for all seed users (original showed none).
  final bool verified;
  final bool isMe;

  /// First character, for fallback avatars.
  String get initial => name.isEmpty ? '?' : name.characters1;
}

extension on String {
  String get characters1 => runes.isEmpty ? '' : String.fromCharCode(runes.first);
}

// ============================================================== posts

class Post {
  Post({
    required this.id,
    required this.authorId,
    required this.body,
    this.board = ForumStore.publicBoard,
    this.groupId,
    this.image,
    this.timeLabel,
    int? at,
    this.replyCount = 0,
    this.reposts = 0,
    this.likes = 0,
    this.views = 0,
    this.liked = false,
    this.reposted = false,
    this.bookmarked = false,
    this.mine = false,
  }) : at = at ?? DateTime.now().millisecondsSinceEpoch;

  final String id;

  /// UserProfile.id of the author.
  final String authorId;
  final String body;

  /// One of ForumStore.boards ('全校', '本班级', '校园', '社团').
  final String board;

  /// Group id when posted inside a local group, else null.
  final String? groupId;

  /// 'assets/...' or an absolute local file path. Shown in FULL COLOUR.
  final String? image;

  /// Fixed label for seed posts ('12分钟' …). Null → computed from [at].
  final String? timeLabel;
  final int at;

  /// Seed reply count shown in the action row (real replies are added on top).
  int replyCount;
  int reposts;
  int likes;
  int views;
  bool liked;
  bool reposted;
  bool bookmarked;
  final bool mine;

  /// "12分钟" / "刚刚" / "3小时" / "12月24日".
  String get time => timeLabel ?? ForumStore.relativeTime(at);

  Map<String, dynamic> toJson() => {
        'id': id,
        'author': authorId,
        'body': body,
        'board': board,
        'group': groupId,
        'image': image,
        'at': at,
      };

  factory Post.fromJson(Map<String, dynamic> j) => Post(
        id: '${j['id']}',
        authorId: (j['author'] as String?) ?? ForumStore.meId,
        body: (j['body'] ?? j['text'] ?? '') as String,
        board: (j['board'] as String?) ?? ForumStore.publicBoard,
        groupId: j['group'] as String?,
        image: j['image'] as String?,
        timeLabel: null,
        at: (j['at'] as num?)?.toInt() ?? (j['time'] as num?)?.toInt(),
        mine: true,
      );
}

class Reply {
  Reply({
    required this.id,
    required this.postId,
    required this.authorId,
    required this.body,
    this.timeLabel,
    int? at,
    this.likes = 0,
    this.views = 0,
    this.liked = false,
    this.mine = false,
  }) : at = at ?? DateTime.now().millisecondsSinceEpoch;

  final String id;

  /// Post.id this replies to.
  final String postId;
  final String authorId;
  final String body;
  final String? timeLabel;
  final int at;
  int likes;
  int views;
  bool liked;
  final bool mine;

  String get time => timeLabel ?? ForumStore.relativeTime(at);

  Map<String, dynamic> toJson() =>
      {'id': id, 'parent': postId, 'author': authorId, 'body': body, 'at': at};

  factory Reply.fromJson(Map<String, dynamic> j) => Reply(
        id: '${j['id']}',
        postId: '${j['parent']}',
        authorId: (j['author'] as String?) ?? ForumStore.meId,
        body: (j['body'] ?? '') as String,
        at: (j['at'] as num?)?.toInt(),
        mine: true,
      );
}

// ============================================================== groups

class Group {
  Group({
    required this.id,
    required this.name,
    this.intro = '',
    List<String>? members,
    this.ownerId = ForumStore.meId,
    int? at,
  })  : members = members ?? [],
        at = at ?? DateTime.now().millisecondsSinceEpoch;

  final String id;
  String name;
  String intro;

  /// UserProfile ids (sample members only; '本机体验版使用示例成员，不会发送邀请。').
  final List<String> members;
  final String ownerId;
  final int at;

  bool get mine => ownerId == ForumStore.meId;

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'body': intro, 'members': members, 'at': at};

  factory Group.fromJson(Map<String, dynamic> j) => Group(
        id: '${j['id']}',
        name: (j['name'] as String?) ?? '',
        intro: (j['body'] ?? j['intro'] ?? '') as String,
        members: [
          for (final m in (j['members'] as List? ?? const []))
            ForumStore._idForLegacyName('$m')
        ],
        at: (j['at'] as num?)?.toInt(),
      );
}

// ============================================================== store

class ForumStore extends ChangeNotifier {
  ForumStore({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('campus.local') {
    _loadSeed();
  }

  /// Shared instance for apps that don't want to wire a provider.
  static final ForumStore instance = ForumStore();

  final MethodChannel _channel;

  // ---------------------------------------------------------- constants
  static const String meId = 'rdfzer';
  static const String publicBoard = '全校';

  /// Feed tabs exactly as in his original (ref/v3home/home.png):
  /// 为你推荐 · 正在关注 · 本班级 · 全校 · 校园 · 社团 · [+]
  static const List<String> tabs = ['为你推荐', '正在关注', '本班级', '全校', '校园', '社团'];

  /// Post boards (composer choices).
  static const List<String> boards = ['全校', '本班级', '校园', '社团'];

  static const Map<String, UserProfile> seedUsers = {
    'rdfzer': UserProfile(
        id: 'rdfzer',
        name: '附中同学',
        handle: '@rdfzer',
        glyph: AvatarGlyph.person,
        avatarBg: 0xFFFFFFFF,
        avatarFg: 0xFF000000,
        bio: '非官方校园社区 · 本机体验版',
        isMe: true),
    'focus': UserProfile(
        id: 'focus',
        name: '光影社',
        handle: '@focus',
        glyph: AvatarGlyph.aperture,
        avatarBg: 0xFFE7E7E7,
        avatarFg: 0xFF141414),
    'orbit': UserProfile(
        id: 'orbit',
        name: '晚风与星轨',
        handle: '@orbit',
        glyph: AvatarGlyph.moon,
        avatarBg: 0xFF2B2F3A,
        avatarFg: 0xFFF2F2F2),
    'radio': UserProfile(
        id: 'radio',
        name: '课间电台',
        handle: '@radio',
        glyph: AvatarGlyph.wave,
        avatarBg: 0xFF3A3A3A,
        avatarFg: 0xFFF2F2F2),
    'read': UserProfile(
        id: 'read',
        name: '翻页的人',
        handle: '@read',
        glyph: AvatarGlyph.book,
        avatarBg: 0xFFE7E7E7,
        avatarFg: 0xFF141414),
    // Not on screen in the video; name from recovered strings, handle from the
    // snapshot identifier `court` (guess).
    'court': UserProfile(
        id: 'court',
        name: '球场边见',
        handle: '@court',
        glyph: AvatarGlyph.ball,
        avatarBg: 0xFF3A3A3A,
        avatarFg: 0xFFF2F2F2),
  };

  // ---------------------------------------------------------- state
  final Map<String, UserProfile> users = Map.of(seedUsers);
  final List<Post> posts = [];
  final List<Reply> replies = [];
  final List<Group> groups = [];
  final Set<String> following = {};
  final Set<String> hidden = {};
  bool loaded = false;

  UserProfile get me => users[meId]!;
  UserProfile user(String id) =>
      users[id] ??
      UserProfile(id: id, name: id, handle: '@$id', glyph: AvatarGlyph.person);

  // ---------------------------------------------------------- seed data
  // Top four posts, order, handles, times, counts and texts are EXACT from his
  // original app (ref/v3home/home.png, video 79b6…mp4 t≈5.6s).
  // Posts s5–s7 and all replies use recovered original strings; their
  // author/time/count pairing is guessed (not visible in the recording).
  void _loadSeed() {
    posts
      ..clear()
      ..addAll([
        Post(
            id: 's1',
            authorId: 'focus',
            board: '社团',
            timeLabel: '12分钟',
            image: 'assets/campus.jpg',
            replyCount: 2,
            reposts: 16,
            likes: 128,
            views: 1800,
            body: '把熟悉的校园画进一张明信片。\n你最想把附中的哪个角落寄给未来的自己？'),
        Post(
            id: 's2',
            authorId: 'orbit',
            board: '全校',
            timeLabel: '28分钟',
            replyCount: 1,
            reposts: 6,
            likes: 76,
            views: 931,
            body: '晚自习前的十分钟，操场上空的月亮特别亮。有人想组个观星小队吗？'),
        Post(
            id: 's3',
            authorId: 'radio',
            board: '校园',
            timeLabel: '2小时',
            replyCount: 0,
            reposts: 4,
            likes: 62,
            views: 813,
            body: '征集下课铃之后的声音。篮球落地、风吹过树叶、走廊里的一句「等我一下」……'),
        Post(
            id: 's4',
            authorId: 'read',
            board: '本班级',
            timeLabel: '1小时',
            // counts hidden behind the FAB in the recording → guessed
            replyCount: 0,
            reposts: 3,
            likes: 41,
            views: 520,
            body: '想在班里办一次旧书交换，扉页里夹一张给下一位读者的便签。大家最近在看什么书？'),
        Post(
            id: 's5',
            authorId: 'focus',
            board: '本班级',
            timeLabel: '42分钟',
            reposts: 5,
            likes: 44,
            views: 520,
            body: '这周班赛的照片我整理好了，想一起做纪念册的同学在这里集合吧。'),
        Post(
            id: 's6',
            authorId: 'court',
            board: '社团',
            timeLabel: '1小时',
            reposts: 2,
            likes: 27,
            views: 388,
            body: '放学后三人篮球，差一位队友。新手也欢迎，打完一起吃饭！'),
        Post(
            id: 's7',
            authorId: 'read',
            board: '本班级',
            timeLabel: '5分钟',
            reposts: 1,
            likes: 18,
            views: 205,
            body: '明天下午班级读书分享会，大家记得带上想推荐的那本书。'),
      ]);
    // Reply counts in the video: s1 = 2, s2 = 1 → these three recovered
    // reply strings fit exactly.
    replies
      ..clear()
      ..addAll([
        Reply(id: 's1r1', postId: 's1', authorId: 'read', timeLabel: '10分钟', likes: 12, views: 140,
            body: '图书馆靠窗的那一排座位！'),
        Reply(id: 's1r2', postId: 's1', authorId: 'court', timeLabel: '8分钟', likes: 9, views: 98,
            body: '操场看台。每年运动会都能在那里拍到好朋友。'),
        Reply(id: 's2r1', postId: 's2', authorId: 'focus', timeLabel: '15分钟', likes: 5, views: 61,
            body: '算我一个，我带三脚架。'),
      ]);
    // Seed replyCount already counts these seed replies.
  }

  /// Sample members offered when creating a group.
  static const List<String> sampleMembers = ['radio', 'focus', 'orbit', 'read', 'court'];

  static String _idForLegacyName(String nameOrId) {
    if (seedUsers.containsKey(nameOrId)) return nameOrId;
    for (final u in seedUsers.values) {
      if (u.name == nameOrId) return u.id;
    }
    return nameOrId;
  }

  // ---------------------------------------------------------- persistence
  Future<void> load() async {
    _loadSeed();
    groups.clear();
    try {
      final raw = await _channel.invokeMethod<String>('read') ?? '{}';
      final j = (jsonDecode(raw.isEmpty ? '{}' : raw) as Map).cast<String, dynamic>();

      // 0.2.0 format: replies were stored inside 'mine' with a 'parent' key.
      for (final e in (j['mine'] as List? ?? const [])) {
        final m = (e as Map).cast<String, dynamic>();
        if (m['parent'] != null) {
          final pid = '${m['parent']}';
          replies.add(Reply.fromJson({...m, 'parent': _legacySeed[pid] ?? pid}));
        } else {
          posts.add(Post.fromJson(m));
        }
      }
      for (final e in (j['replies'] as List? ?? const [])) {
        if (e is Map) replies.add(Reply.fromJson(e.cast<String, dynamic>()));
      }
      for (final e in (j['groups'] as List? ?? const [])) {
        groups.add(Group.fromJson((e as Map).cast<String, dynamic>()));
      }
      // 0.2.0 stored no 'replies' key and its seed ids (s1…) point at
      // different seed posts in 0.3.0: drop seed-post marks from that format
      // so they don't land on the wrong post. Own posts/groups are kept.
      final legacy = !j.containsKey('replies') && j.isNotEmpty;
      String mig(Object? e) => legacy ? (_legacySeed[e.toString()] ?? e.toString()) : e.toString();
      final likes = {...(j['likes'] as List? ?? const []).map(mig)};
      final saved = {...(j['saved'] as List? ?? const []).map(mig)};
      final reposts = {...(j['reposts'] as List? ?? const []).map(mig)};
      hidden
        ..clear()
        ..addAll((j['hidden'] as List? ?? const []).map(mig));
      following
        ..clear()
        ..addAll((j['following'] as List? ?? const []).map((e) => _idForLegacyName('$e')));

      for (final p in posts) {
        if (likes.contains(p.id)) {
          p.liked = true;
          p.likes++;
        }
        if (reposts.contains(p.id)) {
          p.reposted = true;
          p.reposts++;
        }
        p.bookmarked = saved.contains(p.id);
      }
      for (final r in replies) {
        if (likes.contains(r.id)) {
          r.liked = true;
          r.likes++;
        }
        if (r.mine) {
          final p = postById(r.postId);
          if (p != null) p.replyCount++;
        }
      }
      posts.removeWhere((p) => hidden.contains(p.id));
      replies.removeWhere((r) => hidden.contains(r.id));
    } catch (_) {
      // Missing / corrupt data or no native side (tests): keep samples.
    }
    loaded = true;
    notifyListeners();
  }

  Map<String, dynamic> toJson() => {
        'mine': [
          for (final p in posts.where((p) => p.mine)) p.toJson(),
        ],
        'replies': [for (final r in replies.where((r) => r.mine)) r.toJson()],
        'groups': [for (final g in groups) g.toJson()],
        'likes': [
          ...posts.where((p) => p.liked).map((p) => p.id),
          ...replies.where((r) => r.liked).map((r) => r.id),
        ],
        'saved': [for (final p in posts.where((p) => p.bookmarked)) p.id],
        'reposts': [for (final p in posts.where((p) => p.reposted)) p.id],
        'hidden': hidden.toList(),
        'following': following.toList(),
      };

  /// 设置和隐私 → 清除本机数据: back to the seed, persisted empty.
  /// 0.2.0-rebuild seed id → 0.3.0 seed id (same post/reply, matched by body).
  static const Map<String, String> _legacySeed = {
    's1': 's2', 's2': 's3', 's3': 's1', 's4': 's5', 's5': 's6', 's6': 's4', 's7': 's7',
    's1r1': 's2r1', 's3r1': 's1r1', 's3r2': 's1r2',
  };

  /// 清除本机数据: wipe storage and reseed.
  Future<void> clearLocalData() => resetLocal();
  Future<void> resetAll() => resetLocal();

  Future<void> resetLocal() async {
    _loadSeed();
    groups.clear();
    following.clear();
    hidden.clear();
    await save();
  }

  Future<void> save() async {
    notifyListeners();
    try {
      await _channel.invokeMethod('save', jsonEncode(toJson()));
    } catch (_) {}
  }

  /// System image picker. Returns local path or null. May throw
  /// PlatformException with a user-facing message from native side
  /// ('请选择小于 12 MB 的图片' / '未找到图片选择器').
  Future<String?> pickPhoto() => _channel.invokeMethod<String>('photo');

  Future<void> share(Post p) async {
    try {
      await _channel.invokeMethod('share', '${user(p.authorId).name} · 人大附中论坛\n${p.body}');
    } catch (_) {}
  }

  // ---------------------------------------------------------- queries
  Post? postById(String id) {
    for (final p in posts) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Public timeline: device posts newest first on top, then seeds in
  /// authored order (as in the original).
  List<Post> get feed {
    final list = posts.where((p) => p.groupId == null).toList();
    final seeds = list.where((p) => !p.mine).toList();
    final mine = list.where((p) => p.mine).toList()..sort((a, b) => b.at.compareTo(a.at));
    return [...mine, ...seeds];
  }

  /// Posts for a tab label from [tabs].
  List<Post> feedFor(String tab) {
    switch (tab) {
      case '为你推荐':
        return feed;
      case '正在关注':
        return followingFeed;
      default:
        return feed.where((p) => p.board == tab).toList();
    }
  }

  List<Post> get followingFeed =>
      feed.where((p) => following.contains(p.authorId) || p.mine).toList();

  List<Post> get bookmarks => posts.where((p) => p.bookmarked).toList();

  List<Post> postsBy(String userId) => [
        ...posts.where((p) => p.authorId == userId && p.groupId == null),
        if (userId == meId) ...posts.where((p) => p.reposted && p.authorId != meId),
      ];

  List<Post> inGroup(Group g) =>
      posts.where((p) => p.groupId == g.id).toList()..sort((a, b) => b.at.compareTo(a.at));

  List<Reply> repliesTo(Post p) =>
      replies.where((r) => r.postId == p.id).toList()..sort((a, b) => a.at.compareTo(b.at));

  List<Post> search(String q) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return const [];
    return posts.where((p) {
      final u = user(p.authorId);
      return p.body.toLowerCase().contains(s) ||
          u.name.toLowerCase().contains(s) ||
          u.handle.toLowerCase().contains(s) ||
          p.board.contains(s) ||
          groups.any((g) => g.id == p.groupId && g.name.toLowerCase().contains(s));
    }).toList();
  }

  List<Group> searchGroups(String q) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return const [];
    return groups.where((g) => g.name.toLowerCase().contains(s) || g.intro.toLowerCase().contains(s)).toList();
  }

  List<UserProfile> searchUsers(String q) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return const [];
    return users.values
        .where((u) => u.name.toLowerCase().contains(s) || u.handle.toLowerCase().contains(s))
        .toList();
  }

  bool isFollowing(String userId) => following.contains(userId);

  // ---------------------------------------------------------- actions
  String _newId(String prefix) => '$prefix${DateTime.now().microsecondsSinceEpoch}';

  Post addPost(String body, {String board = publicBoard, String? image, String? groupId}) {
    final p = Post(
        id: _newId('p'), authorId: meId, body: body.trim(), board: board, image: image, groupId: groupId, mine: true);
    posts.add(p);
    save();
    return p;
  }

  Reply addReply(Post to, String body) {
    final r = Reply(id: _newId('r'), postId: to.id, authorId: meId, body: body.trim(), mine: true);
    replies.add(r);
    to.replyCount++;
    save();
    return r;
  }

  /// Returns new liked state.
  bool toggleLike(Post p) {
    p.liked = !p.liked;
    p.likes += p.liked ? 1 : -1;
    save();
    return p.liked;
  }

  bool toggleReplyLike(Reply r) {
    r.liked = !r.liked;
    r.likes += r.liked ? 1 : -1;
    save();
    return r.liked;
  }

  /// Returns new reposted state ('你已转发' / '已取消转发').
  bool toggleRepost(Post p) {
    p.reposted = !p.reposted;
    p.reposts += p.reposted ? 1 : -1;
    save();
    return p.reposted;
  }

  /// Returns new bookmarked state ('已收藏' / '已移出收藏').
  bool toggleBookmark(Post p) {
    p.bookmarked = !p.bookmarked;
    save();
    return p.bookmarked;
  }

  /// Returns new following state ('已关注' / '取消关注').
  bool toggleFollow(String userId) {
    final now = !following.contains(userId);
    now ? following.add(userId) : following.remove(userId);
    save();
    return now;
  }

  /// Own posts are removed; seed posts are hidden (persisted).
  void deletePost(Post p) {
    posts.removeWhere((x) => x.id == p.id);
    replies.removeWhere((r) => r.postId == p.id);
    if (!p.mine) hidden.add(p.id);
    save();
  }

  void deleteReply(Reply r) {
    replies.removeWhere((x) => x.id == r.id);
    final p = postById(r.postId);
    if (p != null && p.replyCount > 0) p.replyCount--;
    if (!r.mine) hidden.add(r.id);
    save();
  }

  /// Simulated view increment when a post is opened.
  void markViewed(Post p) {
    p.views++;
    notifyListeners();
  }

  // ---------------------------------------------------------- groups
  /// Error text or null. Strings exact from the original.
  String? validateGroupName(String name, {Group? editing}) {
    final n = name.trim();
    if (n.isEmpty) return '请输入群组名称';
    if (n.runes.length > 16) return '群名最多 16 个字';
    if (groups.any((g) => g.name == n && !identical(g, editing))) return '这个名称已被使用';
    return null;
  }

  Group createGroup(String name, {String intro = '', List<String>? members}) {
    final g = Group(
        id: _newId('g'), name: name.trim(), intro: intro.trim(), members: members ?? List.of(sampleMembers));
    groups.add(g);
    save();
    return g;
  }

  void updateGroup(Group g, {String? name, String? intro, List<String>? members}) {
    if (name != null) g.name = name.trim();
    if (intro != null) g.intro = intro.trim();
    if (members != null) {
      g.members
        ..clear()
        ..addAll(members);
    }
    save();
  }

  void deleteGroup(Group g) {
    groups.remove(g);
    posts.removeWhere((p) => p.groupId == g.id);
    save();
  }

  // ---------------------------------------------------------- formatting
  static String relativeTime(int at, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final t = DateTime.fromMillisecondsSinceEpoch(at);
    final d = n.difference(t);
    if (d.inMinutes < 1) return '刚刚';
    if (d.inMinutes < 60) return '${d.inMinutes}分钟';
    if (d.inHours < 24) return '${d.inHours}小时';
    if (t.year == n.year) return '${t.month}月${t.day}日';
    return '${t.year}年${t.month}月${t.day}日';
  }

  /// X-style compact counts as seen in the original: 0 → '' , 931, 1.8k, 1.2万.
  static String compact(int n) => fmt.xCount(n);

}

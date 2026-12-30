// Shared data layer for 人大附中论坛 0.3.0 (campus.rdfz.forum).
// Drop at: lib/data/models.dart  →  import 'package:tweaxy/data/models.dart';
//
// Everything is local. Persistence goes through the same native channel the
// original app used: MethodChannel('campus.local'), methods
//   'read'  -> String JSON (SharedPreferences "forum"/"feed", "{}" when empty)
//   'save'  <- String JSON
//   'photo' -> String? local file path of a picked image (<=40 MiB) or null
//   'share' <- String text, opens the system share sheet
// The JSON layout written by the 0.2.0 reconstruction (keys mine / groups /
// likes / saved / reposts / hidden / following) is read back, and so are the
// alternative key spellings that exist in the original snapshot string pool
// (id, group, image, time, at, likes, replies, saved, hidden, members,
// groups), so data written by either build loads.

import 'dart:convert';
import 'dart:collection';
import 'dart:math' show Random;
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/media/attachment_import.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/util/format.dart' as fmt;

part 'campus_publication.dart';
part 'feed_indexes.dart';
part 'snapshot_persistence.dart';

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
    this.avatarPath,
    this.bannerPath,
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
  final String? avatarPath, bannerPath;

  /// X-style blue badge. Off for all seed users (original showed none).
  final bool verified;
  final bool isMe;

  /// First character, for fallback avatars.
  String get initial => name.isEmpty ? '?' : name.characters1;
}

extension on String {
  String get characters1 =>
      runes.isEmpty ? '' : String.fromCharCode(runes.first);
}

// ============================================================== posts

class Post {
  Post({
    required this.id,
    required this.authorId,
    required String body,
    this.board = ForumStore.publicBoard,
    this.classId = ForumStore.demoClass,
    PublicationState? publication,
    this.groupId,
    String? image,
    List<String> photos = const [],
    this.videoFile,
    List<ForumFileAttachment> files = const [],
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
  }) : _body = body,
       images = _normalizePhotos(image, photos),
       files = List.unmodifiable(files),
       publication = publication ?? PublicationState(),
       at = at ?? DateTime.now().millisecondsSinceEpoch {
    if (files.length > 1) throw ArgumentError('每帖最多一个文件');
    if (images.isNotEmpty && videoFile != null)
      throw ArgumentError('图片和视频不能同时添加');
    if (videoFile != null && !validLocalVideoPath(videoFile!)) {
      throw ArgumentError('无效的本机视频路径');
    }
  }

  final String id;

  /// UserProfile.id of the author.
  final String authorId;
  String _body;
  String get body => _body;

  /// One of ForumStore.boards ('全校', '本班级', '校园', '社团').
  final String board;
  final String classId;
  final PublicationState publication;

  /// Group id when posted inside a local group, else null.
  final String? groupId;

  /// 'assets/...' or an absolute local file path. Shown in FULL COLOUR.
  final List<String> images;
  String? get image => images.isEmpty ? null : images.first;
  final String? videoFile;
  final List<ForumFileAttachment> files;
  static bool validNewPhotoPath(String path) =>
      !path.contains(String.fromCharCode(0)) &&
      !path.split('/').contains('..') &&
      ((path.startsWith('/') &&
              RegExp(
                r'/forum_media/photo[-0-9]+[.](img|jpg|jpeg|png|gif|webp)$',
              ).hasMatch(path)) ||
          RegExp(
            r'^(asset:)?assets/[a-zA-Z0-9_-]+[.](jpg|jpeg|png|gif|webp)$',
          ).hasMatch(path));
  static List<String> _normalizePhotos(String? legacy, List<String> photos) {
    if (photos.isEmpty)
      return List.unmodifiable(legacy == null ? <String>[] : [legacy]);
    if (photos.length > 4 ||
        photos.toSet().length != photos.length ||
        photos.any((p) => !validNewPhotoPath(p)) ||
        legacy != null && legacy != photos.first)
      throw ArgumentError('最多四张本机图片，不能重复或混入未授权路径');
    return List.unmodifiable(photos);
  }

  /// Only native-picker managed files, never arbitrary URLs or other folders.
  static bool validLocalVideoPath(String path) =>
      path.startsWith('/') &&
      !path.split('/').contains('..') &&
      !path.contains(String.fromCharCode(0)) &&
      RegExp(
        r'/forum_media/video[-0-9]+[.](mp4|mov|webm|3gp|mkv)$',
      ).hasMatch(path);
  bool get hasVideo => videoFile != null;
  bool get hasMedia => image != null || hasVideo || files.isNotEmpty;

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
    'classId': classId,
    'publication': publication.toJson(),
    'group': groupId,
    'image': image,
    if (images.length > 1) 'images': images,
    if (videoFile != null) 'video': videoFile,
    if (files.isNotEmpty) 'files': [for (final f in files) f.toJson()],
    'at': at,
  };

  // Reuse detached row objects between saves. No public caller receives
  // these cached maps, and a change replaces the map rather than mutating
  // it while a previous snapshot may be in the write queue/isolate.
  Map<String, dynamic>? _durableRowCache;
  String? _cachedBody, _cachedHold;
  int? _cachedRevision, _cachedEditAt;
  Map<String, dynamic> _durableRow() {
    final row = _durableRowCache;
    if (row != null &&
        _cachedBody == _body &&
        _cachedRevision == publication.revision &&
        _cachedHold == publication.holdReason &&
        _cachedEditAt == publication.editedAtMs)
      return row;
    _cachedBody = _body;
    _cachedRevision = publication.revision;
    _cachedHold = publication.holdReason;
    _cachedEditAt = publication.editedAtMs;
    return _durableRowCache = toJson();
  }

  factory Post.fromJson(Map<String, dynamic> j) => Post(
    id: '${j['id']}',
    authorId: (j['author'] as String?) ?? ForumStore.meId,
    body: (j['body'] ?? j['text'] ?? '') as String,
    board: (j['board'] as String?) ?? ForumStore.publicBoard,
    classId: j['classId'] as String? ?? ForumStore.demoClass,
    publication: PublicationState.restore(j['publication']),
    groupId: j['group'] as String?,
    image: j['image'] as String?,
    photos: j['images'] == null
        ? const []
        : List<String>.from(j['images'] as List),
    videoFile: j['video'] as String?,
    files: [
      for (final x in (j['files'] as List? ?? const []))
        ForumFileAttachment.fromJson(x as Map),
    ],
    timeLabel: null,
    at: (j['at'] as num?)?.toInt() ?? (j['time'] as num?)?.toInt(),
    mine: true,
  );
}

class Reply {
  final String classId;
  Reply({
    this.classId = ForumStore.demoClass,
    required this.id,
    required this.postId,
    required this.authorId,
    required String body,
    this.timeLabel,
    int? at,
    this.likes = 0,
    this.views = 0,
    this.liked = false,
    this.mine = false,
  }) : _body = body,
       at = at ?? DateTime.now().millisecondsSinceEpoch;

  final String id;

  /// Post.id this replies to.
  final String postId;
  final String authorId;
  String _body;
  String get body => _body;
  final String? timeLabel;
  final int at;
  int likes;
  int views;
  bool liked;
  final bool mine;

  String get time => timeLabel ?? ForumStore.relativeTime(at);

  Map<String, dynamic> toJson() => {
    'id': id,
    'classId': classId,
    'parent': postId,
    'author': authorId,
    'body': body,
    'at': at,
  };

  Map<String, dynamic>? _durableRowCache;
  String? _cachedBody;
  Map<String, dynamic> _durableRow() {
    final row = _durableRowCache;
    if (row != null && _cachedBody == _body) return row;
    _cachedBody = _body;
    return _durableRowCache = toJson();
  }

  factory Reply.fromJson(Map<String, dynamic> j) => Reply(
    id: '${j['id']}',
    postId: '${j['parent']}',
    classId: j['classId'] as String? ?? ForumStore.demoClass,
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
    this.listed = false,
    this.isDemo = false,
    List<String>? legacyExampleMembers,
    int? at,
  }) : _members = [
         ...{...?members, if (!isDemo) ownerId},
       ],
       legacyExampleMembers = List.unmodifiable(legacyExampleMembers ?? []),
       at = at ?? DateTime.now().millisecondsSinceEpoch;

  final String id;
  String name;
  String intro;
  bool listed;
  final bool isDemo;
  final List<String> _members;
  List<String> get members => UnmodifiableListView(_members);
  final String ownerId;
  final int at;

  // Retain historical example metadata for migration, not as membership.
  // The old local app added example people without any actual invitations.
  final List<String> legacyExampleMembers;

  bool get mine => ownerId == ForumStore.meId && !isDemo;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'body': intro,
    'ownerId': ownerId,
    'listed': listed,
    'isDemo': isDemo,
    'members': List<String>.of(_members),
    if (legacyExampleMembers.isNotEmpty)
      'legacyExampleMembers': List<String>.of(legacyExampleMembers),
    'at': at,
  };

  factory Group.fromJson(Map<String, dynamic> j) {
    final rawOwner = j['ownerId'];
    final legacy = rawOwner == null;
    final owner = legacy ? ForumStore.meId : rawOwner;
    if (owner is! String || owner.isEmpty) {
      throw const FormatException('Invalid local community owner');
    }
    final rawMembers = j['members'];
    if (rawMembers != null &&
        (rawMembers is! List ||
            rawMembers.any((m) => m is! String || m.isEmpty))) {
      throw const FormatException('Invalid local community members');
    }
    final rawId = j['id'];
    if ((rawId is! String && rawId is! num) || '$rawId'.isEmpty) {
      throw const FormatException('Invalid local community identifier');
    }
    final members = [
      for (final m in (rawMembers as List? ?? const []))
        legacy ? ForumStore._idForLegacyName('$m') : m as String,
    ];
    if (members.any((m) => m.isEmpty)) {
      throw const FormatException('Invalid local community member');
    }
    return Group(
      id: '$rawId',
      name: (j['name'] as String?) ?? '',
      intro: (j['body'] ?? j['intro'] ?? '') as String,
      ownerId: owner,
      // Missing old owner was always the original rdfzer demo account. Do
      // not turn the old roster of example people into genuine membership.
      members: legacy ? const [] : members,
      legacyExampleMembers: legacy
          ? members
          : [
              for (final m in (j['legacyExampleMembers'] as List? ?? const []))
                '$m',
            ],
      listed: !legacy && j['listed'] == true,
      isDemo: !legacy && j['isDemo'] == true,
      at: (j['at'] as num?)?.toInt(),
    );
  }
}

// ============================================================== store

class ForumStore extends ChangeNotifier {
  // A covered tab can decide if its data changed without listening to
  // every mutation while inactive. Never compare IDs alone for read access.
  int _changeRevision = 0;
  int get changeRevision => _changeRevision;
  int _viewOnlyRevision = -1;

  // A compact list has no inline views counter. Only allow it to skip a
  // single, known count update. A nested non-view notification always wins.
  bool onlyViewChangedSince(int previous) =>
      _changeRevision == previous + 1 && _viewOnlyRevision == _changeRevision;
  @override
  void notifyListeners() {
    _changeRevision++;
    super.notifyListeners();
  }

  ForumStore({
    MethodChannel? channel,
    this.campusSession = const CampusSession(
      memberId: meId,
      classId: demoClass,
    ),
    this.campusReviewer,
    this.campusRestrictions,
    this.classDwell = const Duration(hours: 24),
    DateTime Function()? clock,
  }) : assert(!classDwell.isNegative),
       campusNow = clock ?? DateTime.now,
       _channel = channel ?? const MethodChannel('campus.local') {
    _loadSeed();
    campusRestrictions?.addListener(_restrictionChanged);
  }

  /// Shared instance for apps that don't want to wire a provider.
  static final ForumStore instance = ForumStore();

  final MethodChannel _channel;
  static const demoClass = 'device-demo-class';
  final CampusSession campusSession;
  final CampusReviewGateway? campusReviewer;
  // Owned by the future authenticated adapter, never loaded from local JSON.
  final CampusRestrictionDirectory? campusRestrictions;
  CampusRestriction? get campusRestriction =>
      campusRestrictions?.value.forViewer(campusSession.memberId);
  bool allowsCampusAction(CampusAction action) =>
      !(campusRestriction?.denies(action) ?? false);
  void _restrictionChanged() {
    if (!_disposed) notifyListeners();
  }

  final Duration classDwell;
  final DateTime Function() campusNow;
  void _announceCampus() => notifyListeners();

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
      isMe: true,
    ),
    'focus': UserProfile(
      id: 'focus',
      name: '光影社',
      handle: '@focus',
      glyph: AvatarGlyph.aperture,
      avatarBg: 0xFFE7E7E7,
      avatarFg: 0xFF141414,
    ),
    'orbit': UserProfile(
      id: 'orbit',
      name: '晚风与星轨',
      handle: '@orbit',
      glyph: AvatarGlyph.moon,
      avatarBg: 0xFF2B2F3A,
      avatarFg: 0xFFF2F2F2,
    ),
    'radio': UserProfile(
      id: 'radio',
      name: '课间电台',
      handle: '@radio',
      glyph: AvatarGlyph.wave,
      avatarBg: 0xFF3A3A3A,
      avatarFg: 0xFFF2F2F2,
    ),
    'read': UserProfile(
      id: 'read',
      name: '翻页的人',
      handle: '@read',
      glyph: AvatarGlyph.book,
      avatarBg: 0xFFE7E7E7,
      avatarFg: 0xFF141414,
    ),
    // Not on screen in the video; name from recovered strings, handle from the
    // snapshot identifier `court` (guess).
    'court': UserProfile(
      id: 'court',
      name: '球场边见',
      handle: '@court',
      glyph: AvatarGlyph.ball,
      avatarBg: 0xFF3A3A3A,
      avatarFg: 0xFFF2F2F2,
    ),
  };

  // ---------------------------------------------------------- state
  final Map<String, UserProfile> users = Map.of(seedUsers);
  final _VersionedList<Post> _posts = _VersionedList<Post>();
  final _VersionedList<Reply> _replies = _VersionedList<Reply>();
  List<Post> get posts => _posts;
  List<Reply> get replies => _replies;
  final _FeedIndexes _indexes = _FeedIndexes();
  final _CampusFeedCache _schoolCache = _CampusFeedCache();
  final _CampusFeedCache _classCache = _CampusFeedCache();
  final List<Group> groups = [];
  bool _communityMutation = false;
  final Set<String> _pendingCommunityGrants = {};
  final Set<String> _pendingCommunityListings = {};

  // A separate, explicitly local demonstration catalogue. No member count,
  // invitation, content or remote account is manufactured by discovery.
  final List<Group> _communityCatalogue = [
    Group(
      id: 'local-demo-photo-community',
      name: '校园摄影',
      intro: '本机示例社群：分享校园影像。',
      ownerId: 'local-demo-catalogue',
      listed: true,
      isDemo: true,
      at: 0,
    ),
    Group(
      id: 'local-demo-reading-community',
      name: '阅读交流',
      intro: '本机示例社群：记录阅读与讨论。',
      ownerId: 'local-demo-catalogue',
      listed: true,
      isDemo: true,
      at: 0,
    ),
  ];

  final Set<String> following = {};
  final Set<String> hidden = {};
  bool loaded = false;
  String? loadError;
  String? saveError;
  // A native transaction may have reached disk without a verifiable ACK.
  // Ordinary platform save failures remain retryable as before. Only the
  // explicit uncertain result seals the old in-memory writer until readback.
  bool _saveOutcomeUncertain = false;
  bool get saveOutcomeUncertain => _saveOutcomeUncertain;
  static const storageUncertainNotice = '本机保存结果无法确认，请重新读取。';
  static const storageUncertainEditorNotice = '保存结果无法确认，请返回重新读取';

  void _markSaveOutcomeUncertain() {
    _saveOutcomeUncertain = true;
    loadError = storageUncertainNotice;
    saveError = storageUncertainNotice;
    _updateSaveUi();
  }

  int resetEpoch = 0;
  Future<bool> _lastSave = Future.value(true);
  Future<void> _writeTail = Future.value();
  _QueuedSnapshot? _pendingEngagement;
  bool _disposed = false;
  @override
  void dispose() {
    // Writes already queued are still committed. A closed view must not be
    // notified by an isolate/native callback after disposal.
    _disposed = true;
    campusRestrictions?.removeListener(_restrictionChanged);
    super.dispose();
  }

  void _updateSaveUi() {
    if (!_disposed) notifyListeners();
  }

  final Set<String> _pendingPhotoDeletes = {};
  final Set<String> _draftPhotos = {};
  bool _pruneAfterSave = false, _resetting = false, _pickingPhoto = false;
  Future<bool> get lastSave => _lastSave;
  List<String> get _referencedPhotos => [
    if (me.avatarPath != null) me.avatarPath!,
    if (me.bannerPath != null) me.bannerPath!,
    for (final p in posts) ..._mediaPaths(p),
  ];

  Iterable<String> _mediaPaths(Post p) sync* {
    yield* p.images;
    if (p.videoFile != null) yield p.videoFile!;
    for (final file in p.files) yield file.path;
  }

  UserProfile get me => users[meId]!;
  UserProfile user(String id) =>
      users[id] ??
      UserProfile(id: id, name: id, handle: '@$id', glyph: AvatarGlyph.person);

  // ---------------------------------------------------------- seed data
  // Top four posts, order, handles, times, counts and texts are EXACT from his
  // original app (ref/v3home/home.png, video 79b6…mp4 t≈5.6s).
  // Posts s5–s7 and all replies use recovered original strings; their
  // author/time/count pairing is guessed (not visible in the recording).
  void _clearFeedCaches() {
    _indexes.clear();
    _schoolCache.clear();
    _classCache.clear();
  }

  void _loadSeed() {
    _clearFeedCaches();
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
          body: '把熟悉的校园画进一张明信片。\n你最想把附中的哪个角落寄给未来的自己？',
        ),
        Post(
          id: 's2',
          authorId: 'orbit',
          board: '全校',
          timeLabel: '28分钟',
          replyCount: 1,
          reposts: 6,
          likes: 76,
          views: 931,
          body: '晚自习前的十分钟，操场上空的月亮特别亮。有人想组个观星小队吗？',
        ),
        Post(
          id: 's3',
          classId: 'demo-editorial-A',
          authorId: 'radio',
          board: '校园',
          timeLabel: '2小时',
          replyCount: 0,
          reposts: 4,
          likes: 62,
          views: 813,
          body: '征集下课铃之后的声音。篮球落地、风吹过树叶、走廊里的一句「等我一下」……',
        ),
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
          body: '想在班里办一次旧书交换，扉页里夹一张给下一位读者的便签。大家最近在看什么书？',
        ),
        Post(
          id: 's5',
          authorId: 'focus',
          board: '本班级',
          timeLabel: '42分钟',
          reposts: 5,
          likes: 44,
          views: 520,
          body: '这周班赛的照片我整理好了，想一起做纪念册的同学在这里集合吧。',
        ),
        Post(
          id: 's6',
          classId: 'demo-editorial-B',
          authorId: 'court',
          board: '社团',
          timeLabel: '1小时',
          reposts: 2,
          likes: 27,
          views: 388,
          body: '放学后三人篮球，差一位队友。新手也欢迎，打完一起吃饭！',
        ),
        Post(
          id: 's7',
          authorId: 'read',
          board: '本班级',
          timeLabel: '5分钟',
          reposts: 1,
          likes: 18,
          views: 205,
          body: '明天下午班级读书分享会，大家记得带上想推荐的那本书。',
        ),
      ]);
    // Reply counts in the video: s1 = 2, s2 = 1 → these three recovered
    // reply strings fit exactly.
    replies
      ..clear()
      ..addAll([
        Reply(
          id: 's1r1',
          postId: 's1',
          authorId: 'read',
          timeLabel: '10分钟',
          likes: 12,
          views: 140,
          body: '图书馆靠窗的那一排座位！',
        ),
        Reply(
          id: 's1r2',
          postId: 's1',
          authorId: 'court',
          timeLabel: '8分钟',
          likes: 9,
          views: 98,
          body: '操场看台。每年运动会都能在那里拍到好朋友。',
        ),
        Reply(
          id: 's2r1',
          postId: 's2',
          authorId: 'focus',
          timeLabel: '15分钟',
          likes: 5,
          views: 61,
          body: '算我一个，我带三脚架。',
        ),
      ]);
    // Seed replyCount already counts these seed replies.
  }

  /// Sample members offered when creating a group.
  static const List<String> sampleMembers = [
    'radio',
    'focus',
    'orbit',
    'read',
    'court',
  ];

  static String _idForLegacyName(String nameOrId) {
    if (seedUsers.containsKey(nameOrId)) return nameOrId;
    for (final u in seedUsers.values) {
      if (u.name == nameOrId) return u.id;
    }
    return nameOrId;
  }

  // ---------------------------------------------------------- persistence
  Future<void> load() async {
    await _writeTail;
    loaded = false;
    loadError = null;
    notifyListeners();
    try {
      final raw = await _channel.invokeMethod<String>('read') ?? '{}';
      final input = raw.isEmpty ? '{}' : raw;
      final j = input.length > 128 * 1024
          ? await compute(
              _decodeForumSnapshot,
              input,
              debugLabel: 'forum: decode',
            )
          : _decodeForumSnapshot(input);
      if (j['schema'] != null && j['schema'] != 1)
        throw const FormatException('Unknown schema');
      final staged = ForumStore(
        channel: _channel,
        campusSession: campusSession,
        campusReviewer: campusReviewer,
        classDwell: classDwell,
        clock: campusNow,
      );
      try {
        staged._applyLoadedJson(j);
        _clearFeedCaches();
        users
          ..clear()
          ..addAll(staged.users);
        posts
          ..clear()
          ..addAll(staged.posts);
        replies
          ..clear()
          ..addAll(staged.replies);
        groups
          ..clear()
          ..addAll(staged.groups);
        following
          ..clear()
          ..addAll(staged.following);
        hidden
          ..clear()
          ..addAll(staged.hidden);
        // Only a successfully decoded authoritative snapshot unseals
        // the old writer. A failed read must not permit stale overwrites.
        _saveOutcomeUncertain = false;
      } finally {
        staged.dispose();
      }
      try {
        await _channel.invokeMethod<void>('prunePhotos', [
          ..._referencedPhotos,
          ..._draftPhotos,
        ]);
        saveError = null;
      } catch (_) {
        _pruneAfterSave = true;
        saveError = '部分本机媒体暂未清理，请重试。';
      }
    } catch (_) {
      loadError = '无法读取本机数据。原数据未覆盖，请重试。';
    } finally {
      loaded = true;
      notifyListeners();
    }
  }

  void _applyLoadedJson(Map<String, dynamic> j) {
    final profile = j['profile'];
    if (profile != null) {
      if (profile is! Map ||
          profile['name'] is! String ||
          profile['bio'] is! String)
        throw const FormatException('Invalid local profile');
      final avatar = profile['avatar'], banner = profile['banner'];
      if ((avatar != null &&
              (avatar is! String || !_validProfilePhoto(avatar))) ||
          (banner != null &&
              (banner is! String || !_validProfilePhoto(banner)))) {
        throw const FormatException('Invalid local profile media');
      }
      _applyProfile(
        profile['name'] as String,
        profile['bio'] as String,
        avatarPath: avatar as String?,
        bannerPath: banner as String?,
      );
    }
    final flagged = j['campusSeedState'];
    if (flagged is Map) {
      for (final p in posts) {
        final restored = PublicationState.restore(flagged[p.id]);
        p.publication.revision = restored.revision;
        p.publication.holdReason = restored.holdReason;
      }
    }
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
      replies.add(Reply.fromJson((e as Map).cast<String, dynamic>()));
    }
    for (final e in (j['groups'] as List? ?? const [])) {
      groups.add(Group.fromJson((e as Map).cast<String, dynamic>()));
    }
    // 0.2.0 stored no 'replies' key and its seed ids (s1…) point at
    // different seed posts in 0.3.0: drop seed-post marks from that format
    // so they don't land on the wrong post. Own posts/groups are kept.
    final legacy = !j.containsKey('replies') && j.isNotEmpty;
    String mig(Object? e) =>
        legacy ? (_legacySeed[e.toString()] ?? e.toString()) : e.toString();
    final likes = {...(j['likes'] as List? ?? const []).map(mig)};
    final saved = {...(j['saved'] as List? ?? const []).map(mig)};
    final reposts = {...(j['reposts'] as List? ?? const []).map(mig)};
    hidden
      ..clear()
      ..addAll((j['hidden'] as List? ?? const []).map(mig));
    following
      ..clear()
      ..addAll(
        (j['following'] as List? ?? const [])
            .map((e) => _idForLegacyName('$e'))
            .where(_isFollowable),
      );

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
    }
    posts.removeWhere((p) => hidden.contains(p.id));
    final ids = posts.map((p) => p.id).toSet();
    replies.removeWhere(
      (r) => hidden.contains(r.id) || !ids.contains(r.postId),
    );
    final replyCounts = <String, int>{};
    for (final r in replies) {
      replyCounts.update(r.postId, (count) => count + 1, ifAbsent: () => 1);
    }
    for (final p in posts) {
      p.replyCount = replyCounts[p.id] ?? 0;
    }
    if (posts.map((p) => p.id).toSet().length != posts.length ||
        replies.map((p) => p.id).toSet().length != replies.length ||
        groups.map((p) => p.id).toSet().length != groups.length) {
      throw const FormatException('Duplicate local data identifier');
    }
    for (final p in posts) {
      if (p.mine) p._durableRow();
    }
    for (final r in replies) {
      if (r.mine) r._durableRow();
    }
  }

  // Public export remains independent, with fresh mutable maps. Internal
  // snapshots may reuse their private immutable-by-convention JSON rows.
  Map<String, dynamic> toJson() => _document(reuseRows: false);
  Map<String, dynamic> _document({required bool reuseRows}) {
    final mine = <Map<String, dynamic>>[], comments = <Map<String, dynamic>>[];
    final likes = <String>[], saved = <String>[], reposts = <String>[];
    final seedState = <String, Map<String, Object?>>{};
    // One pass per collection, rather than rescanning posts five times.
    for (final p in posts) {
      if (p.mine) {
        mine.add(reuseRows ? p._durableRow() : p.toJson());
      } else if (p.publication.revision != 0 ||
          p.publication.holdReason != null) {
        seedState[p.id] = p.publication.toJson();
      }
      if (p.liked) likes.add(p.id);
      if (p.bookmarked) saved.add(p.id);
      if (p.reposted) reposts.add(p.id);
    }
    for (final r in replies) {
      if (r.mine) comments.add(reuseRows ? r._durableRow() : r.toJson());
      if (r.liked) likes.add(r.id);
    }
    return {
      'schema': 1,
      'profile': {
        'name': me.name,
        'bio': me.bio,
        if (me.avatarPath != null) 'avatar': me.avatarPath,
        if (me.bannerPath != null) 'banner': me.bannerPath,
      },
      'campusSeedState': seedState,
      'mine': mine,
      'replies': comments,
      'groups': [for (final g in groups) g.toJson()],
      'likes': likes,
      'saved': saved,
      'reposts': reposts,
      'hidden': hidden.toList(),
      'following': following.toList(),
    };
  }

  /// 设置和隐私 → 清除本机数据: back to the seed, persisted empty.
  /// 0.2.0-rebuild seed id → 0.3.0 seed id (same post/reply, matched by body).
  static const Map<String, String> _legacySeed = {
    's1': 's2',
    's2': 's3',
    's3': 's1',
    's4': 's5',
    's5': 's6',
    's6': 's4',
    's7': 's7',
    's1r1': 's2r1',
    's3r1': 's1r1',
    's3r2': 's1r2',
  };

  /// Explicitly confirmed reset. Metadata commits before media deletion.
  Future<bool> clearLocalData() => resetLocal();
  Future<bool> resetAll() => resetLocal();
  Future<bool> resetLocal() async {
    if (_resetting || _pickingPhoto) return false;
    // Explicitly confirmed reset remains possible from the load-error
    // recovery screen. But a reset already queued before an unknown result
    // may not erase that newly uncertain record without fresh confirmation.
    final confirmedAfterUncertainty = _saveOutcomeUncertain;
    _resetting = true;
    await _writeTail;
    if (_saveOutcomeUncertain && !confirmedAfterUncertainty) {
      _resetting = false;
      _updateSaveUi();
      return false;
    }
    try {
      await _channel.invokeMethod<void>('save', '{}');
    } catch (error) {
      if (error is PlatformException && error.code == 'save-uncertain') {
        _markSaveOutcomeUncertain();
      } else {
        saveError = '清除失败：无法写入本机存储。';
      }
      _resetting = false;
      notifyListeners();
      return false;
    }
    _saveOutcomeUncertain = false;
    _loadSeed();
    users
      ..clear()
      ..addAll(seedUsers);
    groups.clear();
    following.clear();
    hidden.clear();
    _draftPhotos.clear();
    loadError = null;
    loaded = true;
    resetEpoch++;
    _pendingPhotoDeletes.clear();
    _pruneAfterSave = true;
    _resetting = false;
    final ok = await save();
    return ok && saveError == null;
  }

  Future<bool> save() => _queueSnapshot(engagement: false);

  // Merge only a waiting, not-yet-started burst of local reaction snapshots.
  // Every structural/critical save is a separate boundary and its own future.
  // A full detached snapshot is captured at each call; later mutations cannot
  // change the durable state for an earlier critical operation.
  Future<bool> _saveEngagement() => _queueSnapshot(engagement: true);

  Future<bool> _queueSnapshot({required bool engagement}) {
    if (!loaded || loadError != null || _resetting) return Future.value(false);
    final snapshot = _document(reuseRows: true);
    final pending = _pendingEngagement;
    if (engagement && pending != null) {
      pending.data = snapshot;
      _updateSaveUi();
      return pending.task;
    }
    // Seal any pending engagement batch at a critical save boundary.
    _pendingEngagement = null;
    final request = _QueuedSnapshot(snapshot);
    if (engagement) _pendingEngagement = request;
    final task = _writeTail.then((_) async {
      if (identical(_pendingEngagement, request)) {
        _pendingEngagement = null;
      }
      // Requests may already have been queued before an earlier native
      // result became unknown. Never apply those stale full snapshots.
      if (_saveOutcomeUncertain) return false;
      final data = request.data;
      final oldError = saveError;
      try {
        // Large JSON serialization must not consume the UI isolate's frame
        // budget. Small saves stay in the same isolate to avoid spawn overhead.
        final records =
            (data['mine'] as List).length + (data['replies'] as List).length;
        final encoded = records >= 1000
            ? await compute(
                _encodeForumSnapshot,
                data,
                debugLabel: 'forum: encode',
              )
            : _encodeForumSnapshot(data);
        await _channel.invokeMethod<void>('save', encoded);
      } catch (error) {
        if (error is PlatformException && error.code == 'save-uncertain') {
          _markSaveOutcomeUncertain();
          return false;
        }
        saveError = '本机数据保存失败，请重试。';
        if (oldError != saveError) _updateSaveUi();
        return false;
      }
      try {
        // Metadata already committed. Do not decode/re-scan every post and
        // image after an ordinary like. Determine the media references only
        // when a deletion or startup/reset cleanup is actually pending.
        if (_pendingPhotoDeletes.isNotEmpty || _pruneAfterSave) {
          final savedPaths = {
            if (data['profile']['avatar'] is String)
              data['profile']['avatar'] as String,
            if (data['profile']['banner'] is String)
              data['profile']['banner'] as String,
            for (final m in data['mine'] as List) ...[
              if (m['images'] is List)
                ...(m['images'] as List).whereType<String>(),
              if (m['image'] is String) m['image'] as String,
              if (m['video'] is String) m['video'] as String,
              if (m['files'] is List)
                ...(m['files'] as List)
                    .whereType<Map>()
                    .map((f) => f['path'])
                    .whereType<String>(),
            ],
          };
          final activePaths = _referencedPhotos.toSet();
          for (final path in _pendingPhotoDeletes.toList()) {
            if (savedPaths.contains(path) ||
                activePaths.contains(path) ||
                _draftPhotos.contains(path))
              continue;
            await _channel.invokeMethod<void>('discardPhoto', path);
            _pendingPhotoDeletes.remove(path);
          }
          if (_pruneAfterSave && !_pickingPhoto) {
            await _channel.invokeMethod<void>('prunePhotos', [
              ...savedPaths,
              ...activePaths,
              ..._draftPhotos,
            ]);
            _pruneAfterSave = false;
          }
        }
        saveError = _pruneAfterSave ? '部分本机媒体暂未清理，请重试。' : null;
      } catch (_) {
        saveError = '数据已保存，但部分本机媒体暂未清理，请重试。';
      }
      if (oldError != saveError) _updateSaveUi();
      return true;
    });
    request.task = task;
    _lastSave = task;
    _writeTail = task.then<void>((_) {});
    _updateSaveUi();
    return task;
  }

  /// Compatibility channel; discards an app-owned photo OR video draft.
  Future<void> discardPhoto(String? path) async {
    if (path == null || path.startsWith('assets/') || path.startsWith('asset:'))
      return;
    _draftPhotos.remove(path);
    if (_referencedPhotos.contains(path)) return;
    if (_saveOutcomeUncertain) {
      // A rejected optimistic row may already be the durable row. The
      // subsequent genuine read/prune is the only authority for cleanup.
      _pruneAfterSave = true;
      return;
    }
    try {
      await _channel.invokeMethod<void>('discardPhoto', path);
    } catch (_) {
      _pendingPhotoDeletes.add(path);
      saveError = '部分本机媒体暂未清理，请重试。';
      if (!_disposed) notifyListeners();
    }
  }

  /// Existing photo/video channel still accepts no arguments and returns
  /// the historical path; a progress controller opts into true copy events.
  Future<String?> pickPhoto({AttachmentImportController? progress}) =>
      _pickMedia('photo', AttachmentKind.photo, progress);
  Future<String?> pickVideo({AttachmentImportController? progress}) =>
      _pickMedia('video', AttachmentKind.video, progress);
  Future<ForumFileAttachment?> pickFile({
    AttachmentImportController? progress,
  }) async {
    if (_pickingPhoto || _resetting) return null;
    _pickingPhoto = true;
    final owner = campusSession;
    try {
      await _writeTail;
      final file = progress == null
          ? await _channel
                .invokeMapMethod<String, dynamic>('file')
                .then(
                  (raw) =>
                      raw == null ? null : ForumFileAttachment.fromJson(raw),
                )
          : await progress.run(
              _channel,
              'file',
              AttachmentKind.file,
              (raw) => ForumFileAttachment.fromJson(raw as Map),
            );
      if (file != null && (_disposed || owner != campusSession)) {
        await discardPhoto(file.path);
        return null;
      }
      if (file != null) _draftPhotos.add(file.path);
      return file;
    } finally {
      _pickingPhoto = false;
    }
  }

  Future<String?> _pickMedia(
    String method,
    AttachmentKind kind,
    AttachmentImportController? progress,
  ) async {
    if (_pickingPhoto || _resetting) return null;
    _pickingPhoto = true;
    final owner = campusSession;
    try {
      await _writeTail;
      final path = progress == null
          ? await _channel.invokeMethod<String>(method)
          : await progress.run(_channel, method, kind, (raw) => raw as String);
      if (path != null &&
          (method == 'video' && !Post.validLocalVideoPath(path) ||
              method == 'photo' &&
                  progress != null &&
                  !Post.validNewPhotoPath(path))) {
        throw PlatformException(
          code: 'invalid_media_path',
          message: '无法使用该本机附件文件',
        );
      }
      if (path != null && (_disposed || owner != campusSession)) {
        await discardPhoto(path);
        return null;
      }
      if (path != null) _draftPhotos.add(path);
      return path;
    } finally {
      _pickingPhoto = false;
    }
  }

  Future<void> share(Post p) async {
    if (!inSchool(p)) return;
    try {
      await _channel.invokeMethod(
        'share',
        '${user(p.authorId).name} · 人大附中论坛\n${p.body}',
      );
    } catch (_) {}
  }

  // ---------------------------------------------------------- queries
  Post? postById(String id) {
    for (final p in _indexes.postsForId(_posts, id)) {
      if (canReadCampusPost(p)) return p;
    }
    return null;
  }

  /// Public timeline: device posts newest first on top, then seeds in
  /// authored order (as in the original).
  List<Post> get feed => _schoolFeed();
  List<Post> feedFor(String tab) {
    if (tab == '为你推荐') return feed;
    if (tab == '正在关注') return followingFeed;
    if (tab == '本班级') {
      final allowed = posts
          .where(
            (p) => p.groupId == null && _inClass(p) && !hidden.contains(p.id),
          )
          .toList();
      return _classCache.order(
        allowed,
        following,
        campusNow(),
        chronological: true,
      );
    }
    final school = _schoolFeed(chronological: true);
    return tab == '全校' ? school : school.where((p) => p.board == tab).toList();
  }

  // Following is a chronological projection, never another recommendation
  // ranking. Eligibility is recomputed first: following grants no access to
  // private class discussions, unapproved posts, hidden rows or groups.
  List<Post> get followingFeed => _schoolFeed(
    chronological: true,
  ).where((p) => following.contains(p.authorId) || p.mine).toList();
  List<Post> get bookmarks =>
      posts.where((p) => p.bookmarked && canReadCampusPost(p)).toList();
  List<Post> postsBy(String userId) =>
      [
        ...posts.where(
          (p) =>
              p.authorId == userId && p.groupId == null && canReadCampusPost(p),
        ),
        if (userId == meId)
          ...posts.where(
            (p) => p.reposted && p.authorId != meId && inSchool(p),
          ),
      ]..sort((a, b) {
        // A fixture's timestamp is recreated when loading. Keep original
        // posts before the separate repost projection, as in the stored feed.
        if ((a.authorId == userId) != (b.authorId == userId)) {
          return a.authorId == userId ? -1 : 1;
        }
        final order = b.at.compareTo(a.at);
        return order != 0 ? order : b.id.compareTo(a.id);
      });
  List<Post> inGroup(Group g) => !canReadGroupId(g.id)
      ? const []
      : (posts.where((p) => p.groupId == g.id).toList()
          ..sort((a, b) => b.at.compareTo(a.at)));
  List<Reply> repliesTo(Post p) =>
      canDiscuss(p) ? _indexes.sortedReplies(_replies, p) : [];

  List<Post> search(String q) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return const [];
    return feed.where((p) => matchesPost(p, s)).toList();
  }

  /// Callers filter their own readable projection. In particular a class
  /// bookmark can match without leaking into public results.
  bool matchesPost(Post p, String query) {
    if (!canReadCampusPost(p)) return false;
    final u = user(p.authorId);
    final text = [
      p.body,
      u.name,
      u.handle,
      p.board,
      for (final file in p.files) file.name,
    ].join(' ').toLowerCase();
    return query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .every(text.contains);
  }

  List<Group> searchGroups(String q) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return const [];
    return discoverableCommunities
        .where(
          (g) =>
              g.name.toLowerCase().contains(s) ||
              g.intro.toLowerCase().contains(s),
        )
        .toList();
  }

  List<UserProfile> searchUsers(String q) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return const [];
    return users.values
        .where(
          (u) =>
              u.name.toLowerCase().contains(s) ||
              u.handle.toLowerCase().contains(s),
        )
        .toList();
  }

  bool isFollowing(String userId) => following.contains(userId);

  // ---------------------------------------------------------- actions
  String _newId(String prefix) =>
      '$prefix${DateTime.now().microsecondsSinceEpoch}';

  Post addPost(
    String body, {
    String board = publicBoard,
    String? image,
    List<String> photos = const [],
    String? videoFile,
    List<ForumFileAttachment> files = const [],
    String? groupId,
  }) {
    if (!_verifiedLocal()) throw StateError('班级身份尚未确认');
    if (!allowsCampusAction(CampusAction.publishPost)) {
      throw StateError('当前发帖受限');
    }
    if (groupId != null && !canReadGroupId(groupId)) {
      throw StateError('仅社群成员可以发帖');
    }
    final p = Post(
      id: _newId('p'),
      classId: campusSession.classId,
      at: campusNow().millisecondsSinceEpoch,
      authorId: campusSession.memberId,
      body: body.trim(),
      board: board,
      image: image,
      photos: photos,
      videoFile: videoFile,
      files: files,
      groupId: groupId,
      mine: true,
    );
    posts.add(p);
    save();
    return p;
  }

  Reply addReply(Post to, String body) {
    if (!posts.contains(to) || !canDiscuss(to))
      throw StateError('仅本班成员可参与班内讨论');
    if (!allowsCampusAction(CampusAction.replyPost)) {
      throw StateError('当前回复受限');
    }
    to.publication.changed();
    final r = Reply(
      classId: campusSession.classId,
      id: _newId('r'),
      postId: to.id,
      authorId: campusSession.memberId,
      body: body.trim(),
      mine: true,
    );
    replies.add(r);
    to.replyCount++;
    save();
    return r;
  }

  Future<bool> publishPost(
    String body, {
    String board = publicBoard,
    String? image,
    List<String> photos = const [],
    String? videoFile,
    List<ForumFileAttachment> files = const [],
    String? groupId,
  }) async {
    if (!loaded ||
        loadError != null ||
        _resetting ||
        !_verifiedLocal() ||
        !allowsCampusAction(CampusAction.publishPost)) {
      return false;
    }
    if (groupId != null && !canReadGroupId(groupId)) return false;
    if ((image != null || photos.isNotEmpty) && videoFile != null) return false;
    if (photos.isNotEmpty)
      try {
        Post._normalizePhotos(image, photos);
      } catch (_) {
        return false;
      }
    if (videoFile != null &&
        (!Post.validLocalVideoPath(videoFile) ||
            !_draftPhotos.contains(videoFile)))
      return false;
    final selectedPhotos = photos.isNotEmpty
        ? photos
        : <String>[if (image != null) image];
    if (selectedPhotos.any(
      (path) =>
          !Post.validNewPhotoPath(path) ||
          (!path.startsWith('asset:') &&
              !path.startsWith('assets/') &&
              !_draftPhotos.contains(path)),
    ))
      return false;
    // A user-selected file must be an active draft from this store, never a
    // private-chat path or arbitrary path injected into a post constructor.
    if (files.length > 1 || files.any((f) => !_draftPhotos.contains(f.path)))
      return false;
    final p = addPost(
      body,
      board: board,
      image: image,
      photos: photos,
      videoFile: videoFile,
      files: files,
      groupId: groupId,
    );
    final attempt = lastSave;
    final saved = await attempt;
    if (saved &&
        allowsCampusAction(CampusAction.publishPost) &&
        (groupId == null || canReadGroupId(groupId))) {
      _draftPhotos.removeAll(_mediaPaths(p));
      return true;
    }
    // A newly trusted restriction/member change during local persistence
    // is not a successful publish. Remove the new local record without
    // discarding the editor's existing media draft. The second durable write
    // (and its genuine error state, if any) is not a remote server recall.
    posts.removeWhere((item) => item.id == p.id);
    if (saved || !identical(lastSave, attempt)) await save();
    notifyListeners();
    return false;
  }

  Future<bool> publishReply(String postId, String body) async =>
      await publishReplyReceipt(postId, body) != null;

  Future<Reply?> publishReplyReceipt(
    String postId,
    String body, {
    void Function(Reply)? onCreated,
  }) async {
    if (!loaded ||
        loadError != null ||
        _resetting ||
        !allowsCampusAction(CampusAction.replyPost))
      return null;
    final p = postById(postId);
    if (p == null || !canDiscuss(p)) return null;
    final r = addReply(p, body);
    final attempt = lastSave;
    try {
      onCreated?.call(r);
    } catch (_) {}
    final saved = await attempt;
    if (saved &&
        identical(postById(postId), p) &&
        canDiscuss(p) &&
        allowsCampusAction(CampusAction.replyPost))
      return r;
    replies.removeWhere((item) => item.id == r.id);
    p.replyCount = replies.where((r) => r.postId == p.id).length;
    // A rollback never restores an old public approval invalidated by a
    // reply. Keep the ordinary fail-closed review revision.
    if (saved || !identical(lastSave, attempt)) await save();
    notifyListeners();
    return null;
  }

  static bool _validProfilePhoto(String path) =>
      path.startsWith('/') && Post.validNewPhotoPath(path);
  bool _editingProfile = false;

  void _applyProfile(
    String name,
    String bio, {
    String? avatarPath,
    String? bannerPath,
  }) {
    final original = seedUsers[meId]!;
    users[meId] = UserProfile(
      id: original.id,
      name: name,
      handle: original.handle,
      glyph: original.glyph,
      avatarBg: original.avatarBg,
      avatarFg: original.avatarFg,
      bio: bio,
      avatarPath: avatarPath,
      bannerPath: bannerPath,
      verified: original.verified,
      isMe: true,
    );
  }

  /// Only the device demo account is locally editable. Verified author IDs
  /// and session claims are never changed by this presentation editor.
  Future<bool> updateLocalProfile(
    String name,
    String bio, {
    bool replaceImages = false,
    String? avatarPath,
    String? bannerPath,
  }) async {
    final clean = name.trim();
    if (!loaded ||
        loadError != null ||
        _resetting ||
        _editingProfile ||
        campusSession.memberId != meId ||
        clean.isEmpty ||
        clean.runes.length > 24 ||
        bio.runes.length > 160)
      return false;
    final old = me;
    final avatar = replaceImages ? avatarPath : old.avatarPath;
    final banner = replaceImages ? bannerPath : old.bannerPath;
    bool allowed(String? path, String? previous) =>
        path == null ||
        (_validProfilePhoto(path) &&
            (path == previous || _draftPhotos.contains(path)));
    if (!allowed(avatar, old.avatarPath) || !allowed(banner, old.bannerPath))
      return false;
    _editingProfile = true;
    try {
      _applyProfile(clean, bio.trim(), avatarPath: avatar, bannerPath: banner);
      final attempt = save();
      if (await attempt) {
        if (avatar != null) _draftPhotos.remove(avatar);
        if (banner != null) _draftPhotos.remove(banner);
        for (final path in {old.avatarPath, old.bannerPath}) {
          if (path != null && path != avatar && path != banner) {
            await discardPhoto(path);
          }
        }
        return true;
      }
      users[meId] = old;
      if (!identical(lastSave, attempt)) await save();
      notifyListeners();
      return false;
    } finally {
      _editingProfile = false;
    }
  }

  /// Returns new liked state.
  bool toggleLike(Post p) {
    if (p.groupId != null && !identical(postById(p.id), p)) return p.liked;
    p.liked = !p.liked;
    p.likes += p.liked ? 1 : -1;
    _saveEngagement();
    return p.liked;
  }

  bool toggleReplyLike(Reply r) {
    final parent = _indexes.postsForId(_posts, r.postId);
    if (parent.isEmpty ||
        parent.any((p) => p.groupId != null && !canReadGroupId(p.groupId!))) {
      return r.liked;
    }
    r.liked = !r.liked;
    r.likes += r.liked ? 1 : -1;
    _saveEngagement();
    return r.liked;
  }

  /// Returns new reposted state ('你已转发' / '已取消转发').
  bool toggleRepost(Post p) {
    if (!allowsCampusAction(CampusAction.publishPost) ||
        !posts.contains(p) ||
        !canReadCampusPost(p) ||
        (!inSchool(p) && p.groupId == null))
      return p.reposted;
    p.reposted = !p.reposted;
    p.reposts += p.reposted ? 1 : -1;
    _saveEngagement();
    return p.reposted;
  }

  /// Returns new bookmarked state ('已收藏' / '已移出收藏').
  bool toggleBookmark(Post p) {
    if (p.groupId != null && !identical(postById(p.id), p)) return p.bookmarked;
    p.bookmarked = !p.bookmarked;
    _saveEngagement();
    return p.bookmarked;
  }

  bool _isFollowable(String userId) =>
      userId != meId &&
      userId != campusSession.memberId &&
      users[userId] != null &&
      !users[userId]!.isMe;

  /// Returns the actual local relationship. Assignment is idempotent so
  /// an unfollow confirmation cannot accidentally re-follow a user whose
  /// state changed while that dialog was displayed.
  bool setFollowing(String userId, bool desired) {
    final current = following.contains(userId);
    if (!_isFollowable(userId) ||
        !loaded ||
        loadError != null ||
        _resetting ||
        (desired && !allowsCampusAction(CampusAction.follow)) ||
        current == desired) {
      return current;
    }
    desired ? following.add(userId) : following.remove(userId);
    // The existing ordered, coalesced snapshot retains the latest intent
    // and reports genuine write failure with the global retry action.
    _saveEngagement();
    return desired;
  }

  bool toggleFollow(String userId) =>
      setFollowing(userId, !following.contains(userId));

  /// Own posts are removed; seed posts are hidden (persisted).
  Future<bool> deletePost(Post p) async {
    if (p.groupId != null &&
        (!canReadGroupId(p.groupId!) ||
            !p.mine ||
            p.authorId != campusSession.memberId))
      return false;
    final index = posts.indexOf(p);
    if (index < 0) return false;
    final removedReplies = replies.where((r) => r.postId == p.id).toList();
    if (p.mine) _pendingPhotoDeletes.addAll(_mediaPaths(p));
    posts.removeAt(index);
    replies.removeWhere((r) => r.postId == p.id);
    if (!p.mine) hidden.add(p.id);
    final attempt = save();
    if (await attempt) return true;
    _pendingPhotoDeletes.removeAll(_mediaPaths(p));
    posts.insert(index.clamp(0, posts.length), p);
    replies.addAll(removedReplies);
    hidden.remove(p.id);
    if (!identical(lastSave, attempt)) await save();
    notifyListeners();
    return false;
  }

  Future<bool> deleteReply(Reply r) async {
    final parent = _indexes.postsForId(_posts, r.postId);
    if (parent.any(
      (p) =>
          p.groupId != null &&
          (!canReadGroupId(p.groupId!) ||
              !r.mine ||
              r.authorId != campusSession.memberId),
    )) {
      return false;
    }
    final index = replies.indexOf(r);
    if (index < 0) return false;
    replies.removeAt(index);
    final p = postById(r.postId);
    if (p != null) {
      p.publication.changed();
      p.replyCount = replies.where((r) => r.postId == p.id).length;
    }
    if (!r.mine) hidden.add(r.id);
    final attempt = save();
    if (await attempt) return true;
    replies.insert(index.clamp(0, replies.length), r);
    hidden.remove(r.id);
    if (p != null) p.replyCount = replies.where((r) => r.postId == p.id).length;
    if (!identical(lastSave, attempt)) await save();
    notifyListeners();
    return false;
  }

  /// Simulated view increment when a post is opened.
  void markViewed(Post p) {
    if (p.groupId != null && !identical(postById(p.id), p)) return;
    p.views++;
    _viewOnlyRevision = _changeRevision + 1;
    notifyListeners();
  }

  // ---------------------------------------------------------- groups
  Group? _storedGroup(String id) {
    for (final g in groups) {
      if (g.id == id) return g;
    }
    return null;
  }

  bool ownsCommunity(Group g) =>
      _verifiedLocal() &&
      !g.isDemo &&
      g.ownerId == campusSession.memberId &&
      identical(_storedGroup(g.id), g);

  /// A group's identifier is never membership proof. The current local
  /// session and an actual, committed membership are required. An unknown
  /// group, catalogue record, pending grant or unauthenticated session fails
  /// closed. Server integration must also enforce membership remotely.
  bool canReadGroupId(String id) {
    if (!_verifiedLocal() || _pendingCommunityGrants.contains(id)) return false;
    final g = _storedGroup(id);
    return g != null && g._members.contains(campusSession.memberId);
  }

  List<Group> get joinedCommunities => [
    for (final g in groups)
      if (canReadGroupId(g.id)) g,
  ];

  /// Only directory metadata for listed local examples/communities is
  /// discoverable. Their member lists and posts are still behind membership.
  List<Group> get discoverableCommunities => [
    for (final g in groups)
      if ((g.listed && !_pendingCommunityListings.contains(g.id)) ||
          canReadGroupId(g.id))
        g,
    for (final g in _communityCatalogue)
      if (_storedGroup(g.id) == null) g,
  ];

  Group? communityById(String id) {
    for (final g in discoverableCommunities) {
      if (g.id == id) return g;
    }
    return null;
  }

  String? validateGroupName(String name, {Group? editing}) {
    final n = name.trim();
    if (n.isEmpty) return '请输入群组名称';
    if (n.runes.length > 16) return '群名最多 16 个字';
    if (discoverableCommunities.any(
      (g) => g.name == n && !identical(g, editing),
    )) {
      return '这个名称已被使用';
    }
    return null;
  }

  bool get _canMutateCommunity =>
      loaded &&
      loadError == null &&
      !_resetting &&
      !_communityMutation &&
      _verifiedLocal();

  Group _newCommunity(String name, String intro, bool listed) => Group(
    id: _newId('g'),
    name: name.trim(),
    intro: intro.trim(),
    ownerId: campusSession.memberId,
    listed: listed,
  );

  /// Compatibility for existing local fixture callers. Production editor
  /// uses [createCommunity] and awaits durability. A caller cannot populate
  /// a group with other users by supplying a list of identifiers.
  Group createGroup(
    String name, {
    String intro = '',
    List<String>? members,
    bool listed = false,
  }) {
    if (_communityMutation ||
        !_verifiedLocal() ||
        !allowsCampusAction(CampusAction.createCommunity) ||
        validateGroupName(name) != null ||
        (members?.any((m) => m != campusSession.memberId) ?? false)) {
      throw StateError('无法创建本机社群');
    }
    final g = _newCommunity(name, intro, listed);
    groups.add(g);
    save();
    return g;
  }

  /// The group record and member grant become usable only after the actual
  /// device persistence succeeds. A later server restriction still wins;
  /// rollback never fabricates a successful remote creation.
  Future<Group?> createCommunity(
    String name, {
    String intro = '',
    bool listed = false,
  }) async {
    if (!_canMutateCommunity ||
        !allowsCampusAction(CampusAction.createCommunity) ||
        validateGroupName(name) != null)
      return null;
    _communityMutation = true;
    final g = _newCommunity(name, intro, listed);
    _pendingCommunityGrants.add(g.id);
    _pendingCommunityListings.add(g.id);
    groups.add(g);
    try {
      final attempt = save();
      final saved = await attempt;
      if (saved &&
          !_resetting &&
          allowsCampusAction(CampusAction.createCommunity) &&
          identical(_storedGroup(g.id), g)) {
        return g;
      }
      groups.remove(g);
      if (saved || !identical(lastSave, attempt)) await save();
      return null;
    } finally {
      _pendingCommunityGrants.remove(g.id);
      _pendingCommunityListings.remove(g.id);
      _communityMutation = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Join only a real listed local directory entry (or one of the clearly
  /// marked on-device examples). No existing account gets added on behalf of
  /// another member. Private/unknown groups are not joinable here.
  Future<bool> joinCommunity(String id) async {
    if (!_canMutateCommunity || !allowsCampusAction(CampusAction.joinCommunity))
      return false;
    if (canReadGroupId(id)) return true;
    final entry = communityById(id);
    if (entry == null || !entry.listed) return false;
    _communityMutation = true;
    final existing = _storedGroup(id);
    final g =
        existing ??
        Group(
          id: entry.id,
          name: entry.name,
          intro: entry.intro,
          ownerId: entry.ownerId,
          listed: true,
          isDemo: entry.isDemo,
          at: entry.at,
        );
    if (existing == null) groups.add(g);
    _pendingCommunityGrants.add(id);
    if (!g._members.contains(campusSession.memberId)) {
      g._members.add(campusSession.memberId);
    }
    try {
      final attempt = save();
      final saved = await attempt;
      if (saved &&
          !_resetting &&
          g.listed &&
          allowsCampusAction(CampusAction.joinCommunity) &&
          identical(_storedGroup(id), g)) {
        return true;
      }
      g._members.remove(campusSession.memberId);
      if (existing == null) groups.remove(g);
      if (saved || !identical(lastSave, attempt)) await save();
      return false;
    } finally {
      _pendingCommunityGrants.remove(id);
      _communityMutation = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Leaving is allowed even when joining is restricted. It withdraws only
  /// this session's local membership; a creator must instead manage/delete
  /// their own group (that model has no pretend ownership transfer service).
  Future<bool> leaveCommunity(String id) async {
    if (!_canMutateCommunity || !canReadGroupId(id)) return false;
    final g = _storedGroup(id)!;
    if (ownsCommunity(g)) return false;
    _communityMutation = true;
    final position = g._members.indexOf(campusSession.memberId);
    g._members.removeAt(position);
    try {
      final attempt = save();
      if (await attempt) return true;
      g._members.insert(
        position.clamp(0, g._members.length),
        campusSession.memberId,
      );
      if (!identical(lastSave, attempt)) await save();
      return false;
    } finally {
      _communityMutation = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Compatibility for fixture callers. The live editor uses async
  /// [updateCommunity] and cannot replace the roster with arbitrary users.
  void updateGroup(
    Group g, {
    String? name,
    String? intro,
    List<String>? members,
    bool? listed,
  }) {
    if (_communityMutation ||
        !ownsCommunity(g) ||
        (name != null && validateGroupName(name, editing: g) != null) ||
        members?.any((m) => m != campusSession.memberId) == true) {
      throw StateError('无法管理本机社群');
    }
    if (name != null) g.name = name.trim();
    if (intro != null) g.intro = intro.trim();
    if (listed != null) g.listed = listed;
    save();
  }

  Future<bool> updateCommunity(
    String id, {
    required String name,
    required String intro,
    required bool listed,
  }) async {
    final g = _storedGroup(id);
    if (!_canMutateCommunity ||
        g == null ||
        !ownsCommunity(g) ||
        validateGroupName(name, editing: g) != null)
      return false;
    _communityMutation = true;
    final oldName = g.name, oldIntro = g.intro, oldListed = g.listed;
    if (!oldListed && listed) _pendingCommunityListings.add(id);
    g.name = name.trim();
    g.intro = intro.trim();
    g.listed = listed;
    try {
      final attempt = save();
      if (await attempt) return true;
      g.name = oldName;
      g.intro = oldIntro;
      g.listed = oldListed;
      if (!identical(lastSave, attempt)) await save();
      return false;
    } finally {
      _pendingCommunityListings.remove(id);
      _communityMutation = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<bool> deleteGroup(Group g) async {
    final groupIndex = groups.indexOf(g);
    if (!_canMutateCommunity || groupIndex < 0 || !ownsCommunity(g))
      return false;
    _communityMutation = true;
    try {
      final removed = posts.where((p) => p.groupId == g.id).toList();
      final ids = removed.map((p) => p.id).toSet();
      final removedReplies = replies
          .where((r) => ids.contains(r.postId))
          .toList();
      for (final p in removed) {
        if (p.mine) _pendingPhotoDeletes.addAll(_mediaPaths(p));
      }
      groups.removeAt(groupIndex);
      posts.removeWhere((p) => ids.contains(p.id));
      replies.removeWhere((r) => ids.contains(r.postId));
      final attempt = save();
      if (await attempt) return true;
      groups.insert(groupIndex.clamp(0, groups.length), g);
      posts.addAll(removed);
      replies.addAll(removedReplies);
      for (final p in removed) {
        _pendingPhotoDeletes.removeAll(_mediaPaths(p));
      }
      if (!identical(lastSave, attempt)) await save();
      return false;
    } finally {
      _communityMutation = false;
      if (!_disposed) notifyListeners();
    }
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

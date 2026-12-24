// RDFZ Forum 0.3.0 — part "groups-bookmarks".
//
// Bookmarks page (X 书签 style, title from original: '我的收藏') and local
// study groups in X "Communities" style (创建群组 / group cards / editor /
// member list / group feed).
//
// Exact strings from the original APK (analysis/ui_strings_cn.txt):
//   '我的收藏', '轻触帖子下方的书签，就能收藏到这里。', '本机群组', '创建群组',
//   '管理群组', '管理', '群组名称', '群组简介（选填）', '例如：天文观测小组',
//   '请输入群组名称', '群名最多 16 个字', '这个名称已被使用', '创建', '保存',
//   '删除', '取消', '确认删除？', '删除后无法恢复。', '群主', ' 位成员',
//   '群组成员 · ', '本机体验版使用示例成员，不会发送邀请。', '帖子', '发帖',
//   '还没有帖子，点右下角的加号写第一条吧。', '关闭'.
//
// Decoupled from the shared data part through [GroupsBookmarksStore]
// (adapter); posts are opaque and rendered by the caller's [PostBuilder]
// (use the post-tile part). A self-contained [DemoGroupsBookmarksStore] is
// included for goldens / standalone runs.
//
// Colors: local [_GB] constants mirror the X dark palette; swap to
// `XColors` from package:tweaxy/theme/x_theme.dart at integration (see
// README mapping table).

import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

// ─────────────────────────────────────────────────────────────── palette ──

class _GB {
  static const bg = Color(0xFF000000);
  static const text = Color(0xFFE7E9EA);
  static const muted = Color(0xFF71767B);
  static const line = Color(0xFF2F3336);
  static const blue = Color(0xFF1D9BF0);
  static const red = Color(0xFFF4212E);
  static const white = Color(0xFFFFFFFF);

  /// Full-colour banner/avatar accents (Ramirez: "主题是黑白，但是要有其他颜色").
  static const accents = <Color>[
    Color(0xFF1D9BF0), // blue
    Color(0xFF00BA7C), // green
    Color(0xFFF91880), // pink
    Color(0xFF7856FF), // purple
    Color(0xFFFF7A00), // orange
    Color(0xFFFFD400), // yellow
  ];

  static Color accentFor(String key) {
    var h = 0;
    for (final c in key.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return accents[h % accents.length];
  }
}

// ──────────────────────────────────────────────────────────── data layer ──

/// Plain group record used by this part.
class GroupData {
  GroupData({
    required this.id,
    required this.name,
    this.intro = '',
    required this.members,
    required this.owner,
  });

  final String id;
  String name;
  String intro;
  final List<String> members;
  final String owner;
}

/// Validation shared by editor and stores — identical logic to the original
/// `Forum.invalidName` (trim → empty / >16 chars / duplicate).
String? validateGroupName(
  String name,
  Iterable<GroupData> existing, {
  String? editingId,
}) {
  final n = name.trim();
  if (n.isEmpty) return '请输入群组名称';
  if (n.characters.length > 16) return '群名最多 16 个字';
  if (existing.any((g) => g.name == n && g.id != editingId)) {
    return '这个名称已被使用';
  }
  return null;
}

/// Adapter the integrator implements on top of `ForumStore`.
abstract class GroupsBookmarksStore implements Listenable {
  /// Current user's display name (original: '附中同学').
  String get me;

  /// Current user's handle (original: '@rdfzer').
  String get handle;

  List<GroupData> get groups;

  /// Saved (bookmarked) posts, newest first. Opaque to this part.
  List<Object> get savedPosts;

  /// Posts published into a group. Opaque to this part.
  List<Object> postsInGroup(String groupId);

  /// Return null when acceptable, else one of the exact error strings.
  String? validateGroupName(String name, {String? editingId});

  GroupData createGroup(String name, String intro);
  void updateGroup(String id, String name, String intro);
  void deleteGroup(String id);
}

/// In-memory store (sample members exactly as the original seed).
class DemoGroupsBookmarksStore extends ChangeNotifier
    implements GroupsBookmarksStore {
  DemoGroupsBookmarksStore({List<Object>? saved, bool seedGroup = false}) {
    if (saved != null) _saved.addAll(saved);
    if (seedGroup) createGroup('天文观测小组', '晚自习前一起看月亮和星星。');
  }

  static const List<String> sampleMembers = [
    '课间电台',
    '光影社',
    '晚风与星轨',
    '翻页的人',
    '球场边见',
  ];

  final List<GroupData> _groups = [];
  final List<Object> _saved = [];
  final Map<String, List<Object>> _groupPosts = {};

  @override
  String get me => '附中同学';
  @override
  String get handle => '@rdfzer';
  @override
  List<GroupData> get groups => List.unmodifiable(_groups);
  @override
  List<Object> get savedPosts => List.unmodifiable(_saved);
  @override
  List<Object> postsInGroup(String groupId) =>
      List.unmodifiable(_groupPosts[groupId] ?? const []);

  @override
  String? validateGroupName(String name, {String? editingId}) =>
      _validate(name, _groups, editingId: editingId);

  @override
  GroupData createGroup(String name, String intro) {
    final g = GroupData(
      id: 'g${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      intro: intro.trim(),
      members: [me, ...sampleMembers],
      owner: me,
    );
    _groups.add(g);
    notifyListeners();
    return g;
  }

  @override
  void updateGroup(String id, String name, String intro) {
    final g = _groups.firstWhere((g) => g.id == id);
    g
      ..name = name.trim()
      ..intro = intro.trim();
    notifyListeners();
  }

  @override
  void deleteGroup(String id) {
    _groups.removeWhere((g) => g.id == id);
    _groupPosts.remove(id);
    notifyListeners();
  }

  void addSaved(Object post) {
    _saved.insert(0, post);
    notifyListeners();
  }

  void addGroupPost(String groupId, Object post) {
    (_groupPosts[groupId] ??= []).insert(0, post);
    notifyListeners();
  }
}

// top-level alias so the demo store can call the shared validator without
// shadowing by its own method name.
const _validate = validateGroupName;

// ──────────────────────────────────────────────────────────── callbacks ──

typedef PostBuilder = Widget Function(BuildContext context, Object post);

/// Avatar for a member name. Integrator should pass the post-tile part's
/// avatar (monochrome glyphs for the seed accounts); default is a coloured
/// initial circle.
typedef MemberAvatarBuilder =
    Widget Function(BuildContext context, String name, double size);

Widget defaultMemberAvatar(BuildContext context, String name, double size) {
  final c = _GB.accentFor(name);
  return Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.22),
      shape: BoxShape.circle,
    ),
    child: Text(
      name.isEmpty ? '?' : name.characters.first,
      style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
        color: c,
        fontSize: size * 0.44,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

// ───────────────────────────────────────────────────────────── shared UI ──

const _titleStyle = TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
  color: _GB.text,
  fontSize: 20,
  fontWeight: FontWeight.w800,
);
const _bodyStyle = TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _GB.text, fontSize: 15, height: 1.33);
const _mutedStyle = TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _GB.muted, fontSize: 15, height: 1.33);

const _hairline = Divider(height: 0.5, thickness: 0.5, color: _GB.line);

PreferredSizeWidget _xAppBar({
  required Widget title,
  List<Widget> actions = const [],
  bool bottomLine = true,
}) => AppBar(
  backgroundColor: _GB.bg,
  surfaceTintColor: Colors.transparent,
  foregroundColor: _GB.text,
  elevation: 0,
  scrolledUnderElevation: 0,
  titleSpacing: 0,
  title: title,
  actions: actions,
  bottom: bottomLine
      ? const PreferredSize(
          preferredSize: Size.fromHeight(0.5),
          child: _hairline,
        )
      : null,
);

/// X pill button. [filled] = white bg / black text (primary on dark);
/// otherwise outlined.
class _Pill extends StatelessWidget {
  const _Pill(
    this.label, {
    required this.onPressed,
    this.filled = true,
    this.small = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final h = small ? 32.0 : 36.0;
    final enabled = onPressed != null;
    return SizedBox(
      height: h,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          padding: EdgeInsets.symmetric(horizontal: small ? 14 : 16),
          backgroundColor: filled
              ? (enabled ? _GB.white : _GB.white.withValues(alpha: 0.5))
              : Colors.transparent,
          foregroundColor: filled ? Colors.black : _GB.text,
          shape: StadiumBorder(
            side: filled
                ? BorderSide.none
                : const BorderSide(color: Color(0xFF536471)),
          ),
          textStyle: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
            fontSize: small ? 14 : 15,
            fontWeight: FontWeight.w700,
          ),
          minimumSize: Size(0, h),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(label),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({this.title, required this.body});

  final String? title;
  final String body;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 40, 32, 40),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) ...[
          Text(
            title!,
            style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
              color: _GB.text,
              fontSize: 31,
              height: 1.15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
        ],
        Text(body, style: _mutedStyle),
      ],
    ),
  );
}

// ────────────────────────────────────────────────────────────── bookmarks ──

/// Body only (no Scaffold) — for the bottom-nav "收藏" tab inside the shell
/// whose header hides on scroll. Pass the shell's [controller] if needed.
class BookmarksView extends StatelessWidget {
  const BookmarksView({
    super.key,
    required this.store,
    required this.postBuilder,
    this.controller,
    this.padding = EdgeInsets.zero,
  });

  final GroupsBookmarksStore store;
  final PostBuilder postBuilder;
  final ScrollController? controller;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final saved = store.savedPosts;
      if (saved.isEmpty) {
        return ListView(
          controller: controller,
          padding: padding,
          children: const [
            // X: big bold title + grey line. Original only has the line;
            // title reuses original string '我的收藏'.
            _EmptyState(title: '我的收藏', body: '轻触帖子下方的书签，就能收藏到这里。'),
          ],
        );
      }
      return ListView.builder(
        controller: controller,
        padding: padding,
        itemCount: saved.length,
        itemBuilder: (c, i) => postBuilder(c, saved[i]),
      );
    },
  );
}

/// Full page: X bookmarks header = title + @handle under it.
class BookmarksPage extends StatelessWidget {
  const BookmarksPage({
    super.key,
    required this.store,
    required this.postBuilder,
  });

  final GroupsBookmarksStore store;
  final PostBuilder postBuilder;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _GB.bg,
    appBar: _xAppBar(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            '我的收藏',
            style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
              color: _GB.text,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            store.handle,
            style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _GB.muted, fontSize: 13),
          ),
        ],
      ),
    ),
    body: BookmarksView(store: store, postBuilder: postBuilder),
  );
}

// ──────────────────────────────────────────────────────── groups — list ──

/// Square-ish group mark (X communities use rounded-square images). Banner
/// colour = name hash, full colour.
class GroupMark extends StatelessWidget {
  const GroupMark({super.key, required this.group, this.size = 48});

  final GroupData group;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = _GB.accentFor(group.name);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c, Color.lerp(c, Colors.black, 0.45)!],
        ),
      ),
      child: Text(
        group.name.isEmpty ? '群' : group.name.characters.first,
        style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
          color: _GB.white,
          fontSize: size * 0.42,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Overlapping avatar stack (X communities member facepile).
class _FacePile extends StatelessWidget {
  const _FacePile({
    required this.names,
    required this.avatar,
    this.size = 20,
  });

  final List<String> names;
  final MemberAvatarBuilder avatar;
  final double size;
  static const int max = 4;

  @override
  Widget build(BuildContext context) {
    final shown = names.take(max).toList();
    final step = size * 0.7;
    return SizedBox(
      width: shown.isEmpty ? 0 : size + step * (shown.length - 1),
      height: size,
      child: Stack(
        children: [
          for (var i = shown.length - 1; i >= 0; i--)
            Positioned(
              left: step * i,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: _GB.bg, width: 1.5),
                ),
                child: ClipOval(child: avatar(context, shown[i], size - 3)),
              ),
            ),
        ],
      ),
    );
  }
}

class GroupCard extends StatelessWidget {
  const GroupCard({
    super.key,
    required this.group,
    required this.onTap,
    this.avatarBuilder = defaultMemberAvatar,
  });

  final GroupData group;
  final VoidCallback onTap;
  final MemberAvatarBuilder avatarBuilder;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GroupMark(group: group, size: 64),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                    color: _GB.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _FacePile(names: group.members, avatar: avatarBuilder),
                    const SizedBox(width: 6),
                    Text(
                      '${group.members.length} 位成员',
                      style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _GB.muted, fontSize: 13),
                    ),
                  ],
                ),
                if (group.intro.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    group.intro,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                      color: _GB.muted,
                      fontSize: 14,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// '本机群组' body (no Scaffold), for embedding in the shell.
class GroupsView extends StatelessWidget {
  const GroupsView({
    super.key,
    required this.store,
    required this.postBuilder,
    this.avatarBuilder = defaultMemberAvatar,
    this.onCompose,
    this.controller,
    this.padding = EdgeInsets.zero,
  });

  final GroupsBookmarksStore store;
  final PostBuilder postBuilder;
  final MemberAvatarBuilder avatarBuilder;

  /// Open the composer targeted at a group id (compose part).
  final void Function(BuildContext context, String groupId)? onCompose;
  final ScrollController? controller;
  final EdgeInsets padding;

  void _open(BuildContext context, GroupData g) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => GroupPage(
        store: store,
        groupId: g.id,
        postBuilder: postBuilder,
        avatarBuilder: avatarBuilder,
        onCompose: onCompose,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final groups = store.groups;
      return ListView(
        controller: controller,
        padding: padding,
        children: [
          // "创建群组" row — X communities "Create a Community" entry.
          InkWell(
            onTap: () async {
              final g = await Navigator.of(context).push<GroupData>(
                MaterialPageRoute(
                  fullscreenDialog: true,
                  builder: (_) => GroupEditor(store: store),
                ),
              );
              if (g != null && context.mounted) _open(context, g);
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(
                      color: _GB.blue,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.group_add_outlined,
                      color: _GB.white,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Text(
                    '创建群组',
                    style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                      color: _GB.text,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          _hairline,
          if (groups.isNotEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 2),
              child: Text('本机群组', style: _titleStyle),
            ),
          for (final g in groups)
            GroupCard(
              group: g,
              avatarBuilder: avatarBuilder,
              onTap: () => _open(context, g),
            ),
          if (groups.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                '本机体验版使用示例成员，不会发送邀请。',
                textAlign: TextAlign.center,
                style: _mutedStyle,
              ),
            ),
        ],
      );
    },
  );
}

class GroupsPage extends StatelessWidget {
  const GroupsPage({
    super.key,
    required this.store,
    required this.postBuilder,
    this.avatarBuilder = defaultMemberAvatar,
    this.onCompose,
  });

  final GroupsBookmarksStore store;
  final PostBuilder postBuilder;
  final MemberAvatarBuilder avatarBuilder;
  final void Function(BuildContext context, String groupId)? onCompose;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _GB.bg,
    appBar: _xAppBar(
      title: const Text(
        '本机群组',
        style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
          color: _GB.text,
          fontSize: 20,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
    body: GroupsView(
      store: store,
      postBuilder: postBuilder,
      avatarBuilder: avatarBuilder,
      onCompose: onCompose,
    ),
  );
}

// ────────────────────────────────────────────────────── groups — detail ──

/// X community page: colour banner, name, member facepile, intro, pill
/// action, tabs 帖子 / 群组成员, white FAB to post into the group.
class GroupPage extends StatefulWidget {
  const GroupPage({
    super.key,
    required this.store,
    required this.groupId,
    required this.postBuilder,
    this.avatarBuilder = defaultMemberAvatar,
    this.onCompose,
  });

  final GroupsBookmarksStore store;
  final String groupId;
  final PostBuilder postBuilder;
  final MemberAvatarBuilder avatarBuilder;
  final void Function(BuildContext context, String groupId)? onCompose;

  @override
  State<GroupPage> createState() => _GroupPageState();
}

class _GroupPageState extends State<GroupPage> {
  int _tab = 0; // 0 = 帖子, 1 = 群组成员

  GroupData? get _group {
    for (final g in widget.store.groups) {
      if (g.id == widget.groupId) return g;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final g = _group;
      if (g == null) {
        return const Scaffold(backgroundColor: _GB.bg);
      }
      final mine = g.owner == widget.store.me;
      final posts = widget.store.postsInGroup(g.id);
      final accent = _GB.accentFor(g.name);
      return Scaffold(
        backgroundColor: _GB.bg,
        body: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              expandedHeight: 132,
              backgroundColor: _GB.bg,
              surfaceTintColor: Colors.transparent,
              foregroundColor: _GB.white,
              leading: const _RoundBack(),
              title: Text(
                g.name,
                style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                  color: _GB.text,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              flexibleSpace: FlexibleSpaceBar(
                collapseMode: CollapseMode.pin,
                background: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [accent, Color.lerp(accent, Colors.black, 0.6)!],
                    ),
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      g.name,
                      style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                        color: _GB.text,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _FacePile(
                          names: g.members,
                          avatar: widget.avatarBuilder,
                          size: 24,
                        ),
                        const SizedBox(width: 8),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${g.members.length}',
                                style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                                  color: _GB.text,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const TextSpan(text: ' 位成员'),
                            ],
                          ),
                          style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                            color: _GB.muted,
                            fontSize: 14,
                          ),
                        ),
                        const Spacer(),
                        if (mine)
                          _Pill(
                            '管理',
                            filled: false,
                            small: true,
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                fullscreenDialog: true,
                                builder: (_) =>
                                    GroupEditor(store: widget.store, group: g),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (g.intro.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(g.intro, style: _bodyStyle),
                    ],
                    const SizedBox(height: 10),
                    const Text(
                      '本机体验版使用示例成员，不会发送邀请。',
                      style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _GB.muted, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _TabsDelegate(
                labels: ['帖子', '群组成员 · ${g.members.length}'],
                index: _tab,
                onTap: (i) => setState(() => _tab = i),
              ),
            ),
            if (_tab == 0) ...[
              if (posts.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(40),
                    child: Text(
                      '还没有帖子，点右下角的加号写第一条吧。',
                      textAlign: TextAlign.center,
                      style: _mutedStyle,
                    ),
                  ),
                )
              else
                SliverList.builder(
                  itemCount: posts.length,
                  itemBuilder: (c, i) => widget.postBuilder(c, posts[i]),
                ),
            ] else
              SliverList.builder(
                itemCount: g.members.length,
                itemBuilder: (c, i) => _MemberRow(
                  name: g.members[i],
                  owner: g.members[i] == g.owner,
                  avatar: widget.avatarBuilder,
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 96)),
          ],
        ),
        floatingActionButton: widget.onCompose == null
            ? null
            : FloatingActionButton(
                tooltip: '发帖',
                backgroundColor: _GB.blue,
                foregroundColor: _GB.white,
                shape: const CircleBorder(),
                onPressed: () => widget.onCompose!(context, g.id),
                child: const Icon(Icons.add, size: 28),
              ),
      );
    },
  );
}

class _RoundBack extends StatelessWidget {
  const _RoundBack();

  @override
  Widget build(BuildContext context) => Center(
    child: Material(
      color: Colors.black.withValues(alpha: 0.55),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => Navigator.of(context).maybePop(),
        child: const SizedBox(
          width: 34,
          height: 34,
          child: Icon(Icons.arrow_back, color: _GB.white, size: 20),
        ),
      ),
    ),
  );
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.name,
    required this.owner,
    required this.avatar,
  });

  final String name;
  final bool owner;
  final MemberAvatarBuilder avatar;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
    child: Row(
      children: [
        avatar(context, name, 40),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
              color: _GB.text,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (owner)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: _GB.blue.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              '群主',
              style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                color: _GB.blue,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    ),
  );
}

class _TabsDelegate extends SliverPersistentHeaderDelegate {
  _TabsDelegate({
    required this.labels,
    required this.index,
    required this.onTap,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onTap;

  static const double _h = 53;

  @override
  double get minExtent => _h;
  @override
  double get maxExtent => _h;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) => Container(
    color: _GB.bg,
    child: Column(
      children: [
        Expanded(
          child: Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                Expanded(
                  child: InkWell(
                    onTap: () => onTap(i),
                    child: Center(
                      child: IntrinsicWidth(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              labels[i],
                              textAlign: TextAlign.center,
                              style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                                fontSize: 15,
                                fontWeight: i == index
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: i == index ? _GB.text : _GB.muted,
                              ),
                            ),
                            const SizedBox(height: 13),
                            Container(
                              height: 4,
                              decoration: BoxDecoration(
                                color: i == index
                                    ? _GB.blue
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        _hairline,
      ],
    ),
  );

  @override
  bool shouldRebuild(_TabsDelegate old) =>
      old.index != index || old.labels.join() != labels.join();
}

// ─────────────────────────────────────────────────────────────── editor ──

/// Create (group == null) or manage a group. Pops the created/updated
/// [GroupData], or nothing after delete.
class GroupEditor extends StatefulWidget {
  const GroupEditor({super.key, required this.store, this.group});

  final GroupsBookmarksStore store;
  final GroupData? group;

  @override
  State<GroupEditor> createState() => _GroupEditorState();
}

class _GroupEditorState extends State<GroupEditor> {
  late final TextEditingController _name = TextEditingController(
    text: widget.group?.name,
  );
  late final TextEditingController _intro = TextEditingController(
    text: widget.group?.intro,
  );
  String? _error;

  bool get _editing => widget.group != null;

  @override
  void dispose() {
    _name.dispose();
    _intro.dispose();
    super.dispose();
  }

  void _submit() {
    final err = widget.store.validateGroupName(
      _name.text,
      editingId: widget.group?.id,
    );
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final g = widget.group;
    if (g == null) {
      Navigator.of(
        context,
      ).pop(widget.store.createGroup(_name.text, _intro.text));
    } else {
      widget.store.updateGroup(g.id, _name.text, _intro.text);
      Navigator.of(context).pop(g);
    }
  }

  Future<void> _delete() async {
    final ok = await confirmDeleteDialog(context);
    if (!ok || !mounted) return;
    widget.store.deleteGroup(widget.group!.id);
    Navigator.of(context).pop();
  }

  InputDecoration _deco(String label, {String? hint, String? error}) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        errorText: error,
        labelStyle: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _GB.muted),
        floatingLabelStyle: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
          color: error == null ? _GB.blue : _GB.red,
        ),
        hintStyle: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _GB.muted),
        counterStyle: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _GB.muted),
        errorStyle: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _GB.red),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: Color(0xFF333639)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: _GB.blue, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: _GB.red),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: _GB.red, width: 2),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final preview = GroupData(
      id: widget.group?.id ?? '_',
      name: _name.text.trim().isEmpty ? '群' : _name.text.trim(),
      members: const [],
      owner: widget.store.me,
    );
    return Scaffold(
      backgroundColor: _GB.bg,
      appBar: _xAppBar(
        bottomLine: false,
        title: Text(
          _editing ? '管理群组' : '创建群组',
          style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
            color: _GB.text,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: _name,
                builder: (_, v, __) => _Pill(
                  _editing ? '保存' : '创建',
                  small: true,
                  onPressed: v.text.trim().isEmpty ? null : _submit,
                ),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Center(child: GroupMark(group: preview, size: 80)),
          const SizedBox(height: 20),
          TextField(
            controller: _name,
            autofocus: !_editing,
            maxLength: 16,
            cursorColor: _GB.blue,
            style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _GB.text, fontSize: 17),
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _submit(),
            decoration: _deco('群组名称', hint: '例如：天文观测小组', error: _error),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _intro,
            minLines: 2,
            maxLines: 4,
            cursorColor: _GB.blue,
            style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _GB.text, fontSize: 17),
            decoration: _deco('群组简介（选填）'),
          ),
          const SizedBox(height: 16),
          const Text(
            '本机体验版使用示例成员，不会发送邀请。',
            style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _GB.muted, fontSize: 13),
          ),
          if (_editing) ...[
            const SizedBox(height: 32),
            _hairline,
            InkWell(
              onTap: _delete,
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Row(
                  children: [
                    Icon(Icons.delete_outline, color: _GB.red),
                    SizedBox(width: 12),
                    Text(
                      '删除',
                      style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                        color: _GB.red,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            _hairline,
          ],
        ],
      ),
    );
  }
}

/// X-style confirm dialog: '确认删除？' / '删除后无法恢复。' / 删除 (red pill) /
/// 取消 (outlined pill).
Future<bool> confirmDeleteDialog(BuildContext context) async {
  final r = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x665B7083),
    builder: (c) => Dialog(
      backgroundColor: _GB.bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('确认删除？', style: _titleStyle),
            const SizedBox(height: 8),
            const Text('删除后无法恢复。', style: _mutedStyle),
            const SizedBox(height: 24),
            SizedBox(
              height: 44,
              child: TextButton(
                onPressed: () => Navigator.of(c).pop(true),
                style: TextButton.styleFrom(
                  backgroundColor: _GB.red,
                  foregroundColor: _GB.white,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('删除'),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 44,
              child: TextButton(
                onPressed: () => Navigator.of(c).pop(false),
                style: TextButton.styleFrom(
                  foregroundColor: _GB.text,
                  shape: const StadiumBorder(
                    side: BorderSide(color: Color(0xFF536471)),
                  ),
                  textStyle: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('取消'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  return r ?? false;
}

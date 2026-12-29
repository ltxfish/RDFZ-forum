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
import 'package:tweaxy/widgets/visual/discovery.dart';
import 'package:tweaxy/widgets/visual/forum_color.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/widgets/visual/campus_restriction_notice.dart';
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/theme/x_theme.dart'
    show CampusPalette, XText, kXFont, kXFontFallback;

// ─────────────────────────────────────────────────────────────── palette ──

// ──────────────────────────────────────────────────────────── data layer ──

/// Plain group record used by this part.
class GroupData {
  GroupData({
    required this.id,
    required this.name,
    this.intro = '',
    required this.members,
    required this.owner,
    this.memberIds = const [],
    this.ownerId = '',
    this.joined = true,
    this.isOwner = false,
    this.listed = false,
    this.isDemo = false,
  });

  final String id;
  String name;
  String intro;
  final List<String> members;
  final List<String> memberIds;
  final String owner, ownerId;
  final bool joined, isOwner, listed, isDemo;

  String memberKey(int index) =>
      index < memberIds.length ? memberIds[index] : members[index];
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
  String get me;
  String get handle;

  /// Joined on this device; discovery only exposes listed metadata.
  List<GroupData> get groups;
  List<GroupData> get discoverable;
  GroupData? groupFor(String id);
  CampusRestriction? get campusRestriction;
  bool allowsAction(CampusAction action);

  List<Object> get savedPosts;
  List<Object> postsInGroup(String groupId);
  String? validateGroupName(String name, {String? editingId});
  Future<GroupData?> createCommunity(String name, String intro, bool listed);
  Future<bool> updateCommunity(
    String id,
    String name,
    String intro,
    bool listed,
  );
  Future<bool> joinCommunity(String id);
  Future<bool> leaveCommunity(String id);
  Future<bool> deleteGroup(String id);
}

/// In-memory store (sample members exactly as the original seed).
class DemoGroupsBookmarksStore extends ChangeNotifier
    implements GroupsBookmarksStore {
  DemoGroupsBookmarksStore({List<Object>? saved, bool seedGroup = false}) {
    if (saved != null) _saved.addAll(saved);
    if (seedGroup) createCommunity('天文观测小组', '晚自习前一起看月亮和星星。', true);
  }

  final List<GroupData> _groups = [];
  final List<Object> _saved = [];
  final Map<String, List<Object>> _groupPosts = {};
  final GroupData _example = GroupData(
    id: 'local-demo-group',
    name: '校园摄影',
    intro: '本机示例社群',
    members: const [],
    owner: '',
    listed: true,
    isDemo: true,
    joined: false,
  );
  @override
  String get me => '附中同学';
  @override
  String get handle => '@rdfzer';
  @override
  CampusRestriction? get campusRestriction => null;
  @override
  bool allowsAction(CampusAction action) => true;
  @override
  List<GroupData> get groups =>
      _groups.where((g) => g.joined).toList(growable: false);
  @override
  List<GroupData> get discoverable => [
    ..._groups.where((g) => g.joined || g.listed),
    if (!_groups.any((g) => g.id == _example.id)) _example,
  ];
  @override
  GroupData? groupFor(String id) {
    for (final g in discoverable) {
      if (g.id == id) return g;
    }
    return null;
  }

  @override
  List<Object> get savedPosts => List.unmodifiable(_saved);
  @override
  List<Object> postsInGroup(String groupId) => groupFor(groupId)?.joined == true
      ? List.unmodifiable(_groupPosts[groupId] ?? const [])
      : const [];
  @override
  String? validateGroupName(String name, {String? editingId}) =>
      _validate(name, discoverable, editingId: editingId);

  @override
  Future<GroupData?> createCommunity(
    String name,
    String intro,
    bool listed,
  ) async {
    if (validateGroupName(name) != null) return null;
    final g = GroupData(
      id: 'g${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      intro: intro.trim(),
      members: [me],
      memberIds: const ['rdfzer'],
      owner: me,
      ownerId: 'rdfzer',
      isOwner: true,
      listed: listed,
    );
    _groups.add(g);
    notifyListeners();
    return g;
  }

  @override
  Future<bool> updateCommunity(
    String id,
    String name,
    String intro,
    bool listed,
  ) async {
    final g = groupFor(id);
    if (g == null ||
        !g.isOwner ||
        validateGroupName(name, editingId: id) != null) {
      return false;
    }
    final i = _groups.indexOf(g);
    _groups[i] = GroupData(
      id: id,
      name: name.trim(),
      intro: intro.trim(),
      members: g.members,
      memberIds: g.memberIds,
      owner: g.owner,
      ownerId: g.ownerId,
      isOwner: true,
      listed: listed,
    );
    notifyListeners();
    return true;
  }

  @override
  Future<bool> joinCommunity(String id) async {
    final g = groupFor(id);
    if (g == null || !g.listed) return false;
    if (g.joined) return true;
    _groups.removeWhere((x) => x.id == id);
    _groups.add(
      GroupData(
        id: id,
        name: g.name,
        intro: g.intro,
        members: [me],
        memberIds: const ['rdfzer'],
        owner: '',
        joined: true,
        listed: g.listed,
        isDemo: g.isDemo,
      ),
    );
    notifyListeners();
    return true;
  }

  @override
  Future<bool> leaveCommunity(String id) async {
    final g = groupFor(id);
    if (g == null || !g.joined || g.isOwner) return false;
    _groups.removeWhere((x) => x.id == id);
    _groups.add(
      GroupData(
        id: id,
        name: g.name,
        intro: g.intro,
        members: const [],
        owner: '',
        joined: false,
        listed: g.listed,
        isDemo: g.isDemo,
      ),
    );
    notifyListeners();
    return true;
  }

  @override
  Future<bool> deleteGroup(String id) async {
    if (groupFor(id)?.isOwner != true) return false;
    _groups.removeWhere((g) => g.id == id);
    _groupPosts.remove(id);
    notifyListeners();
    return true;
  }

  void addSaved(Object post) {
    _saved.insert(0, post);
    notifyListeners();
  }

  void addGroupPost(String groupId, Object post) {
    if (groupFor(groupId)?.joined != true) return;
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
  final p = CampusPalette.of(context);
  return Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: p.field, shape: BoxShape.circle),
    child: Text(
      name.isEmpty ? '?' : name.characters.first,
      style: TextStyle(
        fontFamily: kXFont,
        fontFamilyFallback: kXFontFallback,
        color: p.primaryText,
        fontSize: size * 0.44,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

// ───────────────────────────────────────────────────────────── shared UI ──

TextStyle _titleStyle(BuildContext context) => TextStyle(
  fontFamily: kXFont,
  fontFamilyFallback: kXFontFallback,
  color: CampusPalette.of(context).primaryText,
  fontSize: 20,
  fontWeight: FontWeight.w800,
);
TextStyle _bodyStyle(BuildContext context) => TextStyle(
  fontFamily: kXFont,
  fontFamilyFallback: kXFontFallback,
  color: CampusPalette.of(context).primaryText,
  fontSize: 15,
  height: 1.33,
);
TextStyle _mutedStyle(BuildContext context) => TextStyle(
  fontFamily: kXFont,
  fontFamilyFallback: kXFontFallback,
  color: CampusPalette.of(context).secondaryText,
  fontSize: 15,
  height: 1.33,
);

Divider _hairline(BuildContext context) => Divider(
  height: 0.5,
  thickness: 0.5,
  color: CampusPalette.of(context).divider,
);

PreferredSizeWidget _xAppBar(
  BuildContext context, {
  required Widget title,
  List<Widget> actions = const [],
  bool bottomLine = true,
}) => AppBar(
  backgroundColor: CampusPalette.of(context).background,
  surfaceTintColor: Colors.transparent,
  foregroundColor: CampusPalette.of(context).primaryText,
  elevation: 0,
  scrolledUnderElevation: 0,
  titleSpacing: 0,
  toolbarHeight: (MediaQuery.textScalerOf(context).scale(18) * 1.35 + 4).clamp(
    48.0,
    double.infinity,
  ),
  title: title,
  actions: actions,
  bottom: bottomLine
      ? PreferredSize(
          preferredSize: const Size.fromHeight(0.5),
          child: _hairline(context),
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
    this.busy = false,
    this.showOutline = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final bool small, busy, showOutline;

  @override
  Widget build(BuildContext context) {
    const h = 48.0;
    final enabled = onPressed != null;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: h, minWidth: h),
      child: ShellContact(
        enabled: enabled,
        radius: 24,
        tint: Colors.transparent,
        scale: .975,
        child: TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            padding: EdgeInsets.symmetric(
              horizontal: small ? 12 : 16,
              vertical: 4,
            ),
            backgroundColor: filled
                ? (enabled
                      ? CampusPalette.of(context).accentFill
                      : CampusPalette.of(
                          context,
                        ).accentFill.withValues(alpha: 0.5))
                : Colors.transparent,
            foregroundColor: filled
                ? CampusPalette.of(context).onAccent
                : CampusPalette.of(context).primaryText,
            disabledForegroundColor: busy
                ? (filled
                      ? CampusPalette.of(context).onAccent
                      : CampusPalette.of(context).primaryText)
                : null,
            disabledBackgroundColor: busy && filled
                ? CampusPalette.of(context).accentFill
                : null,
            shape: StadiumBorder(
              side: filled || !showOutline
                  ? BorderSide.none
                  : BorderSide(color: CampusPalette.of(context).strongBorder),
            ),
            textStyle: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              fontSize: small ? 14 : 15,
              fontWeight: FontWeight.w600,
            ),
            minimumSize: Size(0, h),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          child: busy
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _CommunityWorkingGlyph(
                      color: filled
                          ? CampusPalette.of(context).onAccent
                          : CampusPalette.of(context).primaryText,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: ShellStateLabel(
                        value: label,
                        style: const TextStyle(),
                      ),
                    ),
                  ],
                )
              : ShellStateLabel(value: label, style: const TextStyle()),
        ),
      ),
    );
  }
}

/// A single local real-pending affordance. Reduced motion has a static hour
/// glass; ordinary motion only ticks during the actual durable operation.
class _CommunityWorkingGlyph extends StatelessWidget {
  const _CommunityWorkingGlyph({required this.color});
  final Color color;
  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.square(
        key: const Key('community-working-glyph'),
        dimension: 16,
        child: MediaQuery.disableAnimationsOf(context)
            ? Icon(Icons.hourglass_top_rounded, size: 16, color: color)
            : CircularProgressIndicator(strokeWidth: 2, color: color),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({this.title, required this.body});

  final String? title;
  final String body;

  @override
  Widget build(BuildContext context) => ShellContentReveal(
    key: ValueKey(body),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(32, 40, 32, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(
              title!,
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: CampusPalette.of(context).primaryText,
                fontSize: 31,
                height: 1.15,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
          ],
          Text(body, style: _mutedStyle(context)),
        ],
      ),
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
    this.listenToStore = true,
    this.matches,
  });

  final GroupsBookmarksStore store;
  final PostBuilder postBuilder;
  final ScrollController? controller;
  final EdgeInsets padding;
  final bool listenToStore;
  final bool Function(Object)? matches;

  @override
  Widget build(BuildContext context) => listenToStore
      ? ListenableBuilder(
          listenable: store,
          builder: (context, _) => _list(context),
        )
      : _list(context);

  Widget _list(BuildContext context) {
    final all = store.savedPosts;
    final saved = matches == null
        ? all
        : all.where(matches!).toList(growable: false);
    if (saved.isEmpty && all.isNotEmpty) {
      return ListView(
        controller: controller,
        padding: padding,
        children: const [_EmptyState(title: '没有匹配的收藏', body: '换个关键词试试。')],
      );
    }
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
  }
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
    backgroundColor: CampusPalette.of(context).canvas,
    appBar: _xAppBar(
      context,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '我的收藏',
            style: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: CampusPalette.of(context).primaryText,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            store.handle,
            style: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: CampusPalette.of(context).secondaryText,
              fontSize: 13,
            ),
          ),
        ],
      ),
    ),
    body: BookmarksView(store: store, postBuilder: postBuilder),
  );
}

// ──────────────────────────────────────────────────────── groups — list ──

/// Keep local identities stable through renames and theme changes.
class GroupMark extends StatelessWidget {
  const GroupMark({super.key, required this.group, this.size = 48});

  final GroupData group;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tone = ForumTone.author(group.id);
    final icon = communityGlyph(group.id);
    if (icon != null) return FunctionMark(icon, tone, size: size);
    final letter = group.name.trim().characters.firstOrNull ?? '群';
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * .32),
          gradient: tone.gradient,
        ),
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : SceneMotion.count,
          transitionBuilder: (child, animation) =>
              ScaleTransition(scale: animation, child: child),
          child: Text(
            letter,
            key: ValueKey(letter),
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: Colors.white,
              fontSize: size * .45,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

/// Overlapping avatar stack (X communities member facepile).
class _FacePile extends StatelessWidget {
  const _FacePile({required this.names, required this.avatar, this.size = 20});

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
                  border: Border.all(
                    color: CampusPalette.of(context).background,
                    width: 1.5,
                  ),
                ),
                child: ClipOval(child: avatar(context, shown[i], size - 3)),
              ),
            ),
        ],
      ),
    );
  }
}

String _displayGroupIntro(GroupData g) =>
    g.isDemo ? g.intro.replaceFirst(RegExp(r'^本机示例社群[：:\s]*'), '') : g.intro;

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
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    borderRadius: BorderRadius.circular(12),
    child: ShellContact(
      radius: 12,
      feedbackInsets: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      scale: 1,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GroupMark(group: group, size: 50),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: CampusPalette.of(context).primaryText,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (group.isOwner)
                        Text(
                          '群主',
                          style: TextStyle(
                            fontSize: 13,
                            color: CampusPalette.of(context).selectionAccent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      if (group.isDemo)
                        Text('本机示例社群', style: _mutedStyle(context)),
                      if (group.joined) ...[
                        if (group.members.isNotEmpty)
                          _FacePile(
                            names: [
                              for (var i = 0; i < group.members.length; i++)
                                group.memberKey(i),
                            ],
                            avatar: avatarBuilder,
                          ),
                        Text(
                          '${group.members.length} 位本机成员',
                          style: _mutedStyle(context),
                        ),
                      ] else
                        Text('可在本机加入', style: _mutedStyle(context)),
                    ],
                  ),
                  if (_displayGroupIntro(group).isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      _displayGroupIntro(group),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: kXFont,
                        fontFamilyFallback: kXFontFallback,
                        color: CampusPalette.of(context).secondaryText,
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
    ),
  );
}

/// '本机群组' body (no Scaffold), for embedding in the shell.
class GroupsView extends StatefulWidget {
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
  final void Function(BuildContext context, String groupId)? onCompose;
  final ScrollController? controller;
  final EdgeInsets padding;

  @override
  State<GroupsView> createState() => _GroupsViewState();
}

enum _Membership { all, owned, joined }

class _GroupsViewState extends State<GroupsView> {
  _Membership _membership = _Membership.all;
  GroupsBookmarksStore get store => widget.store;
  PostBuilder get postBuilder => widget.postBuilder;
  MemberAvatarBuilder get avatarBuilder => widget.avatarBuilder;
  void Function(BuildContext, String)? get onCompose => widget.onCompose;

  void _open(BuildContext context, GroupData g, {bool justCreated = false}) =>
      Navigator.of(context).push(
        ForumMaterialPageRoute<void>(
          builder: (_) => GroupPage(
            store: store,
            groupId: g.id,
            postBuilder: postBuilder,
            avatarBuilder: avatarBuilder,
            onCompose: onCompose,
            justCreated: justCreated,
          ),
        ),
      );
  Future<void> _create(BuildContext context) async {
    if (!store.allowsAction(CampusAction.createCommunity)) return;
    final g = await Navigator.of(context).push<GroupData>(
      ForumMaterialPageRoute<GroupData>(
        fullscreenDialog: true,
        builder: (_) => GroupEditor(store: store),
      ),
    );
    if (g != null &&
        context.mounted &&
        (ModalRoute.isCurrentOf(context) ?? false)) {
      _open(context, g, justCreated: true);
    }
  }

  void _discover(BuildContext context) => Navigator.of(context).push(
    ForumMaterialPageRoute<void>(
      builder: (_) => GroupDiscoveryPage(
        store: store,
        postBuilder: postBuilder,
        avatarBuilder: avatarBuilder,
        onCompose: onCompose,
      ),
    ),
  );

  Widget _entry(
    IconData icon,
    ForumTone tone,
    String label,
    VoidCallback? onTap,
  ) {
    final p = CampusPalette.of(context);
    return Expanded(
      child: DiscoveryPanel(
        margin: EdgeInsets.zero,
        child: InkWell(
          onTap: onTap,
          child: ShellContact(
            enabled: onTap != null,
            radius: p.panelRadius,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 16),
              child: Column(
                children: [
                  if (onTap != null)
                    FunctionMark(icon, tone, size: 42)
                  else
                    Icon(icon, size: 42, color: p.secondaryText),
                  const SizedBox(height: 9),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: onTap == null ? p.secondaryText : p.primaryText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final groups = store.groups;
      final owned = groups.where((g) => g.isOwner).length;
      final shown = groups
          .where(
            (g) => switch (_membership) {
              _Membership.all => true,
              _Membership.owned => g.isOwner,
              _Membership.joined => !g.isOwner,
            },
          )
          .toList();
      final suggestions = store.discoverable
          .where((g) => !g.joined)
          .take(3)
          .toList();
      Widget card(GroupData g) => DiscoveryPanel(
        key: ValueKey('community-card-${g.id}'),
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        child: GroupCard(
          group: g,
          avatarBuilder: avatarBuilder,
          onTap: () => _open(context, g),
        ),
      );
      return CustomScrollView(
        controller: widget.controller,
        slivers: [
          SliverPadding(
            padding: widget.padding,
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
                        child: Row(
                          children: [
                            _entry(
                              Icons.group_add_rounded,
                              ForumTone.sky,
                              '创建社群',
                              store.allowsAction(CampusAction.createCommunity)
                                  ? () => _create(context)
                                  : null,
                            ),
                            const SizedBox(width: 10),
                            _entry(
                              Icons.explore_rounded,
                              ForumTone.mint,
                              '加入社群',
                              () => _discover(context),
                            ),
                          ],
                        ),
                      ),
                      CampusRestrictionNotice(
                        restriction: store.campusRestriction,
                        action: CampusAction.createCommunity,
                      ),
                      if (groups.isNotEmpty) ...[
                        const DiscoverySection('我的社群'),
                        FilterStrip<_Membership>(
                          value: _membership,
                          items: [
                            (
                              value: _Membership.all,
                              label: '全部',
                              icon: Icons.groups_outlined,
                              count: groups.length,
                            ),
                            (
                              value: _Membership.owned,
                              label: '我创建的',
                              icon: Icons.star_outline_rounded,
                              count: owned,
                            ),
                            (
                              value: _Membership.joined,
                              label: '我加入的',
                              icon: Icons.how_to_reg_outlined,
                              count: groups.length - owned,
                            ),
                          ],
                          onSelect: (value) =>
                              setState(() => _membership = value),
                        ),
                        const SizedBox(height: 6),
                        if (shown.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 14),
                            child: Text(
                              '这个分类里还没有社群',
                              textAlign: TextAlign.center,
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
                SliverList.builder(
                  itemCount: shown.length,
                  itemBuilder: (_, i) => card(shown[i]),
                ),
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (suggestions.isNotEmpty) ...[
                        const DiscoverySection('发现社群', trailing: Text('本机目录')),
                        for (final g in suggestions) card(g),
                      ],
                      if (groups.isEmpty && suggestions.isEmpty)
                        const DiscoveryEmpty(
                          '还没有加入社群',
                          '创建你的社群，或加入本机示例社群。',
                          Icons.groups_rounded,
                          ForumTone.mint,
                        ),
                      SizedBox(
                        height: MediaQuery.paddingOf(context).bottom + 16,
                      ),
                    ],
                  ),
                ),
              ],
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
    backgroundColor: CampusPalette.of(context).canvas,
    appBar: _xAppBar(context, title: const Text('本机社群')),
    body: GroupsView(
      store: store,
      postBuilder: postBuilder,
      avatarBuilder: avatarBuilder,
      onCompose: onCompose,
    ),
  );
}

/// Local-only discovery: search directory metadata, never remote suggestions
/// or private member/post contents. Listed examples are clearly labelled.
class GroupDiscoveryPage extends StatefulWidget {
  const GroupDiscoveryPage({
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
  State<GroupDiscoveryPage> createState() => _GroupDiscoveryPageState();
}

class _GroupDiscoveryPageState extends State<GroupDiscoveryPage> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _open(GroupData g) {
    _focus.unfocus();
    Navigator.of(context).push(
      ForumMaterialPageRoute<void>(
        builder: (_) => GroupPage(
          store: widget.store,
          groupId: g.id,
          postBuilder: widget.postBuilder,
          avatarBuilder: widget.avatarBuilder,
          onCompose: widget.onCompose,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: CampusPalette.of(context).canvas,
    appBar: _xAppBar(context, title: const Text('加入社群')),
    body: ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final query = _query.text.trim().toLowerCase();
        final terms = query.split(RegExp(r'\s+'));
        final results = widget.store.discoverable.where((g) {
          if (g.joined) return false;
          final fields = '${g.name} ${g.intro}'.toLowerCase();
          return terms.every(fields.contains);
        }).toList();
        return SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                child: LocalFilterField(
                  fieldKey: const Key('community-search'),
                  controller: _query,
                  focus: _focus,
                  hint: '搜索本机社群',
                  onChanged: (_) => setState(() {}),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.only(bottom: 16),
                  itemCount: results.isEmpty ? 2 : results.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0)
                      return Column(
                        children: [
                          DiscoverySection(
                            '可加入的社群',
                            trailing: Text('本机目录 · ${results.length}'),
                          ),
                          CampusRestrictionNotice(
                            restriction: widget.store.campusRestriction,
                            action: CampusAction.joinCommunity,
                          ),
                        ],
                      );
                    if (results.isEmpty)
                      return DiscoveryEmpty(
                        '没有可加入的本机社群。',
                        query.isEmpty ? '已加入的社群会出现在“我的社群”里。' : '换个关键词试试。',
                        Icons.explore_outlined,
                        ForumTone.mint,
                      );
                    final g = results[index - 1];
                    return DiscoveryPanel(
                      margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                      child: GroupCard(
                        group: g,
                        avatarBuilder: widget.avatarBuilder,
                        onTap: () => _open(g),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

// ────────────────────────────────────────────────────── groups — detail ──
class GroupPage extends StatefulWidget {
  const GroupPage({
    super.key,
    required this.store,
    required this.groupId,
    required this.postBuilder,
    this.avatarBuilder = defaultMemberAvatar,
    this.onCompose,
    this.justCreated = false,
  });

  final GroupsBookmarksStore store;
  final String groupId;
  final PostBuilder postBuilder;
  final MemberAvatarBuilder avatarBuilder;
  final void Function(BuildContext context, String groupId)? onCompose;
  final bool justCreated;

  @override
  State<GroupPage> createState() => _GroupPageState();
}

class _GroupPageState extends State<GroupPage> {
  int _tab = 0;
  bool _busy = false, _leaving = false, _scrolledTitle = false;
  final ScrollController _scroll = ScrollController();
  double _titleThreshold = 48;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateTitle);
  }

  void _updateTitle() {
    if (!_scroll.hasClients || !mounted) return;
    final show = _scrolledTitle
        ? _scroll.offset > _titleThreshold - 10
        : _scroll.offset >= _titleThreshold;
    if (_scrolledTitle != show) setState(() => _scrolledTitle = show);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _join(GroupData g) async {
    if (_busy ||
        g.joined ||
        !widget.store.allowsAction(CampusAction.joinCommunity))
      return;
    final receipt = LocalReceipt.capture(context);
    setState(() {
      _busy = true;
      _leaving = false;
    });
    var ok = false;
    try {
      ok = await widget.store.joinCommunity(g.id);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _busy = false;
      _tab = 0;
    });
    if (ModalRoute.isCurrentOf(context) != true) return;
    receipt?.show(
      ok ? '已加入本机社群' : '加入未保存，请重试',
      tone: ok ? LocalReceiptTone.saved : LocalReceiptTone.error,
    );
  }

  Future<void> _leave(GroupData g) async {
    if (_busy || !g.joined || g.isOwner) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('退出社群？'),
        content: const Text('退出后将无法查看该社群的帖子与成员。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirm != true ||
        !mounted ||
        !(ModalRoute.isCurrentOf(context) ?? true))
      return;
    final receipt = LocalReceipt.capture(context);
    setState(() {
      _busy = true;
      _leaving = true;
    });
    var ok = false;
    try {
      ok = await widget.store.leaveCommunity(g.id);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _busy = false;
      _tab = 0;
    });
    if (ModalRoute.isCurrentOf(context) != true) return;
    receipt?.show(
      ok ? '已退出本机社群' : '退出未保存，请重试',
      tone: ok ? LocalReceiptTone.saved : LocalReceiptTone.error,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final g = widget.store.groupFor(widget.groupId);
      final p = CampusPalette.of(context);
      if (g == null) {
        return Scaffold(
          backgroundColor: p.canvas,
          appBar: _xAppBar(context, title: const Text('社群不可用')),
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('该社群不存在或仅成员可见。'),
                TextButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('返回社群列表'),
                ),
              ],
            ),
          ),
        );
      }
      final posts = g.joined
          ? widget.store.postsInGroup(g.id)
          : const <Object>[];
      final allowed = widget.store.allowsAction(CampusAction.joinCommunity);
      _titleThreshold = (MediaQuery.textScalerOf(context).scale(22) * 1.8 + 10)
          .clamp(48.0, 100.0);
      final intro = _displayGroupIntro(g);
      final tabLabels = ['帖子', '社群成员 · ${g.members.length}'];
      final tabMetrics = _CommunityTabMetrics.of(context, tabLabels);
      return Scaffold(
        backgroundColor: p.canvas,
        body: CustomScrollView(
          key: const Key('community-detail-scroll'),
          controller: _scroll,
          slivers: [
            SliverAppBar(
              pinned: true,
              toolbarHeight:
                  (MediaQuery.textScalerOf(context).scale(18) * 1.35 + 4).clamp(
                    48.0,
                    double.infinity,
                  ),
              backgroundColor: p.background,
              surfaceTintColor: Colors.transparent,
              foregroundColor: p.primaryText,
              leading: const _RoundBack(),
              // No cover image exists, so don't fabricate a large blank
              // coloured banner. The full identity lives in the header row;
              // its name settles into the compact toolbar once scrolled.
              title: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : SceneMotion.feedback,
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    if (previous.isNotEmpty)
                      ExcludeSemantics(
                        child: IgnorePointer(child: previous.last),
                      ),
                    if (current != null) current,
                  ],
                ),
                child: Text(
                  _scrolledTitle ? g.name : '社群',
                  key: ValueKey(_scrolledTitle),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w500,
                    color: p.primaryText,
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Container(
                key: const Key('community-detail-info'),
                margin: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(p.panelRadius),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color.alphaBlend(
                        ForumTone.author(g.id).ink(p).withValues(alpha: .10),
                        p.background,
                      ),
                      p.raisedSurface,
                    ],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GroupMark(group: g, size: 50),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                g.name,
                                style: TextStyle(
                                  fontSize: 21,
                                  height: 1.2,
                                  fontWeight: FontWeight.w600,
                                  color: p.primaryText,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                g.isDemo
                                    ? '本机示例社群'
                                    : g.listed
                                    ? '本机可发现 · 帖子仅成员可见'
                                    : '仅成员可见',
                                style: _mutedStyle(context),
                              ),
                              if (intro.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(intro, style: _bodyStyle(context)),
                              ],
                              if (widget.justCreated &&
                                  g.joined &&
                                  g.isOwner) ...[
                                const SizedBox(height: 6),
                                ShellContentReveal(
                                  key: const Key(
                                    'community-created-confirmation',
                                  ),
                                  child: Semantics(
                                    liveRegion: true,
                                    child: Row(
                                      children: [
                                        ExcludeSemantics(
                                          child: Icon(
                                            Icons.check_circle_outline,
                                            size: 15,
                                            color: p.blue,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            '已创建本机社群',
                                            style: TextStyle(
                                              color: p.secondaryText,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (g.joined)
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (g.members.isNotEmpty)
                            _FacePile(
                              names: [
                                for (var i = 0; i < g.members.length; i++)
                                  g.memberKey(i),
                              ],
                              avatar: widget.avatarBuilder,
                              size: 24,
                            ),
                          Text(
                            '${g.members.length} 位本机成员',
                            style: _mutedStyle(context),
                          ),
                          if (g.isOwner)
                            _Pill(
                              '管理',
                              filled: false,
                              showOutline: false,
                              small: true,
                              onPressed: () => Navigator.of(context).push(
                                ForumMaterialPageRoute<GroupData>(
                                  fullscreenDialog: true,
                                  builder: (_) => GroupEditor(
                                    store: widget.store,
                                    group: g,
                                  ),
                                ),
                              ),
                            )
                          else
                            _Pill(
                              _busy ? '退出中' : '退出社群',
                              busy: _busy,
                              filled: false,
                              showOutline: false,
                              small: true,
                              onPressed: _busy ? null : () => _leave(g),
                            ),
                        ],
                      )
                    else ...[
                      CampusRestrictionNotice(
                        restriction: widget.store.campusRestriction,
                        action: CampusAction.joinCommunity,
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _Pill(
                          _busy ? (_leaving ? '退出中' : '加入中') : '加入社群',
                          busy: _busy,
                          onPressed: _busy || !allowed ? null : () => _join(g),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '加入后可查看本机帖子和成员。未连接远程服务。',
                        style: _mutedStyle(context),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (g.joined) ...[
              SliverPersistentHeader(
                pinned: true,
                delegate: _TabsDelegate(
                  labels: tabLabels,
                  displayLabels: tabMetrics.labels,
                  palette: p,
                  extent: tabMetrics.extent,
                  index: _tab,
                  onTap: (i) => setState(() => _tab = i),
                ),
              ),
              if (_tab == 0) ...[
                if (posts.isEmpty)
                  SliverToBoxAdapter(
                    child: DiscoveryEmpty(
                      '还没有帖子',
                      '发一条新的本机讨论吧。',
                      Icons.forum_rounded,
                      ForumTone.author(g.id),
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
                    authorId: i < g.memberIds.length ? g.memberIds[i] : null,
                    owner:
                        i < g.memberIds.length && g.memberIds[i] == g.ownerId,
                    avatar: widget.avatarBuilder,
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 72)),
            ],
          ],
        ),
        floatingActionButton: !g.joined || widget.onCompose == null
            ? null
            : FloatingActionButton(
                // This is a local compose action, not a shared-element hero.
                // Retained routes can contain their own default FAB tag.
                heroTag: null,
                tooltip: '发帖',
                backgroundColor: p.accentFill,
                foregroundColor: p.onAccent,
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
    child: ShellContact(
      radius: 18,
      feedbackSize: const Size.square(36),
      scale: 1,
      child: IconButton(
        tooltip: '返回',
        onPressed: () => Navigator.of(context).maybePop(),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        splashRadius: 18,
        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
        icon: Icon(
          Icons.arrow_back,
          color: CampusPalette.of(context).primaryText,
          size: 20,
        ),
      ),
    ),
  );
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.name,
    required this.authorId,
    required this.owner,
    required this.avatar,
  });

  final String name;
  final String? authorId;
  final bool owner;
  final MemberAvatarBuilder avatar;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
    child: Row(
      children: [
        avatar(context, authorId ?? name, 40),
        const SizedBox(width: 12),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  name,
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
              CampusIdentityBadge(authorId: authorId),
            ],
          ),
        ),
        if (owner)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: CampusPalette.of(context).blue.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              '群主',
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: CampusPalette.of(context).blue,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    ),
  );
}

// The sliver delegate is inside Scaffold's Material text scope, whereas
// its extent is measured outside that scope. Use the same actual body line
// rhythm explicitly on both sides, including fallback fonts at large text.
const _communityTabTypography = TextStyle(
  fontFamily: kXFont,
  fontFamilyFallback: kXFontFallback,
  fontSize: 15,
  height: XText.bodyLineHeight,
);

class _CommunityTabMetrics {
  const _CommunityTabMetrics(this.labels, this.extent);
  final List<String> labels;
  final double extent;

  static _CommunityTabMetrics of(BuildContext context, List<String> full) {
    final width = (MediaQuery.sizeOf(context).width / full.length - 8).clamp(
      1.0,
      double.infinity,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(_communityTabTypography);
    double measure(String label, {bool oneLine = false}) {
      var maximum = 0.0;
      // Both real selected/unselected weights must fit the same extent.
      for (final weight in const [FontWeight.w700, FontWeight.w500]) {
        final p = TextPainter(
          text: TextSpan(
            text: label,
            style: style.copyWith(fontWeight: weight),
          ),
          textDirection: Directionality.of(context),
          locale: Localizations.maybeLocaleOf(context),
          textScaler: scaler,
          maxLines: oneLine ? 1 : null,
        )..layout(maxWidth: width);
        try {
          final h = oneLine ? (p.didExceedMaxLines ? 1.0 : 0.0) : p.height;
          if (h > maximum) maximum = h;
        } finally {
          p.dispose();
        }
      }
      return maximum;
    }

    final labels = [
      for (final label in full)
        label.startsWith('社群成员 · ') && measure(label, oneLine: true) > 0
            ? label.replaceFirst('社群成员', '成员')
            : label,
    ];
    var textHeight = 0.0;
    for (final label in labels) {
      final height = measure(label);
      if (height > textHeight) textHeight = height;
    }
    // Existing 48dp minimum, dynamic actual line height, original 13dp
    // indicator gap + 4dp ink + 1dp divider and breathing space. The
    // shorter large-text wording keeps both labels on the same baseline.
    return _CommunityTabMetrics(
      labels,
      (textHeight + 24).ceilToDouble().clamp(48.0, double.infinity),
    );
  }
}

class _TabsDelegate extends SliverPersistentHeaderDelegate {
  _TabsDelegate({
    required this.labels,
    required this.displayLabels,
    required this.palette,
    required this.index,
    required this.onTap,
    required this.extent,
  });

  final List<String> labels, displayLabels;
  final CampusPalette palette;
  final int index;
  final ValueChanged<int> onTap;

  final double extent;

  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) => Container(
    color: palette.background,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Row(
          children: [
            for (var i = 0; i < labels.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == index,
                  label: labels[i],
                  onTap: () => onTap(i),
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: () => onTap(i),
                    excludeFromSemantics: true,
                    borderRadius: BorderRadius.circular(20),
                    child: Center(
                      child: IntrinsicWidth(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              displayLabels[i],
                              textAlign: TextAlign.center,
                              style: _communityTabTypography.copyWith(
                                fontWeight: i == index
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: i == index
                                    ? palette.primaryText
                                    : palette.secondaryText,
                              ),
                            ),
                            const SizedBox(height: 13),
                            Container(
                              height: 4,
                              decoration: BoxDecoration(
                                color: i == index
                                    ? palette.blue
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
              ),
          ],
        ),
        // The existing 0.5dp rule paints over the bar. Reserving its height
        // inside the layout made the actual semantic tab only 47.5dp.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: .5,
          child: IgnorePointer(child: ColoredBox(color: palette.divider)),
        ),
      ],
    ),
  );

  @override
  bool shouldRebuild(_TabsDelegate old) =>
      old.extent != extent ||
      old.index != index ||
      old.labels.join() != labels.join() ||
      old.displayLabels.join() != displayLabels.join() ||
      // The old delegate retained actual black/white paint at pinned
      // geometry even while Theme.of(context) already reported the new mode.
      old.palette.background != palette.background ||
      old.palette.primaryText != palette.primaryText ||
      old.palette.secondaryText != palette.secondaryText ||
      old.palette.blue != palette.blue ||
      old.palette.divider != palette.divider;
}

// ─────────────────────────────────────────────────────────────── editor ──

/// Create (group == null) or manage a group. Pops the created/updated
/// [GroupData], or nothing after delete.
class GroupEditor extends StatefulWidget {
  const GroupEditor({
    super.key,
    required this.store,
    this.group,
    this.onCreateCommitted,
  });

  final GroupsBookmarksStore store;
  final GroupData? group;
  final void Function(BuildContext context, GroupData group)? onCreateCommitted;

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
  final _nameFocus = FocusNode(), _introFocus = FocusNode();
  late bool _listed = widget.group?.listed ?? false;
  String? _error;
  bool _busy = false;
  bool get _editing => widget.group != null;

  @override
  void dispose() {
    _name.dispose();
    _intro.dispose();
    _nameFocus.dispose();
    _introFocus.dispose();
    super.dispose();
  }

  bool get _canSubmit => _editing
      ? widget.store.groupFor(widget.group!.id)?.isOwner == true
      : widget.store.allowsAction(CampusAction.createCommunity);

  Future<void> _submit() async {
    if (_busy || !_canSubmit) return;
    final err = widget.store.validateGroupName(
      _name.text,
      editingId: widget.group?.id,
    );
    if (err != null) {
      setState(() => _error = err);
      _nameFocus.requestFocus();
      return;
    }
    final receipt = LocalReceipt.capture(context);
    setState(() => _busy = true);
    FocusManager.instance.primaryFocus?.unfocus();
    final g = widget.group;
    GroupData? result;
    try {
      if (g == null) {
        result = await widget.store.createCommunity(
          _name.text,
          _intro.text,
          _listed,
        );
      } else {
        final saved = await widget.store.updateCommunity(
          g.id,
          _name.text,
          _intro.text,
          _listed,
        );
        result = saved ? widget.store.groupFor(g.id) : null;
      }
    } catch (_) {
      result = null;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!(ModalRoute.isCurrentOf(context) ?? true)) return;
    if (result == null) {
      if (_canSubmit) receipt?.show('未保存，请重试', tone: LocalReceiptTone.error);
      return;
    }
    if (g == null && widget.onCreateCommitted != null) {
      widget.onCreateCommitted!(context, result);
      return;
    }
    LocalReceipt.popWithReceipt<GroupData>(
      context,
      result,
      g == null ? '已创建本机社群' : '已保存社群资料',
      tone: LocalReceiptTone.saved,
    );
  }

  Future<void> _delete() async {
    if (_busy || !_editing || !_canSubmit) return;
    final ok = await confirmDeleteDialog(context);
    if (!ok || !mounted || !_canSubmit) return;
    final receipt = LocalReceipt.capture(context);
    setState(() => _busy = true);
    final saved = await widget.store.deleteGroup(widget.group!.id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!(ModalRoute.isCurrentOf(context) ?? true)) return;
    if (!saved) {
      receipt?.show('删除未保存，请重试', tone: LocalReceiptTone.error);
      return;
    }
    LocalReceipt.popWithReceipt<GroupData?>(
      context,
      null,
      '已删除本机社群',
      tone: LocalReceiptTone.saved,
    );
  }

  InputDecoration _deco(String label, {String? hint, String? error}) {
    final p = CampusPalette.of(context);
    return InputDecoration(
      labelText: label,
      // A fixed label never crosses newly-entered text on focus/IME updates,
      // even in the first reduced-motion frame at a 200% system text size.
      floatingLabelBehavior: FloatingLabelBehavior.always,
      hintText: hint,
      errorText: error,
      errorMaxLines: 3,
      filled: false,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: CampusShape.radius(CampusShape.groupRadius),
        borderSide: BorderSide(color: p.strongBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: CampusShape.radius(CampusShape.groupRadius),
        borderSide: BorderSide(color: p.blue, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: CampusShape.radius(CampusShape.groupRadius),
        borderSide: BorderSide(color: p.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: CampusShape.radius(CampusShape.groupRadius),
        borderSide: BorderSide(color: p.danger, width: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final preview = GroupData(
        id: widget.group?.id ?? '_',
        name: _name.text.trim().isEmpty ? '社' : _name.text.trim(),
        members: const [],
        owner: widget.store.me,
      );
      final p = CampusPalette.of(context);
      final allowed = _canSubmit;
      return PopScope(
        canPop: !_busy,
        child: Scaffold(
          backgroundColor: p.canvas,
          appBar: _xAppBar(
            context,
            bottomLine: false,
            title: Text(
              _editing ? '管理社群' : '创建社群',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: p.primaryText,
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Center(
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _name,
                    builder: (_, v, __) => _Pill(
                      _busy ? '保存中' : (_editing ? '保存' : '创建'),
                      busy: _busy,
                      small: true,
                      onPressed: !allowed || _busy || v.text.trim().isEmpty
                          ? null
                          : _submit,
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            children: [
              Center(child: GroupMark(group: preview, size: 72)),
              const SizedBox(height: 16),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: MotionTextField(
                  key: const Key('community-editor-name'),
                  controller: _name,
                  focusNode: _nameFocus,
                  autofocus: !_editing && allowed,
                  maxLength: 16,
                  style: TextStyle(fontSize: 16, color: p.primaryText),
                  onChanged: (_) => setState(() => _error = null),
                  onSubmitted: (_) => _introFocus.requestFocus(),
                  textInputAction: TextInputAction.next,
                  decoration: _deco('社群名称', hint: '例如：天文观测小组', error: _error),
                  enabled: !_busy,
                ),
              ),
              const SizedBox(height: 8),
              MotionTextField(
                key: const Key('community-editor-intro'),
                controller: _intro,
                focusNode: _introFocus,
                minLines: 2,
                maxLines: 4,
                enabled: !_busy,
                style: TextStyle(fontSize: 16, color: p.primaryText),
                decoration: _deco('社群简介（选填）'),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                key: const Key('community-editor-listed'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                title: const Text('在本机发现目录中显示'),
                subtitle: const Text('关闭后仅现有成员可见'),
                value: _listed,
                onChanged: !_busy
                    ? (value) => setState(() => _listed = value)
                    : null,
              ),
              const SizedBox(height: 8),
              Text('未连接远程社群服务，不会发送邀请。', style: _mutedStyle(context)),
              if (!_editing)
                CampusRestrictionNotice(
                  restriction: widget.store.campusRestriction,
                  action: CampusAction.createCommunity,
                  preservesDraft: true,
                ),
              if (_editing && !allowed)
                Text('当前无权管理该社群。', style: _mutedStyle(context)),
              if (_editing) ...[
                const SizedBox(height: 16),
                _hairline(context),
                InkWell(
                  onTap: _busy || !allowed ? null : _delete,
                  borderRadius: BorderRadius.circular(12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline, color: p.danger),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '删除',
                              style: TextStyle(
                                color: p.danger,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                _hairline(context),
              ],
            ],
          ),
        ),
      );
    },
  );
}

/// X-style confirm dialog: '确认删除？' / '删除后无法恢复。' / 删除 (red pill) /
/// 取消 (outlined pill).
Future<bool> confirmDeleteDialog(BuildContext context) async {
  final r = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x665B7083),
    builder: (c) => Dialog(
      backgroundColor: CampusPalette.of(context).background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('确认删除？', style: _titleStyle(context)),
            const SizedBox(height: 8),
            Text('删除后无法恢复。', style: _mutedStyle(context)),
            const SizedBox(height: 24),
            SizedBox(
              height: 44,
              child: TextButton(
                onPressed: () => Navigator.of(c).pop(true),
                style: TextButton.styleFrom(
                  backgroundColor: CampusPalette.of(context).danger,
                  foregroundColor: CampusPalette.of(context).isDark
                      ? CampusPalette.of(context).background
                      : Colors.white,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                    fontFamily: kXFont,
                    fontFamilyFallback: kXFontFallback,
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
                  foregroundColor: CampusPalette.of(context).primaryText,
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: CampusPalette.of(context).strongBorder,
                    ),
                  ),
                  textStyle: const TextStyle(
                    fontFamily: kXFont,
                    fontFamilyFallback: kXFontFallback,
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

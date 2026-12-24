import 'package:tweaxy/widgets/x_icons.dart';
// Shell slots wired to the real parts (MIGRATION.md §3).
import 'package:flutter/material.dart';

import 'package:tweaxy/app/adapters.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/media.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/follow/follow_lists.dart';
import 'package:tweaxy/pages/groups_bookmarks.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/x_bottom_nav.dart';
import 'package:tweaxy/widgets/x_home_scaffold.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart';

ForumGroupsAdapter? _groupsAdapter;
ForumGroupsAdapter groupsStore(ForumStore s) => _groupsAdapter ??= ForumGroupsAdapter(s);

class Slots {
  Slots._();

  // ---- shell chrome -------------------------------------------------------

  /// Full nav (own frosted bar) for the non-home tabs.
  static Widget bottomNav(
    BuildContext c, {
    required int currentIndex,
    required ValueChanged<int> onTap,
  }) => XBottomNav(currentIndex: currentIndex, onTap: onTap, onReselect: onTap);

  /// X blue round compose button.
  static Widget? fab(BuildContext c, {required int tabIndex}) =>
      tabIndex == HomeShell.home || tabIndex == HomeShell.profile ? const XFab() : null;

  static Widget? drawer(BuildContext c, {required ValueChanged<int> onSelectTab}) =>
      _Drawer(onSelectTab: onSelectTab);

  // ---- tabs ---------------------------------------------------------------

  static Widget homeTab(
    BuildContext c, {
    required TabReselect reselect,
    required VoidCallback onOpenDrawer,
    required Widget bottomNav,
    Widget? fab,
    required ValueChanged<int> onSelectTab,
  }) => _HomeTab(reselect: reselect, onOpenDrawer: onOpenDrawer, onSelectTab: onSelectTab);

  static Widget searchTab(
    BuildContext c, {
    required TabReselect reselect,
    required VoidCallback onOpenDrawer,
    required Widget bottomNav,
  }) => _WithNav(
    nav: bottomNav,
    child: _SearchBody(onAvatarTap: onOpenDrawer),
  );

  static Widget bookmarksTab(
    BuildContext c, {
    required TabReselect reselect,
    required VoidCallback onOpenDrawer,
    required Widget bottomNav,
  }) => _WithNav(nav: bottomNav, child: const _BookmarksBody());

  static Widget profileTab(
    BuildContext c, {
    required TabReselect reselect,
    required VoidCallback onOpenDrawer,
    required Widget bottomNav,
  }) => _WithNav(
    nav: bottomNav,
    fab: const XFab(),
    child: const _ProfileBody(handle: null, isTab: true),
  );

  // ---- pushed pages -------------------------------------------------------

  static Widget composePage(BuildContext c, ComposeArgs a) => ComposeScreen(
    initialBoard: a.board ?? '全校',
    groupId: a.groupId,
    groupName: _groupName(c, a.groupId),
  );

  static String? _groupName(BuildContext c, String? id) {
    if (id == null) return null;
    for (final g in ForumScope.read(c).groups) {
      if (g.id == id) return g.name;
    }
    return null;
  }

  static Widget postDetailPage(BuildContext c, PostArgs a) =>
      PostDetailScreen(postId: a.postId, focusReply: a.focusReply);

  static Widget profilePage(BuildContext c, ProfileArgs a) =>
      _ProfileBody(handle: a.handle, isTab: false);

  static Widget searchPage(BuildContext c, SearchArgs a) => const _SearchBody();

  static Widget groupsPage(BuildContext c) {
    final s = ForumScope.read(c);
    return GroupsPage(
      store: groupsStore(s),
      postBuilder: (ctx, p) => opaquePostTile(ctx, s, p),
      avatarBuilder: (ctx, n, sz) => memberAvatar(ctx, s, n, sz),
      onCompose: (ctx, gid) => openCompose(ctx, groupId: gid),
    );
  }

  static Widget groupPage(BuildContext c, GroupArgs a) {
    final s = ForumScope.read(c);
    return GroupPage(
      store: groupsStore(s),
      groupId: a.groupId,
      postBuilder: (ctx, p) => opaquePostTile(ctx, s, p),
      avatarBuilder: (ctx, n, sz) => memberAvatar(ctx, s, n, sz),
      onCompose: (ctx, gid) => openCompose(ctx, groupId: gid),
    );
  }

  static Widget groupEditPage(BuildContext c, GroupArgs? a) {
    final st = groupsStore(ForumScope.read(c));
    GroupData? g;
    if (a != null) {
      for (final x in st.groups) {
        if (x.id == a.groupId) g = x;
      }
    }
    return GroupEditor(store: st, group: g);
  }

  static Widget bookmarksPage(BuildContext c) {
    final s = ForumScope.read(c);
    return BookmarksPage(store: groupsStore(s), postBuilder: (ctx, p) => opaquePostTile(ctx, s, p));
  }

  static Widget settingsPage(BuildContext c) => SettingsPrivacyPage(
    handle: '@rdfzer',
    onClearLocalData: () => ForumScope.read(c).resetLocal(),
  );

  static Widget imageViewer(BuildContext c, ImageArgs a) => XImageViewer(
    images: [for (final s in a.sources) s.startsWith('asset:') ? s.substring(6) : s],
    initialIndex: a.initial,
  );

  static Widget image(String source, {BoxFit fit = BoxFit.cover}) => appImage(source, fit: fit);
}

// =========================================================================

/// Blue compose FAB. Tap → 发帖 directly; long-press → X-style speed dial
/// (发帖 / 照片 / 创建群组) over a dimmed screen (0.3.1).
class XFab extends StatelessWidget {
  const XFab({super.key});

  void _openDial(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    Navigator.of(context).push(
      _SpeedDialRoute(
        fabRect: rect,
        actions: [
          _DialAction(
            '创建群组',
            Icons.group_add_outlined,
            (c) => Navigator.pushNamed(c, AppRoutes.groupEdit),
          ),
          _DialAction('照片', Icons.image_outlined, (c) => openCompose(c, pickPhoto: true)),
          _DialAction('发帖', null, (c) => openCompose(c)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '发帖',
      hint: '长按查看更多',
      child: SizedBox(
        width: 56,
        height: 56,
        child: Material(
          color: XColors.blue,
          shape: const CircleBorder(),
          elevation: 3,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => openCompose(context),
            onLongPress: () => _openDial(context),
            child: const Center(child: XIcon(XIcons.plus, color: Colors.white, size: 24)),
          ),
        ),
      ),
    );
  }
}

class _DialAction {
  const _DialAction(this.label, this.icon, this.run);
  final String label;
  final IconData? icon; // null → quill (main 发帖 button)
  final void Function(BuildContext context) run;
}

class _SpeedDialRoute extends PopupRoute<void> {
  _SpeedDialRoute({required this.fabRect, required this.actions});
  final Rect fabRect;
  final List<_DialAction> actions;

  @override
  Color? get barrierColor => const Color(0xB3000000);
  @override
  bool get barrierDismissible => true;
  @override
  String? get barrierLabel => '关闭';
  @override
  Duration get transitionDuration => const Duration(milliseconds: 200);

  @override
  Widget buildPage(BuildContext context, Animation<double> a, Animation<double> b) {
    final screen = MediaQuery.sizeOf(context);
    final right = screen.width - fabRect.right;
    final bottom = screen.height - fabRect.bottom;
    void go(_DialAction x) {
      final nav = Navigator.of(context);
      nav.pop();
      x.run(nav.context);
    }

    return Material(
      type: MaterialType.transparency, // no yellow debug underline on labels
      child: Stack(
        children: [
          for (var i = 0; i < actions.length; i++)
            Positioned(
              right: right + (actions[i].icon == null ? 0 : 6),
              bottom: bottom + (actions.length - 1 - i) * 64.0 + (actions[i].icon == null ? 0 : 4),
              child: FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0, 0.3),
                    end: Offset.zero,
                  ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
                  child: GestureDetector(
                    // X: the label is tappable too, not just the circle.
                    behavior: HitTestBehavior.opaque,
                    onTap: () => go(actions[i]),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          actions[i].label,
                          style: const TextStyle(
                            fontFamily: kXFont,
                            fontFamilyFallback: kXFontFallback,
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Material(
                          color: actions[i].icon == null ? XColors.blue : Colors.white,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => go(actions[i]),
                            child: SizedBox.square(
                              dimension: actions[i].icon == null ? 56 : 44,
                              child: Center(
                                child: actions[i].icon == null
                                    ? const XIcon(XIcons.quill, color: Colors.white, size: 24)
                                    : Icon(actions[i].icon, color: XColors.blue, size: 22),
                              ),
                            ),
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
    );
  }
}

class _WithNav extends StatelessWidget {
  const _WithNav({required this.nav, required this.child, this.fab});
  final Widget nav;
  final Widget child;
  final Widget? fab;

  @override
  Widget build(BuildContext context) {
    final navH = XBottomNav.fullHeight(context);
    return Stack(
      children: [
        Positioned.fill(
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(padding: MediaQuery.paddingOf(context).copyWith(bottom: navH)),
            child: child,
          ),
        ),
        Positioned(left: 0, right: 0, bottom: 0, child: nav),
        if (fab != null) Positioned(right: 16, bottom: navH + 16, child: fab!),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({this.size = 32});
  final double size;
  @override
  Widget build(BuildContext context) {
    final me = ForumScope.of(context).me;
    return ClipOval(
      child: Container(
        width: size,
        height: size,
        color: Color(me.avatarBg),
        alignment: Alignment.center,
        child: Icon(glyphIcon(me.glyph), size: size * 0.62, color: Color(me.avatarFg)),
      ),
    );
  }
}

// ---------------------------------------------------------------- home

class _HomeTab extends StatefulWidget {
  const _HomeTab({required this.reselect, required this.onOpenDrawer, required this.onSelectTab});
  final TabReselect reselect;
  final VoidCallback onOpenDrawer;
  final ValueChanged<int> onSelectTab;

  @override
  State<_HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<_HomeTab> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: ForumStore.tabs.length, vsync: this);
  final ScrollController _main = ScrollController();
  final GlobalKey<XHomeScaffoldState> _scaffold = GlobalKey<XHomeScaffoldState>();

  @override
  void initState() {
    super.initState();
    widget.reselect.addListener(_toTop);
  }

  /// Logo tap / home reselect: bars come back and the feed returns to top.
  void _toTop() {
    final st = _scaffold.currentState;
    if (st != null) {
      st.scrollToTop();
    } else if (_main.hasClients) {
      _main.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
    }
  }

  @override
  void dispose() {
    widget.reselect.removeListener(_toTop);
    _tabs.dispose();
    _main.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ForumScope.of(context);
    return XHomeScaffold(
      key: _scaffold,
      controller: _main,
      header: XHomeHeader(
        avatar: const _Avatar(),
        onAvatarTap: widget.onOpenDrawer,
        onMarkTap: _toTop,
        onSearchTap: () => widget.onSelectTab(HomeShell.search),
      ),
      tabBar: XHomeTabBar(
        controller: _tabs,
        showDivider: false,
        onAddTap: () => Navigator.pushNamed(context, AppRoutes.groupEdit),
      ),
      bottomNav: XBottomNav(
        bare: true,
        currentIndex: HomeShell.home,
        onTap: widget.onSelectTab,
        onReselect: (_) => _toTop(),
      ),
      fab: const XFab(),
      body: (ctx, controller, pad) => TabBarView(
        controller: _tabs,
        children: [
          for (var i = 0; i < ForumStore.tabs.length; i++)
            XPullToRefresh(
              topInset: pad.top,
              // Local-only app: "refresh" re-reads the store (and gives X's feel).
              onRefresh: () async {
                await Future<void>.delayed(const Duration(milliseconds: 700));
              },
              child: _Feed(
                key: i == 0 ? const Key('feed') : PageStorageKey('feed-$i'),
                posts: s.feedFor(ForumStore.tabs[i]),
                controller: i == 0 ? controller : null,
                padding: pad,
              ),
            ),
        ],
      ),
    );
  }
}

class _Feed extends StatelessWidget {
  const _Feed({super.key, required this.posts, this.controller, required this.padding});
  final List<Post> posts;
  final ScrollController? controller;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final s = ForumScope.read(context);
    if (posts.isEmpty) {
      return ListView(
        controller: controller,
        padding: padding,
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          Padding(
            padding: EdgeInsets.fromLTRB(32, 48, 32, 0),
            child: Text(
              '这里还没有帖子，点右下角的加号写第一条吧。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: Color(0xFF71767B),
                fontSize: 15,
              ),
            ),
          ),
        ],
      );
    }
    return ListView.builder(
      controller: controller,
      padding: padding,
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: posts.length,
      itemBuilder: (ctx, i) => postTileFor(
        ctx,
        s,
        posts[i],
        onAuthor: () => Navigator.pushNamed(
          ctx,
          AppRoutes.profile,
          arguments: ProfileArgs(handle: s.user(posts[i].authorId).id),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- search

class _SearchBody extends StatelessWidget {
  const _SearchBody({this.onAvatarTap});
  final VoidCallback? onAvatarTap;

  @override
  Widget build(BuildContext context) {
    final s = ForumScope.of(context);
    return XSearchPage(
      posts: [for (final p in s.feed) toSp(s, p)],
      people: [
        for (final u in s.users.values)
          if (!u.isMe) toSpPerson(s, u),
      ],
      groups: [for (final g in s.groups) toSpGroup(g)],
      avatar: const _Avatar(),
      onAvatarTap: onAvatarTap,
      onSettingsTap: () => Navigator.pushNamed(context, AppRoutes.settings),
      postBuilder: (ctx, sp) => spPostTile(ctx, s, sp),
      onPostTap: (sp) => PostDetailScreen.open(context, sp.id),
      onPersonTap: (sp) => Navigator.pushNamed(
        context,
        AppRoutes.profile,
        arguments: ProfileArgs(handle: sp.handle),
      ),
      onGroupTap: (g) {
        for (final x in s.groups) {
          if (x.name == g.name) {
            Navigator.pushNamed(context, AppRoutes.group, arguments: GroupArgs(x.id));
            return;
          }
        }
      },
      onFollowToggle: (sp) {
        final u = userByHandle(s, sp.handle);
        if (u != null) s.toggleFollow(u.id);
      },
    );
  }
}

// ---------------------------------------------------------------- bookmarks

class _BookmarksBody extends StatelessWidget {
  const _BookmarksBody();

  @override
  Widget build(BuildContext context) {
    final s = ForumScope.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: top),
          SizedBox(
            height: 53,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '收藏',
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: Color(0xFFE7E9EA),
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    s.me.handle,
                    style: const TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: Color(0xFF71767B),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 0.5, thickness: 0.5, color: Color(0xFF2F3336)),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: BookmarksView(
                store: groupsStore(s),
                postBuilder: (ctx, p) => opaquePostTile(ctx, s, p),
                padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- profile

class _ProfileBody extends StatelessWidget {
  const _ProfileBody({required this.handle, required this.isTab});
  final String? handle;
  final bool isTab;

  @override
  Widget build(BuildContext context) {
    final s = ForumScope.of(context);
    final u = handle == null ? s.me : (userByHandle(s, handle!) ?? s.me);
    final mine = u.isMe;
    final posts = s.postsBy(u.id);
    return XProfilePage(
      name: u.name,
      handle: u.id,
      bio: u.bio.isNotEmpty ? u.bio : (mine ? '非官方校园社区 · 本机体验版' : ''),
      joined: '2026年12月',
      following: mine ? s.following.length : 0,
      followers: 0,
      verified: u.verified,
      isMe: mine,
      isFollowing: s.isFollowing(u.id),
      avatarGlyph: glyphIcon(u.glyph),
      posts: [for (final p in posts) toSp(s, p)],
      replies: const [],
      likes: mine ? [for (final p in s.feed.where((p) => p.liked)) toSp(s, p)] : const [],
      postBuilder: (ctx, sp) => spPostTile(ctx, s, sp),
      onBack: isTab ? null : () => Navigator.maybePop(context),
      onSearch: () => Navigator.pushNamed(context, AppRoutes.search),
      onMore: () => Navigator.pushNamed(context, AppRoutes.settings),
      onEditProfile: () => Navigator.pushNamed(context, AppRoutes.settings),
      onFollowToggle: () => s.toggleFollow(u.id),
      onFollowingTap: () => _openFollow(context, s, FollowTab.following),
      onFollowersTap: () => _openFollow(context, s, FollowTab.followers),
      onPostTap: (sp) => PostDetailScreen.open(context, sp.id),
    );
  }
}

void _openFollow(BuildContext context, ForumStore s, FollowTab tab) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (ctx) => ListenableBuilder(
        listenable: s,
        builder: (ctx, _) => FollowListsPage(
          ownerName: s.me.name,
          ownerHandle: s.me.id,
          followers: const [],
          following: [
            for (final id in s.following)
              if (s.users[id] != null) toFollowUser(s, s.users[id]!),
          ],
          initialTab: tab,
          onToggleFollow: (fu) => s.toggleFollow(fu.id),
          onOpenProfile: (fu) =>
              Navigator.pushNamed(ctx, AppRoutes.profile, arguments: ProfileArgs(handle: fu.id)),
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------- drawer

class _Drawer extends StatelessWidget {
  const _Drawer({required this.onSelectTab});
  final ValueChanged<int> onSelectTab;

  @override
  Widget build(BuildContext context) {
    final s = ForumScope.of(context);
    void go(String route, [Object? args]) {
      Navigator.pop(context);
      Navigator.pushNamed(context, route, arguments: args);
    }

    return XHomeDrawer(
      displayName: s.me.name,
      handle: s.me.handle,
      followingCount: s.following.length,
      followersCount: 0,
      avatar: const _Avatar(size: 40),
      onProfileTap: () {
        Navigator.pop(context);
        onSelectTab(HomeShell.profile);
      },
      onProfile: () {
        Navigator.pop(context);
        onSelectTab(HomeShell.profile);
      },
      onBookmarks: () {
        Navigator.pop(context);
        onSelectTab(HomeShell.bookmarks);
      },
      onGroups: () => go(AppRoutes.groups),
      onCreateGroup: () => go(AppRoutes.groupEdit),
      onFollowingTap: () {
        Navigator.pop(context);
        _openFollow(context, s, FollowTab.following);
      },
      onFollowersTap: () {
        Navigator.pop(context);
        _openFollow(context, s, FollowTab.followers);
      },
      onFollowingFeed: () {
        Navigator.pop(context);
        _openFollow(context, s, FollowTab.following);
      },
      onAbout: () {
        Navigator.pop(context);
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutForumPage()));
      },
    );
  }
}

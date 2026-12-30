import 'package:tweaxy/widgets/visual/forum_color.dart';
import 'package:tweaxy/pages/saved_posts.dart';
import 'package:tweaxy/widgets/motion/feed_wave.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/profile/profile_image.dart';
import 'package:tweaxy/profile/local_profile_editor.dart';
import 'dart:async';
import 'package:tweaxy/widgets/x_icons.dart';
// Shell slots wired to the real parts (MIGRATION.md §3).
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show ValueListenable, setEquals, listEquals;

import 'package:tweaxy/app/adapters.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/media.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/follow/follow_lists.dart';
import 'package:tweaxy/pages/groups_bookmarks.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/sp_common.dart' show ProfileRows;
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/x_bottom_nav.dart';
import 'package:tweaxy/widgets/x_home_scaffold.dart';
import 'package:tweaxy/widgets/motion/stable_channel_pager.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/pull_motion_scope.dart';
import 'package:tweaxy/widgets/motion/feed_arrival.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';

final _groupsAdapters = Expando<ForumGroupsAdapter>();
ForumGroupsAdapter groupsStore(ForumStore s) =>
    _groupsAdapters[s] ??= ForumGroupsAdapter(s);

class Slots {
  Slots._();

  // ---- shell chrome -------------------------------------------------------

  /// Full nav (own frosted bar) for the non-home tabs.
  static Widget bottomNav(
    BuildContext c, {
    required int currentIndex,
    required ValueChanged<int> onTap,
  }) => XBottomNav(
    currentIndex: currentIndex,
    onTap: onTap,
    onReselect: onTap,
    onCompose: () => openCompose(c, board: '本班级', fromDock: true),
  );

  /// X blue round compose button.
  static Widget? fab(BuildContext c, {required int tabIndex}) =>
      tabIndex == HomeShell.home || tabIndex == HomeShell.profile
      ? const XFab()
      : null;

  static Widget? drawer(
    BuildContext c, {
    required ValueChanged<int> onSelectTab,
  }) => _Drawer(onSelectTab: onSelectTab);

  // ---- tabs ---------------------------------------------------------------

  static Widget homeTab(
    BuildContext c, {
    required TabReselect reselect,
    required VoidCallback onOpenDrawer,
    required Widget bottomNav,
    Widget? fab,
    required ValueChanged<int> onSelectTab,
  }) => _HomeTab(
    reselect: reselect,
    onOpenDrawer: onOpenDrawer,
    onSelectTab: onSelectTab,
  );

  static Widget searchTab(
    BuildContext c, {
    required TabReselect reselect,
    required VoidCallback onOpenDrawer,
    required Widget bottomNav,
  }) => _WithNav(
    index: HomeShell.search,
    nav: bottomNav,
    child: _SearchBody(onAvatarTap: onOpenDrawer, reselect: reselect),
  );

  static Widget bookmarksTab(
    BuildContext c, {
    required TabReselect reselect,
    required VoidCallback onOpenDrawer,
    required Widget bottomNav,
  }) => _WithNav(
    index: HomeShell.bookmarks,
    nav: bottomNav,
    child: SavedPostsPage(reselect: reselect),
  );

  static Widget profileTab(
    BuildContext c, {
    required TabReselect reselect,
    required VoidCallback onOpenDrawer,
    required Widget bottomNav,
  }) => _WithNav(
    index: HomeShell.profile,
    nav: bottomNav,
    child: _ProfileBody(handle: null, isTab: true, reselect: reselect),
  );

  // ---- pushed pages -------------------------------------------------------

  static Widget composePage(BuildContext c, ComposeArgs a) => ComposeScreen(
    initialBoard: a.board ?? '本班级',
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

  static Widget groupDiscoveryPage(BuildContext c) {
    final s = ForumScope.read(c);
    return GroupDiscoveryPage(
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
    final g = a == null ? null : st.groupFor(a.groupId);
    if (a != null && (g == null || !g.isOwner)) {
      return Scaffold(
        appBar: AppBar(title: const Text('社群不可用')),
        body: const Center(child: Text('当前无权管理该社群。')),
      );
    }
    return GroupEditor(
      store: st,
      group: g,
      onCreateCommitted: a == null
          ? (context, group) {
              final store = ForumScope.read(context);
              Navigator.of(context).pushReplacement<void, GroupData>(
                ForumMaterialPageRoute<void>(
                  builder: (_) => GroupPage(
                    store: st,
                    groupId: group.id,
                    postBuilder: (ctx, p) => opaquePostTile(ctx, store, p),
                    avatarBuilder: (ctx, n, sz) =>
                        memberAvatar(ctx, store, n, sz),
                    onCompose: (ctx, gid) => openCompose(ctx, groupId: gid),
                    justCreated: true,
                  ),
                ),
                result: group,
              );
            }
          : null,
    );
  }

  static Widget bookmarksPage(BuildContext c) => const SavedPostsPage();

  static Widget settingsPage(BuildContext c) => SettingsPrivacyPage(
    handle: ForumScope.read(c).me.handle.replaceFirst('@', ''),
    name: ForumScope.read(c).me.name,
    avatar: const _Avatar(size: 66),
    onClearLocalData: () => ForumScope.read(c).resetLocal(),
    onOpenAccount: () => Navigator.of(c).pushNamed(AppRoutes.profile),
  );

  static Widget imageViewer(BuildContext c, ImageArgs a) => XImageViewer(
    images: [
      for (final s in a.sources) s.startsWith('asset:') ? s.substring(6) : s,
    ],
    initialIndex: a.initial,
  );

  static Widget image(String source, {BoxFit fit = BoxFit.cover}) =>
      appImage(source, fit: fit);
}

// =========================================================================

/// Blue compose FAB. Tap → 发帖 directly; long-press → X-style speed dial
/// (发帖 / 照片 / 创建群组) over a dimmed screen (0.3.1).
class XFab extends StatelessWidget {
  const XFab({super.key, this.boardForTap});
  final String Function()? boardForTap;
  String get _board => boardForTap?.call() ?? '本班级';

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
          _DialAction(
            '照片',
            Icons.image_outlined,
            (c) => openCompose(c, board: _board, pickPhoto: true),
          ),
          _DialAction(
            '视频',
            Icons.videocam_outlined,
            (c) => openCompose(c, board: _board, pickVideo: true),
          ),
          _DialAction('发帖', null, (c) => openCompose(c, board: _board)),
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
          color: CampusPalette.of(context).accentFill,
          shape: const CircleBorder(),
          elevation: 0,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => openCompose(context, board: _board),
            onLongPress: () => _openDial(context),
            child: const Center(
              child: XIcon(XIcons.plus, color: Colors.white, size: 24),
            ),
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
  Widget buildPage(
    BuildContext context,
    Animation<double> a,
    Animation<double> b,
  ) {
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
              bottom:
                  bottom +
                  (actions.length - 1 - i) * 64.0 +
                  (actions[i].icon == null ? 0 : 4),
              child: FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position: Tween(begin: const Offset(0, 0.3), end: Offset.zero)
                      .animate(
                        CurvedAnimation(parent: a, curve: Curves.easeOutCubic),
                      ),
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
                          color: actions[i].icon == null
                              ? CampusPalette.of(context).accentFill
                              : CampusPalette.of(context).raisedSurface,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => go(actions[i]),
                            child: SizedBox.square(
                              dimension: actions[i].icon == null ? 56 : 44,
                              child: Center(
                                child: actions[i].icon == null
                                    ? const XIcon(
                                        XIcons.quill,
                                        color: Colors.white,
                                        size: 24,
                                      )
                                    : Icon(
                                        actions[i].icon,
                                        color: CampusPalette.of(context).blue,
                                        size: 22,
                                      ),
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
  const _WithNav({required this.index, required this.nav, required this.child});
  final int index;
  final Widget nav;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final navH = XBottomNav.fullHeight(context);
    return Stack(
      children: [
        Positioned.fill(
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: MediaQuery.paddingOf(context).copyWith(bottom: navH),
            ),
            child: ShellContentArrival(index: index, child: child),
          ),
        ),
        Positioned(left: 0, right: 0, bottom: 0, child: nav),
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
    if (me.avatarPath != null) {
      return ClipOval(
        child: ProfilePhoto(path: me.avatarPath!, width: size, height: size),
      );
    }
    return ForumAvatar(
      identity: me.handle,
      size: size,
      glyph: glyphIcon(me.glyph),
    );
  }
}

// ---------------------------------------------------------------- home

class _HomeTab extends StatefulWidget {
  const _HomeTab({
    required this.reselect,
    required this.onOpenDrawer,
    required this.onSelectTab,
  });
  final TabReselect reselect;
  final VoidCallback onOpenDrawer;
  final ValueChanged<int> onSelectTab;

  @override
  State<_HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<_HomeTab>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  Timer? _reviewTick;
  Timer? _refreshNoticeExpiry;
  LocalReceipt? _refreshFallbackReceipt;
  ValueListenable<double>? _refreshFallbackChrome;
  String? _refreshRequestChannel;
  int _refreshNoticeEpoch = 0;
  bool _refreshSurfaceActive = false;
  bool _refreshFailed = false;

  void _clearRefreshNotice({bool rebuild = true}) {
    ++_refreshNoticeEpoch;
    _refreshRequestChannel = null;
    _refreshNoticeExpiry?.cancel();
    _refreshNoticeExpiry = null;
    _refreshFallbackChrome?.removeListener(_dismissMovingFallback);
    _refreshFallbackChrome = null;
    _refreshFallbackReceipt?.dismiss();
    _refreshFallbackReceipt = null;
    if (!_refreshFailed) return;
    if (rebuild && mounted) {
      setState(() => _refreshFailed = false);
    } else {
      _refreshFailed = false;
    }
  }

  // If the user now actually scrolls/reveals the chrome, the special
  // no-toolbar fallback must not ride into newly visible channel controls.
  // This is a subsequent reading action; consume only this own notice.
  void _dismissMovingFallback() {
    if (_refreshFallbackReceipt != null) _clearRefreshNotice(rebuild: false);
  }

  // Capture the actual request owner at acceptance. Neither a route/tab
  // replacement nor leaving and returning to the same channel may replay
  // an older failure. The result does not delay the request or scroll.
  RefreshFailurePresentation Function() _refreshCaptureFor(
    _HomeChannel channel,
  ) =>
      () => _captureRefreshFailure(channel);

  RefreshFailurePresentation _captureRefreshFailure(_HomeChannel channel) {
    if (!_refreshSurfaceActive ||
        _channels.isEmpty ||
        _channels[_tabs.index].key != channel.key ||
        (ModalRoute.isCurrentOf(context) ?? true) == false) {
      // A stale hit-test path cannot replace a current channel's notice.
      return () => true;
    }
    _clearRefreshNotice();
    final epoch = _refreshNoticeEpoch;
    final store = _channelStore;
    final route = ModalRoute.of(context);
    final receipt = LocalReceipt.capture(context);
    _refreshRequestChannel = channel.key;
    return () {
      if (!mounted ||
          epoch != _refreshNoticeEpoch ||
          !_refreshSurfaceActive ||
          route?.isCurrent == false ||
          (receipt != null && !receipt.ownerCurrent) ||
          !identical(store, _channelStore) ||
          _channels.isEmpty ||
          _channels[_tabs.index].key != channel.key ||
          (channel.groupId != null &&
              !(store?.canReadGroupId(channel.groupId!) ?? false))) {
        // This was a real failed operation belonging to a departed surface.
        // Consuming its obsolete presentation is not pretending it succeeded.
        return true;
      }
      final progress = _scaffold.currentState?.progress.value ?? 1;
      if (progress > .02) {
        // An accessibility refresh can start while reading deep content.
        // Never reveal the toolbar or silently lose its genuine feedback.
        // This concise passive fallback belongs to this same request.
        _refreshFallbackReceipt = receipt;
        receipt?.show(
          '刷新失败，请重试',
          tone: LocalReceiptTone.error,
          compactStatus: true,
        );
        _refreshFallbackChrome = _scaffold.currentState?.progress;
        _refreshFallbackChrome?.addListener(_dismissMovingFallback);
        _refreshNoticeExpiry = Timer(const Duration(seconds: 2), () {
          if (mounted && epoch == _refreshNoticeEpoch) _clearRefreshNotice();
        });
        return true;
      }
      setState(() => _refreshFailed = true);
      _refreshNoticeExpiry = Timer(const Duration(seconds: 2), () {
        if (mounted && epoch == _refreshNoticeEpoch) _clearRefreshNotice();
      });
      return true;
    };
  }

  void _refreshQueue() {
    if (mounted &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused) {
      final s = ForumScope.read(context);
      if (s.loaded) unawaited(s.refreshCampusReviews());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshQueue();
    } else {
      _clearRefreshNotice();
    }
  }

  TabController? _channelController;
  TabController get _tabs => _channelController!;
  Duration? _channelDuration;
  ForumStore? _channelStore;
  List<_HomeChannel> _channels = const [];
  final Map<String, _FeedReadingMemo> _readings = {};
  final Map<String, ScrollController> _feeds = {};
  final Map<String, _FeedReturnCommand> _feedReturnCommands = {};
  final List<TabController> _retiredTabs = [];
  final List<ScrollController> _retiredFeeds = [];
  final GlobalKey<XHomeScaffoldState> _scaffold =
      GlobalKey<XHomeScaffoldState>();
  final Map<String, XChannelChromePose> _chromeMemos = {};
  XChannelChromeTravel? _chromeTravel;
  int _chromeResting = 0;
  int? _chromeTarget;
  double _chromeFrom = 0;
  bool _chromeProgrammatic = false;

  List<_HomeChannel> _readChannels(ForumStore s) => [
    for (final tab in ForumStore.tabs) _HomeChannel(tab, tab),
    for (final group in s.joinedCommunities)
      _HomeChannel('community:${group.id}', group.name, groupId: group.id),
  ];

  _FeedReadingMemo _readingFor(_HomeChannel channel) =>
      _readings.putIfAbsent(channel.key, _FeedReadingMemo.new);
  _FeedReturnCommand _returnCommandFor(_HomeChannel channel) =>
      _feedReturnCommands.putIfAbsent(channel.key, _FeedReturnCommand.new);
  ScrollController _feedFor(_HomeChannel channel) => _feeds.putIfAbsent(
    channel.key,
    () => _RestoringFeedScrollController(_readingFor(channel)),
  );

  // The real position wins when mounted; a lazily disposed page retains only
  // its actual reading coordinate. A never-visited channel is at its top.
  double _channelDepth(int index) {
    final key = _channels[index].key;
    final controller = _feeds[key];
    if (controller != null && controller.positions.length == 1) {
      final position = controller.position;
      if (position.hasPixels && position.hasContentDimensions) {
        return (position.pixels - position.minScrollExtent).clamp(
          0.0,
          double.infinity,
        );
      }
    }
    return _readings[key]?.pixels ?? 0;
  }

  XChannelChromePose _channelPose(int index) =>
      _chromeMemos[_channels[index].key] ?? XChannelChromePose.visible;

  // Both a native PageView drag and a tab/menu tap already have a real
  // TabController clock. The shared header/dock follow that clock from their
  // painted origin, not another delayed reveal and not a change in list offset.
  void _channelChromeMoved() {
    final tabs = _channelController;
    final scaffold = _scaffold.currentState;
    if (!mounted || tabs == null || scaffold == null) return;
    final value = tabs.animation?.value ?? tabs.index.toDouble();
    final settled = !tabs.indexIsChanging && (value - tabs.index).abs() < .001;
    if (_refreshRequestChannel != null) {
      final away = _channels[tabs.index].key != _refreshRequestChannel;
      final noticeVisible = _refreshFailed || _refreshFallbackReceipt != null;
      // An already visible status yields to the next intentional reading
      // gesture. For an outstanding request, a canceled native partial drag
      // has not departed its channel; only a committed/accepted selection
      // invalidates its saved owner, including away-then-back races.
      if ((noticeVisible && !settled) ||
          (away && (settled || tabs.indexIsChanging))) {
        _clearRefreshNotice();
      }
    }
    if (settled) {
      final travel = _chromeTravel;
      if (travel != null) {
        scaffold.finishChannelChrome(
          travel,
          targetDepth: _channelDepth(tabs.index),
          targetPose: _channelPose(tabs.index),
        );
      } else if (_chromeResting != tabs.index) {
        // Non-animated selection, including a changed channel count.
        _chromeMemos[_channels[_chromeResting].key] =
            scaffold.channelChromePose;
        scaffold.reconcileChannelChrome(
          _channelDepth(tabs.index),
          _channelPose(tabs.index),
        );
      }
      _chromeTravel = null;
      _chromeTarget = null;
      _chromeResting = tabs.index;
      _chromeProgrammatic = false;
      return;
    }
    final programmatic = tabs.indexIsChanging;
    final target = programmatic
        ? tabs.index
        : (value >= _chromeResting ? value.ceil() : value.floor()).clamp(
            0,
            tabs.length - 1,
          );
    if (_chromeTravel == null) {
      // Retain the actual visible reading window: returning to deep content
      // must not cover an old first paragraph with the new channel's bars.
      _chromeMemos[_channels[_chromeResting].key] = scaffold.channelChromePose;
      _chromeTravel = scaffold.beginChannelChrome();
      _chromeFrom = _chromeResting.toDouble();
    } else if (programmatic &&
        (!_chromeProgrammatic || _chromeTarget != target)) {
      // A rapid second tap starts from the actually painted geometry and
      // current tab animation value, not the old intended endpoint.
      _chromeTravel = scaffold.beginChannelChrome();
      _chromeFrom = value;
    }
    _chromeTarget = target;
    _chromeProgrammatic = programmatic;
    final distance = target - _chromeFrom;
    final fraction = distance.abs() < .001
        ? 0.0
        : ((value - _chromeFrom) / distance).clamp(0.0, 1.0);
    scaffold.followChannelChrome(
      _chromeTravel!,
      targetDepth: _channelDepth(target),
      targetPose: _channelPose(target),
      fraction: fraction,
    );
  }

  void _syncChannels(List<_HomeChannel> next, Duration duration) {
    final old = _channelController;
    final selected = old == null || _channels.isEmpty
        ? '本班级'
        : _channels[old.index].key;
    final previousKeys = _channels.map((c) => c.key).toList();
    final nextKeys = next.map((c) => c.key).toList();
    final changed = !listEquals(previousKeys, nextKeys);
    if (_refreshRequestChannel != null &&
        !nextKeys.contains(_refreshRequestChannel)) {
      _clearRefreshNotice(rebuild: false);
    }
    _chromeMemos.removeWhere((key, _) => !nextKeys.contains(key));
    // A motion opt-out explicitly reveals the stable bars. Old hidden
    // geometries must not reappear when animations are enabled later.
    if (duration == Duration.zero || _channelDuration == Duration.zero) {
      _chromeMemos.clear();
    }
    _channels = next;
    if (old == null || changed || duration != _channelDuration) {
      final candidate = next.indexWhere((c) => c.key == selected);
      _channelController = StableChannelTabController(
        length: next.length,
        initialIndex: candidate >= 0
            ? candidate
            : next.indexWhere((c) => c.key == '本班级'),
        vsync: this,
        animationDuration: duration,
      );
      _channelDuration = duration;
      final replacement = _channelController!;
      final interrupted = _chromeTravel != null;
      _chromeTravel = null;
      _chromeTarget = null;
      _chromeResting = replacement.index;
      _chromeProgrammatic = false;
      if (old != null) {
        old.removeListener(_channelChromeMoved);
        old.animation?.removeListener(_channelChromeMoved);
        _retiredTabs.add(old);
        if (interrupted || next[replacement.index].key != selected) {
          // A live membership change may immediately choose another valid
          // channel. Reconcile after the new page/controller is attached.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && identical(_channelController, replacement)) {
              _scaffold.currentState?.reconcileChannelChrome(
                _channelDepth(replacement.index),
                _channelPose(replacement.index),
              );
            }
          });
        }
      }
      replacement.addListener(_channelChromeMoved);
      replacement.animation?.addListener(_channelChromeMoved);
    }
    // A departed/deleted group's memo cannot keep private row IDs. Its
    // ScrollPosition may still be detaching from the previous frame.
    final gone = _feeds.keys.where((key) => !nextKeys.contains(key)).toList();
    for (final key in gone) {
      _readings.remove(key);
      _feedReturnCommands.remove(key)?.clear();
      _retiredFeeds.add(_feeds.remove(key)!);
    }
    if (_retiredTabs.isNotEmpty || _retiredFeeds.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _disposeRetired();
      });
    }
  }

  void _disposeRetired() {
    for (final t in _retiredTabs) {
      t.dispose();
    }
    for (final f in _retiredFeeds) {
      f.dispose();
    }
    _retiredTabs.clear();
    _retiredFeeds.clear();
  }

  bool _sameChannels(List<_HomeChannel> next) {
    if (_channels.length != next.length) return false;
    for (var i = 0; i < next.length; i++) {
      if (_channels[i].key != next[i].key ||
          _channels[i].label != next[i].label)
        return false;
    }
    return true;
  }

  // Observe the tiny membership/title projection, not every feed reaction.
  // Retained feeds themselves still use their existing gated subscriptions.
  void _communityChannelsChanged() {
    if (!mounted || _channelStore == null) return;
    final next = _readChannels(_channelStore!);
    if (_sameChannels(next)) return;
    setState(() => _syncChannels(next, _channelDuration ?? SceneMotion.tab));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = ForumScope.read(context);
    final active =
        TickerMode.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    if (!active || !identical(store, _channelStore)) {
      _clearRefreshNotice(rebuild: false);
    }
    _refreshSurfaceActive = active;
    if (!identical(store, _channelStore)) {
      _chromeMemos.clear();
      _channelStore?.removeListener(_communityChannelsChanged);
      _channelStore = store;
      store.addListener(_communityChannelsChanged);
    }
    // A tap has already selected its real channel. Shorten only the SDK's
    // programmatic TabController/PageView handoff; its native finger drag,
    // release physics and the remembered reading window remain independent.
    final motion =
        AppearanceScope.maybeOf(context)?.motion ?? MotionStyle.vivid;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : switch (motion) {
            MotionStyle.vivid => const Duration(milliseconds: 220),
            MotionStyle.quick => const Duration(milliseconds: 150),
            MotionStyle.off => Duration.zero,
          };
    final next = _readChannels(store);
    if (_channelController == null ||
        duration != _channelDuration ||
        !_sameChannels(next)) {
      _syncChannels(next, duration);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.reselect.addListener(_toTop);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshQueue());
    _reviewTick = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _refreshQueue(),
    );
  }

  void _chooseCurrentChannel(String key) {
    if (!mounted) return;
    final i = _channels.indexWhere((c) => c.key == key);
    if (i < 0) return;
    final id = _channels[i].groupId;
    if (id != null && !(_channelStore?.canReadGroupId(id) ?? false)) return;
    if (_refreshFailed && i == _tabs.index) _clearRefreshNotice();
    _tabs.animateTo(i);
  }

  /// Logo tap / home reselect: bars come back and the feed returns to top.
  void _toTop() {
    if (_refreshFailed) _clearRefreshNotice();
    final channel = widget.reselect.channel;
    if (channel != null) _chooseCurrentChannel(channel);
    final st = _scaffold.currentState;
    st?.showBars();
    final selected = _channels[_tabs.index];
    // A genuinely staged notice and either chrome entrance share one
    // accepted return, never two competing native ScrollActivities.
    if (_feedReturnCommands[selected.key]?.returnPending() == true) return;
    unawaited(
      ScrollToTop.animate(
        _feedFor(selected),
        reduced: MediaQuery.disableAnimationsOf(context),
        immediateDrive: true,
      ),
    );
  }

  @override
  void dispose() {
    _clearRefreshNotice(rebuild: false);
    _reviewTick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.reselect.removeListener(_toTop);
    _channelStore?.removeListener(_communityChannelsChanged);
    _channelController?.removeListener(_channelChromeMoved);
    _channelController?.animation?.removeListener(_channelChromeMoved);
    _channelController?.dispose();
    _disposeRetired();
    for (final command in _feedReturnCommands.values) {
      command.clear();
    }
    _feedReturnCommands.clear();
    for (final controller in _feeds.values) {
      controller.dispose();
    }
    super.dispose();
  }

  // Losing the route or tab still clears stale refresh UI immediately.
  // Keep the live pager mounted with its existing configuration when only
  // visibility changed. Descendants observe theme, data and media directly.
  Object? _frameInputs;
  XHomeScaffold? _homeFrame;

  @override
  Widget build(BuildContext context) {
    final s = ForumScope.read(context);
    final inputs = (widget, s, _channels, _tabs, _tabs.index, _refreshFailed);
    if (_homeFrame != null && _frameInputs == inputs) return _homeFrame!;
    _frameInputs = inputs;
    return _homeFrame = XHomeScaffold(
      key: _scaffold,
      snap: true,
      controller: _feedFor(_channels[_tabs.index]),
      header: XHomeHeader(
        refreshFailed: _refreshFailed,
        avatar: const _Avatar(),
        onAvatarTap: widget.onOpenDrawer,
        onMarkTap: _toTop,
        onSearchTap: () => widget.onSelectTab(HomeShell.search),
      ),
      tabBar: XHomeTabBar(
        controller: _tabs,
        tabs: [for (final c in _channels) c.label],
        tabIds: [for (final c in _channels) c.key],
        groupTabIds: {
          for (final c in _channels)
            if (c.groupId != null) c.key,
        },
        showDivider: false,
        allChannels: true,
        onChannelIdTap: _chooseCurrentChannel,
        onAddTap: () {
          if (mounted) Navigator.pushNamed(context, AppRoutes.groups);
        },
      ),
      bottomNav: XBottomNav(
        bare: true,
        currentIndex: HomeShell.home,
        onTap: widget.onSelectTab,
        onReselect: (_) => _toTop(),
        onCompose: () {
          final selected = _channels[_tabs.index];
          final id = selected.groupId;
          if (id != null) {
            if (s.canReadGroupId(id))
              openCompose(context, groupId: id, fromDock: true);
            return;
          }
          final board = ForumStore.boards.contains(selected.key)
              ? selected.key
              : '本班级';
          openCompose(context, board: board, fromDock: true);
        },
      ),
      body: (ctx, controller, pad) => ShellContentArrival(
        index: HomeShell.home,
        child: StableChannelPager(
          controller: _tabs,
          children: [
            for (var i = 0; i < _channels.length; i++)
              XPullToRefresh(
                key: ValueKey('channel-page-${_channels[i].key}'),
                topInset: pad.top,
                captureFailurePresentation: _refreshCaptureFor(_channels[i]),
                // Same real local refresh authority. Group membership, not
                // its visible label or position, decides what can be read.
                onRefresh: () =>
                    s.refreshCampusReviews(reportUnavailable: true),
                child: _Feed(
                  key: _channels[i].key == '本班级'
                      ? const Key('feed')
                      : PageStorageKey('feed-${_channels[i].key}'),
                  channel: _channels[i].key,
                  groupId: _channels[i].groupId,
                  channelIndex: i,
                  channels: _tabs,
                  controller: _feedFor(_channels[i]),
                  reading: _readingFor(_channels[i]),
                  returnCommand: _returnCommandFor(_channels[i]),
                  padding: pad,
                  headerProgress: _scaffold.currentState?.progress,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Stable destination identity is distinct from display name. A private
/// group called "全校" cannot accidentally select public posts or compose there.
class _HomeChannel {
  const _HomeChannel(this.key, this.label, {this.groupId});
  final String key, label;
  final String? groupId;
}

/// Channel-local reading state survives TabBarView's lazy disposal. Store
/// only the prior authorized list identities and actual scroll coordinate,
/// not retained post bodies/widgets or an always-live video/gesture tree.
class _FeedReadingMemo {
  ForumStore? store;
  List<String> visibleIds = const [];
  double pixels = 0;
  // One non-persisted timestamp watermark, not old identities or content.
  // A record that was already shown and is later restored cannot replay
  // the fresh-arrival cue after a deletion, rollback or authorization change.
  int newestObservedAt = 0;
  // Only the Following channel uses these transient stable IDs, so changing
  // a subscription cannot masquerade as a newly published post.
  Set<String> followedIds = const {};
}

/// A retained ScrollController can create multiple ScrollPositions across
/// distant tab visits. Its initial offset must reflect the reader's last
/// real coordinate, not the constructor's default zero or a stale storage
/// key. Flutter still clamps to the new content bounds after authorization.
class _RestoringFeedScrollController extends ScrollController {
  _RestoringFeedScrollController(this.reading) : super(keepScrollOffset: false);
  final _FeedReadingMemo reading;

  @override
  double get initialScrollOffset => reading.pixels;
}

/// Transient command ownership only. Reading memos retain IDs/offsets, not
/// widget state. A lazy-disposed page or departed group clears its live
/// owner, and an old disposal cannot detach a newer row with the same key.
class _FeedReturnCommand {
  _FeedState? _owner;
  void attach(_FeedState owner) => _owner = owner;
  void detach(_FeedState owner) {
    if (identical(_owner, owner)) _owner = null;
  }

  void clear() => _owner = null;

  bool returnPending() => _owner?._returnPendingFromChrome() ?? false;
}

class _Feed extends StatefulWidget {
  const _Feed({
    super.key,
    required this.channel,
    this.groupId,
    required this.channelIndex,
    required this.channels,
    this.controller,
    required this.padding,
    required this.reading,
    required this.returnCommand,
    this.headerProgress,
  });
  final String channel;
  final String? groupId;
  final int channelIndex;
  final TabController channels;
  final ScrollController? controller;
  final EdgeInsets padding;
  final _FeedReadingMemo reading;
  final _FeedReturnCommand returnCommand;
  final ValueListenable<double>? headerProgress;

  @override
  State<_Feed> createState() => _FeedState();
}

class _FeedState extends State<_Feed>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  ForumStore? _lastStore;
  String? _lastChannel;
  ScrollController? _lastController;
  EdgeInsets? _lastPadding;
  List<Post> _lastShape = const [];
  Widget? _list;
  Widget? _frame;
  int _pending = 0;
  bool _returningToUpdates = false;
  int _returnTicket = 0;
  FeedArrivalClock? _arrivals;
  bool _routeAllowsArrival = false;
  bool _observedVisible = false;

  bool get _channelResting {
    final tabs = widget.channels;
    return tabs.index == widget.channelIndex &&
        !tabs.indexIsChanging &&
        ((tabs.animation?.value ?? tabs.index.toDouble()) - widget.channelIndex)
                .abs() <
            .001;
  }

  bool get _visibleForArrival {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return _routeAllowsArrival &&
        _channelResting &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed);
  }

  // Merely becoming current never plays a cue. We may observe subsequent
  // live additions if the already displayed records are still authoritative;
  // otherwise the first reactivation build establishes a silent baseline.
  List<Post> _authorizedFeed(ForumStore store) {
    final id = widget.groupId;
    if (id == null) return store.feedFor(widget.channel);
    if (!store.canReadGroupId(id)) return const [];
    final group = store.communityById(id);
    return group == null ? const [] : store.inGroup(group);
  }

  void _observeVisibility() {
    if (!_visibleForArrival) {
      _observedVisible = false;
      _arrivals?.cancel();
      return;
    }
    if (_observedVisible || _lastStore == null) return;
    _observedVisible = _sameShape(_authorizedFeed(_lastStore!));
  }

  void _channelsMoved() => _observeVisibility();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeAllowsArrival =
        TickerMode.of(context) &&
        !MediaQuery.disableAnimationsOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _observeVisibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _observeVisibility();
  }

  // Only an actual same-snapshot suffix of live object identities is a
  // prepend. Reorder, deletion, replacement or other shape changes cannot
  // be animated as a fresh record.
  int _livePrependCount(List<Post> posts) {
    if (_list == null || posts.length <= _lastShape.length) return 0;
    final count = posts.length - _lastShape.length;
    for (var i = 0; i < _lastShape.length; i++) {
      if (!identical(_lastShape[i], posts[count + i]) ||
          _lastShape[i].id != posts[count + i].id) {
        return 0;
      }
    }
    return count;
  }

  // Only new leading posts can be staged. If anything is removed, hidden,
  // reauthorized, reordered, or a store switches, update the actual feed
  // immediately rather than retaining an unauthorized snapshot.
  bool _sameShape(List<Post> posts) {
    if (_lastShape.length != posts.length) return false;
    for (var i = 0; i < posts.length; i++) {
      if (!identical(_lastShape[i], posts[i])) return false;
    }
    return true;
  }

  bool get _atTop {
    final c = widget.controller;
    if (c == null ||
        c.positions.length != 1 ||
        !c.position.hasPixels ||
        !c.position.hasContentDimensions) {
      // During remount the ScrollPosition does not exist yet, but a distant
      // reader must still stage new arrivals before the first layout.
      return widget.reading.pixels <= 1;
    }
    return c.position.pixels <= c.position.minScrollExtent + 1;
  }

  @override
  void initState() {
    super.initState();
    widget.returnCommand.attach(this);
    widget.controller?.addListener(_arrivedTop);
    widget.channels.addListener(_channelsMoved);
    widget.channels.animation?.addListener(_channelsMoved);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(covariant _Feed old) {
    super.didUpdateWidget(old);
    if (old.returnCommand != widget.returnCommand) {
      old.returnCommand.detach(this);
      widget.returnCommand.attach(this);
    }
    if (old.channels != widget.channels) {
      old.channels.removeListener(_channelsMoved);
      old.channels.animation?.removeListener(_channelsMoved);
      widget.channels.addListener(_channelsMoved);
      widget.channels.animation?.addListener(_channelsMoved);
      _observedVisible = false;
      _arrivals?.cancel();
    }
    if (old.controller != widget.controller ||
        old.channel != widget.channel ||
        old.groupId != widget.groupId) {
      _returnTicket++;
      _returningToUpdates = false;
      _frame = null;
    }
    if (old.controller != widget.controller) {
      old.controller?.removeListener(_arrivedTop);
      widget.controller?.addListener(_arrivedTop);
      _pending = 0;
      _observedVisible = false;
      _arrivals?.cancel();
    }
  }

  void _arrivedTop() {
    final c = widget.controller;
    if (c != null &&
        c.positions.length == 1 &&
        c.position.hasPixels &&
        c.position.hasContentDimensions) {
      final position = c.position;
      widget.reading.pixels = position.pixels.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
    }
    if (!_atTop) _arrivals?.cancel();
    if (_pending == 0 || !_atTop || !mounted) return;
    setState(() {
      _pending = 0;
      _returningToUpdates = false;
      _frame = null;
    });
  }

  bool _returnPendingFromChrome() {
    final c = widget.controller;
    if (!mounted ||
        !_channelResting ||
        (ModalRoute.isCurrentOf(context) == false) ||
        c == null ||
        c.positions.length != 1) {
      return false;
    }
    final s = ForumScope.read(context);
    final groupId = widget.groupId;
    if (!identical(_lastStore, s) ||
        (groupId != null && !s.canReadGroupId(groupId))) {
      return false;
    }
    // A repeated mark/Home tap during this same accepted return must not
    // restart the driver's curve. Native finger interruption is still
    // handled by the existing return's finally block.
    if (_returningToUpdates) return true;
    if (_pending <= 0) return false;
    unawaited(_returnToUpdates());
    return true;
  }

  Future<void> _returnToUpdates() async {
    final c = widget.controller;
    if (_returningToUpdates ||
        _pending <= 0 ||
        c == null ||
        c.positions.length != 1)
      return;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final ticket = ++_returnTicket;
    // The actual command has been accepted. Retreat the notice immediately
    // instead of covering the user's moving reading surface until arrival.
    // The staged posts and reading anchor remain untouched.
    setState(() {
      _returningToUpdates = true;
      _frame = null;
    });
    try {
      await ScrollToTop.animate(c, reduced: reduced, immediateDrive: true);
    } finally {
      if (mounted && _returnTicket == ticket && _returningToUpdates) {
        // A native reader gesture may interrupt the drive. Put the same
        // notice back from its current visual value, with the true count.
        setState(() {
          _returningToUpdates = false;
          _frame = null;
        });
      }
    }
  }

  @override
  void dispose() {
    widget.returnCommand.detach(this);
    widget.controller?.removeListener(_arrivedTop);
    widget.channels.removeListener(_channelsMoved);
    widget.channels.animation?.removeListener(_channelsMoved);
    WidgetsBinding.instance.removeObserver(this);
    _arrivals?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ForumScope.of(context);
    final all = _authorizedFeed(s);
    if (widget.channel == '正在关注') {
      final sameStore = identical(widget.reading.store, s);
      final changed = !setEquals(widget.reading.followedIds, s.following);
      if (!sameStore || changed) {
        widget.reading.followedIds = Set.unmodifiable(s.following);
      }
      if (sameStore && changed) {
        _arrivals?.cancel();
        // This includes existing rows staged above a reading anchor. Their
        // eventual merge must also remain silent; they were not published now.
        for (final p in all) {
          if (p.at > widget.reading.newestObservedAt) {
            widget.reading.newestObservedAt = p.at;
          }
        }
      }
    }
    final visible = _visibleForArrival;
    final wasVisible = _observedVisible;
    _observedVisible = visible;
    final sameContext =
        _lastStore == s &&
        _lastChannel == widget.channel &&
        _lastController == widget.controller;
    // On a distant channel return _lastShape is empty because its widgets
    // were disposed. A channel's memo preserves just IDs, never content.
    final priorIds = identical(widget.reading.store, s)
        ? widget.reading.visibleIds
        : const <String>[];
    var posts = all;
    var pending = 0;
    if (!_atTop && priorIds.isNotEmpty && all.length > priorIds.length) {
      final count = all.length - priorIds.length;
      var purePrepend = true;
      for (var j = 0; j < priorIds.length; j++) {
        if (priorIds[j] != all[count + j].id) {
          purePrepend = false;
          break;
        }
      }
      if (purePrepend) {
        // The reader's authorized content/order and actual coordinate stay
        // stable even if the whole page was unloaded. A deletion/reorder
        // always uses all (the newly authorized list) immediately.
        posts = all.sublist(count);
        pending = count;
      }
    }
    final previousPending = _pending;
    _pending = pending;
    final sameList =
        sameContext &&
        _lastPadding == widget.padding &&
        _sameShape(posts) &&
        _list != null;
    if (sameList && previousPending == pending && _frame != null) {
      return _frame!;
    }
    final scope = PullMotionScope.scopeOf(context);
    final physics = PullPocketPhysics(
      parent: const AlwaysScrollableScrollPhysics(),
      consumeReverse: scope?.consumeReverse,
    );
    if (!sameList) {
      final priorWatermark = identical(widget.reading.store, s)
          ? widget.reading.newestObservedAt
          : 0;
      final prepend = sameContext ? _livePrependCount(posts) : 0;
      final sameShape = sameContext && _sameShape(posts);
      if (!sameContext || (!sameShape && prepend == 0)) {
        _arrivals?.cancel();
      }
      if (prepend > 0 && visible && wasVisible && _atTop) {
        // Old records restored after an authorization change/rollback have
        // their original creation time and must not replay as new ones.
        final newlyVisible = posts
            .take(prepend)
            .where((p) => p.at > priorWatermark)
            .map((p) => p.id)
            .take(FeedArrivalClock.maxActive)
            .toList(growable: false);
        if (newlyVisible.isNotEmpty) {
          (_arrivals ??= FeedArrivalClock(this)).announce(newlyVisible);
        }
      }
      _lastStore = s;
      _lastChannel = widget.channel;
      _lastController = widget.controller;
      _lastPadding = widget.padding;
      _lastShape = List.unmodifiable(posts);
      widget.reading.store = s;
      widget.reading.visibleIds = List.unmodifiable(posts.map((p) => p.id));
      // Do not count staged or hidden rows as observed. The timestamp is
      // monotonic across disposal, but is cleared for a different store.
      var newest = priorWatermark;
      for (final post in posts) {
        if (post.at > newest) newest = post.at;
      }
      widget.reading.newestObservedAt = newest;
      if (posts.isEmpty) {
        _list = ListView(
          controller: widget.controller,
          padding: widget.padding,
          physics: physics,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 48, 32, 0),
              child: Text(
                widget.channel == '正在关注'
                    ? '关注同学后，就能在这里看到他们的公开动态。'
                    : '还没有帖子，写第一条动态吧。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: CampusPalette.of(context).secondaryText,
                  fontSize: 15,
                ),
              ),
            ),
            if (widget.channel == '正在关注')
              Center(
                child: FollowDiscoverButton(
                  onPressed: () =>
                      Navigator.pushNamed(context, AppRoutes.search),
                ),
              ),
          ],
        );
      } else {
        final indexes = <String, int>{
          for (var i = 0; i < posts.length; i++) 'wave-${posts[i].id}': i,
        };
        _list = ListView.builder(
          controller: widget.controller,
          padding: widget.padding,
          physics: physics,
          findChildIndexCallback: (key) =>
              key is ValueKey<String> ? indexes[key.value] : null,
          itemCount: posts.length,
          itemBuilder: (ctx, i) => FeedWave(
            key: ValueKey('wave-${posts[i].id}'),
            rank: i,
            channel: widget.channelIndex,
            tabs: widget.channels,
            child: postTileFor(
              ctx,
              s,
              posts[i],
              arrivalSignal: _arrivals?.signalFor(posts[i].id),
              onAuthor: () => Navigator.pushNamed(
                ctx,
                AppRoutes.profile,
                arguments: ProfileArgs(handle: s.user(posts[i].authorId).id),
              ),
            ),
          ),
        );
      }
    }
    return _frame = Stack(
      fit: StackFit.expand,
      children: [
        _list!,
        NewPostsPill(
          visible: pending > 0 && !_returningToUpdates,
          label: '$pending 条新动态',
          top: widget.padding.top,
          headerProgress: widget.headerProgress,
          onTap: () => unawaited(_returnToUpdates()),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- search

class _SearchBody extends StatelessWidget {
  const _SearchBody({this.onAvatarTap, this.reselect});
  final Listenable? reselect;
  final VoidCallback? onAvatarTap;

  @override
  Widget build(BuildContext context) {
    final s = ForumScope.of(context);
    return XSearchPage(
      sections: const ['全校', '校园', '社团', '社群'],
      reselect: reselect,
      posts: [for (final p in s.feed) toSp(s, p)],
      people: [
        for (final u in s.users.values)
          if (!u.isMe) toSpPerson(s, u),
      ],
      groups: [for (final g in s.discoverableCommunities) toSpGroup(s, g)],
      avatar: const _Avatar(),
      onAvatarTap: onAvatarTap,
      onSettingsTap: () => Navigator.pushNamed(context, AppRoutes.settings),
      postBuilder: (ctx, sp) => spPostTile(ctx, s, sp),
      onPostTap: (sp) => PostDetailScreen.open(context, sp.id),
      onPersonTap: (sp) {
        final id = sp.userId;
        if (id == null || !s.users.containsKey(id)) return;
        Navigator.pushNamed(
          context,
          AppRoutes.profile,
          arguments: ProfileArgs(handle: id),
        );
      },
      onGroupTap: (g) {
        if (g.id.isEmpty || s.communityById(g.id) == null) return;
        Navigator.pushNamed(
          context,
          AppRoutes.group,
          arguments: GroupArgs(g.id),
        );
      },
      onFollowToggle: (sp) {
        final id = sp.userId;
        if (id != null && s.users.containsKey(id)) s.toggleFollow(id);
      },
    );
  }
}

// ---------------------------------------------------------------- profile

class _ProfileBody extends StatelessWidget {
  const _ProfileBody({
    required this.handle,
    required this.isTab,
    this.reselect,
  });
  final Listenable? reselect;
  final String? handle;
  final bool isTab;

  @override
  Widget build(BuildContext context) {
    final s = ForumScope.of(context);
    final profile = handle == null ? s.me : userByHandle(s, handle!);
    if (profile == null)
      return const Scaffold(body: Center(child: Text('该资料不存在')));
    final u = profile;
    final mine = u.isMe;
    final posts = s.postsBy(u.id);
    List<Reply> loadReplies() {
      // Resolve each parent just once on demand. Check actual authorized
      // object membership, even if a reply has a mismatched classId.
      final visibleParents = <String, Set<Reply>>{};
      return s.replies.reversed
          .where(
            (r) =>
                r.authorId == u.id &&
                visibleParents
                    .putIfAbsent(r.postId, () {
                      final parent = s.postById(r.postId);
                      return parent == null
                          ? <Reply>{}
                          : s.repliesTo(parent).toSet();
                    })
                    .contains(r),
          )
          .toList(growable: false);
    }

    return XProfilePage(
      reselect: reselect,
      name: u.name,
      userId: u.id,
      handle: u.id,
      bio: u.bio,
      joined: '2026年12月',
      following: mine ? s.following.length : 0,
      followers: 0,
      followingAvailable: mine,
      followersAvailable: false,
      verified: u.verified,
      isMe: mine,
      isFollowing: s.isFollowing(u.id),
      canFollow: s.allowsCampusAction(CampusAction.follow),
      avatarGlyph: glyphIcon(u.glyph),
      avatarFile: u.avatarPath,
      bannerFile: u.bannerPath,
      posts: ProfileRows<Post>(
        () => posts,
        (p) => p.id,
        (p) => toSp(s, p),
        hasMedia: (p) => p.hasMedia,
      ),
      replies: ProfileRows<Reply>(
        loadReplies,
        (r) => r.id,
        (r) => toSpReply(s, r),
      ),
      likes: mine
          ? ProfileRows<Post>(
              () => s.posts
                  .where(
                    (p) =>
                        p.liked &&
                        !s.hidden.contains(p.id) &&
                        s.canReadCampusPost(p),
                  )
                  .toList(growable: false),
              (p) => p.id,
              (p) => toSp(s, p),
            )
          : const [],
      postBuilder: (ctx, sp) => spPostTile(ctx, s, sp),
      onBack: isTab ? null : () => Navigator.maybePop(context),
      onSearch: () => Navigator.pushNamed(context, AppRoutes.search),
      onMore: () => Navigator.pushNamed(context, AppRoutes.settings),
      onEditProfile: mine ? () => _editLocalProfile(context, s) : null,
      onMessageTap: !mine && ForumStore.seedUsers.containsKey(u.id)
          ? () => DirectMessages.open(context, peerId: u.id)
          : null,
      onFollowToggle:
          s.isFollowing(u.id) || s.allowsCampusAction(CampusAction.follow)
          ? () => s.toggleFollow(u.id)
          : null,
      onFollowingTap: mine
          ? () => _openFollow(context, s, FollowTab.following)
          : null,
      onFollowersTap: mine
          ? () => _openFollow(context, s, FollowTab.followers)
          : null,
      onPostTap: (sp) => PostDetailScreen.open(context, sp.id),
    );
  }
}

Future<void> _editLocalProfile(BuildContext context, ForumStore s) async {
  await Navigator.of(context).push(
    ForumMaterialPageRoute<void>(builder: (_) => LocalProfileEditor(store: s)),
  );
}

void _openFollow(BuildContext context, ForumStore s, FollowTab tab) {
  Navigator.of(context).push(
    ForumMaterialPageRoute<void>(
      builder: (ctx) => ListenableBuilder(
        listenable: s,
        builder: (ctx, _) => FollowListsPage(
          ownerName: s.me.name,
          ownerHandle: s.me.id,
          followers: const [],
          followersAvailable: false,
          onDiscover: () => Navigator.pushNamed(ctx, AppRoutes.search),
          following: [
            for (final id in s.following)
              if (s.users[id] != null) toFollowUser(s, s.users[id]!),
          ],
          initialTab: tab,
          onToggleFollow: (fu) => s.setFollowing(fu.id, !fu.isFollowing),
          onOpenProfile: (fu) => Navigator.pushNamed(
            ctx,
            AppRoutes.profile,
            arguments: ProfileArgs(handle: fu.id),
          ),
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
    final nav = Navigator.of(context);
    final shell = HomeShell.maybeOf(context);
    void go(String route, [Object? args]) {
      nav.pushNamed(route, arguments: args);
    }

    return XHomeDrawer(
      onDismissThen: shell?.runAfterDrawerClose,
      onSelectDestination: shell == null
          ? null
          : (destination) {
              shell.selectFromDrawer(switch (destination) {
                XDrawerDestination.profile => HomeShell.profile,
                XDrawerDestination.bookmarks => HomeShell.bookmarks,
              });
            },
      // The constrained header relocates exactly the same existing shortcut
      // to the drawer's visible account row, not another page or long list.
      onAppearanceShortcut:
          XHomeHeader.appearanceInDrawer(
            context,
            MediaQuery.sizeOf(context).width,
          )
          ? () => XHomeHeader.openAppearance(nav)
          : null,
      displayName: s.me.name,
      handle: s.me.handle,
      followingCount: s.following.length,
      followersCount: null,
      avatar: const _Avatar(size: 40),
      onProfileTap: () {
        onSelectTab(HomeShell.profile);
      },
      onProfile: () {
        onSelectTab(HomeShell.profile);
      },
      onBookmarks: () {
        onSelectTab(HomeShell.bookmarks);
      },
      onGroups: () => go(AppRoutes.groups),
      onCreateGroup: () => go(AppRoutes.groupEdit),
      onJoinGroup: () => go(AppRoutes.groupDiscover),
      onFollowingTap: () {
        _openFollow(nav.context, s, FollowTab.following);
      },
      onFollowersTap: () {
        _openFollow(nav.context, s, FollowTab.followers);
      },
      onFollowingFeed:
          shell?.openFollowingFeed ??
          () => _openFollow(nav.context, s, FollowTab.following),
      extraItems: [
        XDrawerItem(
          icon: Icons.chat_bubble_outline,
          label: '私聊',
          onTap: () => DirectMessages.open(nav.context),
        ),
        XDrawerItem(
          icon: Icons.settings_outlined,
          label: '设置',
          onTap: () => go(AppRoutes.settings),
        ),
      ],
      onAbout: () {
        nav.push(
          ForumMaterialPageRoute<void>(builder: (_) => const AboutForumPage()),
        );
      },
    );
  }
}

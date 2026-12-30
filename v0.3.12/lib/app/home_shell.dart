import 'package:tweaxy/widgets/motion/motion_frame_audit.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:flutter/material.dart';

import 'package:tweaxy/app/slots.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/page_return.dart'
    show ForumNativeReturnBackdrop;
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/compose_portal.dart';
import 'package:tweaxy/theme/x_theme.dart';

/// Root after the splash: 4 tabs kept alive in an IndexedStack
/// (首页 / 搜索 / 收藏 / 我的), X-style.
///
/// - Re-tapping the current tab (or tapping the 人 mark on Home) fires
///   [TabReselect] so that tab scrolls to top / refreshes, like X.
/// - Back button on a non-home tab returns to 首页; on 首页 it leaves the app.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  static const int home = 0, search = 1, bookmarks = 2, profile = 3;

  /// Lets descendants switch tabs (e.g. drawer → 我的).
  static HomeShellState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<HomeShellState>();

  @override
  State<HomeShell> createState() => HomeShellState();
}

class HomeShellState extends State<HomeShell> with TickerProviderStateMixin {
  int _index = HomeShell.home;
  int _builtIndex = HomeShell.home;
  late final AnimationController _arrival;
  late final AnimationController _navProgress;
  List<double> _navFrom = const [1, 0, 0, 0];
  final ShellBackRegistry _back = ShellBackRegistry();

  List<double> _paintedNavWeights() {
    final t = SceneMotion.glide.transform(_navProgress.value.clamp(0.0, 1.0));
    return List<double>.generate(4, (i) {
      final target = i == _index ? 1.0 : 0.0;
      return _navFrom[i] + (target - _navFrom[i]) * t;
    }, growable: false);
  }

  Animation<Offset> _arrivalOffset = const AlwaysStoppedAnimation(Offset.zero);
  bool _reduce = false;
  bool _quick = false;
  bool _drawerRequested = false;
  Object? _drawerSurface;
  VoidCallback? _drawerAction;
  int? _drawerSelectionOrigin;
  // Native Scaffold's callback reports start of the fling, not the actual
  // end of the surface. Keep input and media gated until it is dismissed.
  bool get _drawerOpen => _drawerRequested || _drawerSurface != null;
  bool _returning = false;
  final Map<int, Widget> _pages = {};
  // Stable widget configuration for unrelated retained destinations, not a
  // cache of data or rendered screens. Changed store, selection or actual
  // route/drawer activity always produces a fresh wrapper.
  final _retained =
      <
        int,
        ({
          ForumStore store,
          bool selected,
          bool active,
          bool observeCovered,
          Widget surface,
        })
      >{};
  final Set<int> _visited = {HomeShell.home};
  final List<TabReselect> _reselect = List<TabReselect>.generate(
    4,
    (_) => TabReselect(),
  );
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  int get index => _index;

  @override
  void initState() {
    super.initState();
    // Create the inert controller while the element is active. A user who
    // never switches tabs can leave/reset the app without a dispose-time
    // ticker creation or ancestor lookup on a deactivated element.
    _arrival = AnimationController(
      vsync: this,
      duration: SceneMotion.arrival,
      value: 1,
    );
    _navProgress = AnimationController(
      vsync: this,
      duration: SceneMotion.tab,
      value: 1,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
    final style = AppearanceScope.maybeOf(context)?.motion ?? MotionStyle.vivid;
    _quick = style == MotionStyle.quick;
    _navProgress.duration = style.glide;
    _arrival.duration = _quick
        ? const Duration(milliseconds: 145)
        : SceneMotion.arrival;
    if (_reduce || !(ModalRoute.isCurrentOf(context) ?? true))
      _settleNavigation();
  }

  void _settleNavigation() {
    _navProgress.stop();
    _navProgress.value = 1;
    // Don't leave a half-arrived surface drifting underneath a route, menu
    // or system animation opt-out. No pending paint after it is covered.
    _arrival.stop();
    _arrival.value = 1;
  }

  void _drop(int i, List<double> weights) {
    if (!mounted || _drawerOpen || ModalRoute.isCurrentOf(context) == false)
      return;
    if (i != _index) {
      _select(i, weights);
      return;
    }
    // Releasing in the current slot snaps back without triggering refresh.
    setState(() => _navFrom = weights);
    if (_reduce) {
      _navProgress.value = 1;
    } else {
      _navProgress.forward(from: 0);
    }
  }

  void select(int i) => _select(i, null);

  void _select(
    int i,
    List<double>? drag, {
    bool returning = false,
    bool instant = false,
  }) {
    if (i < 0 || i >= _reselect.length) return;
    if (i == _index) {
      _arrival.stop();
      _arrival.value = 1;
      _reselect[i].fire();
      return;
    }
    // A committed composer may still be retracting over this real new
    // destination. Yield its paint, never its native route lifecycle.
    ComposePortal.yieldAcknowledgedReturn(context);
    LocalReceipt.clear(context);
    // Selection and the authoritative active-tab gate change immediately.
    // Only the incoming page is painted; no crossfade/saveLayer, old page
    // duplication, queued transitions, or delayed hit targets/video gates.
    final direction = i > _index ? 1.0 : -1.0;
    final weights = drag ?? _paintedNavWeights();
    _navProgress.stop();
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    _arrival.stop();
    final animate = !instant && !_reduce && !_drawerOpen;
    // Switching a major destination already has visual feedback. Do not
    // vibrate the phone on ordinary navigation or scale its bar.
    setState(() {
      _index = i;
      _returning = returning && animate;
      _navFrom = weights;
      _visited.add(i);
      _arrivalOffset = animate
          ? _arrival
                .drive(CurveTween(curve: SceneMotion.glide))
                .drive(
                  Tween(
                    begin: Offset(
                      direction *
                          (_returning
                              ? (_quick ? .07 : .135)
                              : (_quick ? .025 : .075)),
                      0,
                    ),
                    end: Offset.zero,
                  ),
                )
          : const AlwaysStoppedAnimation(Offset.zero);
    });
    if (animate) {
      _navProgress.forward(from: 0);
      _arrival.duration = _returning
          ? Duration(milliseconds: _quick ? 120 : 185)
          : _quick
          ? const Duration(milliseconds: 145)
          : SceneMotion.arrival;
      _arrival.forward(from: 0);
    } else {
      _navProgress.value = 1;
      _arrival.value = 1;
    }
  }

  void openFollowingFeed() {
    if (!mounted) return;
    if (_index != HomeShell.home) select(HomeShell.home);
    _reselect[HomeShell.home].fire(channel: '正在关注');
  }

  void openDrawer() => _scaffoldKey.currentState?.openDrawer();

  /// A pure retained-tab destination shares the native drawer's real reveal.
  /// Select it on the actual tap, not after 300ms of panel motion plus a
  /// second arrival. The panel still owns focus/pointer/semantics until its
  /// real disposal. A second Back can restore the exact prior destination.
  void selectFromDrawer(int index) {
    if (!mounted ||
        index < 0 ||
        index >= _reselect.length ||
        _drawerAction != null ||
        _drawerSelectionOrigin != null)
      return;
    final shell = _scaffoldKey.currentState;
    if (!_drawerOpen && !(shell?.isDrawerOpen ?? false)) {
      select(index);
      return;
    }
    if (index == _index) {
      // A same-tab reselect may scroll the reading surface. Leave that real
      // scroll command pending until the user completes the drawer action.
      runAfterDrawerClose(() => select(index));
      return;
    }
    _drawerSelectionOrigin = _index;
    _select(index, null, instant: true);
    shell?.closeDrawer();
  }

  void _cancelDrawerPending() {
    _drawerAction = null;
    final origin = _drawerSelectionOrigin;
    _drawerSelectionOrigin = null;
    if (origin != null && origin != _index)
      _select(origin, null, instant: true);
  }

  // DrawerController's LocalHistoryEntry may finish maybePop immediately
  // while its shadow/panel is still moving. Don't start a competing route.
  void runAfterDrawerClose(VoidCallback action) {
    if (!mounted || _drawerAction != null || _drawerSelectionOrigin != null)
      return;
    final shell = _scaffoldKey.currentState;
    if (!_drawerOpen && !(shell?.isDrawerOpen ?? false)) {
      action();
      return;
    }
    _drawerAction = action;
    shell?.closeDrawer();
  }

  void _drawerChanged(bool open) {
    if (_drawerRequested == open) return;
    if (open) {
      _cancelDrawerPending();
      _settleNavigation();
    }
    setState(() => _drawerRequested = open);
  }

  void _drawerMounted(Object surface) {
    if (!mounted || identical(_drawerSurface, surface)) return;
    _settleNavigation();
    setState(() => _drawerSurface = surface);
  }

  void _drawerDismissed(Object surface) {
    if (!mounted || !identical(_drawerSurface, surface)) return;
    setState(() => _drawerSurface = null);
    if (_drawerRequested) return;
    final selectedOrigin = _drawerSelectionOrigin;
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (selectedOrigin != null) {
      // The selected destination is already painted. Removing the native
      // panel only restores the normal active gate; never replay its entry.
      if (!current) {
        _cancelDrawerPending();
      } else {
        _drawerSelectionOrigin = null;
      }
      return;
    }
    final action = _drawerAction;
    _drawerAction = null;
    if (action != null && current) action();
  }

  @override
  void dispose() {
    _drawerAction = null;
    _drawerSelectionOrigin = null;
    _arrival.dispose();
    _navProgress.dispose();
    for (final r in _reselect) {
      r.dispose();
    }
    super.dispose();
  }

  Widget _page(int i) => _pages.putIfAbsent(i, () {
    final nav = Slots.bottomNav(context, currentIndex: i, onTap: select);
    return switch (i) {
      HomeShell.home => Slots.homeTab(
        context,
        reselect: _reselect[i],
        onOpenDrawer: openDrawer,
        bottomNav: nav,
        onSelectTab: select,
      ),
      HomeShell.search => Slots.searchTab(
        context,
        reselect: _reselect[i],
        onOpenDrawer: openDrawer,
        bottomNav: nav,
      ),
      HomeShell.bookmarks => Slots.bookmarksTab(
        context,
        reselect: _reselect[i],
        onOpenDrawer: openDrawer,
        bottomNav: nav,
      ),
      _ => Slots.profileTab(
        context,
        reselect: _reselect[i],
        onOpenDrawer: openDrawer,
        bottomNav: nav,
      ),
    };
  });

  Widget _retainedDestination(
    int index,
    ForumStore store,
    bool routeCurrent,
    bool nativeUnderlay,
  ) {
    final selected = index == _index;
    final active = selected && !_drawerOpen && routeCurrent && !nativeUnderlay;
    // The native drawer has a translucent/moving edge, so its selected
    // underlay is genuinely visible. Observe only data there; keep the real
    // interaction, focus, semantics and media gates inactive until dismissal.
    final observeCovered =
        selected && ((_drawerOpen && routeCurrent) || nativeUnderlay);
    final previous = _retained[index];
    if (previous != null &&
        identical(previous.store, store) &&
        previous.selected == selected &&
        previous.active == active &&
        previous.observeCovered == observeCovered) {
      return previous.surface;
    }
    final surface = HeroMode(
      key: ValueKey('tab-$index'),
      enabled: selected,
      child: TickerMode(
        enabled: active,
        child: ExcludeFocus(
          excluding: !active,
          child: ExcludeSemantics(
            excluding: !active,
            child: IgnorePointer(
              ignoring: !active,
              child: RetainedForumScope(
                store: store,
                active: active,
                observeCovered: observeCovered,
                child: _page(index),
              ),
            ),
          ),
        ),
      ),
    );
    _retained[index] = (
      store: store,
      selected: selected,
      active: active,
      observeCovered: observeCovered,
      surface: surface,
    );
    return surface;
  }

  @override
  Widget build(BuildContext context) {
    if (_builtIndex != _index) {
      _builtIndex = _index;
      MotionFrameAudit.mark(NavigationFrame.tab);
    }
    final store = ForumScope.read(context);
    final routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
    final drawer = Slots.drawer(context, onSelectTab: select);
    return ShellNavMotion(
      retainedDestinations: true,
      progress: _navProgress,
      from: _navFrom,
      selected: _index,
      keyboardInset: MediaQuery.viewInsetsOf(context).bottom,
      back: _back,
      returning: _returning,
      onDrop: _drop,
      arrival: _reduce
          ? const AlwaysStoppedAnimation(Offset.zero)
          : _arrivalOffset,
      child: PopScope(
        canPop: _index == HomeShell.home && !_drawerOpen,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          // A non-home tab vetoes route pop. Let the visible native drawer
          // consume that back before either the search mode or tab changes.
          final shell = _scaffoldKey.currentState;
          if (_drawerOpen || (shell?.isDrawerOpen ?? false)) {
            // A real second Back can cancel a chosen destination while the
            // existing panel is still closing. It must not exit or jump tabs.
            _cancelDrawerPending();
            shell?.closeDrawer();
            return;
          }
          if (_index != HomeShell.home) {
            if (_index == HomeShell.search && _back.handleSearchBack()) return;
            _select(HomeShell.home, null, returning: true);
          }
        },
        child: Scaffold(
          key: _scaffoldKey,
          backgroundColor: CampusPalette.of(context).canvas,
          drawer: drawer == null
              ? null
              : _ShellDrawerLifetime(
                  key: const Key('shell-drawer-surface'),
                  onMounted: _drawerMounted,
                  onDismissed: _drawerDismissed,
                  child: drawer,
                ),
          drawerEdgeDragWidth: 24,
          drawerEnableOpenDragGesture:
              (Directionality.of(context) == TextDirection.ltr
                  ? MediaQuery.systemGestureInsetsOf(context).left
                  : MediaQuery.systemGestureInsetsOf(context).right) ==
              0,
          onDrawerChanged: _drawerChanged,
          // Construct only pages the user visits. Keep those elements mounted;
          // don't eagerly map/search/profile all stored content on every like.
          // Content/controls respect landscape side cutouts. Keep the
          // real full-bleed Scaffold paper and the existing top/bottom chrome
          // ownership: this is not a global media or route letterbox.
          body: SafeArea(
            top: false,
            bottom: false,
            // Preview visibility affects data/interaction gates only. Keep the
            // Scaffold, drawer and navigation coordinator out of this update.
            child: Builder(
              builder: (context) {
                final nativeUnderlay = ForumNativeReturnBackdrop.visibleOf(
                  context,
                );
                return IndexedStack(
                  index: _index,
                  children: [
                    for (var i = 0; i < 4; i++)
                      if (!_visited.contains(i))
                        const SizedBox.shrink()
                      else
                        _retainedDestination(
                          i,
                          store,
                          routeCurrent,
                          nativeUnderlay,
                        ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Flutter's actual DrawerController mounts the drawer child for every
/// live (including partial) gesture frame; it stops mounting the child only
/// at isDismissed. This lifetime reports that real endpoint, not a timer.
class _ShellDrawerLifetime extends StatefulWidget {
  const _ShellDrawerLifetime({
    super.key,
    required this.onMounted,
    required this.onDismissed,
    required this.child,
  });
  final ValueChanged<Object> onMounted, onDismissed;
  final Widget child;
  @override
  State<_ShellDrawerLifetime> createState() => _ShellDrawerLifetimeState();
}

class _ShellDrawerLifetimeState extends State<_ShellDrawerLifetime> {
  final _surface = Object();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onMounted(_surface);
    });
  }

  @override
  void dispose() {
    final callback = widget.onDismissed;
    final surface = _surface;
    WidgetsBinding.instance.addPostFrameCallback((_) => callback(surface));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Fired when the user taps the already-selected tab.
/// Listen with `reselect.addListener(() => controller.animateTo(0, ...))`.
class TabReselect extends ChangeNotifier {
  String? _channel;
  String? get channel => _channel;
  void fire({String? channel}) {
    _channel = channel;
    try {
      notifyListeners();
    } finally {
      _channel = null;
    }
  }
}

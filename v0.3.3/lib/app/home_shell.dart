import 'package:flutter/material.dart';

import 'package:tweaxy/app/slots.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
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
  late final AnimationController _arrival;
  late final AnimationController _navProgress;
  List<double> _navFrom = const [1, 0, 0, 0];
  final ShellBackRegistry _back = ShellBackRegistry();

  List<double> _paintedNavWeights() {
    final t = SceneMotion.snap.transform(_navProgress.value.clamp(0.0, 1.0));
    return List<double>.generate(4, (i) {
      final target = i == _index ? 1.0 : 0.0;
      return _navFrom[i] + (target - _navFrom[i]) * t;
    }, growable: false);
  }

  Animation<Offset> _arrivalOffset = const AlwaysStoppedAnimation(Offset.zero);
  bool _reduce = false;
  bool _drawerOpen = false;
  final Map<int, Widget> _pages = {};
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
    if (_reduce || !(ModalRoute.isCurrentOf(context) ?? true)) {
      _navProgress.stop();
      _navProgress.value = 1;
      // Don't leave a half-arrived surface drifting underneath a route or a
      // system animation opt-out. Input stays live at the final destination.
      if (_arrival.isAnimating) {
        _arrival.stop();
        _arrival.value = 1;
      }
    }
  }

  void select(int i) {
    if (i < 0 || i >= _reselect.length) return;
    if (i == _index) {
      _arrival.stop();
      _arrival.value = 1;
      _reselect[i].fire();
      return;
    }
    LocalReceipt.clear(context);
    // Selection and the authoritative active-tab gate change immediately.
    // Only the incoming page is painted; no crossfade/saveLayer, old page
    // duplication, queued transitions, or delayed hit targets/video gates.
    final direction = i > _index ? 1.0 : -1.0;
    final weights = _paintedNavWeights();
    _navProgress.stop();
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    _arrival.stop();
    final animate = !_reduce && !_drawerOpen;
    // Switching a major destination already has visual feedback. Do not
    // vibrate the phone on ordinary navigation or scale its bar.
    setState(() {
      _index = i;
      _navFrom = weights;
      _visited.add(i);
      _arrivalOffset = animate
          ? _arrival
                .drive(CurveTween(curve: SceneMotion.snap))
                .drive(
                  Tween(begin: Offset(direction * .0125, 0), end: Offset.zero),
                )
          : const AlwaysStoppedAnimation(Offset.zero);
    });
    if (animate) {
      _navProgress.forward(from: 0);
      _arrival.forward(from: 0);
    } else {
      _navProgress.value = 1;
      _arrival.value = 1;
    }
  }

  void openDrawer() => _scaffoldKey.currentState?.openDrawer();

  @override
  void dispose() {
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

  @override
  Widget build(BuildContext context) {
    final store = ForumScope.read(context);
    final routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
    return ShellNavMotion(
      progress: _navProgress,
      from: _navFrom,
      selected: _index,
      keyboardInset: MediaQuery.viewInsetsOf(context).bottom,
      back: _back,
      arrival: _reduce
          ? const AlwaysStoppedAnimation(Offset.zero)
          : _arrivalOffset,
      child: PopScope(
        canPop: _index == HomeShell.home,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          // A non-home tab vetoes route pop. Let the visible native drawer
          // consume that back before either the search mode or tab changes.
          final shell = _scaffoldKey.currentState;
          if (_drawerOpen || (shell?.isDrawerOpen ?? false)) {
            shell?.closeDrawer();
            return;
          }
          if (_index != HomeShell.home) {
            if (_index == HomeShell.search && _back.handleSearchBack()) return;
            select(HomeShell.home);
          }
        },
        child: Scaffold(
          key: _scaffoldKey,
          backgroundColor: CampusPalette.of(context).background,
          drawer: Slots.drawer(context, onSelectTab: select),
          drawerEdgeDragWidth: 24,
          drawerEnableOpenDragGesture:
              MediaQuery.systemGestureInsetsOf(context).left == 0,
          onDrawerChanged: (open) {
            if (_drawerOpen != open) setState(() => _drawerOpen = open);
          },
          // Construct only pages the user visits. Keep those elements mounted;
          // don't eagerly map/search/profile all stored content on every like.
          body: IndexedStack(
            index: _index,
            children: [
              for (var i = 0; i < 4; i++)
                if (!_visited.contains(i))
                  const SizedBox.shrink()
                else
                  HeroMode(
                    key: ValueKey('tab-$i'),
                    enabled: i == _index,
                    child: TickerMode(
                      enabled: i == _index && !_drawerOpen && routeCurrent,
                      child: ExcludeFocus(
                        excluding: i != _index || _drawerOpen || !routeCurrent,
                        child: ExcludeSemantics(
                          excluding:
                              i != _index || _drawerOpen || !routeCurrent,
                          child: RetainedForumScope(
                            store: store,
                            active: i == _index && !_drawerOpen && routeCurrent,
                            child: _page(i),
                          ),
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fired when the user taps the already-selected tab.
/// Listen with `reselect.addListener(() => controller.animateTo(0, ...))`.
class TabReselect extends ChangeNotifier {
  void fire() => notifyListeners();
}

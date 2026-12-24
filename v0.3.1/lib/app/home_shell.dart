import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:tweaxy/app/slots.dart';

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

class HomeShellState extends State<HomeShell> {
  int _index = HomeShell.home;
  final List<TabReselect> _reselect = List<TabReselect>.generate(4, (_) => TabReselect());
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  int get index => _index;

  void select(int i) {
    if (i == _index) {
      _reselect[i].fire();
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _index = i);
  }

  void openDrawer() => _scaffoldKey.currentState?.openDrawer();

  @override
  void dispose() {
    for (final r in _reselect) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nav = Slots.bottomNav(context, currentIndex: _index, onTap: select);
    final fab = Slots.fab(context, tabIndex: _index);

    return PopScope(
      canPop: _index == HomeShell.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _index = HomeShell.home);
      },
      child: Scaffold(
        key: _scaffoldKey,
        // The tab pages draw their own (scroll-aware) chrome; the shell only
        // hosts the drawer so it slides over everything incl. bottom nav.
        backgroundColor: Colors.black,
        drawer: Slots.drawer(context, onSelectTab: select),
        drawerEdgeDragWidth: 24,
        body: IndexedStack(
          index: _index,
          // 0.3.1: only the visible tab takes part in Hero flights (all four stay
          // alive, so the same post image could otherwise exist twice), and
          // offstage tabs don't tick animations.
          children: <Widget>[
            for (final e in <Widget>[
              Slots.homeTab(
                context,
                reselect: _reselect[0],
                onOpenDrawer: openDrawer,
                bottomNav: nav,
                fab: fab,
                onSelectTab: select,
              ),
              Slots.searchTab(
                context,
                reselect: _reselect[1],
                onOpenDrawer: openDrawer,
                bottomNav: nav,
              ),
              Slots.bookmarksTab(
                context,
                reselect: _reselect[2],
                onOpenDrawer: openDrawer,
                bottomNav: nav,
              ),
              Slots.profileTab(
                context,
                reselect: _reselect[3],
                onOpenDrawer: openDrawer,
                bottomNav: nav,
              ),
            ].asMap().entries)
              HeroMode(
                enabled: e.key == _index,
                child: TickerMode(enabled: e.key == _index, child: e.value),
              ),
          ],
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

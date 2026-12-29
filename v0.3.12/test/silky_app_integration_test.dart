import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/search_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('silky.integration');

  testWidgets('fast tab interruption changes selection immediately, '
      'retains mounted pages and honors in-flight reduce motion', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(396, 880);
    addTearDown(tester.view.reset);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? '{}' : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final store = ForumStore(channel: channel);
    await store.load();
    final reduce = ValueNotifier(false);
    addTearDown(reduce.dispose);
    const home = HomeShell();
    await tester.pumpWidget(
      ForumScope(
        store: store,
        child: MaterialApp(
          home: Builder(
            builder: (context) => ValueListenableBuilder<bool>(
              valueListenable: reduce,
              builder: (context, value, _) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: value),
                child: home,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final state = tester.state<HomeShellState>(find.byType(HomeShell));
    SlideTransition arrival(int index) => tester.widget<SlideTransition>(
      find.byKey(ValueKey('tab-arrival-$index'), skipOffstage: false),
    );
    expect(state.index, HomeShell.home);
    expect(arrival(HomeShell.home).position.value, Offset.zero);
    expect(find.byType(XSearchPage, skipOffstage: false), findsNothing);

    state.select(HomeShell.search);
    expect(state.index, HomeShell.search);
    await tester.pump();
    expect(find.byType(XSearchPage), findsOneWidget);
    expect(arrival(HomeShell.search).position.value.dx, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 35));
    final firstSearch = tester.state(find.byType(XSearchPage));

    // Interrupt the incoming animation before it settles, without queuing,
    // rebuilding the visited search state, or making both pages interactive.
    state.select(HomeShell.profile);
    expect(state.index, HomeShell.profile);
    await tester.pump();
    expect(find.byType(XProfilePage), findsOneWidget);
    expect(arrival(HomeShell.search).position.value, Offset.zero);
    expect(arrival(HomeShell.profile).position.value.dx, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 25));
    state.select(HomeShell.search);
    await tester.pump();
    expect(tester.state(find.byType(XSearchPage)), same(firstSearch));
    expect(arrival(HomeShell.search).position.value.dx, lessThan(0));

    reduce.value = true;
    await tester.pump();
    expect(arrival(HomeShell.search).position.value, Offset.zero);
    state.select(HomeShell.home);
    await tester.pump();
    expect(arrival(HomeShell.home).position.value, Offset.zero);
    final tabBar = tester.widget<XHomeTabBar>(find.byType(XHomeTabBar));
    expect(tabBar.controller!.animationDuration, Duration.zero);
    await tester.tap(find.text('全校').hitTestable().first);
    await tester.pump();
    expect(tabBar.controller!.index, ForumStore.tabs.indexOf('全校'));
    await tester.tap(find.text('本班').hitTestable().first);
    await tester.pump();
    expect(tabBar.controller!.index, ForumStore.tabs.indexOf('本班级'));
    expect(tester.takeException(), isNull);
    reduce.value = false;
    await tester.pumpAndSettle();
    final normal = tester.widget<XHomeTabBar>(find.byType(XHomeTabBar));
    // The home-only native channel tap is intentionally shorter; the
    // global SceneMotion.tab timing still governs unrelated transitions.
    // Reduction must still restore this actual nonzero home timing.
    expect(
      normal.controller!.animationDuration,
      const Duration(milliseconds: 220),
    );
    expect(normal.controller!.index, ForumStore.tabs.indexOf('本班级'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('save-error banner stays isolated and remains actionable after '
      'rapid reactions', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var fail = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'read') return '{}';
      if (call.method == 'save' && fail) {
        throw PlatformException(code: 'forced_failure');
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final store = ForumStore(channel: channel);
    await store.load();
    await tester.pumpWidget(ForumApp(store: store));
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    final shell = tester.state<HomeShellState>(find.byType(HomeShell));
    final post = store.postById('s1')!;
    fail = true;
    store.toggleLike(post);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(store.saveError, isNotNull);
    expect(find.text(store.saveError!), findsOneWidget);
    expect(
      tester.state<NavigatorState>(find.byType(Navigator)),
      same(navigator),
    );
    expect(tester.state<HomeShellState>(find.byType(HomeShell)), same(shell));
    fail = false;
    await tester.tap(find.text('重试').hitTestable().first);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(store.saveError, isNull);
    expect(find.text('重试'), findsNothing);
    expect(
      tester.state<NavigatorState>(find.byType(Navigator)),
      same(navigator),
    );
    expect(tester.state<HomeShellState>(find.byType(HomeShell)), same(shell));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/x_home_scaffold.dart';

class _PageProbe extends StatelessWidget {
  const _PageProbe({required this.dialog});
  final bool dialog;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const TextField(key: ValueKey('draft-field')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('返回'),
          ),
        ],
      ),
    ),
  );
}

void main() {
  testWidgets(
    'root scroll chrome translates at paint time; hidden navigation cannot be hit and FAB remains live',
    (t) async {
      final key = GlobalKey<XHomeScaffoldState>();
      var bodyBuilds = 0, navTaps = 0, fabTaps = 0;
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(400, 800),
              padding: EdgeInsets.only(top: 24, bottom: 20),
            ),
            child: XHomeScaffold(
              key: key,
              header: const Text('头部'),
              tabBar: const Text('频道'),
              bottomNav: TextButton(
                onPressed: () => navTaps++,
                child: const Text('导航'),
              ),
              fab: SizedBox.square(
                dimension: 56,
                child: TextButton(
                  onPressed: () => fabTaps++,
                  child: const Text('写'),
                ),
              ),
              body: (c, controller, padding) {
                bodyBuilds++;
                return ListView.builder(
                  controller: controller,
                  padding: padding,
                  itemExtent: 56,
                  itemCount: 150,
                  itemBuilder: (_, i) => Text('条目 $i'),
                );
              },
            ),
          ),
        ),
      );
      final base = bodyBuilds;
      final start = t.getTopLeft(find.text('写'));
      final scroll = t.widget<ListView>(find.byType(ListView)).controller!;
      expect(find.byType(BackdropFilter), findsNothing);
      scroll.jumpTo(200);
      await t.pump();
      await t.pumpAndSettle();
      expect(key.currentState!.progress.value, greaterThan(.95));
      expect(bodyBuilds, base);
      expect(
        t.getTopLeft(find.text('写')).dy - start.dy,
        closeTo(XScrollSpec.navHeight, .01),
      );
      await t.tap(find.text('写'));
      await t.pump();
      expect(fabTaps, 1);
      expect(navTaps, 0);
      scroll.jumpTo(0);
      await t.pumpAndSettle();
      expect(key.currentState!.progress.value, 0);
      await t.tap(find.text('导航'));
      await t.pump();
      expect(navTaps, 1);
    },
  );

  testWidgets('reduced motion keeps navigation pinned when scrolling', (
    t,
  ) async {
    final key = GlobalKey<XHomeScaffoldState>();
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: XHomeScaffold(
            key: key,
            header: const Text('头部'),
            bottomNav: const Text('导航'),
            body: (_, c, p) => ListView.builder(
              controller: c,
              padding: p,
              itemCount: 100,
              itemExtent: 70,
              itemBuilder: (_, i) => Text('条目 $i'),
            ),
          ),
        ),
      ),
    );
    final c = t.widget<ListView>(find.byType(ListView)).controller!;
    c.jumpTo(260);
    await t.pumpAndSettle();
    expect(key.currentState!.progress.value, 0);
    expect(key.currentState!.navProgress.value, 0);
  });

  for (final dialog in [false, true]) {
    testWidgets(
      'framework keeps ${dialog ? 'composer vertical' : 'detail horizontal'} route, pop result and focus',
      (t) async {
        final nav = GlobalKey<NavigatorState>();
        bool? result;
        await t.pumpWidget(
          MaterialApp(
            navigatorKey: nav,
            theme: buildXTheme().copyWith(platform: TargetPlatform.android),
            home: Builder(
              builder: (c) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () async {
                      result = await Navigator.of(c).push<bool>(
                        MaterialPageRoute<bool>(
                          fullscreenDialog: dialog,
                          builder: (_) => _PageProbe(dialog: dialog),
                        ),
                      );
                    },
                    child: const Text('打开'),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('打开'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 80));
        final r = ModalRoute.of(t.element(find.byType(_PageProbe)))!;
        expect(r.transitionDuration, SceneMotion.enter);
        expect(r.reverseTransitionDuration, SceneMotion.exit);
        final mid = t.getTopLeft(find.byType(_PageProbe));
        expect(dialog ? mid.dy : mid.dx, greaterThan(1));
        expect(dialog ? mid.dx : mid.dy, closeTo(0, .1));
        await t.pumpAndSettle();
        expect(t.getTopLeft(find.byType(_PageProbe)), Offset.zero);
        await t.showKeyboard(find.byKey(const ValueKey('draft-field')));
        await t.enterText(find.byKey(const ValueKey('draft-field')), '保留输入');
        expect(find.text('保留输入'), findsOneWidget);
        nav.currentState!.pop(true);
        await t.pumpAndSettle();
        expect(result, true);
        expect(find.text('打开'), findsOneWidget);
        expect(find.byType(_PageProbe), findsNothing);
      },
    );
  }

  testWidgets(
    'reduced motion route retains focus, form state and instant sheet style',
    (t) async {
      final reduce = ValueNotifier<bool>(true);
      addTearDown(reduce.dispose);
      final nav = GlobalKey<NavigatorState>();
      late BuildContext page;
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: buildXTheme().copyWith(platform: TargetPlatform.android),
          builder: (c, child) => ValueListenableBuilder<bool>(
            valueListenable: reduce,
            builder: (c, v, _) => MediaQuery(
              data: MediaQuery.of(c).copyWith(disableAnimations: v),
              child: child!,
            ),
          ),
          home: const Scaffold(),
        ),
      );
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (c) {
            page = c;
            return const _PageProbe(dialog: false);
          },
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 30));
      expect(t.getTopLeft(find.byType(_PageProbe)), Offset.zero);
      expect(SceneMotion.sheet(page).duration, Duration.zero);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '原草稿');
      final old = t.element(find.byType(TextField));
      reduce.value = false;
      await t.pump();
      expect(t.element(find.byType(TextField)), same(old));
      expect(find.text('原草稿'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      nav.currentState!.maybePop();
      await t.pumpAndSettle();
      expect(find.byType(_PageProbe), findsNothing);
    },
  );

  testWidgets(
    'the outgoing surface stays still with reduced motion and recedes during a normal push',
    (t) async {
      for (final reduced in [true, false]) {
        final nav = GlobalKey<NavigatorState>();
        await t.pumpWidget(
          MaterialApp(
            key: ValueKey(reduced),
            navigatorKey: nav,
            theme: buildXTheme().copyWith(platform: TargetPlatform.android),
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c).copyWith(disableAnimations: reduced),
              child: child!,
            ),
            home: const Scaffold(
              body: Center(child: Text('位置标记', key: Key('marker'))),
            ),
          ),
        );
        final marker = find.byKey(const Key('marker'), skipOffstage: false);
        final from = t.getCenter(marker);
        nav.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const _PageProbe(dialog: false),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 90));
        final delta = t.getCenter(marker).dx - from.dx;
        if (reduced) {
          expect(delta, closeTo(0, .1));
        } else {
          expect(delta, lessThan(-1));
          expect(delta.abs(), lessThan(800 * .095));
        }
        await t.pumpAndSettle();
        nav.currentState!.pop();
        await t.pumpAndSettle();
        expect(t.getCenter(marker), from);
      }
    },
  );

  testWidgets(
    'an Android edge drag cancels, then commits without replacing source route',
    (t) async {
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: buildXTheme().copyWith(platform: TargetPlatform.android),
          home: const Scaffold(body: Text('来源')),
        ),
      );
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const _PageProbe(dialog: false),
        ),
      );
      await t.pumpAndSettle();
      final g = await t.startGesture(const Offset(2, 200));
      await g.moveBy(const Offset(32, 0));
      await t.pump();
      await g.moveBy(const Offset(90, 0));
      await t.pump(const Duration(milliseconds: 60));
      await g.up();
      await t.pumpAndSettle();
      expect(find.byType(_PageProbe), findsOneWidget);
      final g2 = await t.startGesture(const Offset(2, 200));
      await g2.moveBy(const Offset(40, 0));
      await t.pump();
      await g2.moveBy(const Offset(550, 0));
      await t.pump(const Duration(milliseconds: 120));
      await g2.up();
      await t.pumpAndSettle();
      expect(find.byType(_PageProbe), findsNothing);
      expect(find.text('来源'), findsOneWidget);
    },
  );

  testWidgets(
    'short back drag reverses exactly, keeps the obscured surface parked, then settles',
    (t) async {
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: buildXTheme().copyWith(platform: TargetPlatform.android),
          home: const Scaffold(
            body: Align(
              alignment: Alignment.center,
              child: SizedBox(key: Key('depth-marker'), width: 20, height: 20),
            ),
          ),
        ),
      );
      final marker = find.byKey(const Key('depth-marker'), skipOffstage: false);
      final home = t.getCenter(marker);
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const _PageProbe(dialog: false),
        ),
      );
      await t.pumpAndSettle();
      final page = find.byType(_PageProbe);
      final g = await t.startGesture(const Offset(2, 200));
      await g.moveBy(const Offset(36, 0));
      await t.pump();
      final a = t.getTopLeft(page).dx;
      final behindA = t.getCenter(marker).dx;
      await g.moveBy(const Offset(105, 0));
      await t.pump(const Duration(milliseconds: 16));
      final b = t.getTopLeft(page).dx;
      final behindB = t.getCenter(marker).dx;
      expect(b - a, closeTo(20.64, .5));
      expect(behindB - behindA, closeTo(0, .1));
      await g.moveBy(const Offset(-52, 0));
      await t.pump(const Duration(milliseconds: 16));
      final reversed = t.getTopLeft(page).dx;
      expect(b - reversed, closeTo(10.4, .5));
      await t.pump(const Duration(milliseconds: 250));
      await g.up();
      await t.pump();
      expect(t.getTopLeft(page).dx, closeTo(reversed, .1));
      await t.pump(const Duration(milliseconds: 16));
      expect(t.getTopLeft(page).dx, lessThanOrEqualTo(reversed));
      await t.pumpAndSettle();
      expect(t.getTopLeft(page), Offset.zero);
      nav.currentState!.pop();
      await t.pumpAndSettle();
      expect(t.getCenter(marker), home);
    },
  );

  testWidgets(
    'button pop during entrance reverses from the exact current foreground and background',
    (t) async {
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: buildXTheme().copyWith(platform: TargetPlatform.android),
          home: const Scaffold(
            body: Center(
              child: SizedBox(key: Key('origin-marker'), width: 20, height: 20),
            ),
          ),
        ),
      );
      final marker = find.byKey(
        const Key('origin-marker'),
        skipOffstage: false,
      );
      final origin = t.getCenter(marker);
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const _PageProbe(dialog: false),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 95));
      final page = find.byType(_PageProbe);
      final mid = t.getTopLeft(page).dx;
      final covered = t.getCenter(marker);
      expect(mid, greaterThan(0));
      expect(mid, lessThan(800));
      nav.currentState!.pop();
      await t.pump();
      expect(t.getTopLeft(page).dx, closeTo(mid, .1));
      expect(t.getCenter(marker).dx, closeTo(covered.dx, .1));
      await t.pump(const Duration(milliseconds: 16));
      // 95ms is before the handoff. On a quick reversal the visible
      // predecessor moves back immediately while the successor is parked.
      expect(t.getTopLeft(page).dx, closeTo(mid, .1));
      expect(t.getCenter(marker).dx, greaterThan(covered.dx));
      await t.pumpAndSettle();
      expect(t.getCenter(marker), origin);
      expect(page, findsNothing);
    },
  );

  testWidgets(
    'navigation follows a drag, reverses immediately and can interrupt spring settle',
    (t) async {
      final key = GlobalKey<XHomeScaffoldState>();
      var builds = 0;
      await t.pumpWidget(
        MaterialApp(
          home: XHomeScaffold(
            key: key,
            header: const Text('头'),
            bottomNav: const Text('底栏'),
            body: (_, c, p) {
              builds++;
              return ListView.builder(
                controller: c,
                padding: p,
                itemCount: 100,
                itemExtent: 58,
                itemBuilder: (_, i) => Text('条目$i'),
              );
            },
          ),
        ),
      );
      final base = builds;
      final g = await t.startGesture(const Offset(300, 300));
      // First move clears the recognizer's touch slop; the next move covers
      // 70% of the remaining physical bar travel, leaving a real mid-state.
      const slopMove = 28.0;
      const midMove = (XScrollSpec.navHeight - slopMove) * .7;
      await g.moveBy(const Offset(0, -slopMove));
      await t.pump(const Duration(milliseconds: 16));
      await g.moveBy(const Offset(0, -midMove));
      await t.pump(const Duration(milliseconds: 16));
      final before = key.currentState!.navProgress.value;
      expect(before, greaterThan(0));
      expect(before, lessThan(1));
      await g.moveBy(const Offset(0, 10));
      await t.pump(const Duration(milliseconds: 16));
      final after = key.currentState!.navProgress.value;
      expect(before - after, closeTo(10 / XScrollSpec.navHeight, .05));
      expect(builds, base);
      await t.pump(const Duration(milliseconds: 250));
      await g.up();
      await t.pump();
      final released = key.currentState!.navProgress.value;
      expect(released, closeTo(after, .05));
      await t.pump(const Duration(milliseconds: 24));
      final spring = key.currentState!.navProgress.value;
      // Take over the spring with a new scroll and reverse toward the top.
      final g2 = await t.startGesture(const Offset(300, 300));
      await g2.moveBy(const Offset(0, 30));
      await t.pump();
      await g2.moveBy(const Offset(0, 8));
      await t.pump(const Duration(milliseconds: 12));
      expect(
        key.currentState!.navProgress.value,
        lessThanOrEqualTo(spring + .01),
      );
      await g2.up();
      await t.pumpAndSettle();
      expect(key.currentState!.navProgress.value, closeTo(0, .001));
      expect(builds, base);
    },
  );

  testWidgets(
    'long chrome drag does not rebuild focus or transform trees per frame',
    (t) async {
      final key = GlobalKey<XHomeScaffoldState>();
      var bodyBuilds = 0;
      await t.pumpWidget(
        MaterialApp(
          home: XHomeScaffold(
            key: key,
            header: TextButton(onPressed: () {}, child: const Text('header')),
            bottomNav: TextButton(onPressed: () {}, child: const Text('nav')),
            fab: SizedBox.square(
              dimension: 56,
              child: TextButton(onPressed: () {}, child: const Text('fab')),
            ),
            body: (_, c, p) {
              bodyBuilds++;
              return ListView.builder(
                controller: c,
                padding: p,
                itemCount: 200,
                itemExtent: 60,
                itemBuilder: (_, i) => Text('row$i'),
              );
            },
          ),
        ),
      );
      final base = bodyBuilds;
      final old = debugOnRebuildDirtyWidget;
      var transforms = 0, focus = 0, gate = 0, animationBuilders = 0;
      debugOnRebuildDirtyWidget = (e, rebuilt) {
        if (!rebuilt) return;
        final type = e.widget.runtimeType.toString();
        if (type == '_MotionTranslate') transforms++;
        if (type == '_HiddenChrome') gate++;
        if (type == 'Focus' ||
            type == 'ExcludeFocus' ||
            type == '_FocusInheritedScope')
          focus++;
        if (type == 'AnimatedBuilder') animationBuilders++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = old);
      final gesture = await t.startGesture(const Offset(300, 300));
      for (var i = 0; i < 120; i++) {
        await gesture.moveBy(const Offset(0, -18));
        await t.pump(const Duration(microseconds: 16667));
      }
      await gesture.up();
      await t.pumpAndSettle();
      expect(key.currentState!.navProgress.value, 1);
      expect(key.currentState!.progress.value, 1);
      expect(bodyBuilds, base);
      // Transforms are direct render listeners, gate widgets stay mounted.
      expect(transforms, 0);
      expect(gate, 0);
      expect(animationBuilders, 0);
      expect(focus, lessThan(20));
    },
  );

  testWidgets(
    'clear small upward reversal reveals a nearly hidden bar, tiny correction does not',
    (t) async {
      final key = GlobalKey<XHomeScaffoldState>();
      await t.pumpWidget(
        MaterialApp(
          home: XHomeScaffold(
            key: key,
            header: const Text('头'),
            bottomNav: const Text('底栏'),
            body: (_, c, p) => ListView.builder(
              controller: c,
              padding: p,
              itemCount: 100,
              itemExtent: 60,
              physics: const ClampingScrollPhysics(),
              itemBuilder: (_, i) => Text('row$i'),
            ),
          ),
        ),
      );
      final controller = t.widget<ListView>(find.byType(ListView)).controller!;
      controller.jumpTo(400);
      await t.pumpAndSettle();
      expect(key.currentState!.navProgress.value, 1);
      // Own gesture from a hidden bar. Reverse by just 9 px after the
      // recognizer's slop; stay on the hidden side of the midpoint.
      final tiny = await t.startGesture(const Offset(300, 250));
      await tiny.moveBy(const Offset(0, -24));
      await t.pump(const Duration(milliseconds: 20));
      await tiny.moveBy(const Offset(0, 9));
      await t.pump(const Duration(milliseconds: 20));
      final small = key.currentState!.navProgress.value;
      expect(small, greaterThan(.5));
      await t.pump(const Duration(milliseconds: 250));
      await tiny.up();
      await t.pumpAndSettle();
      expect(key.currentState!.navProgress.value, 1);

      final g = await t.startGesture(const Offset(300, 250));
      await g.moveBy(const Offset(0, -24));
      await t.pump(const Duration(milliseconds: 20));
      await g.moveBy(const Offset(0, 20));
      await t.pump(const Duration(milliseconds: 20));
      final deliberate = key.currentState!.navProgress.value;
      expect(deliberate, greaterThan(.5));
      expect(deliberate, lessThan(1));
      await t.pump(const Duration(milliseconds: 250));
      await g.up();
      await t.pumpAndSettle();
      expect(key.currentState!.navProgress.value, 0);
    },
  );

  testWidgets(
    'armed refresh releases into its resting position without jumping or rebuilding feed',
    (t) async {
      final gate = Completer<void>();
      var builds = 0, calls = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: XPullToRefresh(
              onRefresh: () {
                calls++;
                return gate.future;
              },
              child: Builder(
                builder: (_) {
                  builds++;
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: ClampingScrollPhysics(),
                    ),
                    children: List.generate(
                      30,
                      (i) => SizedBox(height: 70, child: Text('条目$i')),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      final base = builds;
      final g = await t.startGesture(const Offset(300, 45));
      for (var k = 0; k < 11; k++) {
        await g.moveBy(const Offset(0, 35));
        await t.pump(const Duration(milliseconds: 16));
      }
      final mark = find.byKey(const ValueKey('rdfz-pull-mark'));
      final before = t.getCenter(find.bySemanticsLabel('松手刷新')).dy;
      expect(t.getCenter(mark).dy, closeTo(before, .2));
      final originalMark = t.element(mark);
      await g.up();
      await t.pump();
      expect(calls, 1);
      final refreshing = find.bySemanticsLabel('正在刷新');
      expect(t.getCenter(refreshing).dy, closeTo(before, .2));
      await t.pump(const Duration(milliseconds: 90));
      final mid = t.getCenter(refreshing).dy;
      expect(mid, lessThan(before));
      // Real success now announces completion, not a second idle pull.
      // Verify the same mark and exact position through the interrupted spring.
      gate.complete();
      await t.pump();
      final completed = find.bySemanticsLabel('刷新完成');
      expect(completed, findsOneWidget);
      expect(t.getCenter(completed).dy, closeTo(mid, .2));
      expect(t.getCenter(mark).dy, closeTo(mid, .2));
      expect(t.element(mark), same(originalMark));
      expect(find.bySemanticsLabel('正在刷新'), findsNothing);
      await t.pumpAndSettle();
      expect(completed, findsNothing);
      expect(find.bySemanticsLabel('下拉刷新'), findsNothing);
      expect(calls, 1);
      expect(builds, base);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'pull to refresh paints a busy indicator and reduced motion completes without a spin ticker',
    (t) async {
      final gate = Completer<void>();
      int calls = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: XPullToRefresh(
                onRefresh: () {
                  calls++;
                  return gate.future;
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: ClampingScrollPhysics(),
                  ),
                  children: List.generate(
                    30,
                    (i) => SizedBox(height: 70, child: Text('条目$i')),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final g = await t.startGesture(const Offset(300, 45));
      for (var k = 0; k < 10; k++) {
        await g.moveBy(const Offset(0, 35));
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await t.pump();
      expect(calls, 1);
      expect(find.bySemanticsLabel('正在刷新'), findsOneWidget);
      await t.pumpAndSettle();
      gate.complete();
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('正在刷新'), findsNothing);
    },
  );
}

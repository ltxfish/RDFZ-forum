import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart';
import 'package:tweaxy/widgets/motion/pull_motion_scope.dart';

Future<void> _fixture(
  WidgetTester t,
  GlobalKey<XPullToRefreshState> key,
  Future<void> Function() refresh, {
  bool reduced = false,
  VoidCallback? buildFeed,
}) => t.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData.fromView(
          t.view,
        ).copyWith(disableAnimations: reduced),
        child: XPullToRefresh(
          key: key,
          onRefresh: refresh,
          topInset: 48,
          child: Builder(
            builder: (_) {
              buildFeed?.call();
              return ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: ClampingScrollPhysics(),
                ),
                padding: const EdgeInsets.only(top: 48),
                itemCount: 100,
                itemExtent: 70,
                itemBuilder: (_, i) => Text('post $i'),
              );
            },
          ),
        ),
      ),
    ),
  ),
);

Future<void> _move(
  WidgetTester t,
  TestGesture finger,
  int frames,
  double distance,
) async {
  for (var i = 0; i < frames; i++) {
    await finger.moveBy(Offset(0, distance));
    await t.pump(const Duration(milliseconds: 16));
  }
}

Future<TestGesture> _armedPull(
  WidgetTester t,
  GlobalKey<XPullToRefreshState> key,
) async {
  final finger = await t.startGesture(const Offset(300, 90));
  await _move(t, finger, 11, 35);
  expect(key.currentState!.armed, isTrue);
  expect(find.bySemanticsLabel('松手刷新'), findsOneWidget);
  return finger;
}

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      'real painted pull space, unchanged scroll offset and stable feed (reduced=$reduced)',
      (t) async {
        final key = GlobalKey<XPullToRefreshState>();
        var builds = 0;
        await _fixture(
          t,
          key,
          () async {},
          reduced: reduced,
          buildFeed: () => builds++,
        );
        final base = builds;
        final first = find.text('post 0');
        final origin = t.getRect(first);
        final mark = find.byKey(const ValueKey('rdfz-pull-mark'));
        final list = find.byType(ListView);
        final scope = PullMotionScope.maybeOf(t.element(list))!;
        final position = t
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        final finger = await t.startGesture(const Offset(300, 90));
        for (var i = 0; i < 11; i++) {
          await _move(t, finger, 1, 35);
          final pull = key.currentState!.pullDistance;
          expect(scope.value, closeTo(pull, .001));
          expect(
            t.getRect(first).top,
            closeTo(origin.top + pull - position.pixels, .5),
          );
          expect(position.pixels, closeTo(0, .5));
          expect(t.getCenter(mark).dy, closeTo(origin.top + pull / 2, .5));
          if (pull >= RefreshMotion.indicatorSize) {
            expect(t.getRect(mark).top, greaterThanOrEqualTo(origin.top));
            expect(
              t.getRect(mark).bottom,
              lessThanOrEqualTo(t.getRect(first).top),
            );
          }
        }
        await finger.cancel();
        await t.pumpAndSettle();
        expect(t.getRect(first).top, closeTo(origin.top, .5));
        expect(scope.value, 0);
        expect(position.pixels, closeTo(0, .5));
        expect(builds, base);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'subthreshold, armed reverse, and real pointer cancel never request refresh',
    (t) async {
      final key = GlobalKey<XPullToRefreshState>();
      var requests = 0, builds = 0;
      await _fixture(t, key, () async {
        requests++;
      }, buildFeed: () => builds++);
      final base = builds;
      final soft = await t.startGesture(const Offset(300, 90));
      await _move(t, soft, 4, 18);
      expect(key.currentState!.pullDistance, greaterThan(0));
      expect(key.currentState!.armed, isFalse);
      await soft.up();
      await t.pumpAndSettle();
      expect(key.currentState!.pullDistance, 0);
      expect(requests, 0);
      final reverse = await _armedPull(t, key);
      await _move(t, reverse, 7, -32);
      expect(key.currentState!.armed, isFalse);
      await reverse.up();
      await t.pumpAndSettle();
      expect(requests, 0);
      // Reset only the test list position, not the user's app state.
      final list = find.byType(ListView);
      final pos = t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      pos.jumpTo(0);
      await t.pumpAndSettle();
      expect(list, findsOneWidget);
      final cancel = await _armedPull(t, key);
      await cancel.cancel();
      await t.pumpAndSettle();
      expect(key.currentState!.pullDistance, 0);
      expect(requests, 0);
      expect(builds, base);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'threshold marks one real request; no second request or feed rebuild during pending',
    (t) async {
      final key = GlobalKey<XPullToRefreshState>();
      final gate = Completer<void>();
      var requests = 0, builds = 0;
      await _fixture(t, key, () {
        requests++;
        return gate.future;
      }, buildFeed: () => builds++);
      final base = builds;
      final finger = await _armedPull(t, key);
      expect(find.byKey(const ValueKey('rdfz-pull-mark')), findsOneWidget);
      await finger.up();
      await t.pump();
      expect(requests, 1);
      expect(key.currentState!.refreshing, isTrue);
      expect(find.bySemanticsLabel('正在刷新'), findsOneWidget);
      final again = await t.startGesture(const Offset(300, 90));
      await _move(t, again, 11, 35);
      await again.up();
      await t.pump();
      expect(requests, 1);
      // A long real request has a stable mark after the one bounded pulse.
      await t.pumpAndSettle();
      expect(key.currentState!.refreshing, isTrue);
      gate.complete();
      await t.pumpAndSettle();
      expect(requests, 1);
      expect(key.currentState!.refreshing, isFalse);
      expect(key.currentState!.pullDistance, 0);
      expect(builds, base);
    },
  );

  testWidgets(
    'failure returns to idle promptly and allows retry without unhandled async exception',
    (t) async {
      final key = GlobalKey<XPullToRefreshState>();
      var calls = 0;
      await _fixture(t, key, () async {
        calls++;
        if (calls == 1) throw StateError('local refresh failed');
      });
      final fail = await _armedPull(t, key);
      await fail.up();
      await t.pump();
      await t.pump(const Duration(milliseconds: 280));
      expect(find.text('刷新未完成，请重试'), findsOneWidget);
      expect(key.currentState!.refreshing, isFalse);
      await t.pumpAndSettle();
      expect(key.currentState!.pullDistance, 0);
      final retry = await _armedPull(t, key);
      await retry.up();
      await t.pumpAndSettle();
      expect(calls, 2);
      expect(key.currentState!.pullDistance, 0);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'reduced motion keeps one static cue while the real callback runs',
    (t) async {
      final key = GlobalKey<XPullToRefreshState>();
      final gate = Completer<void>();
      var calls = 0;
      await _fixture(t, key, () {
        calls++;
        return gate.future;
      }, reduced: true);
      final finger = await _armedPull(t, key);
      await finger.up();
      await t.pumpAndSettle();
      final fixed = t.getCenter(find.byKey(const ValueKey('rdfz-pull-mark')));
      await t.pump(const Duration(seconds: 1));
      expect(calls, 1);
      expect(key.currentState!.refreshing, isTrue);
      expect(t.getCenter(find.byKey(const ValueKey('rdfz-pull-mark'))), fixed);
      gate.complete();
      await t.pumpAndSettle();
      expect(key.currentState!.pullDistance, 0);
      expect(find.bySemanticsLabel('正在刷新'), findsNothing);
    },
  );
}

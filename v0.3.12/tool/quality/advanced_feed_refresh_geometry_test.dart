// This opt-in Flutter widget test lives in tool/quality, not test/.
// ignore_for_file: invalid_use_of_visible_for_testing_member
// This real-app test was added after the first recorded preview revealed the
// marker overlapped the top post. Verify actual space, not merely painter state.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart';
import 'advanced_test_support.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      'actual feed keeps header fixed and pulled mark off first post (${reduced ? 'reduced' : 'normal'})',
      (t) async {
        advancedViewport(t, reduced: reduced);
        await advancedCjk(t);
        const c = MethodChannel('campus.local');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          c,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(c, null));
        final s = ForumStore();
        await t.runAsync(s.load);
        final appearance = AppearanceController.memory();
        final boundary = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: ForumApp(store: s, appearance: appearance),
          ),
        );
        await qaSettle(t);
        final refresh = find.byType(XPullToRefresh).hitTestable().first;
        final state = t.state<XPullToRefreshState>(refresh);
        final mark = find.descendant(
          of: refresh,
          matching: find.byKey(const ValueKey('rdfz-pull-mark')),
        );
        expect(mark, findsOneWidget);
        final initialTile = find.byType(PostTile).hitTestable().first;
        final id = t.widget<PostTile>(initialTile).data.id;
        // Retain the same mounted Element during translation. Its center can
        // be clipped by the viewport/hit-test bounds while the card is moving.
        final tile = find.byWidgetPredicate(
          (w) => w is PostTile && w.data.id == id,
        );
        expect(tile, findsOneWidget);
        final initialRect = t.getRect(tile);
        final header = find.text('附中论坛').hitTestable().first;
        final headerRect = t.getRect(header);
        final list = find
            .descendant(
              of: refresh,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .hitTestable()
            .first;
        final position = t.state<ScrollableState>(list).position;
        expect(position.pixels, 0);
        final element = t.element(tile);
        var rebuilt = 0;
        final prior = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (e, _) {
          if (identical(e, element)) rebuilt++;
        };
        addTearDown(() => debugOnRebuildDirtyWidget = prior);
        final start = t.getCenter(list) - const Offset(0, 140);
        final g = await t.startGesture(start);
        for (int i = 0; i < 10; i++) {
          await g.moveBy(const Offset(0, 32));
          await t.pump(const Duration(milliseconds: 16));
        }
        expect(state.armed, isTrue);
        expectSameRect(
          headerRect,
          t.getRect(header),
          reason: 'pull does not move the header',
        );
        expect(
          t.getRect(tile).top,
          greaterThan(initialRect.top + 8),
          reason: 'actual list moves to make room',
        );
        expect(
          t.getRect(mark).bottom,
          lessThanOrEqualTo(t.getRect(tile).top + 1),
          reason: 'mark occupies actual gap, never covers first post',
        );
        expect(
          rebuilt,
          0,
          reason: 'paint-only pull may not rebuild existing post card',
        );
        await advancedShot(
          t,
          boundary,
          name: 'real-feed-pull-${reduced ? 'reduced' : 'normal'}',
        );
        await g.cancel();
        await qaSettle(t);
        expect(state.refreshing, isFalse);
        expect(state.pullDistance, closeTo(0, .1));
        expectSameRect(initialRect, t.getRect(tile));
        expectSameRect(headerRect, t.getRect(header));
        expect(rebuilt, 0);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        appearance.dispose();
        s.dispose();
      },
    );
  }
}

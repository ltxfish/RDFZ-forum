import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/visual/discovery.dart';
import '../tool/quality/advanced_test_support.dart';
import '../tool/quality/offline0312_native_predictive_card_actual_test.dart'
    show nativeBack;

void main() {
  const frame = Duration(microseconds: 8333);
  for (final reduced in [false, true]) {
    testWidgets('discovery to thread and back, motion off = $reduced', (
      t,
    ) async {
      advancedViewport(t, reduced: reduced);
      t.view.systemGestureInsets = const FakeViewPadding(left: 44, right: 44);
      const channel = MethodChannel('plus26.discovery');
      final m =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(
        channel,
        (c) async => c.method == 'read' ? '{}' : null,
      );
      addTearDown(() => m.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel);
      await store.load();
      final prefs = AppearanceController.memory()
        ..setMotion(reduced ? MotionStyle.off : MotionStyle.vivid);
      final post = store.posts.firstWhere((p) => p.id == 's2');
      await t.pumpWidget(ForumApp(store: store, appearance: prefs));
      await qaSettle(t);
      final home = t.state<HomeShellState>(find.byType(HomeShell));
      home.select(HomeShell.search);
      await qaSettle(t);
      final board = find
          .descendant(
            of: find.byType(DiscoveryPanel),
            matching: find.text(post.board),
          )
          .hitTestable();
      final body = find.descendant(
        of: find.byWidgetPredicate(
          (w) => w is PostTile && w.data.id == post.id,
        ),
        matching: find.text(post.body, findRichText: true),
      );
      await t.tap(board);
      await t.pump(frame);
      final turn = find.byKey(const Key('discovery-body-turn'));
      expect(
        t.widget<ForumPageTurn>(turn).page,
        reduced ? equals(1) : lessThan(1),
      );
      final first = t.getTopLeft(body.first);
      await t.pump(const Duration(milliseconds: 56));
      final middle = t.getTopLeft(body.first);
      await qaSettle(t);
      final settled = t.getTopLeft(body.hitTestable());
      if (reduced) {
        expect(first.dx, settled.dx);
      } else {
        expect(first.dx, greaterThan(middle.dx));
        expect(middle.dx, greaterThan(settled.dx));
      }
      await t.tap(body.hitTestable());
      await t.pump(frame);
      await t.pump(frame);
      final detail = find.byType(PostDetailScreen);
      // Plus27 switches the thread entrance to a centered cross-zoom.
      // The board keeps its horizontal turn and Back keeps its old release.
      final startRect = t.getRect(detail);
      await t.pump(const Duration(milliseconds: 60));
      final midRect = t.getRect(detail);
      await qaSettle(t);
      final original = t.getRect(detail);
      expect(original.left, 0);
      if (reduced) {
        expect(startRect, original);
        expect(midRect, original);
      } else {
        expect(startRect.width / original.width, inExclusiveRange(1.13, 1.151));
        expect(
          midRect.width,
          inExclusiveRange(original.width, startRect.width),
        );
        expect((startRect.center - original.center).distance, lessThan(.01));
        expect((midRect.center - original.center).distance, lessThan(.01));
      }
      if (!reduced) {
        for (final edge in [0, 1]) {
          expect(
            await nativeBack(
              t,
              'startBackGesture',
              progress: 0,
              edge: edge,
              y: .08,
            ),
            isTrue,
          );
          await nativeBack(
            t,
            'updateBackGestureProgress',
            progress: .5,
            edge: edge,
            y: .11,
          );
          await t.pump(frame);
          final held = t.getRect(detail);
          expect(held.width, lessThan(original.width));
          expect(held.center.dy, closeTo(original.center.dy, .01));
          for (final y in [.89, .23, .57]) {
            await nativeBack(
              t,
              'updateBackGestureProgress',
              progress: .5,
              edge: edge,
              y: y,
            );
            await t.pump(frame);
            expect(t.getRect(detail), held);
          }
          await nativeBack(t, 'cancelBackGesture');
          await qaSettle(t);
          expect(t.getRect(detail), original);
        }
      }
      await t.binding.handlePopRoute();
      await t.pump();
      if (!reduced) {
        await t.pump(const Duration(milliseconds: 55));
        expect(t.getTopLeft(detail).dx, inExclusiveRange(0, 48));
      }
      await qaSettle(t);
      expect(t.getTopLeft(body.hitTestable()), settled);
      await t.binding.handlePopRoute();
      await qaSettle(t);
      expect(board, findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      prefs.dispose();
      store.dispose();
    });
  }

  testWidgets(
    'reading surface paints before halfway and retraces an interrupted push',
    (t) async {
      final key = GlobalKey();
      Future<Color> sample(double page, {bool rtl = false}) async {
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: Stack(
              alignment: Alignment.topLeft,
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Color(0xff0000ff)),
                ForumPageTurn(
                  page: page,
                  cover: 0,
                  background: Colors.white,
                  rtl: rtl,
                  reading: true,
                  child: const RepaintBoundary(
                    child: ColoredBox(color: Color(0xffff0000)),
                  ),
                ),
              ],
            ),
          ),
        );
        return (await advancedShot(t, key)).at(const Offset(150, 150));
      }

      final a = await sample(.10);
      final b = await sample(.40);
      expect(a.r, greaterThan(.10));
      expect(b.r, greaterThan(a.r));
      expect(b.b, greaterThan(.1));
      expect(await sample(.10), a);
      expect(await sample(.10, rtl: true), a);
      expect((await sample(1)).r, 1);
      expect((await sample(0)).b, 1);
    },
  );

  test('a nested content change cannot be swallowed as a view increment', () {
    final s = ForumStore();
    final p = s.posts.first;
    final old = s.changeRevision;
    s.markViewed(p);
    expect(s.onlyViewChangedSince(old), isTrue);
    final before = s.changeRevision;
    var nested = false;
    s.addListener(() {
      if (nested) return;
      nested = true;
      s.posts.remove(p);
      s.notifyListeners();
    });
    s.markViewed(p);
    expect(nested, isTrue);
    expect(s.onlyViewChangedSince(before), isFalse);
    s.dispose();
  });
}

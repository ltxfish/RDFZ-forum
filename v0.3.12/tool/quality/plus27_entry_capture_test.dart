import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
import 'advanced_test_support.dart';

// Set CJK_FONT_DIR and RDFZ_ADVANCED_QA_DIR to save actual engine pixels.
// The 8,333 us clock is virtual. It does not measure device frame pacing.
void main() {
  const dt = Duration(microseconds: 8333);
  for (final spec in [
    (
      name: 'light',
      dark: false,
      narrow: false,
      reduced: false,
      style: MotionStyle.vivid,
    ),
    (
      name: 'dark',
      dark: true,
      narrow: false,
      reduced: false,
      style: MotionStyle.vivid,
    ),
    (
      name: 'quick',
      dark: false,
      narrow: false,
      reduced: false,
      style: MotionStyle.quick,
    ),
    (
      name: 'reduced',
      dark: false,
      narrow: false,
      reduced: true,
      style: MotionStyle.vivid,
    ),
    (
      name: 'off',
      dark: true,
      narrow: false,
      reduced: false,
      style: MotionStyle.off,
    ),
    (
      name: 'large',
      dark: false,
      narrow: true,
      reduced: false,
      style: MotionStyle.vivid,
    ),
  ]) {
    for (final id in ['s2', if (!spec.narrow) 's1']) {
      testWidgets('same thread from home and board ${spec.name} $id', (
        t,
      ) async {
        advancedViewport(t, narrow: spec.narrow, reduced: spec.reduced);
        t.view.display.refreshRate = 120;
        addTearDown(t.view.display.resetRefreshRate);
        t.view.systemGestureInsets = const FakeViewPadding(left: 44, right: 44);
        await advancedCjk(t);
        const channel = MethodChannel('qa.plus27.entry');
        final m =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        m.setMockMethodCallHandler(
          channel,
          (c) async => c.method == 'read' ? '{}' : null,
        );
        addTearDown(() => m.setMockMethodCallHandler(channel, null));
        final s = ForumStore(
          channel: channel,
          clock: () => DateTime.utc(2026, 12, 28, 4),
        );
        await s.load();
        final prefs = AppearanceController.memory(initialDark: spec.dark)
          ..setMotion(spec.style);
        final root = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(store: s, appearance: prefs),
          ),
        );
        await qaSettle(t);
        final home = t.state<HomeShellState>(find.byType(HomeShell));
        // The first layout can be offstage for Hero measurement. Keep the
        // root screenshot, but exclude that synthetic pose from the curve.
        final detail = find.byType(PostDetailScreen, skipOffstage: false);
        final still = spec.reduced || spec.style == MotionStyle.off;
        final screen =
            Offset.zero & (t.view.physicalSize / t.view.devicePixelRatio);
        final captures = Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null;
        late final List<double> homeWidths;

        final post = s.posts.firstWhere((p) => p.id == id);
        for (final source in ['home', 'board']) {
          final label = '${spec.name}-$id-$source';
          if (source == 'board') {
            home.select(HomeShell.search);
            await qaSettle(t);
            final board = find.descendant(
              of: find.byType(DiscoveryPanel),
              matching: find.text(post.board),
            );
            if (board.evaluate().isEmpty) {
              final lists = find
                  .byWidgetPredicate(
                    (w) =>
                        w is Scrollable &&
                        w.axisDirection == AxisDirection.down,
                  )
                  .hitTestable();
              await t.scrollUntilVisible(
                board,
                180,
                scrollable: lists.first,
                maxScrolls: 8,
              );
            }
            if (board.hitTestable().evaluate().isEmpty) {
              await t.ensureVisible(board.first);
            }
            await qaSettle(t);
            await t.tap(board.hitTestable().first);
            await qaSettle(t);
          }
          final tile = find.byWidgetPredicate(
            (w) => w is PostTile && w.data.id == id,
          );
          final body = find.descendant(
            of: tile,
            matching: find.text(post.body, findRichText: true),
          );
          if (body.hitTestable().evaluate().isEmpty) {
            if (tile.evaluate().isEmpty) {
              await t.scrollUntilVisible(
                tile,
                140,
                scrollable: find
                    .byWidgetPredicate(
                      (w) =>
                          w is Scrollable &&
                          w.axisDirection == AxisDirection.down,
                    )
                    .hitTestable()
                    .first,
                maxScrolls: 15,
              );
            }
            await Scrollable.ensureVisible(
              t.element(body.first),
              alignment: .4,
            );
            await qaSettle(t);
          }
          await t.runAsync(() async {
            for (final e in find.byType(Image).evaluate()) {
              await precacheImage((e.widget as Image).image, e);
            }
          });
          await qaSettle(t);
          expect(body.hitTestable(), findsOneWidget);
          final anchor = t.getRect(body.hitTestable());
          final startViews = post.views;
          if (captures) await advancedShot(t, root, name: '$label-start');
          await t.tap(body.hitTestable());
          final widths = <double>[];
          for (int i = 0; i <= 27; i++) {
            await t.pump(i == 0 ? Duration.zero : dt);
            expect(t.takeException(), isNull);
            expect(detail, findsOneWidget);
            final r = t.getRect(detail);
            final turns = find.ancestor(
              of: detail,
              matching: find.byType(ForumPageTurn, skipOffstage: false),
            );
            final turn = t.widget<ForumPageTurn>(turns.first);
            final reply = find.byKey(
              const ValueKey('discussion-input-outline'),
              skipOffstage: false,
            );
            expect(reply, findsOneWidget);
            final replyRect = t.getRect(reply);
            final scale = r.width / screen.width;
            final layers = t.layers
                .whereType<OpacityLayer>()
                .map((layer) => layer.alpha)
                .join(',');
            debugPrint(
              'SAMPLE $label ${i * 8333} ${turn.page.toStringAsFixed(5)} ${scale.toStringAsFixed(5)} ${replyRect.top.toStringAsFixed(2)} ${replyRect.bottom.toStringAsFixed(2)} [$layers]',
            );
            if (i > 0) {
              if (i == 12) {
                expect(replyRect.bottom, lessThanOrEqualTo(screen.bottom));
              }
              expect((r.center - screen.center).distance, lessThan(.01));
              if (still) expectSameRect(r, screen, tolerance: .01);
              if (widths.isNotEmpty) {
                expect(r.width, lessThanOrEqualTo(widths.last + .01));
              }
              widths.add(r.width);
              if (turn.page < 1 && !still) {
                expect(turn.threadEntrance, isTrue);
                expectSameRect(t.getRect(body.first), anchor, tolerance: .05);
              }
            }
            if (captures &&
                (spec.name == 'light' ||
                    [0, 1, 6, 10, 12, 16, 20, 26].contains(i))) {
              await advancedShot(
                t,
                root,
                name: '$label-${i.toString().padLeft(2, "0")}',
              );
            }
          }
          await qaSettle(t);
          expect(post.views, startViews + 1);
          expectSameRect(t.getRect(detail), screen, tolerance: .01);
          if (source == 'home') {
            homeWidths = widths;
          } else {
            expect(widths, homeWidths);
          }
          await m.handlePlatformMessage(
            SystemChannels.navigation.name,
            SystemChannels.navigation.codec.encodeMethodCall(
              const MethodCall('popRoute'),
            ),
            null,
          );
          await qaSettle(t);
          expectSameRect(t.getRect(body.hitTestable()), anchor, tolerance: .05);
          if (source == 'board') {
            await m.handlePlatformMessage(
              SystemChannels.navigation.name,
              SystemChannels.navigation.codec.encodeMethodCall(
                const MethodCall('popRoute'),
              ),
              null,
            );
            await qaSettle(t);
          }
        }
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        prefs.dispose();
        s.dispose();
      });
    }
  }
}

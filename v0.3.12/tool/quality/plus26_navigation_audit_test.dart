import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/visual/discovery.dart';
import 'advanced_test_support.dart';
import 'offline0312_native_predictive_card_actual_test.dart' show nativeBack;

// Instrumented framework work, not wall-clock measurements or presented FPS.
void main() {
  testWidgets(
    '120 Hz first frames: feed, thread, profile, discovery and returns',
    (t) async {
      advancedViewport(t);
      t.view.display.refreshRate = 120;
      addTearDown(t.view.display.resetRefreshRate);
      t.view.systemGestureInsets = const FakeViewPadding(left: 44, right: 44);
      const channel = MethodChannel('plus25.route');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final now = DateTime.utc(2026, 12, 28, 4);
      final s = ForumStore(channel: channel, clock: () => now);
      await s.load();
      final n = int.parse(Platform.environment['ROWS'] ?? '400');
      const target = 's2';
      final p = s.posts.firstWhere((p) => p.id == target);
      final author = s.user(p.authorId);
      for (int i = 0; i < n; i++) {
        s.posts.add(
          Post(
            id: 'extra-$i',
            authorId: p.authorId,
            board: p.board,
            timeLabel: '2小时',
            body: '校园活动 $i',
            at: p.at - i - 50000,
          ),
        );
        s.replies.add(
          Reply(
            id: 'reply-$i',
            postId: target,
            authorId: p.authorId,
            timeLabel: '22分钟',
            body: '这是一条讨论内容 $i',
            at: p.at + i,
          ),
        );
      }
      final prefs = AppearanceController.memory()..setMotion(MotionStyle.vivid);
      await t.pumpWidget(ForumApp(store: s, appearance: prefs));
      await qaSettle(t);
      final home = t.state<HomeShellState>(find.byType(HomeShell));
      final tile = find.byWidgetPredicate(
        (w) => w is PostTile && w.data.id == target,
      );
      final body = find.descendant(
        of: tile,
        matching: find.text(p.body, findRichText: true),
      );
      if (body.hitTestable().evaluate().isEmpty) {
        await t.scrollUntilVisible(
          tile,
          140,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .hitTestable()
              .first,
          maxScrolls: 15,
        );
        await Scrollable.ensureVisible(t.element(tile.first), alignment: .4);
        await qaSettle(t);
      }
      expect(body.hitTestable(), findsOneWidget);
      const dt = Duration(microseconds: 8333);
      final savedPaint = debugOnProfilePaint;
      final savedBuild = debugOnRebuildDirtyWidget;
      final verbose = Platform.environment.containsKey('DETAILS');
      var paints = 0, builds = 0;
      final kinds = <String, int>{};
      void count(String k) => kinds[k] = (kinds[k] ?? 0) + 1;
      debugOnProfilePaint = (child) {
        paints++;
        savedPaint?.call(child);
      };
      debugOnRebuildDirtyWidget = (el, built) {
        builds++;
        if (verbose) count(el.widget.runtimeType.toString());
        savedBuild?.call(el, built);
      };
      Future<void> frames(
        String label,
        int steps, {
        Future<void> Function(int i)? action,
      }) async {
        var b = 0, r = 0, peakB = 0, peakR = 0;
        kinds.clear();
        for (int i = 0; i < steps; i++) {
          builds = paints = 0;
          if (action != null) await action(i);
          await t.pump(dt);
          b += builds;
          r += paints;
          if (builds > peakB) peakB = builds;
          if (paints > peakR) peakR = paints;
        }
        final top = kinds.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        debugPrint('TRACE $label $b $r $peakB $peakR ${top.take(8)}');
        expect(t.takeException(), isNull);
      }

      Future<void> push(String name, Finder f) async {
        final touch = await t.startGesture(t.getCenter(f));
        await t.pump(dt);
        await touch.up();
        await frames('$name.first', 1);
        await frames('$name.second', 1);
        await frames('$name.move', 26);
        await qaSettle(t);
      }

      Future<void> back(String name) async {
        expect(await nativeBack(t, 'startBackGesture', progress: 0), true);
        await nativeBack(t, 'updateBackGestureProgress', progress: .04);
        await frames('$name.start', 1);
        expect(
          find.byWidgetPredicate(
            (w) => w is ForumPageTurn && w.nativeCard?.foreground == true,
          ),
          findsOneWidget,
        );
        await frames(
          '$name.drag',
          12,
          action: (i) async {
            await nativeBack(
              t,
              'updateBackGestureProgress',
              progress: .08 + i * .05,
            );
          },
        );
        await nativeBack(t, 'commitBackGesture');
        await frames('$name.release', 1);
        await frames('$name.finish', 27);
        await qaSettle(t);
      }

      try {
        final views = p.views;
        await push('thread', body.hitTestable());
        expect(find.byType(PostDetailScreen), findsOneWidget);
        expect(p.views, views + 1);
        await push('profile', find.text(author.name).hitTestable().first);
        expect(find.byType(XProfilePage), findsOneWidget);
        await back('toThread');
        expect(find.byType(PostDetailScreen), findsOneWidget);
        await back('toFeed');
        expect(body.hitTestable(), findsOneWidget);
        for (final index in [1, 2, 3, 0, 3, 1]) {
          home.select(index);
          await frames('tab$index', 1);
          await qaSettle(t);
          expect(home.index, index);
        }
        final board = find
            .descendant(
              of: find.byType(DiscoveryPanel),
              matching: find.text(p.board),
            )
            .hitTestable();
        expect(board, findsOneWidget);
        await push('board', board);
        expect(body.hitTestable(), findsOneWidget);
        final before = t.getTopLeft(body.hitTestable());
        await push('boardThread', body.hitTestable());
        expect(find.byType(PostDetailScreen), findsOneWidget);
        expect(p.views, views + 2);
        await back('toBoard');
        expect(t.getTopLeft(body.hitTestable()), before);
        await messenger.handlePlatformMessage(
          SystemChannels.navigation.name,
          SystemChannels.navigation.codec.encodeMethodCall(
            const MethodCall('popRoute'),
          ),
          null,
        );
        await qaSettle(t);
        expect(board, findsOneWidget);
      } finally {
        debugOnProfilePaint = savedPaint;
        debugOnRebuildDirtyWidget = savedBuild;
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        prefs.dispose();
      }
    },
  );
}

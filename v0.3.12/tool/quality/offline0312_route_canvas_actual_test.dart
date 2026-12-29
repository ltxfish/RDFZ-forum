import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/forum_backdrop.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'advanced_test_support.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('actual route canvas retains paper, scroll and geometry $dark', (
      t,
    ) async {
      advancedViewport(t);
      await advancedCjk(t);
      final channel = MethodChannel('offline0312.route.$dark');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final now = DateTime.utc(2026, 12, 28, 4);
      final store = ForumStore(channel: channel, clock: () => now);
      await store.load();
      // Same actual seeded records in both runs, with deterministic fixture
      // times. The seed constructors otherwise use wall-clock time; running
      // one version later can change ties in the class feed's time sort and
      // choose a different first row under the restored toolbar.
      final seeds = store.posts.toList();
      store.posts
        ..clear()
        ..addAll([
          for (final (i, p) in seeds.indexed)
            Post(
              id: p.id,
              authorId: p.authorId,
              body: p.body,
              board: p.board,
              classId: p.classId,
              publication: p.publication,
              groupId: p.groupId,
              photos: p.images,
              videoFile: p.videoFile,
              files: p.files,
              timeLabel: p.timeLabel,
              at: now.subtract(Duration(minutes: i)).millisecondsSinceEpoch,
              replyCount: p.replyCount,
              reposts: p.reposts,
              likes: p.likes,
              views: p.views,
              liked: p.liked,
              reposted: p.reposted,
              bookmarked: p.bookmarked,
              mine: p.mine,
            ),
        ]);
      addTearDown(store.dispose);
      final a = AppearanceController.memory(initialDark: dark)
        ..setBackground(ForumBackground.mist);
      addTearDown(a.dispose);
      final boundary = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ForumApp(store: store, appearance: a),
        ),
      );
      await qaSettle(t);
      final home = find.byType(HomeShell);
      final nav = Navigator.of(t.element(home));
      final homeState = t.state<HomeShellState>(home);
      final visibleScroll = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .hitTestable()
          .first;
      final scrollState = t.state<ScrollableState>(visibleScroll);
      scrollState.position.jumpTo(64);
      await t.pump();
      const id = 's1';
      final tileKey = find.byWidgetPredicate(
        (w) => w is PostTile && w.data.id == id,
      );
      expect(tileKey.hitTestable(), findsOneWidget);
      final sourceElement = t.element(tileKey.hitTestable().first);
      final beforeY = t.getTopLeft(tileKey.hitTestable().first).dy;
      final beforePixels = scrollState.position.pixels;
      final prefix = dark ? 'dark' : 'light';
      final canvasCounts = <String, int>{};
      final backdropCounts = <String, int>{};
      String? phase;
      final oldHook = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (e, builtOnce) {
        oldHook?.call(e, builtOnce);
        if (phase == null) return;
        if (e.widget is ForumCanvas)
          canvasCounts.update(phase, (v) => v + 1, ifAbsent: () => 1);
        if (e.widget is ForumBackdrop)
          backdropCounts.update(phase, (v) => v + 1, ifAbsent: () => 1);
      };
      try {
        await advancedShot(t, boundary, name: '$prefix-000-source');
        phase = 'push';
        unawaited(nav.pushNamed(AppRoutes.post, arguments: PostArgs(id)));
        await t.pump();
        for (int i = 1; i <= 33; i++) {
          await t.pump(const Duration(microseconds: 8333));
          if (i % 4 == 0)
            await advancedShot(
              t,
              boundary,
              name: '$prefix-push-${i.toString().padLeft(3, '0')}',
            );
        }
        phase = null;
        await qaSettle(t);
        final detail = find.byType(PostDetailScreen);
        expect(detail, findsOneWidget);
        // Inherited settings must still reach the retained canvas.
        a.setBackground(ForumBackground.campus);
        await qaSettle(t);
        expect(
          find.byWidgetPredicate(
            (w) => w is ForumBackdrop && w.kind == ForumBackground.campus,
          ),
          findsWidgets,
        );
        a.setBackground(ForumBackground.mist);
        await qaSettle(t);
        expect(
          find.byWidgetPredicate(
            (w) => w is ForumBackdrop && w.kind == ForumBackground.mist,
          ),
          findsWidgets,
        );
        await advancedShot(t, boundary, name: '$prefix-detail');
        phase = 'pop';
        ByteData? reply;
        final channel = SystemChannels.navigation;
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('popRoute')),
          (b) => reply = b,
        );
        expect(channel.codec.decodeEnvelope(reply!), true);
        await t.pump();
        for (int i = 1; i <= 29; i++) {
          await t.pump(const Duration(microseconds: 8333));
          if (i % 4 == 0)
            await advancedShot(
              t,
              boundary,
              name: '$prefix-pop-${i.toString().padLeft(3, '0')}',
            );
        }
        phase = null;
        await qaSettle(t);
        expect(detail, findsNothing);
        expect(t.state<HomeShellState>(home), same(homeState));
        expect(t.state<ScrollableState>(visibleScroll), same(scrollState));
        expect(scrollState.position.pixels, closeTo(beforePixels, .001));
        await advancedShot(t, boundary, name: '$prefix-final');
        debugPrint(
          'ROUTE SOURCE dark=$dark sameId=$id offset=${scrollState.position.pixels} beforeY=$beforeY candidates=${tileKey.evaluate().length} hit=${tileKey.hitTestable().evaluate().length}',
        );
        expect(tileKey, findsOneWidget);
        expect(tileKey.hitTestable(), findsOneWidget);
        expect(t.element(tileKey.hitTestable().first), same(sourceElement));
        expect(
          t.getTopLeft(tileKey.hitTestable().first).dy,
          closeTo(beforeY, .1),
        );
      } finally {
        debugOnRebuildDirtyWidget = oldHook;
      }
      debugPrint(
        'ROUTE CANVAS dark=$dark canvas=$canvasCounts backdrop=$backdropCounts',
      );
      if (Platform.environment['RDFZ_ROUTE_CANVAS_CANDIDATE'] == '1') {
        expect(
          canvasCounts.values.every((v) => v >= 20),
          isTrue,
          reason: 'real route still consumes each gesture/clock frame',
        );
        expect(backdropCounts['push'] ?? 0, lessThanOrEqualTo(4));
        expect(backdropCounts['pop'] ?? 0, lessThanOrEqualTo(4));
      }
      await t.pumpWidget(const SizedBox());
      await qaSettle(t);
    });
  }
}

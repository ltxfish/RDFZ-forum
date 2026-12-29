import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/compose_detail/cd_style.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/search_profile/sp_common.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';
import '../tool/quality/advanced_test_support.dart';

const _portrait = '/fixture/forum_media/video-2345--1080-2400.mp4';

class _Player implements ForumPlaybackDriver {
  int plays = 0, surfaceBuilds = 0;
  bool retired = false;
  @override
  double get aspectRatio => 9 / 20;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> play() async {
    plays++;
  }

  @override
  Future<void> pause() async {}
  @override
  Future<void> setMuted(bool muted) async {}
  @override
  Future<void> dispose() async {
    retired = true;
  }

  @override
  Widget surface() {
    surfaceBuilds++;
    return const ColoredBox(color: Color(0xFF1D4754));
  }
}

Future<ScrollController> _feed(
  WidgetTester t,
  List<_Player> players, {
  double before = 0,
}) async {
  advancedViewport(t);
  final group = ForumVideoCoordinator(
    createPlayer: (_) {
      final player = _Player();
      players.add(player);
      return player;
    },
  );
  final controller = ScrollController();
  addTearDown(group.dispose);
  addTearDown(controller.dispose);
  await t.pumpWidget(
    ForumVideoScope(
      coordinator: group,
      child: MaterialApp(
        home: Scaffold(
          body: ListView(
            controller: controller,
            padding: EdgeInsets.zero,
            children: [
              SizedBox(height: before),
              const InlineForumVideo(filePath: _portrait, postId: '1'),
              const SizedBox(height: 1500),
            ],
          ),
        ),
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 160));
  await t.pump();
  return controller;
}

void main() {
  testWidgets(
    'back and forth across 45 percent keeps one muted player and surface',
    (t) async {
      final players = <_Player>[];
      final controller = await _feed(t, players);
      final first = players.single;
      final builds = first.surfaceBuilds;
      expect(first.plays, 1);
      final gesture = await t.startGesture(const Offset(180, 690));
      await gesture.moveBy(const Offset(0, -40));
      await t.pump();
      await gesture.moveBy(const Offset(0, -345));
      await t.pump(const Duration(milliseconds: 16));
      expect(controller.offset, greaterThan(320));
      for (var i = 0; i < 4; i++) {
        await gesture.moveBy(const Offset(0, 212));
        await t.pump(const Duration(milliseconds: 180));
        await gesture.moveBy(const Offset(0, -212));
        await t.pump(const Duration(milliseconds: 180));
      }
      expect(first.retired, isFalse);
      expect(players.length, 1);
      expect(first.surfaceBuilds, builds);
      await gesture.moveBy(const Offset(0, -260));
      await t.pump();
      expect(
        first.retired,
        isTrue,
        reason: 'a completely hidden card must release immediately',
      );
      await gesture.up();
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'defer opening a passing video during movement, allow settled autoplay',
    (t) async {
      final players = <_Player>[];
      await _feed(t, players, before: 820);
      expect(players, isEmpty);
      final gesture = await t.startGesture(const Offset(180, 760));
      await gesture.moveBy(const Offset(0, -40));
      await t.pump();
      await gesture.moveBy(const Offset(0, -600));
      await t.pump();
      await t.pump(const Duration(milliseconds: 240));
      expect(players, isEmpty);
      await gesture.up();
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 160));
      await t.pump();
      expect(players.single.plays, 1);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final compact in [true, false]) {
    testWidgets('one decorative face for empty discussion compact=$compact', (
      t,
    ) async {
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(),
          home: Scaffold(
            body: Center(child: CdEmptyDiscussion(compact: compact)),
          ),
        ),
      );
      expect(find.text('(・ω・)'), findsOneWidget);
      expect(find.byType(CampusInkMark), findsNothing);
      expect(
        t.getCenter(find.text('(・ω・)')).dy,
        lessThan(t.getCenter(find.text('还没有回复')).dy),
      );
      expect(find.bySemanticsLabel('(・ω・)'), findsNothing);
    });
  }

  testWidgets(
    'cold detail reserves a centered portrait, scrolling does not rebuild its surface',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      const channel = MethodChannel('test.local.portrait');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel);
      addTearDown(store.dispose);
      await store.load();
      final post = store.addPost('晚自习前的操场', board: '本班级', videoFile: _portrait);
      final player = _Player();
      final group = ForumVideoCoordinator(createPlayer: (_) => player);
      addTearDown(group.dispose);
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ForumScope(
            store: store,
            child: ForumVideoScope(
              coordinator: group,
              child: MaterialApp(
                theme: buildXTheme(),
                home: PostDetailScreen(postId: post.id),
              ),
            ),
          ),
        ),
      );
      final card = find.byKey(const Key('forum-video-card'));
      final rect = t.getRect(card);
      expect(rect.center.dx, closeTo(198, .01));
      expect(rect.size.aspectRatio, closeTo(.45, .001));
      expect(player.plays, 0);
      await t.pump();
      await t.pump(const Duration(milliseconds: 180));
      await t.pumpAndSettle();
      expect(t.getRect(card), rect);
      expect(player.plays, 1);
      final builds = player.surfaceBuilds;
      final controller = t
          .widget<ListView>(find.byType(ListView).first)
          .controller!;
      controller.jumpTo(controller.position.maxScrollExtent);
      await t.pumpAndSettle();
      expect(player.surfaceBuilds, builds);
      expect(find.text('还没有回复'), findsOneWidget);
      expect(find.text('(・ω・)'), findsOneWidget);
      if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null)
        await advancedShot(t, key, name: 'portrait-discussion');
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'discovery clips below system icons after header folds and menu opens',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      t.view.padding = const FakeViewPadding(top: 96);
      t.view.viewPadding = const FakeViewPadding(top: 96);
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: buildXTheme(),
            home: XSearchPage(
              onPostTap: (_) {},
              posts: [
                for (int i = 0; i < 8; i++)
                  SpPost(
                    id: '$i',
                    section: const [
                      '全校',
                      '校园',
                      '社团',
                      '生活',
                      '读书',
                      '学习',
                      '美术',
                      '历史',
                    ][i],
                    author: '光影社',
                    handle: 'focus',
                    text: '放学路上 $i',
                  ),
              ],
              sections: const ['全校', '校园', '社团', '生活', '读书', '学习', '美术', '历史'],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final clip = find.byKey(const Key('discovery-safe-viewport'));
      expect(t.getTopLeft(clip).dy, 48);
      await t.dragFrom(const Offset(160, 680), const Offset(0, -195));
      await t.pumpAndSettle();
      expect(t.getTopLeft(clip).dy, 48);
      await t.tap(find.byTooltip('更多选项 · 社团').first);
      await t.pumpAndSettle();
      expect(find.text('搜索相关帖子'), findsOneWidget);
      expect(t.getTopLeft(clip).dy, 48);
      if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null)
        await advancedShot(t, key, name: 'discovery-menu');
      await t.pumpWidget(const SizedBox());
    },
  );
}

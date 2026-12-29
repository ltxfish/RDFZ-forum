import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/compose_detail/cd_common.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import '../tool/quality/advanced_test_support.dart';

class _Portrait
    implements ForumPlaybackDriver, ForumPlaybackStatus, ForumPlaybackPosition {
  @override
  double get aspectRatio => 9 / 20;
  @override
  final ValueNotifier<ForumVideoStatus> status = ValueNotifier(
    const ForumVideoStatus(
      position: Duration(seconds: 1),
      duration: Duration(seconds: 13),
      buffered: Duration(seconds: 13),
      playing: true,
    ),
  );
  int surfaceBuilds = 0;
  bool released = false;
  @override
  Widget surface() {
    surfaceBuilds++;
    return const DecoratedBox(
      key: Key('portrait-surface'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF09333C), Color(0xFF20616A)],
        ),
      ),
    );
  }

  @override
  Duration get position => status.value.position;
  @override
  Future<void> seekTo(Duration position) async {}
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> setMuted(bool muted) async {}
  @override
  Future<void> initialize() async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> dispose() async {
    released = true;
  }
}

void main() {
  testWidgets('detail image chooses a bundle asset, no file-system fallback', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 280,
            height: 172,
            child: CdImage('assets/campus.jpg'),
          ),
        ),
      ),
    );
    final bounded = t.widget<BoundedPhoto>(find.byType(BoundedPhoto));
    expect(bounded.image, const AssetImage('assets/campus.jpg'));
    await t.runAsync(() async {
      final source = await rootBundle.load('assets/campus.jpg');
      expect(source.lengthInBytes, greaterThan(0));
    });
    await t.pumpAndSettle();
    expect(find.text('图片读取失败'), findsNothing);
  });
  testWidgets(
    'portrait keeps ratio, position ticks stay local, fullscreen shares likes and one decoder',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final capture = Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null;
      final boundary = GlobalKey();
      const channel = MethodChannel('video.card.regression');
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
      const path = '/fixture/forum_media/video-111.mp4';
      final p = store.addPost('晚风里，操场的灯亮了。', board: '本班级', videoFile: path);
      final driver = _Portrait();
      int opens = 0;
      final group = ForumVideoCoordinator(
        createPlayer: (_) {
          opens++;
          return driver;
        },
      );
      addTearDown(group.dispose);
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ForumScope(
            store: store,
            child: ForumVideoScope(
              coordinator: group,
              child: MaterialApp(
                theme: buildXTheme(),
                home: Scaffold(
                  body: SafeArea(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(58, 44, 16, 0),
                      children: [
                        InlineForumVideo(filePath: path, postId: p.id),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 180));
      await t.pumpAndSettle();
      final card = find.byKey(const Key('forum-video-card'));
      final cardSize = t.getSize(card);
      expect(cardSize.aspectRatio, closeTo(9 / 20, .001));
      expect(cardSize.height, greaterThan(430));
      expect(t.getSize(find.byKey(const Key('portrait-surface'))), cardSize);
      expect(find.byType(Slider), findsNothing);
      expect(find.text(' 0:12'), findsOneWidget);
      final builds = driver.surfaceBuilds;
      driver.status.value = const ForumVideoStatus(
        position: Duration(milliseconds: 2480),
        duration: Duration(seconds: 13),
        buffered: Duration(seconds: 13),
        playing: true,
      );
      await t.pump();
      expect(driver.surfaceBuilds, builds);
      expect(find.text(' 0:11'), findsOneWidget);
      if (capture) await advancedShot(t, boundary, name: 'portrait-feed');
      await t.tap(card);
      await t.pumpAndSettle();
      expect(opens, 1);
      expect(find.byKey(const Key('forum-video-progress')), findsOneWidget);
      expect(find.text('晚风里，操场的灯亮了。'), findsOneWidget);
      await t.tap(find.byKey(const Key('video-post-like')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 140));
      expect(p.liked, isTrue);
      expect(p.likes, 1);
      expect(find.byKey(const ValueKey('like-burst')), findsOneWidget);
      if (capture) await advancedShot(t, boundary, name: 'portrait-immersive');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('收藏视频'));
      await t.pumpAndSettle();
      expect(p.bookmarked, isTrue);
      const full = Offset(187, 380);
      await t.dragFrom(full, const Offset(0, 34));
      await t.pumpAndSettle();
      expect(find.byTooltip('关闭视频'), findsOneWidget);
      await t.dragFrom(full, const Offset(0, 235));
      await t.pumpAndSettle();
      expect(opens, 1);
      expect(driver.released, isFalse);
      expect(t.getSize(card), cardSize);
      expect(find.byType(Slider), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      expect(driver.released, isTrue);
      expect(t.takeException(), isNull);
    },
  );
}

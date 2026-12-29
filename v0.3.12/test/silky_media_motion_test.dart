import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/media/media_hero.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';

class _MediaFixture {
  final nav = GlobalKey<NavigatorState>();
  final tags = <Object>[];
  Future<void> mount(WidgetTester t, {bool reduced = false}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 760);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: child!,
        ),
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Builder(
            builder: (context) => Column(
              children: [
                const SizedBox(height: 100),
                for (int i = 0; i < 2; i++)
                  SizedBox(
                    width: 270,
                    height: 145,
                    child: MediaPhotoAnchor(
                      key: ValueKey('anchor-$i'),
                      image: const AssetImage('assets/campus.jpg'),
                      radius: 14,
                      onOpen: (tag) {
                        tags.add(tag);
                        unawaited(
                          XImageViewer.open(
                            context,
                            images: ['assets/campus.jpg'],
                            postId: 'same',
                            heroTag: tag,
                          ),
                        );
                      },
                      child: const BoundedPhoto(
                        image: AssetImage('assets/campus.jpg'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 125)),
    );
    await t.pumpAndSettle();
  }

  Future<void> open(WidgetTester t) async {
    await t.tap(find.byKey(const ValueKey('anchor-0')));
    await t.pump();
  }
}

class _Player implements ForumPlaybackDriver, ForumPlaybackPosition {
  _Player(this.pool);
  final _Pool pool;
  bool playing = false, disposed = false, muted = true;
  Duration at = const Duration(seconds: 3);
  @override
  Future<void> initialize() async {}
  @override
  Future<void> setMuted(bool value) async => muted = value;
  @override
  Future<void> play() async => playing = true;
  @override
  Future<void> pause() async => playing = false;
  @override
  Future<void> dispose() async {
    playing = false;
    disposed = true;
  }

  @override
  double get aspectRatio => 16 / 9;
  @override
  Widget surface() => const ColoredBox(color: Colors.blue);
  @override
  Duration get position => at;
  @override
  Future<void> seekTo(Duration position) async {
    pool.seeks.add(position);
    at = position;
  }
}

class _Pool {
  final players = <_Player>[];
  final seeks = <Duration>[];
  int peak = 0;
  int get open => players.where((p) => !p.disposed).length;
  ForumPlaybackDriver create(String _) {
    final next = _Player(this);
    players.add(next);
    if (open > peak) peak = open;
    return next;
  }
}

void main() {
  testWidgets('a mounted viewer can be torn down before its first gesture', (
    t,
  ) async {
    final f = _MediaFixture();
    await f.mount(t);
    await f.open(t);
    await t.pumpAndSettle();
    expect(find.byType(XImageViewer), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'unique hero hit target, shared decode flight, drag cancellation and interrupt',
    (t) async {
      final f = _MediaFixture();
      await f.mount(t);
      final heroes = t
          .widgetList<Hero>(find.byType(Hero))
          .map((w) => w.tag)
          .toList();
      expect(heroes.length, 2);
      expect(
        heroes.toSet().length,
        2,
        reason: 'the same post in two lists has distinct origin identity',
      );
      await f.open(t);
      await t.pump(const Duration(milliseconds: 100));
      expect(t.takeException(), isNull);
      final capture = find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            w.painter?.runtimeType.toString() == '_FlightPainter',
      );
      expect(
        capture,
        findsOneWidget,
        reason:
            'the real hero flies with a fixed-size decode and interpolated crop',
      );
      await t.pumpAndSettle();
      expect(find.byType(XImageViewer), findsOneWidget);
      final photo = find.byKey(const ValueKey('photo-drag-transform'));
      final origin = t.getCenter(photo);
      final gesture = await t.startGesture(origin);
      await gesture.moveBy(const Offset(0, 24));
      await t.pump();
      await gesture.moveBy(const Offset(4, 58));
      await t.pump();
      expect(
        t.widget<Transform>(photo).transform.getTranslation().y,
        greaterThan(25),
      );
      await gesture.cancel();
      await t.pump(const Duration(milliseconds: 80));
      expect(find.byType(XImageViewer), findsOneWidget);
      // Retouch while spring is still settling. It must not jump or close.
      final again = await t.startGesture(t.getCenter(photo));
      await again.moveBy(const Offset(0, 18));
      await t.pump();
      await again.cancel();
      await t.pumpAndSettle();
      expect(
        t.widget<Transform>(photo).transform.getTranslation().y,
        closeTo(0, 1),
      );
      expect(find.byType(XImageViewer), findsOneWidget);
      final dismiss = await t.startGesture(origin);
      await dismiss.moveBy(const Offset(0, 35));
      await t.pump();
      await dismiss.moveBy(const Offset(0, 170));
      await t.pump();
      await dismiss.up();
      await t.pumpAndSettle();
      expect(find.byType(XImageViewer), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'reduced motion has no hero flight or cancel spring; zoom remains accessible',
    (t) async {
      final f = _MediaFixture();
      await f.mount(t, reduced: true);
      await f.open(t);
      await t.pumpAndSettle();
      expect(find.byType(XImageViewer), findsOneWidget);
      final photo = find.byKey(const ValueKey('photo-drag-transform'));
      final center = t.getCenter(photo);
      final gesture = await t.startGesture(center);
      await gesture.moveBy(const Offset(0, 58));
      await t.pump();
      await gesture.cancel();
      await t.pump();
      expect(
        t.widget<Transform>(photo).transform.getTranslation().y,
        closeTo(0, 1),
      );
      await t.tapAt(center);
      await t.pump(const Duration(milliseconds: 60));
      await t.tapAt(center);
      await t.pumpAndSettle();
      final iv = t.widget<InteractiveViewer>(find.byType(InteractiveViewer));
      expect(
        iv.transformationController!.value.getMaxScaleOnAxis(),
        greaterThan(1),
      );
      f.nav.currentState!.maybePop();
      await t.pumpAndSettle();
      expect(
        find.byType(XImageViewer),
        findsOneWidget,
        reason: 'system back resets zoom before leaving',
      );
      expect(iv.transformationController!.value.getMaxScaleOnAxis(), 1);
      await t.tap(find.byTooltip('关闭'));
      await t.pumpAndSettle();
      expect(find.byType(XImageViewer), findsNothing);
    },
  );

  testWidgets(
    'expanded video hands one real-player lease and playback position between routes',
    (t) async {
      final pool = _Pool();
      final group = ForumVideoCoordinator(createPlayer: pool.create);
      await t.pumpWidget(
        ForumVideoScope(
          coordinator: group,
          child: const MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  child: InlineForumVideo(
                    filePath: '/fixture.mp4',
                    postId: 'same',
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
      expect(pool.open, 1);
      expect(pool.players.last.playing, isTrue);
      final original = pool.players.single;
      await t.tap(find.byTooltip('全屏视频'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 140));
      expect(
        pool.open,
        1,
        reason: 'the original texture remains leased during the flight',
      );
      expect(pool.players.single, same(original));
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 180));
      await t.pumpAndSettle();
      expect(pool.open, 1);
      expect(pool.players.last.playing, isTrue);
      expect(pool.players.last.muted, isTrue);
      expect(pool.players.single, same(original));
      expect(
        pool.seeks,
        isEmpty,
        reason: "no synthetic seek or player recreation",
      );
      await t.tap(find.byTooltip('关闭视频'));
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 180));
      await t.pumpAndSettle();
      expect(pool.open, 1);
      expect(pool.peak, 1);
      expect(pool.players.single, same(original));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pumpAndSettle();
      expect(pool.open, 0);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      group.dispose();
      expect(t.takeException(), isNull);
    },
  );
}

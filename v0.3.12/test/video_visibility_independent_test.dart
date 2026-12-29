// Integration of real Flutter list geometry, navigation and lifecycle.
// Only the codec/texture backend is simulated; this does not verify Android decoding.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';

class _Pool {
  final instances = <_Driver>[];
  final events = <String>[], violations = <String>[];
  Completer<void>? nextInit;
  int peakOpen = 0, peakPlaying = 0;
  List<_Driver> get open => instances.where((d) => !d.closed).toList();
  List<_Driver> get playing => open.where((d) => d.playing).toList();
  ForumPlaybackDriver create(String src) {
    final d = _Driver(src, this, nextInit);
    nextInit = null;
    instances.add(d);
    peakOpen = open.length > peakOpen ? open.length : peakOpen;
    events.add('create:$src');
    return d;
  }
}

class _Driver implements ForumPlaybackDriver {
  _Driver(this.source, this.pool, this.wait);
  final String source;
  final _Pool pool;
  final Completer<void>? wait;
  bool closed = false, playing = false;
  bool? muted;
  @override
  Future<void> initialize() async {
    if (wait != null) await wait!.future;
  }

  @override
  Future<void> setMuted(bool value) async {
    if (closed) pool.violations.add('mute after dispose');
    muted = value;
    pool.events.add('mute:$source:$value');
  }

  @override
  Future<void> play() async {
    if (closed || muted != true) pool.violations.add('played disposed/unmuted');
    playing = true;
    pool.peakPlaying = pool.playing.length > pool.peakPlaying
        ? pool.playing.length
        : pool.peakPlaying;
    pool.events.add('play:$source');
  }

  @override
  Future<void> pause() async {
    playing = false;
    pool.events.add('pause:$source');
  }

  @override
  Future<void> dispose() async {
    if (closed) pool.violations.add('double dispose');
    closed = true;
    playing = false;
    pool.events.add('dispose:$source');
  }

  @override
  double get aspectRatio => 16 / 9;
  @override
  Widget surface() =>
      ColoredBox(color: Colors.black, key: ValueKey('surface-$source'));
}

class _Fixture {
  final pool = _Pool();
  late final group = ForumVideoCoordinator(createPlayer: pool.create);
  final nav = GlobalKey<NavigatorState>(), scroll = ScrollController();
  Future<void> start(WidgetTester t, {bool reduced = false}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 640);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ForumVideoScope(
        coordinator: group,
        child: MaterialApp(
          navigatorKey: nav,
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c).copyWith(disableAnimations: reduced),
            child: child!,
          ),
          home: Scaffold(
            body: ListView(
              controller: scroll,
              children: [
                for (var i = 0; i < 3; i++) ...[
                  InlineForumVideo(
                    filePath: '/fixture-clip-$i.mp4',
                    postId: 'clip-$i',
                  ),
                  const SizedBox(height: 510),
                ],
                const SizedBox(height: 640),
              ],
            ),
          ),
        ),
      ),
    );
    await settle(t);
  }

  Future<void> settle(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 160));
    await t.pump();
    expect(t.takeException(), isNull);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    group.dispose();
    scroll.dispose();
    expect(pool.open, isEmpty);
    expect(pool.violations, isEmpty);
  }
}

void main() {
  testWidgets(
    'private video rows never mount or initialize in another class or school feed',
    (t) async {
      const privatePath = '/fixture/forum_media/video-123-1.mp4';
      const allowedPath = '/fixture/forum_media/video-456-1.mp4';
      final clock = DateTime.utc(2030, 1, 2);
      final now = clock.millisecondsSinceEpoch;
      final store = ForumStore(clock: () => clock);
      final pool = _Pool();
      final group = ForumVideoCoordinator(createPlayer: pool.create);
      const channel = MethodChannel('campus.local');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final raw = jsonEncode({
        'schema': 1,
        'mine': [
          {
            'id': 'qa-private-video',
            'classId': 'other-fixture-class',
            'author': 'focus',
            'body': 'synthetic private video',
            'at': now,
            'board': '全校',
            'video': privatePath,
          },
          {
            'id': 'qa-class-video',
            'classId': ForumStore.demoClass,
            'author': 'focus',
            'body': 'synthetic allowed video',
            'at': now - 1,
            'board': '本班级',
            'video': allowedPath,
          },
        ],
      });
      messenger.setMockMethodCallHandler(
        channel,
        (c) async => c.method == 'read' ? raw : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await store.load();
      expect(store.loadError, isNull);
      expect(
        store.posts.any(
          (p) => p.id == 'qa-private-video' && p.videoFile == privatePath,
        ),
        isTrue,
        reason: 'fixture restored, not accidentally rejected by parser',
      );
      await t.pumpWidget(
        ForumVideoScope(
          coordinator: group,
          child: ForumApp(store: store),
        ),
      );
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      for (final tab in ['本班级', '全校', '为你推荐']) {
        if (tab == '本班级' || tab == '全校') {
          await t.tap(find.text(tab == '本班级' ? '本班' : tab).hitTestable().first);
        } else {
          await t.tap(find.byTooltip('其他分区与排序').hitTestable().first);
          await t.pumpAndSettle();
          await t.tap(find.text(tab).hitTestable().last);
        }
        await t.pumpAndSettle();
        await t.pump(const Duration(milliseconds: 200));
        final rows = t.widgetList<PostTile>(
          find.byType(PostTile, skipOffstage: false),
        );
        expect(rows.any((w) => w.data.id == 'qa-private-video'), isFalse);
        final players = t.widgetList<InlineForumVideo>(
          find.byType(InlineForumVideo, skipOffstage: false),
        );
        expect(players.any((w) => w.filePath == privatePath), isFalse);
        expect(pool.instances.any((d) => d.source == privatePath), isFalse);
        if (tab == '本班级')
          expect(
            players.any((w) => w.filePath == allowedPath),
            isTrue,
            reason: 'permitted local video renders as a positive control',
          );
      }
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      group.dispose();
      expect(pool.violations, isEmpty);
    },
  );
  testWidgets(
    'scroll chooses one muted decoder, releases for covered route, hidden app and offscreen',
    (t) async {
      final f = _Fixture();
      await f.start(t);
      expect(f.pool.playing.map((d) => d.source), ['/fixture-clip-0.mp4']);
      await t.tap(find.byTooltip('开启声音'));
      await t.pump();
      expect(f.pool.playing.single.muted, isFalse);
      await t.drag(find.byType(ListView), const Offset(0, -610));
      await f.settle(t);
      expect(f.pool.playing.map((d) => d.source), ['/fixture-clip-1.mp4']);
      expect(f.pool.playing.single.muted, isTrue);
      expect(
        f.pool.events.indexOf('dispose:/fixture-clip-0.mp4'),
        lessThan(f.pool.events.indexOf('play:/fixture-clip-1.mp4')),
      );
      unawaited(
        f.nav.currentState!.push<void>(
          MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('covered')),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(f.pool.open, isEmpty);
      f.nav.currentState!.pop();
      await t.pumpAndSettle();
      await f.settle(t);
      expect(f.pool.playing.single.source, '/fixture-clip-1.mp4');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.idle();
      await t.pump();
      expect(
        f.pool.open,
        isEmpty,
        reason: "life:${t.binding.lifecycleState} events:${f.pool.events}",
      );
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await f.settle(t);
      expect(f.pool.playing.single.muted, isTrue);
      f.scroll.jumpTo(f.scroll.position.maxScrollExtent);
      await f.settle(t);
      expect(f.pool.open, isEmpty);
      await f.close(t);
      expect(f.pool.peakOpen, 1);
      expect(f.pool.peakPlaying, 1);
    },
  );
  testWidgets(
    'mixed fast scroll avoids decoding clips that pass before the dwell window',
    (t) async {
      final f = _Fixture();
      await f.start(t);
      expect(f.pool.instances.length, 1);
      for (final y in [715.0, 1430.0, 715.0, 1430.0]) {
        f.scroll.jumpTo(y);
        await t.pump();
        await t.pump(const Duration(milliseconds: 24));
      }
      expect(
        f.pool.instances.length,
        1,
        reason: 'passing cards must not start native creation',
      );
      await f.settle(t);
      expect(f.pool.playing.single.source, '/fixture-clip-2.mp4');
      expect(f.pool.instances.length, 2);
      expect(f.pool.peakOpen, 1);
      await f.close(t);
    },
  );
  testWidgets('a late initialization never plays its scrolled-away clip', (
    t,
  ) async {
    final f = _Fixture();
    final init = Completer<void>();
    f.pool.nextInit = init;
    await f.start(t);
    expect(f.pool.open.length, 1);
    expect(f.pool.playing, isEmpty);
    f.scroll.jumpTo(715);
    await f.settle(t);
    init.complete();
    await f.settle(t);
    expect(f.pool.playing.single.source, '/fixture-clip-1.mp4');
    expect(f.pool.events, isNot(contains('play:/fixture-clip-0.mp4')));
    expect(f.pool.peakOpen, 1);
    await f.close(t);
  });
  testWidgets('reduced motion stays idle until explicit play', (t) async {
    final f = _Fixture();
    await f.start(t, reduced: true);
    expect(f.pool.instances, isEmpty);
    await t.tap(find.byTooltip('播放视频').hitTestable().first);
    await f.settle(t);
    expect(f.pool.playing.single.muted, isTrue);
    await t.tap(find.byTooltip('暂停视频'));
    await f.settle(t);
    expect(f.pool.open, hasLength(1));
    expect(f.pool.playing, isEmpty);
    await t.pump(const Duration(seconds: 1));
    expect(f.pool.playing, isEmpty);
    await f.close(t);
  });
}

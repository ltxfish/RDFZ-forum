// Integration of real Flutter list geometry, navigation and lifecycle.
// Only the codec/texture backend is simulated; this does not verify Android decoding.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';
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

void main() {
  testWidgets(
    'appearance switch preserves one active private-safe simulated decoder',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      const privatePath = '/fixture/forum_media/video-123-1.mp4';
      const allowedPath = '/fixture/forum_media/video-456-1.mp4';
      final clock = DateTime.utc(2030, 1, 2);
      final now = clock.millisecondsSinceEpoch;
      final store = ForumStore(clock: () => clock);
      final pool = _Pool();
      final group = ForumVideoCoordinator(createPlayer: pool.create);
      final appearance = AppearanceController.memory();
      const c = MethodChannel('campus.local');
      final mess =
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
            'body': 'synthetic visible video',
            'at': now - 1,
            'board': '本班级',
            'video': allowedPath,
          },
        ],
      });
      mess.setMockMethodCallHandler(
        c,
        (call) async => call.method == 'read' ? raw : null,
      );
      addTearDown(() => mess.setMockMethodCallHandler(c, null));
      await t.runAsync(store.load);
      expect(store.loadError, isNull);
      expect(
        store.posts.any(
          (p) => p.id == 'qa-private-video' && p.videoFile == privatePath,
        ),
        isTrue,
      );
      await t.pumpWidget(
        ForumVideoScope(
          coordinator: group,
          child: ForumApp(store: store, appearance: appearance),
        ),
      );
      await qaSettle(t);
      await t.pump(const Duration(milliseconds: 200));
      await t.pump();
      void noLeak() {
        expect(
          t
              .widgetList<PostTile>(find.byType(PostTile, skipOffstage: false))
              .any((w) => w.data.id == 'qa-private-video'),
          isFalse,
        );
        expect(
          t
              .widgetList<InlineForumVideo>(
                find.byType(InlineForumVideo, skipOffstage: false),
              )
              .any((w) => w.filePath == privatePath),
          isFalse,
        );
        expect(pool.instances.any((d) => d.source == privatePath), isFalse);
        expect(pool.violations, isEmpty);
        expect(pool.peakOpen, 1);
        expect(pool.peakPlaying, 1);
      }

      noLeak();
      expect(pool.playing.map((d) => d.source), [allowedPath]);
      final player = pool.playing.single;
      final visible = find.byType(InlineForumVideo).hitTestable().first;
      final element = t.element(visible);
      final starts = pool.instances.length;
      for (final dark in [false, true, false]) {
        appearance.setDark(dark);
        await qaSettle(t);
        await t.pump(const Duration(milliseconds: 100));
        await t.pump();
        expect(CampusPalette.of(t.element(visible)).isDark, dark);
        expect(
          identical(t.element(visible), element),
          isTrue,
          reason: 'theme switch retains actual video element',
        );
        expect(
          identical(pool.playing.single, player),
          isTrue,
          reason: 'theme rebuild may not recreate the decoder',
        );
        expect(pool.instances.length, starts);
        expect(player.muted, isTrue);
        noLeak();
      }
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      await t.pump(const Duration(milliseconds: 120));
      expect(pool.playing, isEmpty);
      expect(
        pool.open,
        isEmpty,
        reason: 'background releases simulated decoder immediately',
      );
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      await t.pump(const Duration(milliseconds: 230));
      await t.pump();
      expect(pool.playing.map((d) => d.source), [allowedPath]);
      expect(pool.playing.single.muted, isTrue);
      noLeak();
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      group.dispose();
      appearance.dispose();
      store.dispose();
      expect(pool.open, isEmpty);
      expect(pool.violations, isEmpty);
    },
  );
}

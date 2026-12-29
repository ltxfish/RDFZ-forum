// Real ForumApp class feed, original H264 decoded via test-host FFmpeg.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/media/controlled_gif.dart';
import 'package:tweaxy/media/media_geometry_scope.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'advanced_test_support.dart';

class _RealFrames
    implements
        ForumPlaybackDriver,
        ForumPlaybackPosition,
        ForumPlaybackStatus,
        ForumPlaybackVolume,
        ForumPlaybackLoop {
  _RealFrames(this.path, this.frames);
  final String path;
  final List<ui.Image> frames;
  final trace = <String>[];
  final _state = ValueNotifier(
    const ForumVideoStatus(
      duration: Duration(seconds: 4),
      buffered: Duration(seconds: 4),
    ),
  );
  Timer? _clock;
  bool closed = false, playing = false, loop = true;
  double gain = 1, speed = 1;
  int ms = 0;
  @override
  ValueListenable<ForumVideoStatus> get status => _state;
  void _emit() => _state.value = ForumVideoStatus(
    duration: const Duration(seconds: 4),
    buffered: const Duration(seconds: 4),
    position: Duration(milliseconds: ms),
    playing: playing,
  );
  @override
  Future<void> initialize() async {
    trace.add('initialize');
  }

  @override
  Future<void> setMuted(bool muted) async {
    trace.add('mute:$muted');
    gain = muted ? 0 : 1;
  }

  @override
  Future<void> setVolume(double volume) async {
    trace.add('gain:$volume');
    gain = volume;
  }

  @override
  double get volume => gain;
  @override
  Future<void> setLooping(bool repeat) async {
    loop = repeat;
  }

  @override
  Future<void> setSpeed(double v) async {
    trace.add('speed:$v');
    speed = v;
  }

  @override
  Future<void> play() async {
    if (closed) throw StateError('played disposed driver');
    playing = true;
    trace.add('play');
    _clock?.cancel();
    _clock = Timer.periodic(const Duration(milliseconds: 42), (_) {
      ms = (ms + (42 * speed).round()) % 4000;
      _emit();
    });
    _emit();
  }

  @override
  Future<void> pause() async {
    _clock?.cancel();
    _clock = null;
    playing = false;
    trace.add('pause');
    _emit();
  }

  @override
  Future<void> seekTo(Duration to) async {
    ms = to.inMilliseconds.clamp(0, 3999);
    trace.add('seek:$ms');
    _emit();
  }

  @override
  Duration get position => Duration(milliseconds: ms);
  @override
  double get aspectRatio => 16 / 9;
  @override
  Widget surface() => ValueListenableBuilder(
    valueListenable: _state,
    builder: (_, v, __) => RawImage(
      key: const ValueKey('review-real-video-pixels'),
      image:
          frames[(v.position.inMilliseconds * 6 ~/ 1000).clamp(
            0,
            frames.length - 1,
          )],
      fit: BoxFit.contain,
    ),
  );
  @override
  Future<void> dispose() async {
    if (closed) throw StateError('double dispose');
    await pause();
    closed = true;
    trace.add('dispose');
    _state.dispose();
  }
}

void main() {
  testWidgets(
    'actual long-read expand moves a mounted video out of visibility without moving ScrollPosition',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      await MediaPlaybackPreferences.setDataSaver(false);
      final d = Directory.systemTemp.createTempSync('offline-visible-layout');
      addTearDown(() => d.deleteSync(recursive: true));
      final media = Directory('${d.path}/forum_media')..createSync();
      final video = '${media.path}/video-123.mp4';
      File('test/fixtures/v4_media/orbit.mp4').copySync(video);
      final images = <ui.Image>[];
      await t.runAsync(() async {
        final output = Directory('${d.path}/decoded')..createSync();
        final decoded = await Process.run('ffmpeg', [
          '-nostdin',
          '-hide_banner',
          '-loglevel',
          'error',
          '-threads',
          '1',
          '-i',
          video,
          '-vf',
          'fps=6',
          '-threads',
          '1',
          '${output.path}/still%03d.png',
        ]);
        expect(decoded.exitCode, 0, reason: '${decoded.stderr}');
        final files = output.listSync().whereType<File>().toList()
          ..sort((a, b) => a.path.compareTo(b.path));
        for (final f in files) {
          final codec = await ui.instantiateImageCodec(f.readAsBytesSync());
          images.add((await codec.getNextFrame()).image);
          codec.dispose();
        }
      });
      expect(images.length, 24);
      final drivers = <_RealFrames>[];
      final coordinator = ForumVideoCoordinator(
        createPlayer: (path) {
          expect(path, video);
          final next = _RealFrames(path, images);
          drivers.add(next);
          return next;
        },
      );
      final body = List.generate(
        32,
        (i) => '校园阅读第${i + 1}行，保持真实文字。',
      ).join('\n');
      final ts = DateTime.utc(2030, 3, 5).millisecondsSinceEpoch;
      final payload = jsonEncode({
        'schema': 1,
        'mine': [
          {
            'id': 'layout-reading',
            'author': ForumStore.meId,
            'body': body,
            'classId': ForumStore.demoClass,
            'board': '本班级',
            'at': ts,
          },
          {
            'id': 'layout-video',
            'author': ForumStore.meId,
            'body': '实景视频：长文后的媒体',
            'classId': ForumStore.demoClass,
            'board': '本班级',
            'at': ts - 1,
            'video': video,
          },
          for (int i = 2; i < 18; i++)
            {
              'id': 'filler-$i',
              'author': ForumStore.meId,
              'body': '本班记录 $i',
              'classId': ForumStore.demoClass,
              'board': '本班级',
              'at': ts - i,
            },
        ],
      });
      const channel = MethodChannel('offline.geometry.layout');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? payload : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel);
      await store.load();
      final root = GlobalKey();
      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumVideoScope(
              coordinator: coordinator,
              child: ForumApp(store: store),
            ),
          ),
        );
        Future<void> frames(int n) async {
          for (int i = 0; i < n; i++)
            await t.pump(const Duration(microseconds: 16667));
          expect(t.takeException(), isNull);
        }

        await frames(60);
        final tab = find.text('本班').hitTestable();
        if (tab.evaluate().isNotEmpty) {
          await t.tap(tab.first);
          await frames(45);
        }
        final baseline = Platform.environment['RDFZ_LAYOUT_BEFORE'] == '1';
        final source = find.byWidgetPredicate(
          (w) => w is InlineForumVideo && w.postId == 'layout-video',
          skipOffstage: false,
        );
        final row = find.byKey(
          const ValueKey('wave-layout-reading'),
          skipOffstage: false,
        );
        final paragraph = find
            .descendant(of: row, matching: find.byType(XExpandableText))
            .hitTestable();
        expect(paragraph, findsOneWidget);
        expect(source, findsOneWidget);
        final origin = t.element(source);
        final scroll = Scrollable.of(origin);
        final start = scroll.position.pixels;
        final card = find.descendant(
          of: source,
          matching: find.byKey(
            const Key('forum-video-card'),
            skipOffstage: false,
          ),
        );
        final initial = t.getRect(card);
        expect(initial.bottom, lessThan(880));
        expect(drivers, hasLength(1));
        expect(drivers.single.playing, true);
        final playing = drivers.single;
        await advancedShot(t, root, name: 'layout-000-before');
        await t.tap(paragraph);
        await t.pump();
        final observed = <String>[];
        for (var i = 1; i <= 30; i++) {
          await t.pump(const Duration(microseconds: 16667));
          expect(
            scroll.position.pixels,
            closeTo(start, .02),
            reason: 'no real scroll movement; only AnimatedSize',
          );
          final mounted = source.evaluate().isNotEmpty;
          expect(
            mounted,
            true,
            reason: 'the video row is still retained in viewport cache',
          );
          expect(t.element(source), same(origin));
          final rect = t.getRect(card);
          if (!baseline && rect.top >= 880) {
            expect(
              playing.playing,
              false,
              reason: 'real offscreen first actual frame must not keep playing',
            );
          }
          observed.add(
            '$i:top=${rect.top.toStringAsFixed(2)}:playing=${playing.playing}:closed=${playing.closed}',
          );
          if (i % 3 == 0)
            await advancedShot(
              t,
              root,
              name: 'layout-${i.toString().padLeft(3, '0')}',
            );
        }
        final expanded = t.getRect(card);
        expect(expanded.top, greaterThan(790));
        expect(expanded.top - initial.top, greaterThan(300));
        debugPrint(
          'LAYOUT exact offset=$start, initial=$initial, expanded=$expanded\n${observed.join('\n')}',
        );

        if (baseline) {
          debugPrint(
            'BEFORE still playing=${playing.playing}, closed=${playing.closed}',
          );
        } else {
          expect(
            playing.closed,
            true,
            reason: 'layout-only visibility loss releases native decoder lease',
          );
          expect(playing.playing, false);
        }
        // The expanded body itself remains the real reversible tap target.
        await t.tapAt(t.getTopLeft(paragraph) + const Offset(55, 24));
        await t.pump();
        await frames(36);
        expect(scroll.position.pixels, closeTo(start, .02));
        expect(source, findsOneWidget);
        expect(t.element(source), same(origin));
        expectSameRect(initial, t.getRect(card));
        expect(drivers.where((p) => !p.closed), hasLength(1));
        expect(drivers.last.playing, true);
        if (!baseline) {
          expect(
            drivers,
            hasLength(2),
            reason:
                'decoder is retired offscreen then re-created at actual re-entry',
          );
          expect(
            drivers.last.trace.any((c) => c.startsWith('seek:')),
            true,
            reason: 'resume actual saved playhead',
          );
        }
        await advancedShot(t, root, name: 'layout-031-folded');
        if (!baseline) {
          final events = MediaGeometryViewport.maybeOf(t.element(source))!;
          var idleEvents = 0;
          void event() => idleEvents++;
          events.addListener(event);
          try {
            await frames(24);
            expect(
              idleEvents,
              0,
              reason: 'steady real video never polls layout',
            );
          } finally {
            events.removeListener(event);
          }
        }
        debugPrint(
          'LAYOUT end drivers=${drivers.map((p) => p.trace).toList()}',
        );
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        coordinator.dispose();
        store.dispose();
        for (final im in images) im.dispose();
        await MediaPlaybackPreferences.setDataSaver(false);
      }
    },
  );

  testWidgets(
    'actual paused GIF drops real decoded pixels after geometry-only exit and returns paused',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      await MediaPlaybackPreferences.setDataSaver(false);
      final d = Directory.systemTemp.createTempSync('offline-gif-layout');
      addTearDown(() => d.deleteSync(recursive: true));
      final dir = Directory('${d.path}/forum_media')..createSync();
      final gif = '${dir.path}/photo-124.img';
      File('test/fixtures/v4_media/bounce.gif').copySync(gif);
      final body = List.generate(
        32,
        (i) => '校园阅读第${i + 1}行，保持真实文字。',
      ).join('\n');
      final ts = DateTime.utc(2030, 3, 5).millisecondsSinceEpoch;
      final payload = jsonEncode({
        'schema': 1,
        'mine': [
          {
            'id': 'layout-gif-reading',
            'author': ForumStore.meId,
            'body': body,
            'classId': ForumStore.demoClass,
            'board': '本班级',
            'at': ts,
          },
          {
            'id': 'layout-gif-media',
            'author': ForumStore.meId,
            'body': '真实Gif：长文后的动图',
            'classId': ForumStore.demoClass,
            'board': '本班级',
            'at': ts - 1,
            'image': gif,
          },
          for (int i = 2; i < 18; i++)
            {
              'id': 'gif-filler-$i',
              'author': ForumStore.meId,
              'body': '本班记录 $i',
              'classId': ForumStore.demoClass,
              'board': '本班级',
              'at': ts - i,
            },
        ],
      });
      const channel = MethodChannel('offline.geometry.gif');
      final m =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? payload : null,
      );
      addTearDown(() => m.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel);
      await store.load();
      final root = GlobalKey();
      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(store: store),
          ),
        );
        Future<void> frames(int n, {bool io = false}) async {
          for (int i = 0; i < n; i++) {
            if (io)
              await t.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 15)),
              );
            await t.pump(const Duration(microseconds: 16667));
          }
          expect(t.takeException(), isNull);
        }

        await frames(62, io: true);
        final source = find.byWidgetPredicate(
          (w) => w is ControlledGifPhoto && w.source == gif,
          skipOffstage: false,
        );
        final frame = find.descendant(
          of: source,
          matching: find.byWidgetPredicate(
            (w) => w is RawImage && w.image != null,
            skipOffstage: false,
          ),
          skipOffstage: false,
        );
        final row = find.byKey(
          const ValueKey('wave-layout-gif-reading'),
          skipOffstage: false,
        );
        final paragraph = find
            .descendant(of: row, matching: find.byType(XExpandableText))
            .hitTestable();
        expect(paragraph, findsOneWidget);
        expect(source, findsOneWidget);
        for (int i = 0; i < 20 && frame.evaluate().isEmpty; i++)
          await frames(2, io: true);
        expect(frame, findsOneWidget);
        await t.tap(
          find
              .descendant(of: source, matching: find.byTooltip('暂停 GIF'))
              .hitTestable(),
        );
        await frames(3);
        final stable = t.widget<RawImage>(frame).image!;
        await frames(8);
        expect(t.widget<RawImage>(frame).image, same(stable));
        final origin = t.element(source);
        final scroll = Scrollable.of(origin);
        final start = scroll.position.pixels;
        final initial = t.getRect(source);
        expect(initial.bottom, lessThan(880));
        final baseline = Platform.environment['RDFZ_LAYOUT_BEFORE'] == '1';
        await advancedShot(t, root, name: 'gif-layout-paused-before');
        await t.tap(paragraph);
        await t.pump();
        int? firstOff, firstClear, firstDisposed;
        for (int i = 1; i <= 30; i++) {
          await frames(1);
          expect(scroll.position.pixels, closeTo(start, .02));
          expect(t.element(source), same(origin));
          final rect = t.getRect(source);
          if (stable.debugDisposed) firstDisposed ??= i;
          if (rect.top >= 880) {
            firstOff ??= i;
            expect(
              rect.intersect(const Rect.fromLTWH(0, 0, 396, 880)).isEmpty,
              true,
            );
            if (!baseline) {
              // _measure runs after the actual painted/clipped layout.
              // The owned ui.Image must already be released at this frame,
              // even though RawImage's previous widget rebuild is deferred.
              expect(
                stable.debugDisposed,
                true,
                reason:
                    'actual decoded handle disposed at first offscreen frame',
              );
              if (i > firstOff)
                expect(
                  frame,
                  findsNothing,
                  reason:
                      'the next actual frame removes RawImage; no late frame may return',
                );
            }
          }
          if (frame.evaluate().isEmpty) firstClear ??= i;
        }
        expect(firstOff, isNotNull);
        debugPrint(
          'GIF layout true firstOff=$firstOff, disposed=$firstDisposed, clear=$firstClear offset=$start',
        );
        if (!baseline) {
          expect(firstDisposed, lessThanOrEqualTo(firstOff!));
          expect(firstClear, lessThanOrEqualTo(firstOff + 1));
        }
        await advancedShot(t, root, name: 'gif-layout-paused-out');
        await t.tapAt(t.getTopLeft(paragraph) + const Offset(54, 24));
        await t.pump();
        await frames(38, io: true);
        for (int i = 0; i < 24 && frame.evaluate().isEmpty; i++)
          await frames(2, io: true);
        expect(frame, findsOneWidget);
        expectSameRect(initial, t.getRect(source));
        expect(scroll.position.pixels, closeTo(start, .02));
        expect(
          find.descendant(of: source, matching: find.byTooltip('播放 GIF')),
          findsOneWidget,
        );
        final still = t.widget<RawImage>(frame).image;
        if (!baseline) expect(still, isNot(same(stable)));
        await frames(8, io: true);
        expect(t.widget<RawImage>(frame).image, same(still));
        await advancedShot(t, root, name: 'gif-layout-paused-return');
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        store.dispose();
        await MediaPlaybackPreferences.setDataSaver(false);
      }
    },
  );
}

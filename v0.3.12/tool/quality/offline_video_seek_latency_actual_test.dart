// Actual 0.3.12 ForumApp + real FFmpeg host H264 frames, no Android FPS claim.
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
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'package:tweaxy/widgets/video_post_actions.dart';
import 'advanced_test_support.dart';
import 'media_route_latency_support.dart';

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
      duration: Duration(seconds: 20),
      buffered: Duration(seconds: 20),
    ),
  );
  Timer? _clock;
  bool closed = false, playing = false, loop = true;
  double gain = 1, speed = 1;
  int ms = 0;
  Completer<void>? seekGate;
  @override
  ValueListenable<ForumVideoStatus> get status => _state;
  void _emit() => _state.value = ForumVideoStatus(
    duration: const Duration(seconds: 20),
    buffered: const Duration(seconds: 20),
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
      ms = (ms + (42 * speed).round()) % 20000;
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
    final target = to.inMilliseconds.clamp(0, 19999);
    trace.add('seek-request:$target');
    final gate = seekGate;
    seekGate = null;
    if (gate != null) await gate.future;
    if (closed) throw StateError('stale seek');
    ms = target;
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
    'real feed fullscreen double-tap five seconds, accepted repeat, opposite direction, canceled drag and original lease',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      await MediaPlaybackPreferences.setDataSaver(false);
      final d = Directory.systemTemp.createTempSync('offline-real-video-seek');
      addTearDown(() => d.deleteSync(recursive: true));
      final media = Directory('${d.path}/forum_media')..createSync();
      final video = '${media.path}/video-123.mp4';
      final images = <ui.Image>[];
      await t.runAsync(() async {
        final output = Directory('${d.path}/decoded')..createSync();
        final long = await Process.run('ffmpeg', [
          '-nostdin',
          '-hide_banner',
          '-loglevel',
          'error',
          '-threads',
          '1',
          '-stream_loop',
          '4',
          '-i',
          'test/fixtures/v4_media/orbit.mp4',
          '-an',
          '-c:v',
          'copy',
          video,
        ]);
        expect(long.exitCode, 0, reason: '${long.stderr}');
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
          'fps=6,scale=240:135',
          '-threads',
          '1',
          '${output.path}/f%03d.png',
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
      expect(images, hasLength(120));
      final drivers = <_RealFrames>[];
      final coordinator = ForumVideoCoordinator(
        createPlayer: (path) {
          expect(path, video);
          final p = _RealFrames(path, images);
          drivers.add(p);
          return p;
        },
      );
      final ts = DateTime.utc(2030, 3, 5).millisecondsSinceEpoch;
      final data = jsonEncode({
        'schema': 1,
        'mine': [
          {
            'id': 'real-seek-video',
            'author': ForumStore.meId,
            'body': '真实轨道运动短片',
            'classId': ForumStore.demoClass,
            'board': '本班级',
            'at': ts,
            'video': video,
          },
          for (var i = 1; i <= 12; i++)
            {
              'id': 'seek-filler-$i',
              'author': ForumStore.meId,
              'body': '后续真实课堂记录 $i',
              'classId': ForumStore.demoClass,
              'board': '本班级',
              'at': ts - i,
            },
        ],
      });
      const channel = MethodChannel('offline.video.seek');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? data : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel);
      await store.load();
      final root = GlobalKey();
      final before = Platform.environment['RDFZ_SEEK_BEFORE'] == '1';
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
        Future<void> frames(int count, {String? prefix}) async {
          for (int i = 0; i < count; i++) {
            await t.pump(const Duration(microseconds: 16667));
            if (prefix != null)
              await advancedShot(
                t,
                root,
                name: '$prefix-${i.toString().padLeft(3, '0')}',
              );
          }
          expect(t.takeException(), isNull);
        }

        await frames(55);
        final tab = find.text('本班').hitTestable();
        if (tab.evaluate().isNotEmpty) {
          await t.tap(tab.first);
          await frames(24);
        }
        final source = find
            .byWidgetPredicate(
              (w) => w is InlineForumVideo && w.postId == 'real-seek-video',
            )
            .hitTestable();
        expect(source, findsOneWidget);
        expect(drivers, hasLength(1));
        final driver = drivers.single;
        expect(driver.playing, true);
        final original = t.getRect(source);
        final originalVideoPixels = find.descendant(
          of: source,
          matching: find.byKey(const ValueKey('review-real-video-pixels')),
        );
        expect(originalVideoPixels, findsOneWidget);
        final originalPixelRect = t.getRect(originalVideoPixels);
        await advancedShot(t, root, name: 'seek-000-feed');
        await t.tap(
          find.descendant(
            of: source,
            matching: find.byKey(const Key('forum-video-card')),
          ),
        );
        await t.pump(Duration.zero);
        final originalSpeed =
            Platform.environment['RDFZ_MEDIA_LATENCY_BEFORE'] == '1';
        final videoTiming = await captureMediaOpen(
          t,
          root,
          prefix: 'feed-video',
          closeTooltip: '关闭视频',
          expectedMs: originalSpeed ? 280 : 220,
          origin: originalPixelRect,
          movingSurface: find.byKey(const ValueKey('review-real-video-pixels')),
        );
        expect(find.byTooltip('关闭视频'), findsOneWidget);
        expect(drivers.single, same(driver));
        final author = find.descendant(
          of: find.byType(VideoPostActions),
          matching: find.text(store.user(ForumStore.meId).name),
        );
        expect(author, findsOneWidget);
        expect(
          t.widget<Text>(author).style!.color,
          before ? const Color(0xfffafafa) : Colors.white,
        );
        if (!before) {
          final touch = find.byKey(const Key('forum-video-seek-surface'));
          final area = t.getRect(touch);
          // A real first side tap disables chrome hit targets in the next
          // rendered frame, not after the double-tap recognition timeout.
          expect(find.byTooltip('暂停视频').hitTestable(), findsWidgets);
          await t.tapAt(Offset(area.left + area.width * .82, area.center.dy));
          await t.pump();
          final panel = find.byKey(const Key('forum-video-chrome-bottom'));
          final gates = find
              .ancestor(of: panel, matching: find.byType(IgnorePointer))
              .evaluate()
              .map((e) => (e.widget as IgnorePointer).ignoring);
          expect(
            gates,
            contains(true),
            reason:
                'first real tap changes actual pointer ownership before any exit fade',
          );
          expect(driver.playing, true);
          await advancedShot(t, root, name: 'seek-first-tap-immediate');
          await frames(20);
          await t.tapAt(area.center);
          await t.pump();
          expect(find.byTooltip('暂停视频').hitTestable(), findsWidgets);
        }
        await t.tap(find.byTooltip('暂停视频').hitTestable().first);
        await frames(8);
        expect(driver.playing, false);
        final start = driver.ms;
        expect(start, lessThan(9000));
        final surface = find.byKey(const Key('forum-video-seek-surface'));
        final cue = find.byKey(const Key('forum-video-skip-cue'));
        final pending = find.byKey(const Key('forum-video-seek-pending'));
        if (before) {
          final right = Offset(335, 410);
          await t.tapAt(right);
          await t.pump(const Duration(milliseconds: 65));
          await t.tapAt(right);
          await frames(25);
          expect(driver.ms, start);
          expect(driver.trace.where((s) => s.startsWith('seek:')), isEmpty);
          await advancedShot(t, root, name: 'seek-before-double-no-seek');
          debugPrint(
            'BEFORE fullscreen double-tap had no actual seek; position=$start',
          );
        } else {
          expect(surface, findsOneWidget);
          final rect = t.getRect(surface);
          final right = Offset(rect.left + rect.width * .81, rect.center.dy);
          final left = Offset(rect.left + rect.width * .19, rect.center.dy);
          final endpoint = find.ancestor(
            of: surface,
            matching: find.byType(InlineForumVideo),
          );
          expect(
            endpoint,
            findsOneWidget,
            reason: 'actual active fullscreen endpoint',
          );
          // The transparent interaction surface deliberately receives taps;
          // RawImage is not itself a touch target. Inspect the actual decoded
          // image within that real route, not hitTestable() on its pixels.
          final pixel = find.descendant(
            of: endpoint,
            matching: find.byKey(
              const ValueKey('review-real-video-pixels'),
              skipOffstage: false,
            ),
            skipOffstage: false,
          );
          expect(pixel, findsOneWidget);
          expect(rect.contains(t.getRect(pixel).center), true);
          final originalImage = t.widget<RawImage>(pixel).image;
          expect(originalImage, isNotNull);
          final gate = Completer<void>();
          driver.seekGate = gate;
          await t.tapAt(right);
          await t.pump(const Duration(milliseconds: 65));
          await t.tapAt(right);
          await t.pump();
          expect(pending, findsOneWidget, reason: 'first actual request frame');
          expect(t.widget<Semantics>(pending).properties.label, '正在定位视频');
          expect(driver.ms, start);
          expect(cue, findsNothing);
          await advancedShot(t, root, name: 'seek-pending-immediate');
          await frames(5, prefix: 'seek-pending');
          expect(driver.trace.last, 'seek-request:${start + 5000}');
          expect(
            driver.ms,
            start,
            reason: 'real decoder future still pending; no fake clock',
          );
          expect(cue, findsNothing, reason: 'no false accepted seek feedback');
          gate.complete();
          await frames(9, prefix: 'seek-ack');
          expect(driver.ms, start + 5000);
          expect(cue, findsOneWidget);
          expect(pending, findsNothing);
          expect(t.widget<Semantics>(cue).properties.label, '前进 5 秒');
          expect(t.widget<RawImage>(pixel).image, isNot(same(originalImage)));
          await t.tapAt(right);
          await frames(8, prefix: 'seek-repeat');
          expect(driver.ms, start + 10000);
          expect(t.widget<Semantics>(cue).properties.label, '前进 10 秒');
          expect(drivers, hasLength(1));
          await frames(55);
          expect(cue, findsNothing);
          await t.tapAt(left);
          await t.pump(const Duration(milliseconds: 65));
          await t.tapAt(left);
          await frames(9, prefix: 'seek-reverse');
          expect(driver.ms, start + 5000);
          expect(t.widget<Semantics>(cue).properties.label, '后退 5 秒');
          await frames(53);
          final seekCount = driver.trace
              .where((s) => s.startsWith('seek:'))
              .length;
          final drag = await t.startGesture(rect.center);
          await drag.moveBy(const Offset(0, 24));
          await t.pump();
          await drag.moveBy(const Offset(0, 54));
          await t.pump();
          await drag.cancel();
          await frames(21);
          expect(find.byTooltip('关闭视频'), findsOneWidget);
          expect(
            driver.trace.where((s) => s.startsWith('seek:')).length,
            seekCount,
          );
          expect(driver.ms, start + 5000);
        }
        await captureMediaClose(
          t,
          root,
          prefix: 'feed-video',
          closeTooltip: '关闭视频',
          route: videoTiming.route,
          expectedMs: originalSpeed ? 230 : 180,
        );
        await frames(3);
        expect(find.byTooltip('关闭视频'), findsNothing);
        expect(drivers.single, same(driver));
        expect(driver.closed, false);
        expectSameRect(original, t.getRect(source));
        await advancedShot(t, root, name: 'seek-return-original');
        if (!before) {
          // A second real fullscreen seek stays pending while the user
          // closes and physically scrolls the original video offscreen.
          expect(driver.playing, false);
          final originalPlayCallsAtReopen = driver.trace
              .where((entry) => entry == 'play')
              .length;
          // On the paused inline card, its center is explicitly Play.
          // The bottom-left open icon is the actual fullscreen control.
          final open = find
              .descendant(of: source, matching: find.byTooltip('打开视频'))
              .hitTestable();
          expect(open, findsOneWidget);
          await t.tap(open);
          await frames(24);
          expect(find.byTooltip('关闭视频'), findsOneWidget);
          expect(surface, findsOneWidget);
          expect(ModalRoute.of(t.element(surface))!.isCurrent, true);
          expect(drivers.single, same(driver));
          expect(driver.playing, false);
          expect(
            driver.trace.where((entry) => entry == 'play').length,
            originalPlayCallsAtReopen,
          );
          final activeRect = t.getRect(surface);
          final point = Offset(
            activeRect.left + activeRect.width * .81,
            activeRect.center.dy,
          );
          final delayed = Completer<void>();
          driver.seekGate = delayed;
          final originalPlayCalls = driver.trace
              .where((v) => v == 'play')
              .length;
          await t.tapAt(point);
          await t.pump(const Duration(milliseconds: 65));
          await t.tapAt(point);
          await frames(5);
          expect(driver.trace.last, startsWith('seek-request:'));
          expect(cue, findsNothing);
          expect(pending, findsOneWidget);
          final closingRoute = ModalRoute.of(t.element(surface))!;
          await t.tap(find.byTooltip('关闭视频').hitTestable());
          await t.pump();
          debugPrint(
            'SEEK pending route first frame current=${closingRoute.isCurrent} status=${closingRoute.animation!.status}',
          );
          expect(closingRoute.isCurrent, false);
          expect(closingRoute.animation!.status, AnimationStatus.reverse);
          expect(
            find.byKey(
              const Key('forum-video-seek-pending'),
              skipOffstage: false,
            ),
            findsNothing,
            reason:
                'noncurrent route must not leave a pending success-like mark',
          );
          await advancedShot(t, root, name: 'seek-pending-close-first-frame');
          await frames(35);
          expect(drivers.single, same(driver));
          await t.timedDragFrom(
            const Offset(345, 680),
            const Offset(0, -820),
            const Duration(milliseconds: 360),
          );
          await frames(42);
          expect(source.hitTestable(), findsNothing);
          expect(driver.closed, true);
          expect(driver.playing, false);
          delayed.complete();
          await frames(3);
          expect(cue, findsNothing);
          expect(pending, findsNothing);
          expect(
            driver.trace.where((v) => v == 'play').length,
            originalPlayCalls,
          );
          expect(
            find.byKey(
              const ValueKey('review-real-video-pixels'),
              skipOffstage: false,
            ),
            findsNothing,
          );
          await advancedShot(t, root, name: 'seek-pending-retired-offscreen');
        }
        debugPrint('SEEK lease=${drivers.length} trace=${driver.trace}');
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
}

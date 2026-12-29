// Actual R4 ForumApp video, real local H264 decoded host pixels and actual volume controls.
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
    'actual fullscreen level adjustment and mute controls remain distinct and actionable, original same video lease',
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
      final before = Platform.environment['RDFZ_VOLUME_BEFORE'] == '1';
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
        await advancedShot(t, root, name: 'seek-000-feed');
        await t.tap(
          find.descendant(
            of: source,
            matching: find.byKey(const Key('forum-video-card')),
          ),
        );
        await frames(24);
        expect(find.byTooltip('关闭视频'), findsOneWidget);
        expect(drivers.single, same(driver));
        final adjustment = find.byTooltip('调整视频音量').hitTestable();
        final volume = find.byKey(const Key('forum-video-volume'));
        expect(adjustment, findsOneWidget);
        expect(driver.gain, 0);
        expect(find.byTooltip('开启声音').hitTestable(), findsWidgets);
        final glyph = find.descendant(
          of: adjustment,
          matching: find.byIcon(
            before ? Icons.volume_up_outlined : Icons.tune_rounded,
          ),
        );
        expect(glyph, findsOneWidget);
        await advancedShot(t, root, name: 'volume-000-muted');
        await t.tap(adjustment);
        await t.pump();
        expect(volume, findsOneWidget);
        expect(find.text('音量'), findsOneWidget);
        expect(t.widget<Slider>(volume).value, 0);
        await advancedShot(t, root, name: 'volume-001-slider-real-open');
        final rect = t.getRect(volume);
        final gesture = await t.startGesture(
          Offset(rect.left + 20, rect.center.dy),
        );
        await gesture.moveTo(
          Offset(rect.left + rect.width * .72, rect.center.dy),
        );
        await t.pump();
        await gesture.up();
        await frames(8);
        expect(driver.gain, greaterThan(.3));
        expect(driver.gain, lessThan(.95));
        expect(t.widget<Slider>(volume).value, closeTo(driver.gain, .01));
        expect(drivers.single, same(driver));
        await advancedShot(t, root, name: 'volume-002-real-level');
        await t.tap(adjustment);
        await t.pump();
        expect(volume, findsNothing);
        final mute = find.byTooltip('静音').hitTestable();
        expect(mute, findsWidgets);
        await t.tap(mute.first);
        await frames(7);
        expect(driver.gain, 0);
        expect(find.byTooltip('开启声音').hitTestable(), findsWidgets);
        expect(
          glyph,
          findsOneWidget,
          reason: 'adjustment icon is fixed, not an opposing mute state',
        );
        await advancedShot(t, root, name: 'volume-003-muted-again');
        await t.tap(find.byTooltip('关闭视频').hitTestable());
        await frames(38);
        expect(find.byTooltip('关闭视频'), findsNothing);
        expect(drivers.single, same(driver));
        expect(driver.closed, false);
        expectSameRect(original, t.getRect(source));
        debugPrint(
          'Actual audio level/mute trace=${driver.trace}, same driver',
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
}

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
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';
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

Future<Object?> platformBack(
  String method, [
  Map<String, Object?>? args,
]) async {
  const codec = StandardMethodCodec();
  ByteData? answer;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        'flutter/backgesture',
        codec.encodeMethodCall(MethodCall(method, args)),
        (data) => answer = data,
      );
  return answer == null ? null : codec.decodeEnvelope(answer!);
}

Map<String, Object?> gesture(double progress, {int edge = 0}) => {
  'touchOffset': <double>[edge == 0 ? 5 : 391, 300],
  'progress': progress,
  'swipeEdge': edge,
};

void main() {
  testWidgets(
    'actual video body detail preserves independent clock, decoder, fullscreen and real reading anchor',
    (t) async {
      advancedViewport(t);
      final oldPlatform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      t.view.systemGestureInsets = const FakeViewPadding(left: 48, right: 48);
      addTearDown(() => debugDefaultTargetPlatformOverride = oldPlatform);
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
      final appearance = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      )..setMotion(MotionStyle.vivid);
      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumVideoScope(
              coordinator: coordinator,
              child: ForumApp(store: store, appearance: appearance),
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
        // Genuine hand scroll, not direct controller jump; require the
        // body and its real authorized decoder to remain available.
        await t.timedDragFrom(
          const Offset(345, 695),
          const Offset(0, -55),
          const Duration(milliseconds: 460),
        );
        await frames(14);
        final caption = find.text('真实轨道运动短片').hitTestable();
        expect(source, findsOneWidget);
        expect(caption, findsOneWidget);
        final element = t.element(source);
        final scroll = Scrollable.of(element, axis: Axis.vertical);
        final controller = scroll.widget.controller;
        final original = t.getRect(source);
        final pixels = scroll.position.pixels;
        expect(pixels, greaterThan(8));
        final trace = driver.trace.toList();
        final time = driver.ms;
        final observations = <double>[];
        void sampleAnchor() {
          if (scroll.mounted) {
            observations.add(scroll.position.pixels);
            expect(scroll.widget.controller, same(controller));
          }
        }

        await advancedShot(t, root, name: 'video-clock-source');
        await t.tap(caption);
        await t.pump();
        final detail = find.byType(PostDetailScreen);
        for (int i = 0; i < 4 && detail.evaluate().isEmpty; i++) {
          await t.pump();
        }
        expect(detail, findsOneWidget);
        final route = ModalRoute.of(t.element(detail))!;
        expect(route, isA<ForumMaterialPageRoute<void>>());
        expect(route.transitionDuration.inMilliseconds, 260);
        expect(route.reverseTransitionDuration.inMilliseconds, 220);
        final animation = route.animation!;
        await frames(5, prefix: 'video-clock-push');
        expect(animation.value, inExclusiveRange(0, 1));
        expect(await platformBack('startBackGesture', gesture(0)), false);
        expect(drivers.single, same(driver));
        expect(driver.trace, trace);
        await frames(14, prefix: 'video-clock-entry');
        expect(animation.status, AnimationStatus.completed);
        final detailVideo = find
            .byKey(const ValueKey('detail-video-real-seek-video'))
            .hitTestable();
        expect(detailVideo, findsOneWidget);
        expect(drivers.single, same(driver));
        expect(driver.playing, isTrue);
        expect(driver.trace, trace);
        expect((driver.ms - time + 20000) % 20000, greaterThan(150));
        sampleAnchor();

        // True platform progress/return/cancel, using the current short
        // scene's actual preview geometry rather than the old linear rule.
        expect(
          await platformBack('startBackGesture', gesture(0, edge: 1)),
          true,
        );
        await platformBack('updateBackGestureProgress', gesture(.4, edge: 1));
        await frames(2, prefix: 'video-clock-held');
        expect(animation.value, closeTo(1 - PageReturnMotion.preview(.4), .03));
        final held = animation.value;
        await platformBack('updateBackGestureProgress', gesture(.12, edge: 1));
        await frames(2);
        expect(animation.value, greaterThan(held));
        await platformBack('cancelBackGesture');
        await frames(20, prefix: 'video-clock-cancel');
        expect(route.isCurrent, isTrue);
        expect(animation.status, AnimationStatus.completed);
        expect(driver.trace, trace);
        expect(drivers.single, same(driver));
        sampleAnchor();

        final fullOpen = find
            .descendant(of: detailVideo, matching: find.byTooltip('全屏视频'))
            .hitTestable();
        expect(fullOpen, findsOneWidget);
        await t.tap(fullOpen);
        await frames(16, prefix: 'video-clock-fullscreen');
        final close = find.byTooltip('关闭视频').hitTestable();
        expect(close, findsOneWidget);
        final fullRoute = ModalRoute.of(t.element(close))!;
        expect(fullRoute.transitionDuration.inMilliseconds, 220);
        expect(fullRoute.reverseTransitionDuration.inMilliseconds, 180);
        expect(drivers.single, same(driver));
        expect(driver.trace, trace);
        await t.tap(close);
        await t.pump();
        expect(fullRoute.isCurrent, isFalse);
        expect(fullRoute.animation!.status, AnimationStatus.reverse);
        await frames(15, prefix: 'video-clock-return-detail');
        expect(close, findsNothing);
        expect(detailVideo, findsOneWidget);
        expect(drivers.single, same(driver));
        expect(driver.trace, trace);
        sampleAnchor();

        expect(await platformBack('startBackGesture', gesture(0)), true);
        await platformBack('updateBackGestureProgress', gesture(.43));
        await frames(2, prefix: 'video-clock-commit-held');
        expect(
          route.animation!.value,
          closeTo(1 - PageReturnMotion.preview(.43), .03),
        );
        await platformBack('commitBackGesture');
        await t.pump();
        expect(route.isCurrent, isFalse);
        expect(animation.status, AnimationStatus.reverse);
        var finish = 0;
        while (animation.status != AnimationStatus.dismissed && finish < 38) {
          await frames(
            1,
            prefix:
                'video-clock-return-feed-${finish.toString().padLeft(2, '0')}',
          );
          sampleAnchor();
          finish++;
        }
        expect(animation.status, AnimationStatus.dismissed);
        await t.pump();
        expect(detail, findsNothing);
        expect(source, findsOneWidget);
        expect(t.element(source), same(element));
        final actualScroll = Scrollable.of(
          t.element(source),
          axis: Axis.vertical,
        );
        expect(actualScroll, same(scroll));
        expect(actualScroll.widget.controller, same(controller));
        expect(actualScroll.position.pixels, closeTo(pixels, .01));
        for (final observation in observations) {
          expect(observation, closeTo(pixels, .01));
        }
        expectSameRect(original, t.getRect(source));
        expect(drivers.single, same(driver));
        expect(driver.playing, isTrue);
        expect(driver.closed, isFalse);
        expect(driver.trace, trace);
        await advancedShot(t, root, name: 'video-clock-return-real-anchor');
        debugPrint(
          'R5 VIDEO ROUTE guard detail=260/220 fullscreen=220/180 '
          'sameState=true sameController=true sameElement=true pixels=$pixels '
          'samples=$observations sameDriver=${drivers.length} trace=$trace',
        );

        await t.timedDragFrom(
          const Offset(345, 695),
          const Offset(0, -820),
          const Duration(milliseconds: 460),
        );
        await frames(38);
        expect(driver.closed, isTrue);
        expect(driver.playing, isFalse);
        expect(drivers, hasLength(1));
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        coordinator.dispose();
        appearance.dispose();
        store.dispose();
        for (final im in images) im.dispose();
        debugDefaultTargetPlatformOverride = oldPlatform;
        await MediaPlaybackPreferences.setDataSaver(false);
      }
    },
  );
}

// Independent integrated review: actual ForumApp, real local attachment paths,
// real H.264 pixels decoded by FFmpeg (test-only driver) and Flutter GIF codec.
// No claim of Android MediaCodec, AudioManager or device performance validation.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/media/controlled_gif.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'advanced_test_support.dart';

class _CountedNotifier<T> extends ValueNotifier<T> {
  _CountedNotifier(super.value);
  int listenerCount = 0;
  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    listenerCount++;
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    listenerCount--;
  }
}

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
  final _state = _CountedNotifier(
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
          frames[(v.position.inMilliseconds * 24 ~/ 1000).clamp(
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

class _Fixture {
  _Fixture(this.t);
  final WidgetTester t;
  late Directory dir, media;
  late String video, secretVideo, gif;
  late List<String> photos;
  late ForumStore store;
  late ForumVideoCoordinator coordinator;
  final drivers = <_RealFrames>[];
  final decoded = <ui.Image>[];
  final root = GlobalKey();
  final discarded = <String>[];
  final now = DateTime.utc(2030, 3, 15);
  final channel = const MethodChannel('campus.media.review.fixture');
  Directory? out;
  int shotCount = 0;

  Future<void> setup({required bool withVideo}) async {
    advancedViewport(t);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    t.view.systemGestureInsets = const FakeViewPadding(left: 48, right: 48);
    await advancedCjk(t);
    await MediaPlaybackPreferences.setDataSaver(false);
    final requested = Platform.environment['TG_MEDIA_LOCALITY_DIR'];
    if (requested != null)
      out = Directory(requested)..createSync(recursive: true);
    await t.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('rdfz-media-actual-review');
      media = await Directory('${dir.path}/forum_media').create();
      video = '${media.path}/video-101.mp4';
      secretVideo = '${media.path}/video-999.mp4';
      gif = '${media.path}/photo-101.img';
      await File('test/fixtures/v4_media/orbit.mp4').copy(video);
      await File(video).copy(secretVideo);
      await File('test/fixtures/v4_media/photo-1.img').copy(gif);
      photos = [
        for (var i = 0; i < 3; i++) '${media.path}/photo-${201 + i}.img',
      ];
      for (var i = 0; i < photos.length; i++) {
        // Three original distinct geometric stills; no student/private images.
        final recorder = ui.PictureRecorder();
        final c = Canvas(recorder);
        const colors = [
          Color(0xff324d53),
          Color(0xffb3734f),
          Color(0xffbdaf73),
        ];
        c.drawRect(
          const Rect.fromLTWH(0, 0, 480, 300),
          Paint()..color = colors[i],
        );
        c.drawCircle(
          Offset(100 + i * 135.0, 150),
          64,
          Paint()..color = const Color(0xfff0ebe0),
        );
        c.drawRect(
          Rect.fromLTWH(26, 260, 80.0 * (i + 1), 8),
          Paint()..color = const Color(0xfff0ebe0),
        );
        final pic = recorder.endRecording();
        final img = await pic.toImage(480, 300);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        await File(photos[i]).writeAsBytes(
          bytes!.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
        img.dispose();
        pic.dispose();
      }
      if (withVideo) {
        final frameDir = await Directory('${dir.path}/decoded').create();
        final p = await Process.run('ffmpeg', [
          '-nostdin',
          '-hide_banner',
          '-loglevel',
          'error',
          '-threads',
          '1',
          '-i',
          video,
          '-threads',
          '1',
          '${frameDir.path}/f%03d.png',
        ]);
        if (p.exitCode != 0)
          throw StateError('H.264 fixture decode failed: ${p.stderr}');
        final files = frameDir.listSync().whereType<File>().toList()
          ..sort((a, b) => a.path.compareTo(b.path));
        for (final f in files) {
          final codec = await ui.instantiateImageCodec(await f.readAsBytes());
          decoded.add((await codec.getNextFrame()).image);
          codec.dispose();
        }
        await frameDir.delete(recursive: true);
      }
    });
    if (withVideo) expect(decoded, hasLength(96));
    final ts = now.millisecondsSinceEpoch;
    Map<String, Object?> row(
      String id,
      String body,
      int order, {
      String? video,
      List<String>? images,
      String? classId,
    }) => {
      'id': id,
      'author': ForumStore.meId,
      'body': body,
      'board': '本班级',
      'classId': classId ?? ForumStore.demoClass,
      'at': ts - order,
      if (video != null) 'video': video,
      if (images != null) 'image': images.first,
      if (images != null && images.length > 1) 'images': images,
    };
    var saved = jsonEncode({
      'schema': 1,
      'mine': [
        if (withVideo) row('review-video', '轨道运动：一段本班视频', 1, video: video),
        if (withVideo) row('review-gif', '弹跳实验 GIF：观察位置变化', 2, images: [gif]),
        row('review-photos', '三张不同的实验记录', 3, images: photos),
        row(
          'review-other-class',
          '其他班级不可见',
          0,
          video: secretVideo,
          classId: 'foreign-class-review',
        ),
        for (var i = 0; i < 8; i++) row('review-filler-$i', '班内记录 $i', 10 + i),
      ],
    });
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'read':
          return saved;
        case 'save':
          saved = call.arguments as String;
          return null;
        case 'discardPhoto':
          discarded.add(call.arguments as String);
          return null;
        default:
          return null;
      }
    });
    addTearDown(() => m.setMockMethodCallHandler(channel, null));
    store = ForumStore(channel: channel, clock: () => now);
    await store.load();
    expect(store.loadError, isNull);
    expect(store.postById('review-other-class'), isNull);
    coordinator = ForumVideoCoordinator(
      createPlayer: (path) {
        expect(
          withVideo,
          true,
          reason:
              'photos-only fixture must never create a private video decoder',
        );
        expect(
          path,
          video,
          reason: 'a foreign-class attachment must never lease a decoder',
        );
        final driver = _RealFrames(path, decoded);
        drivers.add(driver);
        return driver;
      },
    );
    await t.pumpWidget(
      RepaintBoundary(
        key: root,
        child: ForumVideoScope(
          coordinator: coordinator,
          child: ForumApp(store: store),
        ),
      ),
    );
    await advance(28, realIo: true);
    // The maintained shell enters its normal class timeline.
    final classTab = find.text('本班').hitTestable();
    if (classTab.evaluate().isNotEmpty) {
      await t.tap(classTab.first);
      await advance(11, realIo: true);
    }
    expect(find.text('其他班级不可见', skipOffstage: false), findsNothing);
  }

  Future<void> advance(
    int count, {
    bool realIo = false,
    bool capture = false,
  }) async {
    for (var i = 0; i < count; i++) {
      await t.pump(const Duration(milliseconds: 50));
      if (realIo)
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      if (capture && out != null)
        await save('frame-${(shotCount++).toString().padLeft(4, "0")}');
    }
    await t.pump();
    expect(t.takeException(), isNull);
  }

  Future<void> save(String name) async {
    if (out == null) return;
    final rb =
        root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await t.runAsync(() async {
      final im = await rb.toImage(pixelRatio: 1.5);
      final bytes = await im.toByteData(format: ui.ImageByteFormat.png);
      File('${out!.path}/$name.png').writeAsBytesSync(
        bytes!.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      im.dispose();
    });
  }

  Future<void> tapTip(String text) async {
    final f = find.byTooltip(text).hitTestable();
    expect(f, findsWidgets, reason: text);
    await t.tap(f.first);
    await advance(2);
  }

  Future<void> close() async {
    try {
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      coordinator.dispose();
      store.dispose();
      await MediaPlaybackPreferences.setDataSaver(false);
      for (final image in decoded) image.dispose();
      await t.runAsync(() => dir.delete(recursive: true));
      expect(t.takeException(), isNull);
    } finally {
      // Flutter checks global debug invariants before package:test tearDown.
      debugDefaultTargetPlatformOverride = null;
    }
  }
}

Future<int> _pixelHash(WidgetTester t, ui.Image image) async {
  // Real decoded RGBA, not a frame counter or a fabricated playback icon.
  final result = await t.runAsync(() async {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bytes == null) throw StateError('No decoded pixel data');
    var hash = 17;
    for (var i = 0; i < bytes.lengthInBytes; i += 31) {
      hash = (hash * 31 + bytes.getUint8(i)) & 0x7fffffff;
    }
    return hash;
  });
  return result!;
}

void main() {
  testWidgets(
    'Telegram-inspired media: actual GIF/video local updates and reversible fullscreen chrome',
    (t) async {
      final f = _Fixture(t);
      await f.setup(withVideo: true);
      final optimized = Platform.environment['TG_MEDIA_OPTIMIZED'] != '0';
      final observations = <String, Object?>{};
      try {
        await f.advance(14, realIo: true);
        final video = find
            .byWidgetPredicate(
              (w) => w is InlineForumVideo && w.postId == 'review-video',
            )
            .hitTestable();
        final gif = find
            .byWidgetPredicate(
              (w) => w is ControlledGifPhoto && w.source == f.gif,
            )
            .hitTestable();
        expect(video, findsOneWidget);
        expect(gif, findsOneWidget);
        final d = f.drivers.single;
        expect(d.playing, true);
        final mute = find
            .descendant(
              of: video,
              matching: find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == '开启声音',
              ),
            )
            .hitTestable();
        final gifTip = find
            .descendant(
              of: gif,
              matching: find.byWidgetPredicate(
                (w) => w is Tooltip && w.message == '暂停 GIF',
              ),
            )
            .hitTestable();
        final gifPixels = find.descendant(
          of: gif,
          matching: find.byType(RawImage),
        );
        final slider = find.byKey(const Key('forum-video-progress'));
        // The X-style inline player exposes a remaining-seconds badge.
        // Only the expanded player owns a seek slider.
        expect(slider, findsNothing);
        final badges = <String>{};
        expect(mute, findsOneWidget);
        expect(gifTip, findsOneWidget);
        expect(gifPixels, findsOneWidget);
        final videoControlWidgets = <Widget>{};
        final gifControlWidgets = <Widget>{};
        final gifFrameHandles = <ui.Image>{};
        final gifPixelHashes = <int>{};
        final videoPixelHashes = <int>{};
        final progressValues = <double>{};
        final dirty = <String, int>{};
        final prior = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          prior?.call(element, builtOnce);
          final w = element.widget;
          final bucket = w is IconButton && w.tooltip == '开启声音'
              ? 'videoMuteDirty'
              : w is Tooltip && w.message == '暂停 GIF'
              ? 'gifControlDirty'
              : w is ControlledGifPhoto
              ? 'gifRootDirty'
              : w is Slider && w.key == const Key('forum-video-progress')
              ? 'progressDirty'
              : null;
          if (bucket != null) dirty[bucket] = (dirty[bucket] ?? 0) + 1;
        };
        try {
          for (var i = 0; i < 24; i++) {
            await t.pump(const Duration(milliseconds: 50));
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)),
            );
            await t.pump();
            videoControlWidgets.add(t.widget(mute));
            gifControlWidgets.add(t.widget(gifTip));
            final gifFrame = t.widget<RawImage>(gifPixels).image!;
            gifFrameHandles.add(gifFrame);
            if (i % 4 == 0) {
              gifPixelHashes.add(await _pixelHash(t, gifFrame));
              final raw = find.descendant(
                of: video,
                matching: find.byKey(
                  const ValueKey('review-real-video-pixels'),
                ),
              );
              videoPixelHashes.add(
                await _pixelHash(t, t.widget<RawImage>(raw).image!),
              );
            }
            final status = d.status.value;
            progressValues.add(status.position.inMilliseconds.toDouble());
            final seconds =
                ((status.duration - status.position).inMilliseconds / 1000)
                    .ceil();
            final badge = ' 0:${seconds.toString().padLeft(2, '0')}';
            expect(
              find.descendant(of: video, matching: find.text(badge)),
              findsOneWidget,
            );
            badges.add(badge);
          }
        } finally {
          debugOnRebuildDirtyWidget = prior;
        }
        expect(
          progressValues.length,
          greaterThan(8),
          reason: 'actual video time changed',
        );
        expect(
          gifFrameHandles.length,
          greaterThan(3),
          reason: 'actual GIF decoded and displayed distinct frames',
        );
        expect(badges.length, greaterThan(1));
        expect(gifPixelHashes.length, greaterThan(2));
        expect(videoPixelHashes.length, greaterThan(2));
        observations.addAll({
          'samples': 24,
          'gifDistinctDecodedPixelHashes': gifPixelHashes.length,
          'videoDistinctDecodedPixelHashes': videoPixelHashes.length,
          'videoControlWidgetInstances': videoControlWidgets.length,
          'gifControlWidgetInstances': gifControlWidgets.length,
          'progressDistinctValues': progressValues.length,
          'gifDistinctFrameHandles': gifFrameHandles.length,
          'dirtyBuildCallbacks': dirty,
          'inlineStatusListeners': d._state.listenerCount,
        });
        if (optimized) {
          expect(
            videoControlWidgets,
            hasLength(1),
            reason: 'static control identity must not follow progress ticks',
          );
          expect(
            gifControlWidgets,
            hasLength(1),
            reason: 'static GIF control identity must not follow image decode',
          );
          expect(dirty['videoMuteDirty'] ?? 0, 0);
          expect(dirty['gifRootDirty'] ?? 0, 0);
        }
        if (f.out != null) {
          File('${f.out!.path}/locality-inline.json').writeAsStringSync(
            const JsonEncoder.withIndent('  ').convert(observations),
          );
        }
        await f.save('01-live-inline-media');
        final trace = d.trace.toList();
        await t.tap(find.byTooltip('全屏视频').hitTestable().first);
        await t.pump();
        await f.advance(9);
        expect(f.drivers.single, same(d));
        expect(d.trace, trace);
        final close = find.byTooltip('关闭视频');
        expect(close, findsOneWidget);
        expect(slider, findsOneWidget);
        expect(
          t.widget<Slider>(slider).value,
          d.position.inMilliseconds.toDouble(),
        );
        final panel = find.byKey(const Key('forum-video-chrome-bottom'));
        // The actual video pixels are behind its transparent tap surface.
        // Hit-testing RawImage itself is intentionally false; use its real
        // painted bounds to place a tap on the overlaid gesture detector.
        final fullscreenPixels = find.byKey(
          const ValueKey('review-real-video-pixels'),
        );
        expect(fullscreenPixels, findsWidgets);
        final center = t.getCenter(fullscreenPixels.last);
        final statusListenersAtRest = d._state.listenerCount;
        observations['fullStatusListenersVisible'] = statusListenersAtRest;
        await f.save('02-full-controls-visible');
        if (optimized) {
          expect(panel, findsOneWidget);
          expect(
            t.widget<FadeTransition>(panel).opacity.value,
            closeTo(1, .001),
          );
        }

        // A real touch sequence at the same virtual cadence for both versions:
        // 0ms hide, 40ms reverse, 200ms hide again. Capture the original
        // Flutter engine pixels every 20ms, not interpolated mock frames.
        var frameIndex = 0;
        Future<void> sampledFrame() async {
          await f.save(
            'chrome-motion-${(frameIndex++).toString().padLeft(3, "0")}',
          );
        }

        Future<void> tick() async {
          await t.pump(const Duration(milliseconds: 20));
          await sampledFrame();
        }

        await sampledFrame();
        await t.tapAt(center);
        await t.pump();
        expect(
          find.byTooltip('退出全屏').hitTestable(),
          findsNothing,
          reason: 'outgoing controls immediately stop intercepting taps',
        );
        await tick();
        await tick();
        double? held;
        if (optimized) {
          expect(panel, findsOneWidget);
          held = t.widget<FadeTransition>(panel).opacity.value;
          expect(held, inExclusiveRange(0, 1));
          observations['hide40Opacity'] = held;
        }
        await f.save('03-chrome-hiding-40ms');

        // Reverse mid-flight with the same real tap in both versions.
        await t.tapAt(center);
        await t.pump();
        if (optimized) {
          expect(
            t.widget<FadeTransition>(panel).opacity.value,
            closeTo(held!, .05),
          );
        }
        await tick();
        if (optimized) {
          final reversed = t.widget<FadeTransition>(panel).opacity.value;
          expect(reversed, greaterThan(held!));
          observations['reverse20Opacity'] = reversed;
        }
        await f.save('04-chrome-reversing-20ms');
        for (var i = 0; i < 7; i++) {
          await tick();
        }
        if (optimized) {
          expect(
            t.widget<FadeTransition>(panel).opacity.value,
            closeTo(1, .001),
          );
        }
        await t.tapAt(center);
        await t.pump();
        for (var i = 0; i < 8; i++) {
          await tick();
        }
        expect(find.byTooltip('退出全屏').hitTestable(), findsNothing);
        if (optimized) {
          expect(
            panel,
            findsNothing,
            reason: 'faded chrome actually unsubscribes/unmounts',
          );
          expect(d._state.listenerCount, lessThan(statusListenersAtRest));
        }
        observations['chromeFrameCadenceMs'] = 20;
        observations['chromeCapturedFrames'] = frameIndex;
        observations['chromeRealTouchesMs'] = [0, 40, 200];
        observations['fullStatusListenersHidden'] = d._state.listenerCount;
        expect(f.drivers.single, same(d));
        expect(d.playing, true);
        expect(d.trace, trace);
        // This fixture is an authorized class post. Its visible frame
        // stays still behind a covering route, without a running decoder.
        final covered = find.descendant(
          of: find.byWidgetPredicate(
            (w) => w is ControlledGifPhoto && w.source == f.gif,
            skipOffstage: false,
          ),
          matching: find.byType(RawImage, skipOffstage: false),
          skipOffstage: false,
        );
        expect(covered, findsOneWidget);
        final heldFrame = t.widget<RawImage>(covered).image!;
        final priorVideo = d.position;
        await f.advance(12, realIo: true);
        expect(t.widget<RawImage>(covered).image, same(heldFrame));
        expect(heldFrame.debugDisposed, isFalse);
        expect(d.position, isNot(priorVideo));
        await f.save('05-full-controls-hidden');

        // A returning public post should still show the authorized pixel.
        await t.tap(close);
        await t.pump();
        await t.pump(const Duration(milliseconds: 240));
        var returnPumps = 0;
        for (; returnPumps < 20; returnPumps++) {
          await t.pump(const Duration(milliseconds: 25));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump();
          if (gifPixels.evaluate().isNotEmpty) break;
        }
        expect(gifPixels, findsOneWidget);
        expect(f.drivers.single, same(d));
        expect(d.playing, true);
        observations['returnGif25msPumpsUntilFirstPixel'] = returnPumps + 1;
        await f.save('06-return-gif-real-first-pixel');
        await f.advance(10, realIo: true);
        expect(gifTip.hitTestable(), findsOneWidget);
        await t.tap(gifTip);
        await f.advance(2);
        expect(
          find
              .descendant(of: gif, matching: find.byTooltip('播放 GIF'))
              .hitTestable(),
          findsOneWidget,
        );
        await t.timedDragFrom(
          const Offset(345, 688),
          const Offset(0, -650),
          const Duration(milliseconds: 550),
        );
        await f.advance(12, realIo: true);
        expect(
          d.closed,
          true,
          reason: 'real offscreen video decoder is released after chrome work',
        );
        expect(d.playing, false);
        expect(f.drivers, hasLength(1));
        observations['videoReleasedOnScroll'] = true;
        if (f.out != null) {
          File('${f.out!.path}/locality.json').writeAsStringSync(
            const JsonEncoder.withIndent('  ').convert(observations),
          );
        }
      } finally {
        await f.close();
      }
    },
  );
}

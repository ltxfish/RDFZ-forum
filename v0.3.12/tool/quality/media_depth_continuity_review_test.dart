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
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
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
    final requested = Platform.environment['MEDIA_DEPTH_REVIEW_DIR'];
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

  Future<void> pop() async {
    await t.binding.handlePopRoute();
    await advance(8);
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

Future<Object?> _platformBack(
  String method, [
  Map<String, Object?>? args,
]) async {
  const codec = StandardMethodCodec();
  ByteData? reply;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        'flutter/backgesture',
        codec.encodeMethodCall(MethodCall(method, args)),
        (data) => reply = data,
      );
  return reply == null ? null : codec.decodeEnvelope(reply!);
}

Map<String, Object?> _gesture(double progress, {int edge = 0}) => {
  'touchOffset': <double>[edge == 0 ? 5 : 787, 300],
  'progress': progress,
  'swipeEdge': edge,
};
void main() {
  testWidgets(
    'real feed → body detail → canceled edge-back → fullscreen → detail → exact feed anchor, uninterrupted original decoder',
    (t) async {
      final f = _Fixture(t);
      await f.setup(withVideo: true);
      try {
        final feedVideo = find
            .byWidgetPredicate(
              (w) => w is InlineForumVideo && w.postId == 'review-video',
            )
            .hitTestable();
        final caption = find.text('轨道运动：一段本班视频').hitTestable();
        expect(feedVideo, findsOneWidget);
        // The initial scroll is a real user finger gesture, not a jumpTo or
        // a synthetic standalone ListView; video remains in its visible area.
        await t.timedDragFrom(
          const Offset(345, 688),
          const Offset(0, -61),
          const Duration(milliseconds: 460),
        );
        await f.advance(10, realIo: true);
        expect(feedVideo, findsOneWidget);
        expect(caption, findsOneWidget);
        final position = Scrollable.of(
          t.element(feedVideo),
          axis: Axis.vertical,
        ).position;
        final originalPixels = position.pixels;
        final beforeRect = t.getRect(feedVideo);
        expect(
          originalPixels,
          greaterThan(10),
          reason: 'the original feed position is nonzero',
        );
        final sourceHero = find
            .descendant(of: feedVideo, matching: find.byType(Hero))
            .first;
        final tag = t.widget<Hero>(sourceHero).tag;
        final d = f.drivers.single;
        expect(d.playing, true);
        expect(d.gain, 0);
        await f.advance(6, capture: true);
        await f.save('01-feed-before-enter');
        final before = d.ms;
        final trace = d.trace.toList();
        // This is the actual post-body entry the user requested.
        await t.tap(caption);
        await t.pump();
        await t.pump(const Duration(milliseconds: 80));
        final detail = find.byType(PostDetailScreen);
        expect(detail, findsOneWidget);
        final incomingRoute = ModalRoute.of(t.element(detail))!;
        expect(incomingRoute, isA<ForumMaterialPageRoute<void>>());
        final incoming = incomingRoute.animation!;
        expect(incoming.value, inExclusiveRange(0, 1));
        final incomingAmount = incoming.value;
        expect(
          await _platformBack('startBackGesture', _gesture(0)),
          false,
          reason:
              'an active Flutter Hero push safely declines early prediction',
        );
        expect(incoming.value, closeTo(incomingAmount, .001));
        expect(f.drivers.single, same(d));
        expect(d.playing, true);
        await f.save('02-incoming-detail-safe');
        await f.advance(10, capture: true);
        final detailVideo = find
            .byKey(const ValueKey('detail-video-review-video'))
            .hitTestable();
        expect(detail, findsOneWidget);
        expect(detailVideo, findsOneWidget);
        expect(
          f.drivers.single,
          same(d),
          reason: 'must not create a replacement detail decoder',
        );
        expect(d.closed, false);
        expect(d.playing, true);
        expect(d.gain, 0);
        expect(
          t
              .widget<Hero>(
                find
                    .descendant(of: detailVideo, matching: find.byType(Hero))
                    .first,
              )
              .tag,
          same(tag),
        );
        expect(
          (d.ms - before + 4000) % 4000,
          inInclusiveRange(370, 1000),
          reason:
              'time advances through the same visible frames, not seek/restart',
        );
        expect(
          d.trace,
          trace,
          reason: 'opening detail must not pause, reinitialize, remute or seek',
        );
        await f.save('02-detail-original-decoder');

        // Real Android SDK platform messages, not a vacuous mouse drag.
        // Hold, reverse the same gesture, then cancel back to the same route.
        final animation = ModalRoute.of(t.element(detail))!.animation!;
        expect(animation.value, closeTo(1, .001));
        expect(
          await _platformBack('startBackGesture', _gesture(0, edge: 1)),
          true,
        );
        await _platformBack(
          'updateBackGestureProgress',
          _gesture(.30, edge: 1),
        );
        await t.pump();
        final held = animation.value;
        expect(held, closeTo(.70, .03));
        expect(f.drivers.single, same(d));
        expect(d.playing, true);
        await f.advance(2, capture: true);
        await f.save('03-held-edge-back');
        await _platformBack(
          'updateBackGestureProgress',
          _gesture(.12, edge: 1),
        );
        await t.pump();
        expect(animation.value, greaterThan(held));
        await _platformBack('cancelBackGesture');
        await f.advance(12, capture: true);
        expect(detail, findsOneWidget);
        expect(animation.value, closeTo(1, .01));
        expect(d.trace, trace);
        expect(d.playing, true);

        // Enter fullscreen from *detail*, not from the feed. The exact Hero tag
        // and playback driver are the same across all three depths.
        final beforeFull = d.ms;
        await t.tap(find.byTooltip('全屏视频').hitTestable().first);
        await t.pump();
        await f.advance(9, capture: true);
        expect(find.byTooltip('关闭视频'), findsOneWidget);
        expect(f.drivers.single, same(d));
        expect((d.ms - beforeFull + 4000) % 4000, inInclusiveRange(270, 670));
        expect(d.trace, trace);
        await f.save('04-fullscreen-same-driver');
        final fullRoute = ModalRoute.of(t.element(find.byTooltip('关闭视频')))!;
        expect(fullRoute, isA<PageRouteBuilder<void>>());
        expect(fullRoute.opaque, false);
        final fullAnimation = fullRoute.animation!;
        expect(await _platformBack('startBackGesture', _gesture(0)), true);
        await _platformBack('updateBackGestureProgress', _gesture(.36));
        await t.pump();
        final fullHeld = fullAnimation.value;
        expect(fullHeld, closeTo(.64, .03));
        await f.advance(2, capture: true);
        expect(f.drivers.single, same(d));
        expect(d.playing, true);
        await _platformBack('updateBackGestureProgress', _gesture(.16));
        await t.pump();
        expect(fullAnimation.value, greaterThan(fullHeld));
        await _platformBack('cancelBackGesture');
        await f.advance(9, capture: true);
        expect(find.byTooltip('关闭视频'), findsOneWidget);
        expect(fullAnimation.value, closeTo(1, .01));
        expect(d.trace, trace);
        expect(
          await _platformBack('startBackGesture', _gesture(0, edge: 1)),
          true,
        );
        await _platformBack(
          'updateBackGestureProgress',
          _gesture(.53, edge: 1),
        );
        await f.advance(2, capture: true);
        await _platformBack('commitBackGesture');
        await f.advance(9, capture: true);
        expect(detail, findsOneWidget);
        expect(detailVideo, findsOneWidget);
        expect(find.byTooltip('关闭视频'), findsNothing);
        expect(f.drivers.single, same(d));
        expect(d.playing, true);
        await f.save('05-return-to-detail');

        expect(await _platformBack('startBackGesture', _gesture(0)), true);
        await _platformBack('updateBackGestureProgress', _gesture(.43));
        await f.advance(2, capture: true);
        expect(f.drivers.single, same(d));
        await _platformBack('commitBackGesture');
        await f.advance(11, capture: true);
        expect(detail, findsNothing);
        expect(feedVideo, findsOneWidget);
        expect(f.drivers.single, same(d));
        expect(d.playing, true);
        expect(d.trace, trace);
        expect(
          Scrollable.of(t.element(feedVideo), axis: Axis.vertical).position,
          same(position),
        );
        expect(
          position.pixels,
          closeTo(originalPixels, .75),
          reason: 'real source scroll position must not reset',
        );
        expect(
          t.getRect(feedVideo).center.dy,
          closeTo(beforeRect.center.dy, 3),
          reason: 'return lands on the original video row',
        );
        expect(
          t
              .widget<Hero>(
                find
                    .descendant(of: feedVideo, matching: find.byType(Hero))
                    .first,
              )
              .tag,
          same(tag),
        );
        await f.save('06-return-exact-feed-anchor');

        // The continuous route lease must not become a permanently pinned decoder.
        await t.timedDragFrom(
          const Offset(342, 696),
          const Offset(0, -620),
          const Duration(milliseconds: 530),
        );
        await f.advance(14, realIo: true, capture: true);
        expect(d.closed, true);
        expect(d.playing, false);
        expect(
          f.drivers,
          hasLength(1),
          reason: 'no unrelated/private video decoder initialized',
        );
      } finally {
        await f.close();
      }
    },
  );

  testWidgets(
    'deeply opened detail/fullscreen retains exact lease; deleting source clears all private frames before return',
    (t) async {
      final f = _Fixture(t);
      await f.setup(withVideo: true);
      try {
        final d = f.drivers.single;
        expect(d.playing, true);
        await t.tap(find.text('轨道运动：一段本班视频').hitTestable().first);
        await f.advance(8);
        expect(find.byType(PostDetailScreen), findsOneWidget);
        expect(f.drivers.single, same(d));
        await f.tapTip('全屏视频');
        await f.advance(8);
        expect(find.byTooltip('关闭视频'), findsOneWidget);
        expect(f.drivers.single, same(d));
        final deleting = f.store.deletePost(f.store.postById('review-video')!);
        await f.advance(1, capture: true);
        expect(
          find.byKey(const ValueKey('review-real-video-pixels')).hitTestable(),
          findsNothing,
          reason:
              'no viewed private pixel survives the first painted revocation frame, including nested route',
        );
        await f.save('07-revoked-deep-route');
        expect(await deleting, true);
        await f.advance(10);
        expect(d.closed, true);
        expect(d.playing, false);
        expect(find.byTooltip('关闭视频'), findsNothing);
        expect(f.store.postById('review-video'), isNull);
        expect(
          find.byKey(
            const ValueKey('review-real-video-pixels'),
            skipOffstage: false,
          ),
          findsNothing,
        );
        expect(f.drivers, hasLength(1));
      } finally {
        await f.close();
      }
    },
  );
}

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
import 'package:tweaxy/media/controlled_gif.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/media/photo_mosaic.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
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
    await advancedCjk(t);
    await MediaPlaybackPreferences.setDataSaver(false);
    final requested = Platform.environment['MEDIA_REVIEW_DIR'];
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
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    coordinator.dispose();
    store.dispose();
    await MediaPlaybackPreferences.setDataSaver(false);
    for (final image in decoded) image.dispose();
    await t.runAsync(() => dir.delete(recursive: true));
    expect(t.takeException(), isNull);
  }
}

void main() {
  testWidgets(
    'actual ForumApp class video: same lease through speed and volume, system back, GIF visibility and revoked attachment',
    (t) async {
      final f = _Fixture(t);
      await f.setup(withVideo: true);
      try {
        final visibleVideo = find
            .byWidgetPredicate(
              (w) => w is InlineForumVideo && w.postId == 'review-video',
            )
            .hitTestable();
        expect(visibleVideo, findsOneWidget);
        await f.advance(5, capture: true);
        expect(f.drivers, hasLength(1));
        final d = f.drivers.single;
        expect(d.playing, true);
        expect(d.gain, 0);
        expect(d.position, greaterThan(Duration.zero));
        await f.save('01-home-real-video');
        await f.tapTip('全屏视频');
        await f.advance(8, capture: true);
        expect(f.drivers.single, same(d));
        expect(d.closed, false);
        await f.save('02-fullscreen');
        // Regression: previous PopupMenu route marked the player covered and
        // discarded the lease. Keep the same playing instance even while menu is open.
        await f.tapTip('播放速度');
        await f.advance(8, capture: true);
        expect(f.drivers.single, same(d));
        expect(d.closed, false);
        expect(d.playing, true);
        await t.tap(
          find.byKey(const ValueKey('video-speed-1.5')).hitTestable(),
        );
        await f.advance(5);
        expect(d.speed, 1.5);
        expect(f.drivers.single, same(d));
        await f.tapTip('播放速度');
        await f.pop();
        expect(find.byKey(const ValueKey('video-speed-1.5')), findsNothing);
        expect(
          find.byTooltip('关闭视频'),
          findsOneWidget,
          reason: 'system back closes local controls first',
        );
        await f.tapTip('调整视频音量');
        final slider = find
            .byKey(const Key('forum-video-volume'))
            .hitTestable();
        expect(slider, findsOneWidget);
        final rect = t.getRect(slider);
        await t.tapAt(Offset(rect.left + rect.width * .70, rect.center.dy));
        await f.advance(4);
        expect(d.gain, inExclusiveRange(.25, .95));
        expect(d.playing, true);
        expect(f.drivers.single, same(d));
        await f.save('03-controls-same-player');
        await f.pop();
        expect(find.byKey(const Key('forum-video-volume')), findsNothing);
        expect(find.byTooltip('关闭视频'), findsOneWidget);
        await f.pop();
        expect(find.byTooltip('关闭视频'), findsNothing);
        expect(visibleVideo, findsOneWidget);
        expect(f.drivers.single, same(d));
        expect(d.closed, false);
        await f.save('04-system-back-resume');
        // Real finger movement within the retained class feed, not an isolated
        // ListView fixture. Wait for actual GIF codec IO as it reaches the screen.
        await t.dragFrom(const Offset(340, 700), const Offset(0, -470));
        await f.advance(16, realIo: true, capture: true);
        expect(
          d.closed,
          true,
          reason: 'offscreen original video releases its lease',
        );
        final gif = find.byWidgetPredicate(
          (w) => w is ControlledGifPhoto && w.source == f.gif,
        );
        final raw = find.descendant(of: gif, matching: find.byType(RawImage));
        expect(raw.hitTestable(), findsOneWidget);
        final before = t.widget<RawImage>(raw).image;
        await f.advance(6, realIo: true);
        expect(t.widget<RawImage>(raw).image, isNot(same(before)));
        await f.save('05-home-real-gif');
        await f.tapTip('暂停 GIF');
        await f.advance(5, realIo: true);
        final held = t.widget<RawImage>(raw).image;
        await f.advance(5, realIo: true);
        expect(t.widget<RawImage>(raw).image, same(held));
        // Offscreen release is not merely hiding a live animated Image.
        await t.dragFrom(const Offset(348, 690), const Offset(0, -680));
        await f.advance(12, realIo: true);
        expect(
          find.descendant(
            of: gif,
            matching: find.byType(RawImage, skipOffstage: false),
          ),
          findsNothing,
        );
        // Go back to the real video row, expand and revoke this post while viewing.
        final feed = find.byKey(const Key('feed')).hitTestable();
        for (var i = 0; i < 4 && visibleVideo.evaluate().isEmpty; i++) {
          await t.drag(feed.first, const Offset(0, 700));
          await f.advance(10);
        }
        expect(visibleVideo, findsOneWidget);
        await f.advance(5);
        await f.tapTip('全屏视频');
        await f.advance(7);
        final active = f.drivers.last;
        expect(active.closed, false);
        final removed = f.store.postById('review-video')!;
        final deleting = f.store.deletePost(removed);
        await f.advance(1, capture: true);
        expect(
          find.byKey(const ValueKey('review-real-video-pixels')).hitTestable(),
          findsNothing,
          reason: 'revoked frames must vanish before pop',
        );
        expect(await deleting, true);
        await f.advance(10);
        expect(active.closed, true);
        expect(find.byTooltip('关闭视频'), findsNothing);
        expect(f.store.postById('review-video'), isNull);
      } finally {
        await f.close();
      }
    },
  );

  testWidgets(
    'actual class multi-photo mosaic: indexed Hero, thumbnail, system zoom back and source revocation during flight',
    (t) async {
      final f = _Fixture(t);
      await f.setup(withVideo: false);
      try {
        final mosaic = find.byType(ForumPhotoMosaic).hitTestable();
        expect(mosaic, findsOneWidget);
        expect(t.widget<ForumPhotoMosaic>(mosaic).sources, f.photos);
        final second = find
            .byWidgetPredicate(
              (w) => w is Semantics && w.properties.label == '查看第 2 张，共 3 张',
            )
            .hitTestable();
        expect(second, findsOneWidget);
        await t.tap(second);
        await f.advance(10, realIo: true);
        final viewer = find.byType(XImageViewer);
        expect(viewer, findsOneWidget);
        expect(t.widget<XImageViewer>(viewer).initialIndex, 1);
        expect(find.text('2/3'), findsOneWidget);
        await f.save('06-actual-multi-image');
        await f.tapTip('第 3 张');
        await f.advance(8, realIo: true);
        expect(find.text('3/3'), findsOneWidget);
        final center = t.getCenter(
          find.byType(InteractiveViewer).hitTestable().last,
        );
        await t.tapAt(center);
        await t.pump(const Duration(milliseconds: 60));
        await t.tapAt(center);
        await f.advance(8);
        final interactive = find.byType(InteractiveViewer).hitTestable().last;
        expect(
          t
              .widget<InteractiveViewer>(interactive)
              .transformationController!
              .value
              .getMaxScaleOnAxis(),
          greaterThan(1),
        );
        await f.pop();
        expect(viewer, findsOneWidget, reason: 'system back resets zoom first');
        await f.pop();
        expect(viewer, findsNothing);
        await t.tap(second);
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));
        final deleting = f.store.deletePost(f.store.postById('review-photos')!);
        await f.advance(1, realIo: true);
        final flight = find.byWidgetPredicate(
          (w) =>
              w is CustomPaint &&
              w.painter?.runtimeType.toString() == '_FlightPainter',
        );
        expect(
          flight,
          findsNothing,
          reason: 'source removal must also clear an in-flight photo Hero',
        );
        expect(await deleting, true);
        await f.advance(10, realIo: true);
        expect(viewer, findsNothing);
        expect(mosaic, findsNothing);
        expect(f.store.postById('review-photos'), isNull);
        expect(f.drivers, isEmpty);
      } finally {
        await f.close();
      }
    },
  );
}

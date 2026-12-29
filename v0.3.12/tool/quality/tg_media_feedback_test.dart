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
import 'package:tweaxy/widgets/motion/media_state_glyph.dart';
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
  _RealFrames(this.path, this.frames, {this.initGate});
  final Completer<void>? initGate;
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
    await initGate?.future;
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

  Future<void> setup({
    required bool withVideo,
    Completer<void>? initGate,
  }) async {
    advancedViewport(t);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    t.view.systemGestureInsets = const FakeViewPadding(left: 48, right: 48);
    await advancedCjk(t);
    await MediaPlaybackPreferences.setDataSaver(false);
    final requested = Platform.environment['TG_MEDIA_FEEDBACK_DIR'];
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
        final driver = _RealFrames(path, decoded, initGate: initGate);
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

void main() {
  testWidgets(
    'real forum source initialization pending: explicit cancel glyph/ring, no late playback',
    (t) async {
      final f = _Fixture(t);
      final gate = Completer<void>();
      await f.setup(withVideo: true, initGate: gate);
      try {
        final d = f.drivers.single;
        expect(d.trace, ['initialize']);
        expect(d.playing, false);
        final cancel = find.byTooltip('取消加载视频').hitTestable();
        final loadingGlyph = find.byKey(const Key('forum-video-load-glyph'));
        expect(cancel, findsOneWidget);
        expect(loadingGlyph, findsOneWidget);
        expect(t.widget<MediaStateGlyph>(loadingGlyph).icon, Icons.close);
        final ring = find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == '视频加载中',
        );
        expect(ring, findsOneWidget);
        expect(t.getSize(ring).width, 56);
        expect(t.getSize(cancel).width, 48);
        expect(t.getSize(cancel).height, 48);
        await f.save('01-actual-loading-cancel-glyph');
        await t.tap(cancel);
        await f.advance(4);
        expect(d.closed, true);
        expect(d.playing, false);
        expect(ring, findsNothing);
        expect(find.byTooltip('播放视频').hitTestable(), findsOneWidget);
        gate.complete();
        await f.advance(6);
        expect(
          d.trace.contains('play'),
          false,
          reason:
              'late initialized source cannot start after real cancellation',
        );
        expect(f.drivers, hasLength(1));
        await f.save('02-cancelled-initialization-no-play');
      } finally {
        if (!gate.isCompleted) gate.complete();
        await f.close();
      }
    },
  );

  testWidgets(
    'actual confirmed play/pause, mute, GIF glyphs settle locally without target shrink',
    (t) async {
      final f = _Fixture(t);
      await f.setup(withVideo: true);
      try {
        await f.advance(10, realIo: true);
        final d = f.drivers.single;
        final play = find.byKey(const Key('forum-video-play-glyph'));
        final gain = find.byKey(const Key('forum-video-mute-glyph'));
        final gif = find.byKey(const Key('forum-gif-state-glyph'));
        expect(d.playing, true);
        expect(t.widget<MediaStateGlyph>(play).icon, Icons.pause);
        expect(t.widget<MediaStateGlyph>(gain).icon, Icons.volume_off);
        expect(t.widget<MediaStateGlyph>(gif).icon, Icons.pause);
        Finder scaleOf(Finder glyph) =>
            find.descendant(of: glyph, matching: find.byType(ScaleTransition));
        expect(
          scaleOf(play),
          findsNothing,
          reason: 'no ticker/controller on untouched control',
        );
        expect(scaleOf(gain), findsNothing);
        expect(scaleOf(gif), findsNothing);
        final beforeTarget = t.getSize(find.byTooltip('暂停视频').hitTestable());
        expect(beforeTarget.width, 48);
        expect(beforeTarget.height, 48);
        await f.save('02a-video-control-idle');
        final held = await t.startGesture(
          t.getCenter(find.byTooltip('暂停视频').hitTestable()),
        );
        await t.pump(const Duration(milliseconds: 100));
        await f.save('02b-video-control-real-press');
        await held.cancel();
        await t.pump(const Duration(milliseconds: 150));
        expect(d.playing, true, reason: 'cancelled press cannot pause');
        await t.tap(find.byTooltip('暂停视频').hitTestable());
        await t.pump();
        expect(
          d.playing,
          false,
          reason: 'state follows real host pause acknowledgement',
        );
        expect(t.widget<MediaStateGlyph>(play).icon, Icons.play_arrow);
        expect(scaleOf(play), findsOneWidget);
        final begin = t.widget<ScaleTransition>(scaleOf(play)).scale.value;
        expect(begin, inExclusiveRange(.7, .99));
        expect(t.getSize(find.byTooltip('播放视频').hitTestable()), beforeTarget);
        await f.save('03-confirmed-pause-glyph-start');
        await t.pump(const Duration(milliseconds: 45));
        final mid = t.widget<ScaleTransition>(scaleOf(play)).scale.value;
        expect(mid, greaterThan(begin));
        expect(mid, lessThan(1));
        await f.save('04-confirmed-pause-glyph-mid');
        await f.advance(3);
        expect(
          t.widget<ScaleTransition>(scaleOf(play)).scale.value,
          closeTo(1, .001),
        );

        // Real gain command completes before its sound icon confirms.
        await t.tap(find.byTooltip('开启声音').hitTestable());
        await t.pump();
        expect(d.gain, 1);
        expect(t.widget<MediaStateGlyph>(gain).icon, Icons.volume_up);
        expect(
          t.widget<ScaleTransition>(scaleOf(gain)).scale.value,
          inExclusiveRange(.7, .99),
        );
        await f.advance(3);
        expect(
          t.widget<ScaleTransition>(scaleOf(gain)).scale.value,
          closeTo(1, .001),
        );

        // GIF owns the real codec; tapping its actual control pauses decoded
        // frame updates and changes the state glyph, not a fabricated overlay.
        final gifRoot = find
            .byWidgetPredicate(
              (w) => w is ControlledGifPhoto && w.source == f.gif,
            )
            .hitTestable();
        final gifFrame = find.descendant(
          of: gifRoot,
          matching: find.byType(RawImage),
        );
        expect(gifFrame, findsOneWidget);
        final oldPixels = t.widget<RawImage>(gifFrame).image;
        await t.tap(find.byTooltip('暂停 GIF').hitTestable());
        await t.pump();
        expect(t.widget<MediaStateGlyph>(gif).icon, Icons.play_arrow);
        expect(
          t.widget<ScaleTransition>(scaleOf(gif)).scale.value,
          inExclusiveRange(.7, .99),
        );
        await f.advance(6, realIo: true);
        expect(t.widget<RawImage>(gifFrame).image, same(oldPixels));
        expect(
          t.widget<ScaleTransition>(scaleOf(gif)).scale.value,
          closeTo(1, .001),
        );
        await f.save('05-confirmed-gif-and-gain-settled');
        expect(f.drivers.single, same(d));
        expect(d.closed, false);
        expect(t.takeException(), isNull);
      } finally {
        await f.close();
      }
    },
  );
}

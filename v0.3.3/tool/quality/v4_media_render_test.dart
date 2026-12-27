// Real host-side FFmpeg decode of an original H.264 clip. This is an explicitly
// test-only backend. Native Android VideoPlayer texture, audio focus and codecs
// require an actual device; there is no Linux implementation of that plugin.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'advanced_test_support.dart';

class _DecodedDriver
    implements ForumPlaybackDriver, ForumPlaybackPosition, ForumPlaybackStatus {
  _DecodedDriver(this.frames);
  final List<ui.Image> frames;
  final _value = ValueNotifier(
    const ForumVideoStatus(
      duration: Duration(seconds: 4),
      buffered: Duration(seconds: 4),
    ),
  );
  @override
  ValueListenable<ForumVideoStatus> get status => _value;
  Timer? _timer;
  bool playing = false, muted = true, closed = false;
  int ms = 0;
  double speed = 1;
  @override
  Future<void> initialize() async {}
  void _emit() {
    _value.value = ForumVideoStatus(
      duration: const Duration(seconds: 4),
      buffered: const Duration(seconds: 4),
      position: Duration(milliseconds: ms),
      playing: playing,
    );
  }

  @override
  Future<void> setMuted(bool v) async {
    muted = v;
  }

  @override
  Future<void> play() async {
    playing = true;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 42), (_) {
      ms = (ms + (42 * speed).round()) % 4000;
      _emit();
    });
    _emit();
  }

  @override
  Future<void> pause() async {
    playing = false;
    _timer?.cancel();
    _timer = null;
    _emit();
  }

  @override
  Future<void> dispose() async {
    await pause();
    closed = true;
    _value.dispose();
  }

  @override
  Duration get position => Duration(milliseconds: ms);
  @override
  Future<void> seekTo(Duration v) async {
    ms = v.inMilliseconds.clamp(0, 3999);
    _emit();
  }

  @override
  Future<void> setSpeed(double v) async {
    speed = v;
  }

  @override
  double get aspectRatio => 16 / 9;
  @override
  Widget surface() => ValueListenableBuilder(
    valueListenable: _value,
    builder: (_, status, __) => RawImage(
      image:
          frames[(status.position.inMilliseconds * 24 ~/ 1000).clamp(
            0,
            frames.length - 1,
          )],
      fit: BoxFit.contain,
    ),
  );
}

void main() {
  testWidgets(
    'real decoded frames through inline, seek, same texture lease full screen, return and offscreen release',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final frames = (await t.runAsync(() async {
        final tmp = await Directory.systemTemp.createTemp(
          'rdfz-v4-actual-decode',
        );
        try {
          final proc = await Process.run('ffmpeg', [
            '-nostdin',
            '-hide_banner',
            '-loglevel',
            'error',
            '-threads',
            '1',
            '-i',
            'test/fixtures/v4_media/orbit.mp4',
            '-threads',
            '1',
            '${tmp.path}/f%03d.png',
          ]);
          if (proc.exitCode != 0)
            throw StateError('FFmpeg decode failed: ${proc.stderr}');
          final files = tmp.listSync().whereType<File>().toList()
            ..sort((a, b) => a.path.compareTo(b.path));
          final decoded = <ui.Image>[];
          for (final f in files) {
            final codec = await ui.instantiateImageCodec(await f.readAsBytes());
            decoded.add((await codec.getNextFrame()).image);
            codec.dispose();
          }
          return decoded;
        } finally {
          await tmp.delete(recursive: true);
        }
      }))!;
      expect(frames, hasLength(96));
      final drivers = <_DecodedDriver>[],
          group = ForumVideoCoordinator(
            createPlayer: (_) {
              final d = _DecodedDriver(frames);
              drivers.add(d);
              return d;
            },
          );
      final root = GlobalKey(), scroll = ScrollController();
      final out = Directory(
        Platform.environment['RDFZ_MEDIA_RENDER_DIR'] ?? 'media-render',
      )..createSync(recursive: true);
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: ForumVideoScope(
            coordinator: group,
            child: MaterialApp(
              theme: ThemeData.dark(),
              home: Scaffold(
                appBar: AppBar(title: const Text('视频动态')),
                body: ListView(
                  controller: scroll,
                  children: const [
                    Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('光影社 · 本班\n物理实验室：轨道运动的一段记录'),
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: InlineForumVideo(
                        filePath: '/fixture/forum_media/video-1.mp4',
                        postId: 'actual',
                      ),
                    ),
                    SizedBox(height: 1200),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      int n = 0;
      Future<void> shot(String name) async {
        final rb =
            root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await t.runAsync(() async {
          final im = await rb.toImage(pixelRatio: 1.5);
          final data = await im.toByteData(format: ui.ImageByteFormat.png);
          File('${out.path}/$name.png').writeAsBytesSync(
            data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          );
          im.dispose();
        });
      }

      Future<void> ticks(int count, {bool record = true}) async {
        for (var i = 0; i < count; i++) {
          await t.pump(const Duration(milliseconds: 33));
          if (record) await shot('f${(n++).toString().padLeft(4, "0")}');
        }
      }

      await t.pump();
      await t.pump(const Duration(milliseconds: 180));
      await ticks(17);
      expect(drivers, hasLength(1));
      final d = drivers.single;
      expect(d.playing, true);
      expect(d.muted, true);
      expect(d.ms, greaterThan(0));
      await shot('01-inline');
      await t.tap(find.byTooltip('暂停视频'));
      await ticks(2);
      final paused = d.ms;
      await ticks(10);
      expect(d.playing, false);
      expect(d.closed, false);
      expect(d.ms, paused);
      expect(drivers, hasLength(1));
      await shot('02-paused');
      final seek = find.byKey(const Key('forum-video-progress'));
      final rect = t.getRect(seek);
      final finger = await t.startGesture(
        rect.centerLeft + Offset(rect.width * .18, 0),
      );
      await ticks(2);
      for (var i = 0; i < 14; i++) {
        await finger.moveBy(Offset(rect.width * .04, 0));
        await ticks(1);
      }
      await finger.up();
      await ticks(9);
      expect(d.ms, greaterThan(2100));
      expect(d.playing, false);
      await shot('03-seek');
      await t.tap(find.byTooltip('播放视频'));
      await ticks(7);
      expect(d.playing, true);
      await t.tap(find.byTooltip('全屏视频'));
      await ticks(5);
      expect(drivers.single, same(d));
      expect(d.closed, false);
      await shot('04-flight');
      await ticks(14);
      expect(drivers, hasLength(1));
      expect(d.playing, true);
      await shot('05-fullscreen');
      await t.tap(find.byTooltip('关闭视频'));
      await ticks(16);
      expect(drivers.single, same(d));
      expect(d.playing, true);
      await shot('06-return');
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await ticks(3);
      expect(d.closed, true);
      await t.pumpWidget(const SizedBox());
      await t.pump();
      group.dispose();
      scroll.dispose();
      for (final image in frames) image.dispose();
      expect(t.takeException(), isNull);
    },
  );
}

// Real 0.3.12 DirectMessages.open, durable private file, actual H264 host
// pixels, no Android hardware claim. No network, real student or public post.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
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
  static const duration = Duration(seconds: 20);
  final String path;
  final List<ui.Image> frames;
  final trace = <String>[];
  final _state = ValueNotifier(
    const ForumVideoStatus(duration: duration, buffered: duration),
  );
  Timer? _clock;
  bool closed = false, playing = false, loop = true;
  double gain = 1, speed = 1;
  int ms = 0;
  Completer<void>? seekGate;
  @override
  ValueListenable<ForumVideoStatus> get status => _state;
  void _emit() => _state.value = ForumVideoStatus(
    duration: duration,
    buffered: duration,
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
      ms = (ms + (42 * speed).round()) % duration.inMilliseconds;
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
    final target = to.inMilliseconds.clamp(0, duration.inMilliseconds - 1);
    trace.add('seek-request:$target');
    final gate = seekGate;
    seekGate = null;
    if (gate != null) await gate.future;
    if (closed) throw StateError('stale private seek');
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

class _Disk implements DirectMessageStorage {
  _Disk(this.file);
  final File file;
  @override
  Future<String?> read(String account) async =>
      file.existsSync() ? file.readAsStringSync() : null;
  @override
  Future<void> write(String account, String json) async {
    final temp = File('${file.path}.next');
    temp.writeAsStringSync(json, flush: true);
    temp.renameSync(file.path);
  }
}

class _PrivateFiles extends PrivateAttachmentStorage {
  _PrivateFiles(this.pathValue, this.attachment, this.owner);
  final String pathValue, owner;
  final PrivateAttachment attachment;
  int resolutions = 0;
  @override
  Future<PrivateAttachment?> pick(
    String account,
    AttachmentKind kind,
    AttachmentImportController progress,
  ) async {
    expect(account, owner);
    expect(kind, AttachmentKind.video);
    return attachment;
  }

  @override
  Future<String?> path(String account, String id) async {
    resolutions++;
    return account == owner && id == attachment.id ? pathValue : null;
  }

  @override
  Future<void> prune(String account, Iterable<String> keep) async {
    expect(account, owner);
  }
}

void main() {
  testWidgets(
    'saved private video manual open, true fullscreen same account and decoder, canceled drag and revocation first actual pixels',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      await MediaPlaybackPreferences.setDataSaver(false);
      const channel = MethodChannel('offline.private.video.actual');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final forum = ForumStore(channel: channel);
      await forum.load();
      final folder = Directory.systemTemp.createTempSync(
        'offline-private-video',
      );
      addTearDown(() => folder.deleteSync(recursive: true));
      const id = 'e0123456789abcdef0123456789abcde.mp4';
      final directory = Directory('${folder.path}/direct_attachments/owner')
        ..createSync(recursive: true);
      final video = '${directory.path}/$id';
      await t.runAsync(() async {
        final result = await Process.run('ffmpeg', [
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
        expect(result.exitCode, 0, reason: '${result.stderr}');
      });
      final copy = File(video);
      final attachment = PrivateAttachment.fromJson({
        'id': id,
        'kind': 'video',
        'name': '实景短片.mp4',
        'mime': 'video/mp4',
        'bytes': copy.lengthSync(),
      });
      final images = <ui.Image>[];
      await t.runAsync(() async {
        final output = Directory('${folder.path}/decoded')..createSync();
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
      final disk = _Disk(File('${folder.path}/record.json'));
      final files = _PrivateFiles(
        video,
        attachment,
        forum.campusSession.memberId,
      );
      final seed = DirectMessageStore(
        account: forum.campusSession.memberId,
        peers: const [DirectPeer('orbit', '示例')],
        storage: disk,
        attachments: files,
        allowsContact: () => true,
      );
      final progress = AttachmentImportController();
      await seed.ensureLoaded();
      expect((await seed.requestContact('orbit')).ok, true);
      expect(
        (await seed.pickAttachment(
          'orbit',
          AttachmentKind.video,
          progress,
        ))!.ok,
        true,
      );
      expect((await seed.queueLocal('orbit', '私聊实景短片')).ok, true);
      expect(
        seed.thread('orbit')!.messages.single.state,
        DirectMessageState.localPending,
      );
      seed.dispose();
      progress.dispose();
      final drivers = <_RealFrames>[];
      final group = ForumVideoCoordinator(
        createPlayer: (p) {
          expect(p, video);
          final driver = _RealFrames(p, images);
          drivers.add(driver);
          return driver;
        },
      );
      final root = GlobalKey();
      final page = find.byType(DirectThreadPage);
      final pixel = find.byKey(
        const ValueKey('review-real-video-pixels'),
        skipOffstage: false,
      );
      final allVideos = find.byType(InlineForumVideo, skipOffstage: false);
      Future<void> frames(int count, {String? shot}) async {
        for (int i = 0; i < count; i++) {
          await t.pump(const Duration(microseconds: 16667));
          if (shot != null)
            await advancedShot(
              t,
              root,
              name: '$shot-${i.toString().padLeft(3, '0')}',
            );
        }
        expect(t.takeException(), isNull);
      }

      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumVideoScope(
              coordinator: group,
              child: ForumScope(
                store: forum,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: buildXTheme(brightness: Brightness.light),
                  home: Scaffold(
                    body: Builder(
                      builder: (context) => TextButton(
                        onPressed: () => DirectMessages.open(
                          context,
                          peerId: 'orbit',
                          storage: disk,
                          attachments: files,
                        ),
                        child: const Text('打开真实私聊入口'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('打开真实私聊入口'));
        await frames(38);
        expect(page, findsOneWidget);
        final dm = t.widget<DirectThreadPage>(page).store;
        final inline = find
            .descendant(of: page, matching: find.byType(InlineForumVideo))
            .hitTestable();
        expect(inline, findsOneWidget);
        expect(t.widget<InlineForumVideo>(inline).autoplay, false);
        expect(t.widget<InlineForumVideo>(inline).privateAccount, dm.account);
        expect(
          drivers,
          isEmpty,
          reason: 'private media never auto-opens a decoder',
        );
        final initial = t.getRect(inline);
        await advancedShot(t, root, name: 'private-video-000-idle');
        await t.tap(find.byTooltip('播放视频').hitTestable());
        await frames(9);
        expect(drivers, hasLength(1));
        final driver = drivers.single;
        expect(driver.playing, true);
        final inlinePixels = find.descendant(
          of: inline,
          matching: pixel,
          skipOffstage: false,
        );
        expect(inlinePixels, findsOneWidget);
        expect(initial.contains(t.getRect(inlinePixels).center), true);
        final originalPixelRect = t.getRect(inlinePixels);
        await advancedShot(t, root, name: 'private-video-001-playing');
        if (Platform.environment['RDFZ_PRIVATE_VIDEO_BEFORE'] == '1') {
          expect(find.byTooltip('全屏视频'), findsNothing);
          debugPrint('BEFORE private manual video has no fullscreen entry');
          return;
        }
        expect(t.widget<InlineForumVideo>(inline).allowFullscreen, true);
        final original = t.element(inline);
        final start = driver.ms;
        await t.tap(find.byTooltip('全屏视频').hitTestable());
        await t.pump(Duration.zero);
        final close = find.byTooltip('关闭视频', skipOffstage: false);
        for (int i = 0; i < 4 && close.evaluate().isEmpty; i++) {
          await t.pump(Duration.zero);
        }
        expect(close, findsOneWidget);
        final route = ModalRoute.of(t.element(close))!;
        await advancedShot(t, root, name: 'flight-paper-push-000');
        final beforePaper =
            Platform.environment['RDFZ_VIDEO_PAPER_BEFORE'] == '1';
        for (int i = 1; i <= 17; i++) {
          await t.pump(const Duration(microseconds: 16667));
          final shot = await advancedShot(
            t,
            root,
            name: 'flight-paper-push-${i.toString().padLeft(3, '0')}',
          );
          if (i == 4) {
            expect(route.isCurrent, true);
            expect(route.animation!.status, AnimationStatus.forward);
            final surface = find.byKey(
              const ValueKey('review-real-video-pixels'),
            );
            expect(
              surface,
              findsOneWidget,
              reason: 'one real leased flight surface',
            );
            final rect = t.getRect(surface);
            expect(rect.size.aspectRatio, closeTo(16 / 9, .012));
            expect(
              (rect.center - originalPixelRect.center).distance,
              greaterThan(1),
            );
            final surround = Offset(rect.center.dx, rect.top - 18);
            final paper = Offset(8, surround.dy);
            final outside = shot.at(surround), reference = shot.at(paper);
            expect(
              reference.computeLuminance(),
              greaterThan(.08),
              reason:
                  'actual light private page through original shared route scrim',
            );
            if (beforePaper) {
              expect(
                outside,
                Colors.black,
                reason:
                    'old oversized flight Material paints an unrelated black rectangle',
              );
            } else {
              expect(
                outside.computeLuminance(),
                closeTo(reference.computeLuminance(), .03),
                reason:
                    'cinema scrim alone darkens the paper, no black floating letterbox',
              );
            }
            expect(drivers.single, same(driver));
            debugPrint(
              'VIDEO_PAPER sample=4 rect=$rect blackMargin=${outside.computeLuminance()} truePaper=${reference.computeLuminance()}',
            );
            if (Platform.environment['RDFZ_VIDEO_PAPER_EARLY_REVOKE'] == '1') {
              dm.invalidateSession();
              await t.idle();
              await t.pump();
              expect(dm.hasAttachment(attachment), false);
              expect(
                pixel,
                findsNothing,
                reason: 'no old actual private pixels in first paint',
              );
              final revoked = await advancedShot(
                t,
                root,
                name: 'flight-paper-early-revoke',
              );
              expect(revoked.at(const Offset(198, 440)), Colors.black);
              await frames(21);
              expect(driver.closed, true);
              expect(find.byTooltip('关闭视频'), findsNothing);
              expect(pixel, findsNothing);
              return;
            }
          }
        }
        expect(route.animation!.status, AnimationStatus.completed);
        expect(find.byTooltip('关闭视频'), findsOneWidget);
        final active = allVideos
            .evaluate()
            .where((e) => ModalRoute.isCurrentOf(e) == true)
            .single;
        expect((active.widget as InlineForumVideo).privateAccount, dm.account);
        expect((active.widget as InlineForumVideo).filePath, video);
        expect(
          find.byType(VideoPostActions),
          findsNothing,
          reason: 'private viewer must not expose public post actions',
        );
        expect(drivers.single, same(driver));
        expect(driver.ms, greaterThan(start));
        expect(driver.trace.where((x) => x.startsWith('seek:')), isEmpty);
        final fullscreenPixels = find.descendant(
          of: find.byWidget(active.widget),
          matching: pixel,
          skipOffstage: false,
        );
        expect(fullscreenPixels, findsOneWidget);
        expect(
          t
              .getRect(find.byWidget(active.widget))
              .contains(t.getRect(fullscreenPixels).center),
          true,
        );
        final seekSurface = find.byKey(const Key('forum-video-seek-surface'));
        final acceptedCue = find.byKey(const Key('forum-video-skip-cue'));
        final activeVideo = find.byElementPredicate(
          (e) =>
              e.widget is InlineForumVideo && ModalRoute.isCurrentOf(e) == true,
          skipOffstage: false,
        );
        final activePixels = find.descendant(
          of: activeVideo,
          matching: pixel,
          skipOffstage: false,
        );
        expect(seekSurface, findsOneWidget);
        expect(activePixels, findsOneWidget);
        await t.tap(find.byTooltip('暂停视频').hitTestable());
        await frames(3);
        expect(driver.playing, false);
        final seekStart = driver.ms;
        expect(seekStart, lessThan(9000));
        final originalPixels = t.widget<RawImage>(activePixels).image;
        final rect = t.getRect(seekSurface);
        final right = Offset(rect.left + rect.width * .81, rect.center.dy);
        final gate = Completer<void>();
        driver.seekGate = gate;
        await t.tapAt(right);
        await t.pump(const Duration(milliseconds: 65));
        await t.tapAt(right);
        await frames(5, shot: 'private-video-seek-pending');
        expect(driver.trace.last, 'seek-request:${seekStart + 5000}');
        expect(driver.ms, seekStart);
        expect(acceptedCue, findsNothing);
        gate.complete();
        await frames(9, shot: 'private-video-seek-ack');
        expect(driver.ms, seekStart + 5000);
        expect(acceptedCue, findsOneWidget);
        expect(t.widget<Semantics>(acceptedCue).properties.label, '前进 5 秒');
        expect(
          t.widget<RawImage>(activePixels).image,
          isNot(same(originalPixels)),
        );
        expect(drivers.single, same(driver));
        await t.tapAt(rect.center);
        await t.pump();
        await t.tap(find.byTooltip('播放视频').hitTestable());
        await frames(4);
        expect(driver.playing, true);
        final gesture = await t.startGesture(const Offset(198, 430));
        await gesture.moveBy(const Offset(0, 27));
        await t.pump();
        await gesture.moveBy(const Offset(0, 52));
        await frames(3, shot: 'private-video-pull');
        await gesture.cancel();
        await frames(19, shot: 'private-video-cancel');
        expect(find.byTooltip('关闭视频'), findsOneWidget);
        expect(drivers.single, same(driver));
        expect(driver.playing, true);
        await captureMediaClose(
          t,
          root,
          prefix: 'private-video',
          closeTooltip: '关闭视频',
          route: route,
          expectedMs: 180,
        );
        await frames(3);
        expect(find.byTooltip('关闭视频'), findsNothing);
        expect(t.element(inline), same(original));
        expectSameRect(initial, t.getRect(inline));
        expect(drivers.single, same(driver));
        expect(driver.playing, true);
        expect(driver.trace.where((x) => x.startsWith('seek:')).length, 1);
        expect(
          (await disk.read(dm.account))!,
          contains('"state":"localPending"'),
        );
        expect(forum.posts.every((p) => p.videoFile != video), true);
        await t.tap(find.byTooltip('全屏视频').hitTestable());
        await frames(21);
        expect(drivers.single, same(driver));
        expect(seekSurface, findsOneWidget);
        await t.tap(find.byTooltip('暂停视频').hitTestable());
        await frames(3);
        expect(driver.playing, false);
        final lateGate = Completer<void>();
        driver.seekGate = lateGate;
        final lateRect = t.getRect(seekSurface);
        final left = Offset(
          lateRect.left + lateRect.width * .19,
          lateRect.center.dy,
        );
        await t.tapAt(left);
        await t.pump(const Duration(milliseconds: 65));
        await t.tapAt(left);
        await frames(4);
        expect(driver.trace.last, startsWith('seek-request:'));
        expect(acceptedCue, findsNothing);
        final playCount = driver.trace.where((v) => v == 'play').length;
        dm.invalidateSession();
        expect(dm.hasAttachment(attachment), false);
        await t.idle();
        expect(t.binding.hasScheduledFrame, true);
        await t.pump();
        expect(
          find.byKey(const Key('media-revoked-black'), skipOffstage: false),
          findsWidgets,
        );
        expect(pixel, findsNothing);
        final black = await advancedShot(
          t,
          root,
          name: 'private-video-revoked-first-frame',
        );
        expect(black.at(const Offset(198, 440)), Colors.black);
        await frames(38);
        expect(driver.closed, true);
        expect(driver.playing, false);
        expect(find.byTooltip('关闭视频'), findsNothing);
        expect(find.text('实景短片.mp4'), findsNothing);
        lateGate.complete();
        await frames(5);
        expect(driver.trace.where((v) => v == 'play').length, playCount);
        expect(acceptedCue, findsNothing);
        expect(pixel, findsNothing);
        expect(driver.trace.where((x) => x.startsWith('seek:')).length, 1);
        debugPrint('Private same-account video trace=${driver.trace}');
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        group.dispose();
        forum.dispose();
        for (final im in images) im.dispose();
        await MediaPlaybackPreferences.setDataSaver(false);
      }
    },
  );
}

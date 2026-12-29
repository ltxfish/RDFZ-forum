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
  Set<String> lastKeep = {};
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
    lastKeep = keep.toSet();
  }
}

void main() {
  testWidgets(
    'actual saved offline private video fullscreen observes real stop-contact capability without deleting local history',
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
        await advancedShot(t, root, name: 'private-video-001-playing');
        expect(t.widget<InlineForumVideo>(inline).allowFullscreen, true);
        final start = driver.ms;
        await t.tap(find.byTooltip('全屏视频').hitTestable());
        await t.pump();
        await frames(21, shot: 'private-video-open');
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
        final access = (active.widget as InlineForumVideo).privateAccess!;
        final route = ModalRoute.of(active)!;
        expect(access.permits, true);
        expect(route.isCurrent, true);
        expect(driver.playing, true);
        final message = dm.thread('orbit')!.messages.single;
        final originalBytes = copy.lengthSync();
        expect(message.attachment!.id, attachment.id);
        final previousPlayCount = driver.trace.where((x) => x == 'play').length;
        await advancedShot(t, root, name: 'cancel-video-001-authorized');

        // The real model's block operation cancels its existing pending local
        // records. No synthetic viewer boolean, logout, or file deletion:
        // this account retains its own record but the canceled message cannot
        // authorize a new fullscreen/export command.
        final result = await dm.stopContact('orbit', block: true);
        expect(result.ok, true);
        final thread = dm.thread('orbit')!;
        final canceled = thread.messages.single;
        expect(thread.contact, DirectContact.blockedLocally);
        expect(canceled.id, message.id);
        expect(canceled.state, DirectMessageState.cancelledLocally);
        expect(canceled.attachment!.id, attachment.id);
        expect(dm.hasAttachment(attachment), true);
        expect(await dm.resolveAttachment(attachment), video);
        expect(copy.lengthSync(), originalBytes);
        expect(files.lastKeep, contains(attachment.id));
        expect(
          (await disk.read(dm.account))!,
          contains('"state":"cancelledLocally"'),
        );
        await t.idle();
        await t.pump(Duration.zero);
        final actualPixels = pixel.evaluate().length;
        final baseline =
            Platform.environment['RDFZ_PRIVATE_CANCEL_BASELINE'] == '1';
        debugPrint(
          'PRIVATE VIDEO CANCEL access=${access.permits} current=${route.isCurrent} '
          'pixels=$actualPixels play=${driver.playing} closed=${driver.closed} ownership=${dm.hasAttachment(attachment)}',
        );
        final first = await advancedShot(
          t,
          root,
          name: 'cancel-video-002-first-frame',
        );
        if (baseline) {
          expect(
            access.permits,
            true,
            reason:
                'existing viewer gates on retained file, not current saved-message capability',
          );
          if (route.isCurrent &&
              find.byTooltip('关闭视频').hitTestable().evaluate().isNotEmpty) {
            await t.tap(find.byTooltip('关闭视频').hitTestable());
          }
        } else {
          expect(access.permits, false);
          expect(
            driver.playing,
            false,
            reason:
                'real host player stopped by the first actual revoked frame',
          );
          expect(pixel, findsNothing);
          expect(
            find.byKey(const Key('media-revoked-black'), skipOffstage: false),
            findsWidgets,
          );
          expect(first.at(const Offset(198, 440)), Colors.black);
        }
        await frames(48);
        expect(find.byTooltip('关闭视频'), findsNothing);
        expect(driver.closed, true);
        expect(driver.playing, false);
        expect(
          driver.trace.where((x) => x == 'play').length,
          previousPlayCount,
        );
        expect(find.text('实景短片.mp4'), findsOneWidget);
        expect(find.textContaining('已取消'), findsOneWidget);
        expect(find.byType(InlineForumVideo), findsNothing);
        expect(dm.hasAttachment(attachment), true);
        expect(await dm.resolveAttachment(attachment), video);
        expect(forum.posts.every((p) => p.videoFile != video), true);
        await advancedShot(t, root, name: 'cancel-video-003-local-history');
        // Restoring contact is a separate real durable operation. It
        // must not turn the already-canceled message or old player lease live.
        expect((await dm.allowAgain('orbit')).ok, true);
        await frames(6);
        final restored = dm.thread('orbit')!;
        expect(restored.contact, DirectContact.none);
        expect(restored.messages.single.id, message.id);
        expect(
          restored.messages.single.state,
          DirectMessageState.cancelledLocally,
        );
        expect(dm.hasAttachment(attachment), true);
        expect(await dm.resolveAttachment(attachment), video);
        expect(find.byType(InlineForumVideo), findsNothing);
        expect(find.byTooltip('关闭视频'), findsNothing);
        expect(drivers, hasLength(1));
        expect(driver.closed, true);
        expect(
          driver.trace.where((x) => x == 'play').length,
          previousPlayCount,
        );
        if (!baseline) expect(access.permits, false);
        await advancedShot(
          t,
          root,
          name: 'cancel-video-004-restored-contact-no-revival',
        );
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

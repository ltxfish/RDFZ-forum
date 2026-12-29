// ForumApp's actual compose -> stored post -> Profile video -> fullscreen
// -> back and interruption, using the existing channel contract. The
// test host has no AVFoundation/Flutter iOS texture registry. Synthetic
// native status replies prove the Dart routing/ownership/polling contract;
// this does not claim actual AVPlayer pixels, playback fps, or device QA.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'advanced_test_support.dart';

const _step = Duration(microseconds: 16667);
const _local = MethodChannel('campus.local');
const _decoder = MethodChannel('campus.video.local');
const _media = MethodChannel('campus.media.playback');
final _beforeStale = Platform.environment['RDFZ_IOS_STALE_BEFORE'] == '1';
final _orientationProbe =
    Platform.environment['RDFZ_IOS_ORIENTATION_PROBE'] == '1';
final _beforeOrientation =
    Platform.environment['RDFZ_IOS_ORIENTATION_BEFORE'] == '1';

Future<void> _frames(WidgetTester t, int n) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 7)),
    );
    await t.pump(_step);
  }
  expect(t.takeException(), isNull);
}

Future<void> _wait(
  WidgetTester t,
  bool Function() predicate,
  String reason,
) async {
  for (var i = 0; i < 125 && !predicate(); i++) {
    await _frames(t, 1);
  }
  expect(predicate(), isTrue, reason: reason);
}

class _NativeContract {
  _NativeContract(this.file);
  final String file;
  final trace = <String>[], mediaTrace = <String>[];
  int? id;
  int opens = 0, disposes = 0, positions = 0, polls = 0;
  int texture = 0;
  bool playing = false, buffering = false, saver = false, focused = false;
  bool waitOnNextPoll = false;
  Completer<Map<String, Object?>>? delayedStatus;
  Map<String, Object?>? previousStatus;
  Map<String, Object?> status() => {
    'duration': 4000,
    'position': positions.clamp(0, 3999),
    'playing': playing,
    'buffering': buffering,
    'completed': false,
  };

  Future<Object?> playback(MethodCall call) async {
    mediaTrace.add(call.method);
    switch (call.method) {
      case 'readDataSaver':
        return saver;
      case 'setDataSaver':
        saver = call.arguments as bool;
        return null;
      case 'posterInfo':
        expect(call.arguments, file);
        return <String, Object?>{'ratio': 16 / 9};
      case 'requestFocus':
        focused = true;
        return true;
      case 'abandonFocus':
        focused = false;
        return null;
    }
    throw StateError('unexpected playback command ${call.method}');
  }

  Future<Object?> video(MethodCall call) async {
    final args = (call.arguments as Map).cast<String, Object?>();
    final token = args['id'] as int;
    trace.add('${call.method}:$token');
    if (call.method == 'open') {
      expect(id, isNull, reason: 'only one decoder lease is admitted');
      expect(args['path'], file);
      expect(args.containsKey('account'), isFalse);
      id = token;
      opens++;
      texture = 100 + opens;
      positions = 0;
      playing = buffering = false;
      return {...status(), 'texture': texture, 'ratio': 16 / 9};
    }
    if (call.method == 'dispose') {
      if (id == token) {
        id = null;
        disposes++;
        playing = buffering = false;
      }
      return null;
    }
    expect(token, id, reason: 'no command can address an old lease');
    switch (call.method) {
      case 'gain':
        final gain = (args['value'] as num).toDouble();
        if (gain > 0) expect(focused, isTrue);
        break;
      case 'play':
        // An accepted AVPlayer play can genuinely wait for the first frame.
        buffering = true;
        playing = false;
        break;
      case 'pause':
        buffering = playing = false;
        break;
      case 'seek':
        positions = (args['value'] as num).round();
        break;
      case 'repeat':
      case 'speed':
        break;
      case 'status':
        polls++;
        if (waitOnNextPoll) {
          waitOnNextPoll = false;
          previousStatus = status();
          delayedStatus = Completer<Map<String, Object?>>();
          return delayedStatus!.future;
        }
        if (buffering) {
          buffering = false;
          playing = true;
        }
        if (playing) positions += 170;
        break;
      default:
        throw StateError('unexpected video command ${call.method}');
    }
    return status();
  }
}

void main() {
  testWidgets(
    'iOS contract actual local selection and one fullscreen lease; paused polling ignores old status',
    (t) async {
      final oldPlatform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      advancedViewport(t);
      final dir = Directory.systemTemp.createTempSync('ios-local-contract');
      final media = Directory('${dir.path}/forum_media')..createSync();
      final source = File('test/fixtures/v4_media/orbit.mp4');
      final file = '${media.path}/video-123--480-270.mp4';
      source.copySync(file);
      final native = _NativeContract(file);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var picked = 0, saved = 0;
      messenger.setMockMethodCallHandler(_local, (call) async {
        switch (call.method) {
          case 'read':
            return '{}';
          case 'video':
            picked++;
            expect((call.arguments as Map)['requestId'], isA<String>());
            return file;
          case 'save':
            saved++;
            return null;
          case 'prunePhotos':
          case 'discardPhoto':
            return null;
          default:
            throw StateError('unexpected storage command ${call.method}');
        }
      });
      messenger.setMockMethodCallHandler(_decoder, native.video);
      messenger.setMockMethodCallHandler(_media, native.playback);
      final orientationCommands = <List<Object?>>[];
      if (_orientationProbe) {
        // Mimic Apple's documented behavior when a multitasking iPad
        // accepts the platform request yet the window orientation is unchanged.
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'SystemChrome.setPreferredOrientations') {
            orientationCommands.add(List<Object?>.of(call.arguments as List));
          }
          return null;
        });
      }
      final store = ForumStore(channel: _local);
      final root = GlobalKey();
      try {
        await advancedCjk(t);
        await store.load();
        expect(usesIosMediaChannels, isTrue);
        expect(hasNativeMediaChannels, isTrue);
        await MediaPlaybackPreferences.ensureLoaded();
        expect(native.mediaTrace, contains('readDataSaver'));
        await MediaPlaybackPreferences.setDataSaver(true);
        expect(native.saver, isTrue);
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(store: store),
          ),
        );
        final compose = find.byKey(const Key('nav-compose')).hitTestable();
        await _wait(
          t,
          () => compose.evaluate().isNotEmpty,
          'actual home compose control',
        );
        await t.tap(compose);
        await _frames(t, 34);
        final composer = find.byType(ComposeScreen);
        expect(composer, findsOneWidget);
        await t.tap(find.byTooltip('添加视频').hitTestable());
        final draft = find.descendant(
          of: composer,
          matching: find.byType(InlineForumVideo),
        );
        await _wait(
          t,
          () => draft.evaluate().isNotEmpty,
          'native picked original video reaches actual preview',
        );
        expect(picked, 1);
        expect(
          File(file).readAsBytesSync(),
          orderedEquals(source.readAsBytesSync()),
        );
        expect(t.widget<InlineForumVideo>(draft).filePath, file);
        expect(native.opens, 0, reason: 'draft/省流 does not pre-open a decoder');
        await t.enterText(
          find.descendant(of: composer, matching: find.byType(TextField)).first,
          'iOS合同视频',
        );
        await t.pump();
        await t.tap(find.text('发布').hitTestable());
        await _wait(
          t,
          () => composer.evaluate().isEmpty,
          'actual local save completes',
        );
        expect(saved, greaterThan(0));
        final post = store.posts.singleWhere((p) => p.body == 'iOS合同视频');
        expect(post.videoFile, file);
        final profileButton = qaSemanticButton('我的').last;
        await t.tap(profileButton);
        await _frames(t, 35);
        final profile = find.byType(XProfilePage);
        expect(profile.hitTestable(), findsOneWidget);
        final inline = find.descendant(
          of: profile,
          matching: find.byWidgetPredicate(
            (w) => w is InlineForumVideo && w.postId == post.id,
          ),
        );
        await _wait(
          t,
          () => inline.evaluate().isNotEmpty,
          'actual saved post exists in Profile',
        );
        final play = find
            .descendant(of: inline, matching: find.byTooltip('播放视频'))
            .hitTestable();
        await _wait(
          t,
          () => play.evaluate().isNotEmpty,
          'actual manual playback control',
        );
        expect(native.opens, 0);
        await t.tap(play);
        await _wait(
          t,
          () => native.playing && native.polls > 0,
          'buffering keeps polling until actual native playing status',
        );
        final originalId = native.id;
        final originalTexture = native.texture;
        expect(native.opens, 1);
        expect(native.mediaTrace, contains('posterInfo'));
        expect(
          find.descendant(
            of: inline,
            matching: find.byWidgetPredicate(
              (w) => w is Texture && w.textureId == originalTexture,
            ),
          ),
          findsOneWidget,
        );
        final open = find
            .descendant(of: inline, matching: find.byTooltip('全屏视频'))
            .hitTestable();
        await _wait(t, () => open.evaluate().isNotEmpty, 'real expand target');
        await t.tap(open.first);
        final exit = find.byTooltip('关闭视频').hitTestable();
        await _wait(
          t,
          () =>
              exit.evaluate().isNotEmpty &&
              find.byTooltip('退出全屏').hitTestable().evaluate().isNotEmpty,
          'actual fullscreen chrome',
        );
        expect(native.id, originalId);
        expect(native.texture, originalTexture);
        expect(native.opens, 1);
        expect(native.disposes, 0);
        if (_orientationProbe) {
          final portrait = t.view.physicalSize;
          final portraitPadding = t.view.padding;
          final portraitViewPadding = t.view.viewPadding;
          final horizontal = find.byTooltip('横屏播放').hitTestable();
          final vertical = find.byTooltip('竖屏播放').hitTestable();
          expect(horizontal, findsOneWidget);
          await t.tap(horizontal);
          await _frames(t, 4);
          expect(orientationCommands.last, [
            'DeviceOrientation.landscapeLeft',
            'DeviceOrientation.landscapeRight',
          ]);
          expect(
            t.view.physicalSize,
            portrait,
            reason: 'native request is not an orientation event',
          );
          debugPrint(
            'IOS_ROTATION before=$_beforeOrientation ignoredLandscapeLabel=${vertical.evaluate().length} actualPortrait=true',
          );
          if (_beforeOrientation) {
            expect(
              vertical,
              findsOneWidget,
              reason: 'old label follows request, not actual orientation',
            );
          } else {
            expect(
              horizontal,
              findsOneWidget,
              reason: 'label stays honest until actual display metrics change',
            );
          }

          // A real metrics update, separate from the callback ACK.
          t.view.physicalSize = Size(portrait.height, portrait.width);
          t.view.padding = const FakeViewPadding(
            left: 86,
            right: 86,
            bottom: 32,
          );
          t.view.viewPadding = const FakeViewPadding(
            left: 86,
            right: 86,
            bottom: 32,
          );
          await _frames(t, 9);
          expect(vertical, findsOneWidget);
          expect(
            native.id,
            originalId,
            reason: 'orientation is not a decoder restart',
          );
          await t.tap(vertical);
          await _frames(t, 4);
          expect(orientationCommands.last, ['DeviceOrientation.portraitUp']);
          if (_beforeOrientation) {
            expect(horizontal, findsOneWidget);
          } else {
            expect(
              vertical,
              findsOneWidget,
              reason: 'actual window is still landscape',
            );
          }
          t.view.physicalSize = portrait;
          t.view.padding = portraitPadding;
          t.view.viewPadding = portraitViewPadding;
          await _frames(t, 10);
          expect(horizontal, findsOneWidget);
          expect(native.id, originalId);
          expect(native.opens, 1);
          debugPrint(
            'IOS_ROTATION actualLandscapeThenPortrait=true commands=$orientationCommands sameLease=true',
          );
        }
        final sound = find.byTooltip('开启声音').hitTestable();
        expect(sound, findsOneWidget);
        await t.tap(sound);
        await _wait(
          t,
          () =>
              native.focused &&
              find.byTooltip('静音').hitTestable().evaluate().isNotEmpty,
          'real system focus request on audible control',
        );

        native.waitOnNextPoll = true;
        await _wait(
          t,
          () => native.delayedStatus != null,
          'one actual outstanding clock poll',
        );
        expect(native.previousStatus!['playing'], isTrue);
        final pause = find.byTooltip('暂停视频').hitTestable();
        expect(pause, findsOneWidget);
        await t.tap(pause);
        await _wait(
          t,
          () =>
              !native.playing &&
              !native.buffering &&
              find.byTooltip('播放视频').hitTestable().evaluate().isNotEmpty,
          'actual pause command accepted',
        );
        expect(native.focused, isFalse);
        final countAtPause = native.polls;
        native.delayedStatus!.complete(native.previousStatus!);
        await _frames(t, 32);
        final extra = native.polls - countAtPause;
        debugPrint(
          'IOS_PAUSED_POLL late status before=$_beforeStale extraPolls=$extra actualNativePaused=${!native.playing}',
        );
        if (_beforeStale) {
          expect(
            extra,
            greaterThan(0),
            reason:
                'old status incorrectly restarts native polling while paused',
          );
        } else {
          expect(
            extra,
            0,
            reason: 'stale pre-pause reply cannot restart native polling',
          );
        }
        expect(native.id, originalId);
        expect(native.opens, 1);

        // Resume with the same authorized lease, dismiss the actual viewer,
        // then verify a real lifecycle interruption releases the old lease.
        await t.tap(find.byTooltip('播放视频').hitTestable());
        await _wait(t, () => native.playing, 'explicit resume');
        await t.tap(exit);
        await _wait(
          t,
          () =>
              exit.evaluate().isEmpty &&
              profile.hitTestable().evaluate().isNotEmpty,
          'viewer returns to original profile',
        );
        expect(native.id, originalId);
        expect(native.opens, 1);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await _wait(
          t,
          () => native.id == null,
          'inactive disposes native decoder',
        );
        expect(native.disposes, 1);
        expect(native.playing, isFalse);
        expect(native.focused, isFalse);
        debugPrint(
          'IOS_CONTRACT picks=$picked saves=$saved opens=${native.opens} disposes=${native.disposes} calls=${native.trace} media=${native.mediaTrace}',
        );
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await _frames(t, 10);
        expect(
          native.id,
          isNull,
          reason: '省流 profile does not auto-revive the old lease',
        );
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await _frames(t, 3);
        store.dispose();
        messenger.setMockMethodCallHandler(_local, null);
        messenger.setMockMethodCallHandler(_decoder, null);
        messenger.setMockMethodCallHandler(_media, null);
        if (_orientationProbe) {
          messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        }
        MediaPlaybackPreferences.dataSaver.value = false;
        MediaPlaybackPreferences.loaded.value = true;
        debugDefaultTargetPlatformOverride = oldPlatform;
        dir.deleteSync(recursive: true);
      }
    },
  );
}

// Tests the actual 0.3.12 offline route and real image bytes, not a screen mock.
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/media/media_hero.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
import 'advanced_test_support.dart';
import 'media_route_latency_support.dart';

Future<Object?> _back(String method, [Map<String, Object?>? args]) async {
  const codec = StandardMethodCodec();
  ByteData? result;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        'flutter/backgesture',
        codec.encodeMethodCall(MethodCall(method, args)),
        (bytes) => result = bytes,
      );
  return result == null ? null : codec.decodeEnvelope(result!);
}

Map<String, Object?> _gesture(double amount, {int edge = 0}) => {
  'touchOffset': <double>[edge == 0 ? 5 : 787, 300],
  'progress': amount,
  'swipeEdge': edge,
};

final _viewer = find.byType(XImageViewer);
final _pixels = find.descendant(
  of: _viewer,
  matching: find.byWidgetPredicate((w) => w is RawImage && w.image != null),
);
final _flight = find.byWidgetPredicate(
  (w) =>
      w is CustomPaint && w.painter.runtimeType.toString() == '_FlightPainter',
);

Future<void> _photoReady(WidgetTester t) async {
  for (var i = 0; i < 16 && _pixels.evaluate().isEmpty; i++) {
    await t.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await t.pump(const Duration(milliseconds: 16));
  }
  expect(_pixels, findsWidgets);
  expect(t.takeException(), isNull);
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
  _PrivateFiles(this.pathValue, this.photo, this.owner);
  final String pathValue, owner;
  final PrivateAttachment photo;
  int resolutions = 0;
  @override
  Future<PrivateAttachment?> pick(
    String account,
    AttachmentKind kind,
    AttachmentImportController progress,
  ) async {
    expect(account, owner);
    expect(kind, AttachmentKind.photo);
    return photo;
  }

  @override
  Future<String?> path(String account, String id) async {
    resolutions++;
    return account == owner && id == photo.id ? pathValue : null;
  }

  @override
  Future<void> prune(String account, Iterable<String> keep) async {
    expect(account, owner);
  }
}

void main() {
  const channel = MethodChannel('offline.photo.actual');
  final baseline = Platform.environment['RDFZ_PHOTO_BEFORE'] == '1';
  testWidgets(
    'actual feed image Hero, native predictive reversal/cancel/commit and revocation',
    (t) async {
      advancedViewport(t);
      t.view.systemGestureInsets = const FakeViewPadding(left: 48, right: 48);
      await advancedCjk(t);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel);
      await store.load();
      final root = GlobalKey();
      final previous = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(store: store),
          ),
        );
        await qaSettle(t);
        await t.runAsync(() async {
          for (final e in find.byType(Image).evaluate()) {
            try {
              await precacheImage((e.widget as Image).image, e);
            } catch (_) {}
          }
        });
        await qaSettle(t);
        final source = find.byType(XPostImage).hitTestable().first;
        final originalRect = t.getRect(source);
        final originalElement = t.element(source);
        final originalTag = t
            .widget<Hero>(
              find.descendant(of: source, matching: find.byType(Hero)),
            )
            .tag;
        await advancedShot(t, root, name: 'public-000-source');
        await t.tap(source);
        await t.pump(Duration.zero);
        final originalSpeed =
            Platform.environment['RDFZ_MEDIA_LATENCY_BEFORE'] == '1';
        final measured = await captureMediaOpen(
          t,
          root,
          prefix: 'public-photo',
          closeTooltip: '关闭',
          expectedMs: originalSpeed ? 310 : 230,
          origin: originalRect,
          movingSurface: _flight,
        );
        expect(measured.route.isCurrent, true);
        await qaSettle(t);
        await _photoReady(t);
        final route = ModalRoute.of(t.element(_viewer))!;
        final animation = route.animation!;
        final frame = await advancedShot(t, root, name: 'public-021-settled');
        expect(
          frame.meanLuma,
          greaterThan(.03),
          reason: 'actual local photo pixels',
        );
        final claim = await _back('startBackGesture', _gesture(0));
        if (baseline) {
          expect(
            claim,
            isFalse,
            reason: '0.3.12 did not install Back host on image viewer',
          );
          debugPrint('BEFORE native claim=$claim, route=${animation.value}');
          await _back('updateBackGestureProgress', _gesture(.52));
          await t.pump();
          expect(animation.value, 1);
          await advancedShot(
            t,
            root,
            name: 'public-022-before-no-native-follow',
          );
          await _back('cancelBackGesture');
          await t.tap(find.byTooltip('关闭'));
          await qaSettle(t);
        } else {
          expect(claim, true);
          final scrim = find.byKey(const Key('photo-viewer-scrim'));
          expect(scrim, findsOneWidget);
          final upperRect = t.getRect(
            find.descendant(of: _viewer, matching: find.byType(Hero)),
          );
          expect(upperRect.height, greaterThan(originalRect.height));
          var index = 22;
          final samples = <double>[];
          for (final p in [.08, .18, .28, .42, .56, .43, .23]) {
            await _back('updateBackGestureProgress', _gesture(p));
            await t.pump(const Duration(microseconds: 16667));
            samples.add(animation.value);
            expect(
              _flight,
              findsOneWidget,
              reason: 'actual cached crop under native finger',
            );
            final geometry =
                ((t.getRect(_flight).height - originalRect.height) /
                        (upperRect.height - originalRect.height))
                    .clamp(0.0, 1.0);
            expect(
              t.widget<ColoredBox>(scrim).color.a,
              closeTo(geometry, .015),
            );
            await advancedShot(
              t,
              root,
              name: 'public-${(index++).toString().padLeft(3, '0')}',
            );
          }
          expect(samples[4], lessThan(samples[3]));
          expect(samples[6], greaterThan(samples[5]));
          final cancelFrom = animation.value;
          await _back('cancelBackGesture');
          expect(animation.value, closeTo(cancelFrom, .001));
          for (var i = 0; i < 16; i++) {
            await t.pump(const Duration(microseconds: 16667));
            if (i % 2 == 0) {
              await advancedShot(
                t,
                root,
                name: 'public-${(index++).toString().padLeft(3, '0')}',
              );
            }
          }
          await qaSettle(t);
          expect(animation.value, 1);
          expect(route.isCurrent, true);
          expect(_viewer, findsOneWidget);
          expect(_pixels, findsWidgets);
          expect(await _back('startBackGesture', _gesture(0, edge: 1)), true);
          for (final p in [.12, .24, .36, .48, .62, .76]) {
            await _back('updateBackGestureProgress', _gesture(p, edge: 1));
            await t.pump(const Duration(microseconds: 16667));
            await advancedShot(
              t,
              root,
              name: 'public-${(index++).toString().padLeft(3, '0')}',
            );
          }
          await _back('commitBackGesture');
          await t.pump();
          expect(route.isCurrent, isFalse);
          expect(animation.status, AnimationStatus.reverse);
          for (
            var i = 0;
            i < 30 && animation.status != AnimationStatus.dismissed;
            i++
          ) {
            await t.pump(const Duration(microseconds: 16667));
            if (i % 2 == 0) {
              await advancedShot(
                t,
                root,
                name: 'public-${(index++).toString().padLeft(3, '0')}',
              );
            }
          }
          await qaSettle(t);
          debugPrint(
            'AFTER follow/reversal: $samples, cancel=$cancelFrom, commit=${animation.status}',
          );
        }
        expect(_viewer, findsNothing);
        expect(t.element(source), same(originalElement));
        expect(
          t
              .widget<Hero>(
                find.descendant(of: source, matching: find.byType(Hero)),
              )
              .tag,
          same(originalTag),
        );
        expectSameRect(originalRect, t.getRect(source));
        // Actual delete while the original photo is still on screen.
        await t.tap(source);
        await qaSettle(t);
        await _photoReady(t);
        expect(await store.deletePost(store.postById('s1')!), true);
        await t.pump();
        expect(find.byKey(const Key('media-revoked-black')), findsOneWidget);
        expect(_pixels, findsNothing);
        final black = await advancedShot(
          t,
          root,
          name: 'public-revoke-first-frame',
        );
        expect(black.at(const Offset(198, 440)), Colors.black);
        await qaSettle(t);
        expect(_viewer, findsNothing);
        expect(t.takeException(), isNull);
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        debugDefaultTargetPlatformOverride = previous;
        store.dispose();
      }
    },
  );

  testWidgets(
    'actual saved offline private image opens true Hero, retains account anchor, clears first frame on revoked session',
    (t) async {
      if (baseline) return;
      advancedViewport(t);
      await advancedCjk(t);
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
        'offline-private-photo',
      );
      addTearDown(() => folder.deleteSync(recursive: true));
      const id = 'f0123456789abcdef0123456789abcde.jpg';
      final dir = Directory('${folder.path}/direct_attachments/owner')
        ..createSync(recursive: true);
      final path = '${dir.path}/$id';
      final copied = File('assets/campus.jpg').copySync(path);
      final photo = PrivateAttachment.fromJson({
        'id': id,
        'kind': 'photo',
        'name': '校园照片.jpg',
        'mime': 'image/jpeg',
        'bytes': copied.lengthSync(),
      });
      final disk = _Disk(File('${folder.path}/record.json'));
      final files = _PrivateFiles(path, photo, forum.campusSession.memberId);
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
          AttachmentKind.photo,
          progress,
        ))!.ok,
        true,
      );
      expect((await seed.queueLocal('orbit', '校园照片')).ok, true);
      expect(
        seed.thread('orbit')!.messages.single.state,
        DirectMessageState.localPending,
      );
      seed.dispose();
      progress.dispose();
      final root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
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
                    child: const Text('私聊入口'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('私聊入口'));
      await qaSettle(t);
      final page = find.byType(DirectThreadPage);
      expect(page, findsOneWidget);
      final store = t.widget<DirectThreadPage>(page).store;
      final anchor = find
          .descendant(of: page, matching: find.byType(MediaPhotoAnchor))
          .hitTestable();
      expect(anchor, findsOneWidget);
      // A new private FileImage cache key can need multiple real I/O
      // turns. Waiting on precacheImage from a runAsync closure may deadlock
      // the fake test frame clock. Require actual decoded pixels with a
      // bounded series of real waits and Flutter frames instead.
      final previewPixels = find.descendant(
        of: anchor,
        matching: find.byWidgetPredicate(
          (w) => w is RawImage && w.image != null,
        ),
      );
      for (var i = 0; i < 24 && previewPixels.evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(previewPixels, findsOneWidget);
      await qaSettle(t);
      final original = t.getRect(anchor);
      final tag = t
          .widget<Hero>(
            find.descendant(of: anchor, matching: find.byType(Hero)),
          )
          .tag;
      final endpoint =
          t
                  .widget<Hero>(
                    find.descendant(of: anchor, matching: find.byType(Hero)),
                  )
                  .child
              as MediaPhotoEndpoint;
      expect(endpoint.fit, BoxFit.contain);
      await advancedShot(t, root, name: 'private-000-message-before');
      await t.tap(anchor);
      await t.pump(Duration.zero);
      final originalSpeed =
          Platform.environment['RDFZ_MEDIA_LATENCY_BEFORE'] == '1';
      final measured = await captureMediaOpen(
        t,
        root,
        prefix: 'private-photo',
        closeTooltip: '关闭',
        expectedMs: originalSpeed ? 310 : 230,
        origin: original,
        movingSurface: _flight,
      );
      await qaSettle(t);
      await _photoReady(t);
      expect(t.widget<XImageViewer>(_viewer).actions, isNull);
      expect(t.widget<XImageViewer>(_viewer).postId, isNull);
      expect(t.widget<XImageViewer>(_viewer).access?.value, true);
      expect(
        (await disk.read(store.account))!,
        contains('"state":"localPending"'),
      );
      expect(forum.posts.every((p) => !p.images.contains(path)), true);
      final shot = await advancedShot(t, root, name: 'private-021-fullsample');
      expect(shot.meanLuma, greaterThan(.03));
      await captureMediaClose(
        t,
        root,
        prefix: 'private-photo',
        closeTooltip: '关闭',
        route: measured.route,
        expectedMs: originalSpeed ? 250 : 190,
      );
      await qaSettle(t);
      expect(_viewer, findsNothing);
      expectSameRect(original, t.getRect(anchor));
      expect(
        t
            .widget<Hero>(
              find.descendant(of: anchor, matching: find.byType(Hero)),
            )
            .tag,
        same(tag),
      );
      await t.tap(anchor);
      await qaSettle(t);
      await _photoReady(t);
      final access = t.widget<XImageViewer>(_viewer).access!;
      final scheduledBefore = t.binding.hasScheduledFrame;
      store.invalidateSession();
      expect(store.hasAttachment(photo), false);
      // invalidateSession synchronously denies reads, then notifies in a
      // microtask because it may be called during a parent build.
      // AutomatedTestWidgetsBinding.pump() checks hasScheduledFrame BEFORE
      // flushing microtasks. Flush notification only (idle draws no frame),
      // then verify the very first actual raster after revocation.
      await t.idle();
      expect(access.value, false);
      expect(t.binding.hasScheduledFrame, true);
      debugPrint(
        'private revoke: scheduled before=$scheduledBefore, after notification=${t.binding.hasScheduledFrame}',
      );
      await t.pump();
      expect(find.byKey(const Key('media-revoked-black')), findsOneWidget);
      expect(_pixels, findsNothing);
      final black = await advancedShot(
        t,
        root,
        name: 'private-revoked-first-frame',
      );
      expect(black.at(const Offset(198, 440)), Colors.black);
      await qaSettle(t);
      expect(_viewer, findsNothing);
      expect(files.resolutions, greaterThanOrEqualTo(1));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      forum.dispose();
      expect(t.takeException(), isNull);
    },
  );
}

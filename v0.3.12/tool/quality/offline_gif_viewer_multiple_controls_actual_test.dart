// Real current 0.3.12 + verified photo route, actual GIF codec & pixels.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/controlled_gif.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
import 'advanced_test_support.dart';

// Original test-only eight-frame portrait; no real student/remote media.
const _portraitGif =
    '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';

Future<int> _hash(WidgetTester t, ui.Image image) async {
  return (await t.runAsync(() async {
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    return Object.hashAll(
      rgba!.buffer.asUint8List(rgba.offsetInBytes, rgba.lengthInBytes),
    );
  }))!;
}

void main() {
  final configurations = <({bool narrow, bool tall})>[
    (narrow: true, tall: true),
  ];
  for (final configuration in configurations) {
    final narrow = configuration.narrow, tall = configuration.tall;
    testWidgets(
      'actual tall GIF plus second photo and large live viewer counts share real responsive action/filmstrip geometry',
      (t) async {
        advancedViewport(t, narrow: narrow);
        await advancedCjk(t);
        await MediaPlaybackPreferences.setDataSaver(true);
        final dir = Directory.systemTemp.createTempSync('offline-gif-route');
        addTearDown(() => dir.deleteSync(recursive: true));
        final media = Directory('${dir.path}/forum_media')..createSync();
        final gif = '${media.path}/photo-123.img';
        if (tall) {
          File(gif).writeAsBytesSync(base64Decode(_portraitGif));
        } else {
          File('test/fixtures/v4_media/bounce.gif').copySync(gif);
        }
        final ts = DateTime.utc(2030, 3, 5).millisecondsSinceEpoch;
        final data = jsonEncode({
          'schema': 1,
          'mine': [
            {
              'id': 'gif-route',
              'author': ForumStore.meId,
              'body': '真实GIF动图',
              'classId': ForumStore.demoClass,
              'board': '本班级',
              'at': ts,
              'image': gif,
              'images': [gif, 'assets/campus.jpg'],
            },
          ],
        });
        const channel = MethodChannel('offline.gif.route');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var shareCalls = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'share') shareCalls++;
          return call.method == 'read' ? data : null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final store = ForumStore(channel: channel);
        final appearance = AppearanceController.memory(initialDark: !narrow);
        addTearDown(appearance.dispose);
        await store.load();
        final root = GlobalKey();
        final viewer = find.byType(XImageViewer, skipOffstage: false);
        final source = find
            .byWidgetPredicate(
              (w) => w is XPostImage && w.data.id == 'gif-route',
            )
            .hitTestable();
        Finder pixels(Finder parent) => find.descendant(
          of: parent,
          matching: find.byWidgetPredicate(
            (w) => w is RawImage && w.image != null,
          ),
        );
        Finder realGif(Finder parent) => find.descendant(
          of: parent,
          matching: find.byType(ControlledGifPhoto),
        );
        Future<void> frames(int count) async {
          for (int i = 0; i < count; i++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 12)),
            );
            await t.pump(const Duration(microseconds: 16667));
          }
          expect(t.takeException(), isNull);
        }

        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await frames(52);
          final tab = find.text('本班').hitTestable();
          if (tab.evaluate().isNotEmpty) {
            await t.tap(tab.first);
            await frames(30);
          }
          final sourceGif = realGif(source);
          final sourcePixels = pixels(sourceGif);
          for (int i = 0; i < 30 && sourcePixels.evaluate().isEmpty; i++)
            await frames(1);
          expect(sourcePixels, findsOneWidget);
          final first = await _hash(t, t.widget<RawImage>(sourcePixels).image!);
          await frames(4);
          expect(
            await _hash(t, t.widget<RawImage>(sourcePixels).image!),
            first,
          );
          await t.tap(
            find
                .descendant(of: sourceGif, matching: find.byTooltip('播放 GIF'))
                .hitTestable(),
          );
          for (int i = 0; i < 30; i++) {
            await frames(1);
            if (await _hash(t, t.widget<RawImage>(sourcePixels).image!) !=
                first)
              break;
          }
          final next = await _hash(t, t.widget<RawImage>(sourcePixels).image!);
          expect(first, isNot(next), reason: 'real nonzero GIF frame selected');
          // Freeze the actual nonzero frame the first time it changes, then open.
          await t.tap(
            find
                .descendant(of: sourceGif, matching: find.byTooltip('暂停 GIF'))
                .hitTestable(),
          );
          await frames(2);
          final captured = t.widget<RawImage>(sourcePixels).image!;
          final capturedHash = await _hash(t, captured);
          expect(
            capturedHash,
            isNot(first),
            reason: 'not the original index zero frame',
          );
          await MediaPlaybackPreferences.setDataSaver(false);
          await t.pump();
          expect(
            await _hash(t, t.widget<RawImage>(sourcePixels).image!),
            capturedHash,
          );
          await advancedShot(t, root, name: 'gif-000-original-frame');
          final card = t.getRect(source);
          // The GIF play/pause lives at the lower right. Touch the actual
          // image well away from that target and allow zero-time route layout.
          await t.tapAt(Offset(card.left + card.width * .35, card.center.dy));
          for (int i = 0; i < 4 && viewer.evaluate().isEmpty; i++) {
            await t.pump(Duration.zero);
          }
          expect(viewer, findsOneWidget);
          final route = ModalRoute.of(t.element(viewer))!;
          expect(route.isCurrent, true);
          final anim = route.animation!;
          final opening = t.widget<XImageViewer>(viewer).openingGif;
          expect(opening, isNotNull);
          expect(opening!.claimed, true);
          expect(
            opening.value,
            isNotNull,
            reason: 'actual source frame claimed',
          );
          final seededImage = opening.value!;
          expect(await _hash(t, seededImage), capturedHash);
          final seen = <String>[];
          int blankComplete = 0, firstActual = -1;
          int? firstHash, firstLiveHash;
          int firstLiveIndex = -1;
          // Scope to the real interactive current page. Multi-photo
          // filmstrip legitimately renders the same GIF thumbnail and must
          // not be mistaken for the cinema decoder or pixel hash.
          final currentPage = find.descendant(
            of: viewer,
            matching: find.byKey(const ValueKey('photo-drag-transform')),
          );
          final viewerGif = realGif(currentPage);
          final viewerPixels = pixels(viewerGif);
          for (int i = 1; i <= 36; i++) {
            await frames(1);
            final complete = anim.status == AnimationStatus.completed;
            final visible = viewerPixels.evaluate().isNotEmpty;
            seen.add(
              '$i:${anim.value.toStringAsFixed(2)}:${visible ? 'pixel' : 'empty'}',
            );
            if (complete && !visible) blankComplete++;
            if (complete && visible && firstActual < 0) {
              firstActual = i;
              firstHash = await _hash(
                t,
                t.widget<RawImage>(viewerPixels).image!,
              );
              if (Platform.environment['RDFZ_GIF_INDEX_REVOKE'] == '1') {
                // Unlike the original R3 in-flight Hero revoke, this checks the
                // actual current, arrived viewer while its genuine new codec
                // has not yet replaced the short-lived seed.
                expect(anim.status, AnimationStatus.completed);
                expect(route.isCurrent, true);
                expect(opening.value, same(seededImage));
                expect(firstHash, capturedHash);
                expect(
                  find.byKey(const Key('forum-gif-opening-frame')),
                  findsOneWidget,
                );
                await advancedShot(t, root, name: 'gif-index-arrived-seed');
                expect(
                  await store.deletePost(store.postById('gif-route')!),
                  true,
                );
                expect(opening.value, isNull);
                expect(seededImage.debugDisposed, true);
                await t.idle();
                await t.pump();
                expect(
                  find.byKey(
                    const Key('forum-gif-opening-frame'),
                    skipOffstage: false,
                  ),
                  findsNothing,
                );
                expect(viewerPixels, findsNothing);
                final black = await advancedShot(
                  t,
                  root,
                  name: 'gif-index-arrived-revocation',
                );
                expect(black.at(const Offset(198, 440)), Colors.black);
                await frames(48);
                expect(viewer, findsNothing);
                expect(store.postById('gif-route'), isNull);
                debugPrint(
                  'GIF arrived pending seed actual revoked and disposed, no stale frame returned',
                );
                return;
              }
            }
            if (complete &&
                visible &&
                find
                    .byKey(
                      const Key('forum-gif-opening-frame'),
                      skipOffstage: false,
                    )
                    .evaluate()
                    .isEmpty &&
                firstLiveIndex < 0) {
              firstLiveIndex = i;
              firstLiveHash = await _hash(
                t,
                t.widget<RawImage>(viewerPixels).image!,
              );
            }
            await advancedShot(
              t,
              root,
              name: 'gif-${i.toString().padLeft(3, '0')}',
            );
          }
          debugPrint(
            'GIF route samples=${seen.join(",")}; blank-after-completed=$blankComplete first=$firstActual seed=$capturedHash firstHash=$firstHash',
          );
          expect(firstActual, greaterThan(0));
          expect(firstLiveIndex, greaterThanOrEqualTo(firstActual));
          expect(blankComplete, 0);
          expect(
            firstHash,
            capturedHash,
            reason: 'actual seed remains visible',
          );
          final indexBefore =
              Platform.environment['RDFZ_GIF_INDEX_BEFORE'] == '1';
          debugPrint(
            'GIF live decoder first=$firstLiveIndex, real initial hash=$first, tapped frame=$capturedHash, first actual live hash=$firstLiveHash',
          );
          expect(
            firstLiveHash,
            indexBefore ? first : capturedHash,
            reason: indexBefore
                ? 'original actual decoder jumps to index zero'
                : 'first live codec frame continues exact tapped nonzero source',
          );
          // The seed must give way to real running GIF pixels, not a frozen still.
          final shown = <int>{};
          for (int i = 0; i < 15; i++) {
            await frames(3);
            if (viewerPixels.evaluate().isNotEmpty)
              shown.add(
                await _hash(t, t.widget<RawImage>(viewerPixels).image!),
              );
          }
          expect(shown.length, greaterThan(1));
          final actionBarBefore = find.descendant(
            of: viewer,
            matching: find.byWidgetPredicate(
              (w) => w.runtimeType.toString() == '_ActionBar',
            ),
          );
          final beforeHeight = t.getRect(actionBarBefore).height;
          final oldGifElement = t.element(viewerGif);
          // True local post projection grows to real large counts while
          // the actual tall GIF and filmstrip are mounted. Existing decoder
          // identity may not be replaced merely to resize controls.
          final post = store.postById('gif-route')!;
          post.likes = 123456;
          post.reposts = 98765;
          post.views = 98765432;
          post.replyCount = 76543;
          store.toggleLike(post);
          await t.pump(Duration.zero);
          expect(t.takeException(), isNull);
          expect(t.element(viewerGif), same(oldGifElement));
          expect(viewerPixels, findsOneWidget);
          final afterHeight = t.getRect(actionBarBefore).height;
          expect(afterHeight, greaterThan(beforeHeight + 30));
          debugPrint(
            'R5_VIEWER_FILMSTRIP_HEIGHT $beforeHeight -> $afterHeight mediaElementSame=true',
          );
          await advancedShot(
            t,
            root,
            name: 'gif-multiple-actual-large-count-reflow',
          );
          final actualRunning = find.descendant(
            of: viewerGif,
            matching: find.byTooltip('暂停 GIF'),
          );
          final share = find.descendant(
            of: viewer,
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.label == '分享',
            ),
          );
          expect(actualRunning, findsOneWidget);
          expect(share, findsOneWidget);
          final buttonRect = t.getRect(actualRunning);
          final shareRect = t.getRect(share);
          final thumbA = find
              .descendant(of: viewer, matching: find.byTooltip('第 1 张'))
              .hitTestable();
          final thumbB = find
              .descendant(of: viewer, matching: find.byTooltip('第 2 张'))
              .hitTestable();
          expect(thumbA, findsOneWidget);
          expect(thumbB, findsOneWidget);
          final thumbRects = [t.getRect(thumbA), t.getRect(thumbB)];
          final hits = find.descendant(
            of: viewer,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Semantics &&
                  const ['回复', '转发', '喜欢', '浏览', '收藏', '分享'].any(
                    (label) =>
                        (w.properties.label ?? '').split('，').first == label,
                  ),
            ),
          );
          expect(hits, findsNWidgets(6));
          for (final widget in hits.evaluate()) {
            final hit = t.getRect(find.byWidget(widget.widget));
            expect(hit.width, greaterThanOrEqualTo(48 - 1e-6));
            expect(hit.height, greaterThanOrEqualTo(48 - 1e-6));
            for (final f in thumbRects) expect(hit.overlaps(f), isFalse);
            expect(buttonRect.overlaps(hit), isFalse);
          }
          for (final f in thumbRects) expect(buttonRect.overlaps(f), isFalse);
          debugPrint(
            'R5_VIEWER_FILMSTRIP_ACTUAL button=$buttonRect thumbs=$thumbRects',
          );

          final actionBar = find.descendant(
            of: viewer,
            matching: find.byWidgetPredicate(
              (w) => w.runtimeType.toString() == '_ActionBar',
            ),
          );
          expect(actionBar, findsOneWidget);
          final actionBarRect = t.getRect(actionBar);
          final overlap = buttonRect.intersect(shareRect);
          final hitBefore = actualRunning.hitTestable().evaluate().isNotEmpty;
          expect(
            t.widget<Semantics>(share).properties.onTap,
            isNull,
            reason:
                'actual class-only fixture must not grant share permissions',
          );
          final pauseShot = await advancedShot(
            t,
            root,
            name: 'gif-viewer-actions-before-real-tap',
          );
          final pixelBox = t.getRect(viewerPixels);
          final photo = t.widget<RawImage>(viewerPixels).image!;
          final actualContent = Alignment.center.inscribe(
            applyBoxFit(
              BoxFit.contain,
              Size(photo.width.toDouble(), photo.height.toDouble()),
              pixelBox.size,
            ).destination,
            pixelBox,
          );
          final photoRouteRect = t.getRect(viewer);
          final cinemaPoint = Offset(
            actualContent.center.dx,
            (photoRouteRect.top + actualContent.top) / 2,
          );
          expect(actualContent.contains(cinemaPoint), false);
          final cinema = pauseShot.at(cinemaPoint);
          final cinemaBlack = cinema == Colors.black;
          // The actual class fixture has no external share permission. Exercise
          // the user's exact visible GIF button center; never trigger a real share.
          // Cancel without release first: feedback may respond to touch, but
          // the real pause must not execute for a canceled pointer.
          if (Platform.environment['RDFZ_GIF_VIEWER_CONTROL_BEFORE'] != '1') {
            final canceled = await t.startGesture(buttonRect.center);
            await t.pump(Duration.zero);
            await canceled.cancel();
            await t.pump(Duration.zero);
            expect(actualRunning, findsOneWidget);
          }
          final previousDiagnostics = debugPrintGestureArenaDiagnostics;
          try {
            debugPrintGestureArenaDiagnostics = true;
            await t.tapAt(buttonRect.center);
            await t.pump(Duration.zero);
          } finally {
            debugPrintGestureArenaDiagnostics = previousDiagnostics;
          }
          final stopped = find.descendant(
            of: viewerGif,
            matching: find.byTooltip('播放 GIF'),
          );
          final pausedImmediately = stopped.evaluate().isNotEmpty;
          final afterHashes = <int>{};
          for (int i = 0; i < 16; i++) {
            await frames(1);
            expect(viewerPixels, findsOneWidget);
            afterHashes.add(
              await _hash(t, t.widget<RawImage>(viewerPixels).image!),
            );
            if (i % 4 == 0)
              await advancedShot(
                t,
                root,
                name: 'gif-viewer-real-tap-${i.toString().padLeft(3, '0')}',
              );
          }
          debugPrint(
            'GIF_VIEWER_CONTROL narrow=$narrow button=$buttonRect share=$shareRect '
            'overlap=$overlap hitTestable=$hitBefore immediatePause=$pausedImmediately '
            'afterActualHashes=${afterHashes.length} cinemaOutside=${cinema.toARGB32().toRadixString(16)} mockedShareCalls=$shareCalls',
          );
          final beforeControl =
              Platform.environment['RDFZ_GIF_VIEWER_CONTROL_BEFORE'] == '1';
          expect(
            shareCalls,
            0,
            reason: 'no wrong action or unauthorized external share',
          );
          if (beforeControl) {
            expect(
              !overlap.isEmpty || !hitBefore || !pausedImmediately,
              true,
              reason:
                  'actual source has overlapping or unreachable GIF control',
            );
          } else {
            expect(
              cinemaBlack,
              true,
              reason: 'actual cinema surround black even in light theme',
            );
            expect(
              overlap.isEmpty,
              true,
              reason: 'no bottom post action hit overlap',
            );
            expect(
              buttonRect.intersect(actionBarRect).isEmpty,
              true,
              reason:
                  'actual GIF control not on any bottom action gradient or hit region',
            );
            expect(buttonRect.width, greaterThanOrEqualTo(48));
            expect(buttonRect.height, greaterThanOrEqualTo(48));
            if (!tall) {
              expect(
                buttonRect.top,
                closeTo(actualContent.bottom + 8, 1.0),
                reason:
                    'room below actual wide content is respected without covering pixels',
              );
            } else {
              expect(
                buttonRect.bottom,
                lessThanOrEqualTo(actualContent.bottom + .5),
                reason: 'tall image control remains within safe lower content',
              );
            }
            expect(hitBefore, true);
            expect(
              pausedImmediately,
              true,
              reason: 'actual GIF tap immediately pauses',
            );
            expect(
              afterHashes.length,
              1,
              reason: 'actual decoder pixels froze, not merely a glyph',
            );
            final paused = stopped.hitTestable();
            expect(paused, findsOneWidget);
            expect(t.getSize(paused).height, greaterThanOrEqualTo(48));
            await t.tap(paused);
            await frames(1);
            expect(
              find.descendant(
                of: viewerGif,
                matching: find.byTooltip('暂停 GIF'),
              ),
              findsOneWidget,
            );
            final resumed = <int>{};
            for (int i = 0; i < 20; i++) {
              await frames(1);
              resumed.add(
                await _hash(t, t.widget<RawImage>(viewerPixels).image!),
              );
            }
            expect(
              resumed.length,
              greaterThan(1),
              reason: 'real GIF resumes from actual codec',
            );
          }
          final actual = t.widget<RawImage>(viewerPixels).image!;
          expect(actual, isNot(same(captured)));
          expect(
            opening.value,
            isNull,
            reason: 'seed no longer retained after actual codec',
          );
          expect(seededImage.debugDisposed, true);
          expect(await store.deletePost(store.postById('gif-route')!), true);
          // This direct store deletion has already notified; first actual raster
          // contains neither viewer GIF nor the old shared-flight image.
          await t.pump();
          expect(viewerPixels, findsNothing);
          expect(find.byKey(const Key('media-revoked-black')), findsOneWidget);
          final black = await advancedShot(
            t,
            root,
            name: 'gif-revoked-first-frame',
          );
          expect(black.at(const Offset(198, 440)), Colors.black);
          await frames(40);
          expect(viewer, findsNothing);
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          store.dispose();
          await MediaPlaybackPreferences.setDataSaver(false);
        }
      },
    );
  }
}

// Real current 0.3.12 + verified photo route, actual GIF codec & pixels.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/controlled_gif.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
import 'advanced_test_support.dart';

Future<int> _hash(WidgetTester t, ui.Image image) async {
  return (await t.runAsync(() async {
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    return Object.hashAll(
      rgba!.buffer.asUint8List(rgba.offsetInBytes, rgba.lengthInBytes),
    );
  }))!;
}

void main() {
  for (final openText in [false, true]) {
    testWidgets(
      openText
          ? 'GIF detail from a post text tap retains the selected nonzero frame'
          : 'actual GIF first live decoder frame continues the tapped nonzero frame after seed, no backward restart',
      (t) async {
        advancedViewport(t);
        await advancedCjk(t);
        await MediaPlaybackPreferences.setDataSaver(true);
        final dir = Directory.systemTemp.createTempSync('offline-gif-route');
        addTearDown(() => dir.deleteSync(recursive: true));
        final media = Directory('${dir.path}/forum_media')..createSync();
        final gif = '${media.path}/photo-123.img';
        File('test/fixtures/v4_media/bounce.gif').copySync(gif);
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
            },
          ],
        });
        const channel = MethodChannel('offline.gif.route');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'read' ? data : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final store = ForumStore(channel: channel);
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
              child: ForumApp(store: store),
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
          if (openText) {
            final detail = find.byType(PostDetailScreen, skipOffstage: false);
            await t.tap(
              find.text('真实GIF动图', findRichText: true).hitTestable().first,
            );
            for (int i = 0; i < 4 && detail.evaluate().isEmpty; i++) {
              await t.pump(Duration.zero);
            }
            expect(detail, findsOneWidget);
            final handoff = t
                .widget<PostDetailScreen>(detail)
                .mediaHeroTag
                ?.detailGif;
            expect(handoff?.claimed, true);
            final seed = handoff!.value!;
            expect(await _hash(t, seed), capturedHash);
            final animation = ModalRoute.of(t.element(detail))!.animation!;
            final target = pixels(realGif(detail));
            int? firstHash;
            for (int i = 0; i < 34; i++) {
              await frames(1);
              if (animation.status != AnimationStatus.completed) continue;
              expect(
                target,
                findsOneWidget,
                reason: 'no placeholder after flight',
              );
              firstHash ??= await _hash(t, t.widget<RawImage>(target).image!);
            }
            expect(firstHash, capturedHash);
            expect(handoff.value, isNull);
            expect(seed.debugDisposed, isTrue);
            await t.binding.handlePopRoute();
            await frames(27);
            expect(detail, findsNothing);
            expect(sourcePixels, findsOneWidget);
            return;
          }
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
          final viewerGif = realGif(viewer);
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

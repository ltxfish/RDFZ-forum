// Real current 0.3.12 + verified photo route, actual GIF codec & pixels.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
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
  testWidgets(
    'actual feed GIF frame survives photo expansion handoff, no empty frame after arrival, local codec resumes and deletion clears',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      await MediaPlaybackPreferences.setDataSaver(false);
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
          .byWidgetPredicate((w) => w is XPostImage && w.data.id == 'gif-route')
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

      final baseline = Platform.environment['RDFZ_GIF_BEFORE'] == '1';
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
        await frames(18);
        final next = await _hash(t, t.widget<RawImage>(sourcePixels).image!);
        expect(first, isNot(next), reason: 'real GIF frames change');
        // Freeze the actual source frame at a user-selected time, then expand.
        await t.tap(
          find
              .descendant(of: sourceGif, matching: find.byTooltip('暂停 GIF'))
              .hitTestable(),
        );
        await frames(2);
        final captured = t.widget<RawImage>(sourcePixels).image!;
        final capturedHash = await _hash(t, captured);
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
        expect(opening.value, isNotNull, reason: 'actual source frame claimed');
        final seededImage = opening.value!;
        expect(await _hash(t, seededImage), capturedHash);
        if (Platform.environment['RDFZ_GIF_EARLY_REVOKE'] == '1') {
          // Revoke during the actual shared expansion, before the route's
          // higher-resolution codec can replace the real opening seed.
          await frames(6);
          expect(anim.status, AnimationStatus.forward);
          expect(anim.value, lessThan(1));
          expect(opening.value, same(seededImage));
          await advancedShot(t, root, name: 'gif-seed-before-revocation');
          expect(await store.deletePost(store.postById('gif-route')!), true);
          expect(
            opening.value,
            isNull,
            reason: 'authorization clears seed synchronously',
          );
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
          expect(
            find.byWidgetPredicate(
              (w) => w is RawImage && w.image == seededImage,
              skipOffstage: false,
            ),
            findsNothing,
          );
          expect(
            find.byKey(const Key('media-revoked-black'), skipOffstage: false),
            findsWidgets,
          );
          final black = await advancedShot(
            t,
            root,
            name: 'gif-seed-revoked-first-frame',
          );
          expect(black.at(const Offset(198, 440)), Colors.black);
          await frames(40);
          expect(viewer, findsNothing);
          debugPrint(
            'GIF actual in-flight seed released before first revoked paint: disposed=${seededImage.debugDisposed}',
          );
          return;
        }
        final seen = <String>[];
        int blankComplete = 0, firstActual = -1;
        int? firstHash;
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
            firstHash = await _hash(t, t.widget<RawImage>(viewerPixels).image!);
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
        if (!baseline) {
          expect(
            blankComplete,
            0,
            reason:
                'actual GIF frame is visible while higher route codec starts',
          );
          expect(
            firstHash,
            capturedHash,
            reason: 'first visible frame is the actual tapped frame',
          );
        }
        // The seed must give way to real running GIF pixels, not a frozen still.
        final shown = <int>{};
        for (int i = 0; i < 15; i++) {
          await frames(3);
          if (viewerPixels.evaluate().isNotEmpty)
            shown.add(await _hash(t, t.widget<RawImage>(viewerPixels).image!));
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

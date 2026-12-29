// Real ForumApp local GIF, data-saver manual play/cancel response probe.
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
    'actual local GIF manual tap starts immediately, pending tap cancels rather than silently restarting',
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

      final baseline = Platform.environment['RDFZ_GIF_MANUAL_BEFORE'] == '1';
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
        final play = find
            .descendant(of: sourceGif, matching: find.byTooltip('播放 GIF'))
            .hitTestable();
        final pause = find
            .descendant(of: sourceGif, matching: find.byTooltip('暂停 GIF'))
            .hitTestable();
        final cancel = find
            .descendant(of: sourceGif, matching: find.byTooltip('取消播放 GIF'))
            .hitTestable();
        expect(play, findsOneWidget);
        // In saver mode the original decoded first image is visible, but the
        // animation is not active. Check the actual two-pointer user path.
        await frames(15);
        expect(await _hash(t, t.widget<RawImage>(sourcePixels).image!), first);
        await advancedShot(t, root, name: 'gif-manual-000-ready');
        await t.tap(play);
        await t.pump();
        await advancedShot(t, root, name: 'gif-manual-001-first-tap');
        final hasCancel = cancel.evaluate().isNotEmpty;
        final hasPause = pause.evaluate().isNotEmpty;
        debugPrint(
          'GIF manual first frame cancel=$hasCancel pause=$hasPause stillPlay=${play.evaluate().isNotEmpty}',
        );
        if (baseline) {
          expect(hasCancel, false);
          expect(hasPause, false);
          expect(play, findsOneWidget);
          // The old icon remains Play; tapping the same visible control again
          // does not cancel the real pending decode.
          await t.tap(play);
        } else {
          // An already-warm actual codec may legitimately become playing on
          // its first actual render; otherwise a real pending request is
          // immediately cancellable rather than a false success.
          expect(hasCancel || hasPause, true);
          expect(play, findsNothing);
          await t.tap(hasCancel ? cancel : pause);
        }
        await t.pump();
        await advancedShot(t, root, name: 'gif-manual-002-second-tap');
        final hashes = <int>{};
        for (int i = 0; i < 24; i++) {
          await frames(2);
          if (sourcePixels.evaluate().isNotEmpty) {
            hashes.add(await _hash(t, t.widget<RawImage>(sourcePixels).image!));
          }
        }
        debugPrint(
          'GIF manual second tap actual distinct hashes=${hashes.length} play=${play.evaluate().isNotEmpty} pause=${pause.evaluate().isNotEmpty}',
        );
        if (baseline) {
          expect(
            hashes.length,
            greaterThan(1),
            reason: 'old second tap did not cancel real GIF',
          );
          expect(pause, findsOneWidget);
        } else {
          expect(hashes, {
            first,
          }, reason: 'explicit cancellation preserves original pixels');
          expect(play, findsOneWidget);
          expect(pause, findsNothing);
          expect(cancel, findsNothing);
          await t.tap(play);
          await t.pump();
          final resumed = <int>{};
          for (int i = 0; i < 24; i++) {
            await frames(2);
            if (sourcePixels.evaluate().isNotEmpty) {
              resumed.add(
                await _hash(t, t.widget<RawImage>(sourcePixels).image!),
              );
            }
          }
          expect(resumed.length, greaterThan(1));
          expect(pause, findsOneWidget);
        }
        await advancedShot(t, root, name: 'gif-manual-003-actual-result');
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        store.dispose();
        await MediaPlaybackPreferences.setDataSaver(false);
      }
    },
  );
}

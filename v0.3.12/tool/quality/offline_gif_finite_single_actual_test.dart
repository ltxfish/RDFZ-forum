// Actual ForumApp feed from durable local post data and real original GIF
// frames. Diagnostic for a no-op static GIF decode loop and explicit replay
// after a finite animation ended. No fake codec or frame counters.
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

final _before = Platform.environment['RDFZ_GIF_FINITE_SINGLE_BEFORE'] == '1';
const _step = Duration(microseconds: 16667);

Future<void> _frames(WidgetTester t, int count) async {
  for (var i = 0; i < count; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 7)),
    );
    await t.pump(_step);
  }
  expect(t.takeException(), isNull);
}

Future<void> _wait(WidgetTester t, bool Function() ready, String reason) async {
  for (var i = 0; i < 120 && !ready(); i++) {
    await _frames(t, 1);
  }
  expect(ready(), true, reason: reason);
}

Future<bool> _red(WidgetTester t, ui.Image image) async {
  return (await t.runAsync(() async {
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final o = (image.height ~/ 2 * image.width + image.width ~/ 2) * 4;
    return data.getUint8(o) > data.getUint8(o + 1) + 100;
  }))!;
}

void main() {
  for (final single in [true, false]) {
    final fixture = single ? 'single-infinite' : 'finite-once';
    testWidgets(
      'actual feed $fixture codec has meaningful playback and no hidden static churn',
      (t) async {
        advancedViewport(t);
        await advancedCjk(t);
        await MediaPlaybackPreferences.setDataSaver(false);
        final dir = Directory.systemTemp.createTempSync('gif-finite');
        final media = Directory('${dir.path}/forum_media')..createSync();
        final original = '${media.path}/photo-123.gif';
        final input = File('test/fixtures/gif_ratio_regression/$fixture.gif');
        input.copySync(original);
        final metadata = (await t.runAsync(() async {
          final decoder = await ui.instantiateImageCodec(
            input.readAsBytesSync(),
          );
          final result = (decoder.frameCount, decoder.repetitionCount);
          decoder.dispose();
          return result;
        }))!;
        expect(metadata.$1, single ? 1 : 2);
        // Some native codecs normalize the loop extension for a one-frame
      // GIF. Measure its actual repetition metadata, do not presume -1.
      if (!single) expect(metadata.$2, 0);
        const id = 'actual-gif-finite';
        final document = jsonEncode({
          'schema': 1,
          'mine': [
            {
              'id': id,
              'author': ForumStore.meId,
              'body': '实际GIF画面',
              'classId': ForumStore.demoClass,
              'board': '本班级',
              'at': DateTime.utc(2030, 3, 5).millisecondsSinceEpoch,
              'image': original,
            },
          ],
        });
        const channel = MethodChannel('offline.gif.finite-single');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'read' ? document : null,
        );
        final store = ForumStore(channel: channel);
        await store.load();
        final root = GlobalKey();
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store),
            ),
          );
          await _frames(t, 52);
          final tab = find.text('本班').hitTestable();
          if (tab.evaluate().isNotEmpty) {
            await t.tap(tab.first);
            await _frames(t, 32);
          }
          final source = find
              .byWidgetPredicate((w) => w is XPostImage && w.data.id == id)
              .hitTestable();
          final gif = find.descendant(
            of: source,
            matching: find.byType(ControlledGifPhoto),
          );
          final raw = find.descendant(
            of: gif,
            matching: find.byWidgetPredicate(
              (w) => w is RawImage && w.image != null,
            ),
          );
          await _wait(
            t,
            () => raw.evaluate().isNotEmpty,
            'real GIF source pixels',
          );
          final element = t.element(gif);
          ui.Image frame() => t.widget<RawImage>(raw).image!;
          final handles = <int>{};
          final colours = <bool>{};
          for (var i = 0; i < 42; i++) {
            final current = frame();
            handles.add(identityHashCode(current));
            colours.add(await _red(t, current));
            await _frames(t, 1);
          }
          expect(t.element(gif), same(element));
          if (single) {
            final play = find
                .descendant(of: gif, matching: find.byTooltip('播放 GIF'))
                .hitTestable();
            final pause = find
                .descendant(of: gif, matching: find.byTooltip('暂停 GIF'))
                .hitTestable();
            debugPrint(
              'GIF_SINGLE before=$_before metadata=$metadata actualHandleGenerations=${handles.length} colors=$colours play=${play.evaluate().length} pause=${pause.evaluate().length}',
            );
            expect(colours, {true});
            if (!_before) {
              expect(
                handles.length,
                1,
                reason: 'single source frame must not be decoded over and over',
              );
              expect(
                play,
                findsNothing,
                reason: 'a still GIF has no meaningful play command',
              );
              expect(pause, findsNothing);
            }
            await advancedShot(t, root, name: 'single-gif-steady');
          } else {
            expect(
              await _red(t, frame()),
              isFalse,
              reason: 'finite source ended at its actual final green frame',
            );
            final finalFrame = frame();
            final play = find
                .descendant(of: gif, matching: find.byTooltip('播放 GIF'))
                .hitTestable();
            expect(play, findsOneWidget);
            await advancedShot(t, root, name: 'finite-before-replay');
            await t.tap(play);
            await t.pump();
            final replayColours = <bool>[];
            for (var i = 0; i < 35; i++) {
              final current = frame();
              if (!identical(current, finalFrame))
                replayColours.add(await _red(t, current));
              await _frames(t, 1);
            }
            debugPrint(
              'GIF_FINITE before=$_before metadata=$metadata replayColors=$replayColours',
            );
            expect(
              replayColours,
              isNotEmpty,
              reason: 'real replay request resulted in a decoder frame',
            );
            if (!_before) {
              expect(
                replayColours.first,
                isTrue,
                reason:
                    'explicit replay actually starts with the original first frame',
              );
              expect(
                replayColours,
                contains(false),
                reason: 'real finite animation reaches its final frame again',
              );
              expect(await _red(t, frame()), isFalse);
            }
            await advancedShot(t, root, name: 'finite-after-replay');
          }
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          store.dispose();
          messenger.setMockMethodCallHandler(channel, null);
          dir.deleteSync(recursive: true);
        }
      },
    );
  }
}

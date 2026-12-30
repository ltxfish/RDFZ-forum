// Exercise real feed/detail anchors and the engine's animated .img decoder.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/controlled_gif.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
import 'advanced_test_support.dart';
import 'offline0312_native_predictive_card_actual_test.dart' show nativeBack;

void main() {
  for (final mode in ['feed', 'detail', 'reduced', 'saver']) {
    testWidgets('GIF viewer real .img playback and return from $mode', (
      t,
    ) async {
      final reduced = mode == 'reduced';
      advancedViewport(t, reduced: reduced);
      t.view.display.refreshRate = 120;
      addTearDown(t.view.display.resetRefreshRate);
      t.view.systemGestureInsets = const FakeViewPadding(left: 44, right: 44);
      await advancedCjk(t);
      await MediaPlaybackPreferences.setDataSaver(mode == 'saver');
      final dir = Directory.systemTemp.createTempSync('gif-tour');
      addTearDown(() => dir.deleteSync(recursive: true));
      final media = Directory('${dir.path}/forum_media')..createSync();
      final path = '${media.path}/photo-123.img';
      File('test/fixtures/gif_ratio_regression/portrait.gif').copySync(path);
      const body = '竖版动图测试';
      final data = jsonEncode({
        'schema': 1,
        'mine': [
          {
            'id': 'tour',
            'author': ForumStore.meId,
            'body': body,
            'classId': ForumStore.demoClass,
            'board': '本班级',
            'at': DateTime.utc(2030, 3, 5).millisecondsSinceEpoch,
            'image': path,
          },
        ],
      });
      const channel = MethodChannel('qa.gif.28');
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
      const step = Duration(microseconds: 8333);
      final viewer = find.byType(XImageViewer, skipOffstage: false);
      Finder gif(Finder parent) => find.descendant(
        of: parent,
        matching: find.byType(ControlledGifPhoto),
      );
      final anchor = gif(
        mode == 'detail'
            ? find.byType(PostDetailScreen)
            : find.byWidgetPredicate(
                (w) => w is XPostImage && w.data.id == 'tour',
              ),
      );
      final front = gif(viewer);
      final fade = find.byKey(const Key('gif-viewer-fade'));
      double alpha() => t.widget<FadeTransition>(fade).opacity.value;
      double scale() => t
          .widget<ScaleTransition>(find.byKey(const Key('gif-viewer-scale')))
          .scale
          .value;
      ui.Image pixels(Finder parent) {
        final raw = find.descendant(
          of: parent,
          matching: find.byWidgetPredicate(
            (w) => w is RawImage && w.image != null,
          ),
        );
        expect(raw, findsOneWidget);
        final image = t.widget<RawImage>(raw).image!;
        expect(image.debugDisposed, isFalse);
        return image;
      }

      Future<void> advance([int n = 1]) async {
        for (int i = 0; i < n; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 8)),
          );
          await t.pump(step);
        }
        expect(t.takeException(), isNull);
      }

      final capturing =
          mode == 'detail' &&
          Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null;
      Future<void> shot(int i) async {
        if (capturing) {
          await advancedShot(
            t,
            root,
            name: 'tour-${(i + 72).toString().padLeft(3, "0")}',
          );
        }
      }

      Future<void> systemBack() => messenger.handlePlatformMessage(
        SystemChannels.navigation.name,
        SystemChannels.navigation.codec.encodeMethodCall(
          const MethodCall('popRoute'),
        ),
        null,
      );

      Future<void> open() async {
        await t.tapAt(t.getCenter(anchor));
        await t.pump();
        expect(viewer, findsOneWidget);
        expect(t.widget<XImageViewer>(viewer).gifTransition, isTrue);
        expect(
          find.descendant(of: viewer, matching: find.byType(Hero)),
          findsNothing,
        );
      }

      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(store: store),
          ),
        );
        await advance(80);
        final tab = find.text('本班').hitTestable();
        if (tab.evaluate().isNotEmpty) {
          await t.tap(tab.first);
          await advance(60);
        }
        if (mode == 'detail') {
          await t.tap(find.text(body, findRichText: true).hitTestable().first);
          await advance(70);
        }
        final rect = t.getRect(anchor);
        final initial = pixels(anchor);
        await advance(16);
        if (reduced) {
          expect(pixels(anchor), same(initial));
          await open();
          await advance(3);
          expect(fade, findsNothing);
          expect(
            ModalRoute.of(t.element(viewer))!.animation!.isCompleted,
            true,
          );
          pixels(front);
          await systemBack();
          await advance(3);
          expect(viewer, findsNothing);
          expect(pixels(anchor), same(initial));
          return;
        }
        if (mode == 'saver') {
          expect(pixels(anchor), same(initial));
          await t.tap(
            find.descendant(of: anchor, matching: find.byTooltip('播放 GIF')),
          );
          await advance(20);
        }
        expect(pixels(anchor), isNot(same(initial)));
        // Wait just beyond a frame boundary so the one successor is ready.
        final previous = pixels(anchor);
        for (int i = 0; i < 20 && identical(pixels(anchor), previous); i++) {
          await advance();
        }
        await advance(3);
        if (capturing) {
          for (int i = -72; i < 0; i++) {
            await shot(i);
            await advance();
          }
        }
        final tapped = pixels(anchor);
        await shot(0);
        if (mode == 'saver') {
          File(path).renameSync('$path.hold');
          await open();
          for (var i = 0; i < 38; i++) {
            await advance();
            expect(pixels(front).isCloneOf(tapped), true);
          }
          expect(
            find.descendant(of: front, matching: find.byTooltip('播放 GIF')),
            findsOneWidget,
          );
          File('$path.hold').renameSync(path);
          await systemBack();
          await advance(30);
          expect(viewer, findsNothing);
          pixels(anchor);
          return;
        }
        // A successfully transferred native-size decoder needs no file open
        // in either direction. The engine already owns its immutable buffer.
        if (mode == 'feed') File(path).renameSync('$path.hold');
        await open();
        final route = ModalRoute.of(t.element(viewer))!;
        expect(route.transitionDuration.inMilliseconds, 210);
        expect(route.reverseTransitionDuration.inMilliseconds, 170);
        double lastOpacity = 0, lastScale = 1.14;
        var advancedDuringEntry = false;
        for (int i = 1; i <= 31; i++) {
          await advance();
          expectSameRect(t.getRect(anchor), rect, tolerance: .1);
          expect(pixels(anchor), same(tapped));
          final frame = pixels(front);
          if (i == 1) expect(frame.isCloneOf(tapped), true);
          if (i < 26 && !frame.isCloneOf(tapped)) advancedDuringEntry = true;
          expect(alpha(), greaterThanOrEqualTo(lastOpacity - .0001));
          expect(scale(), lessThanOrEqualTo(lastScale + .0001));
          lastScale = scale();
          lastOpacity = alpha();
          if (i == 10) {
            expect(lastScale, inInclusiveRange(1.04, 1.12));
            expect(lastOpacity, inInclusiveRange(.4, .8));
          }
          await shot(i);
        }
        expect(advancedDuringEntry, isTrue, reason: 'GIF moves before 210 ms');
        expect(lastOpacity, 1);
        expect(lastScale, 1);
        for (int i = 32; i < 82; i++) {
          await advance();
          await shot(i);
        }
        final closing = pixels(front);
        if (mode == 'detail') {
          await t.tap(find.byTooltip('关闭').hitTestable());
        } else {
          await systemBack();
        }
        await t.pump();
        expect(pixels(anchor).isCloneOf(closing), true);
        final returned = pixels(anchor);
        var advancedDuringExit = false;
        for (int i = 82; i < 115; i++) {
          await advance();
          expectSameRect(t.getRect(anchor), rect, tolerance: .1);
          await shot(i);
          if (route.animation?.isDismissed != false ||
              viewer.evaluate().isEmpty)
            continue;
          expect(pixels(front), same(closing));
          expect(alpha(), lessThanOrEqualTo(lastOpacity + .0001));
          expect(scale(), greaterThanOrEqualTo(lastScale - .0001));
          lastOpacity = alpha();
          lastScale = scale();
          if (!identical(pixels(anchor), returned)) advancedDuringExit = true;
        }
        expect(
          advancedDuringExit,
          isTrue,
          reason: 'inline GIF resumes during fade',
        );
        expect(viewer, findsNothing);
        expect(closing.debugDisposed, true);
        debugPrint(
          '$mode: both surfaces had pixels throughout, playback advanced during entry and exit',
        );
        if (capturing) {
          for (int i = 115; i < 175; i++) {
            await advance();
            await shot(i);
          }
        }
        if (mode == 'feed') File('$path.hold').renameSync(path);
        await advance(8);
        // Mid-entry system Back must reverse at the current pose.
        await open();
        await advance(9);
        final a = alpha(), s = scale();
        await systemBack();
        await t.pump();
        expect(alpha(), closeTo(a, .001));
        expect(scale(), closeTo(s, .001));
        for (int i = 0; i < 14; i++) {
          await advance();
          if (viewer.evaluate().isNotEmpty &&
              fade.evaluate().isNotEmpty &&
              alpha() > 0)
            pixels(front);
          pixels(anchor);
        }
        expect(viewer, findsNothing);
        await advance(8);
        await open();
        await advance(36);
        expect(await nativeBack(t, 'startBackGesture', progress: 0), true);
        await nativeBack(t, 'updateBackGestureProgress', progress: .54);
        await advance(3);
        expect(alpha(), lessThan(1));
        pixels(front);
        await nativeBack(t, 'cancelBackGesture');
        for (int i = 0; i < 42; i++) {
          await advance();
          pixels(front);
        }
        expect(alpha(), 1);
        expect(scale(), 1);
        await t.drag(front, const Offset(0, 245));
        await advance(35);
        expect(viewer, findsNothing);
        pixels(anchor);
        expectSameRect(t.getRect(anchor), rect, tolerance: .1);
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        store.dispose();
        await MediaPlaybackPreferences.setDataSaver(false);
      }
    });
  }
}

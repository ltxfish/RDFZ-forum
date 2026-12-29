// Actual ForumApp -> two imported photographs -> full-screen filmstrip.
// A mouse tap is not substituted for the double touch, thumbnail tap or swipe.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';

import 'advanced_test_support.dart';

void main() {
  final before = Platform.environment['RDFZ_GALLERY_RESELECT_BEFORE'] == '1';
  for (final mode in [
    'rest',
    'interrupt',
    'reduced',
    if (!before) 'takeover',
  ]) {
    testWidgets('real forum album: $mode zoom, reselect thumbnail, single swipe and back', (
      t,
    ) async {
      final reduced = mode == 'reduced';
      advancedViewport(t, narrow: reduced, reduced: reduced);
      await advancedCjk(t);
      final temp = Directory.systemTemp.createTempSync('forum-gallery-resel');
      final media = Directory('${temp.path}/forum_media')..createSync();
      final first = '${media.path}/photo-123.img';
      final second = '${media.path}/photo-124.img';
      // The distributed original campus photo is the same source before/after.
      File('assets/campus.jpg').copySync(first);
      File('test/fixtures/v4_media/hero-revoke-marker.png').copySync(second);
      addTearDown(() => temp.deleteSync(recursive: true));
      final id = 'qa-gallery-reselect-$mode';
      final data = jsonEncode({
        'schema': 1,
        'mine': [
          {
            'id': id,
            'author': ForumStore.meId,
            'classId': ForumStore.demoClass,
            'body': '相册交互验证',
            'board': '本班级',
            'at': DateTime.utc(2030, 3, 5).millisecondsSinceEpoch,
            'image': first,
            'images': [first, second],
          },
        ],
      });
      const channel = MethodChannel('qa.gallery.reselect');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (c) async => c.method == 'read' ? data : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel);
      await store.load();
      final root = GlobalKey();
      final source = find
          .byWidgetPredicate((w) => w is XPostImage && w.data.id == id)
          .hitTestable();
      final viewer = find.byType(XImageViewer);
      Finder inViewer(Finder f) => find.descendant(of: viewer, matching: f);
      Finder page() => inViewer(find.byType(PageView));
      final step = const Duration(microseconds: 16667);
      final capture = advancedCaptureDirectory(t);
      final trace = <Map<String, Object?>>[];
      TransformationController currentCtl() {
        final ivs = t.widgetList<InteractiveViewer>(
          inViewer(find.byType(InteractiveViewer)),
        );
        final index = t.widget<PageView>(page()).controller!.page!.round();
        return ivs
            .firstWhere(
              (iv) =>
                  (iv.key == null) &&
                  ((iv.child as SizedBox).child
                      is ValueListenableBuilder<double>),
              orElse: () => ivs.elementAt(index.clamp(0, ivs.length - 1)),
            )
            .transformationController!;
      }

      final imageCenter = reduced
          ? const Offset(155, 320)
          : const Offset(193, 405);
      final focal = imageCenter + const Offset(-42, -31);
      double scale() => currentCtl().value.getMaxScaleOnAxis();
      bool unlocked() =>
          t.widget<PageView>(page()).physics is! NeverScrollableScrollPhysics;
      Future<void> record(String phase) async {
        final n = trace.length;
        trace.add({
          'phase': phase,
          'us': t.binding.clock.now().microsecondsSinceEpoch,
          'scale': scale(),
          'swipeEnabled': unlocked(),
          'page': t.widget<PageView>(page()).controller!.page,
        });
        if (capture != null) {
          await advancedShot(
            t,
            root,
            name: 'gallery-$mode-${n.toString().padLeft(3, '0')}',
          );
        }
      }

      Future<void> frames(int n) async {
        for (var i = 0; i < n; i++) {
          await t.pump(step);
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
        await qaSettle(t);
        final tab = find.text('本班').hitTestable();
        if (tab.evaluate().isNotEmpty) {
          await t.tap(tab.first);
          await qaSettle(t);
        }
        expect(source, findsOneWidget);
        final srcRect = t.getRect(source), srcElement = t.element(source);
        await t.tapAt(
          Offset(srcRect.left + srcRect.width * .24, srcRect.center.dy),
        );
        await frames(22);
        expect(viewer, findsOneWidget);
        expect(find.text('1/2'), findsOneWidget);
        final raw = inViewer(
          find.byWidgetPredicate((w) => w is RawImage && w.image != null),
        );
        for (var k = 0; k < 30 && raw.evaluate().isEmpty; k++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 8)),
          );
          await t.pump(step);
        }
        expect(raw, findsWidgets);
        final focalImage = find.descendant(
          of: inViewer(find.byType(InteractiveViewer)).first,
          matching: find.byWidgetPredicate(
            (w) => w is RawImage && w.image != null,
          ),
        );
        for (var k = 0; k < 60 && focalImage.evaluate().isEmpty; k++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 8)),
          );
          await t.pump(step);
        }
        expect(focalImage, findsWidgets);
        if (mode == 'takeover') {
          Future<void> doubleFocal() async {
            await t.tapAt(focal);
            await t.pump(kDoubleTapMinTime + const Duration(milliseconds: 22));
            await t.tapAt(focal);
            await t.pump();
            await frames(18);
          }

          Finder thumb(int i) =>
              inViewer(find.byTooltip('第 $i 张')).hitTestable();
          await doubleFocal();
          expect(scale(), closeTo(2.5, .001));
          await t.tap(thumb(1));
          await t.pump();
          await frames(4);
          final mid = scale();
          expect(mid, inExclusiveRange(1.01, 2.49));
          // Grab the moving image away from its center; two actual pointers
          // take over without an old tween repainting over the new gesture.
          final a = await t.startGesture(
            focal - const Offset(25, 0),
            pointer: 21,
          );
          final b = await t.startGesture(
            focal + const Offset(25, 0),
            pointer: 22,
          );
          await a.moveBy(const Offset(-19, 1));
          await b.moveBy(const Offset(19, 1));
          await t.pump(step);
          final grabbed = scale();
          await a.moveBy(const Offset(-12, 0));
          await b.moveBy(const Offset(12, 0));
          await t.pump(step);
          final pinched = scale();
          expect(pinched, greaterThan(grabbed + .01));
          await frames(18);
          expect(scale(), closeTo(pinched, .001));
          await a.up();
          await b.up();
          await t.pump();
          // Another photo must never inherit the outgoing zoom or close intent.
          await t.tap(thumb(2));
          await t.pump();
          await frames(30);
          expect(find.text('2/2'), findsOneWidget);
          expect(scale(), closeTo(1, .001));
          expect(unlocked(), isTrue);
          // Reverse the horizontal handoff before onPageChanged would fire.
          await t.tap(thumb(1));
          await t.pump();
          await frames(1);
          final moving = t.widget<PageView>(page()).controller!.page!;
          expect(moving, inExclusiveRange(.5, 1.0));
          await t.tap(thumb(2));
          await t.pump();
          await frames(30);
          expect(find.text('2/2'), findsOneWidget);
          expect(t.widget<PageView>(page()).controller!.page, closeTo(1, .001));
          // Remove the originally authorized local post while zoom is settling.
          await doubleFocal();
          await t.tap(thumb(2));
          await t.pump();
          await frames(3);
          expect(scale(), inExclusiveRange(1.01, 2.49));
          expect(await store.deletePost(store.postById(id)!), isTrue);
          await t.pump();
          expect(find.byKey(const Key('media-revoked-black')), findsOneWidget);
          expect(raw, findsNothing);
          final black = await advancedShot(
            t,
            root,
            name: 'gallery-takeover-revoked',
          );
          expect(black.at(imageCenter), Colors.black);
          await qaSettle(t);
          expect(viewer, findsNothing);
          print(
            'GALLERY_TAKEOVER mid=$mid grabbed=$grabbed controlled=$pinched reversePage=$moving revokedFirstFrame=black',
          );
          return;
        }
        await record('fit');
        await frames(12);
        await t.tapAt(focal);
        await t.pump(kDoubleTapMinTime + const Duration(milliseconds: 22));
        await t.tapAt(focal);
        await t.pump(Duration.zero);
        for (var k = 0; k < (mode == 'interrupt' ? 4 : 18); k++) {
          await t.pump(step);
          await record('zoom_in');
        }
        final start = scale();
        expect(start, greaterThan(1.08));
        if (mode != 'interrupt') expect(start, closeTo(2.5, .001));
        expect(unlocked(), isFalse);
        await record('zoomed');
        final thumb = inViewer(find.byTooltip('第 1 张')).hitTestable();
        expect(thumb, findsOneWidget);
        await t.tap(thumb);
        await t.pump(Duration.zero);
        final scales = <double>[scale()];
        await record('thumb_tap');
        for (var i = 0; i < 18; i++) {
          await t.pump(step);
          scales.add(scale());
          await record('reset');
        }
        final atNatural = scale(), allowed = unlocked();
        if (before) {
          expect(
            allowed,
            isFalse,
            reason:
                'baseline: stale paging/zoom state after choosing the active thumbnail',
          );
          if (mode == 'interrupt') {
            expect(
              atNatural,
              greaterThan(2.4),
              reason: 'the abandoned zoom-in reclaimed the thumbnail selection',
            );
          } else {
            expect(
              atNatural,
              closeTo(1, .001),
              reason: 'matrix already reset; stale mode not released',
            );
            expect(
              scales.first,
              closeTo(1, .001),
              reason: 'baseline hard jump',
            );
          }
        } else {
          expect(atNatural, closeTo(1, .001));
          expect(
            allowed,
            isTrue,
            reason: 'paging and system back available when photo is fit',
          );
          for (var i = 1; i < scales.length; i++) {
            expect(
              scales[i],
              lessThanOrEqualTo(scales[i - 1] + .001),
              reason: 'no rebound to abandoned zoom',
            );
          }
          if (reduced) {
            expect(scales.first, closeTo(1, .001));
          } else {
            expect(
              scales.where((s) => s > 1.001 && s < start - .001).length,
              greaterThan(2),
              reason:
                  'same item smoothly settles rather than an abrupt size jump',
            );
          }
        }
        // Exactly one natural finger swipe, not a controller change.
        final origin = imageCenter + const Offset(50, 0);
        final finger = await t.startGesture(origin);
        for (var k = 1; k <= 14; k++) {
          await finger.moveTo(
            origin + Offset(-240 * k / 14, 0),
            timeStamp: step * k,
          );
          await t.pump(step);
          await record('swipe');
        }
        await finger.up(timeStamp: step * 15);
        final controller = t.widget<PageView>(page()).controller!;
        for (var k = 0; k < 120; k++) {
          await t.pump(step);
          await record('settle');
          if (!controller.position.isScrollingNotifier.value) break;
        }
        expect(controller.position.isScrollingNotifier.value, isFalse);
        final pageNumber = controller.page!;
        if (before) expect(pageNumber, closeTo(0, .001));
        if (!before) {
          expect(pageNumber, closeTo(1, .001));
          expect(find.text('2/2'), findsOneWidget);
        }
        await record('one_swipe_result');
        if (!before) {
          await t.binding.handlePopRoute();
          await frames(20);
          expect(viewer, findsNothing);
          expect(t.element(source), same(srcElement));
          expectSameRect(t.getRect(source), srcRect);
        }
        print(
          'GALLERY_RESELECT mode=$mode before=$before start=$start reset=$atNatural unlocked=$allowed oneSwipePage=$pageNumber samples=$scales',
        );
        if (capture != null) {
          capture.createSync(recursive: true);
          File('${capture.path}/gallery-$mode.json').writeAsStringSync(
            const JsonEncoder.withIndent('  ').convert(trace),
          );
        }
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump(const Duration(milliseconds: 500));
        store.dispose();
      }
    });
  }
}

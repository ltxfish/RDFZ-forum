// Actual ForumApp picker callback and Profile/Detail routes. The platform
// SAF result is a real local original GIF fixture, not a native-device claim.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/attachment_feedback.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'advanced_test_support.dart';

final before = Platform.environment['RDFZ_GIF_FIX_BEFORE'] == '1';
const step = Duration(microseconds: 16667);

Future<void> frames(WidgetTester t, int n) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await t.pump(step);
  }
  expect(t.takeException(), isNull);
}

Future<void> waitFor(WidgetTester t, bool Function() f, String reason) async {
  for (var i = 0; i < 100 && !f(); i++) {
    await frames(t, 1);
  }
  expect(f(), true, reason: reason);
}

Finder gifPixels(Finder parent) => find.descendant(
  of: parent,
  matching: find.byWidgetPredicate(
    (w) => w is RawImage && w.image != null,
    skipOffstage: false,
  ),
  skipOffstage: false,
);

Finder profilePost(String id) => find.descendant(
  of: find.byType(XProfilePage, skipOffstage: false),
  matching: find.byWidgetPredicate(
    (w) => w is XPostImage && w.data.id == id,
    skipOffstage: false,
  ),
  skipOffstage: false,
);

Future<int> hashImage(WidgetTester t, ui.Image image) async =>
    (await t.runAsync(() async {
      final b = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      return Object.hashAll(
        b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes),
      );
    }))!;

Future<void> showProfile(WidgetTester t) async {
  await waitFor(
    t,
    () => qaSemanticButton('我的').evaluate().isNotEmpty,
    'actual visible profile navigation after startup',
  );
  final nav = qaSemanticButton('我的').last;
  expect(nav, findsOneWidget);
  await t.tap(nav);
  await frames(t, 30);
  expect(find.byType(XProfilePage).hitTestable(), findsOneWidget);
}

Future<void> revealMedia(WidgetTester t, Finder raw) async {
  await waitFor(t, () => raw.evaluate().isNotEmpty, 'real GIF decode');
  expect(raw, findsOneWidget);
  final box = t.getRect(raw);
  if (box.bottom > 790) {
    // Actual finger scrolling, not fake geometry or direct controller jumps.
    await t.timedDragFrom(
      const Offset(190, 680),
      Offset(0, -(box.bottom - 760)),
      const Duration(milliseconds: 400),
    );
    await frames(t, 25);
  }
  expect(raw, findsOneWidget);
}

Future<void> measure(
  WidgetTester t,
  GlobalKey root,
  Finder raw,
  String name,
  double aspect, {
  required bool composer,
  double limit = 420,
}) async {
  final pixels = t.widget<RawImage>(raw);
  final rect = t.getRect(raw);
  final input = Size(
    pixels.image!.width.toDouble(),
    pixels.image!.height.toDouble(),
  );
  expect(input.aspectRatio, closeTo(aspect, .015));
  final fitted = applyBoxFit(pixels.fit!, input, rect.size);
  final destination = Alignment.center.inscribe(fitted.destination, rect);
  final shot = await advancedShot(t, root, name: name);
  // Observe actual painted edge colors, not just a declared aspect ratio.
  final top = shot.at(
    Offset(destination.center.dx, destination.top + destination.height * .10),
  );
  final bottom = shot.at(
    Offset(destination.center.dx, destination.top + destination.height * .90),
  );
  final red = top.r > top.g + .3 && top.r > top.b + .3;
  final blue = bottom.b > bottom.r + .3 && bottom.b > bottom.g + .3;
  debugPrint(
    'GIF_ASPECT $name src=$input card=$rect fit=${pixels.fit} fittedSrc=${fitted.source} fittedDest=$destination upperRed=$red lowerBlue=$blue',
  );
  if (before) {
    if (composer) {
      expect(rect.height, closeTo(rect.width * 9 / 16, 2));
      expect(pixels.fit, BoxFit.contain);
    } else {
      expect(pixels.fit, BoxFit.cover);
      expect(
        fitted.source.width * fitted.source.height,
        lessThan(input.width * input.height),
      );
    }
  } else {
    expect(pixels.fit, BoxFit.contain);
    expect(fitted.source.width, closeTo(input.width, .1));
    expect(fitted.source.height, closeTo(input.height, .1));
    expect(destination.size.aspectRatio, closeTo(aspect, .015));
    expect(rect.height, lessThanOrEqualTo(limit + .1));
    expect(red, true, reason: 'real source top is inside visible image');
    expect(blue, true, reason: 'real source bottom is inside visible image');
    if (composer) {
      expect(rect.height, closeTo(math.min(limit, rect.width / aspect), 2));
    } else {
      expect(
        rect.size.aspectRatio,
        closeTo(aspect, .02),
        reason: 'card adapts to original canvas, no fixed horizontal crop',
      );
    }
  }
}

void main() {
  for (final (shape, aspect, ext, reduced) in [
    ('portrait', .5, 'gif', false),
    ('square', 1.0, 'img', true), // legacy .img, actual GIF header
    ('wide', 2.0, 'gif', false),
  ]) {
    testWidgets(
      'actual uploaded $shape GIF composer profile detail original ratio',
      (t) async {
        advancedViewport(t, reduced: reduced);
        await advancedCjk(t);
        await MediaPlaybackPreferences.setDataSaver(false);
        final dir = Directory.systemTemp.createTempSync('actual-gif-$shape');
        final media = Directory('${dir.path}/forum_media')..createSync();
        final source = File('test/fixtures/gif_ratio_regression/$shape.gif');
        final gif = '${media.path}/photo-123.$ext';
        source.copySync(gif);
        const channel = MethodChannel('offline.gif.ratio.selection');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var picked = 0, saves = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'read') return '{}';
          if (call.method == 'photo') {
            picked++;
            return gif;
          }
          if (call.method == 'save') saves++;
          return null;
        });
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
          await frames(t, 36);
          final composeNav = find.byKey(const Key('nav-compose')).hitTestable();
          await waitFor(
            t,
            () => composeNav.evaluate().isNotEmpty,
            'actual visible Home compose control after completed startup',
          );
          await t.tap(composeNav);
          await frames(t, 30);
          final composer = find.byType(ComposeScreen);
          expect(composer, findsOneWidget);
          await t.tap(find.byTooltip('添加图片').hitTestable());
          final draft = find.descendant(
            of: composer,
            matching: find.byType(AttachmentPhotoPreview),
          );
          final draftPixels = gifPixels(draft);
          await waitFor(
            t,
            () => draftPixels.evaluate().isNotEmpty,
            'actual picked GIF decodes',
          );
          await frames(t, 15);
          expect(picked, 1);
          expect(
            File(gif).readAsBytesSync(),
            orderedEquals(source.readAsBytesSync()),
          );
          expect(find.byTooltip('移除图片').hitTestable(), findsOneWidget);
          expect(
            t.getSize(find.byTooltip('移除图片').hitTestable()).height,
            greaterThanOrEqualTo(48),
          );
          await measure(
            t,
            root,
            draftPixels,
            '$shape-01-compose',
            aspect,
            composer: true,
            limit: 360,
          );
          if (reduced) {
            final im = t.widget<RawImage>(draftPixels).image!;
            await frames(t, 18);
            expect(t.widget<RawImage>(draftPixels).image, same(im));
          } else {
            final hashes = <int>{};
            for (var i = 0; i < 5; i++) {
              await frames(t, 7);
              hashes.add(
                await hashImage(t, t.widget<RawImage>(draftPixels).image!),
              );
            }
            expect(
              hashes.length,
              greaterThan(1),
              reason: 'real animated GIF, not frozen screenshot',
            );
          }
          final label = '实测$shape动图';
          final editor = find
              .descendant(of: composer, matching: find.byType(TextField))
              .first;
          await t.enterText(editor, label);
          await t.pump();
          await t.tap(find.text('发布').hitTestable());
          await waitFor(
            t,
            () => composer.evaluate().isEmpty,
            'actual local publish returns',
          );
          expect(saves, greaterThan(0));
          final post = store.posts.singleWhere((p) => p.body == label);
          expect(post.images, [gif]);
          await showProfile(t);
          final card = profilePost(post.id);
          final raw = gifPixels(card);
          await revealMedia(t, raw);
          await measure(
            t,
            root,
            raw,
            '$shape-02-profile',
            aspect,
            composer: false,
          );
          // Open actual post body, not a standalone preview widget.
          final caption = find
              .descendant(
                of: find.byType(XProfilePage),
                matching: find.text(label),
              )
              .hitTestable();
          if (caption.evaluate().isEmpty) {
            await t.timedDragFrom(
              const Offset(190, 450),
              const Offset(0, 130),
              const Duration(milliseconds: 350),
            );
            await frames(t, 20);
          }
          expect(caption, findsOneWidget);
          await t.tap(caption);
          await frames(t, 40);
          final detail = find.byType(PostDetailScreen);
          expect(detail, findsOneWidget);
          final detailRaw = gifPixels(detail);
          await revealMedia(t, detailRaw);
          if (!before || shape != 'wide') {
            // In the baseline a cached aspect may already fix a particular
            // detail geometry. Only require the known Profile crop above.
            if (before) {
              await advancedShot(t, root, name: '$shape-03-detail');
            } else {
              await measure(
                t,
                root,
                detailRaw,
                '$shape-03-detail',
                aspect,
                composer: false,
                limit: 510,
              );
            }
          }
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          store.dispose();
          messenger.setMockMethodCallHandler(channel, null);
          dir.deleteSync(recursive: true);
          await MediaPlaybackPreferences.setDataSaver(false);
        }
      },
    );
  }

  testWidgets(
    'actual Profile GIF keeps last legal frame across discussion and system inactive, then clears on delete',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      await MediaPlaybackPreferences.setDataSaver(false);
      final dir = Directory.systemTemp.createTempSync('actual-gif-cover');
      final media = Directory('${dir.path}/forum_media')..createSync();
      final gif = '${media.path}/photo-888.gif';
      File('test/fixtures/gif_ratio_regression/portrait.gif').copySync(gif);
      const channel = MethodChannel('offline.gif.cover');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final stored = jsonEncode({
        'schema': 1,
        'mine': [
          {
            'id': 'actual-cover-gif',
            'author': ForumStore.meId,
            'body': '我的真实动图',
            'classId': ForumStore.demoClass,
            'board': '本班级',
            'at': DateTime.utc(2030, 3, 5).millisecondsSinceEpoch,
            'image': gif,
          },
        ],
      });
      messenger.setMockMethodCallHandler(
        channel,
        (c) async => c.method == 'read' ? stored : null,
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
        await frames(t, 36);
        await showProfile(t);
        final mediaCard = profilePost('actual-cover-gif');
        final raw = gifPixels(mediaCard);
        await revealMedia(t, raw);
        final tile = find.ancestor(
          of: mediaCard,
          matching: find.byType(PostTile, skipOffstage: false),
        );
        Finder reply() => find
            .descendant(of: tile, matching: qaSemanticButton('回复'))
            .hitTestable();
        expect(reply(), findsOneWidget);
        final first = t.widget<RawImage>(raw).image!;
        await advancedShot(t, root, name: 'cover-00-profile-live');
        await t.tap(reply());
        await t.pump();
        final observations = <bool>[];
        for (var i = 0; i < 20; i++) {
          await frames(t, 1);
          observations.add(raw.evaluate().isNotEmpty);
          if (i < 10 || i == 19) {
            await advancedShot(
              t,
              root,
              name: 'cover-open-${i.toString().padLeft(2, '0')}',
            );
          }
        }
        expect(find.text('班内讨论'), findsOneWidget);
        debugPrint(
          'GIF_COVER actual sheet samples=$observations disposed=${first.debugDisposed}',
        );
        if (before) {
          expect(observations, contains(false));
          expect(first.debugDisposed, true);
        } else {
          expect(
            observations.every((v) => v),
            true,
            reason: 'no blank legal underlay',
          );
          expect(t.widget<RawImage>(raw).image, same(first));
          expect(first.debugDisposed, false);
          // The same actual pixel handle is frozen while covered; no ticker
          // or frame decode continues even while advancing 333ms.
        }
        await t.tap(find.byTooltip('关闭讨论').hitTestable());
        for (var i = 0; i < 18; i++) {
          await frames(t, 1);
          if (!before)
            expect(
              raw,
              findsOneWidget,
              reason: 'return first frame keeps legal pixels',
            );
          if (i < 10 || i == 17)
            await advancedShot(
              t,
              root,
              name: 'cover-close-${i.toString().padLeft(2, '0')}',
            );
        }
        await waitFor(t, () => raw.evaluate().isNotEmpty, 'return actual GIF');
        final old = t.widget<RawImage>(raw).image!;
        final hashes = <int>{};
        for (var i = 0; i < 6; i++) {
          await frames(t, 7);
          hashes.add(await hashImage(t, t.widget<RawImage>(raw).image!));
        }
        expect(hashes.length, greaterThan(1), reason: 'real codec resumes');
        final suspended = t.widget<RawImage>(raw).image!;
        await advancedShot(t, root, name: 'inactive-00-before');
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump();
        for (var i = 0; i < 12; i++) {
          await frames(t, 1);
          if (!before) expect(t.widget<RawImage>(raw).image, same(suspended));
        }
        await advancedShot(t, root, name: 'inactive-01-held');
        if (before) {
          expect(raw, findsNothing);
          expect(suspended.debugDisposed, true);
        } else {
          expect(suspended.debugDisposed, false);
        }
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pump();
        if (!before)
          expect(
            raw,
            findsOneWidget,
            reason: 'system cancel/resumed first frame keeps pixels',
          );
        await advancedShot(t, root, name: 'inactive-02-first-resumed');
        await waitFor(
          t,
          () => raw.evaluate().isNotEmpty,
          'real GIF resumes after system inactive',
        );
        await frames(t, 12);
        expect(raw, findsOneWidget);
        expect(old.debugDisposed, true);
        // Direct actual source revocation while the parent tab is covered and
        // its ordinary UI store subscription is intentionally inactive.
        final revoked = t.widget<RawImage>(raw).image!;
        await t.tap(reply());
        await frames(t, 5);
        if (!before) expect(t.widget<RawImage>(raw).image, same(revoked));
        expect(
          await store.deletePost(store.postById('actual-cover-gif')!),
          true,
        );
        await t.pump();
        expect(
          raw,
          findsNothing,
          reason: 'first actual revoked frame has no old GIF',
        );
        expect(revoked.debugDisposed, true);
        await advancedShot(t, root, name: 'cover-revoked-first-actual');
        await frames(t, 15);
        expect(raw, findsNothing);
        debugPrint(
          'GIF_COVER actual revoked first raw=0 disposed=${revoked.debugDisposed}',
        );
      } finally {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        store.dispose();
        messenger.setMockMethodCallHandler(channel, null);
        dir.deleteSync(recursive: true);
        await MediaPlaybackPreferences.setDataSaver(false);
      }
    },
  );
}

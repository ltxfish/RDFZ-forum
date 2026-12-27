import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/media_hero.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';

Finder _flights() => find.byWidgetPredicate(
  (w) =>
      w is CustomPaint && w.painter?.runtimeType.toString() == '_FlightPainter',
);

Future<void> _mountApp(WidgetTester t) async {
  t.view.physicalSize = const Size(396, 880);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('campus.local');
  messenger.setMockMethodCallHandler(channel, (_) async => null);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  final store = ForumStore();
  await store.load();
  await t.pumpWidget(ForumApp(store: store));
  for (var i = 0; i < 15; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      try {
        await precacheImage((e.widget as Image).image, e);
      } catch (_) {}
    }
  });
  await t.pumpAndSettle();
}

void main() {
  test(
    'all intermediate crop rectangles preserve aspect and fit original pixels',
    () {
      for (final input in [
        const Size(1920, 960),
        const Size(900, 1800),
        const Size(2048, 2048),
      ]) {
        for (final area in [
          const Size(316, 158),
          const Size(364, 182),
          const Size(396, 880),
        ]) {
          for (final upper in [BoxFit.cover, BoxFit.contain]) {
            for (var k = 0; k <= 60; k++) {
              final g = photoFlightGeometry(
                input,
                area,
                k / 60,
                BoxFit.cover,
                upper,
              );
              expect(
                g.source.width / g.source.height,
                closeTo(g.destination.width / g.destination.height, 1e-8),
              );
              expect(g.source.left, greaterThanOrEqualTo(-1e-8));
              expect(g.source.top, greaterThanOrEqualTo(-1e-8));
              expect(g.source.right, lessThanOrEqualTo(input.width + 1e-8));
              expect(g.source.bottom, lessThanOrEqualTo(input.height + 1e-8));
              expect(g.destination.width, lessThanOrEqualTo(area.width + 1e-8));
              expect(
                g.destination.height,
                lessThanOrEqualTo(area.height + 1e-8),
              );
            }
          }
        }
      }
    },
  );

  testWidgets(
    'real feed row and detail carry one photo identity into viewer, then rapid reverse',
    (t) async {
      await _mountApp(t);
      final tile = find.byType(XPostImage).hitTestable().first;
      final sourceHero = find.descendant(of: tile, matching: find.byType(Hero));
      final tag = t.widget<Hero>(sourceHero).tag as PhotoHeroTag;
      expect(tag.naturalAspect, closeTo(2, .015));
      expect(photoAnchorVisible(t.element(tile)), isTrue);
      // Tap actual text in the same row, not the image fullscreen affordance.
      final body = find.textContaining('把熟悉的校园画进一张明信片').hitTestable().first;
      await t.tap(body);
      await t.pump();
      await t.pump(const Duration(milliseconds: 85));
      expect(
        _flights(),
        findsOneWidget,
        reason: 'a feed→detail flight from the real source image',
      );
      expect(t.takeException(), isNull);
      await t.pumpAndSettle();
      final detail = find.byType(PostDetailScreen);
      expect(detail, findsOneWidget);
      final detailHero = find.descendant(
        of: detail,
        matching: find.byType(Hero),
      );
      expect(t.widget<Hero>(detailHero).tag, same(tag));
      final endpoint = t.widget<Hero>(detailHero).child as MediaPhotoEndpoint;
      expect(endpoint.fit, BoxFit.cover);
      expect(endpoint.radius, greaterThan(0));
      final size = t.getSize(detailHero);
      expect(size.width / size.height, closeTo(tag.naturalAspect!, .03));

      final media = find.descendant(
        of: detail,
        matching: find.byType(MediaPhotoAnchor),
      );
      await t.tap(media);
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      expect(_flights(), findsOneWidget);
      // Back during the expansion: the in-flight crop must return to the detail,
      // instead of jumping to a duplicate feed widget or hanging as an overlay.
      Navigator.of(t.element(find.byType(XImageViewer))).pop();
      await t.pumpAndSettle();
      expect(find.byType(XImageViewer), findsNothing);
      expect(detail, findsOneWidget);
      expect(t.widget<Hero>(detailHero).tag, same(tag));
      expect(_flights(), findsNothing);
      expect(t.takeException(), isNull);

      Navigator.of(t.element(detail)).pop();
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      expect(_flights(), findsOneWidget);
      await t.pumpAndSettle();
      expect(detail, findsNothing);
      expect(t.widget<Hero>(sourceHero).tag, same(tag));
      expect(_flights(), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'short edge back from a photo detail cancels at original geometry',
    (t) async {
      await _mountApp(t);
      await t.tap(find.textContaining('把熟悉的校园画进一张明信片').hitTestable().first);
      await t.pumpAndSettle();
      final detail = find.byType(PostDetailScreen);
      expect(detail, findsOneWidget);
      final hero = find.descendant(of: detail, matching: find.byType(Hero));
      final tag = t.widget<Hero>(hero).tag;
      final before = t.getRect(hero);
      final touch = await t.startGesture(const Offset(2, 300));
      await touch.moveBy(
        const Offset(62, 0),
        timeStamp: const Duration(milliseconds: 400),
      );
      await t.pump(const Duration(milliseconds: 100));
      await touch.up(timeStamp: const Duration(milliseconds: 1000));
      await t.pumpAndSettle();
      expect(detail, findsOneWidget);
      expect(t.widget<Hero>(hero).tag, same(tag));
      expect(t.getRect(hero), before);
      expect(_flights(), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}

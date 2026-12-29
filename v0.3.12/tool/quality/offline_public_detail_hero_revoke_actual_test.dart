// Real public ForumApp caption -> PostDetailScreen shared-photo Hero.
// Original synthetic marker PNG; no screenshot substitute. Diagnose an
// actual model deletion during the true flight, not an artificial permission
// switch or a standalone fake route.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/media_hero.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'advanced_test_support.dart';

const _step = Duration(microseconds: 16667);
final _before = Platform.environment['RDFZ_PUBLIC_HERO_REVOKE_BEFORE'] == '1';
final _flight = find.byWidgetPredicate(
  (w) =>
      w is CustomPaint && w.painter.runtimeType.toString() == '_FlightPainter',
  skipOffstage: false,
);

Future<void> _frames(WidgetTester t, int n) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 8)),
    );
    await t.pump(_step);
  }
  expect(t.takeException(), isNull);
}

Future<void> _wait(WidgetTester t, bool Function() ready, String reason) async {
  for (var i = 0; i < 100 && !ready(); i++) {
    await _frames(t, 1);
  }
  expect(ready(), isTrue, reason: reason);
}

int _marker(AdvancedShot shot, Rect rect) {
  final l = rect.left.floor().clamp(0, shot.width).toInt();
  final r = rect.right.ceil().clamp(0, shot.width).toInt();
  final top = rect.top.floor().clamp(0, shot.height).toInt();
  final b = rect.bottom.ceil().clamp(0, shot.height).toInt();
  var total = 0;
  for (var y = top; y < b; y++) {
    for (var x = l; x < r; x++) {
      final i = (y * shot.width + x) * 4;
      final red = shot.rgba[i], g = shot.rgba[i + 1], blue = shot.rgba[i + 2];
      // The actual encoded fixture background is RGB(238,10,244). A
      // neutral/pink campus illustration can have high red/blue too, but
      // its green component is high. Match our real saturated low-green
      // source (also when dimmed), not unrelated lawful feed pixels.
      if (red > 80 &&
          blue > 80 &&
          g < 45 &&
          g * 5 < (red < blue ? red : blue) &&
          (red - blue).abs() < 42) {
        total++;
      }
    }
  }
  return total;
}

void main() {
  testWidgets(
    'actual legal detail Hero preserves origin; deleting post midflight clears public source pixels',
    (t) async {
      final oldPlatform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      advancedViewport(t);
      final dir = Directory.systemTemp.createTempSync('public-hero-revoke');
      final media = Directory('${dir.path}/forum_media')..createSync();
      final original = '${media.path}/photo-123.png';
      File('test/fixtures/v4_media/hero-revoke-marker.png').copySync(original);
      const id = 'hero-revoke-real';
      const caption = '真实详情飞行权限';
      final document = jsonEncode({
        'schema': 1,
        'mine': [
          {
            'id': id,
            'author': ForumStore.meId,
            'body': caption,
            'classId': ForumStore.demoClass,
            'board': '本班级',
            'at': DateTime.utc(2030, 3, 5).millisecondsSinceEpoch,
            'image': original,
          },
        ],
      });
      const channel = MethodChannel('offline.public-hero-revoke');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var saves = 0, discarded = 0;
      String? persisted;
      final discardedPaths = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'read') return document;
        if (call.method == 'save') {
          saves++;
          final contents = call.arguments as String;
          persisted = contents;
          debugPrint(
            'HERO_STORE_SAVE containingOriginal=${contents.contains(original)}',
          );
        }
        if (call.method == 'discardPhoto') {
          debugPrint('HERO_STORE_DISCARD args=${call.arguments}');
          // Mock callbacks can run within a guarded tester.pump. Record
          // the exact actual argument and assert it after that frame.
          discardedPaths.add(call.arguments);
          discarded++;
          // Real native deletion is mocked, but the authorized model is
          // truly removed. Preserve bytes to detect a stale cached overlay,
          // not to simulate a successful erase of that overlay.
        }
        return null;
      });
      final store = ForumStore(channel: channel);
      final root = GlobalKey();
      try {
        await advancedCjk(t);
        await store.load();
        final record = store.postById(id)!;
        expect(record.mine, isTrue);
        expect(record.images, [original]);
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
          await _frames(t, 34);
        }
        final source = find
            .byWidgetPredicate((w) => w is XPostImage && w.data.id == id)
            .hitTestable();
        await _wait(
          t,
          () => source.evaluate().isNotEmpty,
          'real post image in actual feed',
        );
        final hero = find.descendant(of: source, matching: find.byType(Hero));
        PhotoHeroTag tag() => t.widget<Hero>(hero).tag as PhotoHeroTag;
        await _wait(
          t,
          () => hero.evaluate().isNotEmpty && tag().naturalAspect != null,
          'real decoded anchor metadata',
        );
        final rect = t.getRect(source),
            element = t.element(source),
            stableTag = tag();
        final first = await advancedShot(
          t,
          root,
          name: 'public-hero-00-authorized-source',
        );
        expect(_marker(first, rect), greaterThan(4000));

        // First a genuine authorized trip, not a revocation-only fake route.
        await t.tap(find.text(caption).hitTestable());
        await _wait(
          t,
          () => _flight.evaluate().isNotEmpty,
          'actual shared Hero from caption to detail',
        );
        await _frames(t, 2);
        final legalRect = t.getRect(_flight.first);
        final legal = await advancedShot(
          t,
          root,
          name: 'public-hero-01-legal-flight',
        );
        expect(_marker(legal, legalRect), greaterThan(2000));
        await _frames(t, 32);
        expect(find.byType(PostDetailScreen), findsOneWidget);
        expect(_flight, findsNothing);
        await t.tap(find.byType(BackButton).hitTestable());
        await _frames(t, 37);
        expect(find.byType(PostDetailScreen), findsNothing);
        expect(t.element(source), same(element));
        expect(tag(), same(stableTag));
        expectSameRect(rect, t.getRect(source), tolerance: .75);

        // Repeat same real route and revoke while its actual pixels are flying.
        await t.tap(find.text(caption).hitTestable());
        await _wait(
          t,
          () => _flight.evaluate().isNotEmpty,
          'second actual shared flight',
        );
        await _frames(t, 2);
        final flying = t.getRect(_flight.first);
        final active = await advancedShot(
          t,
          root,
          name: 'public-hero-02-live-before-revoke',
        );
        final livePixels = _marker(active, flying);
        expect(
          livePixels,
          greaterThan(2000),
          reason: 'real source still visible before deletion',
        );
        final removal = store.deletePost(record);
        expect(
          store.postById(id),
          isNull,
          reason: 'actual store immediately removes current authority',
        );
        await t.pump();
        final lost = await advancedShot(
          t,
          root,
          name: 'public-hero-03-first-revoked-frame',
        );
        final stale = _marker(
          lost,
          Offset.zero & Size(lost.width.toDouble(), lost.height.toDouble()),
        );
        debugPrint(
          'PUBLIC_HERO_REVOKE before=$_before livePixels=$livePixels firstRevokedPixels=$stale flightCount=${_flight.evaluate().length}',
        );
        if (_before) {
          expect(
            stale,
            greaterThan(0),
            reason:
                'old overlay still paints its source after authority removal',
          );
          expect(_flight, findsWidgets);
        } else {
          expect(
            stale,
            0,
            reason:
                'first actual frame after model revoke has no old media pixels',
          );
          expect(
            _flight,
            findsNothing,
            reason: 'old photo frame renderer removed in this frame',
          );
        }
        expect(await removal, isTrue);
        expect(saves, greaterThan(0));
        await _frames(t, 32);
        final settled = await advancedShot(
          t,
          root,
          name: 'public-hero-04-revoked-settled',
        );
        expect(
          _marker(
            settled,
            Offset.zero &
                Size(settled.width.toDouble(), settled.height.toDouble()),
          ),
          0,
        );
        expect(find.text('这条帖子已不存在'), findsOneWidget);
        await store.lastSave;
        debugPrint(
          'HERO_STORE_CLEANUP saveError=${store.saveError} discarded=$discarded physicalFixtureExists=${File(original).existsSync()}',
        );
        expect(store.saveError, isNull);
        expect(discarded, 1);
        expect(discardedPaths, [original]);
        final savedRows = (jsonDecode(persisted!) as Map)['mine'] as List;
        expect(
          savedRows.where((row) => row is Map && row['id'] == id),
          isEmpty,
        );
        expect(persisted!.contains(original), isFalse);
        debugPrint(
          'PUBLIC_HERO_REVOKE final missing=true discarded=$discarded saves=$saves',
        );
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        store.dispose();
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = oldPlatform;
        dir.deleteSync(recursive: true);
      }
    },
  );
}

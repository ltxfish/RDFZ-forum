import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/sp_common.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';

import 'plus25_navigation_test.dart' show fixture;

Future<AppearanceController> profile(
  WidgetTester t, {
  bool rtl = false,
  MotionStyle style = MotionStyle.vivid,
  XProfilePage page = const XProfilePage(),
}) async {
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = const Size(792, 1760);
  addTearDown(t.view.reset);
  final prefs = AppearanceController.memory()..setMotion(style);
  addTearDown(prefs.dispose);
  await t.pumpWidget(
    AppearanceScope(
      controller: prefs,
      child: MaterialApp(
        theme: buildXTheme(
          brightness: rtl ? Brightness.dark : Brightness.light,
        ),
        home: Scaffold(
          body: Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: page,
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return prefs;
}

void main() {
  testWidgets(
    'empty state labels occupy adjacent viewports, including on an early reverse',
    (t) async {
      await profile(t);
      await t.tap(find.text('回复'));
      await t.pumpAndSettle();
      await t.tap(find.text('媒体'));
      await t.pump();
      final reply = find.text('还没有回复'), media = find.text('还没有媒体');
      double x(Finder f) => t.getCenter(f).dx;
      double gap() => x(media) - x(reply);
      for (int i = 0; i < 5; i++) {
        await t.pump(const Duration(microseconds: 8333));
        expect(gap(), closeTo(396, .01));
      }
      final before = x(media);
      await t.tap(find.text('回复'));
      await t.pump();
      expect(x(media), closeTo(before, .01));
      for (int i = 0; i < 16; i++) {
        await t.pump(const Duration(microseconds: 8333));
        expect(gap(), closeTo(396, .01));
      }
      await t.pumpAndSettle();
      expect(x(reply), closeTo(198, .01));
      expect(media, findsNothing);
      expect(t.binding.transientCallbackCount, 0);
    },
  );
  final stroke = find.byKey(const Key('profile-tab-indicator'));
  for (final rtl in [false, true]) {
    testWidgets(
      'an interrupted jump retargets the painted stroke and the new content (rtl=$rtl)',
      (t) async {
        final ac = await profile(t, rtl: rtl);
        double x(Finder f) => t.getCenter(f).dx;
        final origin = x(stroke);
        final last = find.text('喜欢');
        final pointer = await t.startGesture(t.getCenter(last));
        await t.pump();
        await t.pump(const Duration(milliseconds: 60));
        final press = t.renderObject<RenderElasticPress>(
          find.ancestor(of: last, matching: find.byType(ElasticPress)),
        );
        expect(press.contactColor.a, 0);
        expect(press.contactScale, lessThan(1));
        expect(x(stroke), origin);
        await pointer.up();
        await t.pump();
        await t.pump(const Duration(milliseconds: 58));
        final midway = x(stroke);
        final ratio = (midway - origin) / (x(last) - origin);
        expect(ratio, inExclusiveRange(0, 1));
        final label = find.text('还没有喜欢的帖子');
        expect((x(label) - 198) * (rtl ? -1 : 1), greaterThan(0));
        expect(find.text('还没有媒体'), findsNothing);
        expect(find.text('还没有回复'), findsNothing);
        await t.tap(find.text('帖子'));
        await t.pump();
        expect(x(stroke), closeTo(midway, .01));
        await t.pump(const Duration(milliseconds: 34));
        expect((x(stroke) - origin).abs(), lessThan((midway - origin).abs()));
        ac.setMotion(MotionStyle.off);
        await t.pump();
        expect(x(stroke), closeTo(origin, .01));
        expect(label, findsNothing);
        await t.tap(find.text('媒体'));
        await t.pump();
        expect(x(stroke), closeTo(x(find.text('媒体')), .01));
        expect(x(find.text('还没有媒体')), closeTo(198, .01));
        await t.pumpAndSettle();
        expect(t.binding.transientCallbackCount, 0);
      },
    );
  }
  testWidgets(
    'translated content can be tapped and restores the deep list on revisit',
    (t) async {
      var presses = 0;
      final keys = List.generate(4, (i) => ValueKey('tap-$i'));
      await profile(
        t,
        style: MotionStyle.quick,
        page: XProfilePage(
          tabBuilder: (_, tab) => List.generate(
            tab == 1 ? 1 : 60,
            (i) => SizedBox(
              height: 76,
              child: Align(
                alignment: Alignment.centerLeft,
                child: GestureDetector(
                  key: i == 0 ? keys[tab] : null,
                  behavior: HitTestBehavior.opaque,
                  onTap: () => presses++,
                  child: const SizedBox(width: 20, height: 50),
                ),
              ),
            ),
          ),
        ),
      );
      final scroll = t
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      scroll.jumpTo(756);
      await t.pumpAndSettle();
      await t.tap(find.text('回复'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 15));
      final row = find.byKey(keys[1]);
      expect(t.getTopLeft(row).dx, greaterThan(10));
      await t.tap(row);
      expect(presses, 1);
      await t.pump(const Duration(milliseconds: 145));
      expect(t.getTopLeft(row).dx, closeTo(0, .01));
      await t.tap(find.text('帖子'));
      await t.pumpAndSettle();
      expect(scroll.offset, closeTo(756, 1));
      expect(row, findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('actual profile media selection skips 500 text rows', (t) async {
    final store = await fixture();
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      ForumScope(
        store: store,
        child: MaterialApp(
          theme: buildXTheme(),
          navigatorKey: nav,
          home: const Scaffold(),
          onGenerateRoute: AppRoutes.onGenerateRoute,
        ),
      ),
    );
    nav.currentState!.pushNamed(
      AppRoutes.profile,
      arguments: ProfileArgs(handle: 'orbit'),
    );
    await t.pumpAndSettle();
    final page = t.widget<XProfilePage>(find.byType(XProfilePage));
    expect(page.posts.length, greaterThan(500));
    store.people = 0;
    await t.tap(find.text('媒体').hitTestable().first);
    await t.pumpAndSettle();
    debugPrint(
      'PROFILE_MEDIA rows=${page.posts.length} userLookups=${store.people}',
    );
    expect(store.people, lessThan(25));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });
  test(
    'projection keeps source order and only resolves requested media rows',
    () {
      var converted = 0;
      final source = ProfileRows<int>(
        () => List.generate(400, (i) => i),
        (i) => 'id$i',
        (i) {
          converted++;
          return SpPost(
            id: 'id$i',
            author: 'a',
            handle: 'a',
            text: 'text',
            videoFile: i % 2 == 0 ? 'local.mp4' : null,
          );
        },
        hasMedia: (i) => i % 2 == 0,
      );
      expect(source.media.length, 200);
      expect(converted, 0);
      expect(source.media[2].id, 'id4');
      expect(source.media[2], same(source[4]));
      expect(converted, 1);
    },
  );
}

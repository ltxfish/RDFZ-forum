import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/search_profile/sp_common.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'actual discovery row does not dispatch unreadable actions $dark',
      (t) async {
        advancedViewport(t);
        await advancedCjk(t);
        final copied = <String>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData')
            copied.add(call.arguments['text'] as String);
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        final key = GlobalKey();
        final appearance = AppearanceController.memory(initialDark: dark)
          ..setMotion(MotionStyle.vivid);
        addTearDown(appearance.dispose);
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: AppearanceScope(
              controller: appearance,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: buildXTheme(
                  brightness: dark ? Brightness.dark : Brightness.light,
                ),
                home: XSearchPage(
                  posts: const [],
                  groups: const [SpGroup(name: '校园摄影')],
                ),
              ),
            ),
          ),
        );
        await qaSettle(t);
        final more = find.byTooltip('更多选项 · 校园摄影').hitTestable().first;
        final target = find.text('复制名称');
        final panel = find.byKey(const ValueKey('discovery-menu-clip'));
        await t.tap(more);
        await t.pump();
        final prefix = dark ? 'dark' : 'light';
        await advancedShot(t, key, name: '$prefix-000');
        int hiddenHits = 0;
        Offset? early;
        double? earlyOpacity;
        for (int i = 1; i <= 35; i++) {
          await t.pump(const Duration(microseconds: 8333));
          if (panel.evaluate().isEmpty) break;
          final fading = find
              .ancestor(of: target, matching: find.byType(FadeTransition))
              .first;
          final opacity = t.widget<FadeTransition>(fading).opacity.value;
          final hit = target.hitTestable().evaluate().isNotEmpty;
          final clipBox = t.getRect(panel);
          final clipShape = t
              .widget<ClipRRect>(panel)
              .clipper!
              .getClip(clipBox.size);
          final point = t.getCenter(target);
          final inPaint = clipShape.contains(point - clipBox.topLeft);
          if (opacity == 0 && hit) hiddenHits++;
          if (opacity == 0 && inPaint) {
            early = point;
            earlyOpacity = opacity;
          }
          if (i <= 12 && i % 2 == 0)
            await advancedShot(
              t,
              key,
              name: '$prefix-${i.toString().padLeft(3, '0')}',
            );
          if (early != null) break;
        }
        debugPrint(
          'MENU EARLY dark=$dark hits=$hiddenHits opacity=$earlyOpacity point=$early',
        );
        final candidate =
            Platform.environment['RDFZ_MENU_ACTION_CANDIDATE'] == '1';
        expect(
          early,
          isNotNull,
          reason: 'real hidden action lies within reveal geometry',
        );
        if (candidate) expect(hiddenHits, 0);
        if (early != null) {
          await advancedShot(t, key, name: '$prefix-early-hit');
          await t.tapAt(early);
          await qaSettle(t);
          debugPrint('MENU EARLY actual copied=$copied');
          if (candidate) {
            expect(copied, isEmpty);
            expect(panel, findsOneWidget);
          } else {
            expect(copied, ['校园摄影']);
          }
        }
        if (panel.evaluate().isEmpty) {
          await t.tap(more);
        }
        await qaSettle(t);
        final full = await advancedShot(t, key, name: '$prefix-full');
        final rect = t.getRect(panel);
        final clip = t
            .widget<ClipRRect>(panel)
            .clipper!
            .getClip(rect.size)
            .outerRect
            .shift(rect.topLeft);
        if (!dark)
          expect(
            full.lumaOf(clip.bottomCenter + const Offset(0, 5)),
            lessThan(
              full.lumaOf(clip.bottomCenter + const Offset(0, 70)) - .01,
            ),
          );
        final prior = copied.length;
        await t.tap(target.hitTestable());
        await t.pump();
        expect(
          copied.length,
          prior + (candidate ? 1 : 0),
          reason:
              'a visible selected action dispatches immediately on pop result',
        );
        expect(
          panel,
          findsOneWidget,
          reason: 'original animated close remains visible',
        );
        await t.pump(const Duration(milliseconds: 64));
        expect(
          panel,
          findsOneWidget,
          reason: 'the action does not replace or skip the closing animation',
        );
        expect(copied.length, prior + (candidate ? 1 : 0));
        await qaSettle(t);
        expect(copied.length, prior + 1);
        expect(copied.last, '校园摄影');
        expect(panel, findsNothing);
        await advancedShot(t, key, name: '$prefix-dismissed');
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await qaSettle(t);
      },
    );
  }
  testWidgets(
    'actual discovery search request begins before its real panel closes',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildXTheme(),
            home: XSearchPage(
              posts: const [],
              groups: const [SpGroup(name: '校园摄影')],
            ),
          ),
        ),
      );
      await qaSettle(t);
      final menu = find.byKey(const ValueKey('discovery-menu-clip'));
      final result = find.byKey(const PageStorageKey('search-results'));
      await t.tap(find.byTooltip('更多选项 · 校园摄影').hitTestable().first);
      await qaSettle(t);
      expect(result, findsNothing);
      await t.tap(find.text('搜索相关帖子').hitTestable().first);
      await t.pump();
      final candidate =
          Platform.environment['RDFZ_MENU_ACTION_CANDIDATE'] == '1';
      expect(result, candidate ? findsOneWidget : findsNothing);
      expect(menu, findsOneWidget);
      await advancedShot(t, key, name: 'search-actual-first-frame');
      await t.pump(const Duration(milliseconds: 64));
      expect(menu, findsOneWidget);
      expect(result, candidate ? findsOneWidget : findsNothing);
      await qaSettle(t);
      expect(result, findsOneWidget);
      expect(menu, findsNothing);
      await advancedShot(t, key, name: 'search-actual-final');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await qaSettle(t);
    },
  );
}

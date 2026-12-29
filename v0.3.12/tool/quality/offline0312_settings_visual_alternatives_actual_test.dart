// Same real app, user commands and viewport across the three isolated
// Settings styles. This captures Flutter engine output, not device FPS.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/usage/usage_health.dart';
import 'advanced_test_support.dart';

Finder _page() => find.byType(SettingsPrivacyPage);
Finder _text(String text) =>
    find.descendant(of: _page(), matching: find.text(text));
Finder _scroll() =>
    find.descendant(of: _page(), matching: find.byType(Scrollable)).first;

Future<void> _reach(WidgetTester t, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    // The newly grouped real Settings can have the next command above the
    // current lazy viewport. Physically scroll the same list back before
    // searching forwards; no row visibility/semantics assertion is removed.
    final position = t.state<ScrollableState>(_scroll()).position;
    for (
      int i = 0;
      i < 30 && position.pixels > .5 && finder.evaluate().isEmpty;
      i++
    ) {
      await t.drag(_scroll(), const Offset(0, 280));
      await qaSettle(t);
    }
  }
  if (finder.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      finder,
      160,
      scrollable: _scroll(),
      maxScrolls: 20,
    );
  }
  await t.ensureVisible(finder);
  await qaSettle(t);
  expect(finder.hitTestable(), findsOneWidget);
}

Future<void> _back(WidgetTester t) async {
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  await t.binding.handlePopRoute();
  await qaSettle(t);
}

void main() {
  for (final narrow in [false, true]) {
    for (final dark in [false, true]) {
      final tag = '${narrow ? '320-200' : '396'}-${dark ? 'dark' : 'light'}';
      testWidgets('real settings visual alternatives $tag', (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        final semantics = t.ensureSemantics();
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const local = MethodChannel('campus.local');
        messenger.setMockMethodCallHandler(
          local,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(local, null));
        final oldSaver = MediaPlaybackPreferences.dataSaver.value;
        try {
          await MediaPlaybackPreferences.setDataSaver(false);
          final store = ForumStore();
          await store.load();
          // Normal production startup owns this actual controller. Inject
          // its real memory persistence here, without starting Splash.
          final usage = UsageHealthController(
            persistence: MemoryUsageHealthPersistence(),
          );
          await usage.load();
          addTearDown(usage.dispose);
          final appearance = AppearanceController.memory(
            initialDark: dark,
            welcomePending: false,
          )..setMotion(narrow ? MotionStyle.off : MotionStyle.vivid);
          final root = GlobalKey();
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(
                store: store,
                appearance: appearance,
                usageHealth: usage,
              ),
            ),
          );
          await qaSettle(t);
          await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
          await qaSettle(t);
          final drawer = find.byType(Drawer, skipOffstage: false);
          final settings = find.descendant(
            of: drawer,
            matching: find.text('设置'),
          );
          if (settings.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              settings,
              160,
              scrollable: find
                  .descendant(of: drawer, matching: find.byType(Scrollable))
                  .first,
            );
          }
          await t.ensureVisible(settings);
          await qaSettle(t);
          await t.tap(settings.hitTestable());
          await qaSettle(t);
          expect(_page(), findsOneWidget);
          final route = t.element(_page());
          final palette = CampusPalette.of(route);
          expect(palette.isDark, dark);
          final name = _text(store.me.name);
          final handle = _text(store.me.handle);
          expect(name, findsOneWidget);
          expect(handle, findsOneWidget);
          for (final target in [name, handle]) {
            final render = t.renderObject<RenderParagraph>(target);
            expect(render.didExceedMaxLines, isFalse);
            final text = t.widget<Text>(target);
            expect(text.style!.color, palette.identityText);
          }
          final initial = await advancedShot(t, root, name: '$tag-initial');
          final candidate =
              Platform.environment['RDFZ_SETTINGS_VISUAL_CANDIDATE'] == '1';
          final background = candidate
              ? (dark ? Colors.black : Colors.white)
              : (dark ? const Color(0xFF08080A) : const Color(0xFFF1F2F6));
          // Sample the actual paper gutters, never an arbitrary palette
          // getter or the coloured content of a selected command.
          for (final point in [const Offset(1, 100), const Offset(1, 310)]) {
            expect(
              initial.at(point),
              background,
              reason: '$tag paper at $point',
            );
          }
          final metrics = <String, Object?>{
            'identityName': t.getRect(name).toString(),
            'identityHandle': t.getRect(handle).toString(),
            'topSideBackground': initial.at(const Offset(1, 100)).toARGB32(),
            'bodySideBackground': initial.at(const Offset(1, 310)).toARGB32(),
            'items': <String, Object?>{},
          };
          void noPublicSampler() {
            expect(
              find.byKey(
                const Key('frame-sampling-entry'),
                skipOffstage: false,
              ),
              findsNothing,
            );
            expect(_text('帧耗时测试'), findsNothing);
            expect(_text('流畅度诊断'), findsNothing);
          }

          noPublicSampler();
          Future<void> row(String label, {bool capture = false}) async {
            final text = _text(label);
            await _reach(t, text);
            noPublicSampler();
            final hit = find
                .ancestor(of: text, matching: find.byType(InkWell))
                .first;
            expect(hit.hitTestable(), findsOneWidget);
            final size = t.getSize(hit);
            expect(size.height, greaterThanOrEqualTo(48 - 1e-6));
            expect(size.width, greaterThanOrEqualTo(48 - 1e-6));
            final RenderParagraph r = t.renderObject(text);
            expect(r.didExceedMaxLines, isFalse);
            (metrics['items']! as Map<String, Object?>)[label] = {
              'hitRect': t.getRect(hit).toString(),
              'titleRect': t.getRect(text).toString(),
            };
            if (capture) {
              final held = await t.startGesture(t.getCenter(hit));
              await t.pump(const Duration(milliseconds: 33));
              await advancedShot(t, root, name: '$tag-about-held');
              await held.cancel();
              await qaSettle(t);
            }
          }

          // Reach through the genuine visible scroller and verify all rows'
          // tap targets and complete native labels, not screenshot-only boxes.
          for (final label in [
            '你的账号',
            '校园身份登录',
            '外观',
            '本机使用提醒',
            '隐私和安全',
            '通知',
            '退出登录',
            '清除本机数据',
            '关于人大附中论坛',
          ]) {
            // Both prior offline-login modes remain a real command. No
            // identity service is invoked by this visual fixture.
            final actual = label == '校园身份登录' && appearance.offlineLogin
                ? '校园身份'
                : label;
            await row(actual, capture: label == '关于人大附中论坛');
          }
          noPublicSampler();
          await advancedShot(t, root, name: '$tag-bottom');
          final about = _text('关于人大附中论坛');
          await t.tap(about.hitTestable());
          await qaSettle(t);
          expect(find.byType(AboutForumPage), findsOneWidget);
          await advancedShot(t, root, name: '$tag-about-actual');
          await _back(t);
          expect(t.element(_page()), same(route));

          // Actual switches, an actual secondary route, and an account
          // command remain available. No destructive command is executed.
          final scrollable = t.state<ScrollableState>(_scroll());
          scrollable.position.jumpTo(0);
          await qaSettle(t);
          final saver = find.byKey(const Key('settings-data-saver'));
          await _reach(t, saver);
          expect(t.getSize(saver).height, greaterThanOrEqualTo(48 - 1e-6));
          await t.tap(saver.hitTestable());
          await qaSettle(t);
          expect(MediaPlaybackPreferences.dataSaver.value, isTrue);
          await advancedShot(t, root, name: '$tag-saver-on');
          await t.tap(saver.hitTestable());
          await qaSettle(t);
          expect(MediaPlaybackPreferences.dataSaver.value, isFalse);

          final entry = find.byKey(const Key('appearance-custom-entry'));
          await _reach(t, entry);
          await t.tap(entry.hitTestable());
          await qaSettle(t);
          expect(find.byType(AppearanceSettingsPage), findsOneWidget);
          await _back(t);
          expect(t.element(_page()), same(route));

          scrollable.position.jumpTo(0);
          await qaSettle(t);
          await _reach(t, name);
          await t.tap(name.hitTestable());
          await qaSettle(t);
          expect(find.byType(XProfilePage).hitTestable(), findsOneWidget);
          await _back(t);
          expect(t.element(_page()), same(route));
          await advancedShot(t, root, name: '$tag-account-return');
          expect(t.takeException(), isNull);
          final out = advancedCaptureDirectory(t);
          if (out != null) {
            out.createSync(recursive: true);
            File(
              '${out.path}/$tag-metrics.json',
            ).writeAsStringSync(jsonEncode(metrics));
          }
          await _back(t);
          expect(find.byType(HomeShell), findsOneWidget);
          expect(_page(), findsNothing);
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
        } finally {
          await MediaPlaybackPreferences.setDataSaver(oldSaver);
          semantics.dispose();
        }
      });
    }
  }
}

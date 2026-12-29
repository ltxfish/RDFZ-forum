// Same actual +19 entry, live commands and geometry for TG-inspired alternatives.
// Real fixture pixels and virtual frame timestamps, never physical device FPS.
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
import 'package:tweaxy/settings/settings_ink_glyph.dart';
import 'package:tweaxy/onboarding/campus_sign_in.dart';
import 'package:tweaxy/usage/usage_health_page.dart';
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
    // An actual secondary page returned to a deep Settings read position.
    // A lazy earlier row isn't mounted yet. Physically drag the same list
    // toward its original top before looking forward, rather than silently
    // bypassing the real route/action or assuming the target is below.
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

final stage = Platform.environment['RDFZ_SETTINGS_TG_STAGE'] ?? 'baseline';

void main() {
  for (final narrow in [false, true]) {
    for (final dark in [false, true]) {
      final tag = '${narrow ? '320-200' : '396'}-${dark ? 'dark' : 'light'}';
      testWidgets('actual TG settings complete entry $tag', (t) async {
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
          final background = dark ? Colors.black : Colors.white;
          // Sample the actual paper gutters, never an arbitrary palette
          // getter or the coloured content of a selected command.
          for (final point in [const Offset(1, 100), const Offset(1, 310)]) {
            expect(
              initial.at(point),
              background,
              reason: '$tag paper at $point',
            );
          }
          // The real reference uses independent quiet groups on its dark
          // background; compare the rendered group surface, not a mock.
          final accountRow = find
              .ancestor(of: _text('你的账号'), matching: find.byType(InkWell))
              .first;
          expect(accountRow.hitTestable(), findsOneWidget);
          final accountInk = find.descendant(
            of: accountRow,
            matching: find.byType(SettingsInkGlyph),
          );
          expect(accountInk, findsOneWidget);
          final accountRect = t.getRect(accountRow);
          final panelPoint = Offset(
            accountRect.left + 4,
            accountRect.center.dy,
          );
          final expectedPanel = stage.startsWith('A')
              ? (dark ? palette.field : palette.raisedSurface)
              : palette.background;
          expect(initial.at(panelPoint), expectedPanel);
          final metrics = <String, Object?>{
            'identityName': t.getRect(name).toString(),
            'identityHandle': t.getRect(handle).toString(),
            'topSideBackground': initial.at(const Offset(1, 100)).toARGB32(),
            'bodySideBackground': initial.at(const Offset(1, 310)).toARGB32(),
            'items': <String, Object?>{},
            'groupPaper': initial.at(panelPoint).toARGB32(),
            'entryStage': stage,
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
            // Use the actual laid-out paragraph glyph rows. The earlier
            // fixed right-hand value compressed 校园身份登录 unnecessarily.
            final charBoxes = r.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: label.length),
            );
            final visualLines = charBoxes
                .map((b) => b.top.round())
                .toSet()
                .length;
            if (stage != 'baseline' && label.startsWith('校园身份')) {
              expect(
                visualLines,
                1,
                reason:
                    'The real full campus identity title has its own readable axis',
              );
              if (narrow) {
                final actualValue = appearance.offlineLogin ? '离线版不可核验' : '未核验';
                final inlineValue = find.descendant(
                  of: hit,
                  matching: find.text(actualValue),
                );
                expect(inlineValue, findsOneWidget);
                expect(
                  t.getRect(inlineValue).top,
                  greaterThanOrEqualTo(t.getRect(text).bottom - 1),
                );
              }
              await advancedShot(t, root, name: '$tag-campus-identity');
            }
            if (stage.startsWith('A')) {
              final leading = find.descendant(
                of: hit,
                matching: find.byType(SettingsInkGlyph),
              );
              expect(leading, findsOneWidget);
              // Actual panel and glyph are fitted inside the same 48dp row.
              expect(t.getRect(hit).contains(t.getCenter(leading)), isTrue);
            }

            if (stage == 'A-final' && narrow) {
              final words = switch (label) {
                '你的账号' => ['资料', '头像', '名片'],
                '外观' => ['主题', '背景', '动效'],
                '隐私和安全' => ['数据', '公开范围'],
                _ => null,
              };
              if (words != null) {
                final baselineY = <int>{};
                for (final word in words) {
                  final desc = find.descendant(
                    of: hit,
                    matching: find.text(word),
                  );
                  expect(desc, findsOneWidget);
                  final paragraph = t.renderObject<RenderParagraph>(desc);
                  final boxes = paragraph.getBoxesForSelection(
                    TextSelection(baseOffset: 0, extentOffset: word.length),
                  );
                  expect(
                    boxes.map((b) => b.top.round()).toSet().length,
                    1,
                    reason: 'Real complete purpose word must never split',
                  );
                  baselineY.add(t.getRect(desc).top.round());
                }
                expect(
                  baselineY.length,
                  1,
                  reason:
                      'All measured compact actual purpose words fit the same reading line at 320/200',
                );
              }
            }
            (metrics['items']! as Map<String, Object?>)[label] = {
              'hitRect': t.getRect(hit).toString(),
              'titleRect': t.getRect(text).toString(),
              'visualLines': visualLines,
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
          final aboutPage = find.byType(AboutForumPage);
          expect(aboutPage, findsOneWidget);
          // The actual visible About must follow the shipped app version.
          // Future version bumps cannot silently leave an old hardcoded build.
          final versionMatch = RegExp(
            r'^version:\s*([^+\s]+)\+(\d+)\s*$',
            multiLine: true,
          ).firstMatch(File('pubspec.yaml').readAsStringSync());
          expect(versionMatch, isNotNull);
          const versionOverride = String.fromEnvironment('APP_VERSION');
          const buildOverride = int.fromEnvironment(
            'APP_BUILD',
            defaultValue: -1,
          );
          final expectedVersion = versionOverride.isEmpty
              ? versionMatch!.group(1)!
              : versionOverride;
          final expectedBuild = buildOverride == -1
              ? int.parse(versionMatch!.group(2)!)
              : buildOverride;
          final realVersion = find.descendant(
            of: aboutPage,
            matching: find.text('$expectedVersion ($expectedBuild)'),
          );
          expect(realVersion, findsOneWidget);
          await t.ensureVisible(realVersion);
          await qaSettle(t);
          expect(realVersion.hitTestable(), findsOneWidget);
          await advancedShot(t, root, name: '$tag-about-actual');
          await _back(t);
          expect(t.element(_page()), same(route));

          // Test the exact offline authority/status and real existing routes,
          // leaving destructive actions cancelled and data untouched. The
          // paired ordinary and large-text branches cover these interactions.
          if ((!narrow && !dark) || (narrow && dark)) {
            final sourcePost = store.postById('s1');
            final sourcePerson = store.me;
            Future<void> command(String label) async {
              final target = _text(label);
              await _reach(t, target);
              await t.tap(target.hitTestable());
              await qaSettle(t);
            }

            Future<void> leaveCommand() async {
              await _back(t);
              expect(t.element(_page()), same(route));
            }

            await command(appearance.offlineLogin ? '校园身份' : '校园身份登录');
            if (appearance.offlineLogin) {
              expect(find.text('此版本使用本地昵称登录，无法验证校园身份。'), findsOneWidget);
            } else {
              expect(find.byType(CampusSignInPage), findsOneWidget);
            }
            await leaveCommand();
            await command('隐私和安全');
            expect(find.textContaining('未连接审核服务'), findsOneWidget);
            await leaveCommand();
            await command('通知');
            expect(find.text('本机体验版不会发送通知或群组邀请。'), findsOneWidget);
            await leaveCommand();
            await command('本机使用提醒');
            expect(find.byType(UsageHealthPage), findsOneWidget);
            await leaveCommand();
            await command('退出登录');
            expect(find.text('退出本机体验？'), findsOneWidget);
            final cancelLogout = find.text('取消').hitTestable();
            expect(cancelLogout, findsOneWidget);
            await t.tap(cancelLogout);
            await qaSettle(t);
            expect(t.element(_page()), same(route));
            await command('清除本机数据');
            expect(find.text('确认删除？'), findsOneWidget);
            final cancelClear = find.text('取消');
            await t.ensureVisible(cancelClear);
            await qaSettle(t);
            await t.tap(cancelClear.hitTestable());
            await qaSettle(t);
            expect(t.element(_page()), same(route));
            expect(store.me, same(sourcePerson));
            expect(store.postById('s1'), same(sourcePost));
          }

          // Actual switches, an actual secondary route, and an account
          // command remain available. No destructive command is executed.
          final scrollable = t.state<ScrollableState>(_scroll());
          scrollable.position.jumpTo(0);
          await qaSettle(t);
          final saver = find.byKey(const Key('settings-data-saver'));
          await _reach(t, saver);
          expect(t.getSize(saver).height, greaterThanOrEqualTo(48 - 1e-6));
          if (stage == 'A-final') {
            final videoPhrase = find.descendant(
              of: saver,
              matching: find.text('视频、GIF'),
            );
            final allowedPhrase = find.descendant(
              of: saver,
              matching: find.text('可自动播放'),
            );
            for (final phrase in [videoPhrase, allowedPhrase]) {
              expect(phrase, findsOneWidget);
              final r = t.renderObject<RenderParagraph>(phrase);
              final boxes = r.getBoxesForSelection(
                TextSelection(
                  baseOffset: 0,
                  extentOffset: t.widget<Text>(phrase).data!.length,
                ),
              );
              expect(boxes.map((b) => b.top.round()).toSet().length, 1);
            }
            if (narrow)
              expect(
                t.getRect(allowedPhrase).top,
                greaterThanOrEqualTo(t.getRect(videoPhrase).bottom - 1),
              );
            await advancedShot(t, root, name: '$tag-saver-complete-words');
          }

          await t.tap(saver.hitTestable());
          await qaSettle(t);
          expect(MediaPlaybackPreferences.dataSaver.value, isTrue);
          expect(
            find.descendant(of: saver, matching: find.text('仅手动播放')),
            findsOneWidget,
          );
          await advancedShot(t, root, name: '$tag-saver-on');
          await t.tap(saver.hitTestable());
          await qaSettle(t);
          expect(MediaPlaybackPreferences.dataSaver.value, isFalse);

          final entry = find.byKey(const Key('appearance-custom-entry'));
          await _reach(t, entry);
          await t.tap(entry.hitTestable());
          await qaSettle(t);
          expect(find.byType(AppearanceSettingsPage), findsOneWidget);
          // Real theme control from the very route the user opens. Preserve
          // live state and verify it on returning to the same Settings page.
          final teal = find.byKey(const Key('appearance-accent-teal'));
          if (teal.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              teal,
              160,
              scrollable: find
                  .descendant(
                    of: find.byType(AppearanceSettingsPage),
                    matching: find.byType(Scrollable),
                  )
                  .first,
              maxScrolls: 20,
            );
          }
          await t.ensureVisible(teal);
          await qaSettle(t);
          expect(teal.hitTestable(), findsOneWidget);
          await t.tap(teal.hitTestable());
          await qaSettle(t);
          expect(appearance.accent, CampusAccent.teal);
          if (!narrow && dark) {
            final back = find
                .descendant(
                  of: find.byType(AppearanceSettingsPage),
                  matching: find.byType(BackButton),
                )
                .hitTestable();
            expect(back, findsOneWidget);
            final finger = await t.startGesture(t.getCenter(back));
            await t.pump(const Duration(milliseconds: 16));
            await advancedShot(t, root, name: '$tag-return-held');
            await finger.up();
            await t.pump();
            final trace = <Map<String, Object?>>[];
            for (var i = 0; i <= 28; i++) {
              if (i > 0) await t.pump(const Duration(microseconds: 16667));
              final frame = '$tag-return-' + i.toString().padLeft(3, '0');
              await advancedShot(t, root, name: frame);
              trace.add({
                'frame': frame,
                'virtualUs': t.binding.clock.now().microsecondsSinceEpoch,
                'settingsHit': _page().hitTestable().evaluate().isNotEmpty,
                'appearanceMounted': find
                    .byType(AppearanceSettingsPage, skipOffstage: false)
                    .evaluate()
                    .isNotEmpty,
              });
            }
            metrics['actualReturnTrace'] = trace;
            await qaSettle(t);
          } else {
            await _back(t);
          }
          expect(t.element(_page()), same(route));
          expect(CampusPalette.of(route).accent, CampusAccent.teal);
          await advancedShot(t, root, name: '$tag-accent-return');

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

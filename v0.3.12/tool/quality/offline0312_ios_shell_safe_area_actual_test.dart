// Apple UI compatibility: actual Flutter route/layout/gesture simulation on
// the host engine. No claim of physical iPhone, Xcode, or native plugin QA.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/settings/settings_ink_glyph.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'advanced_test_support.dart';

final candidate = Platform.environment['RDFZ_IOS_UI_CANDIDATE'] == '1';

void iosViewport(
  WidgetTester t,
  Size size,
  EdgeInsets insets,
  double scale, {
  bool reduced = false,
}) {
  t.view.devicePixelRatio = 3;
  t.view.physicalSize = size * 3;
  t.view.padding = FakeViewPadding(
    left: insets.left * 3,
    right: insets.right * 3,
    top: insets.top * 3,
    bottom: insets.bottom * 3,
  );
  t.view.viewPadding = FakeViewPadding(
    left: insets.left * 3,
    right: insets.right * 3,
    top: insets.top * 3,
    bottom: insets.bottom * 3,
  );
  t.view.systemGestureInsets = FakeViewPadding(bottom: insets.bottom * 3);
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  if (reduced) {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(
          disableAnimations: true,
          reduceMotion: true,
        );
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  addTearDown(t.view.reset);
}

// The retained dock's composite root is not itself a hit target in the
// Profile overlay. Use the real semantic button just as the older shell
// continuity fixture does, not a bypassed callback or synthetic widget.
Finder dock(String label) => qaSemanticButton(label).last;

Future<void> showSetting(WidgetTester t) async {
  final header = find.byType(XHomeHeader).first;
  final avatar = find
      .descendant(of: header, matching: find.byTooltip('打开个人菜单'))
      .hitTestable();
  expect(avatar, findsOneWidget);
  await t.tap(avatar);
  await qaSettle(t);
  final drawer = find.byType(Drawer, skipOffstage: false);
  final target = find.descendant(of: drawer, matching: find.text('设置'));
  if (target.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      target,
      140,
      scrollable: find
          .descendant(of: drawer, matching: find.byType(Scrollable))
          .first,
      maxScrolls: 20,
    );
  }
  await t.ensureVisible(target);
  await qaSettle(t);
  expect(target.hitTestable(), findsOneWidget);
  await t.tap(target.hitTestable());
  await qaSettle(t);
  expect(find.byType(SettingsPrivacyPage), findsOneWidget);
}

Future<void> persistReport(
  WidgetTester t,
  String name,
  Map<String, Object?> report,
) async {
  final dir = advancedCaptureDirectory(t);
  if (dir != null) {
    dir.createSync(recursive: true);
    File('${dir.path}/$name.json').writeAsStringSync(jsonEncode(report));
  }
}

void main() {
  for (final spec in [
    (
      name: 'ios-393-852-portrait',
      size: const Size(393, 852),
      insets: const EdgeInsets.only(top: 47, bottom: 34),
      scale: 1.0,
      dark: false,
    ),
    (
      name: 'ios-320-640-200',
      size: const Size(320, 640),
      insets: const EdgeInsets.only(top: 20),
      scale: 2.0,
      dark: true,
    ),
    (
      name: 'ipad-768-1024-portrait',
      size: const Size(768, 1024),
      insets: const EdgeInsets.only(top: 24, bottom: 20),
      scale: 1.0,
      dark: false,
    ),
    (
      name: 'ios-852-393-landscape',
      size: const Size(852, 393),
      insets: const EdgeInsets.only(left: 47, right: 47, bottom: 21),
      scale: 1.2,
      dark: true,
    ),
  ]) {
    testWidgets(
      'actual iOS safe viewport and shell commands ${spec.name}',
      (t) async {
        iosViewport(t, spec.size, spec.insets, spec.scale);
        await advancedCjk(t);
        final semantics = t.ensureSemantics();
        final bus =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const local = MethodChannel('campus.local');
        bus.setMockMethodCallHandler(
          local,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => bus.setMockMethodCallHandler(local, null));
        final store = ForumStore(clock: () => DateTime.utc(2026, 12, 28, 4));
        await store.load();
        final appearance = AppearanceController.memory(
          initialDark: spec.dark,
          welcomePending: false,
        );
        final root = GlobalKey();
        final safe = Rect.fromLTRB(
          spec.insets.left,
          spec.insets.top,
          spec.size.width - spec.insets.right,
          spec.size.height - spec.insets.bottom,
        );
        final controls = <Map<String, Object?>>[];
        final violations = <String>[];
        void inspect(
          String name,
          Finder f, {
          bool visual = false,
          bool centerOnly = false,
        }) {
          final target = visual ? f : f.hitTestable();
          expect(
            target.evaluate().length,
            1,
            reason: 'Actual $name exists and is reachable',
          );
          final box = t.getRect(target);
          final checked = centerOnly
              ? Rect.fromCenter(center: box.center, width: 36, height: 36)
              : box;
          final fits =
              checked.left >= safe.left - .5 &&
              checked.right <= safe.right + .5 &&
              checked.top >= safe.top - .5 &&
              checked.bottom <= safe.bottom + .5;
          if (!fits) violations.add(name);
          if (!visual && !centerOnly)
            expect(
              box.size.shortestSide,
              greaterThanOrEqualTo(48 - .1),
              reason: 'Actual $name has a full touch target',
            );
          final measured = {
            'name': name,
            'rect': box.toString(),
            'checked': checked.toString(),
            'safe': fits,
          };
          controls.add(measured);
          debugPrint('IOS_SAFE_CONTROL ${spec.name} ${jsonEncode(measured)}');
        }

        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          final home = find.byType(HomeShell);
          expect(Theme.of(t.element(home)).platform, TargetPlatform.iOS);
          final header = find.byType(XHomeHeader).first;
          inspect('home-mark', find.byKey(const Key('home-mark-tap')));
          inspect(
            'home-avatar',
            find.descendant(of: header, matching: find.byTooltip('打开个人菜单')),
          );
          inspect(
            'home-search',
            find.descendant(of: header, matching: find.byTooltip('搜索')),
          );
          inspect('dock-home', dock('首页'), centerOnly: true);
          inspect('dock-profile', dock('我的'), centerOnly: true);
          inspect(
            'dock-compose',
            find.byKey(const Key('nav-compose')),
            centerOnly: true,
          );
          await advancedShot(t, root, name: '${spec.name}-home');
          // Same Settings entry as Android/user, retaining real route.
          await showSetting(t);
          final settings = find.byType(SettingsPrivacyPage);
          final settingsElement = t.element(settings);
          final settingGlyph = find
              .descendant(of: settings, matching: find.byType(SettingsInkGlyph))
              .first;
          inspect('settings-first-glyph', settingGlyph, visual: true);
          final back = find.descendant(
            of: settings,
            matching: find.byType(BackButton),
          );
          inspect('settings-back', back);
          await advancedShot(t, root, name: '${spec.name}-settings');
          final entry = find.byKey(const Key('appearance-custom-entry'));
          if (entry.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              entry,
              140,
              scrollable: find
                  .descendant(of: settings, matching: find.byType(Scrollable))
                  .first,
              maxScrolls: 20,
            );
          }
          await t.ensureVisible(entry);
          await qaSettle(t);
          expect(entry.hitTestable(), findsOneWidget);
          await t.tap(entry.hitTestable());
          await qaSettle(t);
          final appearancePage = find.byType(AppearanceSettingsPage);
          expect(appearancePage, findsOneWidget);
          inspect(
            'appearance-back',
            find.descendant(
              of: appearancePage,
              matching: find.byType(BackButton),
            ),
          );
          await advancedShot(t, root, name: '${spec.name}-appearance');
          await t.tap(
            find
                .descendant(
                  of: appearancePage,
                  matching: find.byType(BackButton),
                )
                .hitTestable(),
          );
          await qaSettle(t);
          expect(t.element(settings), same(settingsElement));
          // The named account profile is not inside the retained shell. Verify
          // its own true route from the real settings account command too.
          final account = find.descendant(
            of: settings,
            matching: find.text('你的账号'),
          );
          await t.ensureVisible(account);
          await qaSettle(t);
          expect(account.hitTestable(), findsOneWidget);
          await t.tap(account.hitTestable());
          await qaSettle(t);
          final namedProfile = find.byType(XProfilePage).hitTestable();
          expect(namedProfile, findsOneWidget);
          final profileBack = find.descendant(
            of: namedProfile,
            matching: qaSemanticButton('返回'),
          );
          inspect('named-profile-back', profileBack);
          inspect(
            'named-profile-avatar',
            find.descendant(
              of: namedProfile,
              matching: find.byKey(const Key('profile-live-avatar')),
            ),
            visual: true,
          );
          inspect(
            'named-profile-actions',
            find.descendant(
              of: namedProfile,
              matching: find.byKey(const Key('profile-live-actions')),
            ),
            visual: true,
          );
          await advancedShot(t, root, name: '${spec.name}-named-profile');
          await t.tap(profileBack.hitTestable());
          await qaSettle(t);
          expect(t.element(settings), same(settingsElement));
          // A real Settings secondary page must also honor side safe insets.
          final aboutCommand = find.descendant(
            of: settings,
            matching: find.text('关于人大附中论坛'),
          );
          final settingsScroll = find
              .descendant(of: settings, matching: find.byType(Scrollable))
              .first;
          if (aboutCommand.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              aboutCommand,
              160,
              scrollable: settingsScroll,
              maxScrolls: 20,
            );
          }
          await t.ensureVisible(aboutCommand);
          await qaSettle(t);
          expect(aboutCommand.hitTestable(), findsOneWidget);
          await t.tap(aboutCommand.hitTestable());
          await qaSettle(t);
          final aboutPage = find.byType(AboutForumPage);
          expect(aboutPage, findsOneWidget);
          final versionLabel = find.descendant(
            of: aboutPage,
            matching: find.text('版本'),
          );
          if (versionLabel.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              versionLabel,
              120,
              scrollable: find
                  .descendant(of: aboutPage, matching: find.byType(Scrollable))
                  .first,
              maxScrolls: 10,
            );
          }
          await t.ensureVisible(versionLabel);
          await qaSettle(t);
          inspect('about-version-label', versionLabel, visual: true);
          // At the real end of this settings subpage, the license action must
          // not be pushed under the bottom system gesture inset either.
          final aboutScroll = find
              .descendant(of: aboutPage, matching: find.byType(Scrollable))
              .first;
          final licenseLabel = find.descendant(
            of: aboutPage,
            matching: find.text('Flutter 及其他开源组件许可'),
          );
          if (licenseLabel.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              licenseLabel,
              120,
              scrollable: aboutScroll,
              maxScrolls: 12,
            );
          }
          await t.ensureVisible(licenseLabel);
          for (
            var i = 0;
            i < 10 &&
                t.state<ScrollableState>(aboutScroll).position.extentAfter > .5;
            i++
          ) {
            await t.drag(aboutScroll, const Offset(0, -180));
            await qaSettle(t);
          }
          final licenseTile = find
              .ancestor(of: licenseLabel, matching: find.byType(ListTile))
              .first;
          inspect('about-last-license-action', licenseTile);
          final aboutBack = find.descendant(
            of: aboutPage,
            matching: find.byType(BackButton),
          );
          inspect('about-back', aboutBack);
          await advancedShot(t, root, name: '${spec.name}-about');
          await t.tap(aboutBack.hitTestable());
          await qaSettle(t);
          expect(t.element(settings), same(settingsElement));
          await t.tap(back.hitTestable());
          await qaSettle(t);
          expect(settings, findsNothing);
          // Real tab routes and actual retained root UI.
          await t.tap(dock('我的'));
          await qaSettle(t);
          expect(find.byType(XProfilePage).hitTestable(), findsOneWidget);
          inspect(
            'profile-avatar',
            find.byKey(const Key('profile-live-avatar')),
            visual: true,
          );
          inspect(
            'profile-actions',
            find.byKey(const Key('profile-live-actions')),
            visual: true,
          );
          await advancedShot(t, root, name: '${spec.name}-profile');
          inspect('profile-dock-home', dock('首页'), centerOnly: true);
          await t.tap(dock('搜索'));
          await qaSettle(t);
          expect(find.byType(XSearchPage), findsOneWidget);
          inspect('search-dock-profile', dock('我的'), centerOnly: true);
          await advancedShot(t, root, name: '${spec.name}-search');
          if (spec.scale == 2.0) {
            // Genuine native editor path under simulated iOS keyboard insets.
            // This measures layout and input state, not a physical iOS IME.
            final field = find.byKey(const Key('search-live-field')).first;
            await t.tap(field.hitTestable());
            await qaSettle(t);
            final editor = find
                .descendant(
                  of: find.byKey(const Key('search-editor')),
                  matching: find.byType(EditableText),
                )
                .hitTestable();
            expect(editor, findsOneWidget);
            final editable = t.state<EditableTextState>(editor);
            await t.enterText(editor, '校园交流');
            t.view.viewInsets = const FakeViewPadding(bottom: 780);
            await t.pump();
            await qaSettle(t);
            expect(t.state<EditableTextState>(editor), same(editable));
            expect(t.widget<EditableText>(editor).controller.text, '校园交流');
            final inputBox = t.getRect(editor);
            expect(inputBox.top, greaterThanOrEqualTo(safe.top - .5));
            expect(inputBox.bottom, lessThan(spec.size.height - 260));
            await advancedShot(t, root, name: '${spec.name}-search-keyboard');
            t.view.viewInsets = const FakeViewPadding();
            await t.pump();
            final leading = find
                .descendant(
                  of: find.byType(XSearchPage),
                  matching: qaSemanticButton('返回'),
                )
                .first;
            expect(leading.hitTestable(), findsOneWidget);
            await t.tap(leading.hitTestable());
            await qaSettle(t);
            expect(find.byType(XSearchPage), findsOneWidget);
            expect(find.byKey(const Key('search-editor')), findsNothing);
          }
          await t.tap(dock('首页'));
          await qaSettle(t);
          expect(find.byType(XHomeHeader), findsOneWidget);
          expect(t.takeException(), isNull);
          final report = {
            'platform': 'iOS simulated Flutter host',
            'viewport': spec.size.toString(),
            'safe': safe.toString(),
            'scale': spec.scale,
            'controls': controls,
            'violations': violations,
          };
          await persistReport(t, '${spec.name}-safe', report);
          debugPrint('IOS_SAFE_REAL ' + jsonEncode(report));
          if (candidate) {
            expect(violations, isEmpty);
          } else if (spec.insets.left > 0) {
            expect(
              violations,
              isNotEmpty,
              reason: 'Original real landscape notch exclusion diagnosis',
            );
          }
        } finally {
          semantics.dispose();
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          appearance.dispose();
          store.dispose();
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/onboarding/campus_sign_in.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/theme_reveal.dart';
import '../tool/quality/advanced_test_support.dart';

const _channel = MethodChannel('campus.local');

ThemeRevealHostState reveal(WidgetTester t) =>
    t.state<ThemeRevealHostState>(find.byType(ThemeRevealHost));

Future<AdvancedShot> record(WidgetTester t, GlobalKey boundary, String name) =>
    advancedShot(t, boundary, name: 'theme-$name');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The selected paper Settings design uses literal white/black default
  // gutters. Keep exactly the same real pixel locations and mask timing.
  const settingsDay = Colors.white;
  const settingsNight = Colors.black;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  testWidgets(
    'actual Settings ambient OS reversal keeps the same mask and explicit options remain reversible',
    (t) async {
      t.view.physicalSize = const Size(396, 880);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null)
        await advancedCjk(t);
      var writes = 0;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'read') return '{}';
        if (call.method == 'readAppearance')
          return {'dark': false, 'welcomeDone': true, 'mode': 'system'};
        if (call.method == 'writeAppearance') writes++;
        return null;
      });
      final store = ForumStore(channel: _channel);
      await store.load();
      final controller = AppearanceController(channel: _channel);
      await controller.load();
      final boundary = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ForumApp(store: store, appearance: controller),
        ),
      );
      await t.pumpAndSettle();
      final nav = Navigator.of(t.element(find.byType(HomeShell)));
      nav.pushNamed(AppRoutes.settings);
      await t.pumpAndSettle();
      final page = find.byType(SettingsPrivacyPage);
      final routeElement = t.element(page);
      final before = await record(t, boundary, 'system-before');
      expect(before.at(const Offset(2, 2)), settingsDay);
      t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await t.pump();
      await t.pump();
      final host = reveal(t);
      expect(Theme.of(routeElement).brightness, Brightness.dark);
      if (const bool.fromEnvironment('RDFZ_THEME_BEFORE')) {
        expect(host.hasReveal, isFalse);
        final immediate = await record(t, boundary, 'system-immediate-dark');
        expect(immediate.at(const Offset(2, 2)), settingsNight);
        t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
        await t.pumpAndSettle();
        await record(t, boundary, 'system-immediate-light');
      } else {
        expect(host.hasReveal, isTrue);
        final origin = host.revealOrigin;
        for (var i = 0; i < 5; i++) {
          await t.pump(const Duration(milliseconds: 33));
          if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null)
            await record(t, boundary, 'system-forward-$i');
        }
        final mid = host.revealProgress;
        expect(mid, inExclusiveRange(.12, .85));
        final partial = await record(t, boundary, 'system-mid');
        expect(partial.at(const Offset(2, 2)), settingsDay);
        // Center-left gutter is free of list content; it shows the new paper.
        expect(partial.at(Offset(2, origin.dy)), settingsNight);
        t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
        await t.pump();
        await t.pump();
        expect(host.hasReveal, isTrue);
        expect(host.revealOrigin, origin);
        expect(host.revealProgress, closeTo(mid, .08));
        expect(Theme.of(routeElement).brightness, Brightness.light);
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 33));
          if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null)
            await record(t, boundary, 'system-reverse-$i');
        }
        await t.pumpAndSettle();
        expect(host.hasReveal, isFalse);
        expect(
          (await record(t, boundary, 'system-settled')).at(const Offset(2, 2)),
          settingsDay,
        );
        expect(
          writes,
          0,
          reason: 'system brightness never persists a new explicit mode',
        );
        expect(Navigator.of(routeElement), same(nav));
        expect(controller.mode, CampusAppearanceMode.system);

        await t.tap(
          find.byKey(const Key('appearance-custom-entry')).hitTestable(),
        );
        await t.pumpAndSettle();
        final actualAppearance = t.element(find.byType(AppearanceSettingsPage));
        final dark = find.byKey(const Key('appearance-mode-dark'));
        final light = find.byKey(const Key('appearance-mode-light'));
        await t.tap(dark.hitTestable());
        await t.pump();
        await t.pump();
        expect(host.hasReveal, isTrue);
        final manualOrigin = host.revealOrigin;
        for (var i = 0; i < 5; i++) {
          await t.pump(const Duration(milliseconds: 33));
          if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null)
            await record(t, boundary, 'manual-forward-$i');
        }
        final manualMid = host.revealProgress;
        await t.tap(light.hitTestable());
        await t.pump();
        await t.pump();
        expect(host.hasReveal, isTrue);
        expect(host.revealOrigin, manualOrigin);
        expect(host.revealProgress, closeTo(manualMid, .09));
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 33));
          if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null)
            await record(t, boundary, 'manual-reverse-$i');
        }
        await t.pumpAndSettle();
        expect(host.hasReveal, isFalse);
        expect(Theme.of(actualAppearance).brightness, Brightness.light);
        expect(controller.mode, CampusAppearanceMode.light);
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      controller.dispose();
      store.dispose();
    },
  );

  testWidgets(
    'credential preedit and native focus remain live on system switch without any outgoing capture',
    (t) async {
      t.view.physicalSize = const Size(320, 800);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      messenger.setMockMethodCallHandler(
        _channel,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      final store = ForumStore(channel: _channel);
      await store.load();
      final a = AppearanceController.memory(initialDark: false)
        ..setMode(CampusAppearanceMode.system)
        ..leaveLocalExperience();
      await t.pumpWidget(ForumApp(store: store, appearance: a));
      await t.pumpAndSettle();
      final page = find.byType(CampusSignInPage);
      final name = find.byKey(const Key('campus-sign-in-name'));
      await t.ensureVisible(name);
      await t.pumpAndSettle();
      final native = find.descendant(
        of: name,
        matching: find.byType(TextField),
      );
      await t.tap(native.hitTestable());
      await t.pump();
      t.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'ni',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 0, end: 2),
        ),
      );
      t.view.viewInsets = const FakeViewPadding(bottom: 220);
      await t.pumpAndSettle();
      final editable = find.descendant(
        of: name,
        matching: find.byType(EditableText),
      );
      final element = t.element(editable),
          field = t.widget<EditableText>(editable);
      final oldValue = field.controller.value, focus = field.focusNode;
      expect(focus.hasFocus, isTrue);
      t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await t.pump();
      await t.pumpAndSettle();
      expect(Theme.of(t.element(page)).brightness, Brightness.dark);
      expect(reveal(t).hasReveal, isFalse);
      expect(t.element(editable), same(element));
      expect(
        t.widget<EditableText>(editable).controller,
        same(field.controller),
      );
      expect(field.controller.value, oldValue);
      expect(focus.hasFocus, isTrue);
      expect(
        find.byKey(const ValueKey('forum-theme-reveal-overlay')),
        findsNothing,
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      a.dispose();
      store.dispose();
    },
  );
}

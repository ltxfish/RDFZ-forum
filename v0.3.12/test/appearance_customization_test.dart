import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x >= y ? x : y) + .05) / ((x >= y ? y : x) + .05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('campus.local');
  final ms = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test(
    'curated day/night accents retain foreground and solid CTA contrast',
    () {
      for (final accent in CampusAccent.values) {
        for (final brightness in Brightness.values) {
          final p = CampusPalette.forBrightness(brightness, accent: accent);
          expect(
            contrast(p.selectionAccent, p.background),
            greaterThanOrEqualTo(4.5),
          );
          expect(
            contrast(p.selectionAccent, p.raisedSurface),
            greaterThanOrEqualTo(4.5),
          );
          expect(contrast(p.accentFill, p.onAccent), greaterThanOrEqualTo(4.5));
          expect(
            contrast(p.primaryText, p.background),
            greaterThanOrEqualTo(7),
          );
          final standard = CampusPalette.forBrightness(brightness);
          expect(p.verified, standard.verified);
          expect(p.like, standard.like);
          expect(p.link, standard.link);
          expect(p.blue, standard.blue);
          expect(p.repost, standard.repost);
          expect(p.danger, standard.danger);
          expect(p.background, standard.background);
          expect(p.divider, standard.divider);
        }
      }
    },
  );

  test(
    'legacy migration, latest custom write, real failed save/retry and default reset',
    () async {
      Map<Object?, Object?>? durable = {'dark': false, 'welcomeDone': true};
      final barrier = Completer<void>();
      final writes = <Map<Object?, Object?>>[];
      var failing = false;
      ms.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'readAppearance') return durable;
        expect(call.method, 'writeAppearance');
        final value = Map<Object?, Object?>.from(call.arguments as Map);
        writes.add(value);
        if (writes.length == 1) await barrier.future;
        if (failing) throw PlatformException(code: 'test-save-error');
        durable = value;
        return null;
      });
      addTearDown(() => ms.setMockMethodCallHandler(channel, null));
      final a = AppearanceController(channel: channel);
      addTearDown(a.dispose);
      await a.load();
      expect(a.mode, CampusAppearanceMode.light);
      expect(a.accent, CampusAccent.blue);
      expect(a.readingSize, CampusReadingSize.standard);
      expect(a.welcomePending, isFalse);
      a.setMode(CampusAppearanceMode.system);
      a.setAccent(CampusAccent.teal);
      a.setReadingSize(CampusReadingSize.large);
      await Future<void>.delayed(Duration.zero);
      expect(writes, hasLength(1));
      barrier.complete();
      await a.settled;
      expect(durable?['mode'], 'system');
      expect(durable?['accent'], 'teal');
      expect(durable?['readingSize'], 'large');
      failing = true;
      a.setAccent(CampusAccent.indigo);
      await a.settled;
      expect(a.saveError, isNotNull);
      expect(a.accent, CampusAccent.indigo);
      expect(durable?['accent'], 'teal');
      failing = false;
      a.retrySave();
      await a.settled;
      final b = AppearanceController(channel: channel);
      addTearDown(b.dispose);
      await b.load();
      expect(b.mode, CampusAppearanceMode.system);
      expect(b.accent, CampusAccent.indigo);
      expect(b.readingSize, CampusReadingSize.large);
      expect(b.welcomePending, isFalse);
      b.resetAppearance();
      await b.settled;
      expect(durable, {'dark': true, 'welcomeDone': true});
      final c = AppearanceController(channel: channel);
      addTearDown(c.dispose);
      await c.load();
      expect(c.mode, CampusAppearanceMode.dark);
      expect(c.accent, CampusAccent.blue);
      expect(c.readingSize, CampusReadingSize.standard);
      expect(c.welcomePending, isFalse);
      durable = {
        'dark': false,
        'welcomeDone': true,
        'mode': 'unknown',
        'accent': '#000000',
        'readingSize': 'tiny',
      };
      await c.load();
      expect(c.mode, CampusAppearanceMode.light);
      expect(c.accent, CampusAccent.blue);
      expect(c.readingSize, CampusReadingSize.standard);
    },
  );

  testWidgets(
    'actual app system theme, accent and larger text preserve route and accessibility',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 800);
      addTearDown(t.view.reset);
      t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      ms.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => ms.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel);
      await store.load();
      final me = store.me;
      final a = AppearanceController.memory(initialDark: true);
      await t.pumpWidget(ForumApp(store: store, appearance: a));
      await t.pumpAndSettle();
      final home = t.element(find.byType(HomeShell));
      final nav = Navigator.of(home);
      nav.pushNamed(AppRoutes.settings);
      await t.pumpAndSettle();
      final finder = find.byType(SettingsPrivacyPage);
      final old = t.element(finder);
      a.setMode(CampusAppearanceMode.system);
      a.setAccent(CampusAccent.teal);
      a.setReadingSize(CampusReadingSize.extraLarge);
      await t.pumpAndSettle();
      expect(identical(old, t.element(finder)), isTrue);
      expect(Theme.of(old).brightness, Brightness.light);
      expect(CampusPalette.of(old).selectionAccent, CampusAccent.teal.day);
      expect(MediaQuery.textScalerOf(old).scale(16), closeTo(16 * 1.24, .01));
      expect(identical(Navigator.of(old), nav), isTrue);
      t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await t.pumpAndSettle();
      expect(Theme.of(old).brightness, Brightness.dark);
      expect(a.isDark, isTrue);
      expect(CampusPalette.of(old).selectionAccent, CampusAccent.teal.night);
      expect(
        CampusPalette.of(old).systemOverlay.systemNavigationBarColor,
        Colors.transparent,
      );
      expect(
        CampusPalette.of(old).systemOverlay.systemNavigationBarIconBrightness,
        Brightness.light,
      );
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      expect(MediaQuery.textScalerOf(old).scale(16), 32);
      a.setReadingSize(CampusReadingSize.standard);
      a.setAccent(CampusAccent.indigo);
      await t.pumpAndSettle();
      expect(MediaQuery.textScalerOf(old).scale(16), 32);
      expect(CampusPalette.of(old).selectionAccent, CampusAccent.indigo.night);
      a.setMode(CampusAppearanceMode.light);
      await t.pumpAndSettle();
      expect(Theme.of(old).brightness, Brightness.light);
      expect(CampusPalette.of(old).selectionAccent, CampusAccent.indigo.day);
      nav.pop();
      await t.pumpAndSettle();
      expect(find.byType(HomeShell), findsOneWidget);
      expect(identical(t.element(find.byType(HomeShell)), home), isTrue);
      expect(identical(store.me, me), isTrue);
      a.resetAppearance();
      await t.pumpAndSettle();
      expect(CampusPalette.of(home).accent, CampusAccent.blue);
      expect(Theme.of(home).brightness, Brightness.dark);
      expect(MediaQuery.textScalerOf(home).scale(16), 32);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      a.dispose();
      store.dispose();
    },
  );
}

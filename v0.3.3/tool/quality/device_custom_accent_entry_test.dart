import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/theme_reveal.dart';
import 'advanced_test_support.dart';

Finder keyed(String key) => find.byKey(Key('appearance-$key'));
Finder hex() =>
    find.descendant(of: keyed('color-hex'), matching: find.byType(TextField));
Future<void> reach(WidgetTester t, Finder f, {double delta = 180}) async {
  if (f.evaluate().isEmpty) {
    final list = find.byType(ListView).hitTestable().last;
    final scroll = find
        .descendant(of: list, matching: find.byType(Scrollable))
        .first;
    await t.scrollUntilVisible(f, delta, scrollable: scroll, maxScrolls: 25);
  }
  await t.ensureVisible(f);
  await qaSettle(t);
}

Future<void> tap(
  WidgetTester t,
  Finder f, {
  double delta = 180,
  bool minTouch = false,
}) async {
  await reach(t, f, delta: delta);
  expect(f.hitTestable(), findsOneWidget);
  if (minTouch) {
    final size = t.getSize(f);
    expect(size.width, greaterThanOrEqualTo(48 - 1e-6));
    expect(size.height, greaterThanOrEqualTo(48 - 1e-6));
  }
  await t.tap(f);
  await qaSettle(t);
}

Future<void> writeDone(WidgetTester t, AppearanceController appearance) async {
  var done = false;
  appearance.settled.then((_) => done = true);
  for (var i = 0; i < 20 && !done; i++)
    await t.pump(const Duration(milliseconds: 16));
  expect(done, isTrue);
  await qaSettle(t);
}

Future<void> png(WidgetTester t, GlobalKey boundary, String name) async {
  final dir = Platform.environment['DEVICE_ACCENT_CAPTURE'];
  if (dir == null) return;
  Directory(dir).createSync(recursive: true);
  final rb =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final im = await rb.toImage(pixelRatio: 2);
    try {
      final bytes = (await im.toByteData(format: ui.ImageByteFormat.png))!;
      File('$dir/$name.png').writeAsBytesSync(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } finally {
      im.dispose();
    }
  });
}

class _Disk {
  Map<Object?, Object?> appearance = {'dark': true, 'welcomeDone': true};
  int dataWrites = 0, appearanceWrites = 0;
  bool fail = false;
  Future<Object?> call(MethodCall m) async {
    if (m.method == 'read') return '{}';
    if (m.method == 'save') {
      dataWrites++;
      return null;
    }
    if (m.method == 'readAppearance') return appearance;
    if (m.method == 'writeAppearance') {
      appearanceWrites++;
      if (fail) throw PlatformException(code: 'test-appearance-fail');
      appearance = Map<Object?, Object?>.from(m.arguments as Map);
    }
    return null;
  }
}

void main() {
  test('curated and arbitrary accent colors preserve semantic contrast', () {
    for (final brightness in Brightness.values) {
      final fixed = CampusPalette.forBrightness(brightness);
      final choices = [
        for (final accent in CampusAccent.values)
          CampusPalette.forBrightness(brightness, accent: accent),
        for (final color in [
          Colors.black,
          Colors.white,
          const Color(0xFFFFFF00),
          const Color(0xFFFF00FF),
          const Color(0xFFAA565C),
          const Color(0xFF88643A),
        ])
          CampusPalette.forBrightness(brightness, customAccent: color),
      ];
      for (final p in choices) {
        expect(
          contrastOf(p.selectionAccent, p.background),
          greaterThanOrEqualTo(4.5),
        );
        expect(contrastOf(p.accentFill, p.onAccent), greaterThanOrEqualTo(4.5));
        expect(p.like, fixed.like);
        expect(p.link, fixed.link);
        expect(p.verified, fixed.verified);
        expect(p.danger, fixed.danger);
        expect(p.primaryText, fixed.primaryText);
      }
    }
  });

  for (final narrow in [false, true]) {
    testWidgets(
      'one Appearance entry, true HSV/HEX and durable custom choice (${narrow ? '320/200' : '396'})',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        final disk = _Disk();
        const channel = MethodChannel('campus.local');
        final ms =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        ms.setMockMethodCallHandler(channel, disk.call);
        addTearDown(() => ms.setMockMethodCallHandler(channel, null));
        final store = ForumStore(),
            appearance = AppearanceController(channel: channel);
        await store.load();
        await appearance.load();
        final original = store.me;
        final originalDataWrites = disk.dataWrites;
        final boundary = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: ForumApp(store: store, appearance: appearance),
          ),
        );
        await qaSettle(t);
        await tap(t, qaSemanticButton('我的').last);
        await tap(t, qaSemanticButton('更多').first);
        expect(find.byType(SettingsPrivacyPage), findsOneWidget);
        expect(find.text('外观').hitTestable(), findsOneWidget);
        expect(find.text('自定义外观'), findsNothing);
        await tap(t, keyed('custom-entry'), minTouch: true);
        final page = find.byType(AppearanceSettingsPage);
        final element = t.element(page);
        final tag = narrow ? 'narrow' : 'ordinary';
        CampusPalette actual() => CampusPalette.of(t.element(page));
        expect(actual().isDark, isTrue);
        await png(t, boundary, '$tag-01-single-appearance');
        final light = keyed('mode-light');
        await reach(t, light);
        await t.tap(light);
        await t.pump();
        await t.pump(const Duration(milliseconds: 20));
        if (!narrow) {
          final reveal = t.state<ThemeRevealHostState>(
            find.byType(ThemeRevealHost),
          );
          expect(
            reveal.hasReveal,
            isTrue,
            reason: 'explicit day mode keeps anchored feedback',
          );
        }
        await qaSettle(t);
        expect(appearance.mode, CampusAppearanceMode.light);
        expect(actual().isDark, isFalse);
        await writeDone(t, appearance);
        final priorWrites = disk.appearanceWrites;

        await tap(t, keyed('accent-custom'), minTouch: true);
        final picker = keyed('color-preview');
        expect(picker, findsOneWidget);
        // Actual plane gesture changes its draft RGB; the persisted theme is
        // unchanged until application. The slider and text field are real.
        await reach(t, keyed('color-plane'));
        // Initial RGB was the original campus-blue preset (no custom value).
        final before =
            '#${(CampusAccent.blue.day.toARGB32() & 0xFFFFFF).toRadixString(16).toUpperCase().padLeft(6, '0')}';
        final rect = t.getRect(keyed('color-plane'));
        await t.tapAt(
          rect.topLeft + Offset(rect.width * .82, rect.height * .32),
        );
        await qaSettle(t);
        expect(appearance.customAccent, isNull);
        expect(disk.appearanceWrites, priorWrites);
        await png(t, boundary, '$tag-02-color-picker-draft');

        await reach(t, hex());
        final fromPlane = t.widget<TextField>(hex()).controller!.text;
        expect(fromPlane, isNot(before));
        // The actual hue slider is also independently usable by pointer/AT.
        final hue = keyed('color-hue');
        await reach(t, hue, delta: -180);
        final hueRect = t.getRect(hue);
        expect(hueRect.height, greaterThanOrEqualTo(48 - 1e-6));
        await t.tapAt(
          hueRect.topLeft + Offset(hueRect.width * .22, hueRect.height / 2),
        );
        await qaSettle(t);
        await reach(t, hex());
        expect(t.widget<TextField>(hex()).controller!.text, isNot(fromPlane));
        expect(disk.appearanceWrites, priorWrites);
        await t.enterText(hex(), '#123');
        await qaSettle(t);
        expect(t.widget<TextButton>(keyed('color-apply')).onPressed, isNull);
        await t.enterText(hex(), '#FFFF00');
        await qaSettle(t);
        expect(t.widget<TextButton>(keyed('color-apply')).onPressed, isNotNull);
        await reach(t, picker, delta: -180);
        final draft = CampusPalette.forBrightness(
          Brightness.light,
          customAccent: const Color(0xFFFFFF00),
        );
        final inPreview = find.descendant(
          of: picker,
          matching: find.text('全校'),
        );
        expect(t.widget<Text>(inPreview).style!.color, draft.selectionAccent);
        final heart = find.descendant(
          of: picker,
          matching: find.byWidgetPredicate(
            (w) => w is Icon && w.icon == Icons.favorite,
          ),
        );
        expect(t.widget<Icon>(heart).color, draft.like);
        expect(appearance.customAccent, isNull);
        // Cancel genuinely discards all drag/hex changes, not just a UI label.
        await t.tap(find.byType(BackButton).hitTestable().first);
        await qaSettle(t);
        expect(page, findsOneWidget);
        expect(appearance.customAccent, isNull);
        expect(disk.appearanceWrites, priorWrites);
        await tap(t, keyed('accent-custom'), minTouch: true);
        await reach(t, hex());
        await t.enterText(hex(), '#FFFF00');
        if (narrow) {
          // Actual 220dp IME layout must still expose input and Apply.
          t.view.viewInsets = const FakeViewPadding(bottom: 440);
          await qaSettle(t);
          await reach(t, hex());
          expect(hex().hitTestable(), findsOneWidget);
          expect(keyed('color-apply').hitTestable(), findsOneWidget);
          await png(t, boundary, '$tag-03-editor-ime');
        }
        await tap(t, keyed('color-apply'), minTouch: true);
        t.view.viewInsets = const FakeViewPadding();
        await writeDone(t, appearance);
        expect(appearance.customAccent, const Color(0xFFFFFF00));
        expect(disk.appearance['customAccent'], 0xFFFFFF00);
        expect(actual().customAccent, const Color(0xFFFFFF00));
        expect(
          actual().like,
          CampusPalette.forBrightness(Brightness.light).like,
        );
        expect(
          actual().link,
          CampusPalette.forBrightness(Brightness.light).link,
        );
        expect(
          contrastOf(actual().selectionAccent, actual().background),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrastOf(actual().accentFill, actual().onAccent),
          greaterThanOrEqualTo(4.5),
        );
        expect(t.element(page), same(element));
        await reach(t, keyed('preview'), delta: -180);
        await png(t, boundary, '$tag-04-actual-yellow');

        // Real failure/retry with a different arbitrary RGB, not a preset.
        await tap(t, keyed('accent-custom'), minTouch: true);
        await reach(t, hex());
        await t.enterText(hex(), '#9F3728');
        disk.fail = true;
        await tap(t, keyed('color-apply'), minTouch: true);
        await writeDone(t, appearance);
        expect(appearance.customAccent, const Color(0xFF9F3728));
        expect(appearance.saveError, isNotNull);
        expect(disk.appearance['customAccent'], 0xFFFFFF00);
        await reach(t, keyed('retry'));
        await png(t, boundary, '$tag-05-save-error');
        disk.fail = false;
        await tap(t, keyed('retry'), minTouch: true);
        await writeDone(t, appearance);
        expect(appearance.saveError, isNull);
        expect(disk.appearance['customAccent'], 0xFF9F3728);
        await tap(t, keyed('reset'), minTouch: true);
        await writeDone(t, appearance);
        expect(appearance.customAccent, isNull);
        expect(appearance.accent, CampusAccent.blue);
        expect(appearance.mode, CampusAppearanceMode.dark);
        expect(appearance.localExperienceActive, isTrue);
        expect(appearance.welcomePending, isFalse);
        expect(disk.appearance.containsKey('customAccent'), isFalse);
        expect(store.me, same(original));
        expect(disk.dataWrites, originalDataWrites);
        expect(t.element(page), same(element));
        await reach(t, keyed('preview'), delta: -180);
        await png(t, boundary, '$tag-06-reset');
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        store.dispose();
        appearance.dispose();
      },
    );
  }
}

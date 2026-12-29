// Real ForumApp entry. Optional capture inputs exercise the same corrections
// on an untouched prior application; no native FPS or OS claims are made.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'advanced_test_support.dart';

Future<void> reach(WidgetTester t, Finder target, {double delta = 180}) async {
  if (target.evaluate().isEmpty) {
    final list = find.byType(ListView).hitTestable().last;
    final scroll = find
        .descendant(of: list, matching: find.byType(Scrollable))
        .first;
    await t.scrollUntilVisible(
      target,
      delta,
      scrollable: scroll,
      maxScrolls: 30,
    );
  }
  await t.ensureVisible(target);
  await qaSettle(t);
}

void main() {
  final before = Platform.environment['RDFZ_SETTINGS_BEFORE'] == '1';
  for (final narrow in [false, true]) {
    for (final dark in [false, true]) {
      final tag = '${narrow ? "320-200" : "396"}-${dark ? "dark" : "light"}';
      testWidgets('Real settings value and quiet HEX entry $tag', (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        // testWidgets owns the active semantics handle for this entire route.
        const channel = MethodChannel('campus.local');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          channel,
          (m) async => m.method == 'read' ? '{}' : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final store = ForumStore();
        await store.load();
        final appearance = AppearanceController.memory(
          initialDark: dark,
          welcomePending: false,
        );
        final saved = MediaPlaybackPreferences.dataSaver.value;
        final loaded = MediaPlaybackPreferences.loaded.value;
        addTearDown(() {
          MediaPlaybackPreferences.dataSaver.value = saved;
          MediaPlaybackPreferences.loaded.value = loaded;
        });
        await MediaPlaybackPreferences.setDataSaver(false);
        final boundary = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: ForumApp(store: store, appearance: appearance),
          ),
        );
        await qaSettle(t);
        await t.tap(qaSemanticButton('我的').last);
        await qaSettle(t);
        await t.tap(qaSemanticButton('更多').first);
        await qaSettle(t);
        expect(find.byType(SettingsPrivacyPage), findsOneWidget);
        expect(
          find.byKey(const Key('frame-sampling-entry'), skipOffstage: false),
          findsNothing,
        );
        final saver = find.byKey(const Key('settings-data-saver'));
        await reach(t, saver);
        Finder textIn(Finder area, String label) =>
            find.descendant(of: area, matching: find.text(label));
        String state(bool on) => on || before ? '仅手动播放' : '可自动播放';
        void checkSaver(bool on) {
          final label = state(on);
          expect(textIn(saver, label), findsOneWidget);
          expect(t.widget<SwitchListTile>(saver).value, on);
          expect(t.getSemantics(saver).label, contains('视频和 GIF $label'));
          expect(t.getSize(saver).height, greaterThanOrEqualTo(48));
        }

        checkSaver(false);
        final offRect = t.getRect(saver);
        await advancedShot(t, boundary, name: '$tag-off');
        await t.tap(saver.hitTestable());
        await t.pump();
        checkSaver(true);
        expectSameRect(offRect, t.getRect(saver));
        await qaSettle(t);
        await advancedShot(t, boundary, name: '$tag-on');
        await t.tap(saver.hitTestable());
        await t.pump();
        checkSaver(false);
        MediaPlaybackPreferences.loaded.value = false;
        await t.pump();
        expect(t.widget<SwitchListTile>(saver).onChanged, isNull);
        if (!before) expect(textIn(saver, '读取中'), findsOneWidget);
        MediaPlaybackPreferences.loaded.value = true;
        await t.pump();
        final settingsScroll = find
            .descendant(
              of: find.byType(SettingsPrivacyPage),
              matching: find.byType(Scrollable),
            )
            .first;
        t.state<ScrollableState>(settingsScroll).position.jumpTo(0);
        await qaSettle(t);
        final entry = find.byKey(const Key('appearance-custom-entry'));
        await reach(t, entry);
        await t.tap(entry.hitTestable());
        await qaSettle(t);
        expect(find.byType(AppearanceSettingsPage), findsOneWidget);
        final custom = find.byKey(const Key('appearance-accent-custom'));
        await reach(t, custom);
        await t.tap(custom.hitTestable());
        await qaSettle(t);
        final field = find.descendant(
          of: find.byKey(const Key('appearance-color-hex')),
          matching: find.byType(TextField),
        );
        final apply = find.byKey(const Key('appearance-color-apply'));
        await reach(t, field);
        await t.tap(field);
        await qaSettle(t);
        final initialHeight = t.getSize(field).height;
        final initialAccent = appearance.customAccent;
        final metrics = <Map<String, Object?>>[];
        // Prefixes are real IME edits on the production control, using a
        // deterministic input cadence rather than reconstructing an animation.
        const codes = ['#', '#1', '#12', '#123', '#1234', '#12345', '#123456'];
        final capture =
            Platform.environment['RDFZ_SETTINGS_CLIP'] == '1' &&
            tag == '396-light';
        int frame = 0;
        for (final code in codes) {
          t.testTextInput.enterText(code);
          await t.pump();
          for (var k = 0; k < 7; k++) {
            if (capture)
              await advancedShot(
                t,
                boundary,
                name: 'clip-${(frame++).toString().padLeft(3, "0")}',
              );
            await t.pump(const Duration(microseconds: 16667));
          }
          final complete = code.length == 7;
          expect(
            t.widget<TextButton>(apply).onPressed,
            complete ? isNotNull : isNull,
          );
          expect(
            t.widget<TextField>(field).decoration!.errorText,
            !complete && before ? '请输入六位十六进制颜色' : null,
          );
          final height = t.getSize(field).height;
          if (!before) expect(height, closeTo(initialHeight, .01));
          expect(appearance.customAccent, initialAccent);
          if (code == '#123')
            await advancedShot(t, boundary, name: '$tag-half-typed');
          metrics.add({
            'value': code,
            'height': height,
            'initialHeight': initialHeight,
            'error': t.widget<TextField>(field).decoration!.errorText,
          });
        }
        t.testTextInput.enterText('12#34');
        await t.pump();
        expect(t.widget<TextButton>(apply).onPressed, isNull);
        expect(t.widget<TextField>(field).decoration!.errorText, isNotNull);
        t.testTextInput.enterText('1234567');
        await t.pump();
        expect(t.widget<TextButton>(apply).onPressed, isNull);
        expect(t.widget<TextField>(field).decoration!.errorText, isNotNull);
        t.testTextInput.enterText('#12');
        await t.pump();
        await t.testTextInput.receiveAction(TextInputAction.done);
        await qaSettle(t);
        expect(t.widget<TextField>(field).decoration!.errorText, '请输入六位十六进制颜色');
        expect(t.widget<TextButton>(apply).onPressed, isNull);
        await advancedShot(t, boundary, name: '$tag-invalid-done');
        // Keep a real editor focused and inject OS-sized keyboard insets. The
        // list must reveal each native slider's full target, including at 200%.
        await t.enterText(field, '#ab45c0');
        await t.pump();
        final keyboard = narrow ? 184.0 : 236.0;
        t.view.viewInsets = FakeViewPadding(bottom: 2 * keyboard);
        await qaSettle(t);
        final bottom = t.view.physicalSize.height / 2 - keyboard;
        final hitMetrics = <Map<String, Object?>>[];
        for (final id in ['hue', 'saturation', 'value']) {
          final slider = find.byKey(Key('appearance-color-$id'));
          await reach(t, slider, delta: -125);
          final r = t.getRect(slider);
          expect(r.height, closeTo(before ? 28 : 48, .01));
          expect(r.top, greaterThanOrEqualTo(0));
          expect(r.bottom, lessThanOrEqualTo(bottom + .5));
          final a = Offset(r.left + .27 * r.width, r.top + 1);
          final b = Offset(r.left + .79 * r.width, r.bottom - 1);
          await t.tapAt(a);
          await t.pump();
          final low = t.widget<Slider>(slider).value;
          await t.tapAt(b);
          await t.pump();
          final high = t.widget<Slider>(slider).value;
          expect(high, greaterThan(low));
          expect(appearance.customAccent, initialAccent);
          hitMetrics.add({
            'slider': id,
            'rect': r.toString(),
            'height': r.height,
            'visibleBottom': bottom,
            'first': low,
            'second': high,
          });
        }
        final hitsDir = advancedCaptureDirectory(t);
        if (hitsDir != null) {
          File(
            '${hitsDir.path}/$tag-native-targets.json',
          ).writeAsStringSync(jsonEncode(hitMetrics));
        }
        t.view.resetViewInsets();
        await qaSettle(t);
        await reach(t, field);
        await t.enterText(field, '#2f4e81');
        await t.pump();
        expect(t.widget<TextField>(field).decoration!.errorText, isNull);
        expect(t.widget<TextButton>(apply).onPressed, isNotNull);
        expect(appearance.customAccent, initialAccent);
        await t.tap(apply.hitTestable());
        await qaSettle(t);
        expect(appearance.customAccent, const Color(0xff2f4e81));
        expect(find.byType(AppearanceSettingsPage), findsOneWidget);
        final dir = advancedCaptureDirectory(t);
        if (dir != null)
          File(
            '${dir.path}/$tag-geometry.json',
          ).writeAsStringSync(jsonEncode(metrics));
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
        await qaSettle(t);
      });
    }
  }
}

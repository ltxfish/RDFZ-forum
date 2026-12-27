import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'advanced_test_support.dart';

final _newShape = Platform.environment['DEVICE_EXPECT_VISUAL_A'] == '1';

Finder pick(String key) => find.byKey(Key('appearance-$key'));

Future<void> reach(WidgetTester t, Finder f, {double delta = 180}) async {
  if (f.evaluate().isEmpty) {
    final scroll = find
        .descendant(
          of: find.byType(AppearanceSettingsPage),
          matching: find.byType(Scrollable),
        )
        .first;
    await t.scrollUntilVisible(f, delta, scrollable: scroll, maxScrolls: 20);
  }
  await t.ensureVisible(f);
  await qaSettle(t);
  expect(f.hitTestable(), findsOneWidget);
}

Future<void> tap(WidgetTester t, Finder f, {double delta = 180}) async {
  await reach(t, f, delta: delta);
  await t.tap(f);
  await qaSettle(t);
}

int changed(AdvancedShot a, AdvancedShot b, int x, int y) {
  final i = (y * a.width + x) * 4;
  return [0, 1, 2].any((j) => (a.rgba[i + j] - b.rgba[i + j]).abs() > 8)
      ? 1
      : 0;
}

// High-resolution raw visual records of the actual settled App, for the
// independent aesthetic review. Low-resolution shots below remain a separate
// same-coordinate pixel probe; no synthetic screenshot is substituted.
Future<void> visualRaw(WidgetTester t, GlobalKey key, String name) async {
  final path = Platform.environment['RDFZ_ADVANCED_QA_DIR'];
  if (path == null) return;
  final r = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final im = await r.toImage(pixelRatio: 2);
    try {
      final data = (await im.toByteData(format: ui.ImageByteFormat.png))!;
      File('$path/$name-2x.png').writeAsBytesSync(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      im.dispose();
    }
  });
}

// Use the actual widget's complete hot zone and a raw pointer at its outer edge.
// Before release the page must not change. Compare real pixels against the
// intended circle, independently of the custom RenderObject's own assertions.
Future<void> circleHold(
  WidgetTester t,
  GlobalKey root,
  Finder f,
  String name, {
  required double radius,
  bool topAligned = false,
}) async {
  await reach(t, f);
  final rect = t.getRect(f);
  expect(rect.width, greaterThanOrEqualTo(48 - 1e-6));
  expect(rect.height, greaterThanOrEqualTo(48 - 1e-6));
  final centre = topAligned
      ? Offset(rect.center.dx, rect.top + 4 + radius)
      : rect.center;
  final before = await advancedShot(t, root, name: '$name-rest');
  final g = await t.startGesture(Offset(rect.right - 4, centre.dy));
  await t.pump();
  await t.pump(const Duration(milliseconds: 220));
  final held = await advancedShot(t, root, name: '$name-held');
  var inside = 0, outside = 0;
  for (int y = rect.top.ceil(); y < rect.bottom.floor(); y++) {
    if (y < 0 || y >= held.height) continue;
    for (int x = rect.left.ceil(); x < rect.right.floor(); x++) {
      if (x < 0 || x >= held.width) continue;
      final n = changed(before, held, x, y);
      if ((Offset(x + .5, y + .5) - centre).distance <= radius + 1.6) {
        inside += n;
      } else {
        outside += n;
      }
    }
  }
  print(
    'VISUAL_SHAPE $name hit=${rect.size} intendedRadius=$radius inside=$inside outside=$outside',
  );
  expect(
    inside + outside,
    greaterThan(12),
    reason: 'real press must remain visible',
  );
  if (_newShape) {
    expect(
      inside,
      greaterThan(12),
      reason: 'ink is visible on the actual small shape',
    );
    expect(
      outside,
      lessThanOrEqualTo(4),
      reason: 'no rectangular spill into the larger transparent hit zone',
    );
  }
  await g.cancel();
  await qaSettle(t);
  expectSameRect(rect, t.getRect(f), tolerance: .001);
}

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'actual paper shell, localized contact and editable appearance ${narrow ? "320dp/200%" : "396dp"}',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        final sem = t.ensureSemantics();
        try {
          const channel = MethodChannel('campus.local');
          final ms =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          String disk = '{}';
          ms.setMockMethodCallHandler(channel, (c) async {
            if (c.method == 'read') return disk;
            if (c.method == 'save') disk = c.arguments as String;
            return null;
          });
          addTearDown(() => ms.setMockMethodCallHandler(channel, null));
          final store = ForumStore();
          final appearance = AppearanceController.memory(
            initialDark: narrow,
            welcomePending: false,
          );
          await store.load();
          final group = await store.createCommunity('天文观测社');
          expect(group, isNotNull);
          store.addPost('晚自习前的操场，想一起看星星。', groupId: group!.id);
          await store.lastSave;
          final root = GlobalKey();
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          final tag = narrow ? 'narrow-dark' : 'ordinary-light';
          await advancedShot(t, root, name: '$tag-home');
          final compose = find.byKey(const Key('nav-compose')).hitTestable();
          await circleHold(t, root, compose, '$tag-compose', radius: 16);
          expect(
            t.state<HomeShellState>(find.byType(HomeShell)).index,
            HomeShell.home,
          );
          final search = qaSemanticButton('搜索').last;
          await circleHold(t, root, search, '$tag-nav-search', radius: 18);
          expect(
            t.state<HomeShellState>(find.byType(HomeShell)).index,
            HomeShell.home,
          );
          final mark = find.byKey(const Key('home-mark-tap')).hitTestable();
          await circleHold(t, root, mark, '$tag-mark', radius: 18);

          final menu = find.byKey(const Key('all-home-channels')).hitTestable();
          await tap(t, menu);
          final realGroup = find.text('天文观测社');
          if (realGroup.hitTestable().evaluate().isEmpty) {
            await t.ensureVisible(realGroup.last);
            await qaSettle(t);
          }
          await advancedShot(t, root, name: '$tag-menu');
          await tap(t, realGroup.hitTestable());
          expect(find.text('晚自习前的操场，想一起看星星。').hitTestable(), findsOneWidget);
          await advancedShot(t, root, name: '$tag-real-community');
          await visualRaw(t, root, '$tag-real-community');
          await tap(t, find.byTooltip('打开个人菜单').hitTestable().first);
          await advancedShot(t, root, name: '$tag-drawer');
          await visualRaw(t, root, '$tag-drawer');
          await t.tapAt(
            Offset(
              t.view.physicalSize.width / t.view.devicePixelRatio - 5,
              200,
            ),
          );
          await qaSettle(t);
          await tap(t, qaSemanticButton('我的').last);
          await tap(t, qaSemanticButton('更多').first);
          expect(find.byType(SettingsPrivacyPage), findsOneWidget);
          await advancedShot(t, root, name: '$tag-settings');
          await tap(t, pick('custom-entry'));
          expect(find.byType(AppearanceSettingsPage), findsOneWidget);
          await advancedShot(t, root, name: '$tag-appearance');
          await visualRaw(t, root, '$tag-appearance');
          await circleHold(
            t,
            root,
            pick('accent-teal'),
            '$tag-swatch',
            radius: 18,
            topAligned: true,
          );
          expect(appearance.accent, CampusAccent.blue);
          await tap(t, pick('accent-teal'));
          expect(appearance.accent, CampusAccent.teal);
          final mode = narrow ? 'light' : 'dark';
          await tap(t, pick('mode-$mode'), delta: -180);
          expect(appearance.isDark, !narrow);
          final next = await advancedShot(t, root, name: '$tag-exchanged');
          await visualRaw(t, root, '$tag-exchanged');
          if (_newShape) {
            final pure = appearance.isDark
                ? const Color(0xff000000)
                : const Color(0xffffffff);
            expect(next.at(const Offset(2, 2)), pure);
            expect(next.at(Offset(next.width - 3, next.height - 3)), pure);
          }
          await tap(t, pick('accent-custom'));
          await advancedShot(t, root, name: '$tag-color-editor');
          await visualRaw(t, root, '$tag-color-editor');
          final hex = find.descendant(
            of: pick('color-hex'),
            matching: find.byType(TextField),
          );
          if (hex.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              hex,
              150,
              scrollable: find.byType(Scrollable).hitTestable().first,
              maxScrolls: 20,
            );
          }
          await t.ensureVisible(hex);
          await t.enterText(hex, '#9A5360');
          await qaSettle(t);
          final apply = pick('color-apply').hitTestable();
          await t.tap(apply);
          await qaSettle(t);
          expect(appearance.customAccent, const Color(0xff9a5360));
          expect(find.byType(AppearanceSettingsPage), findsOneWidget);
          await tap(t, pick('reset'));
          expect(appearance.customAccent, isNull);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          appearance.dispose();
          store.dispose();
        } finally {
          sem.dispose();
        }
      },
    );
  }
}

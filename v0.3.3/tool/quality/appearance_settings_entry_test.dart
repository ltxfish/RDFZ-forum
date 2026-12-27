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
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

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
}

Future<void> awaitWrite(WidgetTester t, AppearanceController appearance) async {
  bool done = false;
  appearance.settled.then((_) => done = true);
  for (var i = 0; i < 12 && !done; i++) {
    await t.pump(const Duration(milliseconds: 16));
  }
  expect(done, isTrue);
  await qaSettle(t);
}

Future<void> press(
  WidgetTester t,
  Finder f, {
  bool minTouch = false,
  double delta = 180,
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

class _Disk {
  Map<Object?, Object?> appearance = {'dark': true, 'welcomeDone': true};
  bool failAppearance = false;
  int forumWrites = 0;
  Future<Object?> invoke(MethodCall call) async {
    switch (call.method) {
      case 'read':
        return '{}';
      case 'save':
        forumWrites++;
        return null;
      case 'readAppearance':
        return appearance;
      case 'writeAppearance':
        if (failAppearance)
          throw PlatformException(code: 'test-appearance-save');
        appearance = Map<Object?, Object?>.from(call.arguments as Map);
        return null;
      default:
        return null;
    }
  }
}

Future<void> capture(WidgetTester t, GlobalKey boundary, String name) async {
  final dir = Platform.environment['APPEARANCE_CAPTURE_DIR'];
  final canvas = CampusPalette.of(
    t.element(find.byType(AppearanceSettingsPage)),
  ).background;
  if (dir != null) Directory(dir).createSync(recursive: true);
  final rb =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final image = await rb.toImage(pixelRatio: 2);
    try {
      final raw = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      // Check actual raster edges, including top and bottom safe area. A dark
      // palette is deliberate; off-palette black bars are not.
      for (final point in [
        const Offset(2, 2),
        Offset(image.width - 3, 2),
        Offset(2, image.height - 3),
        Offset(image.width - 3, image.height - 3),
      ]) {
        final index = (point.dy.toInt() * image.width + point.dx.toInt()) * 4;
        final actual = Color.fromARGB(
          raw.getUint8(index + 3),
          raw.getUint8(index),
          raw.getUint8(index + 1),
          raw.getUint8(index + 2),
        );
        expect(
          actual.toARGB32(),
          canvas.toARGB32(),
          reason: '$name raster edge $point',
        );
      }
      if (dir != null) {
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        File('$dir/$name.png').writeAsBytesSync(
          png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
        );
      }
    } finally {
      image.dispose();
    }
  });
}

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'actual profile settings appearance route: ${narrow ? '320dp 200%' : '396dp'}',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
        addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
        final semantics = t.ensureSemantics();
        try {
          const channel = MethodChannel('campus.local');
          final disk = _Disk();
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(channel, disk.invoke);
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
          final store = ForumStore(channel: channel);
          final appearance = AppearanceController(channel: channel);
          await t.runAsync(() async {
            await store.load();
            await appearance.load();
          });
          final original = store.me;
          final beforeWrites = disk.forumWrites;
          final boundary = GlobalKey();
          await t.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          expect(find.byType(HomeShell), findsOneWidget);
          await press(t, qaSemanticButton('我的').last);
          await press(t, qaSemanticButton('更多').first);
          expect(find.byType(SettingsPrivacyPage), findsOneWidget);
          await press(t, pick('custom-entry'), minTouch: true);
          final page = find.byType(AppearanceSettingsPage);
          expect(page, findsOneWidget);
          final routeElement = t.element(page);
          final tag = narrow ? 'narrow' : 'standard';
          final preview = pick('preview');
          CampusPalette live() => CampusPalette.of(t.element(page));
          expect(live().isDark, isTrue);
          await capture(t, boundary, '$tag-01-dark');
          await press(t, pick('mode-system'), minTouch: true);
          expect(appearance.mode, CampusAppearanceMode.system);
          expect(live().isDark, isFalse);
          expect(t.element(page), same(routeElement));
          expect(
            t
                .widget<Semantics>(
                  find
                      .descendant(
                        of: pick('mode-system'),
                        matching: find.byType(Semantics),
                      )
                      .first,
                )
                .properties
                .selected,
            isTrue,
          );

          t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
          await qaSettle(t);
          expect(live().isDark, isTrue);
          expect(appearance.mode, CampusAppearanceMode.system);
          await press(t, pick('mode-light'), minTouch: true);
          expect(appearance.mode, CampusAppearanceMode.light);
          expect(live().isDark, isFalse);

          await press(t, pick('accent-teal'), minTouch: true);
          expect(live().accent, CampusAccent.teal);
          expect(
            live().verified,
            CampusPalette.forBrightness(Brightness.light).verified,
          );
          final body = pick('preview-body');
          await reach(t, preview, delta: -180);
          await capture(t, boundary, '$tag-02-teal-light');
          final beforeScale = MediaQuery.textScalerOf(
            t.element(body),
          ).scale(16);
          await press(t, pick('reading-extraLarge'), minTouch: true);
          expect(appearance.readingSize, CampusReadingSize.extraLarge);
          await reach(t, preview, delta: -180);
          final afterScale = MediaQuery.textScalerOf(t.element(body)).scale(16);
          expect(afterScale, greaterThanOrEqualTo(beforeScale));
          if (narrow) {
            expect(afterScale, 32);
          } else {
            expect(afterScale, closeTo(16 * 1.24, 1e-6));
          }
          expect(t.element(page), same(routeElement));
          await reach(t, preview, delta: -180);
          await capture(t, boundary, '$tag-03-reading');
          // Reversible live accent selection; no claims of save success
          // until the actual mock native channel accepts the write.
          disk.failAppearance = true;
          await press(t, pick('accent-indigo'), minTouch: true);
          await awaitWrite(t, appearance);
          expect(appearance.saveError, isNotNull);
          expect(live().accent, CampusAccent.indigo);
          await reach(t, pick('retry'));
          await capture(t, boundary, '$tag-04-save-error');
          disk.failAppearance = false;
          await press(t, pick('retry'), minTouch: true);
          await awaitWrite(t, appearance);
          expect(appearance.saveError, isNull);
          expect(disk.appearance['accent'], 'indigo');

          await press(t, pick('reset'), minTouch: true);
          await awaitWrite(t, appearance);
          expect(appearance.mode, CampusAppearanceMode.dark);
          expect(appearance.accent, CampusAccent.blue);
          expect(appearance.readingSize, CampusReadingSize.standard);
          expect(appearance.welcomePending, isFalse);
          expect(disk.appearance, {'dark': true, 'welcomeDone': true});
          expect(store.me, same(original));
          expect(disk.forumWrites, beforeWrites);
          expect(t.element(page), same(routeElement));
          await reach(t, preview, delta: -180);
          await capture(t, boundary, '$tag-05-reset');
          await t.pageBack();
          await qaSettle(t);
          expect(find.byType(SettingsPrivacyPage), findsOneWidget);
          expect(find.byType(AppearanceSettingsPage), findsNothing);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          store.dispose();
          appearance.dispose();
        } finally {
          semantics.dispose();
        }
      },
    );
  }
}

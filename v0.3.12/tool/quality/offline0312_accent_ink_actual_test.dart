// Compare the user's exact offline source, delivered R6, and only the tested
// accent-paint correction. All images are live Flutter software-host pixels.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

final variant = Platform.environment['RDFZ_ACCENT_VARIANT'] ?? 'after';
final after = variant == 'after';
// The user subsequently requested the actual safe preset path to use the
// same spatial wipe as light/dark. Keep the preceding RGB-only contract
// available for reproducing its exact older source. The failed-write custom
// editor case below still uses and tests that safe live-RGB fallback.
final spatialAfter =
    after && Platform.environment['RDFZ_ACCENT_CONTRACT'] != 'rgb-before';
final out = Platform.environment['RDFZ_ACCENT_CAPTURE'];
const dt = Duration(microseconds: 16667);
const customRgb = Color(0xffad6543);
const initial = CampusAccent.blue;
const next = CampusAccent.teal;

Finder key(String name, {bool offstage = true}) =>
    find.byKey(Key(name), skipOffstage: offstage);
Finder inside(Finder owner, Finder child) =>
    find.descendant(of: owner, matching: child);
Finder chip({bool offstage = true}) => inside(
  key('appearance-accent-custom', offstage: offstage),
  find.byWidgetPredicate(
    (w) =>
        w is Container &&
        w.decoration is BoxDecoration &&
        (w.decoration as BoxDecoration).shape == BoxShape.circle,
    skipOffstage: offstage,
  ),
);
Finder previewInk() => inside(key('appearance-preview'), find.text('全校'));
Color chipColor(WidgetTester t, {bool offstage = true}) =>
    (t.widget<Container>(chip(offstage: offstage)).decoration as BoxDecoration)
        .color!;
Color inkColor(WidgetTester t) => t.widget<Text>(previewInk()).style!.color!;
CampusPalette palette(WidgetTester t, Finder f) =>
    CampusPalette.of(t.element(f));

int nearInk(AdvancedShot shot, Rect r, Color c) {
  int n = 0;
  for (int y = r.top.floor(); y < r.bottom.ceil(); y++) {
    for (int x = r.left.floor(); x < r.right.ceil(); x++) {
      final p = shot.at(Offset(x.toDouble(), y.toDouble()));
      if (rgbDistance(p, c) <= 12) n++;
    }
  }
  return n;
}

int rgbDistance(Color a, Color b) {
  final x = a.toARGB32(), y = b.toARGB32();
  int d(int shift) => (((x >> shift) & 255) - ((y >> shift) & 255)).abs();
  return d(16) + d(8) + d(0);
}

Map<String, Object?> colorTrace(Color c) => {
  'argb': c.toARGB32().toRadixString(16).padLeft(8, '0'),
  'luminance': c.computeLuminance(),
};

Future<AdvancedShot> shot(
  WidgetTester t,
  GlobalKey root,
  String caseName,
  String frame,
) async {
  final clock = t.binding.clock.now().microsecondsSinceEpoch;
  final rb = root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final result = await t.runAsync(() async {
    final im = await rb.toImage(pixelRatio: 1);
    try {
      final raw = (await im.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      if (out != null) {
        final path = File('$out/$caseName/$frame.png');
        path.parent.createSync(recursive: true);
        final bytes = (await im.toByteData(format: ui.ImageByteFormat.png))!;
        path.writeAsBytesSync(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
        File('${path.path}.capture.json').writeAsStringSync(
          jsonEncode({
            'clock': 'flutter_test_binding_virtual',
            'virtual_us': clock,
            'test': t.testDescription,
          }),
        );
      }
      return AdvancedShot(
        im.width,
        im.height,
        Uint8List.fromList(
          raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes),
        ),
      );
    } finally {
      im.dispose();
    }
  });
  return result!;
}

Future<void> visible(WidgetTester t, Finder f) async {
  if (f.evaluate().isEmpty) {
    final list = find.byType(ListView).hitTestable().last;
    final scroll = inside(list, find.byType(Scrollable)).first;
    await t.scrollUntilVisible(f, 90, scrollable: scroll, maxScrolls: 40);
  }
  expect(f, findsOneWidget);
  if (f.hitTestable().evaluate().isEmpty) {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
  }
  expect(f.hitTestable(), findsOneWidget);
}

Future<void> tap(WidgetTester t, Finder f) async {
  await visible(t, f);
  await t.tap(f.hitTestable());
  await t.pump();
}

class _Harness {
  static const channel = MethodChannel('campus.local');
  final prefs = <String, Object?>{};
  final writes = <Map<String, Object?>>[];
  bool failNext = false;
  late final AppearanceController appearance;
  late final ForumStore store;
  final root = GlobalKey();

  Future<void> start(
    WidgetTester t, {
    bool narrow = false,
    bool reduced = false,
  }) async {
    advancedViewport(t, narrow: narrow, reduced: reduced);
    await advancedCjk(t);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'read') return '{}';
      if (call.method == 'readAppearance') return prefs;
      if (call.method == 'writeAppearance') {
        final value = Map<String, Object?>.from(call.arguments as Map);
        writes.add(value);
        if (failNext) {
          failNext = false;
          throw PlatformException(code: 'real-fixture-disk-failed');
        }
        prefs
          ..clear()
          ..addAll(value);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    appearance = AppearanceController(
      channel: channel,
      initialDark: narrow,
      welcomePending: false,
    );
    store = ForumStore(channel: channel);
    await t.runAsync(store.load);
    await t.pumpWidget(
      RepaintBoundary(
        key: root,
        child: ForumApp(store: store, appearance: appearance),
      ),
    );
    await t.pumpAndSettle();
    final shortcut = key('home-customize').hitTestable();
    if (shortcut.evaluate().isNotEmpty) {
      await t.tap(shortcut);
    } else {
      final menu = find.byTooltip('打开个人菜单').hitTestable();
      expect(menu, findsOneWidget);
      await t.tap(menu);
      await t.pumpAndSettle();
      final drawer = find.byType(Drawer).hitTestable();
      final entry = inside(drawer, key('drawer-customize')).hitTestable();
      expect(entry, findsOneWidget);
      await t.tap(entry);
    }
    await t.pumpAndSettle();
    expect(find.text('外观'), findsOneWidget);
  }

  Future<void> finish(WidgetTester t) async {
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    appearance.dispose();
    store.dispose();
  }
}

void writeTrace(String caseName, Map<String, Object?> trace) {
  if (out == null) return;
  final f = File('$out/$caseName/trace.json');
  f.parent.createSync(recursive: true);
  f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(trace));
}

void selected(WidgetTester t, String id) {
  final f = inside(
    key('appearance-accent-$id'),
    find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.selected == true,
    ),
  );
  expect(f, findsOneWidget);
}

void main() {
  testWidgets('actual appearance preset and rapid reverse real accent ink', (
    t,
  ) async {
    final h = _Harness();
    await h.start(t);
    final c = h.appearance, root = h.root;
    final home = t.element(find.byType(HomeShell, skipOffstage: false));
    final teal = key('appearance-accent-teal');
    final blue = key('appearance-accent-blue');
    await visible(t, teal);
    expect(previewInk().hitTestable(), findsOneWidget);
    final e = t.element(previewInk()), r = t.getRect(previewInk());
    final old = inkColor(t);
    final finalTeal = CampusAccent.teal.day;
    expect(old, CampusAccent.blue.day);
    final initialChip = chipColor(t);
    final original = await shot(t, root, 'preset', 'initial');
    expect(nearInk(original, r, old), greaterThan(2));

    // User's actual hit, not a call to the appearance controller.
    await t.tap(teal.hitTestable());
    await t.pump();
    expect(c.accent, CampusAccent.teal);
    expect(palette(t, previewInk()).accent, CampusAccent.teal);
    selected(t, 'teal');
    expect(t.element(previewInk()), same(e));
    expect(t.getRect(previewInk()), r);
    final first = inkColor(t);
    final firstChip = chipColor(t);
    expect(first, after && !spatialAfter ? old : finalTeal);
    expect(
      firstChip,
      after && !spatialAfter ? initialChip : CampusAccent.teal.day,
    );
    final overlay = key('forum-accent-reveal-overlay');
    if (spatialAfter) expect(overlay, findsOneWidget);
    final firstShot = await shot(t, root, 'preset', 'teal-000');
    expect(nearInk(firstShot, r, spatialAfter ? old : first), greaterThan(2));
    final colors = <Color>[first];
    final chipColors = <Color>[firstChip];
    AdvancedShot latest = firstShot;
    for (var i = 1; i <= 4; i++) {
      await t.pump(dt);
      colors.add(inkColor(t));
      chipColors.add(chipColor(t));
      latest = await shot(
        t,
        root,
        'preset',
        'teal-${i.toString().padLeft(3, '0')}',
      );
      expect(inkColor(t), palette(t, previewInk()).selectionAccent);
      expect(
        nearInk(latest, r, spatialAfter ? old : colors.last),
        greaterThan(2),
      );
      if (spatialAfter) expect(overlay, findsOneWidget);
      expect(
        contrastOf(colors.last, palette(t, previewInk()).background),
        greaterThanOrEqualTo(4.5),
      );
    }
    final beforeReverse = colors.last;
    final beforeChip = chipColors.last;
    if (spatialAfter) {
      // At the same real time the nearby custom chip has already become
      // the actual chosen teal, while the more distant preview is still
      // the retained blue. This is not a globally interpolated pigment.
      expect(colors.toSet(), {finalTeal});
      expect(beforeChip, finalTeal);
      expect(
        nearInk(latest, t.getRect(chip()).deflate(3), finalTeal),
        greaterThan(25),
      );
      expect(nearInk(latest, r, old), greaterThan(2));
    } else if (after) {
      expect(colors.toSet().length, greaterThanOrEqualTo(4));
      expect(beforeReverse, isNot(old));
      expect(beforeReverse, isNot(finalTeal));
      expect(latest.changedIn(firstShot, r, threshold: 3), greaterThan(2));
    } else {
      expect(colors.toSet(), {finalTeal});
    }

    await t.tap(blue.hitTestable());
    await t.pump();
    expect(c.accent, initial);
    selected(t, 'blue');
    expect(palette(t, previewInk()).accent, initial);
    final reversed0 = inkColor(t);
    expect(reversed0, after && !spatialAfter ? beforeReverse : old);
    expect(chipColor(t), after && !spatialAfter ? beforeChip : initialChip);
    final firstReverse = await shot(t, root, 'preset', 'reverse-000');
    if (spatialAfter) {
      expect(overlay, findsOneWidget);
      expect(nearInk(firstReverse, r, old), greaterThan(2));
    }
    final reverseColors = <Color>[reversed0];
    for (var i = 1; i <= 19; i++) {
      await t.pump(dt);
      reverseColors.add(inkColor(t));
      if (i <= 8 || i == 19) {
        await shot(
          t,
          root,
          'preset',
          'reverse-${i.toString().padLeft(3, '0')}',
        );
      }
    }
    expect(inkColor(t), old);
    expect(chipColor(t), initialChip);
    if (after && !spatialAfter) {
      expect(reverseColors.toSet().length, greaterThan(4));
    } else {
      expect(reverseColors.toSet(), {old});
    }
    await c.settled;
    expect(h.prefs['accent'], isNull);
    expect(h.writes, hasLength(2));
    expect(h.writes.first['accent'], 'teal');
    expect(h.writes.last['accent'], isNull);
    expect(t.element(previewInk()), same(e));
    expect(t.getRect(previewInk()), r);
    expect(t.element(find.byType(HomeShell, skipOffstage: false)), same(home));
    // The foreground's existing press feedback may outlast the sampled
    // accent interval. Assert actual idle only after it naturally settles.
    await t.pumpAndSettle();
    expect(t.binding.transientCallbackCount, 0);
    if (spatialAfter) expect(overlay, findsNothing);
    final settledShot = await shot(t, root, 'preset', 'settled');
    expect(nearInk(settledShot, r, old), greaterThan(2));
    writeTrace('preset', {
      'variant': variant,
      'presetPaintContract': spatialAfter
          ? 'spatial'
          : after
          ? 'rgb-before'
          : 'immediate',
      'actualSelectionOnFirstTap': 'teal',
      'actualReverseSelectionOnFirstTap': 'blue',
      'ink': colors.map(colorTrace).toList(),
      'chip': chipColors.map(colorTrace).toList(),
      'reverse': reverseColors.map(colorTrace).toList(),
      'realWrites': h.writes,
      'samePreviewAndHome': true,
    });
    await h.finish(t);
  });

  testWidgets(
    'actual custom RGB confirmation visible paint IME cancel durable retry',
    (t) async {
      final h = _Harness();
      await h.start(t);
      final c = h.appearance, root = h.root;
      final entry = key('appearance-accent-custom');
      await visible(t, entry);
      final oldChip = chipColor(t);
      final chipElement = t.element(chip());
      final oldRect = t.getRect(chip());
      expect(oldChip, initial.day);
      await shot(t, root, 'custom', 'original');
      await tap(t, entry);
      await t.pumpAndSettle();
      final hex = key('appearance-color-hex');
      await visible(t, hex);
      final edit = inside(hex, find.byType(EditableText));
      await t.showKeyboard(edit);
      t.view.viewInsets = const FakeViewPadding(bottom: 520);
      await t.pump();
      await t.enterText(edit, '#AD6543');
      await t.pump();
      expect(t.widget<EditableText>(edit).controller.text, '#AD6543');
      expect(c.customAccent, isNull);
      final apply = key('appearance-color-apply').hitTestable();
      expect(apply, findsOneWidget);
      final departing = t.element(apply);
      final oldEditor = CampusPalette.of(departing).customAccent;
      final route = ModalRoute.of(departing)!;
      await shot(t, root, 'custom', 'editor-confirm');
      h.failNext = true;
      final start = t.binding.clock.now();
      await t.tap(apply);
      await t.pump();
      expect(c.customAccent, customRgb);
      expect(h.writes.single['customAccent'], customRgb.toARGB32());
      final underneath = key('appearance-accent-custom', offstage: false);
      expect(underneath, findsOneWidget);
      expect(palette(t, underneath).customAccent, customRgb);
      expect(chip(offstage: false), findsOneWidget);
      expect(t.element(chip(offstage: false)), same(chipElement));
      final first = chipColor(t, offstage: false);
      expect(first, after ? oldChip : customRgb);
      if (departing.mounted &&
          route.animation?.status == AnimationStatus.reverse &&
          variant != 'original') {
        expect(CampusPalette.of(departing).customAccent, oldEditor);
      }
      await shot(t, root, 'custom', 'return-000');
      // Native keyboard hides on the next real metrics frame. No waiting for
      // it to commit the colour or dispatch the persistence write.
      t.view.viewInsets = const FakeViewPadding();
      final trace = <Map<String, Object?>>[];
      int? firstHit;
      for (var i = 1; i <= 22; i++) {
        await t.pump(dt);
        final p = palette(t, underneath);
        final value = chipColor(t, offstage: false);
        final elapsed = t.binding.clock.now().difference(start).inMicroseconds;
        final visibleNow = chip().hitTestable().evaluate().isNotEmpty;
        if (visibleNow) firstHit ??= elapsed;
        final screen = await shot(
          t,
          root,
          'custom',
          'return-${i.toString().padLeft(3, '0')}',
        );
        int? visibleChipInk;
        Rect? actualChipRect;
        if (visibleNow) {
          // The newly visible six-digit HEX label legitimately changes the
          // row height, but not its real 30dp chip. Always sample the current
          // painted rectangle rather than assuming the old row coordinate.
          actualChipRect = t.getRect(chip());
          expect(actualChipRect.size, oldRect.size);
          visibleChipInk = nearInk(screen, actualChipRect.deflate(3), value);
          expect(
            visibleChipInk,
            greaterThan(25),
            reason: 'live selected RGB must be present in real pixels',
          );
        }
        expect(c.customAccent, customRgb);
        expect(p.customAccent, customRgb);
        expect(
          contrastOf(p.accentFill, Colors.white),
          greaterThanOrEqualTo(4.5),
        );
        trace.add({
          'us': elapsed,
          'chip': colorTrace(value),
          'themeInk': colorTrace(p.selectionAccent),
          'routeLiveHit': visibleNow,
          'chipPixelCountWhenExposed': visibleChipInk,
          'actualChipRect': actualChipRect?.toString(),
        });
      }
      await t.pumpAndSettle();
      expect(chipColor(t), customRgb);
      final finalChipShot = await shot(t, root, 'custom', 'final-failure');
      expect(
        nearInk(finalChipShot, t.getRect(chip()).deflate(3), customRgb),
        greaterThan(25),
      );
      final visibleIntermediate = trace.where((x) {
        final raw = (x['chip'] as Map)['argb'];
        return x['routeLiveHit'] == true &&
            (x['chipPixelCountWhenExposed'] as int? ?? 0) > 25 &&
            raw != oldChip.toARGB32().toRadixString(16).padLeft(8, '0') &&
            raw != customRgb.toARGB32().toRadixString(16).padLeft(8, '0');
      }).length;
      if (after) {
        expect(
          trace.map((x) => (x['chip'] as Map)['argb']).toSet().length,
          greaterThan(5),
        );
        expect(
          visibleIntermediate,
          greaterThan(0),
          reason:
              'a genuine intermediate colour is visible after live hit ownership returns',
        );
      } else {
        expect(trace.map((x) => (x['chip'] as Map)['argb']).toSet(), {
          'ffad6543',
        });
      }
      expect(c.saveError, isNotNull);
      expect(h.prefs['customAccent'], isNull);
      final retry = key('appearance-retry');
      await tap(t, retry);
      await t.pumpAndSettle();
      await c.settled;
      expect(c.saveError, isNull);
      expect(h.writes, hasLength(2));
      expect(h.prefs['customAccent'], customRgb.toARGB32());
      await shot(t, root, 'custom', 'actual-retry');
      await tap(t, entry);
      await t.pumpAndSettle();
      await visible(t, hex);
      final editAgain = inside(hex, find.byType(EditableText));
      await t.enterText(editAgain, '#326655');
      await t.pumpAndSettle();
      expect(c.customAccent, customRgb);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(c.customAccent, customRgb);
      expect(h.writes, hasLength(2));
      expect(t.binding.transientCallbackCount, 0);
      writeTrace('custom', {
        'variant': variant,
        'actualCommittedCustomAt0': c.customAccent!.toARGB32(),
        'actualFirstChip': colorTrace(first),
        'firstActualUnderlyingHitUs': firstHit,
        'visibleIntermediateSamples': visibleIntermediate,
        'paintSamples': trace,
        'writes': h.writes,
        'durableRetry': h.prefs,
        'unconfirmedCancelWriteCount': 0,
      });
      await h.finish(t);
    },
  );

  testWidgets(
    'actual 320 200% dark reduced theme colour no artificial animation',
    (t) async {
      final h = _Harness();
      await h.start(t, narrow: true, reduced: true);
      final c = h.appearance;
      final teal = key('appearance-accent-teal');
      await visible(t, teal);
      await shot(t, h.root, 'narrow', 'before');
      await t.tap(teal.hitTestable());
      await t.pump();
      expect(c.accent, CampusAccent.teal);
      expect(palette(t, teal).selectionAccent, CampusAccent.teal.night);
      selected(t, 'teal');
      expect(MediaQuery.textScalerOf(t.element(teal)).scale(16), 32);
      final r = t.getRect(teal);
      expect(r.width, greaterThanOrEqualTo(48 - 1e-6));
      expect(r.height, greaterThanOrEqualTo(48 - 1e-6));
      final first = await shot(t, h.root, 'narrow', 'first');
      await t.pump(const Duration(milliseconds: 260));
      final finalShot = await shot(t, h.root, 'narrow', 'settled');
      expect(palette(t, teal).selectionAccent, CampusAccent.teal.night);
      // Press response in reduced mode may have already finished on same
      // actual frame, but colour itself must not depend on animation time.
      expect(first.changedIn(finalShot, r, threshold: 3), lessThan(10));
      await c.settled;
      expect(h.prefs['accent'], 'teal');
      expect(t.binding.transientCallbackCount, 0);
      writeTrace('narrow', {
        'variant': variant,
        'actualAccentAt0': c.accent.name,
        'actualColor': palette(t, teal).selectionAccent.toARGB32(),
        'actualHitSize': [r.width, r.height],
        'reducedNoColorClock': true,
      });
      await h.finish(t);
    },
  );
}

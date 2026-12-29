// ignore_for_file: invalid_use_of_visible_for_testing_member
// Real Appearance entry, existing light/dark wipe compared with preset and
// custom-colour feedback. Genuine Flutter raster/time, not device FPS.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/theme_reveal.dart';
import 'advanced_test_support.dart';

// Optional official iOS-target variant of the identical real appearance
// fixture. The default remains the existing Android test environment.
final iosVariant = Platform.environment['RDFZ_ACCENT_PLATFORM'] == 'ios';
final TestVariant<Object?> platformVariant = iosVariant
    ? TargetPlatformVariant.only(TargetPlatform.iOS)
    : const DefaultTestVariant();
final candidate = Platform.environment['RDFZ_ACCENT_SPACE_STAGE'] != 'before';
final stableAccentLayout =
    candidate && Platform.environment['RDFZ_ACCENT_LAYOUT_STAGE'] != 'before';
const dt = Duration(microseconds: 16667);
const target = Color(0xffad6543);
Finder key(String id, {bool offstage = false}) =>
    find.byKey(Key(id), skipOffstage: !offstage);
Finder inside(Finder p, Finder c) => find.descendant(of: p, matching: c);
Finder chip({bool offstage = false}) => inside(
  key('appearance-accent-custom', offstage: offstage),
  find.byWidgetPredicate(
    (w) =>
        w is Container &&
        w.decoration is BoxDecoration &&
        (w.decoration as BoxDecoration).shape == BoxShape.circle,
    skipOffstage: !offstage,
  ),
);
Finder previewInk() => inside(key('appearance-preview'), find.text('全校'));
Finder headerInk() => inside(key('appearance-background'), find.text('背景'));
Color effectiveInk(WidgetTester t, Finder text) {
  final node = t.element(text);
  return t.widget<Text>(text).style?.color ??
      DefaultTextStyle.of(node).style.color!;
}

Finder spatial({bool offstage = false}) =>
    key('forum-accent-reveal-overlay', offstage: offstage);
Finder darkOverlay() => key('forum-theme-reveal-overlay');
Color colorOf(WidgetTester t, Finder f) => t.widget<Text>(f).style!.color!;
Color chipColor(WidgetTester t, {bool offstage = false}) =>
    (t.widget<Container>(chip(offstage: offstage)).decoration as BoxDecoration)
        .color!;
int d(Color a, Color b) =>
    ((a.r - b.r).abs() * 255 +
            (a.g - b.g).abs() * 255 +
            (a.b - b.b).abs() * 255)
        .round();
Map<String, Object> matches(
  AdvancedShot old,
  AdvancedShot last,
  AdvancedShot now,
  Rect area,
) {
  var n = 0, a = 0, b = 0;
  final r = area.intersect(
    Rect.fromLTWH(0, 0, old.width.toDouble(), old.height.toDouble()),
  );
  for (var y = r.top.ceil(); y < r.bottom.floor(); y++) {
    for (var x = r.left.ceil(); x < r.right.floor(); x++) {
      final p = Offset(x.toDouble(), y.toDouble());
      final left = old.at(p), right = last.at(p), live = now.at(p);
      if (d(left, right) < 36) continue;
      n++;
      if (d(left, live) <= 18) a++;
      if (d(right, live) <= 18) b++;
    }
  }
  return {
    'pixels': n,
    'old': n == 0 ? 0.0 : a / n,
    'new': n == 0 ? 0.0 : b / n,
  };
}

bool majority(Map<String, Object> x, String which) =>
    x['pixels'] as int >= 12 && x[which] as double > .60;

// A snapshot and its direct text layer may rasterize antialiasing at slightly
// different subpixel phases. Measure the actual far glyph pigment independently
// of those coverage samples, not simply whether each old edge pixel matches.
// Hue is unchanged by mixing the same ink into either light/dark paper.
Map<String, Object> pigment(
  AdvancedShot now,
  Rect rect,
  Color old,
  Color next,
) {
  double distance(double a, double b) {
    final x = (a - b).abs();
    return x > 180 ? 360 - x : x;
  }

  final left = HSVColor.fromColor(old).hue;
  final right = HSVColor.fromColor(next).hue;
  expect(distance(left, right), greaterThan(20));
  var n = 0, a = 0, b = 0;
  final r = rect.intersect(
    Rect.fromLTWH(0, 0, now.width.toDouble(), now.height.toDouble()),
  );
  for (var y = r.top.floor(); y < r.bottom.ceil(); y++) {
    for (var x = r.left.floor(); x < r.right.ceil(); x++) {
      final ink = HSVColor.fromColor(
        now.at(Offset(x.toDouble(), y.toDouble())),
      );
      if (ink.saturation * ink.value < .10) continue;
      n++;
      final da = distance(left, ink.hue), db = distance(right, ink.hue);
      if (da < 13 && da + 8 < db) a++;
      if (db < 13 && db + 8 < da) b++;
    }
  }
  return {
    'pixels': n,
    'old': n == 0 ? 0.0 : a / n,
    'new': n == 0 ? 0.0 : b / n,
  };
}

// Compare genuinely flat paper beyond the antialias edge of every glyph.
// In a mixed light/dark retarget these interior pixels must preserve both
// existing paper regions, not repaint the whole screen or re-anchor its rim.
Map<String, int> stablePaper(AdvancedShot old, AdvancedShot now, Rect area) {
  var light = 0, dark = 0, changed = 0;
  for (var y = area.top.ceil() + 2; y < area.bottom.floor() - 2; y++) {
    for (var x = area.left.ceil() + 2; x < area.right.floor() - 2; x++) {
      final p = Offset(x.toDouble(), y.toDouble());
      final c = old.at(p);
      if (c != Colors.white && c != Colors.black) continue;
      if ([
        const Offset(-2, -2),
        const Offset(2, -2),
        const Offset(-2, 2),
        const Offset(2, 2),
      ].any((o) => old.at(p + o) != c))
        continue;
      if (c == Colors.white) {
        light++;
      } else {
        dark++;
      }
      if (d(c, now.at(p)) > 6) changed++;
    }
  }
  return {'light': light, 'dark': dark, 'changed': changed};
}

Future<void> visible(WidgetTester t, Finder f) async {
  if (f.evaluate().isEmpty) {
    final page = find.byType(AppearanceSettingsPage).hitTestable();
    final owner = page.evaluate().isNotEmpty
        ? page
        : find.byType(Scaffold).hitTestable().last;
    final list = inside(owner, find.byType(ListView)).hitTestable().last;
    await t.scrollUntilVisible(
      f,
      96,
      scrollable: inside(list, find.byType(Scrollable)).first,
      maxScrolls: 40,
    );
  }
  expect(f, findsOneWidget);
  if (f.hitTestable().evaluate().isEmpty) {
    await t.ensureVisible(f);
    await qaSettle(t);
  }
  expect(f.hitTestable(), findsOneWidget);
}

void selected(String name) => expect(
  inside(
    key('appearance-accent-$name'),
    find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.selected == true,
    ),
  ),
  findsOneWidget,
);

class Harness {
  final root = GlobalKey();
  final prefs = <String, Object?>{};
  final writes = <Map<String, Object?>>[];
  bool failNext = false;
  late final AppearanceController c;
  late final ForumStore store;
  Future<void> start(
    WidgetTester t, {
    bool narrow = false,
    bool reduced = false,
  }) async {
    advancedViewport(t, narrow: narrow, reduced: reduced);
    if (iosVariant) {
      t.view.padding = const FakeViewPadding(top: 118, bottom: 68);
      t.view.viewPadding = const FakeViewPadding(top: 118, bottom: 68);
    }
    await advancedCjk(t);
    final ms =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const local = MethodChannel('campus.local');
    ms.setMockMethodCallHandler(local, (call) async {
      if (call.method == 'read') return '{}';
      if (call.method == 'readAppearance') return prefs;
      if (call.method == 'writeAppearance') {
        final a = Map<String, Object?>.from(call.arguments as Map);
        writes.add(a);
        if (failNext) {
          failNext = false;
          throw PlatformException(code: 'disk-error-fixture');
        }
        prefs
          ..clear()
          ..addAll(a);
        return null;
      }
      return null;
    });
    addTearDown(() => ms.setMockMethodCallHandler(local, null));
    c = AppearanceController(
      channel: local,
      initialDark: narrow,
      welcomePending: false,
    );
    store = ForumStore(channel: local);
    await store.load();
    await t.pumpWidget(
      RepaintBoundary(
        key: root,
        child: ForumApp(store: store, appearance: c),
      ),
    );
    await qaSettle(t);
    await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
    await qaSettle(t);
    final drawer = find.byType(Drawer, skipOffstage: false);
    final entry = inside(drawer, find.text('设置'));
    if (entry.evaluate().isEmpty)
      await t.scrollUntilVisible(
        entry,
        140,
        scrollable: inside(drawer, find.byType(Scrollable)).first,
      );
    await t.ensureVisible(entry);
    await qaSettle(t);
    expect(entry.hitTestable(), findsOneWidget);
    await t.tap(entry.hitTestable());
    await qaSettle(t);
    expect(find.byType(SettingsPrivacyPage), findsOneWidget);
    final appearance = key('appearance-custom-entry');
    if (appearance.evaluate().isEmpty)
      await t.scrollUntilVisible(
        appearance,
        90,
        scrollable: inside(
          find.byType(SettingsPrivacyPage),
          find.byType(Scrollable),
        ).first,
      );
    await t.ensureVisible(appearance);
    await qaSettle(t);
    expect(appearance.hitTestable(), findsOneWidget);
    await t.tap(appearance.hitTestable());
    await qaSettle(t);
    expect(find.byType(AppearanceSettingsPage), findsOneWidget);
  }

  Future<AdvancedShot> shot(WidgetTester t, String name) =>
      advancedShot(t, root, name: name);
  Future<void> tap(WidgetTester t, Finder f) async {
    await visible(t, f);
    await t.tap(f.hitTestable());
    await t.pump();
  }

  Future<void> done(WidgetTester t) async {
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    c.dispose();
    store.dispose();
  }
}

void trace(WidgetTester t, String name, Object data) {
  final dir = advancedCaptureDirectory(t);
  if (dir == null) return;
  dir.createSync(recursive: true);
  File('${dir.path}/$name.json').writeAsStringSync(jsonEncode(data));
}

Finder dockPreview() => key('appearance-dock-preview');
Finder dockInk(int i) => inside(dockPreview(), key('shell-nav-ink-$i'));
Finder composeInk() => inside(
  inside(dockPreview(), key('nav-compose')),
  find.byWidgetPredicate(
    (w) =>
        w is Container &&
        w.decoration is BoxDecoration &&
        (w.decoration as BoxDecoration).shape == BoxShape.circle,
  ),
);
Map<String, Rect> accentGeometry(WidgetTester t) => {
  'entry': t.getRect(key('appearance-accent-custom')),
  'chip': t.getRect(chip()),
  'dock': t.getRect(dockPreview()),
  for (var i = 0; i < 4; i++) 'nav-$i': t.getRect(dockInk(i)),
  'compose': t.getRect(composeInk()),
  for (final pair in [('capsule', '胶囊'), ('halo', '柔光'), ('line', '极简')])
    'choice-${pair.$1}': t.getRect(
      inside(key('appearance-style-${pair.$1}'), find.text(pair.$2)),
    ),
};
List<double> rectValues(Rect r) => [r.left, r.top, r.width, r.height];
Map<String, List<double>> geometryValues(Map<String, Rect> a) => {
  for (final x in a.entries) x.key: rectValues(x.value),
};
void sameGeometry(Map<String, Rect> a, Map<String, Rect> b) {
  expect(a.keys, b.keys);
  for (final k in a.keys) {
    for (var i = 0; i < 4; i++)
      expect(
        rectValues(a[k]!)[i],
        closeTo(rectValues(b[k]!)[i], .12),
        reason: '$k actual layout remains registered across HEX',
      );
  }
}

// Match each actual ink shape vertically against its actual final raster, not
// an assumed screen coordinate. Hue can change while its dark silhouette
// remains on the same axis. The best IoU must have sufficient real ink.
Map<String, Object> inkAxis(
  AdvancedShot shot,
  AdvancedShot reference,
  Rect rect,
) {
  bool ink(Color c) => (c.r + c.g + c.b) / 3 < .66;
  var best = -1.0, bestDy = 0, samples = 0;
  final area = rect.inflate(1);
  for (var shift = -18; shift <= 18; shift++) {
    var inter = 0, un = 0, n = 0;
    for (var y = area.top.floor(); y < area.bottom.ceil(); y++) {
      if (y + shift < 0 || y + shift >= shot.height) continue;
      for (var x = area.left.floor(); x < area.right.ceil(); x++) {
        final a = ink(reference.at(Offset(x.toDouble(), y.toDouble())));
        final b = ink(shot.at(Offset(x.toDouble(), (y + shift).toDouble())));
        if (a) n++;
        if (a || b) un++;
        if (a && b) inter++;
      }
    }
    final iou = un == 0 ? 0.0 : inter / un;
    if (iou > best) {
      best = iou;
      bestDy = shift;
      samples = n;
    }
  }
  return {'dy': bestDy, 'iou': best, 'samples': samples};
}

Future<void> revealEntryAndDock(WidgetTester t, Finder entry) async {
  await visible(t, entry);
  // Position the real scrollable with the actual existing entry and the
  // following dock visible in the same narrow viewport.
  await Scrollable.ensureVisible(t.element(entry), alignment: .10);
  await qaSettle(t);
  expect(entry.hitTestable(), findsOneWidget);
  expect(dockPreview(), findsOneWidget);
}

Map<String, double> narrowGeometry(WidgetTester t) {
  final entry = t.getRect(key('appearance-accent-custom')),
      dock = t.getRect(dockPreview());
  return {
    'height': entry.height,
    'dockFromEntry': dock.top - entry.top,
    'chipFromEntry': t.getCenter(chip()).dy - entry.top,
  };
}

void main() {
  testWidgets(
    'actual same Appearance brightness and preset spatial ink',
    (t) async {
      final h = Harness();
      await h.start(t);
      final sem = t.ensureSemantics();
      try {
        await visible(t, key('appearance-mode-dark'));
        await h.shot(t, 'brightness-old-light');
        await h.tap(t, key('appearance-mode-dark'));
        await t.pump();
        expect(h.c.isDark, isTrue);
        expect(darkOverlay(), findsOneWidget);
        final host = t.state<ThemeRevealHostState>(
          find.byType(ThemeRevealHost),
        );
        final modeAnchor = host.revealOrigin;
        final brightnessStates = <Object>[];
        for (var i = 0; i <= 23; i++) {
          if (i > 0) await t.pump(dt);
          await h.shot(t, 'brightness-${i.toString().padLeft(3, '0')}');
          brightnessStates.add({
            'us': i * 16667,
            'radius': host.revealProgress,
            'actual': host.hasReveal,
          });
        }
        await qaSettle(t);
        expect(darkOverlay(), findsNothing);
        await h.tap(t, key('appearance-mode-light'));
        await qaSettle(t);
        final teal = key('appearance-accent-teal'),
            blue = key('appearance-accent-blue');
        await visible(t, teal);
        expect(previewInk().hitTestable(), findsOneWidget);
        final item = t.element(previewInk()),
            rect = t.getRect(previewInk()),
            near = t.getRect(chip()).deflate(3);
        final old = await h.shot(t, 'preset-old-blue');
        final liveOld = colorOf(t, previewInk());
        final anchor = t.getCenter(teal);
        final box = t.getRect(teal);
        final checkRect = Rect.fromCenter(
          center: Offset(box.center.dx, box.top + 22),
          width: 20,
          height: 20,
        );
        final blueBox = t.getRect(blue);
        final oldCheckRect = Rect.fromCenter(
          center: Offset(blueBox.center.dx, blueBox.top + 22),
          width: 20,
          height: 20,
        );
        final counts = <String, int>{};
        final previous = debugOnRebuildDirtyWidget;
        addTearDown(() => debugOnRebuildDirtyWidget = previous);
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          previous?.call(element, builtOnce);
          final name = element.widget.runtimeType.toString();
          if (name == '_AppearancePreview' ||
              name == '_AccentSwatchButton' ||
              name == '_DockTuner' ||
              name == '_CustomAccentEntry') {
            counts[name] = (counts[name] ?? 0) + 1;
          }
        };
        await h.tap(t, teal);
        expect(h.c.accent, CampusAccent.teal);
        selected('teal');
        expect(h.writes.last['accent'], 'teal');
        if (candidate) {
          expect(spatial(), findsOneWidget);
          expect(colorOf(t, previewInk()), CampusAccent.teal.day);
        } else {
          expect(spatial(), findsNothing);
          expect(colorOf(t, previewInk()), liveOld);
        }
        final shots = <AdvancedShot>[], states = <Object>[];
        for (var i = 0; i <= 23; i++) {
          if (i > 0) await t.pump(dt);
          shots.add(await h.shot(t, 'preset-${i.toString().padLeft(3, '0')}'));
          states.add({
            'us': i * 16667,
            'overlay': spatial().evaluate().isNotEmpty,
            'rgb': colorOf(t, previewInk()).toARGB32(),
          });
        }
        await qaSettle(t);
        final settled = await h.shot(t, 'preset-settled-teal');
        debugOnRebuildDirtyWidget = previous;
        final selectedPixels = matches(old, settled, shots.first, checkRect);
        final retiredCheck = matches(old, settled, shots.first, oldCheckRect);
        expect(spatial(), findsNothing);
        expect(chipColor(t), CampusAccent.teal.day);
        expect(t.element(previewInk()), same(item));
        expect(t.getRect(previewInk()), rect);
        final measured = [
          for (var i = 0; i < shots.length; i++)
            {
              'us': i * 16667,
              'near': matches(old, settled, shots[i], near),
              'far': matches(old, settled, shots[i], rect),
              'farPigment': pigment(
                shots[i],
                rect,
                liveOld,
                colorOf(t, previewInk()),
              ),
            },
        ];
        trace(t, 'brightness-preset-trace', {
          'candidate': candidate,
          'brightnessOrigin': [modeAnchor.dx, modeAnchor.dy],
          'swatchOrigin': [anchor.dx, anchor.dy],
          'brightness': brightnessStates,
          'states': states,
          'paint': measured,
          'selectedPixelsFirst': selectedPixels,
          'oldSelectedPixelsFirst': retiredCheck,
          'actualAccentWidgetRebuilds': counts,
          'writes': h.writes,
        });
        if (candidate) {
          expect(
            majority(selectedPixels, 'new'),
            isTrue,
            reason:
                'the actual first-frame selected check is visible, not just committed in the model',
          );
          expect(
            majority(retiredCheck, 'new'),
            isTrue,
            reason:
                'the previous actual selected check is gone on the same real frame, not two visible choices',
          );
          expect(
            measured.where(
              (r) =>
                  majority(r['near'] as Map<String, Object>, 'new') &&
                  majority(r['farPigment'] as Map<String, Object>, 'old'),
            ),
            isNotEmpty,
            reason:
                'one actual frame has new paint near the tap and retained old paint further away',
          );
        } else {
          expect(
            states.map((x) => (x as Map)['rgb']).toSet().length,
            greaterThan(4),
          );
        }
        await h.tap(t, blue);
        await qaSettle(t);
        expect(h.c.accent, CampusAccent.blue);
        expect(t.binding.transientCallbackCount, 0);
        trace(t, 'brightness-preset-final-trace', {
          'candidate': candidate,
          'brightnessOrigin': [modeAnchor.dx, modeAnchor.dy],
          'swatchOrigin': [anchor.dx, anchor.dy],
          'brightness': brightnessStates,
          'states': states,
          'paint': measured,
          'selectedPixelsFirst': selectedPixels,
          'oldSelectedPixelsFirst': retiredCheck,
          'actualAccentWidgetRebuilds': counts,
          'writes': h.writes,
        });
      } finally {
        sem.dispose();
        await h.done(t);
      }
    },
    variant: platformVariant,
  );
  testWidgets(
    'actual rapid arbitrary palette retarget and brightness interchange',
    (t) async {
      final h = Harness();
      await h.start(t);
      final sem = t.ensureSemantics();
      try {
        final far = t.getRect(previewInk());
        final completeFar = t.getRect(key('appearance-preview'));
        final element = t.element(previewInk());
        final old = await h.shot(t, 'rapid-old');
        await h.tap(t, key('appearance-accent-teal'));
        expect(h.c.accent, CampusAccent.teal);
        for (var f = 0; f <= 6; f++) {
          if (f > 0) await t.pump(dt);
          await h.shot(t, 'rapid-teal-$f');
        }
        final current = await h.shot(t, 'rapid-before-indigo');
        await h.tap(t, key('appearance-accent-indigo'));
        expect(h.c.accent, CampusAccent.indigo);
        selected('indigo');
        final retarget = await h.shot(t, 'rapid-indigo-0');
        if (candidate) {
          expect(spatial(), findsOneWidget);
          expect(
            current.changedIn(retarget, far, threshold: 12),
            lessThan(far.width * far.height * .20),
          );
        }
        for (var f = 1; f <= 4; f++) {
          await t.pump(dt);
          await h.shot(t, 'rapid-indigo-$f');
        }
        await h.tap(t, key('appearance-accent-blue'));
        expect(h.c.accent, CampusAccent.blue);
        selected('blue');
        await h.shot(t, 'rapid-reverse-0');
        for (var f = 1; f <= 4; f++) {
          await t.pump(dt);
          await h.shot(t, 'rapid-reverse-$f');
        }
        await h.tap(t, key('appearance-mode-dark'));
        await t.pump();
        expect(h.c.isDark, isTrue);
        for (var f = 0; f <= 6; f++) {
          if (f > 0) await t.pump(dt);
          await h.shot(t, 'rapid-dark-$f');
        }
        final mixed = await h.shot(t, 'rapid-dark-before-teal');
        await h.tap(t, key('appearance-accent-teal'));
        expect(h.c.accent, CampusAccent.teal);
        expect(h.c.isDark, isTrue);
        final newMixed = await h.shot(t, 'rapid-dark-teal-0');
        if (candidate) {
          expect(spatial(), findsOneWidget);
          final paper = stablePaper(mixed, newMixed, completeFar);
          expect(paper['light'], greaterThan(1000));
          expect(paper['dark'], greaterThan(1000));
          expect(
            paper['changed'],
            lessThan((paper['light']! + paper['dark']!) * .005),
            reason:
                'the prior two real paper regions retain their exact geometry and colour across retarget',
          );
          // Text itself may be re-antialiased by the retained display layer.
          expect(
            mixed.changedIn(newMixed, completeFar, threshold: 14),
            lessThan(completeFar.width * completeFar.height * .10),
          );
          trace(t, 'rapid-mixed-paper', paper);
        }
        for (var f = 1; f <= 23; f++) {
          await t.pump(dt);
          await h.shot(t, 'rapid-dark-teal-$f');
        }
        await qaSettle(t);
        expect(spatial(), findsNothing);
        expect(darkOverlay(), findsNothing);
        expect(t.element(previewInk()), same(element));
        await h.tap(t, key('appearance-mode-system'));
        await qaSettle(t);
        t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
        await t.pump();
        await t.pump();
        await qaSettle(t);
        expect(h.c.isDark, isFalse);
        t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        await t.pump();
        await t.pump();
        await qaSettle(t);
        expect(h.c.isDark, isTrue);
        t.platformDispatcher.clearPlatformBrightnessTestValue();
        // Restoring the host's actual system appearance is itself a change.
        // Let that legitimate notification paint, then prove static idle.
        await t.pump();
        await t.pump();
        await qaSettle(t);
        expect(t.binding.transientCallbackCount, 0);
        expect(old.width, newMixed.width);
        trace(t, 'rapid-trace', {
          'candidate': candidate,
          'writes': h.writes,
          'retargetFarDiff': current.changedIn(retarget, far),
          'mixedFarDiff': mixed.changedIn(newMixed, far),
          'mixedCompleteFarDiff': mixed.changedIn(newMixed, completeFar),
          'mixedCompleteFarArea': completeFar.width * completeFar.height,
        });
      } finally {
        t.platformDispatcher.clearPlatformBrightnessTestValue();
        sem.dispose();
        await h.done(t);
      }
    },
    variant: platformVariant,
  );
  testWidgets(
    'actual custom colour editor returns to real parent without editor ghost',
    (t) async {
      final h = Harness();
      await h.start(t);
      final sem = t.ensureSemantics();
      try {
        final entry = key('appearance-accent-custom');
        await visible(t, entry);
        final parent = t.element(find.byType(AppearanceSettingsPage)),
            oldChip = chipColor(t);
        final parentRoute = ModalRoute.of(parent)!;
        final initialParentRect = t.getRect(
          find.byType(AppearanceSettingsPage),
        );
        final oldGeometry = accentGeometry(t);
        final oldFar = colorOf(t, previewInk());
        final oldHeader = effectiveInk(t, headerInk());
        final far = t.getRect(previewInk()), topFar = t.getRect(headerInk());
        final initial = await h.shot(t, 'custom-original');
        await h.tap(t, entry);
        await qaSettle(t);
        final hex = key('appearance-color-hex');
        await visible(t, hex);
        final edit = inside(hex, find.byType(EditableText));
        if (iosVariant) {
          final owner = ModalRoute.of(t.element(hex))!;
          expect(owner.isCurrent, isTrue);
          expect(hex.hitTestable(), findsOneWidget);
          final focus = t.widget<EditableText>(edit).focusNode;
          // The actual Apple-target pointer focuses the real field first.
          // A framework test helper must not replace a lost client after the
          // native keyboard resizes its scrollable parent.
          await t.tap(hex.hitTestable());
          await t.pump();
          expect(focus.hasFocus, isTrue);
          expect(t.testTextInput.isVisible, isTrue);
          final metrics = <Map<String, Object?>>[];
          t.view.viewInsets = const FakeViewPadding(bottom: 520);
          await t.pump();
          for (var i = 0; i <= 20; i++) {
            metrics.add({
              'us': i * 16667,
              'current': owner.isCurrent,
              'focus': focus.hasFocus,
              'inputVisible': t.testTextInput.isVisible,
              'editMounted': edit.evaluate().isNotEmpty,
              'editHit': edit.hitTestable().evaluate().isNotEmpty,
              'hexAny': key(
                'appearance-color-hex',
                offstage: true,
              ).evaluate().length,
            });
            if (edit.hitTestable().evaluate().isNotEmpty && focus.hasFocus)
              break;
            if (i < 20) await t.pump(dt);
          }
          trace(t, 'ios-real-hex-ime-metrics', metrics);
          await h.shot(t, 'ios-real-hex-ime-visible');
          expect(owner.isCurrent, isTrue);
          expect(edit.hitTestable(), findsOneWidget);
          expect(t.widget<EditableText>(edit).focusNode, same(focus));
          expect(focus.hasFocus, isTrue);
          expect(t.testTextInput.isVisible, isTrue);
          // The framework's actual native keyboard test channel, not a
          // direct TextEditingController assignment.
          t.testTextInput.enterText('#AD6543');
          await t.pump();
          expect(t.widget<EditableText>(edit).controller.text, '#AD6543');
        } else {
          await t.showKeyboard(edit);
          t.view.viewInsets = const FakeViewPadding(bottom: 520);
          await t.pump();
          await t.enterText(edit, '#AD6543');
          await t.pump();
        }
        final apply = key('appearance-color-apply').hitTestable();
        expect(apply, findsOneWidget);
        final outgoing = t.element(apply);
        final oldEditor = CampusPalette.of(outgoing).customAccent;
        expect(h.c.customAccent, isNull);
        await h.shot(t, 'custom-editor-actual-confirm');
        await t.tap(apply);
        await t.pump();
        expect(h.c.customAccent, target);
        expect(h.writes.single['customAccent'], target.toARGB32());
        if (outgoing.mounted)
          expect(CampusPalette.of(outgoing).customAccent, oldEditor);
        await h.shot(t, 'custom-return-000');
        t.view.viewInsets = const FakeViewPadding();
        final shots = <AdvancedShot>[], states = <Map<String, Object?>>[];
        // Preserve the real sampling rate even on Apple's longer native
        // route transition; never speed up or shorten the actual motion.
        final returnSamples = iosVariant ? 50 : 36;
        for (var i = 1; i <= returnSamples; i++) {
          await t.pump(dt);
          final live = entry.hitTestable().evaluate().isNotEmpty;
          final over = spatial(offstage: true).evaluate().isNotEmpty;
          final currentParentRect = t.getRect(
            find.byType(AppearanceSettingsPage, skipOffstage: false),
          );
          final nativeCover = parentRoute.secondaryAnimation?.value ?? 0.0;
          // Apple allows genuine interaction with parts of the incoming
          // parent before the native outgoing editor has finished sliding.
          // Preserve that early hit, but measure whole-page spatial paint
          // only when the real cover and transformed parent actually return.
          final registered =
              live &&
              (!iosVariant ||
                  (nativeCover <= .001 &&
                      parentRoute.isCurrent &&
                      (currentParentRect.topLeft - initialParentRect.topLeft)
                              .distance <=
                          .12 &&
                      (currentParentRect.bottomRight -
                                  initialParentRect.bottomRight)
                              .distance <=
                          .12));
          final actualMask = <String, Object?>{};
          if (over && live) {
            // Read the actual painter clock and its real local geometry.
            final paint =
                t.widget<CustomPaint>(spatial(offstage: true)).painter
                    as dynamic;
            final origin = paint.origin as Offset;
            final progress = (paint.progress as Animation<double>).value;
            final box = t.renderObject<RenderBox>(spatial(offstage: true));
            final radius = revealRadius(box.size, origin) * progress;
            actualMask.addAll({
              'radius': radius,
              'realProgress': progress,
              'nearDistance':
                  (box.globalToLocal(t.getCenter(chip())) - origin).distance,
              'previewDistance':
                  (box.globalToLocal(t.getCenter(previewInk())) - origin)
                      .distance,
              'headerDistance':
                  (box.globalToLocal(t.getCenter(headerInk())) - origin)
                      .distance,
            });
          }
          final screen = await h.shot(
            t,
            'custom-return-${i.toString().padLeft(3, '0')}',
          );
          shots.add(screen);
          final c = chipColor(t, offstage: true);
          states.add({
            'us': i * 16667,
            'live': live,
            'registered': registered,
            'nativeCover': nativeCover,
            'actualParentRect': rectValues(currentParentRect),
            'spatial': over,
            'rgb': c.toARGB32(),
            ...actualMask,
          });
          expect(h.c.customAccent, target);
        }
        await qaSettle(t);
        expect(t.element(find.byType(AppearanceSettingsPage)), same(parent));
        expect(chipColor(t), target);
        expect(spatial(), findsNothing);
        expect(key('appearance-color-apply'), findsNothing);
        final settled = await h.shot(t, 'custom-settled');
        final newGeometry = accentGeometry(t);
        final firstLive = states.indexWhere((x) => x['live'] == true);
        final firstRegistered = states.indexWhere(
          (x) => x['registered'] == true,
        );
        expect(firstLive, greaterThanOrEqualTo(0));
        expect(firstRegistered, greaterThanOrEqualTo(0));
        // Never compare Apple's partly occluded/parallax-shifted pixels to
        // stationary endpoint glyph coordinates. At full real registration
        // these exact geometric masks must still share one layout axis.
        final shifts = <String, Map<String, Object>>{
          for (final x in newGeometry.entries)
            if (x.key.startsWith('nav-') ||
                x.key == 'compose' ||
                x.key.startsWith('choice-'))
              x.key: inkAxis(shots[firstRegistered], settled, x.value),
        };
        final eligible = shifts.values
            .where(
              (x) => (x['samples'] as int) > 6 && (x['iou'] as double) > .40,
            )
            .toList();
        trace(t, 'custom-layout-actual', {
          'old': geometryValues(oldGeometry),
          'new': geometryValues(newGeometry),
          'firstLiveUs': states[firstLive]['us'],
          'firstFullyRegisteredUs': states[firstRegistered]['us'],
          'axis': shifts,
          'stableContract': stableAccentLayout,
        });
        if (candidate) {
          if (stableAccentLayout) {
            sameGeometry(oldGeometry, newGeometry);
            expect(eligible.length, shifts.length);
            for (final x in eligible)
              expect(
                (x['dy'] as int).abs(),
                lessThanOrEqualTo(1),
                reason: 'actual painted ink aligns even across the radial cut',
              );
          } else {
            expect(
              newGeometry['entry']!.height - oldGeometry['entry']!.height,
              greaterThan(4),
            );
            expect(
              newGeometry['dock']!.top - oldGeometry['dock']!.top,
              greaterThan(4),
            );
            expect(
              eligible.where((x) => (x['dy'] as int).abs() >= 4),
              isNotEmpty,
            );
          }
        }
        final near = t.getRect(chip()).deflate(3);
        final mixed = <Object>[];
        var actualSpatial = 0, actualMixed = 0, bothFarOld = 0;
        for (var i = 0; i < states.length; i++) {
          final st = states[i];
          if (st['registered'] == true && st['spatial'] == true) {
            actualSpatial++;
            final nearMatch = matches(initial, settled, shots[i], near),
                farMatch = matches(initial, settled, shots[i], far);
            final farPigment = pigment(
              shots[i],
              far,
              oldFar,
              colorOf(t, previewInk()),
            );
            final headerPigment = pigment(
              shots[i],
              topFar,
              oldHeader,
              effectiveInk(t, headerInk()),
            );
            final radius = st['radius']! as double;
            final inner = st['nearDistance']! as double;
            final previewDistance = st['previewDistance']! as double;
            final headerDistance = st['headerDistance']! as double;
            mixed.add({
              'us': st['us'],
              'near': nearMatch,
              'far': farMatch,
              'farPigment': farPigment,
              'headerPigment': headerPigment,
              'radius': radius,
              'nearDistance': inner,
              'previewDistance': previewDistance,
              'headerDistance': headerDistance,
            });
            if (majority(nearMatch, 'new') &&
                inner + 8 < radius &&
                majority(headerPigment, 'old') &&
                headerDistance > radius + 8) {
              actualMixed++;
              if (majority(farPigment, 'old') && previewDistance > radius + 8)
                bothFarOld++;
            }
          }
        }
        trace(t, 'custom-space-precheck-trace', {
          'candidate': candidate,
          'frames': states,
          'firstLiveUs': states[firstLive]['us'],
          'firstFullyRegisteredUs': states[firstRegistered]['us'],
          'mixed': mixed,
          'visibleSpatialFrames': actualSpatial,
          'visibleMixedFrames': actualMixed,
          'bothFarOldFrames': bothFarOld,
        });
        if (candidate) {
          expect(
            actualSpatial,
            greaterThan(3),
            reason:
                'the genuinely fully registered, actionable parent still paints the same radial reveal',
          );
          expect(
            actualMixed,
            greaterThanOrEqualTo(3),
            reason:
                'actual actionable parent has outgoing and incoming pigment spatially, not editor screenshot or uniform RGB',
          );
          expect(
            bothFarOld,
            greaterThan(0),
            reason:
                'the genuine near selection and two further actual ink regions show progressive spatial feedback',
          );
        } else {
          expect(
            states.where(
              (s) =>
                  s['live'] == true &&
                  s['rgb'] != oldChip.toARGB32() &&
                  s['rgb'] != target.toARGB32(),
            ),
            isNotEmpty,
          );
        }
        await h.c.settled;
        expect(h.prefs['customAccent'], target.toARGB32());
        expect(t.binding.transientCallbackCount, 0);
        await h.tap(t, entry);
        await qaSettle(t);
        await visible(t, hex);
        await t.enterText(inside(hex, find.byType(EditableText)), '#326655');
        await t.pump();
        await t.pageBack();
        await qaSettle(t);
        expect(h.c.customAccent, target);
        expect(h.writes, hasLength(1));
        trace(t, 'custom-space-trace', {
          'candidate': candidate,
          'frames': states,
          'firstLiveUs': states[firstLive]['us'],
          'firstFullyRegisteredUs': states[firstRegistered]['us'],
          'mixed': mixed,
          'visibleSpatialFrames': actualSpatial,
          'visibleMixedFrames': actualMixed,
          'bothFarOldFrames': bothFarOld,
        });
        // Clear an existing HEX through the actual preset control. An
        // outgoing colour picture must not put the following controls on
        // two different geometric rows in the reverse direction either.
        await h.tap(t, key('appearance-accent-teal'));
        expect(h.c.customAccent, isNull);
        expect(h.c.accent, CampusAccent.teal);
        selected('teal');
        await h.shot(t, 'custom-clear-preset-first');
        final clearedGeometry = accentGeometry(t);
        if (stableAccentLayout)
          sameGeometry(newGeometry, clearedGeometry);
        else if (candidate)
          expect(
            newGeometry['entry']!.height - clearedGeometry['entry']!.height,
            greaterThan(4),
          );
        await qaSettle(t);
        await h.c.settled;
        expect(h.writes, hasLength(2));
        expect(h.prefs['customAccent'], isNull);
        expect(spatial(), findsNothing);
        await h.shot(t, 'custom-clear-preset-settled');
      } finally {
        sem.dispose();
        await h.done(t);
      }
    },
    variant: platformVariant,
  );
  testWidgets(
    'actual palette layer clears on real lifecycle, authority, and failed write',
    (t) async {
      final h = Harness();
      await h.start(t);
      final sem = t.ensureSemantics();
      try {
        await h.tap(t, key('appearance-accent-teal'));
        if (candidate) expect(spatial(), findsOneWidget);
        expect(h.c.accent, CampusAccent.teal);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        await t.pump();
        expect(spatial(offstage: true), findsNothing);
        expect(darkOverlay(), findsNothing);
        await h.shot(t, 'guard-hidden-first');
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await qaSettle(t);
        expect(h.c.accent, CampusAccent.teal);

        h.failNext = true;
        await h.tap(t, key('appearance-accent-indigo'));
        await h.c.settled;
        await t.pump();
        expect(h.c.accent, CampusAccent.indigo);
        expect(h.c.saveError, isNotNull);
        expect(
          spatial(offstage: true),
          findsNothing,
          reason:
              'the true write failure cannot be masked by an outgoing palette picture',
        );
        await visible(t, key('appearance-retry'));
        await h.shot(t, 'guard-write-failure-real');
        await h.tap(t, key('appearance-retry'));
        await h.c.settled;
        await qaSettle(t);
        expect(h.c.saveError, isNull);
        expect(h.prefs['accent'], 'indigo');

        await h.tap(t, key('appearance-accent-blue'));
        if (candidate) expect(spatial(), findsOneWidget);
        await t.pageBack();
        await t.pump();
        expect(spatial(offstage: true), findsNothing);
        expect(darkOverlay(), findsNothing);
        await qaSettle(t);
        expect(find.byType(SettingsPrivacyPage), findsOneWidget);
        await h.shot(t, 'guard-real-route-left');
        await h.tap(t, key('appearance-custom-entry'));
        await qaSettle(t);
        selected('blue');

        await h.tap(t, key('appearance-accent-teal'));
        if (candidate) expect(spatial(), findsOneWidget);
        h.c.leaveLocalExperience(); // real local-account boundary notification
        await t.pump();
        expect(h.c.localExperienceActive, isFalse);
        expect(spatial(offstage: true), findsNothing);
        expect(darkOverlay(), findsNothing);
        expect(
          find.byType(AppearanceSettingsPage, skipOffstage: false),
          findsNothing,
        );
        await h.shot(t, 'guard-authority-first');
        await qaSettle(t);
        expect(t.binding.transientCallbackCount, 0);
      } finally {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        sem.dispose();
        await h.done(t);
      }
    },
    variant: platformVariant,
  );
  testWidgets(
    'actual 320 200% reduced colour choices remain immediate',
    (t) async {
      final h = Harness();
      await h.start(t, narrow: true, reduced: true);
      final sem = t.ensureSemantics();
      try {
        final teal = key('appearance-accent-teal');
        await visible(t, teal);
        await h.shot(t, 'reduced-previous');
        await h.tap(t, teal);
        expect(h.c.accent, CampusAccent.teal);
        selected('teal');
        expect(spatial(), findsNothing);
        expect(darkOverlay(), findsNothing);
        expect(CampusPalette.of(t.element(teal)).accent, CampusAccent.teal);
        await h.shot(t, 'reduced-first');
        await qaSettle(t);
        await h.c.settled;
        expect(h.prefs['accent'], 'teal');
        expect(t.binding.transientCallbackCount, 0);
        if (candidate) {
          final entry = key('appearance-accent-custom');
          await revealEntryAndDock(t, entry);
          final original = narrowGeometry(t);
          final parent = t.element(find.byType(AppearanceSettingsPage));
          final hiddenHex = inside(entry, find.text('#356F65'));
          expect(hiddenHex.hitTestable(), findsNothing);
          expect(
            t.semantics.simulatedAccessibilityTraversal().where(
              (x) => x.label.contains('#356F65'),
            ),
            isEmpty,
          );
          await h.shot(t, 'narrow-custom-plain');
          await h.tap(t, entry);
          await qaSettle(t);
          final hex = key('appearance-color-hex');
          await visible(t, hex);
          await t.enterText(inside(hex, find.byType(EditableText)), '#AD6543');
          await t.pump();
          await h.tap(t, key('appearance-color-apply'));
          expect(h.c.customAccent, target);
          expect(spatial(offstage: true), findsNothing);
          expect(darkOverlay(), findsNothing);
          await qaSettle(t);
          expect(t.element(find.byType(AppearanceSettingsPage)), same(parent));
          expect(inside(entry, find.text('#AD6543')), findsOneWidget);
          final chosen = narrowGeometry(t);
          await h.shot(t, 'narrow-custom-confirmed');
          if (stableAccentLayout) {
            for (final k in original.keys)
              expect(chosen[k]!, closeTo(original[k]!, .15));
          } else {
            expect(chosen['height']! - original['height']!, greaterThan(4));
            expect(
              chosen['dockFromEntry']! - original['dockFromEntry']!,
              greaterThan(4),
            );
          }
          await h.tap(t, teal);
          expect(h.c.customAccent, isNull);
          expect(spatial(), findsNothing);
          await qaSettle(t);
          await revealEntryAndDock(t, entry);
          final cleared = narrowGeometry(t);
          for (final k in original.keys)
            expect(cleared[k]!, closeTo(original[k]!, .15));
          await h.c.settled;
          expect(h.writes, hasLength(3));
          expect(h.prefs['customAccent'], isNull);
          await h.shot(t, 'narrow-custom-cleared');
          trace(t, 'narrow-layout-actual', {
            'original': original,
            'chosen': chosen,
            'cleared': cleared,
            'stableContract': stableAccentLayout,
          });
        }
      } finally {
        sem.dispose();
        await h.done(t);
      }
    },
    variant: platformVariant,
  );
}

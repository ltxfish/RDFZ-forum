// Real offline ForumApp route and live text scaling, not a standalone mock.
// Original R3 source is the before baseline; actual Flutter-engine rendering.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/brand/rdfz_mark.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

final _before =
    Platform.environment['RDFZ_0312_BRAND_RESPONSIVE_VARIANT'] == 'before';
Finder _header() => find.byType(XHomeHeader).hitTestable();
Finder _inHeader(Finder child) =>
    find.descendant(of: _header(), matching: child);
Finder _title() => _inHeader(find.text('附中论坛'));
Finder _palette() => _inHeader(find.byKey(const Key('home-customize')));
Finder _mark() => _inHeader(find.byKey(const Key('home-mark-tap')));
Finder _search() => _inHeader(find.byTooltip('搜索'));
Finder _avatar() => _inHeader(find.byTooltip('打开个人菜单'));

(double width, double natural, bool clipped) _measure(WidgetTester t) {
  final r = t.renderObject<RenderParagraph>(_title());
  final painter = TextPainter(
    text: r.text,
    textDirection: r.textDirection,
    textScaler: r.textScaler,
    locale: r.locale,
    maxLines: 1,
  )..layout();
  try {
    final boxes = r.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: 4),
    );
    // Selection boxes follow the typography's ascent/descent and may exceed
    // its constrained render height even while the actual glyph ink fits.
    // Do not mistake a typographic overhang for a clipped displayed label.
    debugPrint(
      'RESPONSIVE_BRAND_BOXES size=${r.size} exceed=${r.didExceedMaxLines} boxes=$boxes',
    );
    expect(boxes, isNotEmpty);
    return (r.size.width, painter.width, r.didExceedMaxLines);
  } finally {
    painter.dispose();
  }
}

// Actual Flutter-engine visible text ink must fit *inside the real 48dp
// header*. Independent of a font's typographical selection boxes or ellipsis.
void _expectTitleInkFits(WidgetTester t, AdvancedShot raster) {
  final header = t.getRect(_header());
  final text = t.getRect(_title());
  final background = CampusPalette.of(
    t.element(_title()),
  ).background.computeLuminance();
  var pixels = 0;
  var top = header.bottom.floor();
  var bottom = header.top.ceil();
  for (var y = header.top.ceil(); y < header.bottom.floor(); y++) {
    for (var x = text.left.ceil(); x < text.right.floor(); x++) {
      if ((raster.lumaOf(Offset(x.toDouble(), y.toDouble())) - background)
              .abs() >
          .5) {
        pixels++;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
  }
  debugPrint(
    'RESPONSIVE_BRAND_INK pixels=$pixels top=$top bottom=$bottom header=$header',
  );
  expect(pixels, greaterThan(100));
  expect(top, greaterThan(header.top + .5));
  expect(bottom, lessThan(header.bottom - 1));
}

void _expectRealHit(WidgetTester t, Finder finder) {
  expect(finder.hitTestable(), findsOneWidget);
  final r = t.getRect(finder);
  expect(r.width, greaterThanOrEqualTo(48 - 1e-6));
  expect(r.height, greaterThanOrEqualTo(48 - 1e-6));
}

Future<void> _actualAppearanceEntry(
  WidgetTester t, {
  required bool relocated,
  Future<void> Function(String name)? drawerShot,
}) async {
  if (!relocated) {
    expect(_palette().hitTestable(), findsOneWidget);
    await t.tap(_palette());
    await qaSettle(t);
  } else {
    expect(_palette(), findsNothing);
    await t.tap(_avatar());
    await qaSettle(t);
    final drawer = find.byType(Drawer).hitTestable();
    expect(drawer, findsOneWidget);
    final entry = find.descendant(
      of: drawer,
      matching: find.byKey(const Key('drawer-customize')),
    );
    _expectRealHit(t, entry);
    expect(t.widget<IconButton>(entry).tooltip, '自定义外观');
    if (drawerShot != null) await drawerShot('drawer-direct-customize');
    final press = await t.startGesture(t.getCenter(entry));
    await t.pump(const Duration(milliseconds: 60));
    expect(entry.hitTestable(), findsOneWidget);
    if (drawerShot != null) await drawerShot('drawer-customize-held');
    await press.up();
    await t.pump();
    if (drawerShot != null) await drawerShot('drawer-customize-release');
    await qaSettle(t);
  }
  expect(find.byType(AppearanceSettingsPage), findsOneWidget);
}

Future<void> _back(WidgetTester t) async {
  // Real platform's Back callback.
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  await t.binding.handlePopRoute();
  await qaSettle(t);
}

void main() {
  final scenes = _before
      ? [(true, false, false)]
      : [(false, false, false), (true, true, false), (true, false, true)];
  for (final (narrow, reduced, login) in scenes) {
    final tag = narrow
        ? reduced
              ? 'narrow-reduced'
              : login
              ? 'narrow-login'
              : 'narrow'
        : 'ordinary';
    testWidgets(
      'actual home full brand and accessible appearance $tag ${_before ? 'diagnostic' : 'corrected'}',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: reduced);
        await advancedCjk(t);
        final sem = t.ensureSemantics();
        const local = MethodChannel('campus.local');
        final m =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        m.setMockMethodCallHandler(
          local,
          (c) async => c.method == 'read' ? '{}' : null,
        );
        addTearDown(() => m.setMockMethodCallHandler(local, null));
        final store = ForumStore();
        await t.runAsync(store.load);
        final appearance = AppearanceController.memory(
          initialDark: narrow,
          welcomePending: false,
        );
        if (login) appearance.prepareOfflineLogin();
        final root = GlobalKey();
        Future<AdvancedShot> shot(String n) =>
            advancedShot(t, root, name: '$tag-$n');
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          if (login) {
            await shot('login-before');
            final loginAction = find.byKey(const Key('local-login'));
            // Large text legitimately needs the existing scrollable login.
            // Reach the actual action; never tap outside the real viewport.
            if (loginAction.hitTestable().evaluate().isEmpty) {
              final scroll = find.byType(Scrollable).hitTestable().first;
              for (
                var i = 0;
                i < 8 && loginAction.hitTestable().evaluate().isEmpty;
                i++
              ) {
                await t.dragFrom(t.getCenter(scroll), const Offset(0, -160));
                await qaSettle(t);
              }
            }
            expect(loginAction.hitTestable(), findsOneWidget);
            final logo = find.byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is RdfzMarkPainter,
            );
            final bounds =
                Offset.zero & (t.view.physicalSize / t.view.devicePixelRatio);
            final visibleOrigin =
                logo.evaluate().isNotEmpty &&
                bounds.contains(t.getRect(logo.first).topLeft) &&
                bounds.contains(t.getRect(logo.first).bottomRight);
            await shot('login-action-visible');
            await t.tap(loginAction.hitTestable());
            await t.pump();
            expect(find.byType(HomeShell), findsOneWidget);
            final destination = find.byKey(const Key('home-animated-mark'));
            final realMark = t.element(destination);
            final flight = find.byKey(const Key('offline-brand-flight'));
            var frames = 0;
            for (var i = 1; i <= 38; i++) {
              await t.pump(const Duration(microseconds: 8333));
              expect(t.takeException(), isNull);
              if (flight.evaluate().isNotEmpty) {
                final dynamic painter = t.widget<CustomPaint>(flight).painter!;
                final Rect painted = painter.paintedRect as Rect;
                final title = find.byKey(const Key('offline-brand-title'));
                expect(title, findsOneWidget);
                if (painted.right > t.getRect(title).left - 2)
                  expect(t.widget<Opacity>(title).opacity, 0);
                frames++;
              }
              if (i == 4 || i == 16 || i == 32)
                await shot('login-flight-${i.toString().padLeft(2, '0')}');
            }
            await qaSettle(t);
            expect(t.element(destination), same(realMark));
            // If the source mark scrolled away, there is genuinely no shared
            // origin. Do not invent a flight or delay the successful entry.
            if (visibleOrigin) {
              expect(frames, greaterThan(0));
            } else {
              expect(frames, 0);
            }
            debugPrint(
              'RESPONSIVE_BRAND_LOGIN visibleOrigin=$visibleOrigin actualFlightSamples=$frames',
            );
          }
          final home = t.element(find.byType(HomeShell));
          expect(_title(), findsOneWidget);
          final measure = _measure(t);
          for (final f in [_mark(), _search(), _avatar()]) {
            _expectRealHit(t, f);
          }
          final initialRaster = await shot('home-initial');
          debugPrint(
            'RESPONSIVE_BRAND $tag width=${measure.$1} natural=${measure.$2} clipped=${measure.$3} paletteInHeader=${_palette().evaluate().isNotEmpty}',
          );
          if (_before) {
            expect(narrow, isTrue);
            expect(
              measure.$3,
              isTrue,
              reason:
                  'actual maxLines ellipsis/clipped four-character identity',
            );
            expect(_palette().hitTestable(), findsOneWidget);
          } else {
            expect(measure.$3, isFalse);
            expect(measure.$1, greaterThanOrEqualTo(measure.$2 - .01));
            _expectTitleInkFits(t, initialRaster);
            await _actualAppearanceEntry(
              t,
              relocated: narrow,
              drawerShot: (name) async {
                await shot(name);
              },
            );
            await shot('appearance-real-route');
            if (narrow) {
              final choice = find.byKey(const Key('appearance-mode-light'));
              if (choice.evaluate().isEmpty) {
                final list = find.byType(ListView).hitTestable().last;
                await t.scrollUntilVisible(
                  choice,
                  100,
                  scrollable: find
                      .descendant(of: list, matching: find.byType(Scrollable))
                      .first,
                  maxScrolls: 20,
                );
              }
              await t.ensureVisible(choice);
              await qaSettle(t);
              await t.tap(choice.hitTestable());
              await qaSettle(t);
              expect(appearance.mode, CampusAppearanceMode.light);
            }
            await _back(t);
            expect(t.element(find.byType(HomeShell)), same(home));
            expect(_measure(t).$3, isFalse);
            if (narrow)
              expect(
                CampusPalette.of(t.element(_title())).background,
                Colors.white,
              );
            await shot('home-after-appearance');
            if (!narrow) {
              // The unrestricted drawer remains the original shape and never
              // repeats the already visible toolbar's appearance shortcut.
              await t.tap(_avatar());
              await qaSettle(t);
              expect(find.byType(Drawer).hitTestable(), findsOneWidget);
              expect(find.byKey(const Key('drawer-customize')), findsNothing);
              await shot('ordinary-drawer-unchanged');
              await _back(t);
              expect(_palette().hitTestable(), findsOneWidget);
            }
            // Direct real Search and platform Back remain available and do not
            // move the school mark or title into a second layout/route.
            final markBounds = t.getRect(_mark());
            final state = t.state<HomeShellState>(find.byType(HomeShell));
            await t.tap(_search());
            await t.pump();
            expect(state.index, HomeShell.search);
            await t.pump(const Duration(milliseconds: 16));
            // Reverse during the existing arrival, rather than waiting for a
            // decorative transition to finish before a genuine Back action.
            await _back(t);
            expect(state.index, HomeShell.home);
            expectSameRect(markBounds, t.getRect(_mark()));
            expect(_measure(t).$3, isFalse);
            if (narrow) {
              // Actual live window/text-scale change, same home retained.
              t.view.physicalSize = const Size(792, 1760);
              t.platformDispatcher.textScaleFactorTestValue = 1;
              await qaSettle(t);
              expect(t.element(find.byType(HomeShell)), same(home));
              expect(_measure(t).$3, isFalse);
              expect(_palette().hitTestable(), findsOneWidget);
              await shot('live-wider-restores-shortcut');
              t.view.physicalSize = const Size(640, 1440);
              t.platformDispatcher.textScaleFactorTestValue = 2;
              await qaSettle(t);
              expect(t.element(find.byType(HomeShell)), same(home));
              expect(_measure(t).$3, isFalse);
              expect(_palette(), findsNothing);
              await shot('live-narrow-complete-brand');
            }
          }
          expect(t.takeException(), isNull);
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          sem.dispose();
          appearance.dispose();
          store.dispose();
        }
      },
    );
  }
}

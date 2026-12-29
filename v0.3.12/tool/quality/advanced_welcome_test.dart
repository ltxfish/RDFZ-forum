// This opt-in Flutter widget test lives in tool/quality, not test/.
// ignore_for_file: invalid_use_of_visible_for_testing_member
// Independent integration acceptance of the REAL first-run app, not a mock
// page sequence. Actual test-engine snapshots are not Android display FPS.
import 'package:tweaxy/onboarding/campus_sign_in.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/theme_reveal.dart';
import 'advanced_test_support.dart';

class _Memory {
  Map<String, Object?>? appearance;
  final writes = <Map<String, Object?>>[];
  String posts = '{"schema":1,"saved":["s1"],"replies":[]}';
  int forumWrites = 0;
  void install(WidgetTester t) {
    const channel = MethodChannel('campus.local');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(channel, (c) async {
      switch (c.method) {
        case 'readAppearance':
          return appearance;
        case 'writeAppearance':
          appearance = Map<String, Object?>.from(c.arguments as Map);
          writes.add(Map.of(appearance!));
          return null;
        case 'read':
          return posts;
        case 'save':
          forumWrites++;
          posts = c.arguments as String;
          return null;
        default:
          return null;
      }
    });
    addTearDown(() => m.setMockMethodCallHandler(channel, null));
  }
}

Finder get _welcome => find.byKey(const ValueKey('campus-welcome'));
Finder get _cta => find.byKey(const ValueKey('welcome-complete')).hitTestable();
Finder get _skip => find.byKey(const ValueKey('welcome-skip')).hitTestable();
Finder _theme() => find
    .byWidgetPredicate(
      (w) =>
          w.key == const ValueKey('welcome-theme') ||
          w.key == const ValueKey('welcome-theme-toggle') ||
          (w is Semantics &&
              w.properties.button == true &&
              ((w.properties.label ?? '').contains('切换主题') ||
                  (w.properties.label ?? '').contains('切换到浅色') ||
                  (w.properties.label ?? '').contains('切换到深色'))),
    )
    .hitTestable()
    .first;
Finder get _pager => find
    .descendant(of: _welcome, matching: find.byType(PageView))
    .hitTestable()
    .first;
double _page(WidgetTester t) {
  final w = t.widget<PageView>(_pager);
  expect(
    w.controller,
    isNotNull,
    reason: 'welcome exposes real paging controller',
  );
  return w.controller!.page!;
}

// Read a public test probe on the real root host. This deliberately does not
// mock ThemeRevealHost or mutate its state to simulate a transition.
ThemeRevealHostState _reveal(WidgetTester t) =>
    t.state<ThemeRevealHostState>(find.byType(ThemeRevealHost).first);
Future<void> _awaitReveal(WidgetTester t) async {
  for (var i = 0; i < 30; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 8)),
    );
    await t.pump(const Duration(milliseconds: 8));
    final h = _reveal(t);
    if (h.hasReveal == true &&
        h.revealProgress > 0.03 &&
        h.revealProgress < 0.93)
      return;
  }
  fail(
    'Expected the actual in-flight reveal, not an instant whole-page transition.',
  );
}

// Bright fraction on a coarse grid across all surfaces. Artwork occupies
// little area, so endpoints differ strongly; a mixed frame is independently
// required during spatial reveal (not just an animation controller tick).
double _bright(AdvancedShot s) {
  var light = 0, total = 0;
  for (int y = 90; y < s.height - 100; y += 12)
    for (int x = 12; x < s.width - 12; x += 12) {
      total++;
      if (s.lumaOf(Offset(x.toDouble(), y.toDouble())) > .60) light++;
    }
  return light / total;
}

Future<void> _startup(
  WidgetTester t,
  GlobalKey boundary,
  ForumStore s,
  AppearanceController appearance,
) async {
  await t.runAsync(() async {
    await s.load();
    await appearance.load();
  });
  expect(s.loadError, isNull);
  await t.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: ForumApp(store: s, appearance: appearance),
    ),
  );
  await t.pump();
  await qaPumpSpan(t, const Duration(milliseconds: 1550));
}

Future<void> _drain(WidgetTester t, AppearanceController a) async {
  bool done = false;
  unawaited(
    a.settled.then<void>((_) {
      done = true;
    }),
  );
  for (int i = 0; i < 60 && !done; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await t.pump();
  }
  expect(
    done,
    isTrue,
    reason: 'preferences completed their isolated write queue',
  );
}

void main() {
  testWidgets(
    'actual welcome: reversible swipe, fixed CTA, anchored theme reveal, retry and persisted skip',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final mem = _Memory();
      mem.install(t);
      final s = ForumStore();
      final a = AppearanceController(initialDark: true);
      final boundary = GlobalKey();
      await _startup(t, boundary, s, a);
      expect(_welcome, findsOneWidget);
      expect(_cta, findsOneWidget);
      expect(_skip, findsOneWidget);
      expect(a.welcomePending, isTrue);
      expect(a.isDark, isTrue);
      final cta0 = t.getRect(_cta);
      expect(cta0.height, greaterThanOrEqualTo(48));
      final page0 = _page(t);
      expect(page0, closeTo(0, .01));
      final shot0 = await advancedShot(t, boundary, name: 'welcome-00-dark');
      final g = await t.startGesture(t.getCenter(_pager));
      for (int i = 0; i < 6; i++) {
        await g.moveBy(const Offset(-20, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(_page(t), greaterThan(page0 + .07));
      expectSameRect(
        cta0,
        t.getRect(_cta),
        reason: 'CTA anchored while page is held at fractional progress',
      );
      final mid = await advancedShot(
        t,
        boundary,
        name: 'welcome-01-held-swipe',
      );
      expect(
        shot0.changedIn(mid, Rect.fromLTWH(20, 100, shot0.width - 40, 280)),
        greaterThan(300),
        reason: 'actual illustration/content pixels move during a held gesture',
      );
      for (int i = 0; i < 6; i++) {
        await g.moveBy(const Offset(20, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      await qaPumpSpan(t, const Duration(milliseconds: 160));
      await g.up();
      await qaPumpSpan(t, const Duration(milliseconds: 500));
      expect(
        _page(t),
        closeTo(page0, .03),
        reason: 'reverse a short held gesture without changing page',
      );
      expectSameRect(cta0, t.getRect(_cta));
      final forward = await t.startGesture(t.getCenter(_pager));
      for (int i = 0; i < 13; i++) {
        await forward.moveBy(const Offset(-23, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      await forward.up();
      await qaPumpSpan(t, const Duration(milliseconds: 550));
      expect(_page(t), closeTo(page0 + 1, .06));
      expectSameRect(cta0, t.getRect(_cta));
      await advancedShot(t, boundary, name: 'welcome-02-next');
      final currentPage = _page(t);
      final origin = t.getCenter(_theme());
      final beforeTheme = await advancedShot(t, boundary);
      await t.tap(_theme());
      await t.pump();
      await _awaitReveal(t);
      final reveal = _reveal(t);
      final reported = reveal.revealOrigin;
      final hostBox = t.renderObject<RenderBox>(
        find.byType(ThemeRevealHost).first,
      );
      final expectedOrigin = hostBox.globalToLocal(origin);
      expect(
        (reported - expectedOrigin).distance,
        lessThan(4),
        reason: 'reveal rooted in actual touched theme control',
      );
      await qaPumpSpan(t, const Duration(milliseconds: 95));
      final mixed = await advancedShot(t, boundary, name: 'welcome-03-reveal');
      expectSameRect(
        cta0,
        t.getRect(_cta),
        reason: 'theme transition does not move CTA',
      );
      await qaPumpSpan(t, const Duration(milliseconds: 700));
      expect(a.isDark, isFalse);
      expect(_reveal(t).hasReveal, isFalse);
      expect(_page(t), closeTo(currentPage, .03));
      final light = await advancedShot(t, boundary, name: 'welcome-04-light');
      expect(
        _bright(light),
        greaterThan(_bright(beforeTheme) + .45),
        reason: 'actual dark/light surface changed',
      );
      expect(
        _bright(mixed),
        inExclusiveRange(_bright(beforeTheme) + .005, _bright(light) - .005),
        reason:
            'actual partially revealed spatial frame, not an instant theme jump',
      );
      // Quick reverse the transition before it settles, keeping the same page.
      await t.tap(_theme());
      await t.pump();
      await _awaitReveal(t);
      await t.tap(_theme());
      await t.pump();
      await qaPumpSpan(t, const Duration(milliseconds: 850));
      expect(
        a.isDark,
        isFalse,
        reason: 'latest theme request wins after an in-flight reversal',
      );
      expect(_reveal(t).hasReveal, isFalse);
      expect(_page(t), closeTo(currentPage, .05));
      expectSameRect(cta0, t.getRect(_cta));
      // Skip is a real completion path, not a synthetic forced page change.
      await t.tap(_skip);
      await qaPumpSpan(t, const Duration(milliseconds: 660));
      await qaSettle(t);
      expect(_welcome, findsNothing);
      expect(find.byType(CampusSignInPage), findsOneWidget);
      expect(find.byType(HomeShell), findsNothing);
      expect(a.welcomePending, isTrue);
      final local = find.byKey(const ValueKey('campus-sign-in-local'));
      await t.ensureVisible(local);
      expect(local.hitTestable(), findsOneWidget);
      await t.tap(local);
      await qaSettle(t);
      expect(find.byType(CampusSignInPage), findsNothing);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(a.welcomePending, isFalse);
      await _drain(t, a);
      expect(mem.appearance?['welcomeDone'], isTrue);
      expect(mem.appearance?['dark'], isFalse);
      expect(
        mem.forumWrites,
        0,
        reason: 'appearance changes must not save forum records',
      );
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      a.dispose();
      s.dispose();
      final reloaded = AppearanceController();
      final fresh = ForumStore();
      await _startup(t, boundary, fresh, reloaded);
      await qaSettle(t);
      expect(reloaded.welcomePending, isFalse);
      expect(reloaded.isDark, isFalse);
      expect(_welcome, findsNothing);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(
        Theme.of(t.element(find.byType(HomeShell))).brightness,
        Brightness.light,
      );
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      reloaded.dispose();
      fresh.dispose();
    },
  );

  testWidgets(
    '320dp/200%, reduced motion, theme and direct completion keep the actual welcome usable',
    (t) async {
      advancedViewport(t, narrow: true, reduced: true);
      await advancedCjk(t);
      final mem = _Memory();
      mem.install(t);
      final s = ForumStore();
      final a = AppearanceController(initialDark: true);
      final boundary = GlobalKey();
      await _startup(t, boundary, s, a);
      expect(_welcome, findsOneWidget);
      expect(_cta, findsOneWidget);
      expect(_skip, findsOneWidget);
      final viewport = const Rect.fromLTWH(0, 24, 320, 680);
      final cta = t.getRect(_cta);
      expect(cta.top, greaterThanOrEqualTo(viewport.top));
      expect(cta.bottom, lessThanOrEqualTo(viewport.bottom));
      expect(cta.height, greaterThanOrEqualTo(48));
      await advancedShot(t, boundary, name: 'welcome-320-reduced');
      await t.tap(_theme());
      await t.pump();
      await qaPumpSpan(t, const Duration(milliseconds: 80));
      expect(a.isDark, isFalse);
      expect(
        _reveal(t).hasReveal,
        isFalse,
        reason: 'reduced motion must suppress decorative reveal',
      );
      expect(_cta, findsOneWidget);
      await t.tap(find.byKey(const ValueKey('welcome-dot-1')));
      await t.pump();
      expect(_page(t), closeTo(1, .01));
      expect(t.getRect(_cta).bottom, lessThanOrEqualTo(viewport.bottom));
      await t.tap(_cta);
      await qaPumpSpan(t, const Duration(milliseconds: 360));
      await qaSettle(t);
      expect(_welcome, findsNothing);
      expect(find.byType(CampusSignInPage), findsOneWidget);
      expect(find.byType(HomeShell), findsNothing);
      expect(a.welcomePending, isTrue);
      final local = find.byKey(const ValueKey('campus-sign-in-local'));
      await t.ensureVisible(local);
      expect(local.hitTestable(), findsOneWidget);
      await t.tap(local);
      await qaSettle(t);
      expect(find.byType(CampusSignInPage), findsNothing);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(a.welcomePending, isFalse);
      await _drain(t, a);
      expect(mem.appearance?['welcomeDone'], isTrue);
      expect(mem.appearance?['dark'], isFalse);
      expect(mem.forumWrites, 0);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      a.dispose();
      s.dispose();
    },
  );
}

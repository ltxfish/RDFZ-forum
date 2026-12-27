// Real app integration regression: a failed durable write must never cover
// another action. Android keyboard insets are simulated window metrics; the
// screenshots and hit tests use the actual Flutter widget tree.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/pages/groups_bookmarks.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/splash/splash_reveal.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';

import 'advanced_test_support.dart';

Finder get warning => find.byKey(const ValueKey('save-error-region'));
Finder get retry =>
    find.byKey(const ValueKey('save-error-retry')).hitTestable();
Finder get toolbarSearch => find
    .descendant(of: find.byType(XHomeHeader), matching: find.byTooltip('搜索'))
    .hitTestable();
Finder get searchEditor => find.byKey(const Key('search-editor')).hitTestable();
Finder get searchField =>
    find.byKey(const Key('search-live-field')).hitTestable();
Finder get splash => find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is SplashRevealPainter,
);

class _Local {
  bool failWrites = false;
  int attempts = 0;
  String raw = '{"schema":1,"saved":["s1"],"replies":[]}';

  void mock() {
    const c = MethodChannel('campus.local');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(c, (call) async {
      switch (call.method) {
        case 'read':
          return raw;
        case 'save':
          attempts++;
          if (failWrites) throw PlatformException(code: 'test-durable-write');
          raw = call.arguments as String;
          return null;
        default:
          return null;
      }
    });
    addTearDown(() => m.setMockMethodCallHandler(c, null));
  }
}

Future<void> _settle(WidgetTester t) async {
  await qaSettle(t);
  await t.runAsync(() async {
    for (final e in find.byType(Image).evaluate().toList()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await t.pump();
}

// A route may stop animating before its pending durable platform write
// settles. Pump real event-loop work, not a guessed animation or fake state.
Future<void> _waitFor(
  WidgetTester t,
  bool Function() ready,
  String reason,
) async {
  for (int n = 0; n < 35 && !ready(); n++) {
    await t.pump(const Duration(milliseconds: 16));
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 12));
    });
  }
  await t.pump();
  expect(ready(), isTrue, reason: reason);
}

Future<void> _dispose(
  WidgetTester t,
  ForumStore s,
  AppearanceController a,
) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump();
  s.dispose();
  a.dispose();
}

void main() {
  testWidgets(
    'real failed group deletion retains warning, then home toolbar search, live IME and retry all work immediately',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final local = _Local()..mock();
      final s = ForumStore();
      await t.runAsync(s.load);
      late Group group;
      await t.runAsync(() async {
        group = s.createGroup('验收小组');
        await s.lastSave;
      });
      final a = AppearanceController.memory(initialDark: false);
      final boundary = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ForumApp(store: s, appearance: a),
        ),
      );
      await _settle(t);
      expect(warning, findsNothing);
      expect(toolbarSearch, findsOneWidget);
      final normalTop = t.getRect(toolbarSearch).top;
      final shell = t.state<HomeShellState>(find.byType(HomeShell));
      final nav = Navigator.of(t.element(find.byType(HomeShell)));
      unawaited(
        nav.pushNamed(AppRoutes.groupEdit, arguments: GroupArgs(group.id)),
      );
      await _settle(t);
      expect(find.byType(GroupEditor), findsOneWidget);
      final delete = find.text('删除').last;
      await t.ensureVisible(delete);
      await qaSettle(t);
      local.failWrites = true;
      await t.tap(delete);
      await qaSettle(t);
      expect(find.text('确认删除？'), findsOneWidget);
      await t.tap(find.text('删除').hitTestable().last);
      await _waitFor(
        t,
        () => s.saveError != null && s.groups.any((g) => g.id == group.id),
        'wait for actual rejected write and rollback, independent of route animation',
      );
      await qaSettle(t);
      expect(find.byType(GroupEditor), findsOneWidget);
      expect(s.groups.any((g) => g.id == group.id), isTrue);
      final message = s.saveError;
      expect(message, isNotNull);
      expect(warning, findsOneWidget);
      expect(find.text(message!), findsOneWidget);
      expect(retry, findsOneWidget);
      final beforeRetry = local.attempts;
      // Failed retry keeps the real persistent warning (not a brief toast).
      await t.tap(retry);
      await _waitFor(
        t,
        () => local.attempts > beforeRetry,
        'real retry reaches local persistence channel',
      );
      var retryFinished = false;
      unawaited(s.lastSave.then((_) => retryFinished = true));
      await _waitFor(
        t,
        () => retryFinished,
        'failed retry write actually settles',
      );
      await qaSettle(t);
      expect(local.attempts, greaterThan(beforeRetry));
      expect(s.saveError, message);
      expect(warning, findsOneWidget);

      // Do not clear the error through an artificial store mutation. Return
      // through the actual Navigator while the failed durable warning remains.
      await nav.maybePop();
      await _settle(t);
      expect(t.state<HomeShellState>(find.byType(HomeShell)), same(shell));
      expect(warning, findsOneWidget);
      expect(
        toolbarSearch,
        findsOneWidget,
        reason: 'persistent banner must not hit-test over the toolbar',
      );
      expect(t.getRect(toolbarSearch).top, greaterThan(normalTop));
      expect(
        t.getRect(toolbarSearch).top,
        greaterThanOrEqualTo(t.getRect(warning).bottom - .8),
      );
      expect(
        MediaQuery.paddingOf(t.element(find.byType(HomeShell))).top,
        0,
        reason: 'top safe inset already consumed by warning',
      );
      await advancedShot(t, boundary, name: 'save-error-01-toolbar-hit');
      // The old Stack Positioned banner hit-tested on top of this control.
      await t.tap(toolbarSearch);
      await _settle(t);
      expect(shell.index, HomeShell.search);
      expect(find.byType(XSearchPage), findsOneWidget);
      expect(warning, findsOneWidget);
      await t.tap(searchField);
      await qaSettle(t);
      expect(searchEditor, findsOneWidget);
      await t.enterText(searchEditor, '校园');
      await t.pump();
      t.view.viewInsets = const FakeViewPadding(bottom: 440);
      t.view.padding = const FakeViewPadding(top: 48);
      await t.pump();
      await qaSettle(t);
      final editor = t.element(searchEditor);
      // The real search route now owns a MotionTextField around the SDK
      // TextField. Observe the native editor/controller, not an obsolete
      // widget-type cast of the same route key.
      final native = find.descendant(
        of: searchEditor,
        matching: find.byType(TextField),
      );
      expect(native, findsOneWidget);
      final nativeEditor = t.element(native);
      final controller = t.widget<TextField>(native).controller!;
      final motion = t.widget<MotionTextField>(searchEditor);
      expect(controller, same(motion.controller));
      expect(t.widget<TextField>(native).focusNode, same(motion.focusNode));
      expect(motion.focusNode.hasFocus, isTrue);
      expect(controller.text, '校园');
      expect(
        MediaQuery.viewInsetsOf(t.element(find.byType(HomeShell))).bottom,
        220,
      );
      expect(MediaQuery.paddingOf(t.element(find.byType(HomeShell))).top, 0);
      expect(
        retry,
        findsOneWidget,
        reason: 'retry remains reachable with real IME inset',
      );
      expect(s.saveError, message);
      await advancedShot(t, boundary, name: 'save-error-02-ime-retained');

      local.failWrites = false;
      final beforeSuccess = local.attempts;
      await t.tap(retry);
      await _waitFor(
        t,
        () => s.saveError == null,
        'successful retry write must actually complete',
      );
      await qaSettle(t);
      expect(local.attempts, greaterThan(beforeSuccess));
      expect(s.saveError, isNull);
      expect(warning, findsNothing);
      expect(t.state<HomeShellState>(find.byType(HomeShell)), same(shell));
      expect(t.element(searchEditor), same(editor));
      expect(t.element(native), same(nativeEditor));
      expect(t.widget<TextField>(native).controller, same(controller));
      expect(t.widget<MotionTextField>(searchEditor).controller, same(controller));
      expect(controller.text, '校园');
      expect(
        MediaQuery.paddingOf(t.element(find.byType(HomeShell))).top,
        24,
        reason: 'real top inset returned once warning resolves',
      );
      expect(
        MediaQuery.viewInsetsOf(t.element(find.byType(HomeShell))).bottom,
        220,
      );
      t.view.viewInsets = const FakeViewPadding();
      t.view.padding = const FakeViewPadding(top: 48, bottom: 32);
      await qaSettle(t);
      await advancedShot(t, boundary, name: 'save-error-03-retry-recovered');
      await _dispose(t, s, a);
    },
  );

  testWidgets(
    '320dp 200 percent type with reduced motion: storage error reserves its own height and toolbar remains reachable',
    (t) async {
      advancedViewport(t, narrow: true, reduced: true);
      await advancedCjk(t);
      final local = _Local()..mock();
      final s = ForumStore();
      await t.runAsync(s.load);
      final a = AppearanceController.memory(initialDark: true);
      final boundary = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ForumApp(store: s, appearance: a),
        ),
      );
      await _settle(t);
      local.failWrites = true;
      expect(await t.runAsync(s.save), isFalse);
      await qaSettle(t);
      expect(warning, findsOneWidget);
      expect(retry, findsOneWidget);
      expect(toolbarSearch, findsOneWidget);
      expect(
        t.getRect(toolbarSearch).top,
        greaterThanOrEqualTo(t.getRect(warning).bottom - .8),
      );
      expect(t.takeException(), isNull);
      await advancedShot(t, boundary, name: 'save-error-04-narrow-reduced');
      await t.tap(toolbarSearch);
      await qaSettle(t);
      expect(find.byType(XSearchPage), findsOneWidget);
      expect(s.saveError, isNotNull);
      local.failWrites = false;
      await t.tap(retry);
      await _waitFor(
        t,
        () => s.saveError == null,
        'successful reduced-motion retry actually settles',
      );
      await qaSettle(t);
      expect(warning, findsNothing);
      expect(find.byType(XSearchPage), findsOneWidget);
      await _dispose(t, s, a);
    },
  );

  testWidgets(
    'preexisting storage warning never punches through native matching first frame',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final local = _Local()..mock();
      final s = ForumStore();
      await t.runAsync(s.load);
      local.failWrites = true;
      expect(await t.runAsync(s.save), isFalse);
      final a = AppearanceController.memory(initialDark: false);
      final boundary = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ForumApp(store: s, appearance: a, nativeLaunch: true),
        ),
      );
      expect(splash, findsOneWidget);
      expect(warning, findsNothing);
      final first = await advancedShot(
        t,
        boundary,
        name: 'save-error-05-native-first',
      );
      expect(first.at(const Offset(4, 100)), Colors.black);
      await _settle(t);
      expect(splash, findsNothing);
      expect(warning, findsOneWidget);
      expect(toolbarSearch, findsOneWidget);
      expect(s.saveError, isNotNull);
      await _dispose(t, s, a);
    },
  );
}

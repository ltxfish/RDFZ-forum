// Actual integrated ForumApp verification. Test window insets are injected
// platform metrics, not Android keyboard pixels or physical FPS.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/pages/groups_bookmarks.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'advanced_test_support.dart';

bool _fontsLoaded = false;
Future<void> _fonts(WidgetTester t) async {
  if (_fontsLoaded || Platform.environment['RDFZ_ADVANCED_QA_DIR'] == null)
    return;
  final dir = Platform.environment['CJK_FONT_DIR'];
  final sdk = Platform.environment['FLUTTER_ROOT'];
  if (dir == null || sdk == null)
    fail('Screenshots require known CJK fonts and SDK.');
  await t.runAsync(() async {
    final regular = ByteData.sublistView(
      File('$dir/NotoSansSC-Regular.otf').readAsBytesSync(),
    );
    final bold = ByteData.sublistView(
      File('$dir/NotoSansSC-Bold.otf').readAsBytesSync(),
    );
    for (final family in ['Roboto', 'FlutterTest']) {
      await (FontLoader(family)
            ..addFont(Future.value(regular))
            ..addFont(Future.value(bold)))
          .load();
    }
    final material = File(
      '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (material.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(
            Future.value(ByteData.sublistView(material.readAsBytesSync())),
          ))
          .load();
    }
  });
  _fontsLoaded = true;
}

class _Harness {
  _Harness(this.store, this.a, this.boundary);
  final ForumStore store;
  final AppearanceController a;
  final GlobalKey boundary;
  bool failSave = false;
  static Future<_Harness> mount(
    WidgetTester t, {
    bool narrow = false,
    bool reduced = false,
    bool dark = false,
  }) async {
    advancedViewport(t, narrow: narrow, reduced: reduced);
    await _fonts(t);
    const c = MethodChannel('campus.local');
    final ms =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final store = ForumStore(),
        a = AppearanceController.memory(
          initialDark: dark,
          welcomePending: false,
        );
    final k = GlobalKey(), h = _Harness(store, a, k);
    ms.setMockMethodCallHandler(c, (call) async {
      if (call.method == 'read') return '{}';
      if (call.method == 'save' && h.failSave)
        throw PlatformException(code: 'test-write-failed');
      return null;
    });
    addTearDown(() => ms.setMockMethodCallHandler(c, null));
    await t.runAsync(store.load);
    await t.pumpWidget(
      RepaintBoundary(
        key: k,
        child: ForumApp(store: store, appearance: a),
      ),
    );
    await qaSettle(t);
    return h;
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] == null) return;
    await t.pump();
    await advancedShot(t, boundary, name: name);
  }

  Future<void> dispose(WidgetTester t) async {
    t.view.viewInsets = const FakeViewPadding();
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    a.dispose();
    store.dispose();
  }
}

Finder _nav(String label) => qaSemanticButton(label).last;
Finder _motion() => find.byKey(const Key('search-editor'));
Finder _editor() => find
    .descendant(of: _motion(), matching: find.byType(TextField))
    .hitTestable();
Finder _field() =>
    find.byKey(const Key('search-live-field')).hitTestable().first;
Finder _recent(String text) =>
    find.byKey(ValueKey('search-recent-$text')).hitTestable();
ShellNavMotion _state(WidgetTester t) =>
    t.widget<ShellNavMotion>(find.byType(ShellNavMotion));
NavigatorState _navState(WidgetTester t) =>
    Navigator.of(t.element(find.byType(HomeShell)));
Future<void> _openSearch(WidgetTester t) async {
  await t.tap(_nav('搜索'));
  await qaSettle(t);
}

Future<void> _type(WidgetTester t) async {
  await t.tap(_field());
  await qaSettle(t);
}

Future<void> _submit(WidgetTester t, String q) async {
  await t.enterText(_editor(), q);
  await t.testTextInput.receiveAction(TextInputAction.search);
  t.view.viewInsets = const FakeViewPadding();
  await qaSettle(t);
}

Future<void> _back(WidgetTester t) async {
  await t.tap(qaSemanticButton('返回').first);
  await qaSettle(t);
}

Future<void> _seedHistory(WidgetTester t, List<String> terms) async {
  for (final term in terms) {
    await _type(t);
    await _submit(t, term);
    await _back(t);
  }
  await _type(t);
}

void main() {
  testWidgets(
    'actual single-line search: IME composition, moving committed caret, selection, native keyboard inset and root drawer/back',
    (t) async {
      final h = await _Harness.mount(t);
      await _openSearch(t);
      await _type(t);
      expect(_motion(), findsOneWidget);
      expect(_editor(), findsOneWidget);
      final state = t.state<MotionTextFieldState>(_motion());
      final native = t.widget<TextField>(_editor()),
          ctl = native.controller!,
          focus = native.focusNode!;
      expect(native.maxLines, 1);
      expect(native.textInputAction, TextInputAction.search);
      final w = t.getRect(_field()).width;
      expect(focus.hasFocus, isTrue);
      const composing = TextEditingValue(
        text: 'yue',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 0, end: 3),
      );
      t.testTextInput.updateEditingValue(composing);
      await t.pump();
      expect(ctl.value, composing);
      expect(state.isCaretMoving, isFalse);
      await h.shot(t, 'search-composition');
      const committed = TextEditingValue(
        text: '月',
        selection: TextSelection.collapsed(offset: 1),
      );
      t.testTextInput.updateEditingValue(committed);
      await qaSettle(t);
      expect(ctl.value, committed);
      expect(state.isCaretMoving, isFalse);
      const adjacent = TextEditingValue(
        text: '月亮',
        selection: TextSelection.collapsed(offset: 2),
      );
      t.testTextInput.updateEditingValue(adjacent);
      await t.pump();
      await t.pump(const Duration(milliseconds: 24));
      expect(ctl.value, adjacent);
      expect(state.isCaretMoving, isTrue);
      expect(state.paintedCaretRect, isNotNull);
      debugPrint(
        'SHELL_REVIEW: actual IME composition and adjacent caret verified',
      );
      await h.shot(t, 'search-caret-inflight');
      await qaSettle(t);
      expect(state.isCaretMoving, isFalse);
      const selected = TextEditingValue(
        text: '月亮',
        selection: TextSelection(baseOffset: 0, extentOffset: 1),
      );
      t.testTextInput.updateEditingValue(selected);
      await t.pump();
      expect(ctl.value, selected);
      debugPrint('SHELL_REVIEW: real noncollapsed selection preserved');
      expect(state.isCaretMoving, isFalse);
      final long = List.filled(20, '校园搜索').join();
      final longValue = TextEditingValue(
        text: long,
        selection: TextSelection.collapsed(offset: long.length),
      );
      t.testTextInput.updateEditingValue(longValue);
      await qaSettle(t);
      expect(ctl.value, longValue);
      expect(t.getRect(_field()).width, closeTo(w, 1));
      expect(_editor(), findsOneWidget);
      expect(focus.hasFocus, isTrue);
      t.view.viewInsets = const FakeViewPadding(bottom: 30);
      await t.pump();
      expect(_state(t).keyboardInset, 15);
      t.view.viewInsets = const FakeViewPadding(bottom: 440);
      await t.pump();
      expect(_state(t).keyboardInset, 220);
      expect(qaSemanticButton('首页'), findsNothing);
      debugPrint('SHELL_REVIEW: root nav follows actual injected window inset');
      await t.tap(find.byTooltip('清除搜索').hitTestable());
      await qaSettle(t);
      expect(ctl.text, isEmpty);
      expect(focus.hasFocus, isTrue);
      await _submit(t, '月亮');
      expect(find.textContaining('月亮特别亮').hitTestable(), findsWidgets);
      await _navState(t).maybePop();
      await qaSettle(t);
      expect(_state(t).selected, HomeShell.search);
      debugPrint('SHELL_REVIEW: search-first root back verified');
      expect(_motion(), findsNothing);
      expect(_field(), findsOneWidget);
      await t.tap(qaSemanticButton('打开个人菜单').first);
      await qaSettle(t);
      expect(find.byType(Drawer), findsOneWidget);
      await _navState(t).maybePop();
      await qaSettle(t);
      expect(_state(t).selected, HomeShell.search);
      expect(find.byType(Drawer).hitTestable(), findsNothing);
      expect(_field(), findsOneWidget);
      expect(t.takeException(), isNull);
      await h.dispose(t);
    },
  );

  testWidgets(
    'search receipts while real inset is active: swipe past feedback, one-operation undo, clear-all, no stale feedback after typing/return',
    (t) async {
      final h = await _Harness.mount(t);
      await _openSearch(t);
      await _seedHistory(t, ['月亮', '校园', '光影社']);
      t.view.viewInsets = const FakeViewPadding(bottom: 440);
      await t.pump();
      await qaSettle(t);
      expect(_state(t).keyboardInset, 220);
      expect(_recent('校园'), findsOneWidget);
      Finder remove(String q) => find
          .descendant(of: _recent(q), matching: find.byTooltip('删除'))
          .hitTestable();
      await t.tap(remove('校园'));
      await qaSettle(t);
      expect(_recent('校园'), findsNothing);
      final receipt = find.text('已删除搜索记录');
      expect(receipt, findsOneWidget);
      // The message lives below the editor, not above the keyboard or nav.
      expect(
        t.getRect(receipt).top,
        greaterThanOrEqualTo(t.getRect(_field()).bottom),
      );
      expect(_editor(), findsOneWidget);
      expect(qaSemanticButton('首页'), findsNothing);
      await h.shot(t, 'search-history-safe-receipt-ime');
      // Actual swipe must still reach the content while the old message is visible.
      await t.drag(_recent('月亮'), const Offset(-350, 0));
      await qaSettle(t);
      expect(_recent('月亮'), findsNothing);
      expect(find.text('撤销').hitTestable(), findsOneWidget);
      await t.tap(find.text('撤销').hitTestable());
      await qaSettle(t);
      expect(_recent('月亮'), findsOneWidget);
      expect(_recent('校园'), findsNothing);
      expect(receipt, findsNothing);
      await t.tap(find.byTooltip('清除全部').hitTestable());
      await qaSettle(t);
      expect(find.text('已清除搜索记录'), findsOneWidget);
      expect(_recent('月亮'), findsNothing);
      await t.tap(find.text('撤销').hitTestable());
      await qaSettle(t);
      expect(_recent('光影社'), findsOneWidget);
      expect(_recent('月亮'), findsOneWidget);
      expect(_recent('校园'), findsNothing);
      await t.tap(remove('光影社'));
      await qaSettle(t);
      expect(receipt, findsOneWidget);
      await t.enterText(_editor(), '新的搜索');
      await qaSettle(t);
      expect(receipt, findsNothing);
      expect(find.text('撤销'), findsNothing);
      await _submit(t, '月亮');
      await _back(t);
      await t.tap(_nav('首页'));
      await qaSettle(t);
      expect(find.text('撤销'), findsNothing);
      expect(
        find.byKey(const Key('nav-compose')).hitTestable().first,
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await h.dispose(t);
    },
  );

  testWidgets(
    'actual Settings/group routes: failed writes stay in context, successful reset top receipt does not cover compose',
    (t) async {
      final h = await _Harness.mount(t);
      final group = h.store.createGroup('测试读书会');
      await t.runAsync(() => h.store.lastSave);
      final nav = _navState(t);
      unawaited(
        nav.pushNamed(AppRoutes.groupEdit, arguments: GroupArgs(group.id)),
      );
      await qaSettle(t);
      expect(find.byType(GroupEditor), findsOneWidget);
      h.failSave = true;
      final delete = find.text('删除').hitTestable().first;
      await t.ensureVisible(delete);
      await t.tap(delete);
      await qaSettle(t);
      final confirm = find
          .descendant(of: find.byType(Dialog), matching: find.text('删除'))
          .hitTestable()
          .first;
      await t.tap(confirm);
      await qaSettle(t);
      expect(find.byType(GroupEditor), findsOneWidget);
      expect(h.store.groups.any((g) => g.id == group.id), isTrue);
      expect(find.text('删除未保存，请重试'), findsOneWidget);
      expect(find.text('删除').hitTestable(), findsWidgets);
      await h.shot(t, 'group-failure-top-receipt');
      h.failSave = false;
      await nav.maybePop();
      await qaSettle(t);
      // From a genuine named profile route, push Settings, then return through
      // multiple routes on confirmed reset. Route-specific receipt cannot
      // survive a newer navigation or obstruct the bottom compose target.
      unawaited(nav.pushNamed(AppRoutes.profile));
      await qaSettle(t);
      expect(find.byType(XProfilePage), findsOneWidget);
      // This is the actual profile route's search button, not the retained
      // root tab. It must have both a Material surface and a useful Back.
      final pushedProfile = find.byType(XProfilePage);
      final profileIcons = find.descendant(
        of: pushedProfile,
        matching: find.byIcon(Icons.search),
      );
      final profileSemantics = find.descendant(
        of: pushedProfile,
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == '搜索',
        ),
      );
      debugPrint(
        'SHELL_REVIEW_PROFILE: icons=${profileIcons.evaluate().length}, hit=${profileIcons.hitTestable().evaluate().length}, semantics=${profileSemantics.evaluate().length}, semHit=${profileSemantics.hitTestable().evaluate().length}',
      );
      if (profileIcons.evaluate().isNotEmpty)
        debugPrint(
          'SHELL_REVIEW_PROFILE: iconRect=${t.getRect(profileIcons.first)}',
        );
      await h.shot(t, 'profile-pushed-before-search');
      expect(
        profileIcons.hitTestable(),
        findsOneWidget,
        reason: 'a visible profile search control must receive taps',
      );
      await t.tap(profileIcons.hitTestable());
      await qaSettle(t);
      expect(find.byType(XSearchPage), findsOneWidget);
      expect(qaSemanticButton('返回'), findsOneWidget);
      await _type(t);
      await _submit(t, '月亮');
      await nav.maybePop();
      await qaSettle(t);
      expect(find.byType(XSearchPage), findsOneWidget);
      await t.tap(qaSemanticButton('返回').first);
      await qaSettle(t);
      expect(find.byType(XSearchPage), findsNothing);
      expect(find.byType(XProfilePage), findsOneWidget);
      debugPrint(
        'SHELL_REVIEW: independent profile and search route Material/back verified',
      );
      final profileContext = t.element(find.text('编辑资料').hitTestable().first);
      final activeNav = Navigator.of(profileContext);
      unawaited(activeNav.pushNamed(AppRoutes.settings));
      await qaSettle(t);
      expect(find.byType(SettingsPrivacyPage), findsOneWidget);
      Future<void> clear() async {
        final row = find.text('清除本机数据').hitTestable().first;
        await t.ensureVisible(row);
        await t.tap(row);
        await qaSettle(t);
        await t.tap(
          find
              .descendant(of: find.byType(Dialog), matching: find.text('清除'))
              .hitTestable()
              .first,
        );
        await qaSettle(t);
      }

      h.failSave = true;
      await clear();
      expect(find.byType(SettingsPrivacyPage), findsOneWidget);
      expect(find.text('未能完整清除论坛及使用记录，请重试。'), findsOneWidget);
      expect(h.store.groups.any((g) => g.id == group.id), isTrue);
      h.failSave = false;
      await clear();
      expect(find.byType(SettingsPrivacyPage), findsNothing);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(h.store.groups, isEmpty);
      expect(find.text('本机论坛及使用记录已清除'), findsOneWidget);
      expect(
        find.byKey(const Key('nav-compose')).hitTestable().first,
        findsOneWidget,
      );
      await h.shot(t, 'settings-reset-receipt-compose-reachable');
      await t.tap(_nav('搜索'));
      await qaSettle(t);
      expect(find.text('本机论坛及使用记录已清除'), findsNothing);
      expect(t.takeException(), isNull);
      await h.dispose(t);
    },
  );

  testWidgets(
    '320dp 200% reduced-motion actual single-line search stays legible and composing native',
    (t) async {
      final h = await _Harness.mount(
        t,
        narrow: true,
        reduced: true,
        dark: true,
      );
      await _openSearch(t);
      await _type(t);
      expect(_motion(), findsOneWidget);
      final input = t.widget<TextField>(_editor());
      const value = TextEditingValue(
        text: '拼音',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      );
      t.testTextInput.updateEditingValue(value);
      await t.pump();
      expect(input.controller!.value, value);
      expect(t.state<MotionTextFieldState>(_motion()).isCaretMoving, isFalse);
      expect(t.getRect(_field()).width, greaterThan(180));
      expect(t.takeException(), isNull);
      await h.shot(t, 'search-320-reduced-composition');
      await h.dispose(t);
    },
  );
}

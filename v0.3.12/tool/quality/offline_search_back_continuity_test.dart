// Real 0.3.12 offline app; compare the actual retained search modes and
// platform inset dispatch. Test engine raster, not a physical-phone FPS claim.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'advanced_test_support.dart';

final baseline = Platform.environment['OFFLINE_SEARCH_BEFORE'] == '1';
Finder nav(String label) => qaSemanticButton(label).last;
Finder search() => find.byType(XSearchPage).hitTestable().first;
Finder field() => find
    .descendant(
      of: search(),
      matching: find.byKey(const Key('search-live-field')),
    )
    .first;
Finder editor() => find
    .descendant(
      of: find.byKey(const Key('search-editor')),
      matching: find.byType(EditableText),
    )
    .hitTestable();
Finder leading() =>
    find.descendant(of: search(), matching: qaSemanticButton('返回')).first;

Future<void> systemBack(WidgetTester t) async {
  // Actual platform Back, not a direct callback on a private search state.
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  await t.binding.handlePopRoute();
}

void main() {
  for (final narrow in baseline ? [false] : [false, true]) {
    testWidgets(
      'actual search keyboard Back, stable common chrome and body return ${narrow ? '320/200% reduced' : '396'} ${baseline ? 'before' : 'after'}',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        const c = MethodChannel('campus.local');
        final m =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        m.setMockMethodCallHandler(
          c,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => m.setMockMethodCallHandler(c, null));
        final sem = t.ensureSemantics();
        final store = ForumStore();
        final appearance = AppearanceController.memory(
          initialDark: narrow,
          welcomePending: false,
        );
        final root = GlobalKey();
        await t.runAsync(store.load);
        final tag = narrow ? 'narrow-dark' : 'light';
        Future<AdvancedShot> shot(String name) =>
            advancedShot(t, root, name: '$tag-$name');
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          final home = t.state<HomeShellState>(find.byType(HomeShell));
          await t.tap(nav('搜索'));
          await qaSettle(t);
          expect(home.index, HomeShell.search);
          final retained = t.state(search());
          final explore = t.getRect(field());
          await t.tap(field().hitTestable());
          await qaSettle(t);
          expect(editor(), findsOneWidget);
          expect(t.getRect(field()).width, closeTo(explore.width + 36, 1));
          await t.enterText(editor(), '光影社');
          await t.testTextInput.receiveAction(TextInputAction.search);
          await qaSettle(t);
          expect(find.text('最新').hitTestable(), findsOneWidget);
          await t.tap(find.text('最新').hitTestable().first);
          await qaSettle(t);
          int tab() => t
              .widget<TabBar>(
                find
                    .descendant(of: search(), matching: find.byType(TabBar))
                    .hitTestable()
                    .first,
              )
              .controller!
              .index;
          expect(tab(), 1);
          await t.tap(field().hitTestable());
          await qaSettle(t);
          final native = t.state<EditableTextState>(editor());
          await t.enterText(editor(), '未提交草稿');
          t.view.viewInsets = const FakeViewPadding(bottom: 440);
          await t.pump();
          final rootMotion = t.widget<ShellNavMotion>(
            find.byType(ShellNavMotion),
          );
          expect(rootMotion.keyboardInset, 220);
          expect(t.widget<EditableText>(editor()).focusNode.hasFocus, isTrue);
          await shot('ime-before');
          await systemBack(t);
          await t.pump();
          if (!baseline) {
            expect(home.index, HomeShell.search);
            expect(editor(), findsOneWidget);
            expect(t.state<EditableTextState>(editor()), same(native));
            expect(t.widget<EditableText>(editor()).controller.text, '未提交草稿');
            expect(
              t.widget<EditableText>(editor()).focusNode.hasFocus,
              isFalse,
            );
          } else {
            print(
              'BASE_SEARCH_IME $tag editorStill=${editor().evaluate().isNotEmpty}',
            );
          }
          t.view.viewInsets = const FakeViewPadding();
          await t.pump();
          await qaSettle(t);
          await shot('ime-after');
          // A comparable explicit arrow Back from the same edited result.
          // The root IME test above is independent of this spatial sample.
          if (editor().evaluate().isEmpty) {
            await t.tap(field().hitTestable());
            await qaSettle(t);
            await t.enterText(editor(), '未提交草稿');
            await qaSettle(t);
          }
          final anchor = t.getRect(field());
          final lead = t.getRect(leading());
          await shot('result-return-000');
          await t.tap(leading().hitTestable());
          await t.pump();
          final start = t.getRect(field());
          final path = [start.left - anchor.left];
          if (!baseline) {
            expect(start.left, closeTo(anchor.left, 1));
            expect(t.getRect(leading()).left, closeTo(lead.left, 1));
            expect(leading().hitTestable(), findsOneWidget);
          }
          // A2 retains the body-only pose/clock but deliberately uses a
          // smaller local cover to keep the first actual content readable.
          final turns = find.descendant(
            of: search(),
            matching: find.byType(ForumPageTurn),
          );
          if (!baseline && !narrow) {
            expect(turns, findsOneWidget);
            expect(t.widget<ForumPageTurn>(turns).cover, closeTo(.10, .005));
          }
          await shot('result-return-001');
          for (var i = 2; i <= 11; i++) {
            await t.pump(const Duration(milliseconds: 16));
            path.add(t.getRect(field()).left - anchor.left);
            if (!baseline)
              expect(t.getRect(field()).left, closeTo(anchor.left, 1));
            if (!narrow)
              await shot('result-return-${i.toString().padLeft(3, '0')}');
          }
          await qaSettle(t);
          expect(tab(), 1);
          expect(find.text('光影社').hitTestable(), findsWidgets);
          expect(t.state(search()), same(retained));
          print('RESULT_HEADER_X $tag delta=$path');
          final resultAnchor = t.getRect(field());
          await shot('explore-return-000');
          await t.tap(leading().hitTestable());
          await t.pump();
          final first = t.getRect(field());
          if (!baseline) expect(first.left, closeTo(resultAnchor.left, 1));
          await shot('explore-return-001');
          final widths = [first.width];
          for (var i = 2; i <= 20; i++) {
            await t.pump(const Duration(milliseconds: 16));
            widths.add(t.getRect(field()).width);
            if (!baseline)
              expect(t.getRect(field()).left, closeTo(resultAnchor.left, 1));
            if (!narrow)
              await shot('explore-return-${i.toString().padLeft(3, '0')}');
          }
          await qaSettle(t);
          expect(find.text('发现').hitTestable(), findsOneWidget);
          expect(t.getRect(field()).width, closeTo(explore.width, 1));
          if (!baseline && !narrow)
            expect(widths.last, lessThan(widths.first - 30));
          print(
            'EXPLORE_HEADER_X $tag firstDelta=${first.left - resultAnchor.left} widths=${widths.first}/${widths.last}',
          );
          await systemBack(t);
          await qaSettle(t);
          expect(home.index, HomeShell.home);
          // Exercise a genuine pushed SearchPage from the profile's actual
          // search action. Distinct PopScope, same first-IME priority.
          if (!baseline) {
            await t.tap(nav('我的'));
            await qaSettle(t);
            final profile = find.byType(XProfilePage).hitTestable();
            expect(profile, findsOneWidget);
            final profileSearch = find
                .descendant(of: profile, matching: qaSemanticButton('搜索'))
                .hitTestable();
            expect(profileSearch, findsOneWidget);
            await t.tap(profileSearch);
            await qaSettle(t);
            expect(search(), findsOneWidget);
            expect(home.index, HomeShell.profile);
            await t.tap(field().hitTestable());
            await qaSettle(t);
            await t.enterText(editor(), '保留推入页草稿');
            t.view.viewInsets = const FakeViewPadding(bottom: 440);
            await t.pump();
            final pushedNative = t.state<EditableTextState>(editor());
            await systemBack(t);
            await t.pump();
            expect(editor(), findsOneWidget);
            expect(t.state<EditableTextState>(editor()), same(pushedNative));
            expect(t.widget<EditableText>(editor()).controller.text, '保留推入页草稿');
            expect(
              t.widget<EditableText>(editor()).focusNode.hasFocus,
              isFalse,
            );
            t.view.viewInsets = const FakeViewPadding();
            await t.pump();
            await qaSettle(t);
            await systemBack(t);
            await qaSettle(t);
            expect(search(), findsOneWidget);
            expect(editor(), findsNothing);
            await systemBack(t);
            await qaSettle(t);
            expect(find.byType(XProfilePage).hitTestable(), findsOneWidget);
            expect(home.index, HomeShell.profile);
          }
          expect(t.takeException(), isNull);
        } finally {
          t.view.viewInsets = const FakeViewPadding();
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

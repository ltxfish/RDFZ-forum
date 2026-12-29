// A2 baseline is the already verified A1 search, not the older unpatched app.
// Actual offline root search, true native line/selection/IME, first result ink
// and actual tap into detail before the local return animation settles.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/visual/forum_color.dart';
import 'advanced_test_support.dart';

final baseline = Platform.environment['OFFLINE_SEARCH_A2_BEFORE'] == '1';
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
Finder resultPost() => find
    .descendant(of: search(), matching: find.byType(PostTile))
    .hitTestable()
    .first;

Future<void> actualBack(WidgetTester t) async {
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  await t.binding.handlePopRoute();
}

int inkIn(AdvancedShot shot, Rect rect, bool dark) {
  var pixels = 0;
  for (var y = rect.top.ceil(); y < rect.bottom.floor(); y++) {
    for (var x = rect.left.ceil(); x < rect.right.floor(); x++) {
      if (x < 0 || x >= shot.width || y < 0 || y >= shot.height) continue;
      final luma = shot.lumaOf(Offset(x.toDouble(), y.toDouble()));
      if (dark ? luma > .48 : luma < .44) pixels++;
    }
  }
  return pixels;
}

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'actual search immediate readable result and native line fit ${narrow ? '320 200%' : '396'} ${baseline ? 'A1' : 'A2'}',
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
        final store = ForumStore();
        final a = AppearanceController.memory(
          initialDark: narrow,
          welcomePending: false,
        );
        final root = GlobalKey();
        final sem = t.ensureSemantics();
        final prefix = narrow ? 'narrow-dark' : 'light';
        Future<AdvancedShot> shot(String n) =>
            advancedShot(t, root, name: '$prefix-$n');
        await t.runAsync(store.load);
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: a),
            ),
          );
          await qaSettle(t);
          final home = t.state<HomeShellState>(find.byType(HomeShell));
          await t.tap(qaSemanticButton('搜索').last);
          await qaSettle(t);
          expect(home.index, HomeShell.search);
          final retained = t.state(search());
          final original = t.getRect(field());
          await t.tap(field().hitTestable());
          await qaSettle(t);
          final native = t.state<EditableTextState>(editor());
          await t.enterText(editor(), '中文Ag🙂');
          await qaSettle(t);
          final render = native.renderEditable;
          void lineGeometry(String label) {
            final value = t.widget<EditableText>(editor()).controller.text;
            final boxes = render.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: value.length),
            );
            expect(boxes, isNotEmpty);
            final minY = boxes
                .map((b) => b.top)
                .reduce((x, y) => x < y ? x : y);
            final maxY = boxes
                .map((b) => b.bottom)
                .reduce((x, y) => x > y ? x : y);
            final clear = t.getRect(
              find.byKey(const Key('search-clear-target')).hitTestable(),
            );
            final outline = t.getRect(field());
            print(
              'SEARCH_NATIVE $prefix $label line=${render.preferredLineHeight} nativeHeight=${render.size.height} boxY=$minY/$maxY outline=${outline.height} clear=${clear.height}',
            );
            if (!baseline) {
              expect(
                render.size.height,
                greaterThanOrEqualTo(render.preferredLineHeight - 1e-6),
              );
              expect(minY, greaterThanOrEqualTo(-.5));
              expect(maxY, lessThanOrEqualTo(render.size.height + .5));
              expect(clear.height, greaterThanOrEqualTo(48 - 1e-6));
              expect(clear.center.dy, closeTo(outline.center.dy, 1));
              if (!narrow) expect(outline.height, closeTo(44, 1));
            }
          }

          lineGeometry('mixed');
          await shot('native-mixed');
          // Real composing selection through the actual native editor.
          t.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: '未提交gao',
              selection: TextSelection.collapsed(offset: 6),
              composing: TextRange(start: 3, end: 6),
            ),
          );
          await t.pump();
          expect(t.state<EditableTextState>(editor()), same(native));
          expect(
            t.widget<EditableText>(editor()).controller.value.composing,
            const TextRange(start: 3, end: 6),
          );
          await t.enterText(editor(), '光影社');
          await t.testTextInput.receiveAction(TextInputAction.search);
          await qaSettle(t);
          await t.tap(find.text('最新').hitTestable().first);
          await qaSettle(t);
          final post = t.widget<PostTile>(resultPost()).data;
          Finder body() => find
              .descendant(
                of: resultPost(),
                matching: find.byWidgetPredicate(
                  (w) => w is XExpandableText && w.text == post.text,
                ),
              )
              .hitTestable()
              .first;
          Finder avatar() => find
              .descendant(of: resultPost(), matching: find.byType(ForumAvatar))
              .first;
          final settledAvatar = t.getRect(avatar());
          final settledBody = t.getRect(body());
          final settledInk = inkIn(
            await shot('result-settled-original'),
            settledBody,
            narrow,
          );
          expect(settledInk, greaterThan(0));
          await t.tap(field().hitTestable());
          await qaSettle(t);
          final draftNative = t.state<EditableTextState>(editor());
          await t.enterText(editor(), '未提交草稿');
          t.view.viewInsets = const FakeViewPadding(bottom: 440);
          await t.pump();
          await shot('native-ime-before');
          lineGeometryDraft() {
            final r = draftNative.renderEditable;
            final boxes = r.getBoxesForSelection(
              const TextSelection(baseOffset: 0, extentOffset: 5),
            );
            final maxY = boxes
                .map((b) => b.bottom)
                .reduce((x, y) => x > y ? x : y);
            print(
              'SEARCH_DRAFT $prefix nativeHeight=${r.size.height} line=${r.preferredLineHeight} glyphBottom=$maxY',
            );
            if (!baseline) expect(maxY, lessThanOrEqualTo(r.size.height + .5));
          }

          lineGeometryDraft();
          await actualBack(t);
          await t.pump();
          expect(home.index, HomeShell.search);
          expect(t.state<EditableTextState>(editor()), same(draftNative));
          expect(t.widget<EditableText>(editor()).controller.text, '未提交草稿');
          expect(t.widget<EditableText>(editor()).focusNode.hasFocus, isFalse);
          t.view.viewInsets = const FakeViewPadding();
          await t.pump();
          await qaSettle(t);
          lineGeometryDraft();
          await shot('native-ime-after');
          final anchor = t.getRect(field());
          await t.tap(leading().hitTestable());
          await t.pump();
          expect(t.getRect(field()).left, closeTo(anchor.left, 1));
          expect(t.state(search()), same(retained));
          final turns = find.descendant(
            of: search(),
            matching: find.byType(ForumPageTurn),
          );
          final turn = t.widget<ForumPageTurn>(turns);
          final pose = PageReturnMotion.pose(
            turn.page,
            turn.cover,
            shadeStrength: ForumPageTurn.paintedShadeStrength(
              t.renderObject(turns),
            ),
          );
          final firstAvatar = t.getRect(avatar());
          final firstBody = t.getRect(body());
          final first = await shot('result-first-000');
          final firstInk = inkIn(first, firstBody, narrow);
          print(
            'SEARCH_FIRST $prefix pose=$pose avatarLeft=${firstAvatar.left}/${settledAvatar.left} ink=$firstInk/$settledInk',
          );
          if (!baseline) {
            expect(pose.shade, lessThan(.25));
            expect(firstAvatar.left, greaterThanOrEqualTo(0));
            expect(
              firstAvatar.left,
              greaterThanOrEqualTo(settledAvatar.left - 8),
            );
            expect(firstInk / settledInk, greaterThan(.65));
          }
          for (var i = 1; i <= 10; i++) {
            await t.pump(const Duration(milliseconds: 16));
            expect(t.getRect(field()).left, closeTo(anchor.left, 1));
            if (!narrow)
              await shot('result-first-${i.toString().padLeft(3, '0')}');
          }
          await qaSettle(t);
          expect(t.getRect(avatar()).left, closeTo(settledAvatar.left, 1));
          // Re-enter edit and return; choose the actual post at its first
          // rendered frame, not a fabricated timer or direct model callback.
          await t.tap(field().hitTestable());
          await qaSettle(t);
          await t.tap(leading().hitTestable());
          await t.pump();
          expect(body(), findsOneWidget);
          await t.tap(body());
          await t.pump();
          await qaSettle(t);
          expect(find.byType(PostDetailScreen).hitTestable(), findsOneWidget);
          await t.pageBack();
          await qaSettle(t);
          expect(t.state(search()), same(retained));
          expect(resultPost(), findsOneWidget);
          await t.tap(leading().hitTestable());
          await qaSettle(t);
          expect(t.getRect(field()).width, closeTo(original.width, 1));
          expect(find.text('发现').hitTestable(), findsOneWidget);
          expect(t.takeException(), isNull);
        } finally {
          t.view.viewInsets = const FakeViewPadding();
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          sem.dispose();
          store.dispose();
          a.dispose();
        }
      },
    );
  }
}

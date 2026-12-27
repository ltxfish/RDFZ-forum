import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';

const fieldKey = ValueKey('actual-composer-input');
const viewportKey = ValueKey('reply-footer');

Future<void> setApp(
  WidgetTester tester,
  TextEditingController controller,
  FocusNode focus, {
  UndoHistoryController? undo,
  bool reduced = false,
  bool smooth = true,
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: reduced);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      home: Scaffold(
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: Column(
            children: [
              const Expanded(child: SizedBox.expand()),
              Padding(
                key: viewportKey,
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const Icon(Icons.account_circle_outlined),
                    const SizedBox(width: 10),
                    Expanded(
                      child: MotionTextField(
                        key: fieldKey,
                        controller: controller,
                        focusNode: focus,
                        undoController: undo,
                        smoothCaret: smooth,
                        minLines: 2,
                        maxLines: 5,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        cursorColor: Colors.blue,
                        style: const TextStyle(fontSize: 19),
                        decoration: const InputDecoration(
                          hintText: '写下你的回复…',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.showKeyboard(find.byType(TextField));
  await tester.pump();
  // Binding the paint-only surface after layout may require a second frame.
  await tester.pump();
  expect(focus.hasFocus, true);
}

TextEditingController draft(String text) => TextEditingController.fromValue(
  TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  ),
);

EditableTextState editor(WidgetTester tester) =>
    tester.state<EditableTextState>(find.byType(EditableText));
MotionTextFieldState motion(WidgetTester tester) =>
    tester.state<MotionTextFieldState>(find.byKey(fieldKey));
Rect caret(WidgetTester tester) {
  final e = editor(tester);
  return e.renderEditable.getLocalRectForCaret(
    e.textEditingValue.selection.extent,
  );
}

void send(
  WidgetTester t,
  String text, {
  TextRange composing = TextRange.empty,
  TextSelection? selection,
}) {
  t.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: selection ?? TextSelection.collapsed(offset: text.length),
      composing: composing,
    ),
  );
}

void main() {
  testWidgets(
    'actual native caret geometry moves immediately; only visible pixels ease',
    (t) async {
      final c = draft('ab'), f = FocusNode();
      await setApp(t, c, f);
      final sameEditor = editor(t);
      final from = caret(t);
      expect(motion(t).paintedCaretRect, from);
      send(t, 'abc');
      await t.pump();
      final to = caret(t);
      expect(editor(t), same(sameEditor));
      expect(c.text, 'abc');
      expect(c.selection.extentOffset, 3);
      expect(to.left, greaterThan(from.left));
      expect(motion(t).isCaretMoving, isTrue);
      // Native geometry never lags the IME or text selection.
      expect(editor(t).renderEditable.cursorColor!.a, 0);
      await t.pump(const Duration(milliseconds: 26));
      final moving = motion(t).paintedCaretRect!;
      expect(moving.left, greaterThan(from.left));
      expect(moving.left, lessThan(to.left));
      expect(caret(t), to);

      // Consecutive keystroke interrupts from the visible position, not an
      // old target. The actual controller is never rewritten.
      send(t, 'abcd');
      await t.pump();
      expect(c.text, 'abcd');
      expect(c.selection.extentOffset, 4);
      expect(motion(t).isCaretMoving, isTrue);
      final immediate = motion(t).paintedCaretRect!;
      expect(immediate.left, closeTo(moving.left, 1));
      await t.pump(const Duration(milliseconds: 110));
      expect(motion(t).isCaretMoving, isFalse);
      expect(editor(t).renderEditable.cursorColor!.a, greaterThan(0));
      expect(motion(t).paintedCaretRect, caret(t));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'native IME preedit, commit, selection replacement and emoji preserve exact value',
    (t) async {
      final c = draft(''), f = FocusNode();
      await setApp(t, c, f);
      final sameEditor = editor(t);
      send(t, 'zhong', composing: const TextRange(start: 0, end: 5));
      await t.pump();
      expect(c.value.composing, const TextRange(start: 0, end: 5));
      expect(motion(t).isCaretMoving, isFalse);
      expect(
        editor(t).renderEditable.getRectForComposingRange(c.value.composing),
        isNotNull,
      );
      send(t, 'zhongwen', composing: const TextRange(start: 0, end: 8));
      await t.pump();
      expect(c.value.composing, const TextRange(start: 0, end: 8));
      send(t, '中文');
      await t.pump();
      expect(
        c.value,
        const TextEditingValue(
          text: '中文',
          selection: TextSelection.collapsed(offset: 2),
        ),
      );
      expect(motion(t).isCaretMoving, isFalse);
      const family = '👩‍👩‍👧‍👦';
      send(t, '中文$family');
      await t.pump();
      expect(c.text.characters.length, 3);
      expect(c.selection.extentOffset, '中文$family'.length);
      await t.pump(const Duration(milliseconds: 100));
      send(
        t,
        '中文$family',
        selection: TextSelection(
          baseOffset: 2,
          extentOffset: '中文$family'.length,
        ),
      );
      await t.pump();
      expect(c.selection.isCollapsed, false);
      expect(motion(t).isCaretMoving, isFalse);
      expect(editor(t).renderEditable.selection, c.selection);
      send(t, '中文！');
      await t.pump();
      expect(c.text, '中文！');
      expect(motion(t).isCaretMoving, isFalse);
      expect(editor(t), same(sameEditor));
      expect(f.hasFocus, true);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'long press uses real selection menu; undo and redo keep native editor',
    (t) async {
      final c = draft('alpha beta'),
          f = FocusNode(),
          u = UndoHistoryController();
      addTearDown(u.dispose);
      await setApp(t, c, f, undo: u);
      final edit = editor(t);
      // Long-press actual rendered glyph instead of directly constructing an
      // imitation selection rectangle or toolbar.
      final r = edit.renderEditable;
      final p = r.getLocalRectForCaret(const TextPosition(offset: 2)).center;
      await t.longPressAt(r.localToGlobal(p));
      await t.pumpAndSettle();
      expect(c.selection.isCollapsed, isFalse);
      expect(c.selection.textInside(c.text), 'alpha');
      expect(motion(t).isCaretMoving, isFalse);
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
      // Use the real platform menu / editor behaviour.
      expect(find.text('Copy'), findsOneWidget);
      await t.tap(find.text('Copy'));
      await t.pumpAndSettle();
      // Text input from the platform is still owned by the same client.
      send(t, 'alpha beta!');
      await t.pump(const Duration(milliseconds: 650));
      expect(c.text, 'alpha beta!');
      expect(u.value.canUndo, true);
      u.undo();
      await t.pump();
      expect(c.text, 'alpha beta');
      expect(u.value.canRedo, true);
      u.redo();
      await t.pump();
      expect(c.text, 'alpha beta!');
      expect(editor(t), same(edit));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'real viewInsets sequence moves scaffold once; same draft, caret, focus at 320dp and 2x',
    (t) async {
      final c = draft('中文课间。\n第二行👩‍👩‍👧‍👦');
      final f = FocusNode();
      await setApp(t, c, f, size: const Size(320, 700), textScale: 2);
      final edit = editor(t);
      final initial = t.getBottomLeft(find.byKey(viewportKey)).dy;
      final exact = c.value;
      for (final y in [40.0, 96.0, 172.0, 240.0, 290.0, 220.0, 111.0, 0.0]) {
        t.view.viewInsets = FakeViewPadding(bottom: y);
        await t.pump(const Duration(milliseconds: 16));
        expect(
          t.getBottomLeft(find.byKey(viewportKey)).dy,
          closeTo(initial - y, 1),
        );
        expect(editor(t), same(edit));
        expect(c.value, exact);
        expect(f.hasFocus, isTrue);
        expect(caret(t).isFinite, isTrue);
        expect(t.takeException(), isNull);
      }
      send(t, '中文课间。\n第二行👩‍👩‍👧‍👦\n换行');
      await t.pump();
      expect(motion(t).isCaretMoving, isFalse);
      expect(c.text.endsWith('换行'), true);
    },
  );

  testWidgets(
    'reduced motion falls back to native cursor and keyboard client',
    (t) async {
      final c = draft('初稿'), f = FocusNode();
      await setApp(t, c, f, reduced: true);
      send(t, '初稿a');
      await t.pump();
      expect(motion(t).isCaretMoving, isFalse);
      expect(editor(t).renderEditable.foregroundPainter, isNull);
      expect(editor(t).renderEditable.cursorColor!.a, greaterThan(0));
      expect(
        t.widget<TextField>(find.byType(TextField)).cursorOpacityAnimates,
        false,
      );
      send(
        t,
        '初稿a',
        selection: const TextSelection(baseOffset: 0, extentOffset: 2),
      );
      await t.pump();
      expect(c.selection.baseOffset, 0);
      expect(c.selection.extentOffset, 2);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'actual clipboard actions, whole emoji backspace and reduce-motion interruption',
    (t) async {
      final c = draft('alpha beta'), f = FocusNode();
      String? clipboard;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        switch (call.method) {
          case 'Clipboard.setData':
            clipboard = (call.arguments as Map)['text'] as String?;
            return null;
          case 'Clipboard.getData':
            return clipboard == null ? null : {'text': clipboard};
          case 'Clipboard.hasStrings':
            return {'value': clipboard?.isNotEmpty ?? false};
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await setApp(t, c, f);
      final e = editor(t);
      final r = e.renderEditable;
      await t.longPressAt(
        r.localToGlobal(
          r.getLocalRectForCaret(const TextPosition(offset: 2)).center,
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Copy'));
      await t.pumpAndSettle();
      expect(clipboard, 'alpha');
      send(
        t,
        'alpha beta',
        selection: const TextSelection(baseOffset: 6, extentOffset: 10),
      );
      await t.pump();
      await e.pasteText(SelectionChangedCause.toolbar);
      await t.pumpAndSettle();
      expect(c.text, 'alpha alpha');
      const family = '👩‍👩‍👧‍👦';
      send(t, 'alpha alpha$family');
      await t.pump(const Duration(milliseconds: 100));
      await t.sendKeyEvent(LogicalKeyboardKey.backspace);
      await t.pump();
      expect(c.text, 'alpha alpha');
      expect(c.selection.extentOffset, c.text.length);

      send(t, 'alpha alphax');
      await t.pump();
      expect(motion(t).isCaretMoving, true);
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await t.pump();
      await t.pump();
      expect(motion(t).isCaretMoving, false);
      expect(editor(t), same(e));
      expect(editor(t).renderEditable.foregroundPainter, isNull);
      expect(c.text, 'alpha alphax');
      expect(f.hasFocus, true);
      expect(t.takeException(), isNull);
    },
  );
  for (final hz in [60, 90, 120]) {
    testWidgets(
      'same caret path and endpoint under a simulated $hz Hz frame schedule (not measured FPS)',
      (t) async {
        final c = draft('abc'), f = FocusNode();
        await setApp(t, c, f);
        final origin = caret(t);
        send(t, 'abcd');
        await t.pump();
        final destination = caret(t);
        final state = motion(t);
        final step = Duration(microseconds: (1000000 / hz).round());
        double last = origin.left;
        int intermediate = 0;
        for (var n = 0; n < (0.13 * hz).ceil(); n++) {
          await t.pump(step);
          final visible = state.paintedCaretRect!;
          expect(visible.left, greaterThanOrEqualTo(last - .01));
          expect(visible.left, lessThanOrEqualTo(destination.left + .01));
          expect(caret(t), destination);
          if (visible.left > origin.left + .05 &&
              visible.left < destination.left - .05)
            intermediate++;
          last = visible.left;
        }
        expect(intermediate, greaterThan(0));
        expect(state.isCaretMoving, false);
        expect(last, closeTo(destination.left, .01));
        expect(t.takeException(), isNull);
      },
    );
  }
}

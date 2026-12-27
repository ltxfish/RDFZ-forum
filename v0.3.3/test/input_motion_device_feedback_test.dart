import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'input_motion_test.dart' as native;

void main() {
  testWidgets(
    'two consecutive real IME events before vsync retarget from the last painted caret',
    (t) async {
      final c = native.draft('ab');
      final f = FocusNode();
      await native.setApp(t, c, f);
      final e = native.editor(t), m = native.motion(t);
      final from = native.caret(t);
      native.send(t, 'abc');
      native.send(t, 'abcd');
      await t.pump();
      expect(c.value.selection.extentOffset, 4);
      expect(c.text, 'abcd');
      expect(native.editor(t), same(e));
      final target = native.caret(t);
      expect(target.left, greaterThan(from.left));
      expect(m.isCaretMoving, isTrue);
      expect(m.paintedCaretRect!.left, closeTo(from.left, 1));
      await t.pump(const Duration(milliseconds: 28));
      expect(m.paintedCaretRect!.left, greaterThan(from.left));
      expect(m.paintedCaretRect!.left, lessThan(target.left));
      expect(native.caret(t), target);
      await t.pump(const Duration(milliseconds: 110));
      expect(m.paintedCaretRect, target);
      expect(m.isCaretMoving, isFalse);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'incremental trailing native Pinyin and short commit keep real composing and animate only paint',
    (t) async {
      final c = native.draft('');
      final f = FocusNode();
      await native.setApp(t, c, f);
      final e = native.editor(t), m = native.motion(t);
      native.send(t, 'n', composing: const TextRange(start: 0, end: 1));
      await t.pump();
      expect(c.value.composing, const TextRange(start: 0, end: 1));
      expect(
        e.renderEditable.getRectForComposingRange(c.value.composing),
        isNotNull,
      );
      expect(m.isCaretMoving, isTrue);
      await t.pump(const Duration(milliseconds: 20));
      final visual = m.paintedCaretRect!;
      native.send(t, 'ni', composing: const TextRange(start: 0, end: 2));
      await t.pump();
      expect(c.value.composing, const TextRange(start: 0, end: 2));
      expect(c.selection.extentOffset, 2);
      expect(m.isCaretMoving, isTrue);
      expect(m.paintedCaretRect!.left, closeTo(visual.left, 1));
      await t.pump(const Duration(milliseconds: 30));
      native.send(t, '你');
      await t.pump();
      expect(
        c.value,
        const TextEditingValue(
          text: '你',
          selection: TextSelection.collapsed(offset: 1),
        ),
      );
      expect(m.isCaretMoving, isTrue);
      expect(native.editor(t), same(e));
      await t.pump(const Duration(milliseconds: 110));
      expect(m.paintedCaretRect, native.caret(t));
      expect(m.isCaretMoving, isFalse);
      native.send(
        t,
        '你hao',
        composing: const TextRange(start: 1, end: 4),
        selection: const TextSelection.collapsed(offset: 2),
      );
      await t.pump();
      // Editing within an IME-owned span remains native, not a delayed cursor.
      expect(c.value.composing, const TextRange(start: 1, end: 4));
      expect(c.selection.extentOffset, 2);
      expect(m.isCaretMoving, isFalse);
      expect(e.renderEditable.cursorColor!.a, greaterThan(0));
      expect(f.hasFocus, isTrue);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'real Return immediately places native caret on new line; local paint settles and reduced stays native',
    (t) async {
      final c = native.draft('abc');
      final f = FocusNode();
      await native.setApp(t, c, f);
      final e = native.editor(t), m = native.motion(t);
      final before = native.caret(t);
      native.send(t, 'abc\n');
      await t.pump();
      final target = native.caret(t);
      expect(c.text, 'abc\n');
      expect(c.selection.extentOffset, 4);
      expect(target.top, greaterThan(before.top));
      expect(native.editor(t), same(e));
      expect(m.isCaretMoving, isTrue);
      // Never sweep across intervening glyphs; visual x starts at target line.
      expect(m.paintedCaretRect!.left, target.left);
      final start = m.paintedCaretRect!.top;
      expect(start, closeTo(target.top - 2, .1));
      await t.pump(const Duration(milliseconds: 32));
      expect(m.paintedCaretRect!.top, greaterThan(start));
      expect(m.paintedCaretRect!.top, lessThan(target.top));
      expect(native.caret(t), target);
      await t.pump(const Duration(milliseconds: 110));
      expect(m.paintedCaretRect, target);
      expect(m.isCaretMoving, isFalse);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    '320dp 200% reduce motion keeps immediate native Pinyin and Return',
    (t) async {
      final c = native.draft('a');
      final f = FocusNode();
      await native.setApp(
        t,
        c,
        f,
        size: const Size(320, 700),
        textScale: 2,
        reduced: true,
      );
      final e = native.editor(t), m = native.motion(t);
      t.view.viewInsets = const FakeViewPadding(bottom: 230);
      await t.pump(const Duration(milliseconds: 16));
      native.send(t, 'an', composing: const TextRange(start: 1, end: 2));
      await t.pump();
      expect(c.value.composing, const TextRange(start: 1, end: 2));
      expect(m.isCaretMoving, isFalse);
      expect(e.renderEditable.foregroundPainter, isNull);
      native.send(t, 'a你');
      await t.pump();
      native.send(t, 'a你\n');
      await t.pump();
      expect(
        c.value,
        const TextEditingValue(
          text: 'a你\n',
          selection: TextSelection.collapsed(offset: 3),
        ),
      );
      expect(m.isCaretMoving, isFalse);
      expect(native.caret(t).isFinite, isTrue);
      expect(e.renderEditable.cursorColor!.a, greaterThan(0));
      expect(f.hasFocus, isTrue);
      expect(native.editor(t), same(e));
      expect(t.takeException(), isNull);
    },
  );
}

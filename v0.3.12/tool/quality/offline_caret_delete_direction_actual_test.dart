// Actual native ForumApp edit entry: same editor/IME, measured paint + raw pixels.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'advanced_test_support.dart';

final _before = Platform.environment['RDFZ_CARET_DIRECTION_BEFORE'] == '1';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final narrow in [false, true]) {
    testWidgets(
      'real composer caret deletion reversals, repeat IME, native safeguards ${narrow ? '320/200 quick' : '396 vivid'}',
      (t) async {
        advancedViewport(t, narrow: narrow);
        await advancedCjk(t);
        const channel = MethodChannel('campus.local');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        final store = ForumStore(channel: channel);
        final appearance = AppearanceController.memory(initialDark: !narrow);
        if (narrow) appearance.setMotion(MotionStyle.quick);
        final boundary = GlobalKey();
        final rows = <Map<String, Object?>>[];
        await store.load();
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: ForumApp(
                store: store,
                appearance: appearance,
                nativeLaunch: false,
              ),
            ),
          );
          await t.pumpAndSettle();
          final nav = find.byKey(const Key('nav-compose')).hitTestable();
          expect(nav, findsOneWidget);
          await t.tap(nav);
          await t.pumpAndSettle();
          final entry = find.byType(MotionTextField).hitTestable().last;
          final initialField = t.widget<MotionTextField>(entry);
          final field = find.byWidgetPredicate(
            (w) =>
                w is MotionTextField &&
                identical(w.controller, initialField.controller) &&
                identical(w.focusNode, initialField.focusNode),
          );
          final ef = find.descendant(
            of: field,
            matching: find.byType(EditableText),
          );
          final tf = find.descendant(
            of: field,
            matching: find.byType(TextField),
          );
          await t.showKeyboard(tf);
          await t.pump();
          await t.pump();
          final e = t.state<EditableTextState>(ef);
          final m = t.state<MotionTextFieldState>(field);
          final w = t.widget<MotionTextField>(field);
          final c = w.controller;
          expect(w.focusNode.hasFocus, isTrue);
          expect(t.testTextInput.isVisible, isTrue);
          expect(
            appearance.motion,
            narrow ? MotionStyle.quick : MotionStyle.vivid,
          );
          final color = w.cursorColor!;
          Rect native() => e.renderEditable.getLocalRectForCaret(
            e.textEditingValue.selection.extent,
          );
          Rect visible() => m.paintedCaretRect!;
          void send(
            String text, {
            TextRange composing = TextRange.empty,
            TextSelection? selection,
          }) {
            final value = TextEditingValue(
              text: text,
              selection:
                  selection ?? TextSelection.collapsed(offset: text.length),
              composing: composing,
            );
            t.testTextInput.updateEditingValue(value);
            expect(c.value, value);
            expect(t.state<EditableTextState>(ef), same(e));
            expect(w.focusNode.hasFocus, isTrue);
          }

          Future<void> settle(String text) async {
            send(text);
            await t.pump();
            await t.pump(const Duration(milliseconds: 220));
            await t.pump();
            expect(c.text, text);
            expect(m.isCaretMoving, isFalse);
            expect(visible(), native());
          }

          List<double> box(Rect r) => [r.left, r.top, r.right, r.bottom];
          int channelDiff(Color a, Color b) {
            final aa = a.toARGB32(), bb = b.toARGB32();
            return (((aa >> 16) & 255) - ((bb >> 16) & 255)).abs() +
                (((aa >> 8) & 255) - ((bb >> 8) & 255)).abs() +
                ((aa & 255) - (bb & 255)).abs();
          }

          Future<double> sample(
            String phase,
            int frame, {
            bool capture = true,
          }) async {
            final r = visible();
            final target = native();
            int? pixels;
            if (capture) {
              final shot = await advancedShot(
                t,
                boundary,
                name: '$phase-${frame.toString().padLeft(3, '0')}',
              );
              final global = e.renderEditable.localToGlobal(r.topLeft);
              final roi = Rect.fromLTWH(
                global.dx - 1,
                global.dy + 3,
                r.width + 2,
                math.max(1, r.height - 6),
              );
              pixels = 0;
              for (var y = roi.top.ceil(); y < roi.bottom.floor(); y++) {
                for (var x = roi.left.floor(); x <= roi.right.ceil(); x++) {
                  if (channelDiff(
                        shot.at(Offset(x.toDouble(), y.toDouble())),
                        color,
                      ) <
                      80)
                    pixels = pixels! + 1;
                }
              }
              if (m.isCaretMoving)
                expect(
                  pixels,
                  greaterThan(0),
                  reason: 'actual colored cursor pixels ($phase/$frame)',
                );
            }
            rows.add({
              'phase': phase,
              'frame': frame,
              'virtual_us': t.binding.clock.now().microsecondsSinceEpoch,
              'text_length': c.text.length,
              'selection': c.selection.extentOffset,
              'composing': [c.value.composing.start, c.value.composing.end],
              'native': box(target),
              'visual': box(r),
              'moving': m.isCaretMoving,
              'real_cursor_ink': pixels,
            });
            expect(e.textEditingValue, c.value);
            expect(t.state<EditableTextState>(ef), same(e));
            return r.left;
          }

          // At real 120Hz sample boundaries, interrupt a moving insertion by a
          // genuine backspace. The old velocity must not go past its last paint
          // away from the new actual caret. Repeat at both short/long intervals.
          var wrongWay = 0, reverseCases = 0;
          for (final lag in [36, 48, 56]) {
            await settle('abcd');
            send('abcde');
            await t.pump();
            expect(m.isCaretMoving, isTrue);
            await t.pump(Duration(milliseconds: lag - 4));
            final a = visible().left;
            await t.pump(const Duration(milliseconds: 4));
            final origin = visible().left;
            expect(origin, greaterThan(a));
            await sample('reverse-$lag', 0);
            await t.sendKeyEvent(LogicalKeyboardKey.backspace);
            await t.pump();
            expect(c.text, 'abcd');
            final dst = native().left;
            expect(dst, lessThan(origin));
            reverseCases++;
            var last = await sample('reverse-$lag', 1);
            expect(last, closeTo(origin, .15));
            for (int i = 2; i <= 16; i++) {
              await t.pump(const Duration(microseconds: 8333));
              final x = await sample('reverse-$lag', i, capture: i <= 12);
              if (x > last + .025 || x < dst - .025) wrongWay++;
              if (!_before) {
                expect(
                  x,
                  lessThanOrEqualTo(last + .025),
                  reason:
                      'deleted caret must never move right away from destination',
                );
                expect(
                  x,
                  greaterThanOrEqualTo(dst - .025),
                  reason: 'deleted caret must not overshoot and spring back',
                );
              }
              last = x;
            }
            await t.pump(const Duration(milliseconds: 100));
            expect(visible(), native());
            expect(m.isCaretMoving, isFalse);
          }
          expect(reverseCases, 3);
          print("CARET_REVERSE_ACTUAL narrow=$narrow wrongWay=$wrongWay");
          // A native repeat burst can deliver a contiguous run in one IME
          // update. Keep a bounded short ordinary delete smooth, never delay
          // text or restore a deleted character.
          await settle('iiiiiiiii');
          final batchFrom = visible().left;
          send('iiii');
          await t.pump();
          final batchTo = native().left;
          expect(batchTo, lessThan(batchFrom));
          final batchMoving = m.isCaretMoving;
          print(
            'CARET_BATCH_ACTUAL narrow=$narrow from=$batchFrom to=$batchTo active=$batchMoving',
          );
          await sample('batch', 0);
          await t.pump(const Duration(microseconds: 16667));
          final batchFirst = await sample('batch', 1);
          if (!_before) {
            expect(batchMoving, isTrue);
            expect(batchFirst, lessThan(batchFrom));
            expect(batchFirst, greaterThan(batchTo));
          }
          for (int i = 2; i <= 9; i++) {
            await t.pump(const Duration(microseconds: 16667));
            await sample('batch', i);
          }
          // Metadata-only IME selection affinity update before next vsync:
          // identical text/offset, followed immediately by actual deletion.
          await settle('abcd');
          final affinityOrigin = visible().left;
          t.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: 'abcd',
              selection: TextSelection.collapsed(
                offset: 4,
                affinity: TextAffinity.upstream,
              ),
            ),
          );
          // Flutter preserves the existing downstream affinity when a
          // metadata-only IME update has the same actual selection extent.
          expect(c.text, 'abcd');
          expect(c.selection.extentOffset, 4);
          expect(c.selection.affinity, TextAffinity.downstream);
          send('abc');
          await t.pump();
          final affinityDestination = native().left;
          final affinityMoving = m.isCaretMoving;
          final affinityFirst = await sample('affinity', 0);
          await t.pump(const Duration(microseconds: 16667));
          final affinityNext = await sample('affinity', 1);
          {
            expect(affinityMoving, isTrue);
            expect(affinityFirst, closeTo(affinityOrigin, .15));
            expect(affinityNext, lessThan(affinityOrigin));
            expect(affinityNext, greaterThan(affinityDestination));
          }
          for (int i = 2; i <= 9; i++) {
            await t.pump(const Duration(microseconds: 16667));
            await sample('affinity', i);
          }
          // Actual sustained physical Backspace plus IME repeated values.
          await settle('iiiiiiiiii');
          var repeatedMoving = 0;
          for (var i = 0; i < 7; i++) {
            final old = c.text;
            await t.sendKeyEvent(LogicalKeyboardKey.backspace);
            await t.pump();
            expect(c.text, old.substring(0, old.length - 1));
            if (m.isCaretMoving) repeatedMoving++;
            await sample('repeat', i * 2);
            await t.pump(const Duration(microseconds: 16667));
            await sample('repeat', i * 2 + 1);
          }
          if (!_before) expect(repeatedMoving, 7);
          await t.pump(const Duration(milliseconds: 200));
          expect(visible(), native());
          // Native trailing preedit and its real replacement/commit remain
          // exactly the IME value. Decreasing native text is not delayed.
          await settle('');
          for (final text in ['n', 'ni', 'nih', 'ni', 'n']) {
            send(text, composing: TextRange(start: 0, end: text.length));
            await t.pump();
            expect(
              e.renderEditable.getRectForComposingRange(c.value.composing),
              isNotNull,
            );
            await t.pump(const Duration(microseconds: 16667));
            await sample('preedit', rows.length);
          }
          send('你');
          await t.pump();
          expect(c.value.composing, TextRange.empty);
          expect(c.text, '你');
          await t.pump(const Duration(milliseconds: 200));
          expect(visible(), native());
          // Cross-line and complex selection delete use correct native geometry.
          await settle('ab\nc');
          send('ab\n');
          await t.pump();
          await t.pump(const Duration(milliseconds: 180));
          final lineBefore = native();
          send('ab');
          await t.pump();
          expect(native().top, lessThan(lineBefore.top));
          expect(visible().left, native().left);
          await t.pump(const Duration(milliseconds: 190));
          expect(visible(), native());
          await settle('abcd');
          send(
            'abcd',
            selection: const TextSelection(baseOffset: 1, extentOffset: 3),
          );
          await t.pump();
          expect(m.isCaretMoving, isFalse);
          send('ad', selection: const TextSelection.collapsed(offset: 1));
          await t.pump();
          expect(m.isCaretMoving, isFalse);
          expect(visible(), native());
          expect(c.text, 'ad');
          // Interactive keyboard inset does not replace the connection/editor.
          t.view.viewInsets = FakeViewPadding(
            bottom: (narrow ? 280 : 330) * t.view.devicePixelRatio,
          );
          await t.pump(const Duration(milliseconds: 16));
          expect(w.focusNode.hasFocus, isTrue);
          expect(t.state<EditableTextState>(ef), same(e));
          expect(c.text, 'ad');
          t.view.resetViewInsets();
          await t.pump(const Duration(milliseconds: 16));
          appearance.setMotion(MotionStyle.off);
          await t.pump();
          await t.pump();
          send('a');
          await t.pump();
          expect(m.isCaretMoving, isFalse);
          expect(e.renderEditable.foregroundPainter, isNull);
          expect(e.renderEditable.cursorColor!.a, greaterThan(0));
          expect(t.takeException(), isNull);
          final result = {
            'narrow': narrow,
            'before': _before,
            'wrong_way': wrongWay,
            'batch_moving': batchMoving,
            'affinity_moving': affinityMoving,
            'repeat_moving': repeatedMoving,
            'samples': rows,
          };
          final dir = advancedCaptureDirectory(t);
          if (dir != null) {
            dir.createSync(recursive: true);
            File(
              '${dir.path}/caret-trace.json',
            ).writeAsStringSync(jsonEncode(result));
          }
          print(
            'CARET_DELETE_ACTUAL_SUMMARY ${jsonEncode({...result}..remove('samples'))}',
          );
          if (_before) {
            expect(
              wrongWay,
              greaterThan(0),
              reason: 'original opposite velocity bug is actually reproducible',
            );
            expect(
              batchMoving,
              isFalse,
              reason: 'original repeat batch dropped smoothing',
            );
          }
        } finally {
          final traceDir = advancedCaptureDirectory(t);
          if (traceDir != null) {
            traceDir.createSync(recursive: true);
            File(
              '${traceDir.path}/caret-partial-trace.json',
            ).writeAsStringSync(jsonEncode(rows));
          }
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          store.dispose();
          appearance.dispose();
          messenger.setMockMethodCallHandler(channel, null);
        }
      },
    );
  }
}

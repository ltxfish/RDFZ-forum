// Actual app composer; synthetic test-clock geometry, not physical display FPS.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'advanced_test_support.dart';

const _newMotion = bool.fromEnvironment('RDFZ_CARET_NEW');
const _fastFeedback = bool.fromEnvironment('RDFZ_CARET_FAST_BRIDGE');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final narrow in [false, true]) {
    testWidgets(
      'actual offline composer retarget velocity, native IME and motion mode at ${narrow ? '320/200%' : '396'}',
      (t) async {
        advancedViewport(t, narrow: narrow);
        await advancedCjk(t);
        const channel = MethodChannel('campus.local');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'read') return '{}';
          return null;
        });
        final store = ForumStore(channel: channel);
        final appearance = AppearanceController.memory(initialDark: !narrow);
        final boundary = GlobalKey();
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
          await t.pump();
          await t.pumpAndSettle();
          final compose = find.byKey(const Key('nav-compose')).hitTestable();
          expect(compose, findsOneWidget);
          await t.tap(compose);
          await t.pumpAndSettle();
          final field = find.byType(MotionTextField).hitTestable().last;
          final editable = find.descendant(
            of: field,
            matching: find.byType(EditableText),
          );
          final textField = find.descendant(
            of: field,
            matching: find.byType(TextField),
          );
          expect(editable, findsOneWidget);
          await t.showKeyboard(textField);
          await t.pump();
          await t.pump();
          final editor = t.state<EditableTextState>(editable);
          final motion = t.state<MotionTextFieldState>(field);
          final state = t.widget<MotionTextField>(field);
          expect(state.focusNode.hasFocus, isTrue);
          expect(appearance.motion, MotionStyle.vivid);
          Rect native() => editor.renderEditable.getLocalRectForCaret(
            editor.textEditingValue.selection.extent,
          );
          double visible() => motion.paintedCaretRect!.left;
          void send(String text, {TextRange composing = TextRange.empty}) =>
              t.testTextInput.updateEditingValue(
                TextEditingValue(
                  text: text,
                  selection: TextSelection.collapsed(offset: text.length),
                  composing: composing,
                ),
              );
          Future<void> capture(String name) async {
            if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null) {
              await advancedShot(
                t,
                boundary,
                name: '${narrow ? 'narrow' : 'ordinary'}-$name',
              );
            }
          }

          Future<void> settle(String text) async {
            send(text);
            await t.pump();
            await t.pump(const Duration(milliseconds: 240));
            await t.pump();
            expect(state.controller.text, text);
            expect(t.state<EditableTextState>(editable), same(editor));
            expect(motion.isCaretMoving, isFalse);
            expect(motion.paintedCaretRect, native());
          }

          final records = <Map<String, Object?>>[];
          Future<void> seam(
            String label,
            String initial,
            String first,
            String second, {
            bool expectReverse = false,
          }) async {
            await settle(initial);
            final origin = native().left;
            send(first);
            await t.pump();
            final firstTarget = native().left;
            expect(firstTarget, isNot(origin));
            expect(motion.isCaretMoving, isTrue);
            await t.pump(const Duration(milliseconds: 48));
            final earlier = visible();
            await t.pump(const Duration(milliseconds: 4));
            final last = visible();
            final v0 = (last - earlier) / 4;
            expect(v0.abs(), greaterThan(.005));
            await capture('$label-before');
            send(second);
            await t.pump();
            final nowTarget = native().left;
            expect(state.controller.text, second);
            expect(state.controller.selection.extentOffset, second.length);
            expect(t.state<EditableTextState>(editable), same(editor));
            expect(motion.isCaretMoving, isTrue);
            final firstPaint = visible();
            expect(firstPaint, closeTo(last, .1));
            if (expectReverse)
              expect((nowTarget - firstPaint) * v0, lessThan(0));
            await t.pump(const Duration(milliseconds: 4));
            final next = visible();
            final v1 = (next - firstPaint) / 4;
            final jump = (v1 - v0).abs();
            final trace = <String, Object?>{
              'mode': appearance.motion.name,
              'label': label,
              'before_velocity_dp_per_ms': v0,
              'after_velocity_dp_per_ms': v1,
              'speed_seam_dp_per_ms': jump,
              'native_target_x': nowTarget,
              'visual_x_at_retarget': firstPaint,
              'first_visual_x_4ms': next,
            };
            records.add(trace);
            if (expectReverse) {
              expect(
                (next - firstPaint) * (nowTarget - firstPaint),
                greaterThan(0),
                reason:
                    'A real backspace must immediately retarget toward the new native caret, not continue its old insertion velocity.',
              );
            } else if (_newMotion) {
              expect(
                jump,
                lessThan(.12 * (narrow ? 2 : 1)),
                reason:
                    'Same-direction retarget keeps visual velocity; native geometry remains exact.',
              );
            }
            await capture('$label-after-4ms');
            var samples = 0;
            var previousVisual = next;
            for (var i = 0; i < 12; i++) {
              await t.pump(const Duration(milliseconds: 12));
              expect(native().left, nowTarget);
              expect(state.controller.text, second);
              expect(t.state<EditableTextState>(editable), same(editor));
              if (expectReverse) {
                final sign = (nowTarget - firstPaint).sign;
                expect(
                  (visible() - previousVisual) * sign,
                  greaterThanOrEqualTo(-.025),
                );
                expect(
                  (nowTarget - visible()) * sign,
                  greaterThanOrEqualTo(-.025),
                );
              }
              previousVisual = visible();
              if ((visible() - nowTarget).abs() > .05) samples++;
              if (i == 2) {
                // Four plus three 12ms simulated frame steps: actual
                // painted geometry at 40ms after the native retarget.
                final x40 = visible();
                final covered = (x40 - firstPaint) / (nowTarget - firstPaint);
                trace['actual_x_40ms'] = x40;
                trace['target_fraction_40ms'] = covered;
                if (_fastFeedback) {
                  expect(
                    covered,
                    greaterThan(.60),
                    reason:
                        'Velocity continuity must not slow the visual feedback of the existing original curve.',
                  );
                  if (!expectReverse)
                    expect(jump, lessThan(.055 * (narrow ? 2 : 1)));
                }
              }
              if ([2, 5, 8].contains(i)) await capture('$label-after-${i + 1}');
            }
            expect(samples, greaterThan(0));
            await t.pump(const Duration(milliseconds: 120));
            expect(motion.isCaretMoving, isFalse);
            expect(motion.paintedCaretRect, native());
            await capture('$label-settled');
          }

          // Vivid is production default. Verify same-side retarget and a
          // physically interrupted deletion while the actual insertion cursor
          // already advanced past its previous endpoint.
          await seam('vivid-forward', 'ab', 'abc', 'abcd');
          await seam(
            'vivid-reverse',
            'abcd',
            'abcde',
            'abcd',
            expectReverse: true,
          );
          appearance.setMotion(MotionStyle.quick);
          await t.pump();
          await seam('quick-forward', 'ab', 'abc', 'abcd');
          await settle('');
          send('ni', composing: const TextRange(start: 0, end: 2));
          await t.pump();
          expect(
            state.controller.value.composing,
            const TextRange(start: 0, end: 2),
          );
          expect(
            editor.renderEditable.getRectForComposingRange(
              state.controller.value.composing,
            ),
            isNotNull,
          );
          await t.pump(const Duration(milliseconds: 25));
          send('你');
          await t.pump();
          expect(
            state.controller.value,
            const TextEditingValue(
              text: '你',
              selection: TextSelection.collapsed(offset: 1),
            ),
          );
          expect(t.state<EditableTextState>(editable), same(editor));
          // Mid-flight off setting must immediately restore native cursor.
          appearance.setMotion(MotionStyle.off);
          await t.pump();
          await t.pump();
          expect(motion.isCaretMoving, isFalse);
          expect(editor.renderEditable.foregroundPainter, isNull);
          expect(editor.renderEditable.cursorColor!.a, greaterThan(0));
          expect(state.focusNode.hasFocus, isTrue);
          expect(t.takeException(), isNull);
          print(
            'OFFLINE_CARET_RETARGET ${jsonEncode({'narrow_200': narrow, 'expected_new': _newMotion, 'samples': records})}',
          );
        } finally {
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

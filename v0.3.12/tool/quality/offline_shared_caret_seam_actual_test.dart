// Independent integration seam: same native caret in real Search and reply sheet.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'advanced_test_support.dart';

Finder _sem(String label) => find
    .byWidgetPredicate(
      (w) =>
          w is Semantics &&
          w.properties.button == true &&
          (w.properties.label == label ||
              (w.properties.label ?? '').startsWith('$label，')),
    )
    .hitTestable();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final narrow in [false, true]) {
    testWidgets(
      'integrated offline Search and reply preserve shared native caret, ${narrow ? '320/200' : '396'}',
      (t) async {
        advancedViewport(t, narrow: narrow);
        await advancedCjk(t);
        const c = MethodChannel('campus.local');
        final m =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        m.setMockMethodCallHandler(
          c,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        final s = ForumStore(channel: c);
        final appearance = AppearanceController.memory(initialDark: !narrow);
        final boundary = GlobalKey();
        final traces = <Map<String, Object?>>[];
        await s.load();
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: ForumApp(store: s, appearance: appearance),
            ),
          );
          await t.pump();
          await t.pumpAndSettle();
          Future<void> shot(String title) async {
            if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null) {
              await advancedShot(
                t,
                boundary,
                name: '${narrow ? 'narrow' : 'ordinary'}-$title',
              );
            }
          }

          Future<void> probe(Finder field, String name) async {
            final motionFinder = find.descendant(
              of: field,
              matching: find.byType(MotionTextField),
              matchRoot: true,
            );
            final editableFinder = find.descendant(
              of: field,
              matching: find.byType(EditableText),
              matchRoot: true,
            );
            final textField = find.descendant(
              of: field,
              matching: find.byType(TextField),
              matchRoot: true,
            );
            expect(motionFinder, findsOneWidget);
            expect(editableFinder, findsOneWidget);
            await t.showKeyboard(textField);
            await t.pump();
            await t.pump();
            final editor = t.state<EditableTextState>(editableFinder);
            final motion = t.state<MotionTextFieldState>(motionFinder);
            final w = t.widget<MotionTextField>(motionFinder);
            expect(w.focusNode.hasFocus, isTrue);
            void send(String text, {TextRange composing = TextRange.empty}) =>
                t.testTextInput.updateEditingValue(
                  TextEditingValue(
                    text: text,
                    selection: TextSelection.collapsed(offset: text.length),
                    composing: composing,
                  ),
                );
            Rect native() => editor.renderEditable.getLocalRectForCaret(
              editor.textEditingValue.selection.extent,
            );
            send('ab');
            await t.pump();
            await t.pump(const Duration(milliseconds: 200));
            await t.pump();
            expect(motion.paintedCaretRect, native());
            send('abc');
            await t.pump();
            expect(motion.isCaretMoving, isTrue);
            await t.pump(const Duration(milliseconds: 48));
            final earlier = motion.paintedCaretRect!.left;
            await t.pump(const Duration(milliseconds: 4));
            final last = motion.paintedCaretRect!.left;
            final v0 = (last - earlier) / 4;
            send('abcd');
            await t.pump();
            expect(w.controller.text, 'abcd');
            expect(w.controller.selection.extentOffset, 4);
            expect(t.state<EditableTextState>(editableFinder), same(editor));
            final dest = native();
            final first = motion.paintedCaretRect!.left;
            expect(first, closeTo(last, .12));
            await t.pump(const Duration(milliseconds: 4));
            final v1 = (motion.paintedCaretRect!.left - first) / 4;
            final seam = (v1 - v0).abs();
            traces.add({
              'field': name,
              'narrow': narrow,
              'before': v0,
              'after': v1,
              'seam_dp_per_ms': seam,
            });
            expect(seam, lessThan(.12 * (narrow ? 2 : 1)));
            expect(native(), dest);
            await shot('$name-4ms');
            await t.pump(const Duration(milliseconds: 180));
            await t.pump();
            expect(motion.isCaretMoving, isFalse);
            expect(motion.paintedCaretRect, native());
            send('ni', composing: const TextRange(start: 0, end: 2));
            await t.pump();
            expect(
              w.controller.value.composing,
              const TextRange(start: 0, end: 2),
            );
            expect(
              editor.renderEditable.getRectForComposingRange(
                w.controller.value.composing,
              ),
              isNotNull,
            );
            send('你');
            await t.pump();
            expect(
              w.controller.value,
              const TextEditingValue(
                text: '你',
                selection: TextSelection.collapsed(offset: 1),
              ),
            );
            expect(t.state<EditableTextState>(editableFinder), same(editor));
            await t.pump(const Duration(milliseconds: 200));
            await t.pump();
            await shot('$name-cjk');
            // Clear with real platform editing update, no publication or save.
            send('');
            await t.pumpAndSettle();
            expect(w.controller.text, isEmpty);
            expect(t.takeException(), isNull);
          }

          final search = _sem('搜索');
          expect(search, findsOneWidget);
          await t.tap(search);
          await t.pumpAndSettle();
          await t.tap(find.byKey(const Key('search-live-field')).hitTestable());
          await t.pumpAndSettle();
          await probe(find.byKey(const Key('search-live-field')), 'search');
          // The first real back with an active search input must dismiss IME/
          // editing without selecting home, then the actual home button works.
          t.view.viewInsets = const FakeViewPadding(bottom: 400);
          await t.pump(const Duration(milliseconds: 32));
          final shell = t.state<HomeShellState>(find.byType(HomeShell));
          expect(shell.index, HomeShell.search);
          // Exercise the real WidgetsBinding platform back callback in the widget harness.
          // ignore: invalid_use_of_protected_member
          await t.binding.handlePopRoute();
          t.view.resetViewInsets();
          await t.pumpAndSettle();
          expect(shell.index, HomeShell.search);
          final home = _sem('首页');
          expect(home, findsOneWidget);
          await t.tap(home);
          await t.pumpAndSettle();
          expect(shell.index, HomeShell.home);
          final card = find.byType(PostTile).hitTestable().first;
          final reply = find
              .descendant(of: card, matching: _sem('回复'))
              .hitTestable();
          expect(reply, findsOneWidget);
          await t.ensureVisible(reply);
          await t.tap(reply);
          await t.pumpAndSettle();
          final field = find.byKey(const Key('discussion-input'));
          expect(field, findsOneWidget);
          await t.tap(field);
          await t.pumpAndSettle();
          await probe(field, 'reply');
          final button = find.byTooltip('保存回复').hitTestable();
          expect(button, findsOneWidget);
          expect(t.getSize(button).shortestSide, greaterThanOrEqualTo(48));
          print('RDFZ_SHARED_CARET_SEAMS ${jsonEncode(traces)}');
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          s.dispose();
          appearance.dispose();
          m.setMockMethodCallHandler(c, null);
        }
      },
    );
  }
}

// Exact production expanded reply. A/B remove an empty 52dp toolbar from
// text-only replies without ever losing the actual character guard. Both
// candidates expose the true count to assistive technology.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/cd_common.dart';
import 'package:tweaxy/compose_detail/cd_style.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'advanced_test_support.dart';
import 'offline_0312_reply_handoff_test.dart' as actual;

String get style => Platform.environment['OFFLINE_REPLY_COUNTER_STYLE'] ?? 'B';
const step = Duration(microseconds: 16667);

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'expanded reply true counter aesthetic ${narrow ? '320/200' : '396'}',
      (t) async {
        final (store, appearance, root, disk) = await actual.mount(
          t,
          narrow: narrow,
        );
        final tag = narrow ? 'narrow-dark' : 'light';
        final semantics = t.ensureSemantics();
        try {
          if (!narrow) {
            appearance.setMode(CampusAppearanceMode.light);
            await qaSettle(t);
          }
          await actual.openReply(t, half: false);
          await t.enterText(actual.nativeCompact, '第一行\n第二行');
          await qaSettle(t);
          await t.tap(find.byTooltip('全屏回复').hitTestable());
          await qaSettle(t);
          final native = find.descendant(
            of: actual.expanded,
            matching: find.byType(EditableText),
          );
          final editor = t.state<EditableTextState>(native);
          // Drive the exact expanded native input connection, not the
          // offstage compact platform editing lease.
          await t.showKeyboard(
            find.ancestor(of: native, matching: find.byType(TextField)).first,
          );
          await t.pump();
          expect(t.state<EditableTextState>(native), same(editor));
          final oldReplies = store.replies.length;
          final countFooter = find.byKey(
            const ValueKey('expanded-reply-length-state'),
          );
          final localStatus = find.descendant(
            of: actual.expanded,
            matching: find.text('仅本机保存'),
          );
          final ring = find.descendant(
            of: actual.expanded,
            matching: find.byType(CdCharRing),
          );
          void write(String text, {TextRange composing = TextRange.empty}) =>
              t.testTextInput.updateEditingValue(
                TextEditingValue(
                  text: text,
                  selection: TextSelection.collapsed(offset: text.length),
                  composing: composing,
                ),
              );
          Rect? keyboardFooter;
          Future<void> verify(String name, int length) async {
            final left = CdDims.charLimit - length;
            expect(t.state<EditableTextState>(native), same(editor));
            expect(editor.widget.controller.text.characters.length, length);
            // Counter must be a real length, not a fake loading curve.
            if (style == '0') {
              expect(ring, findsOneWidget);
              expect(t.widget<CdCharRing>(ring).length, length);
            } else {
              expect(ring, findsNothing);
              expect(countFooter, findsOneWidget);
              expect(
                find.bySemanticsLabel(
                  '仅本机保存。已输入 $length 字，最多 ${CdDims.charLimit} 字。'
                  '${left < 0 ? '超出 ${-left} 字' : '剩余 $left 字'}',
                ),
                findsOneWidget,
              );
              expect(localStatus.hitTestable(), findsOneWidget);
              final available =
                  t.view.physicalSize.height / t.view.devicePixelRatio -
                  t.view.viewInsets.bottom / t.view.devicePixelRatio;
              final footer = t.getRect(countFooter);
              expect(footer.bottom, lessThanOrEqualTo(available + .5));
              expect(footer.width, greaterThan(200));
              if (t.view.viewInsets.bottom > 0) {
                keyboardFooter ??= footer;
                expect(
                  footer.height,
                  closeTo(keyboardFooter!.height, .25),
                  reason:
                      'the real threshold must not consume an additional keyboard-visible line',
                );
                expect(footer.top, closeTo(keyboardFooter!.top, .25));
              }
              final countText = find.descendant(
                of: countFooter,
                matching: find.text(
                  left < 0
                      ? '超${-left}字'
                      : left <= CdDims.ringWarnAt
                      ? '余$left字'
                      : '$length / ${CdDims.charLimit}',
                ),
              );
              if (style == 'A' || left <= CdDims.ringWarnAt) {
                expect(countText.hitTestable(), findsOneWidget);
                expect(
                  footer.inflate(.25).contains(t.getRect(countText).center),
                  isTrue,
                );
                expect(
                  t.getRect(countText).overlaps(t.getRect(localStatus)),
                  isFalse,
                );
              } else {
                expect(countText, findsNothing);
              }
              print(
                'R15_COUNTER $tag style=$style length=$length footer=$footer available=$available countVisible=${countText.evaluate().length}',
              );
            }
            expect(
              t.getSize(actual.submitButton).height,
              greaterThanOrEqualTo(48),
            );
            expect(t.takeException(), isNull);
            await advancedShot(t, root, name: '$tag-$name');
          }

          const one = '第一行\n第二行';
          expect(editor.widget.controller.text, one);
          // The original true controller still owns native typing and selection.
          await verify('00-short', one.characters.length);
          final inset = t.view.viewInsets;
          t.view.viewInsets = FakeViewPadding(bottom: narrow ? 480 : 520);
          await t.pump(step);
          final source259 = List<String>.filled(259, '字').join();
          write(source259);
          await t.pump();
          await verify('01-before-warning-first', 259);
          write('${source259}字');
          await t.pump();
          await verify('02-threshold-first', 260);
          // One real multi-codepoint grapheme is still one character; no
          // synthetic hidden counter or change to the native controller.
          write('${source259}👩‍👩‍👧‍👦');
          await t.pump();
          await verify('02b-grapheme-native', 260);
          final payload = List<String>.filled(280, '字').join();
          write(payload);
          await t.pump();
          await verify('03-limit-first', 280);
          expect(t.widget<CdPill>(actual.submit).onTap, isNotNull);
          write('${payload}字');
          await t.pump();
          await verify('04-over-limit-first', 281);
          expect(t.widget<CdPill>(actual.submit).onTap, isNull);
          final preWrites = disk.writes;
          await t.tap(actual.submitButton, warnIfMissed: false);
          await t.pump();
          expect(disk.writes, preWrites);
          expect(store.replies.length, oldReplies);
          // At the real limit the unconfirmed native Chinese preedit still
          // cannot submit, even though its character count fits.
          const preedit = TextRange(start: 279, end: 280);
          write(payload, composing: preedit);
          await t.pump();
          await verify('05-native-composition', 280);
          expect(editor.widget.controller.value.composing, preedit);
          expect(t.widget<CdPill>(actual.submit).onTap, isNull);
          write(payload);
          await t.pump();
          await verify('06-delete-valid-first', 280);
          expect(t.widget<CdPill>(actual.submit).onTap, isNotNull);
          t.view.viewInsets = inset;
          await t.pump(step);
          // True 280-character reply: no painted fake validation or send.
          final gate = disk.nextSave = Completer<Object?>();
          final writes = disk.writes;
          await t.tap(actual.submitButton.hitTestable());
          await t.pump();
          expect(disk.nextSave, isNull);
          expect(disk.writes, writes + 1);
          final pending = store.replies.singleWhere((r) => r.body == payload);
          expect(actual.reply(pending.id, offstage: true), findsNothing);
          for (var i = 0; i < 18; i++) await t.pump(step);
          expect(find.byType(SendOutcomeFeedback), findsOneWidget);
          expect(
            t
                .widget<SendOutcomeFeedback>(find.byType(SendOutcomeFeedback))
                .phase,
            SendOutcomePhase.loading,
          );
          await advancedShot(t, root, name: '$tag-07-real-limit-pending');
          gate.complete(null);
          await t.pump();
          await t.pump();
          expect(store.replies.where((r) => r.body == payload), hasLength(1));
          expect(
            t
                .widget<SendOutcomeFeedback>(find.byType(SendOutcomeFeedback))
                .phase,
            SendOutcomePhase.success,
          );
          await advancedShot(t, root, name: '$tag-08-real-limit-ack-first');
          await qaSettle(t);
          expect(actual.expanded, findsNothing);
          expect(store.replies.length, oldReplies + 1);
        } finally {
          semantics.dispose();
          await actual.finish(t, store, appearance);
        }
      },
    );
  }
}

// Actual offline discussion route: closing a reply sheet cannot turn a
// native IME candidate into a confirmed sendable draft in a second editor.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'advanced_test_support.dart';
import 'offline_0312_reply_handoff_test.dart' as fixture;

bool get baseline =>
    Platform.environment['RDFZ_REPLY_PREEDIT_CLOSE_BASELINE'] == '1';

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'real compact reply ${narrow ? '320-200' : '396'} close and reopen keeps only confirmed native draft',
      (t) async {
        final (store, appearance, root, disk) = await fixture.mount(
          t,
          narrow: narrow,
        );
        Completer<Object?>? outstanding;
        try {
          await fixture.openReply(t, half: true);
          final original = t.state<EditableTextState>(fixture.nativeCompact);
          final controller = original.widget.controller;
          await t.showKeyboard(fixture.nativeCompact);
          const committed = '保留已完成';
          fixture.ime(t, committed, 2);
          await qaSettle(t);
          expect(controller.text, committed);
          expect(
            controller.selection,
            const TextSelection.collapsed(offset: 2),
          );
          const preedit = '保留已完成ni';
          fixture.ime(
            t,
            preedit,
            preedit.length,
            composing: TextRange(start: committed.length, end: preedit.length),
          );
          await t.pump();
          expect(controller.text, preedit);
          expect(
            controller.value.composing,
            TextRange(start: committed.length, end: preedit.length),
          );
          final disabled = t.widget<IconButton>(
            find.byWidgetPredicate(
              (w) => w is IconButton && w.tooltip == '全屏回复',
            ),
          );
          expect(
            disabled.onPressed,
            isNull,
            reason: 'active native composing blocks editor hand-off',
          );
          final priorWrites = disk.writes;
          final previousReplies = store.replies
              .where((r) => r.postId == fixture.postId)
              .length;
          var clearedByFocus = false;
          controller.addListener(() {
            if (controller.text == preedit &&
                controller.value.composing.isCollapsed) {
              clearedByFocus = true;
            }
          });
          await advancedShot(t, root, name: 'reply-preedit-active');
          // This is the actual close command; do not inject any native commit.
          await t.tap(find.byTooltip('关闭讨论').hitTestable());
          await qaSettle(t);
          expect(fixture.sheet, findsNothing);
          expect(disk.writes, priorWrites);
          await fixture.openReply(t, half: true);
          final returned = t.state<EditableTextState>(fixture.nativeCompact);
          expect(identical(returned, original), isFalse);
          final now = returned.widget.controller.value;
          debugPrint(
            'R7_REPLY_PREEDIT_CLOSE narrow=$narrow beforeFocusCollapse=$clearedByFocus actual=${now.text} range=${now.composing} selection=${now.selection}',
          );
          expect(now.composing, TextRange.empty);
          if (baseline) {
            expect(
              now.text,
              preedit,
              reason:
                  'old shared draft copied unfinished text without composing metadata',
            );
          } else {
            expect(
              now.text,
              committed,
              reason: 'no native confirmation was provided for the suffix',
            );
            expect(now.selection, const TextSelection.collapsed(offset: 2));
          }
          expect(disk.writes, priorWrites);
          await advancedShot(t, root, name: 'reply-reopened-draft');
          // Real explicit send only after a confirmed native edit, never the
          // discarded preedit. Preserve the ordinary draft/permission path.
          const actual = '后来确认的回复';
          await t.showKeyboard(fixture.nativeCompact);
          final send = find.byWidgetPredicate(
            (w) => w is IconButton && w.tooltip == '保存回复',
          );
          fixture.ime(
            t,
            actual,
            actual.length,
            composing: TextRange(start: actual.length - 2, end: actual.length),
          );
          await t.pump();
          expect(t.widget<IconButton>(send).onPressed, isNull);
          // Genuine same-text native confirmation while focused must commit,
          // unlike Flutter's automatic blur cancellation.
          fixture.ime(t, actual, actual.length);
          await t.pump();
          expect(t.widget<IconButton>(send).onPressed, isNotNull);
          final gate = outstanding = disk.nextSave = Completer<Object?>();
          await t.tap(send.hitTestable());
          await t.pump();
          expect(
            disk.nextSave,
            isNull,
            reason: 'actual first write is in flight',
          );
          if (!baseline) {
            // New native preedit while the confirmed old reply is saving.
            // ACK cannot clear or confirm these newly entered characters.
            await t.showKeyboard(fixture.nativeCompact);
            const nextCandidate = '下一条ni';
            fixture.ime(
              t,
              nextCandidate,
              nextCandidate.length,
              composing: const TextRange(start: 3, end: 5),
            );
            await t.pump();
            expect(
              t
                  .state<EditableTextState>(fixture.nativeCompact)
                  .widget
                  .controller
                  .value
                  .composing,
              const TextRange(start: 3, end: 5),
            );
            gate.complete(null);
            await qaSettle(t);
            final native = t
                .state<EditableTextState>(fixture.nativeCompact)
                .widget
                .controller;
            expect(native.text, nextCandidate);
            expect(native.value.composing, const TextRange(start: 3, end: 5));
            expect(t.widget<IconButton>(send).onPressed, isNull);
            await advancedShot(
              t,
              root,
              name: 'reply-old-ack-keeps-new-native-preedit',
            );
            const nextConfirmed = '下一条你好';
            fixture.ime(t, nextConfirmed, nextConfirmed.length);
            await t.pump();
            expect(t.widget<IconButton>(send).onPressed, isNotNull);
            await t.tap(send.hitTestable());
            await qaSettle(t);
            final records = store.replies
                .where((r) => r.postId == fixture.postId)
                .toList();
            expect(records.length, previousReplies + 2);
            expect(records.where((r) => r.body == nextConfirmed), hasLength(1));
            expect(records.where((r) => r.body == nextCandidate), isEmpty);
            expect(records.where((r) => r.body == actual), hasLength(1));
            expect(records.where((r) => r.body == preedit), isEmpty);
          } else {
            gate.complete(null);
            await qaSettle(t);
            final records = store.replies
                .where((r) => r.postId == fixture.postId)
                .toList();
            expect(records.length, previousReplies + 1);
            expect(records.where((r) => r.body == actual), hasLength(1));
            expect(records.where((r) => r.body == preedit), isEmpty);
          }
          expect(t.takeException(), isNull);
        } finally {
          if (outstanding != null && !outstanding.isCompleted)
            outstanding.complete(null);
          await t.pump();
          await fixture.finish(t, store, appearance);
        }
      },
    );
  }
}

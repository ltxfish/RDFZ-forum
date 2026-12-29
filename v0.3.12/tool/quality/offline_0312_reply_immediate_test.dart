// Actual 0.3.12 local composer / discussion. Logical durable ACK must not
// wait for a route's reverse animation, but the native focus lease must not
// be requested while the outgoing editable route is still being removed.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'advanced_test_support.dart';
import 'offline_0312_reply_handoff_test.dart' as actual;

bool get strict => Platform.environment['OFFLINE_REPLY_IMMEDIATE'] == '1';
Finder get liveRoute => find.byType(ComposeScreen, skipOffstage: false);

void main() {
  for (final half in [true, false]) {
    testWidgets(
      '0312 ${half ? 'sheet' : 'detail narrow reduced'} real ACK and controls do not wait animation',
      (t) async {
        final (store, appearance, root, disk) = await actual.mount(
          t,
          narrow: !half,
          reduced: !half,
        );
        final name = half ? 'half' : 'detail';
        const payload = '这是一条真正提交的回复。';
        try {
          await actual.openReply(t, half: half);
          final old = actual.reply(actual.oldId);
          if (!half) {
            // At 320/200 the real sliver initially has only the long header
            // and first reply allocated. Read the older reply via the actual
            // vertical list, not a programmatic route or synthetic row.
            final list = find.byType(ListView).hitTestable().first;
            final scroll = find
                .descendant(
                  of: list,
                  matching: find.byWidgetPredicate(
                    (w) =>
                        w is Scrollable &&
                        w.axisDirection == AxisDirection.down,
                  ),
                )
                .first;
            await t.scrollUntilVisible(old, 130, scrollable: scroll);
            await qaSettle(t);
            expect(old.hitTestable(), findsOneWidget);
          }
          final original = t.element(actual.nativeCompact);
          final oldElement = t.element(old);
          await t.enterText(actual.nativeCompact, '展开前草稿');
          await qaSettle(t);
          await actual.expand(t, root, name, motion: half);
          await t.enterText(actual.nativeExpanded, payload);
          await qaSettle(t);
          final gate = disk.nextSave = Completer<Object?>();
          final writes = disk.writes;
          await t.tap(actual.submitButton.hitTestable());
          await t.pump();
          // No elaboration animation or loading preference is allowed to
          // postpone the actual write or actionable busy state.
          expect(disk.writes, writes + 1);
          expect(disk.nextSave, isNull);
          expect(t.widget<TextButton>(actual.submitButton).onPressed, isNull);
          await actual.span(t, 11);
          expect(find.text('正在加载'), findsOneWidget);
          final committed = store.replies.singleWhere((r) => r.body == payload);
          expect(actual.reply(committed.id, offstage: true), findsNothing);
          await advancedShot(t, root, name: '$name-01-real-pending');
          gate.complete(null);
          int? firstAck, firstRow, firstRemoved, firstControl, firstFocus;
          for (var i = 0; i < 32; i++) {
            await actual.frame(
              t,
              root,
              '$name-02-ack-${i.toString().padLeft(2, '0')}',
            );
            final receipt = find.byType(SendOutcomeFeedback);
            if (receipt.evaluate().isNotEmpty &&
                t.widget<SendOutcomeFeedback>(receipt).phase ==
                    SendOutcomePhase.success) {
              firstAck ??= i;
            }
            if (actual
                .reply(committed.id, offstage: true)
                .evaluate()
                .isNotEmpty) {
              firstRow ??= i;
            }
            if (liveRoute.evaluate().isEmpty) firstRemoved ??= i;
            if (actual.nativeCompact.hitTestable().evaluate().isNotEmpty) {
              firstControl ??= i;
            }
            if (actual.nativeCompact.evaluate().isNotEmpty &&
                t
                    .widget<EditableText>(actual.nativeCompact)
                    .focusNode
                    .hasFocus) {
              firstFocus ??= i;
            }
          }
          print(
            'OFF0312_REPLY_IMMEDIATE $name ackFrame=$firstAck rowFrame=$firstRow routeRemoved=$firstRemoved compactHit=$firstControl focused=$firstFocus',
          );
          expect(firstAck, isNotNull);
          expect(firstRow, isNotNull);
          expect(firstRemoved, isNotNull);
          expect(firstControl, isNotNull);
          if (strict) {
            expect(
              firstRow!,
              lessThanOrEqualTo(firstAck! + 1),
              reason:
                  'real underlying reply exists with ACK; never wait for exit',
            );
            if (half) expect(firstRow, lessThan(firstRemoved!));
            expect(firstControl!, lessThanOrEqualTo(firstRemoved! + 1));
          }
          expect(actual.expanded, findsNothing);
          expect(actual.reply(committed.id), findsOneWidget);
          expect(t.element(old), same(oldElement));
          expect(t.element(actual.nativeCompact), same(original));
          expect(
            t.widget<EditableText>(actual.nativeCompact).controller.text,
            isEmpty,
          );
          expect(store.replies.where((r) => r.body == payload), hasLength(1));
          // The visible terminal HUD has not expired. Next real input remains
          // hittable and receives text without waiting for its exit animation.
          expect(find.byType(SendOutcomeFeedback), findsOneWidget);
          expect(actual.nativeCompact.hitTestable(), findsOneWidget);
          await t.tap(actual.nativeCompact.hitTestable());
          await t.enterText(actual.nativeCompact, '下一条草稿马上可编辑');
          await t.pump();
          expect(
            t.widget<EditableText>(actual.nativeCompact).controller.text,
            '下一条草稿马上可编辑',
          );
          expect(store.replies.where((r) => r.body == payload), hasLength(1));
          await advancedShot(t, root, name: '$name-03-next-edit');
          await qaSettle(t);
        } finally {
          await actual.finish(t, store, appearance);
        }
      },
    );
  }

  testWidgets(
    '0312 collapse restores native focus only after actual outgoing lease ends',
    (t) async {
      final (store, appearance, root, _) = await actual.mount(t);
      try {
        await actual.openReply(t, half: true);
        final original = t.state<EditableTextState>(actual.nativeCompact);
        await t.enterText(actual.nativeCompact, '一段草稿');
        await qaSettle(t);
        await actual.expand(t, root, 'collapse');
        await t.enterText(actual.nativeExpanded, '收起不等待文字');
        actual.ime(t, '收起不等待文字', 3);
        await qaSettle(t);
        final outgoing = t.state<EditableTextState>(actual.nativeExpanded);
        expect(
          outgoing.widget.controller,
          isNot(same(original.widget.controller)),
        );
        expect(original.widget.controller.text, '收起不等待文字');
        final route = ModalRoute.of(t.element(actual.nativeExpanded))!;
        var completed = false;
        unawaited(route.completed.then<void>((_) => completed = true));
        await t.tap(find.byTooltip('收起回复').hitTestable());
        for (var i = 0; i < 24; i++) {
          await actual.frame(
            t,
            root,
            'collapse-01-${i.toString().padLeft(2, '0')}',
          );
          expect(original.widget.controller.text, '收起不等待文字');
          expect(original.widget.controller.selection.extentOffset, 3);
          if (!completed) {
            expect(
              original.widget.focusNode.hasFocus,
              false,
              reason:
                  'different native EditableTexts cannot both own the IME route',
            );
          }
        }
        await qaSettle(t);
        expect(liveRoute, findsNothing);
        expect(original.widget.focusNode.hasFocus, true);
        expect(
          t.state<EditableTextState>(actual.nativeCompact),
          same(original),
        );
        await advancedShot(t, root, name: 'collapse-02-returned-live');
      } finally {
        await actual.finish(t, store, appearance);
      }
    },
  );
}

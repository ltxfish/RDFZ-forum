// The production discussion, real editor, actual save button, and real scroll.
// Only the local disk acknowledgement is held by the test channel.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'advanced_test_support.dart';
import 'offline_0312_reply_handoff_test.dart' as actual;

void main() {
  for (final narrow in [false, true]) {
    for (final moved in [true, false]) {
      testWidgets(
        'detail reply: ${narrow ? "dark narrow reduced" : "regular"} ${moved ? "user reads during save" : "unchanged send intent"}',
        (t) async {
          final (store, appearance, boundary, disk) = await actual.mount(
            t,
            narrow: narrow,
            reduced: narrow,
          );
          final stamp = DateTime.now().millisecondsSinceEpoch;
          final post = store.posts.singleWhere((p) => p.id == actual.postId);
          for (var i = 0; i < 20; i++) {
            store.replies.add(
              Reply(
                id: 'reading-$i',
                postId: post.id,
                authorId: 'read',
                body: '读书会讨论 $i，关于下一次相聚。',
                at: stamp - 10000 + i * 50,
              ),
            );
          }
          post.replyCount += 20;
          store.notifyListeners();
          const payload = '讨论之后的新回复';
          try {
            await t.pump();
            // The production route helper is the same one called by the feed.
            await actual.openReply(t, half: false);
            final list = find
                .descendant(
                  of: find.byType(PostDetailScreen),
                  matching: find.byType(ListView),
                )
                .first;
            final scroller = t
                .state<ScrollableState>(
                  find
                      .descendant(
                        of: list,
                        matching: find.byWidgetPredicate(
                          (w) =>
                              w is Scrollable &&
                              w.axisDirection == AxisDirection.down,
                        ),
                      )
                      .first,
                )
                .position;
            Future<void> dragList(double dy) async {
              final g = await t.startGesture(t.getCenter(list));
              for (var i = 0; i < 5; i++) {
                await g.moveBy(Offset(0, dy / 5));
                await t.pump(const Duration(milliseconds: 60));
              }
              await t.pump(const Duration(milliseconds: 180));
              await g.up();
              await actual.span(t, 30);
            }

            // A real scroll and a tap on the existing reply bar, not a
            // synthetic offset or an additional developer-only action.
            await dragList(-360);
            await t.enterText(actual.nativeCompact, payload);
            await qaSettle(t);
            final writes = disk.writes;
            final gate = disk.nextSave = Completer<Object?>();
            await t.tap(find.byTooltip('保存回复').hitTestable());
            await actual.span(t, 12);
            expect(disk.writes, writes + 1);
            expect(disk.nextSave, isNull);
            expect(find.text('正在加载'), findsOneWidget);
            final id = store.replies.singleWhere((r) => r.body == payload).id;
            expect(actual.reply(id), findsNothing);
            final afterTap = scroller.pixels;
            if (moved) await dragList(-295);
            final chosen = scroller.pixels;
            if (moved) expect((chosen - afterTap).abs(), greaterThan(120));
            final viewport = t.getRect(list);
            final anchors =
                [for (var i = 0; i < 20; i++) actual.reply('reading-$i')]
                    .where(
                      (row) =>
                          row.evaluate().isNotEmpty &&
                          viewport.contains(t.getCenter(row)),
                    )
                    .toList();
            expect(anchors, isNotEmpty);
            final watched = anchors.first;
            final watchY = t.getCenter(watched).dy;
            final capture =
                !narrow &&
                moved &&
                Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null;
            if (capture) await advancedShot(t, boundary, name: 'read-00');
            gate.complete(null);
            for (var frame = 1; frame <= 40; frame++) {
              await actual.span(t, 1);
              if (capture && frame <= 30)
                await advancedShot(
                  t,
                  boundary,
                  name: 'read-${frame.toString().padLeft(2, '0')}',
                );
            }
            final end = scroller.pixels;
            final anchorY = watched.evaluate().isEmpty
                ? null
                : t.getCenter(watched).dy;
            final newRow = actual.reply(id);
            final newVisible =
                newRow.evaluate().isNotEmpty &&
                viewport.overlaps(t.getRect(newRow));
            expect(store.replies.where((r) => r.body == payload), hasLength(1));
            expect(
              t.widget<EditableText>(actual.nativeCompact).controller.text,
              isEmpty,
            );
            final receipt = find.byType(SendOutcomeFeedback);
            expect(receipt, findsOneWidget);
            expect(
              t.widget<SendOutcomeFeedback>(receipt).phase,
              SendOutcomePhase.success,
            );
            print(
              'READING_INTENT_DETAIL narrow=$narrow moved=$moved chosen=$chosen end=$end anchorY=$watchY afterAnchorY=$anchorY newVisible=$newVisible extent=${scroller.maxScrollExtent}',
            );
            if (!moved) expect(newVisible, isTrue);
            if (moved && Platform.environment['BASELINE_MEASURE'] == '1') {
              expect(end - chosen, greaterThan(400));
              expect(newVisible, isTrue);
              expect(anchorY, isNull);
            }
            if (moved && Platform.environment['BASELINE_MEASURE'] != '1') {
              expect(
                end,
                closeTo(chosen, .25),
                reason:
                    'A durable reply must not override the more recent reading gesture.',
              );
              expect(anchorY, isNotNull);
              expect(anchorY!, closeTo(watchY, .25));
              expect(newVisible, isFalse);
            }
          } finally {
            await actual.finish(t, store, appearance);
          }
        },
      );
    }
  }
  for (final revoke in [false, true]) {
    testWidgets(
      'detail reply: ${revoke ? "revoked pending reply never arrives" : "failed write preserves draft; one real retry"}',
      (t) async {
        final (store, appearance, _, disk) = await actual.mount(t);
        const payload = '需要确认写入的回复';
        try {
          await actual.openReply(t, half: false);
          await t.enterText(actual.nativeCompact, payload);
          await t
              .pump(); // Attach the now-enabled real button before tapping it.
          final gate = disk.nextSave = Completer<Object?>();
          await t.tap(find.byTooltip('保存回复').hitTestable());
          await actual.span(t, 12);
          expect(disk.nextSave, isNull);
          expect(find.text('回复成功'), findsNothing);
          final id = store.replies.singleWhere((r) => r.body == payload).id;
          expect(actual.reply(id), findsNothing);
          if (revoke) {
            store.posts.removeWhere((p) => p.id == actual.postId);
            store.notifyListeners();
            await t.pump();
            gate.complete(null);
            await actual.span(t, 12);
            expect(actual.nativeCompact, findsNothing);
            expect(store.replies.where((r) => r.body == payload), isEmpty);
            expect(find.text('回复成功'), findsNothing);
            expect(actual.reply(id), findsNothing);
          } else {
            gate.completeError(PlatformException(code: 'disk-full'));
            await actual.span(t, 12);
            expect(store.replies.where((r) => r.body == payload), isEmpty);
            expect(
              t.widget<EditableText>(actual.nativeCompact).controller.text,
              payload,
            );
            expect(
              t
                  .widget<SendOutcomeFeedback>(find.byType(SendOutcomeFeedback))
                  .phase,
              SendOutcomePhase.failure,
            );
            expect(actual.reply(id), findsNothing);
            final retry = disk.nextSave = Completer<Object?>();
            final before = disk.writes;
            await t.tap(find.byTooltip('保存回复').hitTestable());
            await actual.span(t, 12);
            expect(disk.writes, before + 1);
            expect(disk.nextSave, isNull);
            retry.complete(null);
            await actual.span(t, 25);
            expect(store.replies.where((r) => r.body == payload), hasLength(1));
            expect(
              t.widget<EditableText>(actual.nativeCompact).controller.text,
              isEmpty,
            );
            expect(
              t
                  .widget<SendOutcomeFeedback>(find.byType(SendOutcomeFeedback))
                  .phase,
              SendOutcomePhase.success,
            );
          }
        } finally {
          await actual.finish(t, store, appearance);
        }
      },
    );
  }
}

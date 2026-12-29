// Actual 0.3.12 expanded reply and DirectMessages route at 396 normal and
// 320/200 reduced. Real mocked local durability, no fabricated remote result.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/media/media_contact.dart';
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'advanced_test_support.dart';
import 'offline_0312_reply_handoff_test.dart' as actual;

bool get strict => Platform.environment['OFFLINE_R8_REFLOW'] == '1';

class _Disk implements DirectMessageStorage {
  String? raw;
  Completer<void>? next;
  int writes = 0;
  @override
  Future<String?> read(String account) async => raw;
  @override
  Future<void> write(String account, String json) async {
    writes++;
    final gate = next;
    next = null;
    if (gate != null) await gate.future;
    raw = json;
  }
}

int linesFor(RenderParagraph p, String token) {
  final text = p.text.toPlainText();
  final start = text.indexOf(token);
  expect(start, greaterThanOrEqualTo(0));
  final boxes = p.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: start + token.length),
  );
  expect(boxes, isNotEmpty);
  return boxes.map((b) => b.top.round()).toSet().length;
}

int compareLocalGlyphs(
  AdvancedShot a,
  Rect ar,
  AdvancedShot b,
  Rect br, {
  int inset = 1,
}) {
  expect(ar.size, br.size);
  var changed = 0;
  for (var y = inset; y < ar.height.floor() - inset; y++) {
    for (var x = inset; x < ar.width.floor() - inset; x++) {
      final av = a.at(ar.topLeft + Offset(x + .5, y + .5));
      final bv = b.at(br.topLeft + Offset(x + .5, y + .5));
      if ((av.r - bv.r).abs() > .045 ||
          (av.g - bv.g).abs() > .045 ||
          (av.b - bv.b).abs() > .045) {
        changed++;
      }
    }
  }
  return changed;
}

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      '0312 actual ${narrow ? "320/200 reduced" : "ordinary"} reply title and durable DM phrases',
      (t) async {
        final (store, appearance, root, disk) = await actual.mount(
          t,
          narrow: narrow,
          reduced: narrow,
        );
        final pre = narrow ? 'narrow' : 'ordinary';
        final semantics = t.ensureSemantics();
        try {
          await actual.openReply(t, half: false);
          await t.tap(find.byTooltip('全屏回复').hitTestable());
          await qaSettle(t);
          final composer = find.byType(ComposeScreen);
          expect(composer, findsOneWidget);
          final title = find.descendant(
            of: composer,
            matching: find.text('回复帖子'),
          );
          final action = actual.submitButton;
          expect(action, findsOneWidget);
          final titleParagraph = t.renderObject<RenderParagraph>(title);
          final initialOverflow = titleParagraph.didExceedMaxLines;
          final idleSize = t.getSize(action);
          print('R8_HEADER $pre overflow=$initialOverflow action=$idleSize');
          expect(idleSize.shortestSide, greaterThanOrEqualTo(48));
          expect(t.widget<TextButton>(action).onPressed, isNull);
          if (strict) expect(initialOverflow, isFalse);
          if (strict && narrow) {
            expect(find.byTooltip('回复').hitTestable(), findsOneWidget);
          }
          await advancedShot(t, root, name: '$pre-01-reply-title-idle');
          await t.enterText(actual.nativeExpanded, '真实展开回复的草稿');
          await qaSettle(t);
          expect(t.widget<TextButton>(action).onPressed, isNotNull);
          final orig = t.getRect(action);
          final titleOrig = t.getRect(title);
          final payload = '真实展开回复的草稿';
          final gate = disk.nextSave = Completer<Object?>();
          final writes = disk.writes;
          await t.tap(action.hitTestable());
          await t.pump();
          expect(disk.nextSave, isNull);
          expect(disk.writes, writes + 1);
          expect(t.widget<TextButton>(action).onPressed, isNull);
          final pending = store.replies.singleWhere((r) => r.body == payload);
          expect(actual.reply(pending.id, offstage: true), findsNothing);
          if (strict && narrow) {
            expectSameRect(orig, t.getRect(action), tolerance: .1);
          }
          await t.pump(const Duration(milliseconds: 180));
          await t.pump(const Duration(milliseconds: 80));
          expect(find.byType(SendOutcomeFeedback), findsOneWidget);
          expect(find.text('正在加载'), findsOneWidget);
          if (strict) {
            expect(
              t.renderObject<RenderParagraph>(title).didExceedMaxLines,
              false,
            );
          }
          await advancedShot(t, root, name: '$pre-02-reply-true-pending');
          gate.completeError(PlatformException(code: 'disk-full'));
          await t.pump();
          await t.pump(const Duration(milliseconds: 400));
          await qaSettle(t);
          expect(composer, findsOneWidget);
          expect(store.replies.where((r) => r.body == payload), isEmpty);
          expect(
            t.widget<EditableText>(actual.nativeExpanded).controller.text,
            payload,
          );
          expect(t.widget<TextButton>(action).onPressed, isNotNull);
          expect(t.getSize(action).shortestSide, greaterThanOrEqualTo(48));
          final failedRect = t.getRect(action);
          final titleFailed = t.getRect(title);
          print(
            'R8_FAILURE $pre absoluteY=${failedRect.top - orig.top} '
            'titleY=${titleFailed.top - titleOrig.top} '
            'relative=${failedRect.center - titleFailed.center}',
          );
          if (strict && narrow) {
            // A genuine, persistent SaveErrorBanner can reflow the whole
            // editor downward. Compare its internal header axis, not the
            // changed global screen origin, and still require a live hit.
            expect(failedRect.size, orig.size);
            expect(failedRect.left, closeTo(orig.left, .1));
            expect(
              failedRect.top - titleFailed.top,
              closeTo(orig.top - titleOrig.top, .1),
            );
            expect(
              t.renderObject<RenderParagraph>(title).didExceedMaxLines,
              false,
            );
            expect(find.byTooltip('重试').hitTestable(), findsOneWidget);
          }
          await advancedShot(t, root, name: '$pre-03-reply-real-failure');
          final retry = disk.nextSave = Completer<Object?>();
          await t.tap(action.hitTestable());
          await t.pump();
          expect(disk.nextSave, isNull);
          retry.complete(null);
          await qaSettle(t);
          expect(composer, findsNothing);
          expect(store.replies.where((r) => r.body == payload), hasLength(1));
          final detail = find.byType(PostDetailScreen);
          expect(detail, findsOneWidget);
          Navigator.of(t.element(detail)).pop();
          await qaSettle(t);

          final privateDisk = _Disk();
          unawaited(
            DirectMessages.open(
              t.element(find.byType(HomeShell)),
              storage: privateDisk,
            ),
          );
          await qaSettle(t);
          final inbox = find.byType(DirectMessagesPage);
          final search = find.descendant(
            of: find.byKey(const Key('direct-search')),
            matching: find.byType(EditableText),
          );
          await t.enterText(search, '@orbit');
          await qaSettle(t);
          final person = find.descendant(
            of: inbox,
            matching: find.byWidgetPredicate(
              (w) => w is MediaContactRow && w.label == '晚风与星轨',
            ),
          );
          await t.tap(person.hitTestable());
          await qaSettle(t);
          final dm = find.byType(DirectThreadPage);
          expect(dm, findsOneWidget);
          await t.tap(find.text('记录请求').hitTestable());
          await qaSettle(t);
          final ds = t.widget<DirectThreadPage>(dm).store;
          expect(ds.thread('orbit')!.contact, DirectContact.localRequest);
          await t.tap(find.byType(BackButton).hitTestable().first);
          await qaSettle(t);
          final row = find.descendant(
            of: inbox,
            matching: find.byWidgetPredicate(
              (w) => w is MediaContactRow && w.label == '晚风与星轨',
            ),
          );
          final contactStatus = find.descendant(
            of: row,
            matching: find.text('联系请求未发送'),
          );
          final contactLines = linesFor(
            t.renderObject<RenderParagraph>(contactStatus),
            '联系请求未发送',
          );
          final stamp = find.descendant(
            of: row,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Text &&
                  (w.data != null) &&
                  RegExp(r'^\d{2}:\d{2}$|^\d+/\d+$').hasMatch(w.data!),
            ),
          );
          expect(stamp, findsOneWidget);
          print(
            'R8_CONTACT $pre lines=$contactLines status=${t.getRect(contactStatus)} stamp=${t.getRect(stamp)}',
          );
          if (strict) {
            expect(contactLines, 1);
            if (narrow) {
              expect(
                t.getRect(stamp).top,
                greaterThanOrEqualTo(t.getRect(contactStatus).bottom),
              );
            }
          }
          expect(t.getSize(row).height, greaterThanOrEqualTo(48));
          await advancedShot(t, root, name: '$pre-04-private-contact-status');
          await t.tap(row.hitTestable());
          await qaSettle(t);
          expect(dm, findsOneWidget);
          final messageStore = t.widget<DirectThreadPage>(dm).store;
          final input = find.descendant(
            of: find.byKey(const ValueKey('direct-message-draft')),
            matching: find.byType(EditableText),
          );
          final button = find.byKey(
            const ValueKey('direct-message-save-local'),
          );
          final save = find.descendant(
            of: button,
            matching: find.byType(IconButton),
          );
          final glyph = find.descendant(
            of: button,
            matching: find.byKey(const ValueKey('send-feedback-glyph')),
          );
          await t.enterText(input, '最新的真实本机记录');
          await t.pump(const Duration(milliseconds: 260));
          await t.pump();
          await messageStore.flush();
          await qaSettle(t);
          final saveGate = privateDisk.next = Completer<void>();
          final saveWrites = privateDisk.writes;
          await t.tap(save.hitTestable());
          await t.pump();
          expect(privateDisk.next, isNull);
          expect(privateDisk.writes, saveWrites + 1);
          expect(messageStore.thread('orbit')!.messages, isEmpty);
          expect(t.widget<IconButton>(save).onPressed, isNull);
          await t.pump(const Duration(milliseconds: 160));
          await t.pump(const Duration(milliseconds: 96));
          expect(
            t
                .widget<SendOutcomeFeedback>(find.byType(SendOutcomeFeedback))
                .phase,
            SendOutcomePhase.loading,
          );
          await advancedShot(t, root, name: '$pre-05-real-save-pending');
          saveGate.complete();
          await t.pump();
          await t.pump();
          final message = messageStore.thread('orbit')!.messages.single;
          expect(message.state, DirectMessageState.localPending);
          expect(
            t.widget<SendFeedbackButton>(button).phase,
            SendFeedbackPhase.saved,
          );
          final initialGlyph = t.getRect(glyph);
          final first = await advancedShot(
            t,
            root,
            name: '$pre-06-private-ack-first',
          );
          for (var i = 0; i < 24; i++) {
            await t.pump(const Duration(milliseconds: 16));
          }
          final settledGlyph = t.getRect(glyph);
          final last = await advancedShot(
            t,
            root,
            name: '$pre-07-private-ack-settled',
          );
          final different = compareLocalGlyphs(
            first,
            initialGlyph,
            last,
            settledGlyph,
          );
          final innerDifferent = compareLocalGlyphs(
            first,
            initialGlyph,
            last,
            settledGlyph,
            inset: 7,
          );
          print(
            'R71_GLYPH $pre firstToFinalPixels=$different inner20=$innerDifferent '
            'rect=$initialGlyph / $settledGlyph',
          );
          if (strict) {
            // The real checkmark's 20x20 central raster is unchanged from
            // first ACK to rest. A few anti-aliased outer-circle boundary
            // samples can differ from the preserved contact bounce.
            expect(innerDifferent, 0);
            expect(different, lessThanOrEqualTo(12));
          }
          final bubble = find.byKey(ValueKey(message.id));
          final status = find.descendant(
            of: bubble,
            matching: find.textContaining('待连接 · 未发送'),
          );
          expect(status, findsOneWidget);
          final stateLines = linesFor(
            t.renderObject<RenderParagraph>(status),
            '未发送',
          );
          print('R8_BUBBLE $pre stateLines=$stateLines');
          if (strict) expect(stateLines, 1);
          expect(find.text('已发送'), findsNothing);
          final cancel = find
              .descendant(
                of: bubble,
                matching: find.widgetWithText(TextButton, '取消'),
              )
              .hitTestable();
          expect(cancel, findsOneWidget);
          expect(t.getSize(cancel).shortestSide, greaterThanOrEqualTo(48));
          await advancedShot(t, root, name: '$pre-08-private-complete-state');
          await t.tap(cancel);
          await qaSettle(t);
          expect(
            messageStore.thread('orbit')!.messages.single.state,
            DirectMessageState.cancelledLocally,
          );
          await advancedShot(t, root, name: '$pre-09-actual-cancel');
          await t.tap(find.byType(BackButton).hitTestable().first);
          await qaSettle(t);
          expect(inbox, findsOneWidget);
          await t.tap(find.byType(BackButton).hitTestable().first);
          await qaSettle(t);
          expect(inbox, findsNothing);
        } finally {
          semantics.dispose();
          await actual.finish(t, store, appearance);
        }
      },
    );
  }
}

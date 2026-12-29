// Real contact-request transaction, not a queued message. Compare the exact
// same ordinary and 320/200 native routes in original, A and B source trees.
// A/B are separate product sources. No runtime experimental switch ships.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart'
    show DirectContact;
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'advanced_test_support.dart';
import 'offline_0312_reply_handoff_test.dart' as actual;

String get style => Platform.environment['OFFLINE_CONTACT_ACK_STYLE'] ?? 'B';
const step = Duration(microseconds: 16667);

class _GatedDisk implements DirectMessageStorage {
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

void main() {
  for (final narrow in [false, true]) {
    testWidgets('real contact ACK aesthetic ${narrow ? '320/200' : '396'}', (
      t,
    ) async {
      final (forum, appearance, root, _) = await actual.mount(
        t,
        narrow: narrow,
      );
      final tag = narrow ? 'narrow-dark' : 'light';
      final disk = _GatedDisk();
      final semantics = t.ensureSemantics();
      try {
        if (!narrow) {
          appearance.setMode(CampusAppearanceMode.light);
          await qaSettle(t);
        }
        unawaited(
          DirectMessages.open(
            t.element(find.byType(HomeShell)),
            peerId: 'orbit',
            storage: disk,
          ),
        );
        await qaSettle(t);
        final dm = find.byType(DirectThreadPage);
        final store = t.widget<DirectThreadPage>(dm).store;
        final native = find.descendant(
          of: find.byKey(const ValueKey('direct-message-draft')),
          matching: find.byType(EditableText),
        );
        final send = find.descendant(
          of: find.byKey(const ValueKey('direct-message-save-local')),
          matching: find.byType(IconButton),
        );
        final request = find.text('记录请求');
        final receipt = find.byKey(const ValueKey('local-receipt'));
        final title = find.descendant(of: dm, matching: find.text('晚风与星轨'));
        final contactStatus = find.descendant(
          of: dm,
          matching: find.text(narrow ? '联系请求未发送' : '本机联系请求 · 对方未收到、未同意'),
        );
        final localStrip = find.descendant(
          of: dm,
          matching: find.text('本机离线 · 未发送'),
        );
        final editState = t.state<EditableTextState>(native);
        expect(store.thread('orbit')!.contact, DirectContact.none);
        expect(t.getSize(send).shortestSide, greaterThanOrEqualTo(48));
        expect(t.getSize(request).height, greaterThan(0));
        if (narrow) {
          // A pre-existing native draft makes the explicit second-save step
          // necessary. The first press must only record contact, never send.
          await t.enterText(native, '一起复习吧');
          await t.pump(const Duration(milliseconds: 250));
          await qaSettle(t);
          expect(store.thread('orbit')!.draft, '一起复习吧');
        }
        await advancedShot(t, root, name: '$tag-00-before');
        Finder requestAction() =>
            narrow ? send.hitTestable() : request.hitTestable();
        final failure = disk.next = Completer<void>();
        final count = disk.writes;
        await t.tap(requestAction());
        await t.pump();
        expect(disk.next, isNull);
        expect(disk.writes, count + 1);
        expect(store.thread('orbit')!.contact, DirectContact.none);
        expect(store.thread('orbit')!.messages, isEmpty);
        expect(t.widget<IconButton>(send).onPressed, isNull);
        await t.pump(const Duration(milliseconds: 160));
        await advancedShot(t, root, name: '$tag-01-real-pending');
        expect(receipt, findsNothing);
        if (style == 'B') expect(find.text('正在记录'), findsOneWidget);
        failure.completeError(StateError('actual request failure'));
        await t.pump();
        await t.pump();
        expect(store.thread('orbit')!.contact, DirectContact.none);
        expect(store.thread('orbit')!.messages, isEmpty);
        expect(find.textContaining('本机保存失败，原记录及草稿未被覆盖'), findsOneWidget);
        expect(receipt, findsNothing);
        expect(requestAction(), findsOneWidget);
        if (narrow) expect(editState.widget.controller.text, '一起复习吧');
        await advancedShot(t, root, name: '$tag-02-real-failure');
        final success = disk.next = Completer<void>();
        final retryCount = disk.writes;
        await t.tap(requestAction());
        await t.pump();
        expect(disk.next, isNull);
        expect(disk.writes, retryCount + 1);
        expect(store.thread('orbit')!.contact, DirectContact.none);
        expect(receipt, findsNothing);
        await t.pump(const Duration(milliseconds: 166));
        success.complete();
        await t.pump();
        await t.pump();
        expect(store.thread('orbit')!.contact, DirectContact.localRequest);
        expect(store.thread('orbit')!.messages, isEmpty);
        expect(disk.raw, contains('localRequest'));
        expect(contactStatus, findsOneWidget);
        expect(localStrip, findsOneWidget);
        expect(t.state<EditableTextState>(native), same(editState));
        await advancedShot(t, root, name: '$tag-03-real-ack-first');
        int intersections() {
          if (receipt.evaluate().isEmpty) return 0;
          final overlay = t.getRect(receipt);
          return [
            title,
            localStrip,
            contactStatus,
          ].where((f) => overlay.overlaps(t.getRect(f))).length;
        }

        for (var i = 1; i <= 12; i++) await t.pump(step);
        final overlaps = intersections();
        print(
          'R14_ACTUAL $tag style=$style receipt=${receipt.evaluate().length} protectedOverlap=$overlaps title=${t.getRect(title)} strip=${t.getRect(localStrip)} contact=${t.getRect(contactStatus)}',
        );
        await advancedShot(t, root, name: '$tag-04-ack-visible-200ms');
        if (style == 'B') {
          expect(receipt, findsNothing);
          expect(overlaps, 0);
          if (narrow) expect(find.text('再点下方保存草稿'), findsOneWidget);
        } else {
          expect(receipt, findsOneWidget);
        }
        // Start new genuine editing while the obsolete receipt still could
        // have been visible; no wait/animation to acquire the original IME.
        await t.enterText(native, '再写一行');
        await t.pump();
        expect(editState.widget.controller.text, '再写一行');
        expect(t.state<EditableTextState>(native), same(editState));
        expect(t.widget<IconButton>(send).onPressed, isNotNull);
        expect(send.hitTestable(), findsOneWidget);
        final editingOverlaps = intersections();
        print(
          'R14_NEXT $tag style=$style receipt=${receipt.evaluate().length} overlap=$editingOverlaps',
        );
        await advancedShot(t, root, name: '$tag-05-next-native-first');
        if (style != '0') {
          expect(receipt, findsNothing);
          expect(editingOverlaps, 0);
        }
        if (narrow) {
          // Actual high keyboard inset. The compact truthful contact status
          // must fit without hiding the existing native editor/48 action.
          t.view.viewInsets = const FakeViewPadding(bottom: 720);
          await t.pump(step);
          await advancedShot(t, root, name: '$tag-06-real-high-ime');
          expect(t.takeException(), isNull);
          expect(send.hitTestable(), findsOneWidget);
          expect(t.getSize(send).shortestSide, greaterThanOrEqualTo(48));
          expect(t.state<EditableTextState>(native), same(editState));
          if (style == 'B') {
            expect(find.text('本机请求 · 未发送'), findsOneWidget);
            expect(
              find.bySemanticsLabel('本机体验，未连接服务，联系请求已记录，对方未收到、未同意，任何消息均未发送。'),
              findsOneWidget,
            );
          }
          t.view.viewInsets = const FakeViewPadding();
          await t.pump(step);
        }
        await t.pump(const Duration(milliseconds: 250));
        await qaSettle(t);
        expect(store.thread('orbit')!.draft, '再写一行');
        final messageAck = disk.next = Completer<void>();
        final messageCount = disk.writes;
        await t.tap(send.hitTestable());
        await t.pump();
        expect(disk.next, isNull);
        expect(disk.writes, messageCount + 1);
        expect(store.thread('orbit')!.messages, isEmpty);
        await t.pump(const Duration(milliseconds: 320));
        expect(find.byType(SendOutcomeFeedback), findsOneWidget);
        await advancedShot(t, root, name: '$tag-07-real-message-pending');
        messageAck.complete();
        await t.pump();
        await t.pump();
        expect(store.thread('orbit')!.messages.single.text, '再写一行');
        expect(find.text('已发送'), findsNothing);
        expect(find.textContaining('待连接 · 未发送'), findsOneWidget);
        expect(editState.widget.controller.text, isEmpty);
        expect(t.state<EditableTextState>(native), same(editState));
        await advancedShot(t, root, name: '$tag-08-local-message-ack-first');
        await qaSettle(t);
      } finally {
        semantics.dispose();
        await actual.finish(t, forum, appearance);
      }
    });
  }
}

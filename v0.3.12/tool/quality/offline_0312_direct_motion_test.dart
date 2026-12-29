// Actual offline conversation route, native editor and real gated local
// persistence. No remote delivery, physical display timings, or fake messages.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'advanced_test_support.dart';

bool get strict => Platform.environment['OFFLINE_DIRECT_MOTION'] == '1';

class _Disk implements DirectMessageStorage {
  String? raw;
  Completer<void>? next;
  int attempts = 0;

  @override
  Future<String?> read(String account) async => raw;

  @override
  Future<void> write(String account, String json) async {
    attempts++;
    final wait = next;
    next = null;
    if (wait != null) await wait.future;
    raw = json;
  }
}

class _Host {
  _Host(this.t);
  final WidgetTester t;
  final disk = _Disk();
  final root = GlobalKey();
  final directory = CampusRestrictionDirectory();
  final channel = const MethodChannel('direct-motion.0312.fixture');
  late ForumStore forum;

  Finder get editor => find.descendant(
    of: find.byKey(const ValueKey('direct-message-draft')),
    matching: find.byType(EditableText),
  );
  Finder get save => find.descendant(
    of: find.byKey(const ValueKey('direct-message-save-local')),
    matching: find.byType(IconButton),
  );
  TextEditingController get controller =>
      t.widget<EditableText>(editor).controller;
  DirectMessageStore get store =>
      t.widget<DirectThreadPage>(find.byType(DirectThreadPage)).store;
  DirectThread get thread => store.thread('orbit')!;
  bool get enabled => t.widget<IconButton>(save).onPressed != null;

  Future<void> open({bool narrow = false, bool reduced = false}) async {
    advancedViewport(t, narrow: narrow, reduced: reduced);
    await advancedCjk(t);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? '{}' : null,
    );
    forum = ForumStore(channel: channel, campusRestrictions: directory);
    await forum.load();
    await t.pumpWidget(
      RepaintBoundary(
        key: root,
        child: ForumScope(
          store: forum,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildXTheme(
              brightness: narrow ? Brightness.dark : Brightness.light,
            ),
            navigatorObservers: [LocalReceiptNavigatorObserver()],
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () => DirectMessages.open(
                      context,
                      peerId: 'orbit',
                      storage: disk,
                    ),
                    child: const Text('资料私聊入口'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await qaSettle(t);
    await t.tap(find.text('资料私聊入口'));
    await qaSettle(t);
    expect(find.byType(DirectThreadPage), findsOneWidget);
    await t.tap(find.text('记录请求').hitTestable());
    await qaSettle(t);
    expect(thread.contact, DirectContact.localRequest);
    expect(t.getSize(save).width, greaterThanOrEqualTo(48));
    expect(t.getSize(save).height, greaterThanOrEqualTo(48));
  }

  Future<void> shot(String name) async {
    await advancedShot(t, root, name: name);
  }

  Future<void> commitText(String text) async {
    await t.enterText(editor, text);
    await t.pump(const Duration(milliseconds: 260));
    await t.pump();
    await store.flush();
    await qaSettle(t);
    expect(thread.draft, text);
    expect(enabled, true);
  }

  Future<void> beginWrite(Completer<void> gate) async {
    disk.next = gate;
    await t.tap(save.hitTestable());
    await t.pump();
    await t.pump(const Duration(milliseconds: 160));
    await t.pump(const Duration(milliseconds: 16));
    expect(disk.next, isNull, reason: 'actual durable write consumed gate');
    expect(enabled, false);
    expect(find.text('正在加载'), findsOneWidget);
  }

  Future<void> close() async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    await t.pump(const Duration(milliseconds: 550));
    forum.dispose();
    directory.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  }
}

Finder _bubble(String text) =>
    find.byWidgetPredicate((w) => w is SelectableText && w.data == text);
Finder get _date => find.byWidgetPredicate(
  (w) => w is Text && (w.data?.contains(' 年 ') ?? false),
);

void main() {
  testWidgets(
    '0312 native IME preedit disables local commit, unchanged-text commit resumes',
    (t) async {
      final f = _Host(t);
      await f.open();
      try {
        await t.showKeyboard(f.editor);
        final attempts = f.disk.attempts;
        t.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'nihao',
            selection: TextSelection.collapsed(offset: 5),
            composing: TextRange(start: 0, end: 5),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        await t.pump();
        expect(f.controller.value.composing, const TextRange(start: 0, end: 5));
        final preeditEnabled = f.enabled;
        final preeditWrites = f.disk.attempts - attempts;
        print(
          'OFF0312_DM_PREEDIT enabled=$preeditEnabled persistedWrites=$preeditWrites',
        );
        await f.shot('01-native-composing');
        if (strict) {
          expect(preeditEnabled, false);
          expect(preeditWrites, 0);
          expect(f.thread.draft, isEmpty);
        }
        expect(f.thread.messages, isEmpty);
        // Same characters, only native composing range commits. This does not
        // necessarily generate a string-level onChanged event.
        t.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'nihao',
            selection: TextSelection.collapsed(offset: 5),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 260));
        await t.pump();
        await f.store.flush();
        await qaSettle(t);
        expect(f.controller.value.composing, TextRange.empty);
        print('OFF0312_DM_COMMIT enabled=${f.enabled} draft=${f.thread.draft}');
        if (strict) expect(f.enabled, true);
        expect(f.thread.draft, 'nihao');
        expect(f.thread.messages, isEmpty);
        await f.shot('02-native-committed-same-text');
      } finally {
        await f.close();
      }
    },
  );

  testWidgets(
    '0312 true write failure retry, one local arrival and a still date/history',
    (t) async {
      final f = _Host(t);
      const message = '明天一起复习物理吗？';
      await f.open();
      try {
        await f.commitText(message);
        await f.shot('03-original-draft');
        final failed = Completer<void>();
        await f.beginWrite(failed);
        expect(f.thread.messages, isEmpty);
        expect(_bubble(message), findsNothing);
        await f.shot('04-pending-no-message');
        failed.completeError(StateError('fixture durable write failed'));
        await t.pump();
        await qaSettle(t);
        expect(f.thread.messages, isEmpty);
        expect(f.controller.text, message);
        expect(f.enabled, true);
        await f.shot('05-failed-draft-retained');

        final success = Completer<void>();
        await f.beginWrite(success);
        expect(f.thread.messages, isEmpty);
        final source = t.getRect(f.editor);
        await f.shot('06-retry-pending');
        success.complete();
        await t.pump();
        await t.pump();
        expect(f.thread.messages, hasLength(1));
        expect(f.thread.messages.single.state, DirectMessageState.localPending);
        expect(f.controller.text, isEmpty);
        expect(find.textContaining('待连接 · 未发送'), findsOneWidget);
        expect(find.text('已发送'), findsNothing);
        expect(_bubble(message), findsOneWidget);
        expect(_date, findsOneWidget);
        final id = f.thread.messages.single.id;
        final row = find.byKey(ValueKey(id));
        final firstDate = t.getRect(_date);
        final firstBubble = t.getRect(_bubble(message));
        final layout = t.getRect(row);
        final oldElement = t.element(row);
        final oldRender = t.renderObject(row);
        final first = await advancedShot(t, f.root, name: '07-arrival-00');
        var maxDate = 0.0;
        var maxRow = 0.0;
        for (var i = 1; i <= 32; i++) {
          await t.pump(const Duration(milliseconds: 16));
          final date = t.getRect(_date);
          final rowRect = t.getRect(row);
          maxDate = (date.center - firstDate.center).distance > maxDate
              ? (date.center - firstDate.center).distance
              : maxDate;
          maxRow = (rowRect.center - layout.center).distance > maxRow
              ? (rowRect.center - layout.center).distance
              : maxRow;
          if (i < 28) {
            await f.shot('07-arrival-${i.toString().padLeft(2, '0')}');
          }
        }
        final finalBubble = t.getRect(_bubble(message));
        final finalDate = t.getRect(_date);
        final last = await advancedShot(t, f.root, name: '08-arrival-final');
        final pixels = first.changedIn(last, finalBubble.inflate(14));
        print(
          'OFF0312_DM_ARRIVAL dateDrift=$maxDate rowDrift=$maxRow bubbleDy=${firstBubble.top - finalBubble.top} widthChange=${firstBubble.width - finalBubble.width} sourceDistanceBefore=${(source.bottomRight - firstBubble.bottomRight).distance} after=${(source.bottomRight - finalBubble.bottomRight).distance} pixels=$pixels',
        );
        if (strict) {
          expect(maxDate, lessThan(.05));
          expect(maxRow, lessThan(.05));
          expectSameRect(firstDate, finalDate, tolerance: .05);
          expect(firstBubble.width, closeTo(finalBubble.width, .05));
          expect(firstBubble.top - finalBubble.top, greaterThan(8));
          expect(
            (source.bottomRight - firstBubble.bottomRight).distance,
            lessThan((source.bottomRight - finalBubble.bottomRight).distance),
          );
          expect(pixels, greaterThan(100));
        }
        expect(identical(t.element(row), oldElement), true);
        expect(identical(t.renderObject(row), oldRender), true);
        await qaSettle(t);
        await f.commitText('好的，下课见');
        await t.tap(f.save.hitTestable());
        await qaSettle(t);
        expect(f.thread.messages, hasLength(2));
        expect(identical(t.element(row), oldElement), true);
        expect(identical(t.renderObject(row), oldRender), true);
        expect(find.text('已发送'), findsNothing);
        expect(find.textContaining('待连接 · 未发送'), findsNWidgets(2));
        await f.shot('09-two-real-local-messages');
      } finally {
        await f.close();
      }
    },
  );

  testWidgets(
    '0312 reduced 320/200 IME, trusted restriction and draft retention',
    (t) async {
      final f = _Host(t);
      await f.open(narrow: true, reduced: true);
      try {
        t.view.viewInsets = const FakeViewPadding(bottom: 440);
        await f.commitText('尚未发送');
        await f.shot('10-320-2x-keyboard');
        expect(f.save.hitTestable(), findsOneWidget);
        f.directory.updateFromVerifiedServer(
          viewerId: f.forum.campusSession.memberId,
          restriction: CampusRestriction(
            denied: {CampusAction.sendPrivateMessage},
            reason: CampusRestrictionReason.safety,
          ),
        );
        await t.pump();
        await qaSettle(t);
        expect(f.enabled, false);
        expect(f.controller.text, '尚未发送');
        expect(f.thread.messages, isEmpty);
        expect(
          t
              .widget<MotionTextField>(
                find.byKey(const ValueKey('direct-message-draft')),
              )
              .enabled,
          false,
        );
        await f.shot('11-restricted-retained');
        f.directory.clear();
        t.view.viewInsets = const FakeViewPadding();
        await qaSettle(t);
        expect(f.enabled, true);
        expect(f.controller.text, '尚未发送');
        await t.tap(f.save.hitTestable());
        await t.pump();
        await t.pump();
        expect(f.thread.messages, hasLength(1));
        final first = t.getRect(_bubble('尚未发送'));
        await f.shot('12-reduced-ack-first');
        await t.pump(const Duration(milliseconds: 250));
        final last = t.getRect(_bubble('尚未发送'));
        expectSameRect(first, last, tolerance: .15);
        expect(find.text('已发送'), findsNothing);
        await f.shot('13-reduced-ack-end');
        await qaSettle(t);
      } finally {
        await f.close();
      }
    },
  );
}

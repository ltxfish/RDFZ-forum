// Actual offline private route and durable local message API. Native input
// and real scrolling, not a synthetic layout-only chat demo.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'advanced_test_support.dart';

bool get strict => Platform.environment['OFFLINE_CHAT_BOTTOM'] == '1';

class _Disk implements DirectMessageStorage {
  String? raw;
  Completer<void>? next;
  @override
  Future<String?> read(String account) async => raw;
  @override
  Future<void> write(String account, String json) async {
    final gate = next;
    next = null;
    if (gate != null) await gate.future;
    raw = json;
  }
}

class _Host {
  _Host(this.t);
  final WidgetTester t;
  final root = GlobalKey();
  final disk = _Disk();
  final channel = const MethodChannel('chat-bottom.0312.fixture');
  late final ForumStore forum;
  Finder get input => find.descendant(
    of: find.byKey(const ValueKey('direct-message-draft')),
    matching: find.byType(EditableText),
  );
  Finder get send => find.descendant(
    of: find.byKey(const ValueKey('direct-message-save-local')),
    matching: find.byType(IconButton),
  );
  Finder get list => find.descendant(
    of: find.byType(DirectThreadPage),
    matching: find.byType(ListView),
  );
  DirectMessageStore get store =>
      t.widget<DirectThreadPage>(find.byType(DirectThreadPage)).store;
  DirectThread get thread => store.thread('orbit')!;
  TextEditingController get controller =>
      t.widget<EditableText>(input).controller;
  ScrollPosition get scroll => t.widget<ListView>(list).controller!.position;
  double get distanceFromLatest => t.widget<ListView>(list).reverse
      ? scroll.pixels - scroll.minScrollExtent
      : scroll.maxScrollExtent - scroll.pixels;
  Finder row(String id) => find.byKey(ValueKey(id));
  double get latestGap =>
      t.getRect(input).top - t.getRect(row(thread.messages.last.id)).bottom;

  Future<void> open({bool narrow = false, bool reduced = false}) async {
    advancedViewport(t, narrow: narrow, reduced: reduced);
    await advancedCjk(t);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? '{}' : null,
    );
    forum = ForumStore(channel: channel);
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
                    child: const Text('真实私聊入口'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await qaSettle(t);
    await t.tap(find.text('真实私聊入口'));
    await qaSettle(t);
    await t.tap(find.text('记录请求').hitTestable());
    await qaSettle(t);
    expect(thread.contact, DirectContact.localRequest);
  }

  Future<void> draft(String value) async {
    await t.enterText(input, value);
    await t.pump(const Duration(milliseconds: 260));
    await t.pump();
    await store.flush();
    await qaSettle(t);
    expect(thread.draft, value);
    expect(send.hitTestable(), findsOneWidget);
  }

  Future<void> queue(String value) async {
    await draft(value);
    await t.tap(send.hitTestable());
    await qaSettle(t);
    expect(thread.messages.last.text, value.trim());
    expect(thread.messages.last.state, DirectMessageState.localPending);
    expect(controller.text, isEmpty);
  }

  Future<void> shot(String name) async => advancedShot(t, root, name: name);

  Future<void> close() async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    await t.pump(const Duration(milliseconds: 550));
    forum.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  }
}

void main() {
  testWidgets(
    '0312 actual first chat message stays at real editor, metric and new local row',
    (t) async {
      final f = _Host(t);
      await f.open();
      const payload = '放学后一起去读书会吗？';
      try {
        await f.draft(payload);
        await f.shot('01-short-chat-draft');
        final gate = f.disk.next = Completer<void>();
        await t.tap(f.send.hitTestable());
        await t.pump();
        await t.pump(const Duration(milliseconds: 160));
        expect(f.disk.next, isNull);
        expect(f.thread.messages, isEmpty);
        expect(find.text('正在加载'), findsOneWidget);
        await f.shot('02-actual-pending');
        gate.complete();
        await t.pump();
        await t.pump();
        expect(f.thread.messages, hasLength(1));
        final id = f.thread.messages.single.id;
        final row = f.row(id);
        final firstRow = t.getRect(row);
        final firstGap = f.latestGap;
        await f.shot('03-arrive-00');
        for (var i = 1; i <= 22; i++) {
          await t.pump(const Duration(milliseconds: 16));
          await f.shot('03-arrive-${i.toString().padLeft(2, '0')}');
        }
        await qaSettle(t);
        final gap = f.latestGap;
        print(
          'OFF0312_CHAT_BOTTOM firstGap=$firstGap finalGap=$gap rowDrift=${(t.getRect(row).center - firstRow.center).distance}',
        );
        expectSameRect(firstRow, t.getRect(row), tolerance: .1);
        if (strict) {
          expect(gap, greaterThanOrEqualTo(0));
          expect(gap, lessThan(50));
        }
        expect(find.textContaining('待连接 · 未发送'), findsOneWidget);
        expect(find.text('已发送'), findsNothing);
        await f.shot('04-short-chat-latest');
        final native = t.element(f.input);
        await t.tap(f.input.hitTestable());
        t.view.viewInsets = const FakeViewPadding(bottom: 480);
        await qaSettle(t);
        final imeGap = f.latestGap;
        print('OFF0312_CHAT_BOTTOM_IME gap=$imeGap');
        if (strict) expect(imeGap, closeTo(gap, 2));
        expect(t.element(f.input), same(native));
        expect(f.row(id).hitTestable(), findsOneWidget);
        await f.shot('05-short-chat-keyboard');
        await f.draft('好啊\n我准备两本书');
        final growGap = f.latestGap;
        if (strict) expect(growGap, lessThan(60));
        await t.tap(f.send.hitTestable());
        await qaSettle(t);
        expect(f.thread.messages, hasLength(2));
        expect(
          t.getRect(f.row(id)).bottom,
          lessThanOrEqualTo(
            t.getRect(f.row(f.thread.messages.last.id)).top + 1,
          ),
        );
        if (strict) expect(f.latestGap, lessThan(60));
        await f.shot('06-two-chronological-messages');
        t.view.viewInsets = const FakeViewPadding();
        await qaSettle(t);
        if (strict) expect(f.latestGap, lessThan(50));
        await f.shot('07-keyboard-closed-latest');
      } finally {
        await f.close();
      }
    },
  );

  testWidgets(
    '0312 narrow large-text real history scroll and immediate cancel on latest',
    (t) async {
      final f = _Host(t);
      await f.open(narrow: true, reduced: true);
      try {
        for (var i = 0; i < 7; i++) {
          await f.queue('第$i条本机讨论记录\n这是一段较长的真实文本\n仍未发送');
        }
        expect(f.thread.messages, hasLength(7));
        expect(f.distanceFromLatest, closeTo(0, 1));
        expect(f.row(f.thread.messages.last.id).hitTestable(), findsOneWidget);
        if (strict) expect(f.latestGap, lessThan(60));
        await f.shot('08-narrow-real-history-latest');
        await t.drag(f.list.hitTestable(), const Offset(0, 470));
        await qaSettle(t);
        final away = f.distanceFromLatest;
        print('OFF0312_CHAT_HISTORY away=$away');
        expect(away, greaterThan(80));
        await f.shot('09-narrow-reading-earlier');
        await f.draft('最新的真实本机记录');
        await t.tap(f.send.hitTestable());
        await t.pump();
        await t.pump();
        // Reduced motion locates the real newest row immediately, independent
        // of the terminal HUD's visual lifetime.
        expect(f.thread.messages, hasLength(8));
        await qaSettle(t);
        expect(f.distanceFromLatest, closeTo(0, 1));
        final latest = f.row(f.thread.messages.last.id);
        expect(latest.hitTestable(), findsOneWidget);
        final cancel = find
            .descendant(of: latest, matching: find.text('取消'))
            .hitTestable();
        expect(cancel, findsOneWidget);
        expect(find.byType(SendOutcomeFeedback), findsOneWidget);
        await f.shot('10-newest-immediate-cancel-reachable');
        await t.tap(cancel);
        await qaSettle(t);
        expect(
          f.thread.messages.last.state,
          DirectMessageState.cancelledLocally,
        );
        expect(
          f.thread.messages
              .take(7)
              .every((m) => m.state == DirectMessageState.localPending),
          true,
        );
        expect(find.text('已发送'), findsNothing);
        await f.shot('11-actual-cancelled-local');
      } finally {
        await f.close();
      }
    },
  );
}

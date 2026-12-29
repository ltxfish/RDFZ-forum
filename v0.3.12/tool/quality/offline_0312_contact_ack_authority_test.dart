// The actual local contact request may be denied by a trusted live constraint
// while the native disk write is pending. Never acknowledge it as saved until
// the store commits; never obscure a new restriction with obsolete feedback.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart'
    show DirectContact;
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'advanced_test_support.dart';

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

void main() {
  testWidgets('actual contact request authority rollback then current status', (
    t,
  ) async {
    advancedViewport(t, narrow: true);
    await advancedCjk(t);
    final root = GlobalKey();
    final channel = const MethodChannel('direct-contact-authority.fixture');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? '{}' : null,
    );
    final directory = CampusRestrictionDirectory();
    final forum = ForumStore(channel: channel, campusRestrictions: directory);
    final disk = _Disk();
    await forum.load();
    await t.pumpWidget(
      RepaintBoundary(
        key: root,
        child: ForumScope(
          store: forum,
          child: MaterialApp(
            theme: buildXTheme(brightness: Brightness.dark),
            debugShowCheckedModeBanner: false,
            navigatorObservers: [LocalReceiptNavigatorObserver()],
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => DirectMessages.open(
                    context,
                    peerId: 'orbit',
                    storage: disk,
                  ),
                  child: const Text('实际联系入口'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await qaSettle(t);
    final semantics = t.ensureSemantics();
    try {
      await t.tap(find.text('实际联系入口'));
      await qaSettle(t);
      final threadPage = find.byType(DirectThreadPage);
      final store = t.widget<DirectThreadPage>(threadPage).store;
      final input = find.descendant(
        of: find.byKey(const ValueKey('direct-message-draft')),
        matching: find.byType(EditableText),
      );
      final save = find.descendant(
        of: find.byKey(const ValueKey('direct-message-save-local')),
        matching: find.byType(IconButton),
      );
      final receipt = find.byKey(const ValueKey('local-receipt'));
      final restriction = find.byKey(
        const ValueKey('campus-restriction-sendPrivateMessage'),
      );
      final editor = t.state<EditableTextState>(input);
      const payload = '原本机草稿';
      await t.enterText(input, payload);
      await t.pump(const Duration(milliseconds: 250));
      await qaSettle(t);
      expect(store.thread('orbit')!.draft, payload);
      expect(disk.raw, contains(payload));
      final gate = disk.next = Completer<void>();
      final before = disk.writes;
      await t.tap(save.hitTestable());
      await t.pump();
      expect(disk.writes, before + 1);
      expect(disk.next, isNull);
      expect(store.thread('orbit')!.contact, DirectContact.none);
      void deny() => directory.updateFromVerifiedServer(
        viewerId: forum.campusSession.memberId,
        restriction: CampusRestriction(
          denied: {CampusAction.sendPrivateMessage},
          reason: CampusRestrictionReason.safety,
        ),
      );
      deny();
      await t.pump();
      expect(restriction, findsOneWidget);
      expect(store.canContact, isFalse);
      expect(receipt, findsNothing);
      gate.complete();
      await t.pump();
      await t.pump();
      expect(store.thread('orbit')!.contact, DirectContact.none);
      expect(store.thread('orbit')!.messages, isEmpty);
      expect(
        disk.writes,
        before + 2,
        reason: 'actual disk rollback after authorization revocation',
      );
      expect(disk.raw, contains(payload));
      expect(disk.raw, isNot(contains('localRequest')));
      expect(editor.widget.controller.text, payload);
      expect(t.state<EditableTextState>(input), same(editor));
      expect(t.widget<IconButton>(save).onPressed, isNull);
      await advancedShot(t, root, name: 'authority-01-real-denial-rollback');
      directory.clear();
      await t.pump();
      expect(store.canContact, isTrue);
      final retry = disk.next = Completer<void>();
      await t.tap(save.hitTestable());
      await t.pump();
      expect(disk.next, isNull);
      retry.complete();
      await t.pump();
      await t.pump();
      expect(store.thread('orbit')!.contact, DirectContact.localRequest);
      expect(store.thread('orbit')!.messages, isEmpty);
      expect(store.thread('orbit')!.draft, payload);
      await t.pump(const Duration(milliseconds: 176));
      final variant = Platform.environment['OFFLINE_CONTACT_ACK_STYLE'] ?? 'B';
      expect(receipt, variant == 'B' ? findsNothing : findsOneWidget);
      await advancedShot(t, root, name: 'authority-02-real-ack');
      deny();
      await t.pump();
      expect(restriction, findsOneWidget);
      expect(receipt, findsNothing);
      expect(
        store.thread('orbit')!.contact,
        DirectContact.localRequest,
        reason: 'restrictions do not erase our own durable local history',
      );
      expect(store.thread('orbit')!.messages, isEmpty);
      expect(editor.widget.controller.text, payload);
      expect(t.state<EditableTextState>(input), same(editor));
      expect(t.widget<IconButton>(save).onPressed, isNull);
      expect(find.text('再点下方保存草稿'), findsNothing);
      expect(t.takeException(), isNull);
      await advancedShot(t, root, name: 'authority-03-no-stale-confirmation');
      directory.clear();
      await t.pump();
      expect(t.widget<IconButton>(save).onPressed, isNotNull);
    } finally {
      semantics.dispose();
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      forum.dispose();
      directory.dispose();
      m.setMockMethodCallHandler(channel, null);
    }
  });
}

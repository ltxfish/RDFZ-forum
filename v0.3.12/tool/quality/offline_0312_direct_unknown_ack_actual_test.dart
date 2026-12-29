// Real local private editor and genuine method-channel reply. Synthetic
// native fault injection; this does not claim iOS SDK or physical validation.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'advanced_test_support.dart';

void main() {
  for (final applied in [true, false]) {
    testWidgets(
      'actual iOS-themed private uncertain queue $applied re-read avoids duplicate and retains legitimate draft',
      (t) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        advancedViewport(t, narrow: !applied);
        await advancedCjk(t);
        final root = GlobalKey();
        const local = MethodChannel('ios-unknown-ui.local');
        const direct = MethodChannel('ios-unknown-ui.direct');
        const attachments = MethodChannel('ios-unknown-ui.media');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final disk = <String, String>{};
        bool uncertain = false;
        int writes = 0, reads = 0;
        messenger.setMockMethodCallHandler(
          local,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        messenger.setMockMethodCallHandler(attachments, (call) async {
          expect(call.method, 'prunePrivateAttachments');
          expect((call.arguments as Map)['account'], ForumStore.meId);
          return null;
        });
        messenger.setMockMethodCallHandler(direct, (call) async {
          final args = call.arguments as Map;
          final owner = args['account'] as String;
          expect(owner, ForumStore.meId);
          if (call.method == 'read') {
            reads++;
            return disk[owner];
          }
          expect(call.method, 'write');
          writes++;
          final data = args['json'] as String;
          expect((jsonDecode(data) as Map)['account'], owner);
          if (uncertain) {
            uncertain = false;
            if (applied) disk[owner] = data;
            throw PlatformException(
              code: 'private-storage-uncertain',
              message: '本机保存结果无法确认，请重新读取',
            );
          }
          disk[owner] = data;
          return null;
        });
        final forum = ForumStore(channel: local);
        await forum.load();
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumScope(
                store: forum,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: buildXTheme(
                    brightness: applied ? Brightness.light : Brightness.dark,
                  ).copyWith(platform: TargetPlatform.iOS),
                  navigatorObservers: [LocalReceiptNavigatorObserver()],
                  home: Scaffold(
                    body: Builder(
                      builder: (context) => Center(
                        child: TextButton(
                          onPressed: () => DirectMessages.open(
                            context,
                            peerId: 'orbit',
                            storage: const NativeDirectMessageStorage(
                              channel: direct,
                            ),
                            attachments: const PrivateAttachmentStorage(
                              channel: attachments,
                            ),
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
          final store = t
              .widget<DirectThreadPage>(find.byType(DirectThreadPage))
              .store;
          final editor = find.descendant(
            of: find.byKey(const ValueKey('direct-message-draft')),
            matching: find.byType(EditableText),
          );
          final save = find.descendant(
            of: find.byKey(const ValueKey('direct-message-save-local')),
            matching: find.byType(IconButton),
          );
          await t.tap(find.text('记录请求').hitTestable());
          await qaSettle(t);
          const content = '确认后可恢复的本机稿';
          await t.enterText(editor, content);
          await t.pump(const Duration(milliseconds: 260));
          await store.flush();
          await t.pump();
          expect(store.thread('orbit')!.draft, content);
          final priorWrites = writes, priorReads = reads;
          uncertain = true;
          await t.tap(save.hitTestable());
          await qaSettle(t);
          expect(writes, priorWrites + 1);
          expect(store.loadError, contains('读取'));
          expect(store.thread('orbit'), isNull);
          expect(store.canContact, isFalse);
          expect(
            save,
            findsNothing,
            reason: 'cannot save an unresolved native outcome',
          );
          expect(find.text('重试读取').hitTestable(), findsOneWidget);
          expect(find.text('已发送'), findsNothing);
          await advancedShot(t, root, name: 'unknown-ack-read-required');
          await t.tap(find.text('重试读取').hitTestable());
          await qaSettle(t);
          expect(reads, priorReads + 1);
          expect(store.loadError, isNull);
          expect(
            writes,
            priorWrites + 1,
            reason: 'a genuine read is not an automatic resend',
          );
          expect(editor.hitTestable(), findsOneWidget);
          final value = t.widget<EditableText>(editor).controller.text;
          if (applied) {
            final records = store.thread('orbit')!.messages;
            expect(records, hasLength(1));
            expect(records.single.text, content);
            expect(records.single.state, DirectMessageState.localPending);
            expect(
              value,
              isEmpty,
              reason:
                  'only the real read proving the specific saved message may reconcile its draft',
            );
            expect(t.widget<IconButton>(save).onPressed, isNull);
          } else {
            expect(
              value,
              content,
              reason: 'a true no-commit read preserves the actual draft',
            );
            expect(store.thread('orbit')!.messages, isEmpty);
            expect(t.widget<IconButton>(save).onPressed, isNotNull);
            await t.tap(save.hitTestable());
            await qaSettle(t);
            expect(store.thread('orbit')!.messages, hasLength(1));
            expect(store.thread('orbit')!.messages.single.text, content);
            expect(
              store.thread('orbit')!.messages.single.state,
              DirectMessageState.localPending,
            );
          }
          expect(disk.keys, [ForumStore.meId]);
          expect(find.text('已发送'), findsNothing);
          await advancedShot(t, root, name: 'authoritative-read-single-record');
          expect(t.takeException(), isNull);
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          forum.dispose();
          messenger.setMockMethodCallHandler(local, null);
          messenger.setMockMethodCallHandler(direct, null);
          messenger.setMockMethodCallHandler(attachments, null);
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  }
}

// Actual private offline save: the real write starts immediately, the button
// has one truthful disabled glyph, the deferred top indicator alone loops.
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
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'advanced_test_support.dart';

bool get strict => Platform.environment['OFFLINE_PRIVATE_SAVE_BUSY'] == '1';

class _Disk implements DirectMessageStorage {
  Completer<void>? next;
  int writes = 0;
  String? raw;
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
  for (final reduced in [false, true]) {
    testWidgets(
      '0312 ${reduced ? "320/200 reduced" : "ordinary"} actual private busy and one loading source',
      (t) async {
        advancedViewport(t, narrow: reduced, reduced: reduced);
        await advancedCjk(t);
        final prefix = reduced ? 'reduced' : 'ordinary';
        final root = GlobalKey();
        final disk = _Disk();
        final channel = const MethodChannel('private-save-busy.fixture');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        final forum = ForumStore(channel: channel);
        await forum.load();
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumScope(
              store: forum,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: buildXTheme(
                  brightness: reduced ? Brightness.dark : Brightness.light,
                ),
                navigatorObservers: [LocalReceiptNavigatorObserver()],
                home: Scaffold(
                  body: Builder(
                    builder: (c) => Center(
                      child: TextButton(
                        onPressed: () => DirectMessages.open(
                          c,
                          peerId: 'orbit',
                          storage: disk,
                        ),
                        child: const Text('私聊实际入口'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await qaSettle(t);
        try {
          await t.tap(find.text('私聊实际入口'));
          await qaSettle(t);
          await t.tap(find.text('记录请求').hitTestable());
          await qaSettle(t);
          final store = t
              .widget<DirectThreadPage>(find.byType(DirectThreadPage))
              .store;
          final input = find.descendant(
            of: find.byKey(const ValueKey('direct-message-draft')),
            matching: find.byType(EditableText),
          );
          final button = find.byKey(
            const ValueKey('direct-message-save-local'),
          );
          final action = find.descendant(
            of: button,
            matching: find.byType(IconButton),
          );
          final glyph = find.descendant(
            of: button,
            matching: find.byKey(const ValueKey('send-feedback-glyph')),
          );
          final saveIcon = find.descendant(
            of: button,
            matching: find.byIcon(Icons.save_alt_rounded),
          );
          final spinner = find.descendant(
            of: button,
            matching: find.byType(CircularProgressIndicator),
          );
          await t.enterText(input, '真实保留的本机记录');
          await t.pump(const Duration(milliseconds: 260));
          await t.pump();
          await store.flush();
          await qaSettle(t);
          expect(saveIcon, findsOneWidget);
          final origin = t.getRect(glyph);
          final iconCenter = t.getCenter(saveIcon);
          await advancedShot(t, root, name: '$prefix-01-ready');
          final gate = disk.next = Completer<void>();
          final writes = disk.writes;
          await t.tap(action.hitTestable());
          await t.pump();
          expect(disk.next, isNull);
          expect(disk.writes, writes + 1);
          expect(store.thread('orbit')!.messages, isEmpty);
          expect(
            t.widget<SendFeedbackButton>(button).phase,
            SendFeedbackPhase.saving,
          );
          expect(t.widget<IconButton>(action).onPressed, isNull);
          final foundSave = saveIcon.evaluate().isNotEmpty;
          final loopCount = spinner.evaluate().length;
          print(
            'OFF0312_DM_BUSY $prefix actualSaveGlyph=$foundSave bottomLoops=$loopCount',
          );
          if (strict) {
            expect(foundSave, true);
            expect(loopCount, 0);
            expect(t.getCenter(saveIcon).dx, closeTo(iconCenter.dx, .5));
            expect(t.getCenter(saveIcon).dy, closeTo(iconCenter.dy, .5));
          }
          expectSameRect(origin, t.getRect(glyph), tolerance: .1);
          await advancedShot(t, root, name: '$prefix-02-first-busy');
          await t.pump(const Duration(milliseconds: 160));
          await t.pump();
          final feedback = find.byType(SendOutcomeFeedback);
          expect(feedback, findsOneWidget);
          expect(
            t.widget<SendOutcomeFeedback>(feedback).phase,
            SendOutcomePhase.loading,
          );
          expect(find.text('正在加载'), findsOneWidget);
          if (strict) expect(spinner, findsNothing);
          expect(store.thread('orbit')!.messages, isEmpty);
          await advancedShot(t, root, name: '$prefix-03-real-pending');
          gate.complete();
          await t.pump();
          await t.pump();
          expect(store.thread('orbit')!.messages, hasLength(1));
          expect(
            store.thread('orbit')!.messages.single.state,
            DirectMessageState.localPending,
          );
          expect(find.text('已发送'), findsNothing);
          expect(
            t.widget<SendOutcomeFeedback>(feedback).phase,
            SendOutcomePhase.success,
          );
          await advancedShot(t, root, name: '$prefix-04-actual-success');
          await t.enterText(input, '立刻下一条');
          await t.pump();
          expect(t.widget<IconButton>(action).onPressed, isNotNull);
          expect(saveIcon, findsOneWidget);
          expect(store.thread('orbit')!.messages, hasLength(1));
          await advancedShot(t, root, name: '$prefix-05-next-input');
          await qaSettle(t);
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          await t.pump(const Duration(milliseconds: 550));
          forum.dispose();
          messenger.setMockMethodCallHandler(channel, null);
        }
      },
    );
  }
}

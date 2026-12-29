// Real production direct-thread entry + native Flutter text-input protocol.
// No physical iOS IME or actual account/message delivery is implied.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';

import 'advanced_test_support.dart';

bool get baseline =>
    Platform.environment['RDFZ_DM_PREEDIT_LIFECYCLE_BASELINE'] == '1';

class _Disk implements DirectMessageStorage {
  final records = <String, String>{};
  final attemptsByAccount = <String, int>{};
  int attempts = 0;
  Completer<void>? blockNext;
  Completer<void>? entered;
  Completer<void>? held;

  void releaseForTeardown() {
    final gate = held ?? blockNext;
    if (gate != null && !gate.isCompleted) gate.complete();
  }

  @override
  Future<String?> read(String account) async => records[account];

  @override
  Future<void> write(String account, String json) async {
    attempts++;
    attemptsByAccount.update(account, (v) => v + 1, ifAbsent: () => 1);
    final gate = blockNext;
    if (gate != null) {
      blockNext = null;
      entered!.complete();
      held = gate;
      try {
        await gate.future;
      } finally {
        if (identical(held, gate)) held = null;
      }
    }
    records[account] = json;
  }

  DirectThread? saved(String account) {
    final raw = records[account];
    if (raw == null) return null;
    final data = jsonDecode(raw) as Map;
    expect(data['account'], account);
    final threads = data['threads'] as List;
    if (threads.isEmpty) return null;
    final row = threads.single as Map;
    return DirectThread.fromJson(row.cast<String, dynamic>());
  }
}

// Same platform lifecycle message used by Flutter's own binding tests.
// ServicesBinding synthesizes legal hidden/inactive intermediary states.
Future<void> lifecycle(WidgetTester t, AppLifecycleState state) async {
  final packet = const StringCodec().encodeMessage(state.toString())!;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(SystemChannels.lifecycle.name, packet, (_) {});
  await t.pump();
  expect(t.binding.lifecycleState, state);
}

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      'actual ${platform.name} direct editor preserves committed draft during native preedit lifecycle',
      (t) async {
        debugDefaultTargetPlatformOverride = platform;
        await lifecycle(t, AppLifecycleState.resumed);
        advancedViewport(t, narrow: platform == TargetPlatform.iOS);
        await advancedCjk(t);
        final root = GlobalKey();
        final directory = CampusRestrictionDirectory();
        final disk = _Disk();
        const channel = MethodChannel('direct-preedit-lifecycle.0312.fixture');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        final forum = ForumStore(
          channel: channel,
          campusRestrictions: directory,
        );
        await forum.load();
        final session = ValueNotifier<ForumStore>(forum);
        ForumStore? other;
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ValueListenableBuilder<ForumStore>(
                valueListenable: session,
                builder: (context, current, _) => ForumScope(
                  store: current,
                  child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    theme: buildXTheme(
                      brightness: platform == TargetPlatform.iOS
                          ? Brightness.dark
                          : Brightness.light,
                    ).copyWith(platform: platform),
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
            ),
          );
          await qaSettle(t);
          await t.tap(find.text('资料私聊入口'));
          await qaSettle(t);
          expect(find.byType(DirectThreadPage), findsOneWidget);
          await t.tap(find.text('记录请求').hitTestable());
          await qaSettle(t);
          final page = find.byType(DirectThreadPage);
          final store = t.widget<DirectThreadPage>(page).store;
          DirectThread thread() => store.thread('orbit')!;
          final editor = find.descendant(
            of: find.byKey(const ValueKey('direct-message-draft')),
            matching: find.byType(EditableText),
          );
          final save = find.descendant(
            of: find.byKey(const ValueKey('direct-message-save-local')),
            matching: find.byType(IconButton),
          );
          TextEditingController controller() =>
              t.widget<EditableText>(editor).controller;
          bool canSave() => t.widget<IconButton>(save).onPressed != null;
          expect(thread().contact, DirectContact.localRequest);
          expect(t.getSize(save).width, greaterThanOrEqualTo(48));
          expect(t.getSize(save).height, greaterThanOrEqualTo(48));
          await t.showKeyboard(editor);

          Future<void> native(
            String text, {
            TextRange composing = TextRange.empty,
          }) async {
            t.testTextInput.updateEditingValue(
              TextEditingValue(
                text: text,
                selection: TextSelection.collapsed(offset: text.length),
                composing: composing,
              ),
            );
            await t.pump();
            expect(controller().text, text);
          }

          Future<void> settleDisk() async {
            await t.pump(const Duration(milliseconds: 260));
            await t.pump();
            await store.flush();
            await t.pump();
          }

          Future<void> background({bool flush = true}) async {
            await lifecycle(t, AppLifecycleState.inactive);
            await lifecycle(t, AppLifecycleState.paused);
            if (flush) {
              await store.flush();
              await t.pump();
              await store.flush();
              await t.pump();
            }
          }

          Future<void> resume() async {
            await lifecycle(t, AppLifecycleState.resumed);
            await t.pump();
            await t.showKeyboard(editor);
            await t.pump();
          }

          // First commit a real durable draft, then stage uncommitted native IME text.
          const durable = '已保存';
          await native(durable);
          await settleDisk();
          expect(thread().draft, durable);
          final attemptsBefore = disk.attempts;
          const preedit = '已保存ni';
          await native(preedit, composing: const TextRange(start: 3, end: 5));
          expect(
            controller().value.composing,
            const TextRange(start: 3, end: 5),
          );
          expect(canSave(), isFalse);
          await settleDisk();
          expect(
            disk.attempts,
            attemptsBefore,
            reason: 'no ordinary debounce preedit write',
          );
          await advancedShot(
            t,
            root,
            name: '01-native-preedit-before-lifecycle',
          );

          await background();
          debugPrint(
            'R7_DM_PREEDIT_LIFECYCLE platform=${platform.name} phase=durable '
            'nativeRange=${controller().value.composing} deltaWrites=${disk.attempts - attemptsBefore} persisted=${thread().draft}',
          );
          expect(thread().messages, isEmpty);
          if (baseline) {
            expect(
              thread().draft,
              preedit,
              reason: 'diagnose actual old lifecycle preedit write',
            );
            expect(disk.attempts, greaterThan(attemptsBefore));
          } else {
            expect(thread().draft, durable);
            expect(disk.attempts, attemptsBefore);
          }

          await resume();
          const committed = '已保存你好';
          await native(committed);
          await settleDisk();
          expect(thread().draft, committed);
          expect(controller().value.composing, TextRange.empty);
          expect(canSave(), isTrue);

          // A native committed value that has not yet had its debounce must not
          // be lost merely because another preedit begins before suspension.
          const lastCommitted = '新的已完成稿';
          await native(lastCommitted);
          const secondPreedit = '新的已完成稿hao';
          await native(
            secondPreedit,
            composing: const TextRange(start: 6, end: 9),
          );
          expect(
            controller().value.composing,
            const TextRange(start: 6, end: 9),
          );
          expect(canSave(), isFalse);
          final second = disk.attempts;
          await background();
          debugPrint(
            'R7_DM_PREEDIT_LIFECYCLE platform=${platform.name} phase=last-committed '
            'nativeRange=${controller().value.composing} deltaWrites=${disk.attempts - second} persisted=${thread().draft}',
          );
          expect(thread().messages, isEmpty);
          if (baseline) {
            expect(
              thread().draft,
              secondPreedit,
              reason: 'old background saves unconfirmed composing suffix',
            );
          } else {
            expect(
              thread().draft,
              lastCommitted,
              reason: 'persist only last real native commit, not preedit',
            );
            expect(disk.attempts - second, 1);
          }
          await resume();

          // A previous durable write is still in-flight. The native preedit may
          // arrive before its ACK; recursive lifecycle flush must not save it.
          final priorGate = disk.blockNext = Completer<void>();
          disk.entered = Completer<void>();
          const pendingCommit = '正在写入的已完成稿';
          await native(pendingCommit);
          await t.pump(const Duration(milliseconds: 240));
          await t.pump();
          expect(disk.entered!.isCompleted, isTrue);
          expect(disk.saved(store.account)?.draft, isNot(pendingCommit));
          final beforeGateRelease = disk.attempts;
          const pendingPreedit = '正在写入的已完成稿ni';
          await native(
            pendingPreedit,
            composing: TextRange(
              start: pendingCommit.length,
              end: pendingPreedit.length,
            ),
          );
          expect(canSave(), isFalse);
          await background(flush: false);
          expect(
            disk.attempts,
            beforeGateRelease,
            reason: 'a second write must wait for the actual first ACK',
          );
          priorGate.complete();
          await t.pump();
          await store.flush();
          await t.pump();
          await store.flush();
          await t.pump();
          debugPrint(
            'R7_DM_PREEDIT_LIFECYCLE platform=${platform.name} phase=in-flight '
            'writesAfterAck=${disk.attempts - beforeGateRelease} persisted=${disk.saved(store.account)?.draft}',
          );
          if (baseline) {
            expect(
              disk.saved(store.account)?.draft,
              pendingPreedit,
              reason: 'diagnose recursive old preedit persistence',
            );
          } else {
            expect(
              disk.saved(store.account)?.draft,
              pendingCommit,
              reason: 'native composing text is not a durable draft',
            );
            expect(disk.attempts, beforeGateRelease);
          }
          await resume();
          const finalValue = '新的已完成稿好';
          await native(finalValue);
          await settleDisk();
          expect(thread().draft, finalValue);
          expect(canSave(), isTrue);
          await advancedShot(t, root, name: '02-committed-after-resume');
          await t.tap(save.hitTestable());
          await qaSettle(t);
          expect(thread().messages, hasLength(1));
          expect(thread().messages.single.text, finalValue);
          expect(
            thread().messages.single.state,
            DirectMessageState.localPending,
          );
          expect(thread().draft, isEmpty);
          expect(find.text('已发送'), findsNothing);

          // Account switch during a genuine old-account draft write plus native
          // composition. The old page must clear on that first account frame;
          // completing the old operation cannot persist preedit in either owner.
          await t.showKeyboard(editor);
          final lastGate = disk.blockNext = Completer<void>();
          disk.entered = Completer<void>();
          const oldCommit = '仅旧账号的完成稿';
          await native(oldCommit);
          await t.pump(const Duration(milliseconds: 240));
          await t.pump();
          expect(disk.entered!.isCompleted, isTrue);
          const oldPreedit = '仅旧账号的完成稿hao';
          await native(
            oldPreedit,
            composing: TextRange(
              start: oldCommit.length,
              end: oldPreedit.length,
            ),
          );
          await background(flush: false);
          other = ForumStore(
            channel: channel,
            campusSession: const CampusSession(
              memberId: 'other-demo',
              classId: 'other-class',
            ),
          );
          await other.load();
          session.value = other;
          await lifecycle(t, AppLifecycleState.resumed);
          await t.pump();
          expect(find.text('本机账户已切换，旧私聊已关闭。'), findsOneWidget);
          expect(editor, findsNothing);
          expect(find.text(oldCommit), findsNothing);
          expect(find.text(oldPreedit), findsNothing);
          final oldAttempts = disk.attemptsByAccount[store.account];
          lastGate.complete();
          await t.pump();
          await store.flush();
          await t.pump();
          await qaSettle(t);
          expect(disk.attemptsByAccount[store.account], oldAttempts);
          expect(disk.saved(store.account)?.draft, oldCommit);
          expect(disk.records['other-demo'], isNull);
          expect(find.text(oldPreedit), findsNothing);
          await advancedShot(
            t,
            root,
            name: '03-account-first-and-no-old-preedit',
          );
          expect(t.takeException(), isNull);
        } finally {
          // Even a failed diagnostic cannot retain its real old-account
          // writer and interfere with the next test's independent scope.
          disk.releaseForTeardown();
          await lifecycle(t, AppLifecycleState.resumed);
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          forum.dispose();
          other?.dispose();
          session.dispose();
          directory.dispose();
          messenger.setMockMethodCallHandler(channel, null);
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  }
}

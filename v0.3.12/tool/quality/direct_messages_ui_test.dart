import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart'
    show DirectContact;
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

class _LocalDisk implements DirectMessageStorage {
  final records = <String, String>{};
  @override
  Future<String?> read(String account) async => records[account];
  @override
  Future<void> write(String account, String json) async {
    records[account] = json;
  }
}

class _Host {
  _Host(this.t);
  final WidgetTester t;
  final directory = CampusRestrictionDirectory();
  final disk = _LocalDisk();
  final root = GlobalKey();
  final receiptNavigation = LocalReceiptNavigatorObserver();
  late final ForumStore forum;
  late final ValueNotifier<ForumStore> session;
  ForumStore? other;
  final channel = const MethodChannel('direct-messages.ui.fixture');

  Future<void> open({bool narrow = false, bool light = false}) async {
    advancedViewport(t, narrow: narrow);
    await advancedCjk(t);
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? '{}' : null,
    );
    forum = ForumStore(channel: channel, campusRestrictions: directory);
    await forum.load();
    session = ValueNotifier(forum);
    await t.pumpWidget(
      RepaintBoundary(
        key: root,
        child: ValueListenableBuilder<ForumStore>(
          valueListenable: session,
          builder: (_, current, __) => ForumScope(
            store: current,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: light
                  ? buildXTheme(brightness: Brightness.light)
                  : buildXTheme(),
              navigatorObservers: [receiptNavigation],
              home: Scaffold(
                body: Builder(
                  builder: (context) => Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: () =>
                              DirectMessages.open(context, storage: disk),
                          child: const Text('私聊入口'),
                        ),
                        TextButton(
                          onPressed: () => DirectMessages.open(
                            context,
                            peerId: 'orbit',
                            storage: disk,
                          ),
                          child: const Text('资料私聊入口'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle();
  }

  Future<void> settle([int count = 9]) async {
    for (var i = 0; i < count; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pump();
    expect(t.takeException(), isNull);
  }

  Finder get input => find.descendant(
    of: find.byKey(const ValueKey('direct-message-draft')),
    matching: find.byType(EditableText),
  );
  Future<void> shot(String name) async {
    final requested = Platform.environment['DM_REVIEW_DIR'];
    if (requested == null) return;
    final dir = Directory(requested)..createSync(recursive: true);
    final rb =
        root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await t.runAsync(() async {
      final image = await rb.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('${dir.path}/$name.png').writeAsBytesSync(
        bytes!.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      image.dispose();
    });
  }

  Future<void> switchAccount() async {
    other = ForumStore(
      channel: channel,
      campusSession: const CampusSession(
        memberId: 'other-demo',
        classId: 'other-class',
      ),
    );
    await other!.load();
    session.value = other!;
    await settle();
  }

  Future<void> close() async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    forum.dispose();
    other?.dispose();
    session.dispose();
    directory.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  }
}

void main() {
  testWidgets(
    'actual private route list/create request/restore draft/local queue/block/report/clear; no fake delivery',
    (t) async {
      final f = _Host(t);
      await f.open();
      try {
        await t.tap(find.text('私聊入口'));
        await f.settle();
        expect(find.byType(DirectMessagesPage), findsOneWidget);
        expect(find.text('暂无本机私聊记录'), findsOneWidget);
        await f.shot('01-direct-list-empty');
        await t.tap(find.text('选择示例联系人'));
        await f.settle();
        await t.tap(find.text('晚风与星轨').hitTestable().first);
        await f.settle();
        expect(find.byType(DirectThreadPage), findsOneWidget);
        expect(find.text('尚未记录联系请求'), findsOneWidget);
        final save = find.descendant(
          of: find.byKey(const ValueKey('direct-message-save-local')),
          matching: find.byType(IconButton),
        );
        expect(t.widget<IconButton>(save).onPressed, isNull);
        await t.tap(find.text('记录请求'));
        await f.settle();
        expect(find.text('本机联系请求 · 对方未收到、未同意'), findsOneWidget);
        await t.enterText(f.input, '明天一起复习物理吗？');
        await f.settle(7);
        expect(f.disk.records.values.single, contains('明天一起复习物理吗？'));
        expect(find.byType(MotionTextField), findsOneWidget);
        await t.tap(find.byType(BackButton).hitTestable().first);
        await f.settle();
        expect(find.byType(DirectMessagesPage), findsOneWidget);
        expect(find.text('本机草稿'), findsOneWidget);
        await t.tap(find.text('晚风与星轨'));
        await f.settle();
        expect(t.widget<EditableText>(f.input).controller.text, '明天一起复习物理吗？');
        await t.tap(save);
        await f.settle();
        expect(find.text('明天一起复习物理吗？'), findsOneWidget);
        expect(find.textContaining('待连接 · 未发送'), findsOneWidget);
        expect(find.text('已发送'), findsNothing);
        expect(find.text('已读'), findsNothing);
        expect(t.widget<EditableText>(f.input).controller.text, isEmpty);
        await f.shot('02-local-unsent-message');
        await t.tap(find.byTooltip('本机联系设置'));
        await f.settle();
        await t.tap(find.text('屏蔽（本机）'));
        await f.settle();
        expect(find.text('已在本机屏蔽'), findsOneWidget);
        expect(find.textContaining(' · 已取消'), findsOneWidget);
        expect(find.text('已在本机屏蔽，待连接记录已取消'), findsOneWidget);
        expect(
          t
              .widget<MotionTextField>(
                find.byKey(const ValueKey('direct-message-draft')),
              )
              .enabled,
          false,
        );
        await f.shot('03-blocked-local');
        await t.tap(find.byTooltip('本机联系设置'));
        await f.settle();
        await t.tap(find.text('举报／保存本机安全记录'));
        await f.settle();
        await t.tap(find.text('骚扰或不受欢迎的联系'));
        await f.settle();
        expect(f.disk.records.values.single, contains('harassment'));
        await t.tap(find.text('解除屏蔽'));
        await f.settle();
        expect(find.text('尚未记录联系请求'), findsOneWidget);
        expect(find.textContaining(' · 已取消'), findsOneWidget);
        await t.tap(find.byType(BackButton).hitTestable().first);
        await f.settle();
        await t.tap(find.byType(BackButton).hitTestable().first);
        await f.settle();
        await t.tap(find.text('私聊入口'));
        await f.settle();
        expect(find.text('晚风与星轨'), findsOneWidget);
        await t.tap(find.byTooltip('私聊本机设置'));
        await f.settle();
        await t.tap(find.text('清除本机私聊记录'));
        await f.settle();
        expect(find.text('清除当前账户的本机私聊？'), findsOneWidget);
        await t.tap(find.text('清除全部'));
        await f.settle();
        expect(find.text('暂无本机私聊记录'), findsOneWidget);
      } finally {
        await f.close();
      }
    },
  );

  testWidgets(
    'actual profile-route peer, 320dp/200% keyboard and trusted live restriction preserve local draft',
    (t) async {
      final f = _Host(t);
      await f.open(narrow: true, light: true);
      try {
        await t.tap(find.text('资料私聊入口'));
        await f.settle();
        expect(find.byType(DirectThreadPage), findsOneWidget);
        await t.tap(find.text('记录请求'));
        await f.settle();
        final private = t
            .widget<DirectThreadPage>(find.byType(DirectThreadPage))
            .store;
        expect(private.thread('orbit')!.contact, DirectContact.localRequest);
        expect(private.thread('orbit')!.messages, isEmpty);
        expect(find.text('联系请求未发送'), findsOneWidget);
        expect(find.byKey(const ValueKey('local-receipt')), findsNothing);
        await t.enterText(f.input, '本机待保存草稿');
        t.view.viewInsets = const FakeViewPadding(bottom: 540);
        await f.settle(6);
        await f.shot('04-narrow-2x-ime-draft');
        // The actual new editing intent must not leave the obsolete success
        // floating over truthful contact/offline state. The durable contact
        // request remains local, and its actual native draft is preserved.
        expect(find.text('已记录联系请求，尚未发送'), findsNothing);
        expect(private.thread('orbit')!.contact, DirectContact.localRequest);
        expect(private.thread('orbit')!.messages, isEmpty);
        expect(find.text('本机请求 · 未发送'), findsOneWidget);
        f.directory.updateFromVerifiedServer(
          viewerId: f.forum.campusSession.memberId,
          restriction: CampusRestriction(
            denied: {CampusAction.sendPrivateMessage},
            reason: CampusRestrictionReason.safety,
          ),
        );
        await f.settle(6);
        expect(
          find.byKey(const ValueKey('campus-restriction-sendPrivateMessage')),
          findsOneWidget,
        );
        expect(find.text('已记录联系请求，尚未发送'), findsNothing);
        final actualRestrictionButton = find
            .descendant(
              of: find.byKey(
                const ValueKey('campus-restriction-sendPrivateMessage'),
              ),
              matching: find.byType(TextButton),
            )
            .hitTestable();
        expect(actualRestrictionButton, findsOneWidget);
        expect(
          t
              .widget<MotionTextField>(
                find.byKey(const ValueKey('direct-message-draft')),
              )
              .enabled,
          false,
        );
        expect(t.widget<EditableText>(f.input).controller.text, '本机待保存草稿');
        expect(f.disk.records.values.single, contains('本机待保存草稿'));
        expect(
          t
              .widget<IconButton>(
                find.descendant(
                  of: find.byKey(const ValueKey('direct-message-save-local')),
                  matching: find.byType(IconButton),
                ),
              )
              .onPressed,
          isNull,
        );
        await f.shot('05-narrow-restriction-draft-preserved');
        f.directory.clear();
        t.view.viewInsets = const FakeViewPadding();
        await f.settle();
        expect(
          t
              .widget<MotionTextField>(
                find.byKey(const ValueKey('direct-message-draft')),
              )
              .enabled,
          true,
        );
        expect(t.widget<EditableText>(f.input).controller.text, '本机待保存草稿');
        await f.switchAccount();
        expect(find.text('本机账户已切换，旧私聊已关闭。'), findsOneWidget);
        expect(find.text('本机待保存草稿'), findsNothing);
        expect(f.disk.records[ForumStore.meId], contains('本机待保存草稿'));
        await f.shot('06-session-change-no-old-private-text');
      } finally {
        await f.close();
      }
    },
  );
  testWidgets(
    'real local save outcome clears on first restriction and account change frame',
    (t) async {
      final f = _Host(t);
      await f.open(light: true);
      try {
        await t.tap(find.text('资料私聊入口'));
        await f.settle();
        await t.tap(find.text('记录请求'));
        await f.settle();
        final feedback = find.byType(SendOutcomeFeedback);
        Finder save() => find
            .descendant(
              of: find.byKey(const ValueKey('direct-message-save-local')),
              matching: find.byType(IconButton),
            )
            .hitTestable();
        final oldAccount = f.forum.campusSession.memberId;

        Future<void> actualSave(String payload) async {
          await t.enterText(f.input, payload);
          await f.settle(6);
          expect(save(), findsOneWidget);
          await t.tap(save());
          await t.pump();
          await t.pump();
          expect(
            t.widget<SendOutcomeFeedback>(feedback).phase,
            SendOutcomePhase.success,
          );
          await t.pump(const Duration(milliseconds: 180));
          expect(
            t.widget<SendOutcomeFeedback>(feedback).phase,
            SendOutcomePhase.success,
          );
          expect(find.text(payload).hitTestable(), findsWidgets);
          expect(f.disk.records[oldAccount], contains(payload));
          expect(find.text('已发送'), findsNothing);
        }

        const first = '实际保存后立即限制';
        await actualSave(first);
        await advancedShot(t, f.root, name: 'r94-scope-restriction-before');
        f.directory.updateFromVerifiedServer(
          viewerId: oldAccount,
          restriction: CampusRestriction(
            denied: {CampusAction.sendPrivateMessage},
            reason: CampusRestrictionReason.safety,
          ),
        );
        await t.pump();
        // Existing local content remains readable, but a stale successful
        // write must not announce itself over the new trusted restriction.
        expect(feedback, findsNothing);
        expect(
          find.byKey(const ValueKey('campus-restriction-sendPrivateMessage')),
          findsOneWidget,
        );
        expect(find.text(first), findsWidgets);
        expect(t.takeException(), isNull);
        await advancedShot(t, f.root, name: 'r94-scope-restriction-first');

        f.directory.clear();
        await f.settle(3);
        const second = '实际保存后立即切换账户';
        await actualSave(second);
        await advancedShot(t, f.root, name: 'r94-scope-account-before');
        f.other = ForumStore(
          channel: f.channel,
          campusSession: const CampusSession(
            memberId: 'other-demo',
            classId: 'other-class',
          ),
        );
        await f.other!.load();
        f.session.value = f.other!;
        await t.pump();
        expect(find.text('本机账户已切换，旧私聊已关闭。'), findsOneWidget);
        expect(feedback, findsNothing);
        expect(find.text(first), findsNothing);
        expect(find.text(second), findsNothing);
        expect(f.disk.records[oldAccount], contains(second));
        expect(f.disk.records['other-demo'], isNull);
        expect(t.takeException(), isNull);
        await advancedShot(t, f.root, name: 'r94-scope-account-first');
        // The old result's actual timer must not revive on the new account.
        await t.pump(const Duration(milliseconds: 1900));
        expect(feedback, findsNothing);
        expect(find.text(second), findsNothing);
        expect(t.takeException(), isNull);
      } finally {
        await f.close();
      }
    },
  );
}

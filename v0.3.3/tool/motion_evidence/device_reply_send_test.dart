// Actual forum store, real editor routes, controlled local disk outcome only.
// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/cd_common.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import '../quality/advanced_test_support.dart';
import '../quality/discussion_motion_v4_test.dart' as real;
import 'local_receipt_integration_test.dart' as e;

class GateDisk extends real.FakeDisk {
  Completer<bool>? gate;
  @override
  void install() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(real.channel, (call) async {
      if (call.method == 'read') return '{}';
      if (call.method == 'save') {
        final pending = gate;
        gate = null;
        if (pending != null && !await pending.future)
          throw PlatformException(code: 'disk-full');
        if (refuse) throw PlatformException(code: 'disk-full');
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(real.channel, null));
  }
}

Finder get send => find.byTooltip('保存回复');
Finder get sendFeedback => find.byType(SendFeedbackButton);
SendFeedbackPhase phase(WidgetTester t) =>
    t.widget<SendFeedbackButton>(sendFeedback).phase;
Future<void> frame(
  WidgetTester t,
  GlobalKey key,
  String name, [
  int milliseconds = 16,
]) async {
  await t.pump(Duration(milliseconds: milliseconds));
  expect(t.takeException(), isNull);
  final dir = Platform.environment['DEVICE_SEND_FRAMES'];
  if (dir != null) await real.paint(t, key, '$dir/$name.png', 1.5);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'actual reply: composition, one pending save, durable failure retry success',
    (t) async {
      final disk = GateDisk();
      final (s, key) = await real.mount(t, disk);
      final sem = t.ensureSemantics();
      try {
        await real.open(t, 2);
        await t.tap(real.field);
        await qaSettle(t);
        final native = t.state<EditableTextState>(
          find
              .descendant(of: real.field, matching: find.byType(EditableText))
              .first,
        );
        t.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'ni',
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange(start: 0, end: 2),
          ),
        );
        await t.pump();
        expect(
          native.widget.controller.value.composing,
          const TextRange(start: 0, end: 2),
        );
        expect(
          t
              .widget<IconButton>(
                find.descendant(
                  of: sendFeedback,
                  matching: find.byType(IconButton),
                ),
              )
              .onPressed,
          isNull,
        );
        await t.tap(send, warnIfMissed: false);
        await t.pump();
        expect(s.replies.where((r) => r.body == 'ni'), isEmpty);
        expect(
          identical(
            t.state<EditableTextState>(
              find
                  .descendant(
                    of: real.field,
                    matching: find.byType(EditableText),
                  )
                  .first,
            ),
            native,
          ),
          isTrue,
        );
        const draft = '你好，周五见。';
        t.testTextInput.updateEditingValue(
          TextEditingValue(
            text: draft,
            selection: TextSelection.collapsed(offset: draft.length),
          ),
        );
        await qaSettle(t);
        expect(phase(t), SendFeedbackPhase.ready);
        await s.lastSave;
        final g = Completer<bool>();
        disk.gate = g;
        await t.tap(send.hitTestable());
        await frame(t, key, '00-pending-first', 0);
        expect(phase(t), SendFeedbackPhase.saving);
        expect(find.text('正在保存回复…'), findsOneWidget);
        expect(
          t
              .widget<IconButton>(
                find.descendant(
                  of: sendFeedback,
                  matching: find.byType(IconButton),
                ),
              )
              .onPressed,
          isNull,
        );
        for (var i = 1; i <= 6; i++) await frame(t, key, '0$i-pending', 32);
        // Duplicate taps during the pending write cannot queue another reply.
        await t.tap(send, warnIfMissed: false);
        await t.pump();
        expect(
          s.replies.where((r) => r.body == draft).length,
          lessThanOrEqualTo(1),
        );
        g.complete(false);
        await qaSettle(t);
        expect(phase(t), SendFeedbackPhase.failed);
        expect(find.text('回复保存失败，草稿已保留'), findsOneWidget);
        expect(native.widget.controller.text, draft);
        expect(s.replies.where((r) => r.body == draft), isEmpty);
        await frame(t, key, '07-failed', 0);
        final retry = Completer<bool>();
        disk.gate = retry;
        await t.tap(send.hitTestable());
        await frame(t, key, '08-retry-pending', 0);
        expect(phase(t), SendFeedbackPhase.saving);
        retry.complete(true);
        await frame(t, key, '09-committed', 16);
        await qaSettle(t);
        expect(phase(t), SendFeedbackPhase.saved);
        expect(find.text('回复已保存在本机'), findsOneWidget);
        expect(native.widget.controller.text, isEmpty);
        expect(s.replies.where((r) => r.body == draft), hasLength(1));
        await frame(t, key, '10-saved', 0);
        await t.enterText(real.textField, '下一条');
        await qaSettle(t);
        expect(phase(t), SendFeedbackPhase.ready);
        expect(find.text('回复已保存在本机'), findsNothing);
        // Same actual detail route, not a mock composer.
        await t.tap(find.byTooltip('查看原帖').hitTestable());
        await qaSettle(t);
        expect(find.byType(PostDetailScreen), findsOneWidget);
        expect(
          t
              .widget<MotionTextField>(
                find.byKey(const ValueKey('discussion-input')),
              )
              .controller
              .text,
          '下一条',
        );
        expect(t.getSize(send).shortestSide, greaterThanOrEqualTo(47.9));
        await frame(t, key, '11-detail-shared-draft', 0);
      } finally {
        sem.dispose();
        await real.finish(t, s);
      }
    },
  );

  testWidgets(
    'real app composer: persistent loading, failure retry, actual school receipt not public',
    (t) async {
      advancedViewport(t, narrow: true);
      await advancedCjk(t);
      // Use a real ForumApp and its navigation observer, with a channel fake
      // controlling exactly the local write response.
      final disk = GateDisk();
      disk.install();
      final s = ForumStore(channel: real.channel);
      await s.load();
      final a = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      );
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ForumApp(store: s, appearance: a),
        ),
      );
      await e.settle(t);
      final sem = t.ensureSemantics();
      try {
        await t.tap(find.text('全校').hitTestable().first);
        await e.settle(t);
        await t.tap(e.fab.first);
        await e.settle(t);
        expect(find.byType(ComposeScreen), findsOneWidget);
        const draft = '校内读书活动。';
        await t.enterText(find.byType(TextField).last, draft);
        await e.settle(t);
        await s.lastSave;
        final save = Completer<bool>();
        disk.gate = save;
        await t.tap(find.text('保存申请').hitTestable().first);
        await frame(t, key, '12-school-saving', 0);
        expect(find.text('保存中'), findsOneWidget);
        expect(find.byType(ComposeScreen), findsOneWidget);
        expect(find.bySemanticsLabel('申请已保存在本班，尚未公开'), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.key == const ValueKey('send-outcome-label') &&
                w.data == '申请已保存',
          ),
          findsNothing,
        );
        for (var i = 0; i < 3; i++)
          await frame(t, key, '12-school-saving-$i', 32);
        save.complete(false);
        await e.settle(t);
        expect(find.byType(ComposeScreen), findsOneWidget);
        // The existing global persistence-failure banner also owns a
        // retry action. Select the actual draft submit button, and verify
        // both real controls are separately hit-testable, not obscured.
        await frame(t, key, '13-school-failed', 0);
        final ownRetry = find.descendant(
          of: find.byType(CdPill),
          matching: find.text('重试'),
        );
        final diskRetry = find.byKey(const ValueKey('save-error-retry'));
        expect(ownRetry.hitTestable(), findsOneWidget);
        expect(diskRetry.hitTestable(), findsOneWidget);
        expect(find.bySemanticsLabel('保存失败，草稿仍在此处，请重试'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.key == const ValueKey('send-outcome-label') &&
                w.data == '申请失败',
          ),
          findsOneWidget,
        );
        expect(
          t.widget<TextField>(find.byType(TextField).last).controller!.text,
          draft,
        );
        expect(s.feedFor('本班级').any((p) => p.body == draft), isFalse);
        final retry = Completer<bool>();
        disk.gate = retry;
        await t.tap(ownRetry.hitTestable());
        await frame(t, key, '14-school-retry', 0);
        expect(find.text('保存中'), findsOneWidget);
        retry.complete(true);
        await e.settle(t);
        expect(find.byType(ComposeScreen), findsNothing);
        expect(find.bySemanticsLabel('申请已保存在本班，尚未公开'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.key == const ValueKey('send-outcome-label') &&
                w.data == '申请已保存',
          ),
          findsOneWidget,
        );
        expect(s.feedFor('本班级').any((p) => p.body == draft), isTrue);
        expect(s.feedFor('全校').any((p) => p.body == draft), isFalse);
        expect(e.fab.hitTestable(), findsOneWidget);
        await frame(t, key, '15-school-real-receipt', 0);
      } finally {
        sem.dispose();
        await e.finish(t, s, a);
      }
    },
  );
}

// Same real app entry and actual local-write gates, 16.667ms virtual frames.
// The controlled hold makes the original loading ring observable; it is not
// a production delay or physical device performance claim.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/cd_common.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'advanced_test_support.dart';
import 'offline_0312_reply_handoff_test.dart' as actual;

bool get strict => Platform.environment['OFFLINE_OUTCOME_SPEED'] == '1';
const step = Duration(microseconds: 16667);

class _Disk implements DirectMessageStorage {
  String? raw;
  Completer<void>? next;
  int writes = 0;
  @override
  Future<String?> read(String account) async => raw;
  @override
  Future<void> write(String account, String json) async {
    writes++;
    final g = next;
    next = null;
    if (g != null) await g.future;
    raw = json;
  }
}

class _Trace {
  _Trace(this.t, this.root);
  final WidgetTester t;
  final GlobalKey root;
  final hud = find.byType(SendOutcomeFeedback);
  final glyph = find.byKey(const ValueKey('send-outcome-glyph'));
  SendOutcomePhase? get phase =>
      hud.evaluate().isEmpty ? null : t.widget<SendOutcomeFeedback>(hud).phase;
  double alpha(Finder target) {
    var value = 1.0;
    for (final w in t.widgetList<Opacity>(
      find.ancestor(of: target, matching: find.byType(Opacity)),
    )) {
      value *= w.opacity;
    }
    return value;
  }

  int chroma(AdvancedShot shot, Rect r) {
    var count = 0;
    for (var y = r.top.ceil(); y < r.bottom.floor(); y++) {
      for (var x = r.left.ceil(); x < r.right.floor(); x++) {
        final c = shot.at(Offset(x + .5, y + .5));
        if (math.max(c.r, math.max(c.g, c.b)) -
                math.min(c.r, math.min(c.g, c.b)) >
            .10)
          count++;
      }
    }
    return count;
  }

  double get paintClock {
    // This exact animation drives the real CustomPaint arc. We also record
    // its actual PNG and chromatic glyph pixels, not an abstract timer alone.
    final painter = t.widget<CustomPaint>(glyph).painter!;
    return ((painter as dynamic).clock as Animation<double>).value;
  }

  Future<void> pending(String name, {required bool reduced}) async {
    int? firstMount, firstPaint, firstOpaque;
    for (var i = 0; i <= 34; i++) {
      if (i > 0) await t.pump(step);
      final shot = await advancedShot(
        t,
        root,
        name: '$name-pending-${i.toString().padLeft(3, '0')}',
      );
      if (phase == SendOutcomePhase.loading) {
        firstMount ??= i;
        final r = t.getRect(glyph);
        final colored = chroma(shot, r);
        if (alpha(glyph) > .12 && colored >= 10) firstPaint ??= i;
        if (alpha(glyph) > .98 && colored >= 10) firstOpaque ??= i;
      }
    }
    print(
      'R11_PENDING $name mount=$firstMount firstPaint=$firstPaint opaque=$firstOpaque dtUs=${step.inMicroseconds}',
    );
    expect(firstMount, isNotNull);
    expect(firstPaint, isNotNull);
    expect(firstOpaque, isNotNull);
    expect(phase, SendOutcomePhase.loading);
    expect(
      firstMount!,
      greaterThanOrEqualTo(8),
      reason: 'original local anti-flash remains, actual busy is immediate',
    );
    if (strict && !reduced) {
      expect(firstPaint!, lessThanOrEqualTo(12));
      expect(firstOpaque!, lessThanOrEqualTo(14));
    }
  }

  Future<void> terminal(
    String name, {
    required SendOutcomePhase expected,
    required String label,
    required bool reduced,
    required Finder row,
    required Finder control,
    bool interruptFailure = false,
  }) async {
    int? firstAck,
        firstRowMount,
        firstRowHit,
        firstControl,
        firstWord,
        firstTerminal,
        firstGone;
    var terminalInk = 0;
    for (var i = 0; i <= 120; i++) {
      if (i > 0)
        await t.pump(step);
      else
        await t.pump();
      final shot = await advancedShot(
        t,
        root,
        name: '$name-ack-${i.toString().padLeft(3, '0')}',
      );
      if (row.evaluate().isNotEmpty) firstRowMount ??= i;
      if (row.hitTestable().evaluate().isNotEmpty) firstRowHit ??= i;
      if (control.hitTestable().evaluate().isNotEmpty) firstControl ??= i;
      if (phase == expected) {
        firstAck ??= i;
        final word = find.descendant(of: hud, matching: find.text(label));
        if (word.evaluate().isNotEmpty && alpha(word.first) > .98)
          firstWord ??= i;
        if (paintClock >= .999 && glyph.evaluate().isNotEmpty) {
          final r = t.getRect(glyph);
          final colored = chroma(shot, r);
          if (colored >= 15) {
            firstTerminal ??= i;
            terminalInk = colored;
          }
        }
      }
      if (firstAck != null && phase == null) {
        firstGone = i;
        break;
      }
      if (interruptFailure && i == 28) break;
    }
    print(
      'R11_RESULT $name realAck=$firstAck rowMount=$firstRowMount rowHit=$firstRowHit controlHit=$firstControl word=$firstWord terminal=$firstTerminal terminalInk=$terminalInk gone=$firstGone dtUs=${step.inMicroseconds}',
    );
    expect(firstAck, isNotNull);
    expect(firstAck!, lessThanOrEqualTo(1));
    expect(firstWord, isNotNull);
    expect(firstTerminal, isNotNull);
    expect(terminalInk, greaterThanOrEqualTo(15));
    expect(firstControl, isNotNull);
    if (expected == SendOutcomePhase.success) {
      expect(firstRowMount, isNotNull);
      expect(firstRowMount!, lessThanOrEqualTo(2));
      expect(firstRowHit, isNotNull);
      expect(firstRowHit!, lessThanOrEqualTo(18));
      expect(firstGone, isNotNull);
    }
    if (strict) {
      expect(firstWord!, lessThanOrEqualTo(reduced ? 1 : 11));
      expect(firstTerminal!, lessThanOrEqualTo(reduced ? 1 : 14));
      if (expected == SendOutcomePhase.success)
        expect(firstGone!, lessThanOrEqualTo(56));
    }
  }
}

void main() {
  testWidgets(
    'speed actual vivid publish: reveal and commit without visual delay',
    (t) async {
      final (store, appearance, root, disk) = await actual.mount(t);
      final trace = _Trace(t, root);
      try {
        appearance.setMotion(MotionStyle.vivid);
        await qaSettle(t);
        final nav = find.byKey(const ValueKey('nav-compose')).hitTestable();
        expect(nav, findsOneWidget);
        await t.tap(nav);
        await qaSettle(t);
        final page = find.byType(ComposeScreen);
        final editor = find
            .descendant(of: page, matching: find.byType(EditableText))
            .hitTestable();
        const payload = '真实即时发布的校园记录';
        await t.enterText(editor, payload);
        await qaSettle(t);
        final pill = find
            .descendant(of: page, matching: find.byType(CdPill))
            .hitTestable();
        final gate = disk.nextSave = Completer<Object?>();
        final writes = disk.writes;
        final previous = store.lastSave;
        await t.tap(pill);
        expect(store.lastSave, isNot(same(previous)));
        await t.pump();
        expect(disk.nextSave, isNull);
        expect(disk.writes, writes + 1);
        expect(t.widget<CdPill>(pill).phase, SendFeedbackPhase.saving);
        expect(t.widget<CdPill>(pill).onTap, isNull);
        final post = store.posts.singleWhere((p) => p.body == payload);
        final row = find.byKey(
          ValueKey('post-${post.id}'),
          skipOffstage: false,
        );
        expect(row, findsNothing);
        await trace.pending('publish-vivid', reduced: false);
        gate.complete(null);
        await trace.terminal(
          'publish-vivid',
          expected: SendOutcomePhase.success,
          label: '发布成功',
          reduced: false,
          row: row,
          control: nav,
        );
        expect(page, findsNothing);
        expect(store.posts.where((p) => p.body == payload), hasLength(1));
        expect(nav, findsOneWidget);
      } finally {
        await actual.finish(t, store, appearance);
      }
    },
  );

  testWidgets('speed actual vivid expanded reply: failure and durable retry', (
    t,
  ) async {
    final (store, appearance, root, disk) = await actual.mount(t);
    final trace = _Trace(t, root);
    try {
      appearance.setMotion(MotionStyle.vivid);
      await qaSettle(t);
      await actual.openReply(t, half: true);
      await t.tap(find.byTooltip('全屏回复').hitTestable());
      await qaSettle(t);
      const payload = '实际失败后重试的回复';
      await t.enterText(actual.nativeExpanded, payload);
      await qaSettle(t);
      var gate = disk.nextSave = Completer<Object?>();
      await t.tap(actual.submitButton.hitTestable());
      await t.pump();
      expect(disk.nextSave, isNull);
      expect(t.widget<TextButton>(actual.submitButton).onPressed, isNull);
      final pending = store.replies.singleWhere((r) => r.body == payload);
      final initial = actual.reply(pending.id, offstage: true);
      expect(initial, findsNothing);
      await trace.pending('reply-fail-vivid', reduced: false);
      gate.completeError(PlatformException(code: 'disk-full'));
      await trace.terminal(
        'reply-fail-vivid',
        expected: SendOutcomePhase.failure,
        label: '回复失败',
        reduced: false,
        row: initial,
        control: actual.submitButton,
        interruptFailure: true,
      );
      expect(store.replies.where((r) => r.body == payload), isEmpty);
      expect(
        t.widget<EditableText>(actual.nativeExpanded).controller.text,
        payload,
      );
      expect(t.widget<TextButton>(actual.submitButton).onPressed, isNotNull);
      gate = disk.nextSave = Completer<Object?>();
      await t.tap(actual.submitButton.hitTestable());
      await t.pump();
      expect(disk.nextSave, isNull);
      final retry = store.replies.singleWhere((r) => r.body == payload);
      final row = actual.reply(retry.id, offstage: true);
      expect(row, findsNothing);
      await trace.pending('reply-success-vivid', reduced: false);
      gate.complete(null);
      await trace.terminal(
        'reply-success-vivid',
        expected: SendOutcomePhase.success,
        label: '回复成功',
        reduced: false,
        row: row,
        control: actual.nativeCompact,
      );
      expect(actual.expanded, findsNothing);
      expect(store.replies.where((r) => r.body == payload), hasLength(1));
    } finally {
      await actual.finish(t, store, appearance);
    }
  });

  for (final reduced in [false, true]) {
    testWidgets(
      'speed actual DM ${reduced ? "reduced" : "quick"} local ACK and live native control',
      (t) async {
        final (store, appearance, root, _) = await actual.mount(
          t,
          narrow: reduced,
          reduced: reduced,
        );
        final trace = _Trace(t, root);
        final disk = _Disk();
        final name = reduced ? 'dm-reduced' : 'dm-quick';
        try {
          appearance.setMotion(reduced ? MotionStyle.off : MotionStyle.quick);
          await qaSettle(t);
          unawaited(
            DirectMessages.open(
              t.element(find.byType(HomeShell)),
              peerId: 'orbit',
              storage: disk,
            ),
          );
          await qaSettle(t);
          await t.tap(find.text('记录请求').hitTestable());
          await qaSettle(t);
          final dm = find.byType(DirectThreadPage);
          final ds = t.widget<DirectThreadPage>(dm).store;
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
          await t.enterText(input, '真实本机记录，不冒称已发送');
          await t.pump(const Duration(milliseconds: 260));
          await t.pump();
          await ds.flush();
          await qaSettle(t);
          final gate = disk.next = Completer<void>();
          final writes = disk.writes;
          await t.tap(action.hitTestable());
          await t.pump();
          expect(disk.next, isNull);
          expect(disk.writes, writes + 1);
          expect(
            t.widget<SendFeedbackButton>(button).phase,
            SendFeedbackPhase.saving,
          );
          expect(t.widget<IconButton>(action).onPressed, isNull);
          expect(ds.thread('orbit')!.messages, isEmpty);
          await trace.pending(name, reduced: reduced);
          gate.complete();
          await t.pump();
          await t.pump();
          final message = ds.thread('orbit')!.messages.single;
          final row = find.byKey(ValueKey(message.id), skipOffstage: false);
          expect(message.state, DirectMessageState.localPending);
          await trace.terminal(
            name,
            expected: SendOutcomePhase.success,
            label: '保存成功',
            reduced: reduced,
            row: row,
            control: input,
          );
          expect(find.text('已发送'), findsNothing);
          await t.tap(find.byType(BackButton).hitTestable().first);
          await qaSettle(t);
          expect(dm, findsNothing);
        } finally {
          await actual.finish(t, store, appearance);
        }
      },
    );
  }
}

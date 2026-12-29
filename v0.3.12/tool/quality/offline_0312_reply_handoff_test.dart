// Actual 0.3.12 offline app, native editor and real mocked disk channel.
// No server or physical-device timing is claimed by the render captures.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/cd_common.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/discussion_motion.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'advanced_test_support.dart';

const channel = MethodChannel('campus.local');
const postId = 'offline0312-handoff-thread';
const oldId = 'offline0312-handoff-old2';
bool get strict => Platform.environment['OFFLINE_REPLY_HANDOFF'] == '1';

class DiskGate {
  Completer<Object?>? nextSave;
  int writes = 0;
  void install() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'read') return '{}';
      if (call.method == 'readAppearance') return <String, Object?>{};
      if (call.method == 'save') {
        writes++;
        final gate = nextSave;
        nextSave = null;
        if (gate != null) return await gate.future;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }
}

Finder get compact => find.byKey(const ValueKey('discussion-input'));
Finder get nativeCompact =>
    find.descendant(of: compact, matching: find.byType(EditableText));
Finder get expanded => find.byType(ComposeScreen);
Finder get nativeExpanded => find
    .descendant(of: expanded, matching: find.byType(EditableText))
    .hitTestable();
Finder get submit =>
    find.descendant(of: expanded, matching: find.byType(CdPill)).hitTestable();
Finder get submitButton =>
    find.descendant(of: submit, matching: find.byType(TextButton));
Finder get sheet => find.byKey(const ValueKey('discussion-surface'));
Finder reply(String id, {bool offstage = false}) =>
    find.byKey(ValueKey(id), skipOffstage: !offstage);

Future<(ForumStore, AppearanceController, GlobalKey, DiskGate)> mount(
  WidgetTester t, {
  bool narrow = false,
  bool reduced = false,
}) async {
  advancedViewport(t, narrow: narrow, reduced: reduced);
  await advancedCjk(t);
  final disk = DiskGate()..install();
  final store = ForumStore(channel: channel);
  await store.load();
  await store.lastSave;
  final stamp = DateTime.now().millisecondsSinceEpoch;
  store.posts.add(
    Post(
      id: postId,
      authorId: 'read',
      board: '本班级',
      body: '周五读书会，放学后见。',
      at: stamp,
      replyCount: 2,
    ),
  );
  store.replies.addAll([
    Reply(
      id: 'offline0312-handoff-old1',
      postId: postId,
      authorId: 'court',
      body: '我带一本诗集。',
      at: stamp - 200,
    ),
    Reply(
      id: oldId,
      postId: postId,
      authorId: 'read',
      body: '我先去占桌。',
      at: stamp - 100,
    ),
  ]);
  final appearance = AppearanceController(welcomePending: false);
  final root = GlobalKey();
  await t.pumpWidget(
    RepaintBoundary(
      key: root,
      child: ForumApp(store: store, appearance: appearance),
    ),
  );
  await qaSettle(t);
  if (narrow) {
    appearance.setMode(CampusAppearanceMode.dark);
    await qaSettle(t);
  }
  expect(find.byType(HomeShell), findsOneWidget);
  return (store, appearance, root, disk);
}

Future<void> finish(
  WidgetTester t,
  ForumStore store,
  AppearanceController appearance,
) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump();
  store.dispose();
  appearance.dispose();
}

Future<void> openReply(WidgetTester t, {required bool half}) async {
  // Exactly the production route helper used by feed reply/author clicks.
  // From that real route onward all controls are tapped/hit tested.
  unawaited(
    PostDetailScreen.open(
      t.element(find.byType(HomeShell)),
      postId,
      focusReply: half,
    ),
  );
  await qaSettle(t);
  expect(half ? sheet : find.byType(PostDetailScreen), findsOneWidget);
  expect(nativeCompact.hitTestable(), findsOneWidget);
}

Future<AdvancedShot> frame(
  WidgetTester t,
  GlobalKey root,
  String name, [
  int ms = 16,
]) async {
  await t.pump(Duration(milliseconds: ms));
  expect(t.takeException(), isNull);
  return advancedShot(t, root, name: name);
}

// Record the actual painted body's position in its own row. Ancestor
// route translation and real list scrolling cancel out. Use actual root
// rasterized PNG samples registered on that same local coordinate grid.
class _ArrivalSample {
  const _ArrivalSample(
    this.shot,
    this.globalRect,
    this.localSize,
    this.bodyOrigin,
    this.bodySize,
    this.frame,
    this.dark,
  );
  final AdvancedShot shot;
  final Rect globalRect;
  final Size localSize;
  final Offset bodyOrigin;
  final Size bodySize;
  final int frame;
  final bool dark;

  Color atLocal(Offset dp) => shot.at(
    Offset(
      globalRect.left + dp.dx / localSize.width * globalRect.width,
      globalRect.top + dp.dy / localSize.height * globalRect.height,
    ),
  );
}

int _registeredBodyPixels(_ArrivalSample a, _ArrivalSample b) {
  final area = (b.bodyOrigin & b.bodySize)
      .inflate(1)
      .intersect(Offset.zero & a.localSize)
      .intersect(Offset.zero & b.localSize);
  if (area.isEmpty) return 0;
  var changed = 0;
  for (var y = area.top.ceil(); y < area.bottom.floor(); y++) {
    for (var x = area.left.ceil(); x < area.right.floor(); x++) {
      final point = Offset(x + .5, y + .5);
      // Compare visible ink masks instead of global RGB drift: a mild
      // underlay shading change cannot masquerade as glyph movement.
      final av = a.atLocal(point).computeLuminance();
      final bv = b.atLocal(point).computeLuminance();
      final ai = a.dark ? av > .22 : av < .70;
      final bi = b.dark ? bv > .22 : bv < .70;
      if (ai != bi) changed++;
    }
  }
  return changed;
}

bool _fullyExposed(WidgetTester t, Rect area) {
  final list = find.byKey(const ValueKey('discussion-list'));
  if (list.evaluate().isEmpty) return false;
  final viewport = t.getRect(list).inflate(.75);
  if (!viewport.contains(area.topLeft) ||
      !viewport.contains(area.bottomRight)) {
    return false;
  }
  // Do not count painting hidden by the real outgoing surface or transient
  // HUD, irrespective of whether the previous route is already current.
  for (final overlay in [
    find.byType(ComposeScreen, skipOffstage: false),
    find.byKey(const ValueKey('send-outcome-card')),
  ]) {
    if (overlay.evaluate().isEmpty) continue;
    final render = t.renderObject<RenderBox>(overlay);
    if (!render.attached || !render.hasSize) continue;
    if (t.getRect(overlay).overlaps(area)) return false;
  }
  return true;
}

Future<void> span(WidgetTester t, int n) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 16));
    expect(t.takeException(), isNull);
  }
}

void ime(
  WidgetTester t,
  String text,
  int offset, {
  TextRange composing = TextRange.empty,
}) {
  t.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
      composing: composing,
    ),
  );
}

Future<void> expand(
  WidgetTester t,
  GlobalKey root,
  String prefix, {
  bool motion = true,
}) async {
  expect(find.byTooltip('全屏回复').hitTestable(), findsOneWidget);
  await t.tap(find.byTooltip('全屏回复').hitTestable());
  await t.pump();
  AdvancedShot? first, last;
  for (var i = 0; i < 25; i++) {
    final shot = await frame(
      t,
      root,
      '$prefix-expand-${i.toString().padLeft(2, '0')}',
    );
    first ??= shot;
    last = shot;
  }
  expect(expanded, findsOneWidget);
  expect(nativeExpanded, findsOneWidget);
  if (motion)
    expect(
      first!.changedIn(
        last!,
        Rect.fromLTWH(0, 0, first.width.toDouble(), first.height.toDouble()),
        threshold: 10,
      ),
      greaterThan(1000),
    );
  expect(
    t.state<EditableTextState>(nativeExpanded).widget.focusNode.hasFocus,
    isTrue,
  );
}

Future<void> closeExpanded(
  WidgetTester t,
  GlobalKey root,
  String prefix,
) async {
  if (strict) {
    expect(find.byTooltip('收起回复').hitTestable(), findsOneWidget);
    await t.tap(find.byTooltip('收起回复').hitTestable());
  } else {
    expect(find.byTooltip('取消').hitTestable(), findsOneWidget);
    await t.tap(find.byTooltip('取消').hitTestable());
    await qaSettle(t);
    expect(find.text('放弃这条回复'), findsOneWidget);
    await frame(t, root, '$prefix-old-discard-dialog', 0);
    // Explicitly discard only synthetic fixture text, to show the existing
    // flow's exact behavior without altering the production control.
    await t.tap(find.text('放弃这条回复').hitTestable());
  }
  for (var i = 0; i < 24; i++)
    await frame(t, root, '$prefix-collapse-${i.toString().padLeft(2, '0')}');
  await qaSettle(t);
  expect(expanded, findsNothing);
  if (strict) expect(find.text('放弃这条回复'), findsNothing);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final half in [true, false]) {
    testWidgets(
      '0.3.12 ${half ? 'sheet' : 'detail'} real expanded reply carries native selection and collapse draft',
      (t) async {
        final (store, appearance, root, disk) = await mount(
          t,
          narrow: !half,
          reduced: !half,
        );
        final prefix = half ? 'half' : 'detail-narrow';
        try {
          await openReply(t, half: half);
          final parent = t.state<EditableTextState>(nativeCompact);
          await t.enterText(nativeCompact, '原来的草稿');
          await qaSettle(t);
          ime(t, '原来的草稿', 2);
          await qaSettle(t);
          expect(
            parent.widget.controller.selection,
            const TextSelection.collapsed(offset: 2),
          );
          expect(
            t.getSize(find.byTooltip('全屏回复').hitTestable()).shortestSide,
            greaterThanOrEqualTo(48),
          );
          expect(
            t.getSize(find.byTooltip('保存回复').hitTestable()).shortestSide,
            greaterThanOrEqualTo(48),
          );
          await frame(t, root, '$prefix-original', 0);
          await expand(t, root, prefix, motion: half);
          final native = t.state<EditableTextState>(nativeExpanded);
          expect(native.widget.controller.text, '原来的草稿');
          expect(
            identical(native.widget.controller, parent.widget.controller),
            isFalse,
            reason:
                'two real native views must not share one EditableText controller',
          );
          print(
            'OFF0312_EXPAND_SELECTION $prefix actual=${native.widget.controller.selection.extentOffset}',
          );
          if (strict)
            expect(
              native.widget.controller.selection,
              const TextSelection.collapsed(offset: 2),
            );
          if (strict && !half) {
            ime(t, 'ni', 2, composing: const TextRange(start: 0, end: 2));
            await span(t, 5);
            expect(
              native.widget.controller.value.composing,
              const TextRange(start: 0, end: 2),
            );
            expect(t.widget<TextButton>(submitButton).onPressed, isNull);
            await t.tap(find.byTooltip('收起回复'));
            await span(t, 10);
            expect(expanded, findsOneWidget);
            expect(
              native.widget.controller.value.composing,
              const TextRange(start: 0, end: 2),
            );
            await frame(t, root, '$prefix-preedit-kept', 0);
          }
          ime(t, '收起前编辑过的草稿', 5);
          await qaSettle(t);
          expect(
            native.widget.controller.selection,
            const TextSelection.collapsed(offset: 5),
          );
          await frame(t, root, '$prefix-edited-expanded', 0);
          await closeExpanded(t, root, prefix);
          expect(nativeCompact, findsOneWidget);
          final returned = t.state<EditableTextState>(nativeCompact);
          print(
            'OFF0312_COLLAPSE_VALUE $prefix actual=${returned.widget.controller.text} selection=${returned.widget.controller.selection.extentOffset} identity=${identical(parent, returned)}',
          );
          expect(identical(parent, returned), isTrue);
          if (strict) {
            expect(returned.widget.controller.text, '收起前编辑过的草稿');
            expect(
              returned.widget.controller.selection,
              const TextSelection.collapsed(offset: 5),
            );
            expect(returned.widget.focusNode.hasFocus, isTrue);
          } else {
            expect(returned.widget.controller.text, '原来的草稿');
          }
          expect(store.replies.where((r) => r.postId == postId).length, 2);
          expect(disk.nextSave, isNull);
          await frame(t, root, '$prefix-returned-real', 0);
        } finally {
          await finish(t, store, appearance);
        }
      },
    );
  }

  testWidgets(
    '0.3.12 expanded reply actual disk failure/retry and real arrival after original route returns',
    (t) async {
      final (store, appearance, root, disk) = await mount(t);
      try {
        await openReply(t, half: true);
        final old = reply(oldId);
        expect(old, findsOneWidget);
        final oldElement = t.element(old);
        await t.enterText(nativeCompact, '第一次草稿');
        await qaSettle(t);
        await expand(t, root, 'send');
        await t.enterText(nativeExpanded, '扩展回复真实保存');
        await qaSettle(t);
        final payload = '扩展回复真实保存';
        final gate = disk.nextSave = Completer<Object?>();
        await t.tap(submitButton);
        await span(t, 11);
        expect(disk.nextSave, isNull);
        expect(find.text('正在加载'), findsOneWidget);
        expect(
          t.widget<SendOutcomeFeedback>(find.byType(SendOutcomeFeedback)).phase,
          SendOutcomePhase.loading,
        );
        expect(find.text('回复成功'), findsNothing);
        final pending = store.replies.singleWhere((r) => r.body == payload);
        final presentBeforeAck = reply(
          pending.id,
          offstage: true,
        ).evaluate().isNotEmpty;
        print(
          'OFF0312_EXPANDED_PENDING exposed=$presentBeforeAck id=${pending.id}',
        );
        if (strict)
          expect(
            presentBeforeAck,
            isFalse,
            reason:
                'no optimistic row from expanded reply before actual durability',
          );
        await frame(t, root, 'send-pending-actual', 0);
        gate.completeError(PlatformException(code: 'disk-full'));
        for (var i = 0; i < 24; i++)
          await frame(t, root, 'send-failure-${i.toString().padLeft(2, '0')}');
        expect(expanded, findsOneWidget);
        expect(store.replies.where((r) => r.body == payload), isEmpty);
        expect(
          t.state<EditableTextState>(nativeExpanded).widget.controller.text,
          payload,
        );
        expect(find.text('回复失败'), findsOneWidget);
        expect(
          t.widget<SendOutcomeFeedback>(find.byType(SendOutcomeFeedback)).phase,
          SendOutcomePhase.failure,
        );
        expect(t.widget<TextButton>(submitButton).onPressed, isNotNull);
        final retry = disk.nextSave = Completer<Object?>();
        await t.tap(submitButton);
        await span(t, 11);
        expect(disk.nextSave, isNull);
        expect(find.text('正在加载'), findsOneWidget);
        expect(
          t.widget<SendOutcomeFeedback>(find.byType(SendOutcomeFeedback)).phase,
          SendOutcomePhase.loading,
        );
        expect(find.text('回复成功'), findsNothing);
        final committed = store.replies.singleWhere((r) => r.body == payload);
        retry.complete(null);
        bool cueSeen = false, rowSeen = false;
        int? ackFrame, rowFrame, routeRemovedFrame;
        _ArrivalSample? firstMeasured, lastMeasured, firstExposed, lastExposed;
        for (var i = 0; i < 48; i++) {
          final shot = await frame(
            t,
            root,
            'send-success-return-${i.toString().padLeft(2, '0')}',
          );
          final status = find.byType(SendOutcomeFeedback);
          if (status.evaluate().isNotEmpty &&
              t.widget<SendOutcomeFeedback>(status).phase ==
                  SendOutcomePhase.success) {
            ackFrame ??= i;
          }
          if (expanded.evaluate().isEmpty) routeRemovedFrame ??= i;
          if (reply(committed.id).evaluate().isNotEmpty) {
            rowSeen = true;
            rowFrame ??= i;
            final arrival = find.byKey(
              ValueKey('reply-arrival-${committed.id}'),
            );
            final body = find.descendant(
              of: arrival,
              matching: find.text(payload),
            );
            if (arrival.evaluate().isNotEmpty && body.evaluate().isNotEmpty) {
              final cue = t.widget<DiscussionArrival>(arrival).cue;
              cueSeen = cueSeen || cue != null;
              final wrapper = t.renderObject<RenderBox>(arrival);
              final paragraph = t.renderObject<RenderBox>(body);
              final sample = _ArrivalSample(
                shot,
                t.getRect(arrival),
                wrapper.size,
                paragraph.localToGlobal(Offset.zero, ancestor: wrapper),
                paragraph.size,
                i,
                Theme.of(t.element(body)).brightness == Brightness.dark,
              );
              firstMeasured ??= sample;
              lastMeasured = sample;
              if (_fullyExposed(t, sample.globalRect)) {
                firstExposed ??= sample;
                lastExposed = sample;
              }
            }
          }
        }
        expect(expanded, findsNothing);
        expect(sheet, findsOneWidget);
        expect(rowSeen, isTrue);
        expect(store.replies.where((r) => r.body == payload).length, 1);
        expect(identical(t.element(old), oldElement), isTrue);
        final restored = t
            .state<EditableTextState>(nativeCompact)
            .widget
            .controller
            .text;
        expect(firstMeasured, isNotNull);
        expect(lastMeasured, isNotNull);
        expect(firstExposed, isNotNull);
        expect(lastExposed, isNotNull);
        final pixels = _registeredBodyPixels(firstExposed!, lastExposed!);
        final localPaint =
            (firstMeasured!.bodyOrigin - lastMeasured!.bodyOrigin).distance;
        final visibleLocalPaint =
            (firstExposed.bodyOrigin - lastExposed.bodyOrigin).distance;
        print(
          'OFF0312_EXPANDED_ACK cue=$cueSeen ackFrame=$ackFrame rowFrame=$rowFrame firstExposed=${firstExposed.frame} routeRemoved=$routeRemovedFrame localPaint=$localPaint visibleLocalPaint=$visibleLocalPaint registeredPixels=$pixels compactDraft=$restored oldIdentity=true',
        );
        if (strict) {
          expect(cueSeen, isTrue);
          expect(ackFrame, isNotNull);
          expect(rowFrame, isNotNull);
          expect(routeRemovedFrame, isNotNull);
          expect(
            rowFrame!,
            lessThanOrEqualTo(ackFrame! + 1),
            reason: 'logical feedback does not wait for exit animation',
          );
          expect(
            firstExposed.frame,
            lessThan(routeRemovedFrame!),
            reason: 'real body has appeared during exit, not after a timer',
          );
          expect(
            localPaint,
            greaterThan(2),
            reason: 'actual row-local paint transform, not route movement',
          );
          expect(
            visibleLocalPaint,
            greaterThan(.05),
            reason: 'the revealed body itself still moves, not only its route',
          );
          expect(
            pixels,
            greaterThan(30),
            reason: 'actual exposed row-local registered body ink changes',
          );
          expect(restored, isEmpty);
        } else {
          expect(cueSeen, isFalse);
        }
        await frame(t, root, 'send-real-final-row', 0);
        // Real authorization loss clears all discussion material, no cue replay.
        store.posts.removeWhere((p) => p.id == postId);
        store.notifyListeners();
        await t.pump();
        expect(reply(committed.id), findsNothing);
        expect(compact, findsNothing);
        expect(find.text('讨论不可见'), findsOneWidget);
        await frame(t, root, 'revoked-first-frame', 0);
      } finally {
        await finish(t, store, appearance);
      }
    },
  );
}

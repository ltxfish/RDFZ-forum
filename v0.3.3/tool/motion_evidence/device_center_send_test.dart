// Actual ForumApp, real routes/controls/store, controlled local disk Future.
// No physical Android FPS or online delivery claim.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/cd_common.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/pages/groups_bookmarks.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';
import '../quality/advanced_test_support.dart';
import '../quality/discussion_motion_v4_test.dart' as real;
import 'device_reply_send_test.dart' as disk_fixture;
import 'local_receipt_integration_test.dart' as e;

Finder get hud => find.byKey(const ValueKey('send-outcome-feedback'));
Finder get card => find.byKey(const ValueKey('send-outcome-card'));
Finder get glyph => find.byKey(const ValueKey('send-outcome-glyph'));
Finder get send => find.byTooltip('保存回复');
SendOutcomeFeedback outcome(WidgetTester t) =>
    t.widget<SendOutcomeFeedback>(hud);

const threadId = 'center-real-thread';
Future<(ForumStore, AppearanceController, GlobalKey)> mount(
  WidgetTester t,
  disk_fixture.GateDisk disk, {
  bool narrow = false,
  bool reduced = false,
  bool dark = false,
  bool thread = false,
}) async {
  advancedViewport(t, narrow: narrow, reduced: reduced);
  await advancedCjk(t);
  disk.install();
  final s = ForumStore(channel: real.channel);
  await s.load();
  if (thread) {
    final now = DateTime.now().millisecondsSinceEpoch;
    s.posts.add(
      Post(
        id: threadId,
        authorId: 'read',
        board: '本班级',
        body: '周五放学后交换书。',
        at: now,
      ),
    );
    s.replies.add(
      Reply(
        id: 'center-fixture-reply',
        postId: threadId,
        authorId: 'court',
        body: '我带一本诗。',
        at: now - 100,
      ),
    );
  }
  final a = AppearanceController.memory(
    initialDark: dark,
    welcomePending: false,
  );
  final key = GlobalKey();
  await t.pumpWidget(
    RepaintBoundary(
      key: key,
      child: ForumApp(store: s, appearance: a),
    ),
  );
  await qaSettle(t);
  return (s, a, key);
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await qaSettle(t);
  expect(f.hitTestable(), findsOneWidget);
  await t.tap(f.hitTestable());
  await qaSettle(t);
}

Future<void> frame(
  WidgetTester t,
  GlobalKey key,
  String name, [
  int ms = 16,
]) async {
  await t.pump(Duration(milliseconds: ms));
  expect(t.takeException(), isNull);
  final dir = Platform.environment['CENTER_SEND_FRAMES'];
  if (dir != null) await real.paint(t, key, '$dir/$name.png', 1.5);
}

void centerChecks(WidgetTester t) {
  expect(hud, findsOneWidget);
  expect(card.hitTestable(), findsNothing); // actual pointer pass-through
  final d = t.view.devicePixelRatio;
  final width = t.view.physicalSize.width / d,
      height = t.view.physicalSize.height / d;
  final top = t.view.viewPadding.top / d;
  final bottom =
      math.max(t.view.viewPadding.bottom, t.view.viewInsets.bottom) / d;
  final r = t.getRect(card);
  expect(r.center.dx, closeTo(width / 2, 1));
  expect(r.center.dy, closeTo((top + height - bottom) / 2, 1));
  expect(r.bottom, lessThanOrEqualTo(height - bottom + 1));
  expect(t.getSize(glyph), const Size.square(58));
}

Future<void> assertMorph(
  WidgetTester t,
  GlobalKey key,
  String tag,
  SendOutcomePhase phase,
  Offset original, {
  AdvancedShot? lastLoading,
}) async {
  await frame(t, key, '$tag-00', 0);
  expect(outcome(t).phase, phase);
  expect(t.getCenter(glyph).dx, closeTo(original.dx, 1));
  expect(t.getCenter(glyph).dy, closeTo(original.dy, 1));
  final rect = t.getRect(glyph);
  final early = await advancedShot(t, key);
  if (lastLoading != null) {
    final seams = lastLoading.changedIn(early, rect, threshold: 12);
    print('ARC_HANDOFF $tag changedPixelsOnFirstResult=$seams');
    expect(
      seams,
      lessThanOrEqualTo(18),
      reason: 'same actual arc on the first result frame, not a reset',
    );
  }
  for (var i = 1; i <= 20; i++) {
    await frame(t, key, '$tag-${i.toString().padLeft(2, '0')}', 16);
    expect(find.byKey(const ValueKey('send-outcome-label')), findsOneWidget);
  }
  final label = t.widget<Text>(
    find.byKey(const ValueKey('send-outcome-label')),
  );
  expect(label.data, outcome(t).intent.label(phase));
  final late = await advancedShot(t, key);
  final n = early.changedIn(late, rect, threshold: 15);
  print(
    'CENTER_MORPH $tag phase=$phase glyph=$rect changedPixels=$n centerDelta=${(t.getCenter(glyph) - original).distance}',
  );
  expect(
    n,
    greaterThan(35),
    reason: 'actual ring/mark raster changed, not only text',
  );
  expect(t.getCenter(glyph).dx, closeTo(original.dx, 1));
  expect(t.getCenter(glyph).dy, closeTo(original.dy, 1));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'actual reply central loading -> failure -> retry success; IME and quick next send',
    (t) async {
      final disk = disk_fixture.GateDisk();
      final (s, a, key) = await mount(t, disk, thread: true);
      final sem = t.ensureSemantics();
      try {
        await tap(t, find.text('本班').hitTestable().first);
        final row = find.byKey(const ValueKey('post-center-real-thread'));
        expect(row, findsOneWidget);
        final action = find
            .descendant(of: row, matching: find.bySemanticsLabel('回复，1'))
            .hitTestable();
        expect(action, findsOneWidget);
        await t.tap(action);
        await qaSettle(t);
        expect(real.surface, findsOneWidget);
        await t.tap(real.field);
        await qaSettle(t);
        t.view.viewInsets = const FakeViewPadding(bottom: 400);
        await qaSettle(t);
        const draft = '中央反馈真实回复';
        await t.enterText(real.textField, draft);
        await qaSettle(t);
        await s.lastSave;
        await frame(t, key, 'reply-idle-filled', 0);
        final fail = Completer<bool>();
        disk.gate = fail;
        await t.tap(send.hitTestable());
        await frame(t, key, 'reply-loading-00', 0);
        expect(outcome(t).phase, SendOutcomePhase.loading);
        centerChecks(t);
        final center = t.getCenter(glyph);
        expect(real.field.hitTestable(), findsOneWidget);
        expect(find.bySemanticsLabel('正在保存回复'), findsWidgets);
        // Slow local native future is not an invented timeout or result.
        for (var i = 1; i <= 8; i++)
          await frame(t, key, 'reply-loading-$i', 32);
        await t.pump(const Duration(seconds: 3));
        expect(outcome(t).phase, SendOutcomePhase.loading);
        await t.tap(send, warnIfMissed: false);
        await t.pump();
        expect(
          s.replies.where((r) => r.body == draft).length,
          lessThanOrEqualTo(1),
        );
        await frame(t, key, 'reply-last-loading-before-failure', 0);
        final oldArc = await advancedShot(t, key);
        fail.complete(false);
        await assertMorph(
          t,
          key,
          'reply-failure',
          SendOutcomePhase.failure,
          center,
          lastLoading: oldArc,
        );
        expect(t.widget<TextField>(real.textField).controller!.text, draft);
        expect(s.replies.where((r) => r.body == draft), isEmpty);
        expect(find.text('回复保存失败，草稿已保留'), findsOneWidget);
        // Retry while the result is visibly in the center, not after expiry.
        expect(card, findsOneWidget);
        expect(send.hitTestable(), findsOneWidget);
        final retry = Completer<bool>();
        disk.gate = retry;
        await t.tap(send.hitTestable());
        await frame(t, key, 'reply-retry-loading', 0);
        expect(outcome(t).phase, SendOutcomePhase.loading);
        final retryCenter = t.getCenter(glyph);
        await frame(t, key, 'reply-last-loading-before-success', 0);
        final retryArc = await advancedShot(t, key);
        retry.complete(true);
        await assertMorph(
          t,
          key,
          'reply-success',
          SendOutcomePhase.success,
          retryCenter,
          lastLoading: retryArc,
        );
        expect(s.replies.where((r) => r.body == draft), hasLength(1));
        expect(t.widget<TextField>(real.textField).controller!.text, isEmpty);
        expect(find.text('回复已保存在本机'), findsOneWidget);
        // A new actual draft can immediately replace the old success.
        await t.enterText(real.textField, '第二条立即保存');
        await t.pump();
        expect(hud, findsNothing);
        await t.tap(send.hitTestable());
        await qaSettle(t);
        expect(s.replies.where((r) => r.body == '第二条立即保存'), hasLength(1));
        expect(outcome(t).phase, SendOutcomePhase.success);
        // Actual close while success remains. No result sticks into next route.
        t.view.viewInsets = FakeViewPadding.zero;
        t.testTextInput.hide();
        await t.pump();
        expect(find.byTooltip('关闭讨论').hitTestable(), findsOneWidget);
        await t.tap(find.byTooltip('关闭讨论').hitTestable());
        await qaSettle(t);
        expect(hud, findsNothing);
        expect(real.surface, findsNothing);
      } finally {
        sem.dispose();
        await e.finish(t, s, a);
      }
    },
  );

  testWidgets(
    'real school composer: pending center -> same entry morph survives actual pop and next action',
    (t) async {
      final disk = disk_fixture.GateDisk();
      final (s, a, key) = await mount(t, disk);
      final sem = t.ensureSemantics();
      try {
        await tap(t, find.text('全校').hitTestable().first);
        await tap(t, e.fab.first);
        expect(find.byType(ComposeScreen), findsOneWidget);
        const draft = '这是一条本机学校申请';
        await t.enterText(find.byType(TextField).last, draft);
        await qaSettle(t);
        await s.lastSave;
        await frame(t, key, 'composer-idle-filled', 0);
        final gate = Completer<bool>();
        disk.gate = gate;
        await t.tap(find.text('保存申请').hitTestable().first);
        await frame(t, key, 'composer-loading-00', 0);
        expect(outcome(t).phase, SendOutcomePhase.loading);
        centerChecks(t);
        final element = t.element(hud), c = t.getCenter(glyph);
        for (var i = 1; i <= 8; i++)
          await frame(t, key, 'composer-loading-$i', 32);
        gate.complete(true);
        await frame(t, key, 'composer-return-first', 0);
        // The genuine Navigator pop is animated; the same entry is rebound.
        expect(outcome(t).phase, SendOutcomePhase.success);
        expect(identical(t.element(hud), element), isTrue);
        await assertMorph(
          t,
          key,
          'composer-success',
          SendOutcomePhase.success,
          c,
        );
        await qaSettle(t);
        expect(find.byType(ComposeScreen), findsNothing);
        expect(identical(t.element(hud), element), isTrue);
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
        expect(find.byKey(const ValueKey('local-receipt')), findsOneWidget);
        expect(s.feedFor('本班级').any((p) => p.body == draft), isTrue);
        expect(s.feedFor('全校').any((p) => p.body == draft), isFalse);
        // Result is still visible; actual bottom compose tap must work.
        expect(e.fab.hitTestable(), findsOneWidget);
        await t.tap(e.fab.hitTestable());
        await qaSettle(t);
        expect(find.byType(ComposeScreen), findsOneWidget);
        expect(hud, findsNothing);
      } finally {
        sem.dispose();
        await e.finish(t, s, a);
      }
    },
  );

  testWidgets(
    '320dp 200% reduced motion: actual group membership revocation keeps draft and no phantom send',
    (t) async {
      final disk = disk_fixture.GateDisk();
      final (s, a, key) = await mount(
        t,
        disk,
        narrow: true,
        reduced: true,
        dark: true,
      );
      final sem = t.ensureSemantics();
      try {
        await tap(t, find.byTooltip('打开个人菜单').hitTestable().first);
        await tap(t, find.text('本机社群').hitTestable().first);
        expect(find.byType(GroupsPage), findsOneWidget);
        await tap(t, find.text('加入社群').hitTestable().first);
        expect(find.byType(GroupDiscoveryPage), findsOneWidget);
        final query = find.descendant(
          of: find.byKey(const Key('community-search')),
          matching: find.byType(TextField),
        );
        await t.enterText(query, '校园摄影');
        await qaSettle(t);
        await tap(
          t,
          find
              .byWidgetPredicate((w) => w is Text && w.data == '校园摄影')
              .hitTestable()
              .first,
        );
        expect(find.byType(GroupPage), findsOneWidget);
        const demo = 'local-demo-photo-community';
        await tap(t, find.text('加入社群').hitTestable().first);
        expect(s.canReadGroupId(demo), isTrue);
        await tap(t, find.byTooltip('发帖').hitTestable().first);
        expect(find.byType(ComposeScreen), findsOneWidget);
        final editor = find
            .descendant(
              of: find.byType(ComposeScreen),
              matching: find.byType(TextField),
            )
            .first;
        const draft = '群组本机草稿';
        await t.enterText(editor, draft);
        await qaSettle(t);
        // Actual authoritative local membership change while editor is open.
        expect(await s.leaveCommunity(demo), isTrue);
        await qaSettle(t);
        expect(s.canReadGroupId(demo), isFalse);
        expect(find.text('社群权限已失效，草稿保留。'), findsOneWidget);
        expect(find.text('校园摄影'), findsNothing);
        expect(t.widget<TextField>(editor).controller!.text, draft);
        final publish = find.widgetWithText(TextButton, '发布');
        expect(t.widget<TextButton>(publish).onPressed, isNull);
        final label = find.descendant(of: publish, matching: find.text('发布'));
        final paragraph = t.renderObject<RenderParagraph>(label);
        final boxes = paragraph.getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 2),
        );
        expect(boxes, isNotEmpty);
        final glyphBounds = boxes
            .map((b) => b.toRect())
            .reduce((a, b) => a.expandToInclude(b));
        // The font's ink metrics can have a fractional negative leading.
        // Verify actual global glyph extent against the real full target,
        // and read the genuine raster before any geometry assertion.
        final target = t.getRect(publish);
        final globalGlyph = glyphBounds.shift(
          paragraph.localToGlobal(Offset.zero),
        );
        await frame(t, key, 'group-a2-large-label-before-assert', 0);
        final shot = await advancedShot(t, key);
        final inkRows = <int>[];
        final textRect = t.getRect(label).inflate(1);
        for (var y = textRect.top.floor(); y <= textRect.bottom.ceil(); y++) {
          for (var x = textRect.left.floor(); x <= textRect.right.ceil(); x++) {
            if (shot.lumaOf(Offset(x.toDouble(), y.toDouble())) > .18) {
              inkRows.add(y);
              break;
            }
          }
        }
        final inkHeight = inkRows.isEmpty
            ? 0
            : inkRows.last - inkRows.first + 1;
        print(
          'A2_LARGE_PILL globalGlyph=$globalGlyph paragraph=${paragraph.size} target=$target inkHeight=$inkHeight',
        );
        expect(globalGlyph.top, greaterThanOrEqualTo(target.top));
        expect(globalGlyph.bottom, lessThanOrEqualTo(target.bottom));
        expect(globalGlyph.left, greaterThanOrEqualTo(target.left));
        expect(globalGlyph.right, lessThanOrEqualTo(target.right));
        expect(glyphBounds.height, greaterThan(28));
        expect(
          inkHeight,
          greaterThanOrEqualTo(25),
          reason:
              'actual contrast-bearing CJK glyph raster is complete, not clipped',
        );

        await t.tap(publish, warnIfMissed: false);
        await qaSettle(t);
        expect(hud, findsNothing);
        expect(s.posts.where((p) => p.body == draft), isEmpty);
        await frame(t, key, 'group-revoked-draft', 0);
        expect(await s.joinCommunity(demo), isTrue);
        await qaSettle(t);
        expect(t.widget<TextButton>(publish).onPressed, isNotNull);
        expect(s.posts.where((p) => p.body == draft), isEmpty);
        final g = Completer<bool>();
        disk.gate = g;
        await t.tap(publish.hitTestable());
        await frame(t, key, 'group-reduced-loading', 0);
        expect(outcome(t).phase, SendOutcomePhase.loading);
        centerChecks(t);
        final rect = t.getRect(glyph), still = await advancedShot(t, key);
        await frame(t, key, 'group-reduced-loading-later', 240);
        final after = await advancedShot(t, key);
        expect(
          still.changedIn(after, rect, threshold: 8),
          0,
          reason: 'reduced motion has no rotating ring',
        );
        g.complete(true);
        await frame(t, key, 'group-reduced-saved-first', 0);
        expect(outcome(t).phase, SendOutcomePhase.success);
        await qaSettle(t);
        expect(find.byType(GroupPage), findsOneWidget);
        expect(
          s.posts.where((p) => p.body == draft && p.groupId == demo),
          hasLength(1),
        );
        expect(find.bySemanticsLabel('已保存在本机群组'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.key == const ValueKey('send-outcome-label') &&
                w.data == '发布成功',
          ),
          findsOneWidget,
        );
        await frame(t, key, 'group-reduced-saved', 0);
      } finally {
        sem.dispose();
        await e.finish(t, s, a);
      }
    },
  );
  testWidgets('A dark actual reply: press silhouette and center three states', (
    t,
  ) async {
    final disk = disk_fixture.GateDisk();
    final (s, a, key) = await mount(t, disk, dark: true, thread: true);
    try {
      await tap(t, find.text('本班').hitTestable().first);
      final row = find.byKey(const ValueKey('post-center-real-thread'));
      final action = find
          .descendant(of: row, matching: find.bySemanticsLabel('回复，1'))
          .hitTestable();
      final sem = t.ensureSemantics();
      try {
        await t.tap(action);
        await qaSettle(t);
        expect(real.surface, findsOneWidget);
        await t.tap(real.field);
        await qaSettle(t);
        await t.enterText(real.textField, '明天一起读书');
        await qaSettle(t);
        await s.lastSave;
        final hit = t.getRect(send);
        expect(hit.size, const Size.square(48));
        final elastic = find
            .ancestor(of: send, matching: find.byType(ElasticPress))
            .first;
        final render = t.renderObject<RenderElasticPress>(elastic);
        expect(render.feedbackRect.size, const Size.square(34));
        await frame(t, key, 'dark-reply-idle', 0);
        final press = await t.startGesture(hit.center);
        await frame(t, key, 'dark-reply-held', 96);
        expect(render.contactScale, lessThan(1));
        await press.cancel();
        await qaSettle(t);
        expect(render.contactScale, closeTo(1, .003));
        expect(hud, findsNothing);
        final fail = Completer<bool>();
        disk.gate = fail;
        await t.tap(send.hitTestable());
        await frame(t, key, 'dark-reply-loading', 80);
        centerChecks(t);
        expect(outcome(t).phase, SendOutcomePhase.loading);
        final center = t.getCenter(glyph);
        fail.complete(false);
        await assertMorph(
          t,
          key,
          'dark-reply-failure',
          SendOutcomePhase.failure,
          center,
        );
        expect(t.widget<TextField>(real.textField).controller!.text, '明天一起读书');
        final ok = Completer<bool>();
        disk.gate = ok;
        await t.tap(send.hitTestable());
        await frame(t, key, 'dark-reply-retry', 32);
        final c = t.getCenter(glyph);
        ok.complete(true);
        await assertMorph(
          t,
          key,
          'dark-reply-success',
          SendOutcomePhase.success,
          c,
        );
        expect(s.replies.where((r) => r.body == '明天一起读书'), hasLength(1));
      } finally {
        sem.dispose();
      }
    } finally {
      await e.finish(t, s, a);
    }
  });
  testWidgets(
    'short actual publish: loading arc stays continuous through failure and successful retry',
    (t) async {
      final disk = disk_fixture.GateDisk();
      final (s, a, key) = await mount(t, disk);
      final sem = t.ensureSemantics();
      const draft = '明天图书馆见。';
      try {
        await tap(t, find.text('本班').hitTestable().first);
        await tap(t, e.fab.first);
        await t.enterText(find.byType(TextField).last, draft);
        await qaSettle(t);
        await s.lastSave;
        await frame(t, key, 'post-before', 0);
        final failure = Completer<bool>();
        disk.gate = failure;
        await t.tap(find.text('发布').hitTestable().first);
        await frame(t, key, 'post-load-failure-00', 0);
        centerChecks(t);
        expect(outcome(t).phase, SendOutcomePhase.loading);
        expect(
          t.widget<Text>(find.byKey(const ValueKey('send-outcome-label'))).data,
          '正在加载',
        );
        final c = t.getCenter(glyph);
        for (var i = 1; i <= 12; i++) {
          await frame(
            t,
            key,
            'post-load-failure-${i.toString().padLeft(2, '0')}',
            16,
          );
        }
        final last = await advancedShot(t, key);
        final failureGlyph = t.element(glyph);
        failure.complete(false);
        await assertMorph(
          t,
          key,
          'post-failure',
          SendOutcomePhase.failure,
          c,
          lastLoading: last,
        );
        expect(identical(t.element(glyph), failureGlyph), isTrue);
        expect(
          t.widget<Text>(find.byKey(const ValueKey('send-outcome-label'))).data,
          '发布失败',
        );
        expect(find.bySemanticsLabel('保存失败，草稿仍在此处，请重试'), findsOneWidget);
        expect(
          t.widget<TextField>(find.byType(TextField).last).controller!.text,
          draft,
        );
        expect(s.posts.where((p) => p.body == draft), isEmpty);
        final success = Completer<bool>();
        disk.gate = success;
        final retry = find
            .descendant(of: find.byType(CdPill), matching: find.text('重试'))
            .hitTestable();
        expect(retry, findsOneWidget);
        await t.tap(retry);
        await frame(t, key, 'post-load-success-00', 0);
        expect(outcome(t).phase, SendOutcomePhase.loading);
        final cg = t.getCenter(glyph);
        for (var i = 1; i <= 12; i++) {
          await frame(
            t,
            key,
            'post-load-success-${i.toString().padLeft(2, '0')}',
            16,
          );
        }
        final lastSuccess = await advancedShot(t, key);
        final oldElement = t.element(hud);
        final successGlyph = t.element(glyph);
        success.complete(true);
        await assertMorph(
          t,
          key,
          'post-success',
          SendOutcomePhase.success,
          cg,
          lastLoading: lastSuccess,
        );
        await qaSettle(t);
        expect(identical(t.element(hud), oldElement), isTrue);
        expect(identical(t.element(glyph), successGlyph), isTrue);
        expect(
          t.widget<Text>(find.byKey(const ValueKey('send-outcome-label'))).data,
          '发布成功',
        );
        expect(find.bySemanticsLabel('已保存在本班'), findsOneWidget);
        expect(s.feedFor('本班级').where((p) => p.body == draft), hasLength(1));
        expect(s.feedFor('全校').where((p) => p.body == draft), isEmpty);
        expect(e.fab.hitTestable(), findsOneWidget);
      } finally {
        sem.dispose();
        await e.finish(t, s, a);
      }
    },
  );
}

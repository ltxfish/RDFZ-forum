// A single fixture usable unchanged on integrated v3 and this visual patch.
// Actual ForumApp, real composer, local persisted applicant, same route/
// viewport/typeface. Captures use the Flutter engine, not a device FPS claim.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import '../quality/advanced_test_support.dart';
import 'local_receipt_integration_test.dart' as evidence;

class _LocalDisk extends MethodChannel {
  const _LocalDisk() : super('visual-discussion.fixture.local');
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async =>
      method == 'read' ? '{}' as T? : null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final dark in [false, true]) {
    testWidgets(
      'same-route discussion visual proof: ${dark ? "dark" : "light"}',
      (t) async {
        advancedViewport(t);
        await advancedCjk(t);
        final store = ForumStore(channel: const _LocalDisk());
        await store.load();
        final theme = AppearanceController.memory(
          initialDark: dark,
          welcomePending: false,
        );
        final key = GlobalKey();
        final prefix = dark ? 'dark' : 'light';
        final semantics = t.ensureSemantics();
        Future<void> shot(String name) =>
            evidence.shot(t, key, '$prefix-$name');

        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: key,
              child: ForumApp(store: store, appearance: theme),
            ),
          );
          await evidence.settle(t);
          await t.tap(find.text('全校').hitTestable().first);
          await evidence.settle(t);
          await t.tap(evidence.fab.first);
          await evidence.settle(t);
          expect(find.byType(ComposeScreen), findsOneWidget);
          expect(find.text('审核未连接 · 仅本机保存'), findsOneWidget);
          final body = '周五放学后，图书馆见。带上喜欢的一本书。';
          await t.enterText(find.byType(TextField).last, body);
          await evidence.settle(t);
          await shot('composer');
          final audience = qaSemanticButton('选择发布范围');
          expect(audience, findsOneWidget);
          await t.tap(audience);
          await evidence.settle(t);
          expect(find.text('发布范围'), findsOneWidget);
          await shot('scope');
          await t.tap(find.text('申请全校').hitTestable().last);
          await evidence.settle(t);
          await t.tap(find.text('保存申请').hitTestable().first);
          await evidence.settle(t);
          final p = store.posts.singleWhere((p) => p.body == body);
          expect(store.feedFor('本班级'), contains(p));
          expect(store.feedFor('全校'), isNot(contains(p)));
          expect(evidence.receipt, findsOneWidget);
          expect(evidence.fab, findsOneWidget);
          await t.tap(find.text('本班').hitTestable().first);
          await evidence.settle(t);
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
          await shot('pending-receipt');

          final tile = find.byKey(ValueKey('post-${p.id}'));
          final replyAction = find
              .descendant(of: tile, matching: find.bySemanticsLabel('回复'))
              .hitTestable();
          expect(replyAction, findsOneWidget);
          await t.tap(replyAction);
          await evidence.settle(t);
          expect(
            find.byKey(const ValueKey('discussion-surface')),
            findsOneWidget,
          );
          expect(find.text('还没有回复'), findsOneWidget);
          await shot('reply-sheet');
          await t.tap(find.byTooltip('查看原帖').hitTestable().first);
          await evidence.settle(t);
          expect(find.byType(PostDetailScreen), findsOneWidget);
          expect(find.text('还没有回复'), findsOneWidget);
          final field = find.byKey(const ValueKey('discussion-input'));
          expect(field, findsOneWidget);
          final rect = t.getRect(field);
          await shot('empty-detail');
          await t.tap(find.byType(TextField).last);
          await evidence.settle(t);
          // Visual focus change cannot move the native editable geometry.
          expectSameRect(rect, t.getRect(field), tolerance: .5);
          const draft = '我带两本诗集。';
          await t.enterText(find.byType(TextField).last, draft);
          await evidence.settle(t);
          expect(t.widget<MotionTextField>(field).controller.text, draft);
          await shot('focused-detail');
          expect(find.byTooltip('全屏回复').hitTestable(), findsOneWidget);
          await t.tap(find.byTooltip('全屏回复').hitTestable());
          await evidence.settle(t);
          expect(find.byType(ComposeScreen), findsOneWidget);
          expect(
            t
                .widget<MotionTextField>(find.byType(MotionTextField).last)
                .controller
                .text,
            draft,
          );
          await shot('full-reply');
        } finally {
          semantics.dispose();
          await evidence.finish(t, store, theme);
        }
      },
    );
  }
}

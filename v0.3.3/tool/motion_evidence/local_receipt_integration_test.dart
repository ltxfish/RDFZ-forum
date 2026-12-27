// Actual integrated ForumApp, not a mock bottom bar. The assertion is made
// while the truthful receipt is still in the tree: no waiting for its timer,
// no extra feed scroll, no synthetic click-through or guessed coordinates.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/compose_detail/review_feedback.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import '../quality/advanced_test_support.dart';

class _Disk extends MethodChannel {
  const _Disk() : super('receipt.integration.local');
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async =>
      method == 'read' ? '{}' as T? : null;
}

Finder get receipt => find.byKey(const ValueKey('local-receipt'));
Finder get fab => find.byKey(const Key('nav-compose')).hitTestable();
Future<void> settle(WidgetTester t) async {
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}

Future<(ForumStore, AppearanceController, GlobalKey)> app(
  WidgetTester t,
) async {
  advancedViewport(t);
  await advancedCjk(t);
  final s = ForumStore(channel: const _Disk());
  await s.load();
  final a = AppearanceController.memory(
    initialDark: false,
    welcomePending: false,
  );
  final k = GlobalKey();
  await t.pumpWidget(
    RepaintBoundary(
      key: k,
      child: ForumApp(store: s, appearance: a),
    ),
  );
  await settle(t);
  return (s, a, k);
}

Future<void> shot(WidgetTester t, GlobalKey k, String name) async {
  final dir = Platform.environment['LOCAL_RECEIPT_SHOTS'];
  if (dir == null) return;
  final rb = k.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final im = await rb.toImage(pixelRatio: 2);
    final data = (await im.toByteData(format: ui.ImageByteFormat.png))!;
    im.dispose();
    File('$dir/$name.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
  });
}

Future<void> finish(
  WidgetTester t,
  ForumStore s,
  AppearanceController a,
) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump();
  s.dispose();
  a.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'school application receipt remains visible while nav-compose opens a second real editor',
    (t) async {
      final (s, a, key) = await app(t);
      final semantics = t.ensureSemantics();
      try {
        await t.tap(find.text('全校').hitTestable().first);
        await settle(t);
        await t.tap(fab.first);
        await settle(t);
        expect(find.byType(ComposeScreen), findsOneWidget);
        const body = '招募天文观察小队，周五一起观察。';
        await t.enterText(find.byType(TextField).last, body);
        await t.pump();
        await t.tap(find.text('保存申请').hitTestable().first);
        await settle(t);
        expect(find.byType(ComposeScreen), findsNothing);
        expect(s.feedFor('本班级').any((p) => p.body == body), isTrue);
        expect(s.feedFor('全校').any((p) => p.body == body), isFalse);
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
        expect(receipt, findsOneWidget);
        // Same causal route as the independent failing QA: switch to class
        // and immediately use the bottom nav; no extra 500 ms or drag.
        await t.tap(find.text('本班').hitTestable().first);
        await settle(t);
        expect(find.text(body), findsWidgets);
        expect(receipt, findsOneWidget);
        expect(fab, findsOneWidget);
        // ignore: avoid_print
        print(
          'SECOND_COMPOSE visible_receipt=1 hit=${fab.evaluate().length} rect=${t.getRect(fab)} inset=${t.view.viewInsets.bottom}',
        );
        await shot(t, key, 'second-compose-after');
        await t.tap(fab);
        await settle(t);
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
        expect(find.text('仅本机保存'), findsWidgets);
      } finally {
        semantics.dispose();
        await finish(t, s, a);
      }
    },
  );
  testWidgets(
    'publish then detail then immediately expand native reply; new reply receipt also leaves footer actionable',
    (t) async {
      final (s, a, key) = await app(t);
      final semantics = t.ensureSemantics();
      try {
        await t.tap(find.text('本班').hitTestable().first);
        await settle(t);
        await t.tap(fab.first);
        await settle(t);
        const body = '一起去图书馆交换旧书。';
        await t.enterText(find.byType(TextField).last, body);
        await t.pump();
        await t.tap(find.text('发布').hitTestable().first);
        await settle(t);
        expect(find.bySemanticsLabel('已保存在本班'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.key == const ValueKey('send-outcome-label') &&
                w.data == '发布成功',
          ),
          findsOneWidget,
        );
        expect(receipt, findsOneWidget);
        await t.tap(find.text(body).hitTestable().first);
        await settle(t);
        expect(find.byType(PostDetailScreen), findsOneWidget);
        expect(find.bySemanticsLabel('已保存在本班'), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.key == const ValueKey('send-outcome-label') &&
                w.data == '发布成功',
          ),
          findsNothing,
        );
        final field = find.byType(MotionTextField).last;
        const draft = '周五带两本书。';
        await t.enterText(find.byType(TextField).last, draft);
        await t.pump();
        expect(t.widget<MotionTextField>(field).controller.text, draft);
        final expand = find.byTooltip('全屏回复').hitTestable();
        expect(expand, findsOneWidget);
        // ignore: avoid_print
        print(
          'REPLY_EXPAND route_old_receipt=0 hit=${expand.evaluate().length} rect=${t.getRect(expand)} inset=${t.view.viewInsets.bottom}',
        );
        await shot(t, key, 'reply-expand-after');
        await t.tap(expand);
        await settle(t);
        expect(find.byType(ComposeScreen), findsOneWidget);
        expect(
          t
              .widget<MotionTextField>(find.byType(MotionTextField).last)
              .controller
              .text,
          draft,
        );
        await t.tap(find.text('回复').hitTestable().last);
        await settle(t);
        final p = s.posts.singleWhere((p) => p.body == body);
        expect(s.repliesTo(p).where((r) => r.body == draft), hasLength(1));
        expect(find.byType(PostDetailScreen), findsOneWidget);
        expect(find.text('回复已保存在本机'), findsOneWidget);
        expect(receipt, findsOneWidget);
        expect(find.byTooltip('全屏回复').hitTestable(), findsOneWidget);
        await t.tap(find.byTooltip('全屏回复').hitTestable());
        await settle(t);
        expect(find.byType(ComposeScreen), findsOneWidget);
        expect(receipt, findsNothing);
      } finally {
        semantics.dispose();
        await finish(t, s, a);
      }
    },
  );
  testWidgets(
    'receipt action remains real after the public row unmounts; undo never restores public approval',
    (t) async {
      final s = ForumStore(channel: const _Disk());
      await s.load();
      final p = s.postById('s2')!;
      await t.pumpWidget(
        MaterialApp(
          navigatorObservers: [LocalReceiptNavigatorObserver()],
          home: Scaffold(
            body: ListenableBuilder(
              listenable: s,
              builder: (context, _) => s.inSchool(p)
                  ? Builder(
                      builder: (rowContext) => TextButton(
                        onPressed: () =>
                            presentLocalReviewFeedback(rowContext, s, p.id),
                        child: const Text('标记公开帖子'),
                      ),
                    )
                  : const Text('已从公开列表移除'),
            ),
          ),
        ),
      );
      await settle(t);
      await t.tap(find.text('标记公开帖子'));
      await settle(t);
      expect(find.text('已从公开列表移除'), findsOneWidget);
      expect(find.text('已在本机标记待复核'), findsOneWidget);
      expect(find.text('撤销').hitTestable(), findsOneWidget);
      await t.tap(find.text('撤销').hitTestable());
      await settle(t);
      expect(p.publication.holdReason, isNull);
      expect(s.inSchool(p), isFalse);
      expect(find.text('已撤销本机标记；公开仍需审核'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      s.dispose();
    },
  );
  testWidgets(
    'ordinary top receipt is pointer-transparent even directly over a real button, and removed by next push',
    (t) async {
      var hits = 0;
      await t.pumpWidget(
        MaterialApp(
          navigatorObservers: [LocalReceiptNavigatorObserver()],
          home: Builder(
            builder: (context) => Scaffold(
              body: Stack(
                children: [
                  Positioned(
                    top: 64,
                    left: 0,
                    right: 0,
                    height: 48,
                    child: TextButton(
                      key: const Key('under-receipt'),
                      onPressed: () => hits++,
                      child: const Text('真实按钮'),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: TextButton(
                      onPressed: () => LocalReceipt.capture(
                        context,
                      )?.show('真实本机回执', duration: const Duration(seconds: 5)),
                      child: const Text('触发'),
                    ),
                  ),
                  Align(
                    alignment: Alignment.center,
                    child: TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const Scaffold(body: Text('新页面')),
                        ),
                      ),
                      child: const Text('下一页'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await settle(t);
      await t.tap(find.text('触发'));
      await settle(t);
      expect(receipt, findsOneWidget);
      final underlying = find.byKey(const Key('under-receipt')).hitTestable();
      expect(underlying, findsOneWidget);
      await t.tap(underlying);
      expect(hits, 1);
      expect(receipt, findsOneWidget);
      await t.tap(find.text('下一页'));
      await settle(t);
      expect(find.text('新页面'), findsOneWidget);
      expect(receipt, findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
    },
  );
  testWidgets(
    'same-root tab generation suppresses old async feedback; own dismiss and multi-pop root handoff are exact',
    (t) async {
      LocalReceipt? stale, newer;
      late BuildContext home;
      await t.pumpWidget(
        MaterialApp(
          navigatorObservers: [LocalReceiptNavigatorObserver()],
          home: Builder(
            builder: (context) {
              home = context;
              return Scaffold(
                body: Center(
                  child: TextButton(
                    child: const Text('打开设置'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (settings) => Scaffold(
                          body: Center(
                            child: TextButton(
                              child: const Text('进入本机数据'),
                              onPressed: () => Navigator.of(settings).push(
                                MaterialPageRoute(
                                  builder: (details) => Scaffold(
                                    body: Center(
                                      child: TextButton(
                                        onPressed: () =>
                                            LocalReceipt.popToRootWithReceipt(
                                              details,
                                              '本机数据已清除',
                                            ),
                                        child: const Text('完成清除'),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await settle(t);
      stale = LocalReceipt.capture(home);
      newer = LocalReceipt.capture(home);
      stale!.show('先前结果', duration: const Duration(seconds: 5));
      await settle(t);
      newer!.show('新的独立结果', duration: const Duration(seconds: 5));
      await settle(t);
      stale.dismiss();
      await t.pump();
      expect(find.text('新的独立结果'), findsOneWidget);
      // Same root route, exactly as the IndexedStack shell does at tab switch.
      LocalReceipt.clear(home);
      await t.pump();
      newer.show('不应在新标签重现');
      await t.pump();
      expect(receipt, findsNothing);
      await t.tap(find.text('打开设置'));
      await settle(t);
      await t.tap(find.text('进入本机数据'));
      await settle(t);
      await t.tap(find.text('完成清除'));
      await settle(t);
      expect(find.text('打开设置'), findsOneWidget);
      expect(find.text('本机数据已清除'), findsOneWidget);
      expect(find.text('进入本机数据'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
    },
  );
}

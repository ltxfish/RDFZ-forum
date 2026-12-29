// Same fixture runs unchanged against v9 and the density increment. Measures
// actual RenderBox geometry and hits; screenshots are direct Flutter rasters.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/media_hero.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import '../quality/advanced_test_support.dart';
import 'local_receipt_integration_test.dart' as evidence;

class _Disk extends MethodChannel {
  const _Disk() : super('discussion.density.fixture.local');
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async =>
      method == 'read' ? '{}' as T? : null;
}

const threadBody = '周五班级读书会，大家可以在这里交换旧书和诗集。';
const replyTexts = [
  '我带一本诗集。',
  '我先去图书馆占桌。',
  '带上读书笔记一起交流。',
  '我也想参加，放学后见！',
  '再带一本小说给大家。',
];

bool get strict => Platform.environment['DENSITY_STRICT'] == '1';

Future<(ForumStore, AppearanceController, GlobalKey)> mount(
  WidgetTester t, {
  bool dark = false,
  bool narrow = false,
}) async {
  advancedViewport(t, narrow: narrow);
  await advancedCjk(t);
  final store = ForumStore(channel: const _Disk());
  await store.load();
  final now = DateTime.now().millisecondsSinceEpoch;
  final thread = Post(
    id: 'density-thread',
    authorId: 'read',
    board: '本班级',
    body: threadBody,
    replyCount: replyTexts.length,
    at: now - 1000,
    likes: 9,
  );
  store.posts.add(thread);
  store.posts.add(
    Post(
      id: 'density-media',
      authorId: 'focus',
      board: '本班级',
      body: '',
      image: 'assets/campus.jpg',
      at: now - 2000,
    ),
  );
  for (var i = 0; i < replyTexts.length; i++) {
    store.replies.add(
      Reply(
        id: 'density-r$i',
        postId: thread.id,
        authorId: i.isEven ? 'court' : 'read',
        body: replyTexts[i],
        at: now - 900 + i,
      ),
    );
  }
  final theme = AppearanceController.memory(
    initialDark: dark,
    welcomePending: false,
  );
  final key = GlobalKey();
  await t.pumpWidget(
    RepaintBoundary(
      key: key,
      child: ForumApp(store: store, appearance: theme),
    ),
  );
  await evidence.settle(t);
  return (store, theme, key);
}

void measureTouch(WidgetTester t, Finder finder, String label) {
  final rect = t.getRect(finder);
  // ignore: avoid_print
  print(
    'TOUCH $label ${rect.width.toStringAsFixed(1)}x${rect.height.toStringAsFixed(1)}',
  );
  if (strict) {
    expect(rect.height, greaterThanOrEqualTo(47.9), reason: label);
    expect(rect.width, greaterThanOrEqualTo(47.9), reason: label);
    expect(finder.hitTestable(), findsOneWidget, reason: label);
  }
}

Future<void> openCompose(WidgetTester t) async {
  await t.tap(find.text('全校').hitTestable().first);
  await evidence.settle(t);
  await t.tap(evidence.fab.first);
  await evidence.settle(t);
  expect(find.byType(ComposeScreen), findsOneWidget);
  expect(find.text('审核未连接 · 仅本机保存'), findsOneWidget);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final dark in [false, true]) {
    testWidgets('density actual app ${dark ? "dark" : "light"}', (t) async {
      final (store, theme, key) = await mount(t, dark: dark);
      final semantics = t.ensureSemantics();
      final mode = dark ? 'dark' : 'light';
      Future<void> shot(String name) => evidence.shot(t, key, '$mode-$name');

      try {
        await openCompose(t);
        final scope = qaSemanticButton('选择发布范围');
        final rules = find.widgetWithText(TextButton, '发布规则').hitTestable();
        final field = find.byType(MotionTextField).last;
        measureTouch(t, scope, '$mode scope');
        measureTouch(t, rules, '$mode rules');
        // ignore: avoid_print
        print(
          'DENSITY $mode composer inputOffset=${(t.getTopLeft(field).dy - t.getTopLeft(scope).dy).toStringAsFixed(1)} rulesRowOffset=${(t.getTopLeft(rules).dy - t.getTopLeft(scope).dy).toStringAsFixed(1)}',
        );
        if (strict) {
          expect(
            (t.getCenter(rules).dy - t.getCenter(scope).dy).abs(),
            lessThan(5),
          );
        }
        const body = '新的读书会申请，希望先在本班讨论。';
        await t.enterText(find.byType(TextField).last, body);
        await evidence.settle(t);
        await shot('compose');
        await t.tap(scope);
        await evidence.settle(t);
        final tiles = find.byType(ListTile).hitTestable();
        expect(tiles, findsNWidgets(4));
        for (var i = 0; i < 4; i++) {
          measureTouch(t, tiles.at(i), '$mode scope option $i');
        }
        // ignore: avoid_print
        print(
          'DENSITY $mode scope optionsSpan=${(t.getBottomRight(tiles.last).dy - t.getTopLeft(tiles.first).dy).toStringAsFixed(1)}',
        );
        await shot('scope');
        await t.tap(find.text('申请全校').hitTestable().last);
        await evidence.settle(t);
        await t.tap(find.text('保存申请').hitTestable().first);
        await evidence.settle(t);
        final applied = store.posts.singleWhere((p) => p.body == body);
        expect(store.feedFor('本班级'), contains(applied));
        expect(store.feedFor('全校'), isNot(contains(applied)));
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
        await shot('receipt');
        // New local application inserts at the top; actually scroll the
        // class feed to the target row before tapping. No forced route jump.
        expect(
          store.feedFor('本班级').any((p) => p.id == 'density-thread'),
          isTrue,
          reason: 'fixture must be authorized in the actual class feed',
        );
        final target = find.byKey(const ValueKey('post-density-thread'));
        final vertical = find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .hitTestable()
            .first;
        for (
          var i = 0;
          i < 12 && target.hitTestable().evaluate().isEmpty;
          i++
        ) {
          await t.drag(vertical, const Offset(0, -320));
          await evidence.settle(t);
        }
        expect(target.hitTestable(), findsOneWidget);
        final thread = find
            .descendant(of: target, matching: find.text(threadBody))
            .hitTestable()
            .first;
        expect(thread, findsOneWidget);
        final sourcePost = store.postById('density-thread')!;
        expect(store.canDiscuss(sourcePost), isTrue);
        expect(store.visibleReplyCount(sourcePost), 5);
        final beforeScroll = t.state<ScrollableState>(vertical).position;
        final beforeOffset = beforeScroll.pixels;
        final beforeThread = t.getRect(thread);
        final rawReply = find.descendant(
          of: target,
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == '回复，5',
          ),
        );
        expect(rawReply, findsOneWidget);
        final beforeReply = t.getRect(rawReply);
        final beforeReplyHit = rawReply.hitTestable().evaluate().length;
        // ignore: avoid_print
        print(
          'DENSITY-REPLY anchor-before $mode offset=$beforeOffset body=$beforeThread reply=$beforeReply replyHit=$beforeReplyHit',
        );
        await t.tap(thread);
        await evidence.settle(t);
        expect(find.byType(PostDetailScreen), findsOneWidget);
        expect(evidence.receipt, findsNothing);
        final firstTwo =
            replyTexts
                .map((s) => find.text(s).hitTestable())
                .where((f) => f.evaluate().length == 1)
                .toList()
              ..sort(
                (a, b) => t.getTopLeft(a).dy.compareTo(t.getTopLeft(b).dy),
              );
        expect(firstTwo.length, greaterThanOrEqualTo(2));
        final pitch =
            (t.getTopLeft(firstTwo[1]).dy - t.getTopLeft(firstTwo[0]).dy).abs();
        final titleDistance =
            t.getTopLeft(find.text('班内讨论')).dy -
            t.getTopLeft(find.text(threadBody)).dy;
        // ignore: avoid_print
        print(
          'DENSITY $mode replyPitch=${pitch.toStringAsFixed(1)} titleDistance=${titleDistance.toStringAsFixed(1)}',
        );
        measureTouch(t, find.byTooltip('全屏回复').hitTestable(), '$mode expand');
        measureTouch(
          t,
          find.byTooltip('更多').hitTestable(),
          '$mode detail more',
        );
        await shot('detail');
        final f = find.byKey(const ValueKey('discussion-input'));
        final fieldRect = t.getRect(f);
        await t.tap(find.byType(TextField).last);
        await evidence.settle(t);
        expectSameRect(fieldRect, t.getRect(f), tolerance: .5);
        const draft = '我带一本月刊。';
        await t.enterText(find.byType(TextField).last, draft);
        await evidence.settle(t);
        measureTouch(t, find.byTooltip('保存回复').hitTestable(), '$mode send');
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
        await t.tap(find.byTooltip('取消').hitTestable().first);
        await evidence.settle(t);
        await t.tap(find.text('放弃这条回复').hitTestable());
        await evidence.settle(t);
        expect(find.byType(PostDetailScreen), findsOneWidget);
        // Back to actual class feed, then open the source row's response sheet.
        await t.tap(find.byType(BackButton).hitTestable().first);
        await evidence.settle(t);
        final tile = find.byKey(const ValueKey('post-density-thread'));
        final replyWidget = find.descendant(
          of: tile,
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == '回复，5',
          ),
        );
        final afterScroll = t.state<ScrollableState>(vertical).position;
        final returningBody = find.descendant(
          of: tile,
          matching: find.text(threadBody),
        );
        // ignore: avoid_print
        print(
          'DENSITY-REPLY anchor-return $mode samePosition=${identical(beforeScroll, afterScroll)} offset=${afterScroll.pixels} tile=${tile.evaluate().length} body=${returningBody.evaluate().length} raw=${replyWidget.evaluate().length} permitted=${store.canDiscuss(sourcePost)} count=${store.visibleReplyCount(sourcePost)}',
        );
        expect(store.canDiscuss(sourcePost), isTrue);
        expect(store.visibleReplyCount(sourcePost), 5);
        expect(afterScroll, same(beforeScroll));
        expect(afterScroll.pixels, closeTo(beforeOffset, .5));
        expect(returningBody, findsOneWidget);
        expectSameRect(beforeThread, t.getRect(returningBody), tolerance: .5);
        expect(replyWidget, findsOneWidget);
        expectSameRect(beforeReply, t.getRect(replyWidget), tolerance: .5);
        // ignore: avoid_print
        print(
          'DENSITY-REPLY rect-return $mode body=${t.getRect(returningBody)} reply=${t.getRect(replyWidget)} hit=${replyWidget.hitTestable().evaluate().length}',
        );
        expect(replyWidget.hitTestable().evaluate().length, beforeReplyHit);
        if (beforeReplyHit == 0) {
          // Same restored position, but that control was already outside
          // the visible viewport when we opened the source paragraph.
          // Perform a genuine reader scroll rather than changing routes
          // or forcing the ScrollPosition to a new value.
          await t.drag(vertical, const Offset(0, -180));
          await evidence.settle(t);
          expect(afterScroll.pixels, greaterThan(beforeOffset));
          expect(t.getRect(replyWidget).top, lessThan(beforeReply.top));
          // ignore: avoid_print
          print(
            'DENSITY-REPLY user-scroll $mode offset=${afterScroll.pixels} rect=${t.getRect(replyWidget)} hit=${replyWidget.hitTestable().evaluate().length}',
          );
        }
        final replyAction = find
            .descendant(of: tile, matching: find.bySemanticsLabel('回复，5'))
            .hitTestable();
        expect(replyAction, findsOneWidget);
        measureTouch(t, replyAction, '$mode actual source reply control');
        await t.tap(replyAction);
        await evidence.settle(t);
        final sheet = find.byKey(const ValueKey('discussion-surface'));
        expect(sheet, findsOneWidget);
        await shot('sheet-middle');
        final source = find.byKey(const ValueKey('discussion-source'));
        if (source.hitTestable().evaluate().isEmpty) {
          // Max detent exposes the source while preserving native list scroll.
          await t.drag(
            find.byKey(const ValueKey('discussion-grab')),
            const Offset(0, -360),
          );
          await evidence.settle(t);
        }
        if (source.evaluate().isNotEmpty &&
            source.hitTestable().evaluate().isEmpty) {
          await t.ensureVisible(source);
          await evidence.settle(t);
        }
        measureTouch(t, source.hitTestable(), '$mode sheet source');
        await shot('sheet');
        await t.tap(find.byTooltip('关闭讨论').hitTestable());
        await evidence.settle(t);
        // Programmatic invocation of the same production detail route is
        // used for the media-only post; no synthetic card/decoder/layout.
        unawaited(
          PostDetailScreen.open(t.element(tile.first), 'density-media'),
        );
        await evidence.settle(t);
        final photo = find.byType(MediaPhotoAnchor).first;
        expect(photo, findsOneWidget);
        final rect = t.getRect(photo);
        final more = t.getRect(find.byTooltip('更多').hitTestable());
        // ignore: avoid_print
        print(
          'DENSITY $mode mediaTopFromMore=${(rect.top - more.bottom).toStringAsFixed(1)} photo=${rect.width.toStringAsFixed(1)}x${rect.height.toStringAsFixed(1)}',
        );
        await shot('media-only');
      } finally {
        semantics.dispose();
        await evidence.finish(t, store, theme);
      }
    });
  }

  testWidgets(
    'density narrow 320dp 200% school composer and native scope actions',
    (t) async {
      final (store, theme, key) = await mount(t, narrow: true);
      final semantics = t.ensureSemantics();
      try {
        await openCompose(t);
        final scope = qaSemanticButton('选择发布范围');
        measureTouch(t, scope, 'narrow scope');
        await t.ensureVisible(find.byType(TextField).last);
        await t.enterText(find.byType(TextField).last, '请先在班内讨论。');
        await evidence.settle(t);
        await evidence.shot(t, key, 'narrow-compose');
        await t.ensureVisible(scope);
        await t.tap(scope);
        await evidence.settle(t);
        final option = find.text('申请全校').hitTestable().last;
        expect(option, findsOneWidget);
        await evidence.shot(t, key, 'narrow-scope');
        await t.tap(option);
        await evidence.settle(t);
        final rules = find.widgetWithText(TextButton, '发布规则');
        await t.ensureVisible(rules);
        await t.tap(rules.hitTestable());
        await evidence.settle(t);
        expect(find.text('发布规则'), findsWidgets);
        await evidence.shot(t, key, 'narrow-rules');
        expect(t.takeException(), isNull);
      } finally {
        semantics.dispose();
        await evidence.finish(t, store, theme);
      }
    },
  );
}

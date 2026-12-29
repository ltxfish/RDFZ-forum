// This opt-in Flutter widget test lives in tool/quality, not test/.
// ignore_for_file: invalid_use_of_visible_for_testing_member
// Actual app route receives the same Flutter backGesture channel messages as
// Android; injected events do NOT verify a physical OS affordance or FPS.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';
import 'advanced_test_support.dart';

Future<Object?> nativeBackMessage(
  String method, [
  Map<String, Object?>? args,
]) async {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final channel = SystemChannels.backGesture;
  ByteData? response;
  await messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall(method, args)),
    (b) => response = b,
  );
  return response == null ? null : channel.codec.decodeEnvelope(response!);
}

Map<String, Object?> _event(
  double progress, {
  required bool right,
  bool button = false,
}) => {
  'touchOffset': button
      ? null
      : <double>[right ? 395 - 380 * progress : 1 + 380 * progress, 360],
  'progress': progress,
  'swipeEdge': right ? 1 : 0,
};
Finder _visibleFeedScroll() => find
    .byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    )
    .hitTestable()
    .first;

class _StableRow extends StatelessWidget {
  const _StableRow(this.index, this.count);
  final int index;
  final VoidCallback count;
  @override
  Widget build(BuildContext context) {
    count();
    return SizedBox(height: 76, child: Text('合成行 $index'));
  }
}

void main() {
  testWidgets(
    'actual Android route: right predictive cancel, left commit, button fallback',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      // Real Android edges are reserved in this app test. The platform-channel
      // route events are synthetic; don't infer a native black notch/arrow.
      t.view.systemGestureInsets = const FakeViewPadding(left: 44, right: 44);
      const c = MethodChannel('campus.local');
      final m =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(
        c,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => m.setMockMethodCallHandler(c, null));
      final store = ForumStore();
      await t.runAsync(store.load);
      final a = AppearanceController.memory();
      final boundary = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ForumApp(store: store, appearance: a),
        ),
      );
      await qaSettle(t);
      expect(find.byType(HomeShell), findsOneWidget);
      final nav = Navigator.of(t.element(find.byType(HomeShell)));
      expect(
        Theme.of(t.element(find.byType(HomeShell))).platform,
        TargetPlatform.android,
      );
      expect(nav.canPop(), isFalse);
      // Check real feed wiring uses the original mark rather than X spinner.
      final refresh = t.widget<XPullToRefresh>(
        find.byType(XPullToRefresh).hitTestable().first,
      );
      expect(
        refresh.useMark,
        isTrue,
        reason: 'actual feed uses original campus-refresh mark',
      );
      final tile = find.byType(PostTile).hitTestable().first;
      final id = t.widget<PostTile>(tile).data.id;
      expect(store.postById(id), isNotNull);
      final scroll = t.state<ScrollableState>(_visibleFeedScroll()).position;
      final before = scroll.pixels;
      Future<void> open() async {
        unawaited(nav.pushNamed(AppRoutes.post, arguments: PostArgs(id)));
        await qaSettle(t);
        expect(find.byType(PostDetailScreen), findsOneWidget);
      }

      await open();
      final detail = find.byType(PostDetailScreen);
      final endpoint = t.getRect(detail);
      expect(
        await nativeBackMessage('startBackGesture', _event(0, right: true)),
        isTrue,
        reason: 'current real detail claims native predictive event',
      );
      await nativeBackMessage(
        'updateBackGestureProgress',
        _event(.38, right: true),
      );
      await t.pump(const Duration(milliseconds: 16));
      expect(nav.userGestureInProgress, isTrue);
      final mid = t.getRect(detail);
      // The supplied TG reference changes only this true Android edge
      // prediction: shrink the live foreground card and expose the real
      // parent, rather than translating the full-width single page.
      final amount =
          ForumNativeCardMotion.preview(.38) /
          ForumNativeCardMotion.previewTravel;
      expect(mid.width / endpoint.width, closeTo(1 - .10 * amount, .003));
      expect(
        (mid.left - endpoint.left) / endpoint.width,
        closeTo(.022 * amount, .003),
      );
      expect(
        (mid.top - endpoint.top) / endpoint.height,
        closeTo(.064 * amount, .003),
      );
      await advancedShot(t, boundary, name: 'native-back-right-held');
      await nativeBackMessage(
        'updateBackGestureProgress',
        _event(.17, right: true),
      );
      await t.pump(const Duration(milliseconds: 16));
      expect(
        t.getRect(detail).left,
        lessThan(mid.left),
        reason: 'real route follows reverse progress',
      );
      expect(t.getRect(detail).width, greaterThan(mid.width));
      await nativeBackMessage('cancelBackGesture');
      await qaSettle(t);
      expect(detail, findsOneWidget);
      expect(nav.userGestureInProgress, isFalse);
      expectSameRect(
        endpoint,
        t.getRect(detail),
        reason: 'cancel restores exact endpoint',
      );
      expect(
        await nativeBackMessage('startBackGesture', _event(0, right: false)),
        isTrue,
      );
      await nativeBackMessage(
        'updateBackGestureProgress',
        _event(.66, right: false),
      );
      await t.pump();
      expect(nav.userGestureInProgress, isTrue);
      await nativeBackMessage('commitBackGesture');
      await qaSettle(t);
      expect(detail, findsNothing);
      expect(nav.canPop(), isFalse);
      expect(nav.userGestureInProgress, isFalse);
      expect(scroll.pixels, closeTo(before, 1));
      // Old OS/hardware-button event has no swipe progress, therefore the
      // normal Navigator fallback must still work. No generated gesture arrows.
      await open();
      expect(
        await nativeBackMessage(
          'startBackGesture',
          _event(0, right: false, button: true),
        ),
        isFalse,
      );
      await nativeBackMessage('commitBackGesture');
      await qaSettle(t);
      expect(detail, findsNothing);
      expect(nav.canPop(), isFalse);
      // An unsaved draft cannot be lost if an OS edge attempts to leave it.
      unawaited(nav.pushNamed(AppRoutes.compose));
      await qaSettle(t);
      expect(find.byType(ComposeScreen), findsOneWidget);
      await t.enterText(find.byType(TextField).last, '测试草稿，取消返回后保留。');
      await t.pump();
      final guarded = await nativeBackMessage(
        'startBackGesture',
        _event(0, right: true),
      );
      if (guarded == true) {
        await nativeBackMessage(
          'updateBackGestureProgress',
          _event(.24, right: true),
        );
        await t.pump();
      }
      await nativeBackMessage('cancelBackGesture');
      await qaSettle(t);
      expect(find.text('测试草稿，取消返回后保留。'), findsOneWidget);
      expect(find.byType(ComposeScreen), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      a.dispose();
      store.dispose();
    },
  );

  for (final reduced in [false, true]) {
    testWidgets(
      'real campus refresh widget: threshold, reverse, pending and dispose (${reduced ? 'reduced' : 'normal'})',
      (t) async {
        advancedViewport(t, reduced: reduced);
        final semantics = t.ensureSemantics();
        final boundary = GlobalKey();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final gate = Completer<void>();
        int calls = 0, rowBuilds = 0, repeatedRows = 0;
        final seen = Expando<bool>();
        final prior = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (element, _) {
          if (element.widget is _StableRow) {
            if (seen[element] == true) repeatedRows++;
            seen[element] = true;
          }
        };
        addTearDown(() => debugOnRebuildDirtyWidget = prior);
        final list = ListView.builder(
          controller: controller,
          physics: const AlwaysScrollableScrollPhysics(
            parent: ClampingScrollPhysics(),
          ),
          itemCount: 60,
          itemBuilder: (_, i) => _StableRow(i, () => rowBuilds++),
        );
        final refresh = XPullToRefresh(
          topInset: 0,
          useMark: true,
          onRefresh: () {
            calls++;
            return gate.future;
          },
          child: list,
        );
        await t.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(home: Scaffold(body: refresh)),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 40));
        expect(controller.offset, 0);

        final state = t.state<XPullToRefreshState>(find.byType(XPullToRefresh));
        final start = const Offset(180, 100);
        final small = await t.startGesture(start);
        for (int i = 0; i < 4; i++) {
          await small.moveBy(const Offset(0, 14));
          await t.pump(const Duration(milliseconds: 16));
        }
        await small.up();
        await qaSettle(t);
        expect(
          calls,
          0,
          reason: 'subthreshold drag must not execute a real refresh',
        );
        final reverse = await t.startGesture(start);
        for (int i = 0; i < 10; i++) {
          await reverse.moveBy(const Offset(0, 30));
          await t.pump(const Duration(milliseconds: 16));
        }
        for (int i = 0; i < 10; i++) {
          await reverse.moveBy(const Offset(0, -30));
          await t.pump(const Duration(milliseconds: 16));
        }
        await reverse.up();
        await qaSettle(t);
        expect(
          calls,
          0,
          reason: 'return finger to pre-threshold before release cancels',
        );
        controller.jumpTo(0);
        await t.pump();
        // Reversing beyond zero scrolls new list items into the cache. Those
        // are first mounts, not costly *rebuilds* of existing row Elements.
        expect(repeatedRows, 0);
        final baseBuilds = rowBuilds;
        final big = await t.startGesture(start);
        for (int i = 0; i < 10; i++) {
          await big.moveBy(const Offset(0, 35));
          await t.pump(const Duration(milliseconds: 16));
        }
        expect(state.armed, isTrue);
        expect(find.byKey(const ValueKey('rdfz-pull-mark')), findsOneWidget);
        await advancedShot(
          t,
          boundary,
          name: 'refresh-pulled-${reduced ? 'reduced' : 'normal'}',
        );
        await big.up();
        await t.pump();
        expect(calls, 1);
        expect(state.refreshing, isTrue);
        expect(find.bySemanticsLabel('正在刷新'), findsOneWidget);
        expect(
          rowBuilds,
          baseBuilds,
          reason: 'local indicator must not rebuild existing feed rows',
        );
        final repeated = await t.startGesture(start);
        for (int i = 0; i < 8; i++) {
          await repeated.moveBy(const Offset(0, 32));
          await t.pump(const Duration(milliseconds: 16));
        }
        await repeated.up();
        await t.pump();
        expect(calls, 1, reason: 'one real refresh while pending');
        gate.complete();
        await qaSettle(t);
        expect(find.bySemanticsLabel('正在刷新'), findsNothing);
        expect(controller.offset, 0);
        expect(rowBuilds, baseBuilds);
        expect(repeatedRows, 0);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        expect(t.takeException(), isNull);
        semantics.dispose();
      },
    );
  }
}

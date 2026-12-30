import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'advanced_test_support.dart';
import 'offline0312_native_predictive_card_actual_test.dart' show nativeBack;

void main() {
  const dt = Duration(microseconds: 8333);
  testWidgets('Plus27 thread interruption, regrasp and reply focus', (t) async {
    advancedViewport(t);
    t.view.display.refreshRate = 120;
    addTearDown(t.view.display.resetRefreshRate);
    t.view.systemGestureInsets = const FakeViewPadding(left: 44, right: 44);
    await advancedCjk(t);
    const channel = MethodChannel('qa.plus27.interruption');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? '{}' : null,
    );
    addTearDown(() => m.setMockMethodCallHandler(channel, null));
    final s = ForumStore(channel: channel);
    await s.load();
    final prefs = AppearanceController.memory();
    final post = s.posts.firstWhere((p) => p.id == 's2');
    await t.pumpWidget(ForumApp(store: s, appearance: prefs));
    await qaSettle(t);
    final tile = find.byWidgetPredicate(
      (w) => w is PostTile && w.data.id == post.id,
    );
    final body = find.descendant(
      of: tile,
      matching: find.text(post.body, findRichText: true),
    );
    final detail = find.byType(PostDetailScreen);
    final anchor = t.getRect(body.hitTestable());
    for (final ms in [25, 75, 125, 175]) {
      await t.tap(body.hitTestable());
      await t.pump();
      await t.pump(Duration(milliseconds: ms));
      var current = t.getRect(detail);
      expect(current.width, greaterThan(396));
      await m.handlePlatformMessage(
        SystemChannels.navigation.name,
        SystemChannels.navigation.codec.encodeMethodCall(
          const MethodCall('popRoute'),
        ),
        null,
      );
      await t.pump();
      expectSameRect(t.getRect(detail), current, tolerance: .05);
      for (int n = 0; n < 32 && detail.evaluate().isNotEmpty; n++) {
        await t.pump(dt);
        if (detail.evaluate().isEmpty) break;
        final next = t.getRect(detail);
        expect(next.width, greaterThanOrEqualTo(current.width - .01));
        expect((next.center - current.center).distance, lessThan(.01));
        current = next;
      }
      await qaSettle(t);
      expect(detail, findsNothing);
      expectSameRect(t.getRect(body.hitTestable()), anchor, tolerance: .05);
      debugPrint('Back at ${ms}ms retained the reading position');
    }
    await t.tap(body.hitTestable());
    await qaSettle(t);
    final original = t.getRect(detail);
    for (final edge in [0, 1]) {
      Future<void> pull(double progress) async {
        await nativeBack(
          t,
          'updateBackGestureProgress',
          progress: progress,
          edge: edge,
        );
        await t.pump(dt);
      }

      expect(
        await nativeBack(t, 'startBackGesture', progress: 0, edge: edge),
        true,
      );
      await pull(.3);
      await pull(.6);
      expect(
        find.byWidgetPredicate(
          (w) => w is ForumPageTurn && w.nativeCard?.foreground == true,
        ),
        findsOneWidget,
      );
      await nativeBack(t, 'cancelBackGesture');
      await t.pump();
      await t.pump(const Duration(milliseconds: 33));
      final cancel = t.getRect(detail);
      expect(cancel.width, lessThan(original.width));
      expect(
        await nativeBack(t, 'startBackGesture', progress: 0, edge: edge),
        true,
      );
      await t.pump(dt);
      expectSameRect(t.getRect(detail), cancel, tolerance: .05);
      await pull(.5);
      expect(t.getRect(detail).width, lessThan(cancel.width));
      await nativeBack(t, 'cancelBackGesture');
      await qaSettle(t);
      expectSameRect(t.getRect(detail), original, tolerance: .05);
      debugPrint('Regrasp edge=${edge} restored thread');
    }
    final field = find.descendant(
      of: find.byKey(const ValueKey('discussion-input')),
      matching: find.byType(EditableText),
    );
    expect(field, findsOneWidget);
    await t.tap(field);
    await t.pump();
    t.view.viewInsets = const FakeViewPadding(bottom: 600);
    await t.pump(const Duration(milliseconds: 240));
    final editor = t.widget<EditableText>(field);
    expect(editor.focusNode.hasFocus, isTrue);
    expect(t.getRect(field).bottom, lessThanOrEqualTo(580));
    t.view.resetViewInsets();
    editor.focusNode.unfocus();
    await qaSettle(t);
    await m.handlePlatformMessage(
      SystemChannels.navigation.name,
      SystemChannels.navigation.codec.encodeMethodCall(
        const MethodCall('popRoute'),
      ),
      null,
    );
    await qaSettle(t);
    expectSameRect(t.getRect(body.hitTestable()), anchor, tolerance: .05);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    prefs.dispose();
    s.dispose();
  });
}

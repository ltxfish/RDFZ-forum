// Real detail/reply reactions, not a standalone synthetic button. The
// shared ReactionGlyph paints only the store's actual current state.
// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
import 'dart:ui' show SemanticsFlag, SemanticsAction;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/widgets/motion/reaction_motion.dart';
import '../quality/advanced_test_support.dart';
import '../quality/discussion_motion_v4_test.dart' as real;

Finder action(String key) => find.byKey(ValueKey(key));
ReactionShapePainter painter(
  WidgetTester t,
  Finder action, {
  bool bookmark = false,
}) {
  final icon = find.descendant(
    of: action,
    matching: find.byKey(
      ValueKey(bookmark ? 'bookmark-reaction' : 'heart-reaction'),
    ),
  );
  expect(icon, findsOneWidget);
  return t.widget<CustomPaint>(icon).painter! as ReactionShapePainter;
}

void target(WidgetTester t, Finder f, bool active, String label) {
  expect(f.hitTestable(), findsOneWidget);
  final size = t.getSize(f);
  expect(size.width, greaterThanOrEqualTo(47.9));
  expect(size.height, greaterThanOrEqualTo(47.9));
  final data = t.getSemantics(f).getSemanticsData();
  expect(data.hasFlag(SemanticsFlag.hasToggledState), isTrue);
  expect(data.hasFlag(SemanticsFlag.isToggled), active);
  expect(data.hasAction(SemanticsAction.tap), isTrue);
  expect(data.label, contains(label));
}

Future<void> openDetail(WidgetTester t, String body) async {
  await t.tap(find.text(body).hitTestable().first);
  await qaSettle(t);
  expect(find.byType(PostDetailScreen), findsOneWidget);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'TG detail and reply reaction actual rapid reversal and permission',
    (t) async {
      final (s, key) = await real.mount(t, real.FakeDisk());
      final semantics = t.ensureSemantics();
      final p = s.postById(real.id)!;
      final r = s.replies.singleWhere((r) => r.id == 'motion-r0');
      try {
        await openDetail(t, p.body);
        final like = action('detail-like');
        final bookmark = action('detail-bookmark');
        final reply = action('reply-like-motion-r0');
        final count = p.likes, replies = r.likes;
        target(t, like, false, '喜欢');
        target(t, bookmark, false, '收藏');
        target(t, reply, false, '喜欢');

        Future<void> toggleTwice(
          Finder f,
          bool bookmark,
          bool Function() state,
          String off,
          String on,
        ) async {
          final initialHeight = t.getSize(f).height;
          await t.tap(f.hitTestable());
          await t.pump();
          await t.pump(const Duration(milliseconds: 45));
          expect(state(), isTrue);
          final middle = painter(t, f, bookmark: bookmark).progress;
          expect(middle, greaterThan(0));
          expect(middle, lessThan(1));
          target(t, f, true, on);
          await t.tap(f.hitTestable());
          await t.pump();
          final turn = painter(t, f, bookmark: bookmark).progress;
          expect(state(), isFalse);
          expect(
            turn,
            closeTo(middle, .2),
            reason: 'same in-flight spring retargeted',
          );
          target(t, f, false, off);
          await qaSettle(t);
          expect(painter(t, f, bookmark: bookmark).progress, 0);
          expect(t.getSize(f).height, closeTo(initialHeight, .5));
          // ignore: avoid_print
          print(
            'TG_REACTION $off middle=${middle.toStringAsFixed(3)} reversal=${turn.toStringAsFixed(3)} end=0 touch=${t.getSize(f)}',
          );
        }

        await toggleTwice(like, false, () => p.liked, '喜欢', '取消喜欢');
        expect(p.likes, count);
        await toggleTwice(bookmark, true, () => p.bookmarked, '收藏', '取消收藏');
        expect(find.text('已移出收藏'), findsOneWidget);
        await toggleTwice(reply, false, () => r.liked, '喜欢', '取消喜欢');
        expect(r.likes, replies);
        // Active animation is discarded along with the actual revoked content.
        await t.tap(reply.hitTestable());
        await t.pump();
        await t.pump(const Duration(milliseconds: 45));
        expect(r.liked, isTrue);
        expect(r.likes, replies + 1);
        await real.shot(t, key, 'detail-reaction-active');
        s.posts.removeWhere((p) => p.id == real.id);
        s.notifyListeners();
        await t.pump();
        expect(reply, findsNothing);
        expect(like, findsNothing);
        expect(find.text(r.body), findsNothing);
        await qaSettle(t);
        expect(t.binding.hasScheduledFrame, isFalse);
      } finally {
        semantics.dispose();
        await real.finish(t, s);
      }
    },
  );

  testWidgets('TG detail reduced motion actual immediate endpoint', (t) async {
    final (s, key) = await real.mount(
      t,
      real.FakeDisk(),
      reduced: true,
      narrow: true,
    );
    final semantics = t.ensureSemantics();
    try {
      final p = s.postById(real.id)!;
      await openDetail(t, p.body);
      final like = action('detail-like');
      target(t, like, false, '喜欢');
      await t.tap(like.hitTestable());
      await t.pump();
      expect(p.liked, isTrue);
      target(t, like, true, '取消喜欢');
      expect(painter(t, like).progress, 1);
      expect(painter(t, like).scale, 1);
      await t.tap(like.hitTestable());
      await t.pump();
      expect(p.liked, isFalse);
      target(t, like, false, '喜欢');
      expect(painter(t, like).progress, 0);
      expect(painter(t, like).scale, 1);
      await real.shot(t, key, 'detail-reaction-reduced-320');
      await qaSettle(t);
      expect(t.takeException(), isNull);
    } finally {
      semantics.dispose();
      await real.finish(t, s);
    }
  });
}

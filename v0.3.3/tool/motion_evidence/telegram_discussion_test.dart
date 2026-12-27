// Same real discussion fixture on v10.1 and proposed motion. No screenshot
// mocks, no decoder or persistence bypass. Virtual test-engine time only,
// not a physical-device FPS claim.
// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../quality/advanced_test_support.dart';
import '../quality/discussion_motion_v4_test.dart' as real;

bool get strict => Platform.environment['TG_DISCUSSION_STRICT'] == '1';
Finder get send => find.byTooltip('保存回复');
Finder rowFor(String id) => find.byKey(ValueKey(id));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('TG real grip retake and durable reply final-height entry', (
    t,
  ) async {
    final (s, key) = await real.mount(t, real.FakeDisk());
    final semantics = t.ensureSemantics();
    final frameDir = Platform.environment['TG_DISCUSSION_FRAMES'];
    var serial = 0;
    Future<void> frame([int millis = 33]) async {
      await t.pump(Duration(milliseconds: millis));
      expect(t.takeException(), isNull);
      if (frameDir != null) {
        await real.paint(
          t,
          key,
          '$frameDir/f${(serial++).toString().padLeft(4, '0')}.png',
          1.5,
        );
      }
    }

    Future<void> hold(int frames) async {
      for (var i = 0; i < frames; i++) {
        await frame();
      }
    }

    try {
      await hold(6);
      await real.open(t, 2);
      final middle = t.getTopLeft(real.surface).dy;
      await hold(3);
      // A real release headed for the upper stop.
      final drag = await t.startGesture(t.getCenter(real.grab));
      for (var i = 0; i < 10; i++) {
        await drag.moveBy(const Offset(0, -22));
        await frame();
      }
      await drag.up();
      await frame(16);
      final beforeRetake = t.getTopLeft(real.surface).dy;
      final holdGrip = await t.startGesture(t.getCenter(real.grab));
      await frame(16);
      final downAt = t.getTopLeft(real.surface).dy;
      await hold(3);
      final heldAt = t.getTopLeft(real.surface).dy;
      // ignore: avoid_print
      print(
        'TG_GRAB middle=$middle before=$beforeRetake down=$downAt held=$heldAt drift=${(heldAt - downAt).abs().toStringAsFixed(2)}',
      );
      if (strict) {
        expect(
          downAt,
          closeTo(beforeRetake, 1),
          reason: 'takeover at PointerDown',
        );
        expect(
          heldAt,
          closeTo(downAt, 1),
          reason: 'no slipping under held finger',
        );
      }
      await holdGrip.cancel();
      final ys = <double>[];
      for (var i = 0; i < 11; i++) {
        await frame();
        ys.add(t.getTopLeft(real.surface).dy);
      }
      final upper = t.getTopLeft(real.surface).dy;
      expect(upper, lessThan(middle - 140));
      if (strict) {
        for (var i = 1; i < ys.length; i++) {
          expect(
            ys[i],
            lessThanOrEqualTo(ys[i - 1] + 1),
            reason: 'no overshoot',
          );
        }
      }
      // Real text control and 48dp action stay in the same geometry.
      await t.tap(real.field);
      await qaSettle(t);
      final buttonBefore = t.getRect(send);
      final old0 = rowFor('motion-r0');
      final old1 = rowFor('motion-r1');
      final oldRender = t.renderObject(old0);
      const message = '在图书馆一起翻阅旧书。';
      await t.enterText(real.textField, message);
      await hold(5);
      expectSameRect(buttonBefore, t.getRect(send), tolerance: .5);
      expect(t.getSize(send).height, greaterThanOrEqualTo(47.9));
      expect(send.hitTestable(), findsOneWidget);
      await t.tap(send.hitTestable());
      // Do not draw an optimistic ghost: only a row actually mounted after
      // the durable save receipt is sampled.
      Finder? arriving;
      for (var i = 0; i < 32 && arriving == null; i++) {
        await frame(8);
        final matches = s.replies.where((r) => r.body == message);
        if (matches.length == 1) {
          final candidate = rowFor(matches.single.id);
          if (candidate.evaluate().isNotEmpty) arriving = candidate;
        }
      }
      expect(arriving, isNotNull);
      final row = arriving!;
      final text = find.descendant(of: row, matching: find.text(message));
      final heights = <double>[], offsets = <double>[], pitches = <double>[];
      for (var i = 0; i < 9; i++) {
        expect(row, findsOneWidget);
        expect(text, findsOneWidget);
        heights.add(t.getSize(row).height);
        offsets.add(t.getTopLeft(text).dy - t.getTopLeft(row).dy);
        if (old0.evaluate().isNotEmpty && old1.evaluate().isNotEmpty) {
          pitches.add((t.getTopLeft(old0).dy - t.getTopLeft(old1).dy).abs());
        }
        await frame();
      }
      final stableOld = identical(oldRender, t.renderObject(old0));
      final hSpread =
          heights.reduce((a, b) => a > b ? a : b) -
          heights.reduce((a, b) => a < b ? a : b);
      // ignore: avoid_print
      print(
        'TG_REPLY heights=${heights.map((v) => v.toStringAsFixed(1)).join(",")} spread=${hSpread.toStringAsFixed(1)} textOffsets=${offsets.map((v) => v.toStringAsFixed(1)).join(",")} oldPitch=${pitches.map((v) => v.toStringAsFixed(1)).join(",")} oldRenderSame=$stableOld',
      );
      expect(s.replies.where((r) => r.body == message), hasLength(1));
      expect(t.widget<TextField>(real.textField).controller!.text, isEmpty);
      expect(heights.last, greaterThan(50));
      final delete = find.descendant(of: row, matching: find.byTooltip('删除回复'));
      expect(t.getSize(delete).height, greaterThanOrEqualTo(47.9));
      expect(delete.hitTestable(), findsOneWidget);
      if (strict) {
        expect(
          hSpread,
          lessThan(.5),
          reason: 'committed row never relayouts itself',
        );
        expect(stableOld, isTrue, reason: 'prior reply RenderObject retained');
        expect(
          offsets.first - offsets.last,
          greaterThan(2),
          reason: 'actual text paint traveled',
        );
        if (pitches.isNotEmpty) {
          expect(
            pitches.reduce((a, b) => a > b ? a : b) -
                pitches.reduce((a, b) => a < b ? a : b),
            lessThan(.5),
          );
        }
      }
      await real.shot(t, key, 'tg-reply-saved');
      // A second actual commit is interrupted by revocation. No retained
      // reply body, receipt ghost, or editable control may survive it.
      const second = '只在本班可见的第二条。';
      await t.enterText(real.textField, second);
      await qaSettle(t);
      await t.tap(send.hitTestable());
      for (var i = 0; i < 24; i++) {
        await t.pump(const Duration(milliseconds: 8));
        if (s.replies.any((r) => r.body == second) &&
            find.text(second).evaluate().isNotEmpty)
          break;
      }
      s.posts.removeWhere((p) => p.id == real.id);
      s.notifyListeners();
      await t.pump();
      expect(find.text(second), findsNothing);
      expect(find.text(message), findsNothing);
      expect(real.field, findsNothing);
      expect(find.text('讨论不可见'), findsOneWidget);
      await qaSettle(t);
      await hold(3);
      await t.tap(find.byTooltip('关闭讨论').hitTestable());
      await qaSettle(t);
      expect(t.binding.hasScheduledFrame, isFalse);
      await t.pump(const Duration(milliseconds: 500));
      expect(t.binding.hasScheduledFrame, isFalse);
      // ignore: avoid_print
      print(
        'TG_IDLE after revocation and close scheduledFrame=${t.binding.hasScheduledFrame}',
      );
    } finally {
      semantics.dispose();
      await real.finish(t, s);
    }
  });

  testWidgets(
    'TG offscreen reply does not replay, reduced motion remains native',
    (t) async {
      final (s, key) = await real.mount(t, real.FakeDisk(), replies: 20);
      final semantics = t.ensureSemantics();
      try {
        await real.open(t, 20);
        await t.tap(real.field);
        await qaSettle(t);
        const message = '离屏后不重复播报。';
        await t.enterText(real.textField, message);
        await qaSettle(t);
        await t.tap(send.hitTestable());
        await qaSettle(t);
        final id = s.replies.singleWhere((r) => r.body == message).id;
        final row = rowFor(id);
        final natural = t.getSize(row).height;
        expect(natural, greaterThan(50));
        final list = find.byKey(const ValueKey('discussion-list'));
        for (var i = 0; i < 3; i++) {
          await t.drag(list, const Offset(0, 550));
          await qaSettle(t);
        }
        final detached = row.evaluate().isEmpty;
        expect(row.hitTestable(), findsNothing);
        for (var i = 0; i < 4 && row.hitTestable().evaluate().isEmpty; i++) {
          await t.drag(list, const Offset(0, -550));
          await t.pump(const Duration(milliseconds: 16));
        }
        await qaSettle(t);
        expect(row.hitTestable(), findsOneWidget);
        final backHeight = t.getSize(row).height;
        // ignore: avoid_print
        print(
          'TG_OFFSCREEN detached=$detached finalHeight=$natural backHeight=$backHeight',
        );
        expect(backHeight, closeTo(natural, .5));
        await real.shot(t, key, 'tg-reply-returned');
      } finally {
        semantics.dispose();
        await real.finish(t, s);
      }
    },
  );
}

// Actual new durable reply. The real glyphs must be visible first frame;
// animation changes paint position, never chops or hides the text to reveal.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'advanced_test_support.dart';
import 'offline_0312_reply_handoff_test.dart' as actual;

bool get strict => Platform.environment['OFFLINE_REPLY_READABLE'] == '1';

Rect lineRect(WidgetTester t, Finder text, int start, int end) {
  final paragraph = t.renderObject<RenderParagraph>(text);
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: end),
  );
  expect(boxes, isNotEmpty);
  final local = boxes
      .map((b) => b.toRect())
      .reduce((a, b) => a.expandToInclude(b));
  return Rect.fromPoints(
    paragraph.localToGlobal(local.topLeft),
    paragraph.localToGlobal(local.bottomRight),
  );
}

int inkPixels(AdvancedShot shot, Rect area, bool dark) {
  var count = 0;
  for (var y = area.top.floor(); y < area.bottom.ceil(); y++) {
    for (var x = area.left.floor(); x < area.right.ceil(); x++) {
      final luma = shot.lumaOf(Offset(x.toDouble(), y.toDouble()));
      if (dark ? luma > .48 : luma < .42) count++;
    }
  }
  return count;
}

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      '0312 ${narrow ? "320/200 dark" : "ordinary light"} real ACK full text from first frame',
      (t) async {
        final (store, appearance, root, disk) = await actual.mount(
          t,
          narrow: narrow,
        );
        const payload = '我准备好了\n明天见';
        final prefix = narrow ? 'narrow' : 'normal';
        try {
          appearance.setMode(
            narrow ? CampusAppearanceMode.dark : CampusAppearanceMode.light,
          );
          await qaSettle(t);
          await actual.openReply(t, half: true);
          // R3 now rightly keeps hardware/no-inset focus at its chosen
          // detent. A reader can actually choose the original maximum so
          // the readable first-line comparison is not viewport clipping.
          final grab = find.byKey(const ValueKey('discussion-grab'));
          final g = await t.startGesture(t.getCenter(grab));
          for (var i = 0; i < 20; i++) {
            await g.moveBy(const Offset(0, -17));
            await t.pump(const Duration(milliseconds: 30));
          }
          await g.up();
          await qaSettle(t);
          expect(
            t
                .widget<DraggableScrollableSheet>(
                  find.byKey(const ValueKey('discussion-detents')),
                )
                .controller!
                .size,
            closeTo(.96, .02),
          );
          await t.enterText(actual.nativeCompact, payload);
          await qaSettle(t);
          final gate = disk.nextSave = Completer<Object?>();
          await t.tap(find.byTooltip('保存回复').hitTestable());
          await actual.span(t, 11);
          expect(disk.nextSave, isNull);
          expect(find.text('正在加载'), findsOneWidget);
          final id = store.replies.singleWhere((r) => r.body == payload).id;
          expect(actual.reply(id, offstage: true), findsNothing);
          await advancedShot(t, root, name: '$prefix-01-true-pending');
          gate.complete(null);
          await t.pump();
          final row = actual.reply(id);
          for (var i = 0; i < 4 && row.evaluate().isEmpty; i++) {
            await t.pump(const Duration(milliseconds: 1));
          }
          expect(row, findsOneWidget);
          final arriving = find.byKey(ValueKey('reply-arrival-$id'));
          final text = find.descendant(
            of: arriving,
            matching: find.text(payload),
          );
          expect(text, findsOneWidget);
          final first = await advancedShot(t, root, name: '$prefix-02-ack-00');
          final firstWrap = t.getRect(arriving);
          final firstRow = t.getRect(row);
          final firstText = t.getRect(text);
          final firstLine = lineRect(
            t,
            text,
            payload.indexOf('\n') + 1,
            payload.length,
          );
          // Only the true line pixels inside its original paint region,
          // never adjacent action ink under the old vertical clip.
          final firstInk = inkPixels(
            first,
            firstLine.intersect(firstWrap),
            narrow,
          );
          for (var i = 1; i <= 26; i++) {
            await t.pump(const Duration(milliseconds: 16));
            await advancedShot(
              t,
              root,
              name: '$prefix-02-ack-${i.toString().padLeft(2, '0')}',
            );
          }
          final last = await advancedShot(t, root, name: '$prefix-03-settled');
          final lastWrap = t.getRect(arriving);
          final lastText = t.getRect(text);
          final lastLine = lineRect(
            t,
            text,
            payload.indexOf('\n') + 1,
            payload.length,
          );
          final lastInk = inkPixels(last, lastLine.intersect(lastWrap), narrow);
          final ratio = lastInk == 0 ? 0.0 : firstInk / lastInk;
          final relativeDx =
              (firstText.left - firstWrap.left) -
              (lastText.left - lastWrap.left);
          final relativeDy =
              (firstText.top - firstWrap.top) - (lastText.top - lastWrap.top);
          final layoutScroll = lastWrap.top - firstWrap.top;
          print(
            'OFF0312_REPLY_READABLE $prefix firstBottomOutside=${firstText.bottom - firstWrap.bottom} relativeDx=$relativeDx relativeDy=$relativeDy actualLocateScroll=$layoutScroll inkFirst=$firstInk inkFinal=$lastInk ratio=$ratio',
          );
          // Real locate scrolling may move the whole row in the narrow
          // viewport. Its layout size and text's local geometry stay fixed.
          expect(firstWrap.width, closeTo(lastWrap.width, .1));
          expect(firstWrap.height, closeTo(lastWrap.height, .1));
          expect(firstText.width, closeTo(lastText.width, .1));
          expect(firstText.height, closeTo(lastText.height, .1));
          expect(lastInk, greaterThan(20));
          if (strict) {
            expect(firstText.bottom, lessThanOrEqualTo(firstWrap.bottom + .1));
            expect(relativeDy, closeTo(0, .1));
            expect(relativeDx.abs(), greaterThan(2));
            expect(
              ratio,
              greaterThan(.75),
              reason: 'the actual last line is already rasterized and readable',
            );
            expect(firstRow.inflate(.1).contains(firstLine.topLeft), true);
            expect(firstRow.inflate(.1).contains(firstLine.bottomRight), true);
          }
          expect(store.replies.where((r) => r.body == payload), hasLength(1));
          expect(
            t.widget<EditableText>(actual.nativeCompact).controller.text,
            isEmpty,
          );
          expect(
            find
                .descendant(of: row, matching: find.byTooltip('删除回复'))
                .hitTestable(),
            findsOneWidget,
          );
          store.posts.removeWhere((p) => p.id == actual.postId);
          store.notifyListeners();
          await t.pump();
          expect(row, findsNothing);
          expect(find.text(payload), findsNothing);
          await advancedShot(t, root, name: '$prefix-04-authorization-cleared');
        } finally {
          await actual.finish(t, store, appearance);
        }
      },
    );
  }
}

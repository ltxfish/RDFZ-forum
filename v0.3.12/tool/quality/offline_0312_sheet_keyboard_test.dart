// Real 0.3.12 discussion sheet, native EditableText focus and metric changes.
// TestView insets emulate the actual platform contract, not device FPS or a
// hardware keyboard. The same fixture records before/after independently.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'advanced_test_support.dart';
import 'discussion_motion_v4_test.dart' as actual;

bool get strict => Platform.environment['OFFLINE_SHEET_KEYBOARD'] == '1';
Finder get detents => find.byKey(const ValueKey('discussion-detents'));
Finder get surface => actual.surface;
Finder get editable =>
    find.descendant(of: actual.field, matching: find.byType(EditableText));
double extent(WidgetTester t) =>
    t.widget<DraggableScrollableSheet>(detents).controller!.size;

Future<void> metric(
  WidgetTester t,
  GlobalKey root,
  double bottom,
  String name,
) async {
  t.view.viewInsets = FakeViewPadding(bottom: bottom);
  await t.pump();
  await t.pump(const Duration(milliseconds: 16));
  await advancedShot(t, root, name: name);
}

Future<void> slowGrip(WidgetTester t, double dy) async {
  final g = await t.startGesture(t.getCenter(actual.grab));
  for (var i = 0; i < 18; i++) {
    await g.moveBy(Offset(0, dy / 18));
    await t.pump(const Duration(milliseconds: 30));
  }
  await g.up();
  await qaSettle(t);
}

void main() {
  testWidgets(
    '0312 actual keyboard borrows full sheet, then returns real detent and draft',
    (t) async {
      final (store, root) = await actual.mount(t, actual.FakeDisk());
      try {
        await actual.open(t, 2);
        final initial = extent(t);
        final initialRect = t.getRect(surface);
        final identity = t.element(editable);
        final controller = t.widget<EditableText>(editable).controller;
        await advancedShot(t, root, name: '01-initial-mid');
        await t.tap(actual.field.hitTestable());
        await t.enterText(editable, '一起读书\n明天见');
        await qaSettle(t);
        final noIme = extent(t);
        print('OFF0312_SHEET_NO_IME initial=$initial focused=$noIme');
        if (strict) expect(noIme, closeTo(initial, .005));
        expect(controller.text, '一起读书\n明天见');
        await advancedShot(t, root, name: '02-hardware-focus-no-inset');
        for (var i = 1; i <= 12; i++) {
          await metric(
            t,
            root,
            i * 40,
            '03-keyboard-open-${i.toString().padLeft(2, '0')}',
          );
        }
        await qaSettle(t);
        expect(extent(t), closeTo(.96, .005));
        expect(
          t.getRect(actual.field).bottom,
          lessThanOrEqualTo(
            (t.view.physicalSize.height - 480) / t.view.devicePixelRatio,
          ),
        );
        expect(t.widget<EditableText>(editable).focusNode.hasFocus, true);
        expect(t.element(editable), same(identity));
        await advancedShot(t, root, name: '04-keyboard-open-settled');

        // Real keyboard closes, but EditableText remains focused (common
        // Android keyboard Back behavior). Restore the pre-IME fraction from
        // the actual current sheet. No forced unfocus or guessed keyboard time.
        t.testTextInput.hide();
        for (var i = 11; i >= 0; i--) {
          await metric(
            t,
            root,
            i * 40,
            '05-keyboard-close-${(11 - i).toString().padLeft(2, '0')}',
          );
        }
        await t.pump(const Duration(milliseconds: 48));
        final pauseAt = t.getRect(surface);
        final grip = await t.startGesture(t.getCenter(actual.grab));
        await t.pump(const Duration(milliseconds: 100));
        expectSameRect(pauseAt, t.getRect(surface), tolerance: .5);
        await advancedShot(t, root, name: '06-regrab-holds-actual-height');
        await grip.moveBy(const Offset(0, 24));
        await t.pump();
        await grip.cancel();
        for (var i = 0; i < 22; i++) {
          await t.pump(const Duration(milliseconds: 16));
          await advancedShot(
            t,
            root,
            name: '07-cancel-resume-${i.toString().padLeft(2, '0')}',
          );
        }
        await qaSettle(t);
        final returned = extent(t);
        final finalRect = t.getRect(surface);
        print(
          'OFF0312_SHEET_RETURN initial=$initial returned=$returned topDelta=${finalRect.top - initialRect.top} focus=${t.widget<EditableText>(editable).focusNode.hasFocus} sameController=${identical(t.widget<EditableText>(editable).controller, controller)}',
        );
        if (strict) {
          expect(returned, closeTo(initial, .005));
          expectSameRect(initialRect, finalRect, tolerance: .5);
        }
        expect(controller.text, '一起读书\n明天见');
        expect(t.element(editable), same(identity));
        expect(t.widget<EditableText>(editable).focusNode.hasFocus, true);
        expect(find.byTooltip('保存回复').hitTestable(), findsOneWidget);
        await advancedShot(t, root, name: '08-returned-draft-preserved');
      } finally {
        await actual.finish(t, store);
      }
    },
  );

  testWidgets(
    '0312 explicit maximum and real manual drag win over keyboard return',
    (t) async {
      final (store, root) = await actual.mount(t, actual.FakeDisk());
      try {
        await actual.open(t, 2);
        await slowGrip(t, -320);
        expect(extent(t), closeTo(.96, .01));
        await t.tap(actual.field.hitTestable());
        await metric(t, root, 400, '09-explicit-full-keyboard');
        await qaSettle(t);
        t.testTextInput.hide();
        await metric(t, root, 0, '10-explicit-full-keyboard-closed');
        await qaSettle(t);
        expect(
          extent(t),
          closeTo(.96, .01),
          reason: 'explicit chosen maximum is not an auto visit',
        );
        await t.tap(find.byTooltip('关闭讨论').hitTestable());
        await qaSettle(t);
        await actual.open(t, 2);
        final initial = extent(t);
        await t.tap(actual.field.hitTestable());
        await metric(t, root, 400, '11-auto-max-keyboard');
        await qaSettle(t);
        expect(extent(t), closeTo(.96, .01));
        final available =
            (t.view.physicalSize.height - 400) / t.view.devicePixelRatio;
        await slowGrip(t, available * .55);
        final manual = extent(t);
        expect(manual, lessThan(initial - .08));
        await advancedShot(t, root, name: '12-manual-low-keyboard');
        t.testTextInput.hide();
        await metric(t, root, 0, '13-manual-low-keyboard-close');
        await qaSettle(t);
        print(
          'OFF0312_SHEET_MANUAL initial=$initial manual=$manual after=${extent(t)}',
        );
        expect(extent(t), closeTo(manual, .01));
        await advancedShot(t, root, name: '14-manual-low-preserved');
      } finally {
        await actual.finish(t, store);
      }
    },
  );

  testWidgets(
    '0312 reduced narrow 200 percent actual inset returns without changing native multiline draft',
    (t) async {
      final (store, root) = await actual.mount(
        t,
        actual.FakeDisk(),
        narrow: true,
        reduced: true,
        dark: true,
      );
      try {
        await actual.open(t, 2);
        final initial = extent(t);
        await t.tap(actual.field.hitTestable());
        await t.enterText(editable, '等下\n继续说');
        await qaSettle(t);
        final native = t.element(editable);
        await metric(t, root, 500, '15-narrow-reduced-ime');
        await qaSettle(t);
        expect(extent(t), closeTo(.96, .005));
        expect(find.byTooltip('保存回复').hitTestable(), findsOneWidget);
        expect(
          t.getSize(find.byTooltip('保存回复')).shortestSide,
          greaterThanOrEqualTo(48),
        );
        expect(
          t.getRect(actual.field).bottom,
          lessThanOrEqualTo(
            (t.view.physicalSize.height - 500) / t.view.devicePixelRatio,
          ),
        );
        await advancedShot(t, root, name: '16-narrow-reduced-keyboard-settled');
        t.testTextInput.hide();
        await metric(t, root, 0, '17-narrow-reduced-keyboard-closed');
        await t.pump();
        final returned = extent(t);
        print('OFF0312_SHEET_REDUCED initial=$initial returned=$returned');
        if (strict) expect(returned, closeTo(initial, .005));
        expect(t.element(editable), same(native));
        expect(t.widget<EditableText>(editable).controller.text, '等下\n继续说');
        await advancedShot(t, root, name: '18-narrow-reduced-draft-preserved');
        await qaSettle(t);
      } finally {
        await actual.finish(t, store);
      }
    },
  );
}

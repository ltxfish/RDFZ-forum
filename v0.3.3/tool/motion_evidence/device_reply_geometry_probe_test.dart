// Same real feed -> discussion route on v2.1 and candidate.
// Flutter test-engine virtual sampling, not physical Android FPS.
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/cd_style.dart';
import 'package:tweaxy/theme/x_theme.dart';
import '../quality/advanced_test_support.dart';
import '../quality/discussion_motion_v4_test.dart' as real;

bool get strict => Platform.environment['DEVICE_REPLY_STRICT'] == '1';
Finder get outline => find.byType(CdInputFrame);
Finder get send => find.byTooltip('保存回复');
EditableTextState native(WidgetTester t) => t.state<EditableTextState>(
  find.descendant(of: real.field, matching: find.byType(EditableText)).first,
);

Future<Offset> arrowOffset(WidgetTester t, GlobalKey key) async {
  final center = t.getCenter(send);
  // A2 sends with an actual solid ink circle and its paper-color arrow.
  // The inner 20dp square lies entirely inside the visual circle.
  final color = CampusPalette.of(t.element(send)).background;
  final pixels = await advancedShot(t, key);
  final xs = <double>[], ys = <double>[];
  // Only the interior strongly colored arrow, never the outer ring.
  for (var y = (center.dy - 10).floor(); y < center.dy + 10; y++) {
    for (var x = (center.dx - 10).floor(); x < center.dx + 10; x++) {
      final c = pixels.at(Offset(x.toDouble(), y.toDouble()));
      double distance =
          (c.r - color.r).abs() + (c.g - color.g).abs() + (c.b - color.b).abs();
      if (distance < .20) {
        xs.add(x + .5);
        ys.add(y + .5);
      }
    }
  }
  expect(xs.length, greaterThan(15));
  final delta = Offset(
    (xs.reduce(math.min) + xs.reduce(math.max)) / 2 - center.dx,
    (ys.reduce(math.min) + ys.reduce(math.max)) / 2 - center.dy,
  );
  print(
    'DEVICE_REPLY_ARROW pixels=${xs.length} center=$center rasterOffset=$delta',
  );
  return delta;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'actual discussion: same viewport, one-line outline and return growth raster',
    (t) async {
      final (s, key) = await real.mount(t, real.FakeDisk());
      final semantics = t.ensureSemantics();
      final frames = Platform.environment['DEVICE_REPLY_FRAMES'];
      var serial = 0;
      Future<void> capture(String scene) async {
        if (frames != null) {
          await real.paint(
            t,
            key,
            '$frames/${(serial++).toString().padLeft(3, '0')}-$scene.png',
            1.5,
          );
        }
      }

      try {
        await real.open(t, 2);
        await t.tap(real.field);
        await qaSettle(t);
        await t.enterText(real.textField, '明天');
        await qaSettle(t);
        expect(outline, findsOneWidget);
        expect(t.getSize(send).shortestSide, greaterThanOrEqualTo(47.9));
        final initial = t.getRect(outline), originalNative = native(t);
        final realLine = originalNative.renderEditable.preferredLineHeight;
        print(
          'REAL_INPUT_LINE height=$realLine frame=${initial.height} verticalTextPadding=${initial.height - realLine}',
        );
        if (strict) {
          expect(initial.height - realLine, closeTo(8, 1.5));
          expect(t.getSize(send), const Size.square(48));
        }
        final arrow = await arrowOffset(t, key);
        await capture('one-line');
        const next = '明天\n';
        t.testTextInput.updateEditingValue(
          TextEditingValue(
            text: next,
            selection: TextSelection.collapsed(offset: next.length),
          ),
        );
        final heights = <double>[], bottoms = <double>[];
        for (var i = 0; i < 13; i++) {
          await t.pump(Duration(milliseconds: i == 0 ? 0 : 16));
          expect(t.takeException(), isNull);
          final r = t.getRect(outline);
          heights.add(r.height);
          bottoms.add(r.bottom);
          expect(identical(native(t), originalNative), isTrue);
          if (strict) {
            final edit = native(t).renderEditable;
            final local = edit.getLocalRectForCaret(
              TextPosition(offset: next.length),
            );
            final target = edit.localToGlobal(local.center);
            expect(target.dy, greaterThanOrEqualTo(r.top - 1));
            expect(target.dy, lessThanOrEqualTo(r.bottom + 1));
          }
          await capture('return');
        }
        final grown = t.getRect(outline);
        final intermediates = heights
            .where((h) => h > initial.height + .5 && h < grown.height - .5)
            .map((h) => h.toStringAsFixed(1))
            .toSet();
        print(
          'DEVICE_REPLY_GROW initial=${initial.height} final=${grown.height} samples=$heights intermediate=${intermediates.length} bottomDrift=${(bottoms.reduce(math.max) - bottoms.reduce(math.min))}',
        );
        expect(grown.height, greaterThan(initial.height + 10));
        expect(native(t).widget.controller.text, next);
        if (strict) {
          expect(initial.height, lessThan(42));
          expect(arrow.dx.abs(), lessThanOrEqualTo(1));
          expect(arrow.dy.abs(), lessThanOrEqualTo(1));
          expect(intermediates.length, greaterThanOrEqualTo(3));
          expect(
            bottoms.reduce(math.max) - bottoms.reduce(math.min),
            lessThanOrEqualTo(2),
          );
        }
        t.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '明天',
            selection: TextSelection.collapsed(offset: 2),
          ),
        );
        final shrinks = <double>[];
        for (var i = 0; i < 11; i++) {
          await t.pump(Duration(milliseconds: i == 0 ? 0 : 16));
          shrinks.add(t.getSize(outline).height);
          if (i % 2 == 0) await capture('delete-return');
        }
        print('DEVICE_REPLY_SHRINK samples=$shrinks');
        if (strict)
          expect(
            shrinks
                .where((h) => h > initial.height + .5 && h < grown.height - .5)
                .toSet()
                .length,
            greaterThanOrEqualTo(3),
          );
        expect(t.getSize(outline).height, closeTo(initial.height, 1));
        expect(identical(native(t), originalNative), isTrue);
        expect(native(t).widget.controller.text, '明天');
      } finally {
        semantics.dispose();
        await real.finish(t, s);
      }
    },
  );
}

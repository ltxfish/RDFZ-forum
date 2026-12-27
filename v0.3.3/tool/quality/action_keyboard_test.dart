// Independent compact-action acceptance: visual focus plus pointer/keyboard/semantics.
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/widgets/post_tile.dart';

void main() {
  testWidgets(
    'single enabled feed action: full-size target, visible Tab focus, Enter/Space and pointer; static counts are not buttons',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 720);
      addTearDown(t.view.reset);
      final boundary = GlobalKey();
      final values = <bool>[];
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            theme: ThemeData.dark(),
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(2)),
              child: child!,
            ),
            home: Scaffold(
              body: PostTile(
                data: PostTileData(
                  id: 'qa',
                  authorName: '测试',
                  handle: 'qa',
                  text: '案例',
                  time: DateTime.utc(2026),
                  views: 9,
                ),
                onLike: values.add,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Finder like() => find.bySemanticsLabel(RegExp(r'^喜欢(?:，\d+)?$'));
      final stat = find.bySemanticsLabel('浏览，9');
      expect(stat, findsOneWidget);
      expect(
        t
            .getSemantics(stat)
            .getSemanticsData()
            .hasAction(ui.SemanticsAction.tap),
        isFalse,
      );
      final target = t.getRect(like());
      expect(target.width, greaterThanOrEqualTo(48));
      expect(target.height, greaterThanOrEqualTo(48));
      Future<Uint8List> crop() async {
        final rb =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final data = await t.runAsync(() async {
          final img = await rb.toImage(pixelRatio: 1);
          try {
            final b = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
            final out = BytesBuilder();
            for (var y = target.top.ceil(); y < target.bottom.floor(); y++) {
              out.add(
                b!.buffer.asUint8List(
                  b.offsetInBytes + (y * img.width + target.left.ceil()) * 4,
                  (target.right.floor() - target.left.ceil()) * 4,
                ),
              );
            }
            return out.takeBytes();
          } finally {
            img.dispose();
          }
        });
        return data!;
      }

      final before = await crop();
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      final after = await crop();
      var changed = 0;
      for (int i = 0; i < before.length; i += 4) {
        if (before[i] != after[i] ||
            before[i + 1] != after[i + 1] ||
            before[i + 2] != after[i + 2])
          changed++;
      }
      expect(
        changed,
        greaterThan(8),
        reason: 'keyboard focus indication is visible in the target',
      );
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(values, [true]);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      expect(values, [true, false]);
      await t.tap(like());
      await t.pumpAndSettle();
      expect(values, [true, false, true]);
      expect(t.takeException(), isNull);
    },
  );
}

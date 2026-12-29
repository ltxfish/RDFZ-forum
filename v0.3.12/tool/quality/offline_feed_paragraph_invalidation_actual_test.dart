import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'advanced_test_support.dart';

// Same mounted production PostTile; explicitly vary every relevant inherited
// layout input. The full-app companion covers actual navigation/scrolling.
void main() {
  testWidgets(
    'actual post paragraph retains correct invalidation on inherited text geometry',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final root = GlobalKey();
      final changes =
          ValueNotifier<(double, double, TextDirection, bool, String)>((
            396,
            1,
            TextDirection.ltr,
            false,
            '中文短帖 mixed English 12',
          ));
      addTearDown(changes.dispose);
      final long = List.filled(19, '实际多行文本 中文 English 123 العربية').join('\n');
      var menu = 0;
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: ValueListenableBuilder(
            valueListenable: changes,
            builder: (_, value, _) => MaterialApp(
              theme: buildXTheme(
                brightness: value.$4 ? Brightness.dark : Brightness.light,
              ),
              home: Builder(
                builder: (ctx) => MediaQuery(
                  data: MediaQuery.of(
                    ctx,
                  ).copyWith(textScaler: TextScaler.linear(value.$2)),
                  child: Directionality(
                    textDirection: value.$3,
                    child: Scaffold(
                      body: Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: value.$1,
                          child: SingleChildScrollView(
                            child: PostTile(
                              key: const ValueKey('retained-actual-post'),
                              data: PostTileData(
                                id: 'proof',
                                authorName: '校园',
                                handle: 'school',
                                text: value.$5,
                                time: DateTime.utc(2030),
                              ),
                              now: DateTime.utc(2030),
                              compactActions: true,
                              onMore: () => menu++,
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
      await t.pumpAndSettle();
      final tile = find.byType(PostTile);
      final state = t.state(tile);
      final more = find.textContaining('显示更多', findRichText: true);
      final phases = [
        (
          (396.0, 1.0, TextDirection.ltr, false, '中文短帖 mixed English 12'),
          false,
        ),
        (
          (396.0, 1.0, TextDirection.rtl, false, 'العربية English 12 中文短帖'),
          false,
        ),
        ((396.0, 1.0, TextDirection.rtl, true, long), true),
        ((320.0, 2.0, TextDirection.rtl, true, long), true),
        ((320.0, 2.0, TextDirection.ltr, true, '已缩短正文'), false),
        (
          (396.0, 1.0, TextDirection.ltr, false, '中文短帖 mixed English 12'),
          false,
        ),
      ];
      for (var i = 0; i < phases.length; i++) {
        changes.value = phases[i].$1;
        await t.pumpAndSettle();
        expect(identical(t.state(tile), state), isTrue);
        expect(more, phases[i].$2 ? findsOneWidget : findsNothing);
        final button = find.byTooltip('更多').hitTestable();
        expect(button, findsOneWidget);
        // Genuine original hit target and action stay live.
        expect(t.getSize(button).shortestSide, greaterThanOrEqualTo(48));
        await t.tap(button);
        await t.pumpAndSettle();
        expect(menu, i + 1);
        expect(t.takeException(), isNull);
        await advancedShot(t, root, name: 'phase-$i');
      }
    },
  );
}

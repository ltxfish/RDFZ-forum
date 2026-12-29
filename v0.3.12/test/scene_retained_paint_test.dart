import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';

class _CountPaint extends CustomPainter {
  _CountPaint(this.onPaint);
  final VoidCallback onPaint;
  @override
  void paint(Canvas canvas, Size size) {
    onPaint();
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.teal);
  }

  @override
  bool shouldRepaint(covariant _CountPaint oldDelegate) => false;
}

void main() {
  testWidgets(
    'route scrim changes without repainting either static reading surface per frame',
    (t) async {
      var below = 0, above = 0;
      final nav = GlobalKey<NavigatorState>();
      Widget page(VoidCallback count) => Scaffold(
        body: SizedBox.expand(
          child: CustomPaint(
            painter: _CountPaint(count),
            child: const SizedBox.expand(),
          ),
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: buildXTheme(),
          home: page(() => below++),
        ),
      );
      await t.pumpAndSettle();
      nav.currentState!.push(
        ForumMaterialPageRoute<void>(builder: (_) => page(() => above++)),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 16));
      final startBelow = below, startAbove = above;
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
      final push = (below - startBelow, above - startAbove);
      await t.pumpAndSettle();
      nav.currentState!.pop();
      await t.pump();
      await t.pump(const Duration(milliseconds: 16));
      final popBelow = below, popAbove = above;
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
      final pop = (below - popBelow, above - popAbove);
      debugPrint('ACTUAL_ROUTE_PAINT push=$push pop=$pop');
      // The installed v2.1 baseline already used Flutter's retained
      // page surfaces: exact actual count was (0,0) push and (0,0) pop.
      // Prevent a regression; do not add another retained layer or claim
      // a gain unsupported by the before/after observation.
      expect(push, (0, 0));
      expect(pop, (0, 0));
      await t.pumpAndSettle();
      expect(nav.currentState!.canPop(), isFalse);
      expect(t.takeException(), isNull);
    },
  );
}

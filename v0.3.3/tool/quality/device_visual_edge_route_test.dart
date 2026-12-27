import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/onboarding/campus_sign_in.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/boundary_ink.dart';
import 'advanced_test_support.dart';

Future<void> _frame(WidgetTester t, GlobalKey boundary, String name) async {
  final path = Platform.environment['RDFZ_VISUAL_ROUTE_DIR'];
  if (path == null) return;
  final rb =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final im = await rb.toImage(pixelRatio: 2);
    final data = (await im.toByteData(format: ui.ImageByteFormat.png))!;
    final root = Directory(path)..createSync(recursive: true);
    await File(
      root.path + '/$name.png',
    ).writeAsBytes(data.buffer.asUint8List());
    im.dispose();
  });
}

void main() {
  for (final old in [true, false]) {
    testWidgets(
      'real unified login, legacy versus new actual scroll boundary ($old)',
      (t) async {
        advancedViewport(t, narrow: true);
        await advancedCjk(t);
        final boundary = GlobalKey();
        final name = old ? 'legacy' : 'ink';
        await t.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildXTheme(brightness: Brightness.light),
              scrollBehavior: old
                  ? const MaterialScrollBehavior()
                  : const CampusScrollBehavior(),
              home: CampusSignInPage(onLocalExperience: () {}),
            ),
          ),
        );
        await t.pumpAndSettle();
        final scrollable = find.byType(Scrollable).first;
        final pos = t.state<ScrollableState>(scrollable).position;
        expect(pos.maxScrollExtent, greaterThan(0));
        expect(pos.pixels, 0);
        await _frame(t, boundary, '$name-000');
        final finger = await t.startGesture(const Offset(160, 230));
        for (var i = 1; i <= 4; i++) {
          await finger.moveBy(const Offset(0, 28));
          await t.pump(const Duration(milliseconds: 33));
          await _frame(t, boundary, name + '-' + i.toString().padLeft(3, '0'));
        }
        expect(pos.pixels, 0);
        await finger.up();
        for (var i = 5; i <= 12; i++) {
          await t.pump(const Duration(milliseconds: 33));
          await _frame(t, boundary, name + '-' + i.toString().padLeft(3, '0'));
        }
        await t.pumpAndSettle();
        expect(pos.pixels, 0);
        expect(t.binding.transientCallbackCount, 0);
        expect(find.byKey(const Key('campus-sign-in-name')), findsOneWidget);
      },
    );
  }
}

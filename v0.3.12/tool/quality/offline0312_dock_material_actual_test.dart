// R6 independent actual visual A/B/C: no mock of app or its navigation.
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/x_bottom_nav.dart';
import 'advanced_test_support.dart';

final materialVariant =
    Platform.environment['RDFZ_DOCK_MATERIAL_VARIANT'] ?? 'baseline';
Finder realDock() => find.byKey(const Key('forum-dock'));
Finder nav(String label) => qaSemanticButton(label).last;
double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void main() {
  for (final spec in [
    (label: 'light-normal', dark: false, narrow: false, custom: false),
    (label: 'dark-normal', dark: true, narrow: false, custom: false),
    (label: 'dark-320-200', dark: true, narrow: true, custom: false),
    (label: 'light-teal', dark: false, narrow: false, custom: true),
  ]) {
    testWidgets(
      'actual dock material ${spec.label} neutral surface and original controls',
      (t) async {
        advancedViewport(t, narrow: spec.narrow, reduced: spec.narrow);
        await advancedCjk(t);
        const channel = MethodChannel('campus.local');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final semantics = t.ensureSemantics();
        final store = ForumStore();
        await t.runAsync(store.load);
        final appearance = AppearanceController.memory(
          initialDark: spec.dark,
          welcomePending: false,
        );
        if (spec.custom) appearance.setAccent(CampusAccent.teal);
        final root = GlobalKey();
        Future<AdvancedShot> shot(String label) =>
            advancedShot(t, root, name: '${spec.label}-$label');
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          expect(realDock(), findsOneWidget);
          final home = t.state<HomeShellState>(find.byType(HomeShell));
          expect(home.index, HomeShell.home);
          final p = CampusPalette.of(t.element(realDock()));
          final expected = switch (materialVariant) {
            'baseline' =>
              spec.dark ? const Color(0xFF1B1C20) : const Color(0xFFF0F1F6),
            'paper' => p.navBarBg,
            'tonal' => p.raisedSurface,
            _ => throw FormatException(materialVariant),
          };
          final geometry = t.getRect(realDock());
          double paintedSlot() =>
              (t.widget<CustomPaint>(realDock()).painter
                      as DockSelectionPainter)
                  .position;
          expect(paintedSlot(), 0);
          Offset slot(double n) => Offset(
            geometry.left + geometry.width * (n + .5) / 5,
            geometry.center.dy,
          );
          // Between buttons and outside every real icon/selection. This is
          // actual sampled paint, not the widget's expected background value.
          final samplePoints = [
            Offset(geometry.left + geometry.width * .2, geometry.top + 8),
            Offset(geometry.left + geometry.width * .8, geometry.top + 8),
          ];
          final still = await shot('initial');
          final actualColors = samplePoints.map(still.at).toList();
          for (final color in actualColors)
            expect(color.toARGB32(), expected.toARGB32());
          expect(
            contrast(p.secondaryText, actualColors.first),
            greaterThanOrEqualTo(3),
          );
          expect(
            contrast(p.schoolAccent, actualColors.first),
            greaterThanOrEqualTo(3),
          );
          final labels = ['首页', '搜索', '收藏', '我的'];
          final rects = <String, Rect>{};
          for (final label in labels) {
            expect(nav(label).hitTestable(), findsOneWidget);
            final box = t.getRect(nav(label));
            expect(box.width, greaterThanOrEqualTo(48 - .001));
            expect(box.height, greaterThanOrEqualTo(48 - .001));
            rects[label] = box;
          }
          expect(t.widget<Semantics>(nav('首页')).properties.selected, isTrue);
          await t.tap(nav('搜索'));
          await t.pump();
          expect(home.index, HomeShell.search);
          await shot('real-search-first');
          for (int i = 0; i < 16; ++i) {
            await t.pump(const Duration(microseconds: 16667));
            await shot('real-search-${(i + 1).toString().padLeft(3, '0')}');
          }
          await qaSettle(t);
          expectSameRect(geometry, t.getRect(realDock()));
          final held = await t.startGesture(slot(1));
          for (final x in [1.35, 1.70, 2.05, 2.55, 2.90]) {
            await held.moveTo(slot(x));
            await t.pump(const Duration(milliseconds: 16));
            expect(home.index, HomeShell.search);
          }
          expect(paintedSlot(), closeTo(2.90, .025));
          await shot('real-drag-held');
          await held.cancel();
          await t.pump();
          expect(home.index, HomeShell.search);
          await qaSettle(t);
          expect(paintedSlot(), 1);
          await shot('real-drag-cancelled');
          await t.tap(nav('首页'));
          await t.pump();
          expect(home.index, HomeShell.home);
          await qaSettle(t);
          expectSameRect(geometry, t.getRect(realDock()));
          for (final l in labels) expectSameRect(rects[l]!, t.getRect(nav(l)));
          expect(t.widget<Semantics>(nav('首页')).properties.selected, isTrue);
          await shot('restored');
          print(
            'DOCK_REAL_MATERIAL ${spec.label} $materialVariant rect=$geometry samples=${actualColors.map((c) => c.toARGB32().toRadixString(16)).toList()} inactiveContrast=${contrast(p.secondaryText, actualColors.first)} selectedContrast=${contrast(p.schoolAccent, actualColors.first)} originalGeometry=$rects',
          );
          expect(t.takeException(), isNull);
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          semantics.dispose();
          appearance.dispose();
          store.dispose();
        }
      },
    );
  }
}

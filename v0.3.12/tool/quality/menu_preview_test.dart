// Run with CJK_FONT_DIR (advanced_test_support.dart), MOTION_DIR and
// optionally MOTION_STILLS=1. Each frame comes from the running widget tree.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'advanced_test_support.dart';

void main() {
  testWidgets('0.3.12 discovery menu preview', (t) async {
    final dir = Platform.environment['MOTION_DIR'];
    if (dir == null) return;
    final stills = Platform.environment['MOTION_STILLS'] == '1';
    const channel = MethodChannel('motion.demo');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'read' ? '{}' : null,
        );
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(792, 1720);
    addTearDown(t.view.reset);
    await advancedCjk(t);
    final s = ForumStore(channel: channel);
    final theme = AppearanceController.memory(initialDark: true);
    addTearDown(s.dispose);
    addTearDown(theme.dispose);
    await s.load();
    final key = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ForumApp(store: s, appearance: theme),
      ),
    );
    await t.pumpAndSettle();
    final home = t.state<HomeShellState>(find.byType(HomeShell));
    final nav = Navigator.of(home.context);
    var frame = 0;
    Future<void> capture(int count, {bool hold = false}) async {
      await t.pump();
      final start = frame;
      final end = frame + count;
      while (frame < end) {
        final run = hold || stills ? end - frame : 1;
        await t.pump(Duration(microseconds: 8333 * run));
        if (t.takeException() != null) fail('Layout error at frame $frame');
        final layer =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final result = await t.runAsync(() async {
          final image = await layer.toImage(pixelRatio: stills ? 1 : 2);
          final raw = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          final file = File('$dir/${frame.toString().padLeft(3, '0')}.png');
          await file.writeAsBytes(raw!.buffer.asUint8List());
          if (!stills) {
            for (int n = frame + 1; n < frame + run; n++) {
              await file.copy('$dir/${n.toString().padLeft(3, '0')}.png');
            }
          }
          return true;
        });
        expect(result, true);
        frame += run;
      }
      debugPrint('Rendered $start to ${frame - 1}');
    }

    Future<void> tap(Finder f) async {
      final hit = f.hitTestable().first;
      expect(hit, findsOneWidget);
      await t.tap(hit);
    }

    home.select(HomeShell.search);
    await t.pumpAndSettle();
    final button = find.byTooltip('更多选项 · 校园摄影');
    await t.ensureVisible(button.first);
    await t.pumpAndSettle();
    debugPrint('Button at ${t.getCenter(button.hitTestable().first)}');
    await capture(42, hold: true);
    await tap(button);
    await capture(39);
    await capture(63, hold: true);
    await t.tapAt(const Offset(52, 250));
    await capture(28);
    await capture(24, hold: true);
    await tap(button);
    await capture(15);
    nav.pop();
    await capture(17);
    await capture(25, hold: true);
    theme.setDark(false);
    await capture(40);
    await capture(32, hold: true);
    await tap(button);
    await capture(40);
    await capture(65, hold: true);
    await tap(find.text('搜索相关帖子'));
    await capture(72);
    await capture(38, hold: true);
    expect(find.text('最新'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
  }, timeout: const Timeout(Duration(minutes: 6)));
}

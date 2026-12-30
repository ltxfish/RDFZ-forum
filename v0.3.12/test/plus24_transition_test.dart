import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/settings/frame_sampling.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';

class _PaintCounter extends CustomPainter {
  int count = 0;
  @override
  void paint(Canvas canvas, Size size) {
    count++;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.teal);
  }

  @override
  bool shouldRepaint(_PaintCounter oldDelegate) => false;
}

void main() {
  testWidgets(
    'tab arrival moves static content without repainting it or the surrounding shell',
    (t) async {
      final clock = AnimationController(
        vsync: t,
        duration: const Duration(milliseconds: 235),
      );
      addTearDown(clock.dispose);
      final body = _PaintCounter(), parent = _PaintCounter();
      const key = Key('static tab');
      await t.pumpWidget(
        MaterialApp(
          home: ShellNavMotion(
            progress: clock,
            from: const [1, 0, 0, 0],
            selected: 1,
            keyboardInset: 0,
            back: ShellBackRegistry(),
            arrival: Tween(
              begin: const Offset(.075, 0),
              end: Offset.zero,
            ).animate(clock),
            child: CustomPaint(
              painter: parent,
              child: ShellContentArrival(
                index: 1,
                child: CustomPaint(key: key, painter: body),
              ),
            ),
          ),
        ),
      );
      final before = [body.count, parent.count];
      var x = t.getTopLeft(find.byKey(key)).dx;
      expect(x, greaterThan(0));
      clock.forward();
      await t.pump();
      for (int i = 0; i < 29; i++) {
        await t.pump(const Duration(microseconds: 8333));
        final next = t.getTopLeft(find.byKey(key)).dx;
        expect(next, lessThan(x));
        x = next;
      }
      expect(x, 0);
      expect([body.count, parent.count], before);
    },
  );

  testWidgets(
    'sample separates slow UI and raster from the reported display rate',
    (t) async {
      t.view.display.refreshRate = 120;
      addTearDown(t.view.display.resetRefreshRate);
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: FrameSampling())),
      );
      await t.tap(find.text('采样 12 秒'));
      await t.pump();
      final base = t.binding.currentSystemFrameTimeStamp.inMicroseconds;
      ui.FrameTiming timing(int i) {
        final start = base + 16667 * i;
        final built = start + (i == 1 ? 9000 : 2000);
        final done = built + (i <= 2 ? 10000 : 1000);
        return ui.FrameTiming(
          vsyncStart: start,
          buildStart: start,
          buildFinish: built,
          rasterStart: built,
          rasterFinish: done,
          rasterFinishWallTime: done,
        );
      }

      t.platformDispatcher.onReportTimings!(List.generate(14, timing));
      await t.pump(const Duration(seconds: 14));
      expect(find.textContaining('120 Hz，每帧预算 8.33 毫秒'), findsOneWidget);
      expect(find.textContaining('共 14 帧，3 帧超时'), findsOneWidget);
      expect(find.textContaining('构建  1 帧超时，P95 为 9.00'), findsOneWidget);
      expect(find.textContaining('绘制  3 帧超时，P95 为 10.00'), findsOneWidget);
      expect(find.textContaining('间隔中位数 16.67 毫秒'), findsOneWidget);
    },
  );
}

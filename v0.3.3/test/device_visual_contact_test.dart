import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';
import 'package:tweaxy/widgets/motion/boundary_ink.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart';

class _Pixels {
  const _Pixels(this.width, this.height, this.bytes);
  final int width, height;
  final ByteData bytes;
  int at(int x, int y) => bytes.getUint32((y * width + x) * 4);
}

Future<_Pixels> _record(WidgetTester t, GlobalKey boundary, String name) async {
  final r =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final result = await t.runAsync(() async {
    final image = await r.toImage(pixelRatio: 1);
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final out = Platform.environment['RDFZ_VISUAL_CONTACT_DIR'];
    if (out != null) {
      await Directory(out).create(recursive: true);
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await File('$out/$name.png').writeAsBytes(png.buffer.asUint8List());
    }
    final pixels = _Pixels(image.width, image.height, data);
    image.dispose();
    return pixels;
  });
  return result!;
}

Widget _host(
  GlobalKey boundary,
  Widget body, {
  bool dark = false,
  bool reduce = false,
  bool newEdge = true,
}) => RepaintBoundary(
  key: boundary,
  child: MaterialApp(
    theme: buildXTheme(brightness: dark ? Brightness.dark : Brightness.light),
    scrollBehavior: newEdge
        ? const CampusScrollBehavior()
        : const MaterialScrollBehavior(),
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
        child: Scaffold(body: body),
      ),
    ),
  ),
);

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'actual contact ink is clipped to visual circle, not rectangular hit area ($dark)',
      (t) async {
        t.view.physicalSize = const Size(396, 880);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final boundary = GlobalKey();
        var taps = 0;
        final name = dark ? 'dark' : 'light';
        final fill = dark ? const Color(0xFF404040) : const Color(0xFFEEEEEE);
        Widget control(bool precise) => GestureDetector(
          onTap: () => taps++,
          child: ElasticPress(
            tint: dark
                ? Colors.white.withAlpha(50)
                : Colors.black.withAlpha(50),
            radius: precise ? 18 : 8,
            feedbackSize: precise ? const Size.square(36) : null,
            paintInkOverChild: precise,
            scale: 1,
            child: SizedBox(
              width: 104,
              height: 48,
              child: Center(
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: fill,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.add,
                    size: 20,
                    color: dark ? Colors.white : Colors.black,
                  ),
                ),
              ),
            ),
          ),
        );
        // The actual legacy default paint configuration and the new shape use
        // identical geometry/content. Compare the two real rasterized frames.
        await t.pumpWidget(
          _host(
            boundary,
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                control(false),
                const SizedBox(height: 30),
                control(true),
              ],
            ),
            dark: dark,
          ),
        );
        final items = find.byType(ElasticPress);
        final legacy = items.at(0), precise = items.at(1);
        final a = t.getRect(legacy), b = t.getRect(precise);
        expect(a.size, b.size);
        expect(b.height, 48);
        final staticFrame = await _record(t, boundary, '$name-contact-idle');
        final old = await t.startGesture(a.center);
        await t.pump();
        await t.pump(const Duration(milliseconds: 200));
        final oldFrame = await _record(
          t,
          boundary,
          '$name-legacy-rect-contact',
        );
        expect(
          oldFrame.at(a.left.toInt() + 7, a.center.dy.toInt()),
          isNot(staticFrame.at(a.left.toInt() + 7, a.center.dy.toInt())),
        );
        await old.cancel();
        await t.pumpAndSettle();
        // Tap away from the drawn circle yet still in the 48dp accessible row.
        final gesture = await t.startGesture(Offset(b.left + 7, b.center.dy));
        await t.pump();
        await t.pump(const Duration(milliseconds: 200));
        final active = await _record(
          t,
          boundary,
          '$name-precise-circle-contact',
        );
        final render = t.renderObject<RenderElasticPress>(precise);
        expect(render.feedbackRect.size, const Size.square(36));
        var outsideChanged = 0, insideChanged = 0;
        for (var y = b.top.ceil(); y < b.bottom.floor(); y++) {
          for (var x = b.left.ceil(); x < b.right.floor(); x++) {
            final d = (Offset(x + .5, y + .5) - b.center).distance;
            if (active.at(x, y) != staticFrame.at(x, y)) {
              if (d > 18.8) outsideChanged++;
              if (d < 17) insideChanged++;
            }
          }
        }
        expect(outsideChanged, 0, reason: 'no ink outside the actual circle');
        expect(
          insideChanged,
          greaterThan(100),
          reason: 'filled circle has genuine visible feedback',
        );
        expect(t.getRect(precise), b);
        await gesture.up();
        await t.pumpAndSettle();
        expect(taps, 1);
        expect(t.binding.transientCallbackCount, 0);
      },
    );
  }

  for (final horizontal in [false, true]) {
    testWidgets(
      'actual boundary indication stays in a narrow edge band and settles ($horizontal)',
      (t) async {
        t.view.physicalSize = const Size(396, 880);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final boundary = GlobalKey();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final target = GlobalKey();
        final name = horizontal ? 'horizontal' : 'vertical';
        final view = ListView.builder(
          key: target,
          controller: controller,
          physics: const ClampingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          scrollDirection: horizontal ? Axis.horizontal : Axis.vertical,
          itemCount: 32,
          itemExtent: 80,
          itemBuilder: (_, i) => Center(child: Text('$i')),
        );
        await t.pumpWidget(_host(boundary, view));
        await t.pumpAndSettle();
        final idle = await _record(t, boundary, '$name-idle');
        final rect = t.getRect(find.byKey(target));
        final g = await t.startGesture(rect.center);
        await g.moveBy(
          horizontal ? const Offset(100, 0) : const Offset(0, 100),
        );
        await t.pump();
        expect(controller.offset, 0);
        final active = await _record(t, boundary, '$name-leading-edge');
        var near = 0, far = 0;
        for (var y = 0; y < active.height; y++) {
          for (var x = 0; x < active.width; x++) {
            if (active.at(x, y) != idle.at(x, y)) {
              if (horizontal ? x < 12 : y < 12)
                near++;
              else
                far++;
            }
          }
        }
        expect(near, greaterThan(20));
        expect(far, 0, reason: 'no giant gradient shadow or viewport stretch');
        expect(find.byType(GlowingOverscrollIndicator), findsNothing);
        await g.up();
        for (var i = 0; i < 12; i++)
          await t.pump(const Duration(milliseconds: 16));
        await t.pumpAndSettle();
        final settled = await _record(t, boundary, '$name-settled');
        expect(settled.at(6, 440), idle.at(6, 440));
        expect(settled.at(198, 5), idle.at(198, 5));
        expect(controller.offset, 0);
        expect(t.binding.transientCallbackCount, 0);
        // The true trailing edge is the opposite physical edge; leave the
        // scroll anchor at its exact maximum while applying pressure.
        controller.jumpTo(controller.position.maxScrollExtent);
        await t.pumpAndSettle();
        final endIdle = await _record(t, boundary, '$name-end-idle');
        final end = await t.startGesture(rect.center);
        await end.moveBy(
          horizontal ? const Offset(-100, 0) : const Offset(0, -100),
        );
        await t.pump();
        final endFrame = await _record(t, boundary, '$name-trailing-edge');
        var endNear = 0, endFar = 0;
        for (var y = 0; y < endFrame.height; y++) {
          for (var x = 0; x < endFrame.width; x++) {
            if (endFrame.at(x, y) != endIdle.at(x, y)) {
              if (horizontal
                  ? x > endFrame.width - 12
                  : y > endFrame.height - 12) {
                endNear++;
              } else {
                endFar++;
              }
            }
          }
        }
        expect(endNear, greaterThan(20));
        expect(endFar, 0);
        expect(controller.offset, controller.position.maxScrollExtent);
        await end.cancel();
        await t.pumpAndSettle();
        expect(t.binding.transientCallbackCount, 0);
      },
    );
  }

  testWidgets(
    'real legacy Android glow comparison and short-list reduced edge',
    (t) async {
      t.view.physicalSize = const Size(396, 880);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final boundary = GlobalKey();
      Widget content() => ListView(
        physics: const ClampingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        children: const [
          SizedBox(height: 80, child: Center(child: Text('边缘对照'))),
        ],
      );
      await t.pumpWidget(_host(boundary, content(), newEdge: false));
      await t.pumpAndSettle();
      expect(find.byType(GlowingOverscrollIndicator), findsOneWidget);
      final old = await t.startGesture(const Offset(200, 400));
      for (var i = 0; i < 4; i++) {
        await old.moveBy(const Offset(0, 40));
        await t.pump(const Duration(milliseconds: 16));
      }
      await _record(t, boundary, 'legacy-real-android-glow');
      await old.cancel();
      await t.pumpAndSettle();
      await t.pumpWidget(_host(boundary, content(), dark: true, reduce: true));
      await t.pumpAndSettle();
      final idle = await _record(t, boundary, 'short-reduced-black-idle');
      expect(idle.at(0, 0), 0x000000ff);
      final finger = await t.startGesture(const Offset(200, 400));
      await finger.moveBy(const Offset(0, 100));
      await t.pump();
      final active = await _record(t, boundary, 'short-reduced-black-edge');
      expect(active.at(198, 5), isNot(idle.at(198, 5)));
      expect(active.at(5, 20), idle.at(5, 20));
      await finger.up();
      await t.pump();
      final after = await _record(t, boundary, 'short-reduced-black-release');
      expect(after.at(198, 5), idle.at(198, 5));
      expect(t.binding.transientCallbackCount, 0);
    },
  );

  testWidgets(
    'the real leading refresh retains its own mark and suppresses extra boundary ink',
    (t) async {
      t.view.physicalSize = const Size(396, 880);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final boundary = GlobalKey();
      final refresh = GlobalKey<XPullToRefreshState>();
      var calls = 0;
      await t.pumpWidget(
        _host(
          boundary,
          XPullToRefresh(
            key: refresh,
            onRefresh: () async {
              calls++;
            },
            child: ListView(
              physics: const ClampingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              children: const [SizedBox(height: 1200, child: Text('真实刷新'))],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final idle = await _record(t, boundary, 'refresh-idle');
      final finger = await t.startGesture(const Offset(200, 240));
      for (var i = 0; i < 6; i++) {
        await finger.moveBy(const Offset(0, 30));
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(refresh.currentState!.pullDistance, greaterThan(40));
      final active = await _record(
        t,
        boundary,
        'refresh-real-mark-no-double-edge',
      );
      // The mark travels below the edge; the separate horizontal ink length
      // would have dyed this exact center-left strip had it been painted too.
      expect(active.at(173, 5), idle.at(173, 5));
      await finger.cancel();
      await t.pumpAndSettle();
      expect(calls, 0);
      expect(refresh.currentState!.pullDistance, 0);
    },
  );
}

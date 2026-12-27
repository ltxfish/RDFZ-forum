import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'advanced_test_support.dart';

Finder nav(String label) => qaSemanticButton(label).last;

Future<void> frame(WidgetTester t, GlobalKey key, String name) async {
  final dir = Platform.environment['DEVICE_NAV_CAPTURE'];
  if (dir == null) return;
  Directory(dir).createSync(recursive: true);
  final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final im = await box.toImage(pixelRatio: 2);
    try {
      final bytes = (await im.toByteData(format: ui.ImageByteFormat.png))!;
      File('$dir/$name.png').writeAsBytesSync(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } finally {
      im.dispose();
    }
  });
}

void main() {
  testWidgets(
    'delivered app navigation paint/geometry, interruption and haptics',
    (t) async {
      final before = Platform.environment['DEVICE_SHELL_VARIANT'] == 'before';
      advancedViewport(t);
      await advancedCjk(t);
      const channel = MethodChannel('campus.local');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (c) async => c.method == 'read' ? '{}' : null,
      );
      final haptics = <String>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (m) async {
        if (m.method == 'HapticFeedback.vibrate') haptics.add('${m.arguments}');
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      final store = ForumStore();
      final appearance = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      );
      await store.load();
      final boundary = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ForumApp(store: store, appearance: appearance),
        ),
      );
      await qaSettle(t);
      final state = t.state<HomeShellState>(find.byType(HomeShell));
      final original = {
        for (final label in ['首页', '搜索', '收藏', '我的'])
          label: t.getRect(nav(label)),
      };
      final bar = t.widget<XHomeTabBar>(find.byType(XHomeTabBar).first);
      expect(bar.compactChannels, before);
      await frame(t, boundary, '00-home');
      haptics.clear();

      double maxDx = 0, maxDy = 0;
      void sample() {
        for (final label in original.keys) {
          final f = nav(label);
          expect(f, findsOneWidget);
          final now = t.getRect(f);
          final prior = original[label]!;
          final dx = (now.center.dx - prior.center.dx).abs();
          final dy = (now.center.dy - prior.center.dy).abs();
          if (dx > maxDx) maxDx = dx;
          if (dy > maxDy) maxDy = dy;
          expect(now.height, greaterThanOrEqualTo(48 - 1e-6));
        }
      }

      await t.tap(nav('搜索'));
      await t.pump();
      expect(state.index, HomeShell.search);
      sample();
      await frame(t, boundary, '01-search-first');
      for (var i = 0; i < 3; i++) {
        await t.pump(const Duration(milliseconds: 16));
        sample();
      }
      await frame(t, boundary, '02-search-48ms');
      // Interrupt before completion; destination changes immediately and the
      // actual visible navigation row must remain in the same physical place.
      await t.tap(nav('我的'));
      await t.pump();
      expect(state.index, HomeShell.profile);
      sample();
      await frame(t, boundary, '03-profile-retarget-first');
      await t.pump(const Duration(milliseconds: 16));
      sample();
      await t.tap(nav('收藏'));
      await t.pump();
      expect(state.index, HomeShell.bookmarks);
      sample();
      await frame(t, boundary, '04-bookmarks-retarget-first');
      await qaSettle(t);
      sample();
      await t.tap(nav('首页'));
      await qaSettle(t);
      expect(state.index, HomeShell.home);
      sample();
      debugPrint(
        'DEVICE_NAV ${before ? 'before' : 'after'} maxDx=$maxDx maxDy=$maxDy haptics=${haptics.length}',
      );
      if (before) {
        expect(maxDx, greaterThan(3));
        expect(haptics, isNotEmpty);
      } else {
        expect(maxDx, lessThan(.01));
        expect(maxDy, lessThan(.01));
        expect(haptics, isEmpty);
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      store.dispose();
      appearance.dispose();
    },
  );
}

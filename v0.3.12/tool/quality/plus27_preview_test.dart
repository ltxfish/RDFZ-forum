// Optional replay of the real widget tree. Emit one PNG per synthetic frame.
// Set PLUS27_FRAMES to an empty folder and CJK_FONT_DIR to the font folder.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'advanced_test_support.dart';

void main() {
  final dir = Platform.environment['PLUS27_FRAMES'];
  testWidgets(
    'Plus27 profile taps under light and dark appearance',
    (t) async {
      advancedViewport(t);
      t.view.display.refreshRate = 120;
      addTearDown(t.view.display.resetRefreshRate);
      t.view.systemGestureInsets = const FakeViewPadding(left: 44, right: 44);
      await advancedCjk(t);
      const channel = MethodChannel('campus.local');
      final m =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(
        channel,
        (c) async => c.method == 'read' ? '{}' : null,
      );
      addTearDown(() => m.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel);
      await store.load();
      final ac = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      )..setMotion(MotionStyle.vivid);
      final k = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: k,
          child: ForumApp(store: store, appearance: ac),
        ),
      );
      await qaSettle(t);
      final home = t.state<HomeShellState>(find.byType(HomeShell));
      home.select(HomeShell.profile);
      await qaSettle(t);
      final profile = find.byType(XProfilePage).hitTestable();
      expect(profile, findsOneWidget);
      int index = 0;
      final out = Directory(dir!)..createSync(recursive: true);
      Future<void> frames(int n) async {
        for (var i = 0; i < n; i++) {
          await t.pump(const Duration(microseconds: 8333));
          expect(t.takeException(), isNull);
          final rb =
              k.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final file = File(
            out.path + '/' + (index++).toString().padLeft(4, '0') + '.png',
          );
          await t.runAsync(() async {
            final im = await rb.toImage(pixelRatio: 2);
            try {
              final png = await im.toByteData(format: ui.ImageByteFormat.png);
              file.writeAsBytesSync(
                png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
              );
            } finally {
              im.dispose();
            }
          });
        }
      }

      Future<void> press(String label, int ticks) async {
        final tab = find
            .descendant(
              of: find.byType(XProfilePage),
              matching: find.text(label),
            )
            .hitTestable()
            .first;
        final pointer = await t.startGesture(t.getCenter(tab));
        await frames(5);
        await pointer.up();
        await frames(ticks - 5);
      }

      await frames(24);
      for (final (label, n) in [
        ('回复', 23),
        ('媒体', 21),
        ('帖子', 11),
        ('喜欢', 32),
        ('媒体', 19),
        ('帖子', 56),
      ]) {
        await press(label, n);
      }
      ac.setDark(true);
      await frames(53);
      for (final name in ['回复', '媒体', '喜欢', '帖子']) {
        await press(name, 52);
      }
      await frames(15);
      debugPrint('PROFILE_CAPTURE $index frames');
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      ac.dispose();
      store.dispose();
    },
    skip: dir == null,
    timeout: const Timeout(Duration(minutes: 12)),
  );
}

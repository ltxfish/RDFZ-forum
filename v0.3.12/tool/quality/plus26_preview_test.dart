// Optional replay of the real widget tree. Emit one PNG per synthetic frame.
// Set PLUS26_FRAMES to an empty folder and CJK_FONT_DIR to the font folder.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/visual/discovery.dart';
import 'advanced_test_support.dart';
import 'offline0312_native_predictive_card_actual_test.dart' show nativeBack;

void main() {
  final dir = Platform.environment['PLUS26_FRAMES'];
  testWidgets(
    'discovery > thread > profile, cancel and complete back',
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
        initialDark: true,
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
      home.select(HomeShell.search);
      await qaSettle(t);
      final p = store.posts.firstWhere((p) => p.id == 's2');
      final board = find
          .descendant(
            of: find.byType(DiscoveryPanel),
            matching: find.text(p.board),
          )
          .hitTestable();
      final body = find
          .descendant(
            of: find.byWidgetPredicate(
              (w) => w is PostTile && w.data.id == p.id,
            ),
            matching: find.text(p.body, findRichText: true),
          )
          .hitTestable();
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

      Future<void> open(Finder f) async {
        expect(f, findsOneWidget);
        debugPrint('OPEN at frame $index');
        final g = await t.startGesture(t.getCenter(f));
        await frames(9);
        await g.up();
        await frames(52);
      }

      Future<void> back({bool cancel = false}) async {
        debugPrint('BACK at frame $index');
        expect(
          await nativeBack(t, 'startBackGesture', progress: 0, y: .21),
          true,
        );
        for (var i = 1; i <= 27; i++) {
          await nativeBack(
            t,
            'updateBackGestureProgress',
            progress: i * (cancel ? .021 : .036),
            y: .21 + .017 * i,
          );
          await frames(1);
        }
        await frames(4);
        await nativeBack(t, cancel ? 'cancelBackGesture' : 'commitBackGesture');
        await frames(42);
      }

      await frames(22);
      await open(board);
      await open(body);
      expect(find.byType(PostDetailScreen), findsOneWidget);
      await open(find.text(store.user(p.authorId).name).hitTestable().first);
      expect(find.byType(XProfilePage), findsOneWidget);
      await back(cancel: true);
      await back();
      expect(find.byType(PostDetailScreen), findsOneWidget);
      await back();
      expect(body, findsOneWidget);
      await m.handlePlatformMessage(
        SystemChannels.navigation.name,
        SystemChannels.navigation.codec.encodeMethodCall(
          const MethodCall('popRoute'),
        ),
        null,
      );
      await frames(52);
      expect(board, findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      ac.dispose();
      store.dispose();
    },
    skip: dir == null,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}

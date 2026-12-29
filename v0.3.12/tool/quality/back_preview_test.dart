// Run with CJK_FONT_DIR (advanced_test_support.dart), MOTION_DIR and
// optionally MOTION_STILLS=1. Each frame comes from the running widget tree.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'advanced_test_support.dart';

class _Inbox implements DirectMessageStorage {
  String? value;
  @override
  Future<String?> read(String account) async => value;
  @override
  Future<void> write(String account, String json) async {
    value = json;
  }
}

void main() {
  testWidgets('0.3.12 return preview', (t) async {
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
    final direct = DirectMessageStore(
      account: 'rdfzer',
      peers: [
        for (final u in ForumStore.seedUsers.values)
          if (!u.isMe) DirectPeer(u.id, u.name),
      ],
      storage: _Inbox(),
      allowsContact: () => true,
      clock: () => DateTime(2026, 9, 18, 16, 25),
    );
    addTearDown(s.dispose);
    addTearDown(direct.dispose);
    await s.load();
    await s.createCommunity('天文观测小组', intro: '一起记录晚自习前的星空。');
    await s.joinCommunity('local-demo-reading-community');
    for (final id in ['s1', 's2', 's4', 's6']) {
      s.toggleBookmark(s.postById(id)!);
    }
    await s.lastSave;
    await direct.ensureLoaded();
    await direct.requestContact('orbit');
    await direct.queueLocal('orbit', '今晚的月亮很亮，适合拍一张校园全景。');
    await direct.queueLocal('orbit', '我把相机带上，操场见！');
    await direct.saveDraft('focus', '明信片的设计稿准备好啦。');
    await direct.requestContact('read');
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
        await t.pump(Duration(microseconds: 16667 * run));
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

    Future<void> event(String method, [double? amount]) async {
      const codec = StandardMethodCodec();
      ByteData? response;
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            'flutter/backgesture',
            codec.encodeMethodCall(
              MethodCall(
                method,
                amount == null
                    ? null
                    : {
                        'touchOffset': <double>[389, 300],
                        'progress': amount,
                        'swipeEdge': 1,
                      },
              ),
            ),
            (data) => response = data,
          );
      if (method == 'startBackGesture')
        expect(codec.decodeEnvelope(response!), true);
    }

    Future<void> systemBack() async {
      const codec = JSONMethodCodec();
      ByteData? response;
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            'flutter/navigation',
            codec.encodeMethodCall(const MethodCall('popRoute')),
            (data) => response = data,
          );
      expect(codec.decodeEnvelope(response!), true);
    }

    // The same actual Flutter screens and platform back channel as the APK.
    // One frame step is 16667us. This is an animation preview, not a benchmark.
    nav.push(
      ForumMaterialPageRoute<void>(
        builder: (_) => DirectMessagesPage(store: direct),
      ),
    );
    await t.pumpAndSettle();
    await capture(26, hold: true);
    await tap(find.text('晚风与星轨'));
    await capture(20);
    await capture(28, hold: true);
    await systemBack();
    await capture(16);
    await capture(20, hold: true);
    await tap(find.text('晚风与星轨'));
    await capture(20);
    await capture(20, hold: true);
    await event('startBackGesture', 0);
    for (int i = 1; i <= 16; i++) {
      await event(
        'updateBackGestureProgress',
        .76 * Curves.easeInOut.transform(i / 16),
      );
      await capture(1);
    }
    await event('cancelBackGesture');
    await capture(14);
    await capture(13, hold: true);
    await event('startBackGesture', 0);
    for (int i = 1; i <= 16; i++) {
      await event(
        'updateBackGestureProgress',
        .92 * Curves.easeIn.transform(i / 16),
      );
      await capture(1);
    }
    await event('commitBackGesture');
    await capture(16);
    await capture(23, hold: true);
    await systemBack();
    await capture(20);
    await capture(23, hold: true);
    nav.pushNamed(AppRoutes.settings);
    await capture(24);
    await capture(20, hold: true);
    await systemBack();
    await capture(19);
    await capture(28, hold: true);
    expect(nav.canPop(), isFalse);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
  }, timeout: const Timeout(Duration(minutes: 6)));
}

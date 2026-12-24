// Screenshot test (not part of the original app): renders the rebuilt home
// screen with real fonts so the look can be compared with the original APK.
// Run: flutter test test/screenshot_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/main.dart';

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    if (File(f).existsSync()) {
      loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
  }
  await loader.load();
}

void main() {
  testWidgets('home screen', (tester) async {
    final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '';
    final mf = '$flutterRoot/bin/cache/artifacts/material_fonts';
    // Set CJK_FONT_DIR to a folder with NotoSansSC-Regular.otf / -Bold.otf
    // (TTC collections do not load in flutter_test).
    final fd = Platform.environment['CJK_FONT_DIR'] ?? '.';
    final cjk = '$fd/NotoSansSC-Regular.otf';
    final cjkB = '$fd/NotoSansSC-Bold.otf';
    await tester.runAsync(() async {
      // CJK face first: flutter_test has no per-glyph system fallback.
      await _font('Roboto', [cjk, cjkB]);
      await _font('MaterialIcons', ['$mf/MaterialIcons-Regular.otf']);
      await _font('TwitterIcon', ['assets/fonts/icons.ttf']);
      await _font('Noto Sans CJK SC', [cjk, cjkB]);
      // Widgets whose style has no loaded family fall back to 'FlutterTest'.
      await _font('FlutterTest', [cjk, cjkB]);
    });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('campus.local'), (call) async {
      if (call.method == 'read') return null;
      return null;
    });

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const ForumApp());
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    // Decode asset images for real (they never finish in fake-async).
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await tester.pump(const Duration(milliseconds: 200));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/home.png'));

    // Other bottom tabs (search / groups / me).
    final tabs = {'search': Icons.search, 'groups': Icons.groups, 'me': Icons.person};
    for (final e in tabs.entries) {
      final f = find.byIcon(e.value);
      final alt = find.byIcon(e.key == 'groups' ? Icons.groups_outlined : (e.key == 'me' ? Icons.person_outline : Icons.search_outlined));
      final target = f.evaluate().isNotEmpty ? f.last : (alt.evaluate().isNotEmpty ? alt.last : null);
      if (target == null) continue;
      await tester.tap(target);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${e.key}.png'));
    }
  });
}

// Golden harness for RDFZ Forum 0.3.0 (X-style rebuild).
// Drop at: test/golden_harness_test.dart
// Run (integrator only, one at a time, check `free -m` first):
//   CJK_FONT_DIR=~/workspace/rdfz-forum-recovery/tools \
//   flutter test test/golden_harness_test.dart --update-goldens
// Output: test/goldens/rebuild/*.png  (1080x2400, dpr 2.75)
//
// Assumptions (adjust the CONFIG block if the integrated app differs):
//  - package name `tweaxy`, root widget `ForumApp(store:)` in lib/main.dart,
//    `ForumStore` with `load()` in lib/data/models.dart (integration-prep shell)
//  - SplashReveal in lib/splash/splash_reveal.dart exporting SplashRevealPainter
//  - bottom nav labels/tooltips 首页 / 搜索 / 收藏 / 我的, FAB = FloatingActionButton
// Every screen test is independent; a missing screen is skipped with a printed
// note instead of failing the whole run.
import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/splash/splash_reveal.dart';

// ---------------- CONFIG ----------------
const Size kPhysical = Size(1080, 2400);
const double kDpr = 2.75;
const String kOut = 'goldens/rebuild';
Widget buildApp() {
  final store = ForumStore();
  unawaited(store.load()); // channel mocked → read returns null → seed data
  return ForumApp(store: store);
}

// O frames #18..#27 = zoom −41…+330 ms; zoom starts at hold=100 ms.
const List<int> kSplashMs = [59, 100, 141, 182, 223, 265, 306, 347, 388, 430];
// Header (avatar row ≈53dp) + tab bar (≈45dp) ≈ 98dp. Half = 49dp, full = 400dp.
const double kHalfHideDp = 49;
const double kFullHideDp = 400;
// Text of the first seed post (光影社 @focus) used to open the detail page.
const String kFirstPostSnippet = '把熟悉的校园画进一张明信片';
// ----------------------------------------

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  var any = false;
  for (final f in files) {
    if (File(f).existsSync()) {
      any = true;
      loader.addFont(
        Future.value(ByteData.sublistView(File(f).readAsBytesSync())),
      );
    }
  }
  if (any) await loader.load();
}

Future<void> _loadFonts(WidgetTester tester) async {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '';
  final mf = '$flutterRoot/bin/cache/artifacts/material_fonts';
  // NotoSansSC-Regular.otf / -Bold.otf (TTC collections do not load in flutter_test).
  final fd =
      Platform.environment['CJK_FONT_DIR'] ??
      '${Platform.environment['HOME']}/workspace/rdfz-forum-recovery/tools';
  final cjk = ['$fd/NotoSansSC-Regular.otf', '$fd/NotoSansSC-Bold.otf'];
  await tester.runAsync(() async {
    // CJK face registered under every family the app may ask for:
    // flutter_test has no per-glyph system fallback.
    for (final fam in [
      'Roboto',
      'MiSans',
      'Noto Sans CJK SC',
      'NotoSansSC',
      'sans-serif',
      'FlutterTest',
    ]) {
      await _font(fam, cjk);
    }
    await _font('MaterialIcons', ['$mf/MaterialIcons-Regular.otf']);
  });
}

void _mockChannel() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('campus.local'), (
        call,
      ) async {
        switch (call.method) {
          case 'read':
            return null; // fresh install → seed data
          default:
            return null;
        }
      });
}

Future<void> _settle(WidgetTester tester, {int ms = 1600}) async {
  for (var t = 0; t < ms; t += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  // Asset images never finish decoding in fake-async; decode for real.
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      try {
        await precacheImage((e.widget as Image).image, e);
      } catch (_) {}
    }
  });
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _start(WidgetTester tester) async {
  await _loadFonts(tester);
  _mockChannel();
  tester.view.physicalSize = kPhysical;
  tester.view.devicePixelRatio = kDpr;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(buildApp());
  await _settle(tester, ms: 2000); // past the splash overlay (~0.63 s)
}

Future<void> _shot(String name) async {
  await expectLater(
    find.byType(MaterialApp).first,
    matchesGoldenFile('$kOut/$name.png'),
  );
}

/// Taps the first finder that matches something. Returns false if none did.
Future<bool> _tapAny(WidgetTester tester, List<Finder> finders) async {
  for (final f in finders) {
    if (f.evaluate().isNotEmpty) {
      await tester.tap(f.last, warnIfMissed: false);
      await _settle(tester, ms: 800);
      return true;
    }
  }
  return false;
}

List<Finder> _nav(String label, List<IconData> icons) => [
  find.byTooltip(label),
  find.bySemanticsLabel(label),
  for (final i in icons) find.byIcon(i),
  find.text(label),
];

void _skip(String what) {
  // ignore: avoid_print
  print('[golden-harness] SKIP $what: target widget not found');
}

void main() {
  testWidgets('01 home', (tester) async {
    await _start(tester);
    await _shot('01_home');
  });

  testWidgets('02/03 scroll: header half hidden, fully hidden, then back', (
    tester,
  ) async {
    await _start(tester);
    final scrollable = find
        .descendant(
          of: find.byKey(const Key('feed')),
          matching: find.byType(Scrollable),
        )
        .first;
    final center = tester.getCenter(scrollable);
    // Finger held down mid-drag, like the X frames (no fling).
    final g = await tester.startGesture(center, kind: PointerDeviceKind.touch);
    await g.moveBy(const Offset(0, -20)); // past touch slop
    await tester.pump(const Duration(milliseconds: 16));
    await g.moveBy(const Offset(0, -(kHalfHideDp - 20)));
    await _settle(tester, ms: 300);
    await _shot('02_scroll_half');
    await g.moveBy(const Offset(0, -(kFullHideDp - kHalfHideDp)));
    await _settle(tester, ms: 300);
    await _shot('03_scroll_hidden');
    // Reverse direction: X brings header back progressively.
    await g.moveBy(const Offset(0, kHalfHideDp));
    await _settle(tester, ms: 300);
    await _shot('04_scroll_reverse_half');
    await g.up();
    await _settle(tester, ms: 1200);
    await _shot('05_scroll_released');
  });

  testWidgets('02b scroll 24dp + 180ms: nav gone, header mostly visible', (
    tester,
  ) async {
    await _start(tester);
    final scrollable = find
        .descendant(
          of: find.byKey(const Key('feed')),
          matching: find.byType(Scrollable),
        )
        .first;
    final g = await tester.startGesture(
      tester.getCenter(scrollable),
      kind: PointerDeviceKind.touch,
    );
    await g.moveBy(const Offset(0, -20));
    await tester.pump(const Duration(milliseconds: 16));
    await g.moveBy(const Offset(0, -26)); // ≈24dp of scroll after slop
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await _shot('02b_scroll_24dp_180ms');
    await g.up();
    await _settle(tester, ms: 800);
  });

  testWidgets('06 search', (tester) async {
    await _start(tester);
    if (await _tapAny(
      tester,
      _nav('搜索', [Icons.search, Icons.search_outlined]),
    )) {
      await _shot('06_search');
    } else {
      _skip('search');
    }
  });

  testWidgets('07 profile', (tester) async {
    await _start(tester);
    if (await _tapAny(
      tester,
      _nav('我的', [Icons.person, Icons.person_outline]),
    )) {
      await _shot('07_profile');
    } else {
      _skip('profile');
    }
  });

  testWidgets('08 bookmarks', (tester) async {
    await _start(tester);
    if (await _tapAny(
      tester,
      _nav('收藏', [
        Icons.bookmark,
        Icons.bookmark_border,
        Icons.bookmark_outline,
      ]),
    )) {
      await _shot('08_bookmarks');
    } else {
      _skip('bookmarks');
    }
  });

  testWidgets('09 groups (drawer → 本机群组)', (tester) async {
    await _start(tester);
    // Groups live in the drawer: avatar top-left → 本机群组.
    final opened = await _tapAny(tester, [
      find.bySemanticsLabel('打开个人菜单'),
      find.byTooltip('打开个人菜单'),
    ]);
    var ok = false;
    if (opened) {
      await _settle(tester, ms: 600);
      ok = await _tapAny(tester, [find.text('本机社群'), find.text('群组')]);
    }
    if (ok) {
      await _settle(tester, ms: 600);
      await _shot('09_groups');
    } else {
      _skip('groups');
    }
  });

  Finder fab() =>
      find.byWidgetPredicate((w) => w.runtimeType.toString() == 'XFab');

  testWidgets('10 compose (FAB tap → composer)', (tester) async {
    await _start(tester);
    if (fab().evaluate().isNotEmpty) {
      await tester.tap(fab().first, warnIfMissed: false);
      await _settle(tester, ms: 900);
      expect(
        find.text('附中有什么新鲜事？'),
        findsWidgets,
        reason: 'FAB tap must open the composer, not another page',
      );
      await _shot('10_compose');
    } else {
      _skip('compose');
    }
  });

  testWidgets('10b FAB long-press speed dial', (tester) async {
    await _start(tester);
    if (fab().evaluate().isNotEmpty) {
      await tester.longPress(fab().first, warnIfMissed: false);
      await _settle(tester, ms: 600);
      expect(find.text('创建社群'), findsWidgets);
      await _shot('10b_speed_dial');
    } else {
      _skip('speed dial');
    }
  });

  testWidgets('13 group editor (创建 button glyphs)', (tester) async {
    await _start(tester);
    if (fab().evaluate().isNotEmpty) {
      await tester.longPress(fab().first, warnIfMissed: false);
      await _settle(tester, ms: 600);
      await tester.tap(find.text('创建社群').last, warnIfMissed: false);
      await _settle(tester, ms: 900);
      expect(find.text('创建'), findsWidgets);
      await _shot('13_group_editor');
    } else {
      _skip('group editor');
    }
  });

  testWidgets('11 detail', (tester) async {
    await _start(tester);
    final post = find.textContaining(kFirstPostSnippet, findRichText: true);
    if (post.evaluate().isNotEmpty) {
      await tester.tap(post.first, warnIfMissed: false);
      await _settle(tester, ms: 1000);
      await _shot('11_detail');
    } else {
      _skip('detail');
    }
  });

  testWidgets('12 splash strip', (tester) async {
    await _loadFonts(tester);
    _mockChannel();
    tester.view.physicalSize = kPhysical;
    tester.view.devicePixelRatio = kDpr;
    addTearDown(tester.view.reset);
    final elapsed = ValueNotifier<int>(0);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            Positioned.fill(child: buildApp()),
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder<int>(
                  valueListenable: elapsed,
                  builder: (_, ms, __) => CustomPaint(
                    painter: SplashRevealPainter(elapsed: ms * 1000.0),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await _settle(
      tester,
      ms: 2000,
    ); // app's own splash finished; feed underneath
    for (final ms in kSplashMs) {
      elapsed.value = ms;
      await tester.pump();
      await expectLater(
        find.byType(Stack).first,
        matchesGoldenFile('$kOut/splash_${ms.toString().padLeft(3, '0')}.png'),
      );
    }
  });
}

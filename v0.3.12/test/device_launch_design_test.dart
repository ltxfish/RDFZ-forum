// Same actual ForumApp cold-launch fixture before and after. PNG frame
// sampling uses virtual Flutter test time, not physical Android refresh rate.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/brand/rdfz_mark.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/onboarding/campus_sign_in.dart';
import 'package:tweaxy/onboarding/campus_welcome.dart';
import 'package:tweaxy/splash/splash_reveal.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/theme_reveal.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';

const _channel = MethodChannel('device.launch.actual');
final _out = Platform.environment['RDFZ_LAUNCH_CAPTURE'];
final _before = Platform.environment['RDFZ_LAUNCH_BASELINE'] == 'true';
final _root = GlobalKey();
bool _fontsLoaded = false;

Finder get _cover => find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is SplashRevealPainter,
);
Finder get _welcome => find.byKey(const Key('campus-welcome'));
Finder get _mark => find.byKey(const Key('welcome-glyph'));
Finder get _diagram => find.byKey(const Key('welcome-flow'));
Finder get _cta => find.byKey(const Key('welcome-complete'));
Finder get _skip => find.byKey(const Key('welcome-skip'));
Finder get _pager => find.byKey(const Key('welcome-page'));
Finder get _theme => find.byKey(const Key('welcome-theme'));
SplashRevealPainter _splash(WidgetTester t) =>
    t.widget<CustomPaint>(_cover).painter! as SplashRevealPainter;
CampusWelcomeGlyphPainter _glyph(WidgetTester t) =>
    t.widget<CustomPaint>(_mark).painter! as CampusWelcomeGlyphPainter;

Future<void> _fonts(WidgetTester t) async {
  if (_out == null || _fontsLoaded) return;
  final dir = Platform.environment['CJK_FONT_DIR'] ?? '';
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '';
  await t.runAsync(() async {
    for (final family in [
      'Roboto',
      'MiSans',
      'Noto Sans CJK SC',
      'NotoSansSC',
      'sans-serif',
      'FlutterTest',
      'MaterialIcons',
    ]) {
      final files = family == 'MaterialIcons'
          ? ['$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']
          : ['$dir/NotoSansCJKsc-Regular.otf', '$dir/NotoSansCJKsc-Bold.otf'];
      final loader = FontLoader(family);
      var exists = false;
      for (final path in files) {
        final f = File(path);
        if (!f.existsSync()) continue;
        exists = true;
        loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      }
      if (exists) await loader.load();
    }
  });
  _fontsLoaded = true;
}

void _viewport(WidgetTester t, {bool narrow = false, bool reduced = false}) {
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = narrow ? const Size(640, 1280) : const Size(792, 1760);
  t.view.padding = const FakeViewPadding(top: 48, bottom: 36);
  t.view.viewPadding = const FakeViewPadding(top: 48, bottom: 36);
  if (narrow) {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  if (reduced) {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(
          disableAnimations: true,
          reduceMotion: true,
        );
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  addTearDown(t.view.reset);
}

Future<void> _shot(WidgetTester t, String name) async {
  if (_out == null) return;
  await t.runAsync(() async {
    final b =
        _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final im = await b.toImage(pixelRatio: 2);
    try {
      final bytes = (await im.toByteData(format: ui.ImageByteFormat.png))!;
      final f = File('$_out/$name.png');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } finally {
      im.dispose();
    }
  });
}

Future<void> _assertNativeFrame(WidgetTester t) async {
  expect(_cover, findsOneWidget);
  expect(_splash(t).nativeHandoff, isTrue);
  expect(_splash(t).animation!.value, 0);
  await t.runAsync(() async {
    final b =
        _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final im = await b.toImage(pixelRatio: 1);
    try {
      final data = (await im.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      Color pixel(int x, int y) {
        final idx = (y * im.width + x) * 4;
        return Color.fromARGB(
          data.getUint8(idx + 3),
          data.getUint8(idx),
          data.getUint8(idx + 1),
          data.getUint8(idx + 2),
        );
      }

      expect(pixel(4, 100), Colors.black);
      expect(pixel(im.width - 5, im.height - 80), Colors.black);
      final rr = (RdfzMark.ringRadiusVp * 288 / RdfzMark.splashViewport)
          .round();
      final onRing = pixel(im.width ~/ 2 + rr, im.height ~/ 2);
      expect(
        onRing.computeLuminance(),
        greaterThan(.65),
        reason: 'actual white ring at the native geometry',
      );
    } finally {
      im.dispose();
    }
  });
}

Future<List<Color>> _samplePixels(WidgetTester t, List<Offset> points) async {
  final result = await t.runAsync(() async {
    final b =
        _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final im = await b.toImage(pixelRatio: 1);
    try {
      final data = (await im.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      return [
        for (final point in points)
          Color.fromARGB(
            data.getUint8(
              (point.dy.floor() * im.width + point.dx.floor()) * 4 + 3,
            ),
            data.getUint8((point.dy.floor() * im.width + point.dx.floor()) * 4),
            data.getUint8(
              (point.dy.floor() * im.width + point.dx.floor()) * 4 + 1,
            ),
            data.getUint8(
              (point.dy.floor() * im.width + point.dx.floor()) * 4 + 2,
            ),
          ),
      ];
    } finally {
      im.dispose();
    }
  });
  return result!;
}

RenderElasticPress _contact(WidgetTester t, Finder control) =>
    t.renderObject<RenderElasticPress>(
      find.ancestor(of: control, matching: find.byType(ElasticPress)),
    );

Future<(ForumStore, AppearanceController, Completer<String?>)> _mount(
  WidgetTester t, {
  required bool dark,
  bool welcome = true,
  bool pending = false,
  bool narrow = false,
  bool reduced = false,
}) async {
  _viewport(t, narrow: narrow, reduced: reduced);
  await _fonts(t);
  final disk = Completer<String?>();
  if (!pending) disk.complete('{}');
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  m.setMockMethodCallHandler(
    _channel,
    (c) async => c.method == 'read' ? await disk.future : null,
  );
  m.setMockMethodCallHandler(SystemChannels.platform, (c) async => null);
  addTearDown(() {
    m.setMockMethodCallHandler(_channel, null);
    m.setMockMethodCallHandler(SystemChannels.platform, null);
  });
  final s = ForumStore(channel: _channel);
  if (pending) {
    unawaited(s.load());
  } else {
    await s.load();
  }
  final a = AppearanceController.memory(
    initialDark: dark,
    welcomePending: welcome,
  );
  addTearDown(() {
    a.dispose();
    s.dispose();
  });
  await t.pumpWidget(
    RepaintBoundary(
      key: _root,
      child: ForumApp(store: s, appearance: a, nativeLaunch: true),
    ),
  );
  return (s, a, disk);
}

Future<void> _finish(WidgetTester t) async {
  expect(t.takeException(), isNull);
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump();
}

void _geometry(WidgetTester t, Rect original) {
  expect(t.getRect(_cta), original);
  expect(t.getSize(_cta).height, greaterThanOrEqualTo(48));
  expect(_skip.hitTestable(), findsOneWidget);
  expect(t.getSize(_skip).shortestSide, greaterThanOrEqualTo(48 - .0001));
}

void main() {
  testWidgets(
    'actual first light launch joins real welcome while disk pending; swipe/theme/entry',
    (t) async {
      final (s, a, disk) = await _mount(t, dark: false, pending: true);
      expect(s.loaded, isFalse);
      await _assertNativeFrame(t);
      await _shot(t, 'first-light/launch-0000');
      Rect? dock;
      for (var i = 1; i <= 15; i++) {
        await t.pump(const Duration(microseconds: 33333));
        if (i == 6 && !_before) {
          // The real paper must stay invisible while the moving logo still
          // travels through the future title band, rather than grey ghosting.
          expect(
            await _samplePixels(t, const [Offset(3, 140), Offset(393, 820)]),
            [Colors.black, Colors.black],
          );
        }
        if (_cover.evaluate().isNotEmpty)
          dock ??= _splash(t).destination?.call();
        await _shot(t, 'first-light/launch-${i.toString().padLeft(4, '0')}');
      }
      await t.pumpAndSettle();
      expect(_cover, findsNothing);
      expect(_welcome, findsOneWidget);
      expect(
        s.loaded,
        isFalse,
        reason:
            'real first introduction does not wait for unrelated feed reads',
      );
      expect(dock, isNotNull);
      final landed = t.getRect(_mark);
      expect((dock!.center - landed.center).distance, lessThanOrEqualTo(1));
      expect((dock.width - landed.width).abs(), lessThanOrEqualTo(1));
      expect((dock.height - landed.height).abs(), lessThanOrEqualTo(1));
      debugPrint('FIRST_LAUNCH_DOCK $dock → $landed, loaded=${s.loaded}');
      if (!_before) {
        expect(
          landed.center.dx,
          lessThan(t.view.physicalSize.width / t.view.devicePixelRatio / 2),
        );
        expect(_diagram, findsOneWidget);
      }
      expect(find.textContaining('本机体验版').hitTestable(), findsOneWidget);
      final cta0 = t.getRect(_cta);
      _geometry(t, cta0);
      await _shot(t, 'welcome-light-01');
      final finger = await t.startGesture(t.getCenter(_pager));
      for (var i = 0; i < 6; i++) {
        await finger.moveBy(const Offset(-20, 0));
        await t.pump(const Duration(milliseconds: 16));
        _geometry(t, cta0);
        if (!_before) {
          final dynamic flow = t.widget<CustomPaint>(_diagram).painter!;
          expect(flow.position, closeTo(_glyph(t).position, .0001));
        }
        if (i % 2 == 1) await _shot(t, 'swipe-light/held-$i');
      }
      expect(_glyph(t).position, inExclusiveRange(0.0, 1.0));
      for (var i = 0; i < 6; i++) {
        await finger.moveBy(const Offset(20, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      await finger.up();
      await t.pumpAndSettle();
      expect(_glyph(t).position, 0);
      _geometry(t, cta0);
      await t.tap(find.byKey(const ValueKey('welcome-dot-1')));
      await t.pumpAndSettle();
      expect(find.text('本班交流').hitTestable(), findsOneWidget);
      expect(_glyph(t).position, 1);
      _geometry(t, cta0);
      await _shot(t, 'welcome-light-02');
      await t.tap(find.byKey(const ValueKey('welcome-dot-2')));
      await t.pumpAndSettle();
      expect(find.text('全校投稿').hitTestable(), findsOneWidget);
      expect(find.textContaining('当前未连接审核服务').hitTestable(), findsOneWidget);
      expect(_glyph(t).position, 2);
      _geometry(t, cta0);
      await _shot(t, 'welcome-light-03');
      // Actual toggle while preserving the real pager/CTA. Reverse in flight
      // (the global theme owner supplies the same host; no fake screenshots).
      await t.tap(_theme);
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      expect(a.isDark, isTrue);
      await _shot(t, 'welcome-exchange-mid');
      await t.tap(_theme);
      await t.pumpAndSettle();
      expect(a.isDark, isFalse);
      expect(_glyph(t).position, 2);
      _geometry(t, cta0);
      await t.tap(_theme);
      await t.pumpAndSettle();
      expect(a.isDark, isTrue);
      await _shot(t, 'welcome-dark-03');
      await t.tap(find.byKey(const ValueKey('welcome-dot-1')));
      await t.pumpAndSettle();
      await _shot(t, 'welcome-dark-02');
      await t.tap(find.byKey(const ValueKey('welcome-dot-0')));
      await t.pumpAndSettle();
      await _shot(t, 'welcome-dark-01');
      _geometry(t, cta0);
      await t.tap(_cta);
      await t.pumpAndSettle();
      expect(find.byType(CampusSignInPage), findsOneWidget);
      expect(_cover, findsNothing);
      await _shot(t, 'actual-login-entry');
      // The offline path is an explicit local experience, not an SMS/login
      // success. While disk is genuinely pending it shows real loading.
      final local = find.text('进入本机体验').hitTestable();
      expect(local, findsOneWidget);
      await t.tap(local);
      await t.pump();
      expect(a.welcomePending, isFalse);
      expect(s.loaded, isFalse);
      expect(find.bySemanticsLabel('正在读取本机数据'), findsOneWidget);
      expect(_cover, findsNothing);
      await _shot(t, 'actual-local-loading');
      disk.complete('{}');
      await t.pump();
      await t.pumpAndSettle();
      expect(s.loaded, isTrue);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(_cover, findsNothing);
      await _shot(t, 'actual-local-home');
      await _finish(t);
    },
  );

  testWidgets(
    'actual dark native first frame plus short narrow reduced entry and skip is not a second splash',
    (t) async {
      final (_, a, _) = await _mount(t, dark: true);
      await _assertNativeFrame(t);
      await _shot(t, 'first-dark/launch-0000');
      for (var i = 1; i <= 14; i++) {
        await t.pump(const Duration(microseconds: 33333));
        if (i % 3 == 0)
          await _shot(t, 'first-dark/launch-${i.toString().padLeft(4, '0')}');
      }
      await t.pumpAndSettle();
      expect(_cover, findsNothing);
      expect(_welcome, findsOneWidget);
      expect(a.isDark, isTrue);
      await _shot(t, 'first-dark/settled');
      await _finish(t);
    },
  );

  testWidgets(
    '320dp 200 percent reduced first run: honest copy scroll and all real entry targets',
    (t) async {
      final (_, a, _) = await _mount(
        t,
        dark: false,
        narrow: true,
        reduced: true,
      );
      await t.pump();
      expect(_cover, findsNothing);
      expect(_welcome, findsOneWidget);
      final cta0 = t.getRect(_cta);
      _geometry(t, cta0);
      expect(cta0.bottom, lessThanOrEqualTo(640));
      expect(_glyph(t).reduced, isTrue);
      await _shot(t, 'narrow-reduced-light-01');
      await t.tap(find.byKey(const ValueKey('welcome-dot-2')));
      await t.pumpAndSettle();
      expect(_glyph(t).position, 2);
      if (!_before) {
        final dynamic flow = t.widget<CustomPaint>(_diagram).painter!;
        expect(flow.position, 2);
      }
      expect(find.text('全校投稿'), findsOneWidget);
      final explanation = find.textContaining('当前未连接审核服务');
      await t.ensureVisible(explanation);
      await t.pumpAndSettle();
      expect(explanation.hitTestable(), findsOneWidget);
      _geometry(t, cta0);
      await t.tap(_theme);
      await t.pumpAndSettle();
      expect(a.isDark, isTrue);
      expect(_glyph(t).position, 2);
      expect(
        t.state<ThemeRevealHostState>(find.byType(ThemeRevealHost)).hasReveal,
        isFalse,
      );
      _geometry(t, cta0);
      await _shot(t, 'narrow-reduced-dark-03');
      await t.tap(_skip);
      await t.pumpAndSettle();
      expect(find.byType(CampusSignInPage), findsOneWidget);
      expect(_cover, findsNothing);
      await _shot(t, 'narrow-reduced-login');
      await _finish(t);
    },
  );

  testWidgets(
    'returning slow disk real fallback and first tap cannot activate hidden content',
    (t) async {
      final (s, _, disk) = await _mount(
        t,
        dark: false,
        welcome: false,
        pending: true,
      );
      await _assertNativeFrame(t);
      expect(s.loaded, isFalse);
      await t.pump(const Duration(milliseconds: 350));
      expect(_cover, findsOneWidget);
      expect(_splash(t).animation!.value, 0);
      // No invented progress. One tap dismisses only actual launch cover.
      final skip = find.bySemanticsLabel('人大附中论坛，跳过开屏').hitTestable();
      expect(skip, findsOneWidget);
      await t.tap(skip);
      await t.pump();
      expect(_cover, findsNothing);
      expect(find.bySemanticsLabel('正在读取本机数据'), findsOneWidget);
      expect(s.loaded, isFalse);
      await _shot(t, 'returning-real-slow-loading');
      disk.complete('{}');
      await t.pump();
      await t.pumpAndSettle();
      expect(s.loaded, isTrue);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(_cover, findsNothing);
      await _finish(t);
    },
  );
  testWidgets(
    'editorial entry actual ink is confined to the circle, not whole hit cell',
    (t) async {
      final (_, a, _) = await _mount(t, dark: false);
      await t.pumpAndSettle();
      const light = Colors.white;
      const black = Colors.black;
      final background = await _samplePixels(t, const [
        Offset(3, 140),
        Offset(393, 820),
      ]);
      expect(background, [light, light]);
      final hit = t.getRect(_cta);
      expect(hit.height, greaterThanOrEqualTo(60));
      final contact = _contact(t, _cta);
      expect(contact.feedbackRect.size, const Size.square(48));
      final circle = contact.feedbackRect.shift(
        contact.localToGlobal(Offset.zero),
      );
      expect(circle.right, closeTo(hit.right, 1e-6));
      final points = [
        circle.center + const Offset(0, 17),
        circle.topLeft + const Offset(1, 1),
        Offset(hit.left + 10, hit.bottom - 3),
      ];
      final rest = await _samplePixels(t, points);
      await _shot(t, 'editorial-rest');
      // Press the text, not just the circle. Entire row is the actual target;
      // highlight must still be confined to the arrow's real circular artwork.
      final down = await t.startGesture(Offset(hit.left + 12, hit.center.dy));
      await t.pump();
      await t.pump(const Duration(milliseconds: 90));
      expect(contact.contactColor.a, greaterThan(0));
      final held = await _samplePixels(t, points);
      expect(
        held[0].computeLuminance(),
        greaterThan(rest[0].computeLuminance()),
      );
      expect(held.sublist(1), rest.sublist(1));
      expect(t.getRect(_cta), hit);
      await _shot(t, 'editorial-entry-held');
      await down.cancel();
      await t.pumpAndSettle();
      expect(_welcome, findsOneWidget);
      expect(contact.contactColor.a, 0);
      expect(await _samplePixels(t, points), rest);
      await t.tap(_theme);
      await t.pumpAndSettle();
      expect(a.isDark, isTrue);
      expect(await _samplePixels(t, const [Offset(3, 140), Offset(393, 820)]), [
        black,
        black,
      ]);
      final themeContact = _contact(t, _theme);
      expect(themeContact.feedbackRect.size, const Size.square(40));
      final themeDown = await t.startGesture(t.getCenter(_theme));
      await t.pump();
      await t.pump(const Duration(milliseconds: 90));
      expect(themeContact.contactColor.a, greaterThan(0));
      await _shot(t, 'editorial-theme-held-dark');
      await themeDown.cancel();
      await t.pumpAndSettle();
      expect(a.isDark, isTrue);
      expect(themeContact.contactColor.a, 0);
      // Actual reduced-motion toggle snaps contact, with the same visual shape.
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(
            disableAnimations: true,
            reduceMotion: true,
          );
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.pump();
      final reducedDown = await t.startGesture(t.getCenter(_theme));
      await t.pump();
      expect(themeContact.contactScale, 1);
      expect(themeContact.contactColor.a, greaterThan(0));
      await reducedDown.cancel();
      await t.pump();
      expect(themeContact.contactColor.a, 0);
      expect(a.isDark, isTrue);
      await t.tap(_cta);
      await t.pumpAndSettle();
      expect(find.byType(CampusSignInPage), findsOneWidget);
      await _finish(t);
    },
  );
}

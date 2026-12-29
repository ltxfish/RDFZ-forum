// ignore_for_file: invalid_use_of_visible_for_testing_member
// Real app, with local persistence and Android platform events simulated.
// Virtual 24fps raster samples are not physical device timing.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/onboarding/campus_welcome.dart';
import 'package:tweaxy/onboarding/campus_sign_in.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/splash/splash_reveal.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/surface_chrome.dart';
import 'package:tweaxy/widgets/motion/theme_reveal.dart';
import 'advanced_test_support.dart';

Finder get splash => find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is SplashRevealPainter,
);
SplashRevealPainter painter(WidgetTester t) =>
    t.widget<CustomPaint>(splash).painter! as SplashRevealPainter;
ThemeRevealHostState host(WidgetTester t) =>
    t.state<ThemeRevealHostState>(find.byType(ThemeRevealHost));

class Capture {
  Capture(this.t, this.key, this.name);
  final WidgetTester t;
  final GlobalKey key;
  final String name;
  int n = 0;
  final markers = <String, int>{};
  void mark(String s) => markers[s] = n;
  Future<void> frames(int count) async {
    final folder = Platform.environment['GLOBAL_MOTION_FRAMES'];
    for (int i = 0; i < count; i++) {
      await t.pump(const Duration(microseconds: 41667));
      expect(t.takeException(), isNull);
      if (folder != null)
        await t.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final im = await b.toImage(pixelRatio: 1.5);
          try {
            final png = (await im.toByteData(format: ui.ImageByteFormat.png))!;
            final file = File(
              '$folder/$name/f${n.toString().padLeft(4, '0')}.png',
            );
            file.parent.createSync(recursive: true);
            file.writeAsBytesSync(
              png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
            );
          } finally {
            im.dispose();
          }
        });
      n++;
    }
  }

  void finish() {
    final folder = Platform.environment['GLOBAL_MOTION_FRAMES'];
    if (folder != null) {
      final f = File('$folder/$name/timeline.txt');
      f.parent.createSync(recursive: true);
      f.writeAsStringSync('$n engine frames; $markers');
    }
    print('$name: $n frames, virtual 24fps; $markers');
  }
}

void install(WidgetTester t, {Completer<String?>? delay}) {
  const c = MethodChannel('campus.local');
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  m.setMockMethodCallHandler(c, (call) async {
    if (call.method == 'read')
      return delay == null
          ? '{"schema":1,"saved":["s1"],"replies":[]}'
          : delay.future;
    return null;
  });
  addTearDown(() => m.setMockMethodCallHandler(c, null));
}

Future<void> viewport(WidgetTester t) async {
  advancedViewport(t);
  t.view.systemGestureInsets = const FakeViewPadding(left: 34, right: 34);
  await advancedCjk(t);
}

Future<void> settle(WidgetTester t) async {
  await qaSettle(t);
  await t.runAsync(() async {
    for (final e in find.byType(Image).evaluate().toList()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await t.pump();
  await t.pump();
}

Future<void> teardown(
  WidgetTester t,
  ForumStore s,
  AppearanceController a,
) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump();
  a.dispose();
  s.dispose();
}

Future<Object?> back(String method, [Map<String, Object?>? args]) async {
  final codec = const StandardMethodCodec();
  ByteData? reply;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        'flutter/backgesture',
        codec.encodeMethodCall(MethodCall(method, args)),
        (data) => reply = data,
      );
  return reply == null ? null : codec.decodeEnvelope(reply!);
}

Map<String, Object?> event(double p, {int edge = 0}) => {
  'touchOffset': <double>[edge == 0 ? 4 : 392, 300],
  'progress': p,
  'swipeEdge': edge,
};
List<SystemUiOverlayStyle> chrome() => find
    .descendant(
      of: find.byType(MotionSystemBars).last,
      matching: find.byWidgetPredicate(
        (w) => w is AnnotatedRegion<SystemUiOverlayStyle>,
      ),
    )
    .evaluate()
    .map((e) => (e.widget as AnnotatedRegion<SystemUiOverlayStyle>).value)
    .toList();

void main() {
  testWidgets(
    'tap skips held native cover and real pending load remains recoverable',
    (t) async {
      await viewport(t);
      final delay = Completer<String?>();
      install(t, delay: delay);
      final s = ForumStore();
      unawaited(s.load());
      final a = AppearanceController.memory(initialDark: false);
      await t.pumpWidget(ForumApp(store: s, appearance: a, nativeLaunch: true));
      expect(splash, findsOneWidget);
      await t.tapAt(const Offset(198, 440));
      await t.pump();
      expect(splash, findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      delay.complete('{}');
      await t.pump();
      await settle(t);
      expect(splash, findsNothing);
      expect(find.byType(HomeShell), findsOneWidget);
      await teardown(t, s, a);
    },
  );

  testWidgets('live external texture is not captured as a black theme mask', (
    t,
  ) async {
    final dark = ValueNotifier(false);
    addTearDown(dark.dispose);
    await t.pumpWidget(
      ValueListenableBuilder<bool>(
        valueListenable: dark,
        builder: (context, value, _) => MaterialApp(
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          themeMode: value ? ThemeMode.dark : ThemeMode.light,
          themeAnimationDuration: Duration.zero,
          builder: (c, child) => ThemeRevealHost(child: child!),
          home: Scaffold(
            body: Column(
              children: [
                const SizedBox(
                  width: 180,
                  height: 180,
                  child: Texture(textureId: 1),
                ),
                Builder(
                  builder: (context) => TextButton(
                    onPressed: () => ThemeRevealHost.toggle(
                      context,
                      currentDark: dark.value,
                      apply: (v) => dark.value = v,
                    ),
                    child: const Text('外观'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('外观'));
    await t.pump();
    await t.pump();
    expect(dark.value, isTrue);
    expect(host(t).hasReveal, isFalse);
    expect(find.byType(Texture), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'black native-matching first frame joins saved ${dark ? 'dark' : 'light'} home after actual data readiness',
      (t) async {
        await viewport(t);
        final delay = Completer<String?>();
        install(t, delay: delay);
        final s = ForumStore();
        unawaited(s.load());
        final a = AppearanceController.memory(initialDark: dark);
        final key = GlobalKey();
        final video = Capture(t, key, dark ? 'launch-dark' : 'launch-light');
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: ForumApp(store: s, appearance: a, nativeLaunch: true),
          ),
        );
        final first = await advancedShot(
          t,
          key,
          name: 'launch-${dark ? 'dark' : 'light'}-00-first',
        );
        expect(first.at(const Offset(4, 100)), Colors.black);
        expect(first.at(const Offset(380, 780)), Colors.black);
        expect(chrome().first.statusBarIconBrightness, Brightness.light);
        video.mark('actual data pending');
        await video.frames(8);
        expect(painter(t).animation!.value, 0);
        delay.complete('{"schema":1,"saved":["s1"],"replies":[]}');
        await t.pump();
        await t.pump();
        video.mark('real destination now ready');
        await video.frames(5);
        expect(s.loaded, isTrue);
        expect(painter(t).destination?.call(), isNotNull);
        await advancedShot(
          t,
          key,
          name: 'launch-${dark ? 'dark' : 'light'}-01-dock',
        );
        expect(find.byType(HomeShell), findsOneWidget);
        await video.frames(12);
        await settle(t);
        expect(splash, findsNothing);
        video.mark('live loaded home');
        await video.frames(6);
        await advancedShot(
          t,
          key,
          name: 'launch-${dark ? 'dark' : 'light'}-02-home',
        );
        video.finish();
        await teardown(t, s, a);
      },
    );
  }
  testWidgets(
    'welcome docks to exact logo; physical pill and mark track finger, theme reverses, skip does not replay',
    (t) async {
      await viewport(t);
      install(t);
      final s = ForumStore();
      await t.runAsync(s.load);
      final a = AppearanceController.memory(
        initialDark: true,
        welcomePending: true,
      );
      final key = GlobalKey();
      final video = Capture(t, key, 'welcome');
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ForumApp(store: s, appearance: a, nativeLaunch: true),
        ),
      );
      video.mark('first run native join');
      await video.frames(5);
      final dock = painter(t).destination?.call();
      expect(dock, isNotNull);
      await video.frames(12);
      await settle(t);
      expect(splash, findsNothing);
      expectSameRect(
        dock!,
        t.getRect(find.byKey(const Key('welcome-glyph'))),
        tolerance: 1,
      );
      final f = find.byKey(const ValueKey('welcome-indicator-0')),
          g = find.byKey(const ValueKey('welcome-indicator-1'));
      final finger = await t.startGesture(const Offset(325, 415));
      video.mark('finger halfway and cancellation');
      for (var i = 0; i < 7; i++) {
        await finger.moveBy(const Offset(-16, 0));
        await video.frames(1);
      }
      expect(t.getSize(f).width, inExclusiveRange(6, 18));
      expect(t.getSize(g).width, inExclusiveRange(6, 18));
      for (var i = 0; i < 7; i++) {
        await finger.moveBy(const Offset(16, 0));
        await video.frames(1);
      }
      await finger.up();
      await settle(t);
      expect(t.getSize(f).width, closeTo(18, .2));
      final button = find.byKey(const Key('welcome-theme'));
      video.mark('anchored theme');
      await t.tap(button);
      await video.frames(4);
      expect(a.isDark, isFalse);
      expect(host(t).hasReveal, isTrue);
      final before = host(t).revealProgress, origin = host(t).revealOrigin;
      // Dark -> light must enter from the tap too, not the distant edges.
      final mixed = await advancedShot(t, key, name: 'welcome-light-from-tap');
      expect(mixed.lumaOf(origin + const Offset(34, 14)), greaterThan(.6));
      expect(mixed.lumaOf(const Offset(390, 820)), lessThan(.2));
      video.mark('reverse theme at same origin');
      await t.tap(button);
      await t.pump();
      expect(host(t).revealOrigin, origin);
      expect(host(t).revealProgress, closeTo(before, .09));
      await video.frames(12);
      await settle(t);
      expect(a.isDark, isTrue);
      expect(host(t).hasReveal, isFalse);
      video.mark('skip without repeated startup');
      await t.tap(find.byKey(const Key('welcome-skip')));
      await settle(t);
      expect(find.byType(CampusWelcome), findsNothing);
      expect(find.byType(CampusSignInPage), findsOneWidget);
      expect(find.byType(HomeShell), findsNothing);
      expect(a.welcomePending, isTrue);
      expect(splash, findsNothing);
      final local = find.byKey(const ValueKey('campus-sign-in-local'));
      await t.ensureVisible(local);
      expect(local.hitTestable(), findsOneWidget);
      await t.tap(local);
      await settle(t);
      await video.frames(6);
      expect(find.byType(CampusSignInPage), findsNothing);
      expect(splash, findsNothing);
      expect(find.byType(HomeShell), findsOneWidget);
      video.finish();
      await teardown(t, s, a);
    },
  );
  testWidgets(
    'real drawer route accepts in-flight predictive takeover; theme and system chrome match same reveal; commit and cancel',
    (t) async {
      await viewport(t);
      install(t);
      final s = ForumStore();
      await t.runAsync(s.load);
      final a = AppearanceController.memory(initialDark: false);
      final key = GlobalKey();
      final video = Capture(t, key, 'navigation-theme');
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ForumApp(store: s, appearance: a, nativeLaunch: true),
        ),
      );
      await settle(t);
      await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
      await settle(t);
      video.mark('actual settings route push');
      await t.tap(find.text('设置').hitTestable().first);
      await video.frames(3);
      final page = find.byType(SettingsPrivacyPage);
      final r = ModalRoute.of(t.element(page))!;
      expect(r.animation!.value, inExclusiveRange(0, 1));
      final x = t.getTopLeft(page).dx;
      video.mark('predictive takes over incoming motion');
      expect(await back('startBackGesture', event(0)), true);
      await t.pump();
      expect(t.getTopLeft(page).dx, closeTo(x, 1));
      for (final p in [.12, .25, .42]) {
        await back('updateBackGestureProgress', event(p));
        await video.frames(1);
      }
      expect(t.getTopLeft(page).dx, greaterThan(x));
      await back('cancelBackGesture');
      await video.frames(12);
      await settle(t);
      expect(t.getTopLeft(page).dx, closeTo(0, 1));
      await t.tap(
        find.byKey(const Key('appearance-custom-entry')).hitTestable(),
      );
      await settle(t);
      final appearancePage = find.byType(AppearanceSettingsPage);
      expect(appearancePage, findsOneWidget);
      final darkMode = find.byKey(const Key('appearance-mode-dark'));
      final lightMode = find.byKey(const Key('appearance-mode-light'));
      expect(darkMode.hitTestable(), findsOneWidget);
      video.mark('unified appearance, select dark reveal');
      await t.tap(darkMode.hitTestable());
      await video.frames(4);
      final h = host(t);
      expect(a.isDark, isTrue);
      expect(h.hasReveal, isTrue);
      final darkTop =
          (h.revealOrigin - const Offset(198, 12)).distance <=
          revealRadius(const Size(396, 880), h.revealOrigin) * h.revealProgress;
      expect(
        chrome().first.statusBarIconBrightness,
        darkTop ? Brightness.light : Brightness.dark,
      );
      final p = h.revealProgress, o = h.revealOrigin;
      video.mark('reverse by selecting light in the same panel');
      await t.tap(lightMode.hitTestable());
      await t.pump();
      expect(h.revealOrigin, o);
      expect(h.revealProgress, closeTo(p, .09));
      await video.frames(2);
      expect(a.isDark, isFalse);
      video.mark('real scroll takes priority');
      await t.dragFrom(const Offset(160, 490), const Offset(0, -90));
      await settle(t);
      expect(h.hasReveal, isFalse);
      await t.ensureVisible(darkMode);
      await settle(t);
      await t.tap(darkMode.hitTestable());
      await video.frames(3);
      expect(h.hasReveal, isTrue);
      video.mark('real back channel cancels frozen decoration');
      expect(await back('startBackGesture', event(0)), true);
      await t.pump();
      expect(h.hasReveal, isFalse);
      for (final p in [.1, .2, .4, .52]) {
        await back('updateBackGestureProgress', event(p));
        await video.frames(1);
      }
      expect(t.getTopLeft(appearancePage).dx, closeTo(396 * .52, 3));
      await advancedShot(t, key, name: 'prediction-held');
      final at = t.getTopLeft(appearancePage).dx;
      await back('cancelBackGesture');
      await t.pump();
      expect(t.getTopLeft(appearancePage).dx, closeTo(at, 1));
      await settle(t);
      expect(t.getTopLeft(appearancePage).dx, closeTo(0, 1));
      video.mark('second gesture commits');
      expect(await back('startBackGesture', event(0, edge: 1)), true);
      for (final p in [.12, .26, .40, .55, .72, .88]) {
        await back('updateBackGestureProgress', event(p, edge: 1));
        await video.frames(1);
      }
      await back('commitBackGesture');
      await video.frames(10);
      await settle(t);
      expect(appearancePage, findsNothing);
      expect(page, findsOneWidget);
      video.finish();
      await teardown(t, s, a);
    },
  );
}

import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/widgets/motion/theme_reveal.dart';

class _ThemeProbe extends StatelessWidget {
  const _ThemeProbe({required this.dark, this.reduced = false});
  final ValueNotifier<bool> dark;
  final bool reduced;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: dark,
    builder: (c, value, _) => MaterialApp(
      theme: ThemeData.light().copyWith(scaffoldBackgroundColor: Colors.white),
      darkTheme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: Colors.black,
      ),
      themeMode: value ? ThemeMode.dark : ThemeMode.light,
      themeAnimationDuration: Duration.zero,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: ThemeRevealHost(child: child!),
      ),
      home: Scaffold(
        body: Stack(
          children: [
            const Positioned(
              left: 24,
              right: 24,
              top: 360,
              child: TextField(key: Key('draft')),
            ),
            Positioned(
              top: 24,
              right: 24,
              child: Builder(
                builder: (context) => IconButton(
                  key: const Key('theme-button'),
                  onPressed: () => ThemeRevealHost.toggle(
                    context,
                    currentDark: dark.value,
                    apply: (v) => dark.value = v,
                  ),
                  icon: const Icon(Icons.dark_mode),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<Color> _pixel(WidgetTester t, GlobalKey key, Offset position) async {
  final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await t.runAsync(() async {
    final shot = await b.toImage(pixelRatio: 1);
    final data = await shot.toByteData(format: ui.ImageByteFormat.rawRgba);
    final at = (position.dy.toInt() * shot.width + position.dx.toInt()) * 4;
    final c = Color.fromARGB(
      data!.getUint8(at + 3),
      data.getUint8(at),
      data.getUint8(at + 1),
      data.getUint8(at + 2),
    );
    shot.dispose();
    return c;
  });
  return bytes!;
}

void main() {
  testWidgets(
    'real theme circular reveal uses actual button anchor, reverses with same geometry and keeps draft',
    (t) async {
      t.view.physicalSize = const Size(400, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final root = GlobalKey();
      final dark = ValueNotifier(false);
      addTearDown(dark.dispose);
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: _ThemeProbe(dark: dark),
        ),
      );
      await t.enterText(find.byKey(const Key('draft')), 'retained');
      t.testTextInput.hide();
      await t.pumpAndSettle();
      final editor = t.element(find.byType(TextField));
      final button = find.byKey(const Key('theme-button'));
      final anchor = t.getCenter(button);
      final host = t.state<ThemeRevealHostState>(find.byType(ThemeRevealHost));
      await t.tap(button);
      await t.pump();
      await t.pump();
      expect(dark.value, isTrue);
      expect(host.hasReveal, isTrue);
      expect(host.revealOrigin, anchor);
      await t.pump(const Duration(milliseconds: 170));
      final p = host.revealProgress;
      expect(p, greaterThan(.15));
      expect(p, lessThan(.85));
      expect(await _pixel(t, root, const Offset(340, 100)), Colors.black);
      expect(await _pixel(t, root, const Offset(20, 750)), Colors.white);
      await t.tap(button);
      await t.pump();
      await t.pump();
      expect(dark.value, isFalse);
      expect(host.hasReveal, isTrue);
      expect(host.revealProgress, closeTo(p, .05));
      expect(host.revealOrigin, anchor);
      expect(await _pixel(t, root, const Offset(340, 100)), Colors.black);
      expect(await _pixel(t, root, const Offset(20, 750)), Colors.white);
      await t.pumpAndSettle();
      expect(host.hasReveal, isFalse);
      expect(
        find.byKey(const ValueKey('forum-theme-reveal-overlay')),
        findsNothing,
      );
      expect(t.element(find.byType(TextField)), same(editor));
      expect(find.text('retained'), findsOneWidget);
      expect(await _pixel(t, root, const Offset(340, 100)), Colors.white);
    },
  );

  testWidgets(
    'reduced motion applies actual appearance in the very next frame without capturing old surface',
    (t) async {
      final dark = ValueNotifier(false);
      addTearDown(dark.dispose);
      await t.pumpWidget(_ThemeProbe(dark: dark, reduced: true));
      await t.tap(find.byKey(const Key('theme-button')));
      await t.pump();
      expect(dark.value, isTrue);
      expect(
        t.state<ThemeRevealHostState>(find.byType(ThemeRevealHost)).hasReveal,
        isFalse,
      );
      expect(
        Theme.of(t.element(find.byType(TextField))).brightness,
        Brightness.dark,
      );
      await t.tap(find.byKey(const Key('theme-button')));
      await t.pump();
      expect(dark.value, isFalse);
      expect(
        Theme.of(t.element(find.byType(TextField))).brightness,
        Brightness.light,
      );
    },
  );

  testWidgets(
    'disposing an active reveal does not leak a ticker or retain the captured image',
    (t) async {
      final dark = ValueNotifier(false);
      addTearDown(dark.dispose);
      await t.pumpWidget(_ThemeProbe(dark: dark));
      await t.tap(find.byKey(const Key('theme-button')));
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(
        t.state<ThemeRevealHostState>(find.byType(ThemeRevealHost)).hasReveal,
        isTrue,
      );
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
}

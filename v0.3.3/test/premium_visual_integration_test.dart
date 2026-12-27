import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/splash/splash_reveal.dart';
import 'package:tweaxy/widgets/post_tile.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a completed dock painter keeps the mark through the handoff frame', () {
    const target = Rect.fromLTWH(184, 40, 28, 20.34);
    const viewport = Size(396, 880);
    final elapsed = SplashTiming.total.inMicroseconds.toDouble();
    final cover = SplashRevealPainter(
      elapsed: elapsed,
      destination: () => target,
    );
    expect(
      (Canvas canvas) => cover.paint(canvas, viewport),
      paints..path(color: Colors.white),
    );
    final fallback = SplashRevealPainter(elapsed: elapsed);
    expect((Canvas canvas) => fallback.paint(canvas, viewport), paintsNothing);
  });

  testWidgets('real app gates feed controls throughout the spatial reveal', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(396, 880);
    addTearDown(tester.view.reset);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('campus.local');
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final store = ForumStore(channel: channel);
    await store.load();
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(ForumApp(store: store));
    await tester.pump();
    await tester.pump(SplashTiming.total ~/ 2);
    expect(tester.takeException(), isNull, reason: 'while splash animates');
    expect(find.bySemanticsLabel('人大附中论坛，跳过开屏'), findsOneWidget);
    expect(find.bySemanticsLabel('发帖'), findsNothing);
    final fab = find.byKey(const Key('nav-compose')).first;
    await tester.tapAt(tester.getCenter(fab));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'after splash skip');
    expect(find.byType(ComposeScreen), findsNothing);
    expect(find.bySemanticsLabel('人大附中论坛，跳过开屏'), findsNothing);
    await tester.tap(fab);
    await tester.pumpAndSettle();
    expect(find.byType(ComposeScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('narrow count labels keep their exact accessible values', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    var liked = false;
    final today = DateTime(2026, 12, 25);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: PostTile(
                data: PostTileData(
                  id: 'narrow-actions',
                  authorName: 'A',
                  handle: 'a',
                  text: '你好',
                  time: today,
                  replies: 1850,
                  likes: 123456789,
                  views: 98765,
                ),
                now: today,
                onLike: (value) => liked = value,
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final count = find.bySemanticsLabel('喜欢，123456789');
    expect(count, findsOneWidget);
    expect(find.byTooltip('喜欢，123456789'), findsOneWidget);
    await tester.tap(count);
    await tester.pumpAndSettle();
    expect(liked, isTrue);
    expect(find.bySemanticsLabel('喜欢，123456790'), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('switching on reduced motion stops an in-flight reveal once', (
    tester,
  ) async {
    final reduced = ValueNotifier(false);
    addTearDown(reduced.dispose);
    var finishes = 0;
    var taps = 0;
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => ValueListenableBuilder<bool>(
            valueListenable: reduced,
            builder: (context, value, _) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: value),
              child: SplashReveal(
                onFinished: () => finishes++,
                child: Scaffold(
                  body: Center(
                    child: TextButton(
                      focusNode: focus,
                      onPressed: () => taps++,
                      child: const Text('发帖'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(SplashTiming.total ~/ 2);
    focus.requestFocus();
    await tester.pump();
    expect(focus.hasFocus, isFalse);
    expect(finishes, 0);

    reduced.value = true;
    await tester.pump();
    expect(finishes, 1);
    expect(find.bySemanticsLabel('人大附中论坛，跳过开屏'), findsNothing);
    focus.requestFocus();
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    await tester.tap(find.text('发帖'));
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(finishes, 1);
  });
}

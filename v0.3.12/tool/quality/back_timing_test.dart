import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';

import 'advanced_test_support.dart';

Future<Object?> _send(String method, [double? p]) async {
  const codec = StandardMethodCodec();
  ByteData? reply;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        'flutter/backgesture',
        codec.encodeMethodCall(
          MethodCall(
            method,
            p == null
                ? null
                : {
                    'touchOffset': <double>[385, 290],
                    'progress': p,
                    'swipeEdge': 1,
                  },
          ),
        ),
        (data) => reply = data,
      );
  return reply == null ? null : codec.decodeEnvelope(reply!);
}

void main() {
  testWidgets('system back button duration and concurrently visible pages', (
    t,
  ) async {
    advancedViewport(t);
    final key = GlobalKey(), nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          navigatorKey: nav,
          theme: buildXTheme(brightness: Brightness.dark),
          home: const ColoredBox(color: Color(0xff00ff00)),
        ),
      ),
    );
    final route = ForumMaterialPageRoute<void>(
      builder: (_) => const ColoredBox(color: Color(0xffff0000)),
    );
    nav.currentState!.push(route);
    await t.pumpAndSettle();
    var done = false;
    route.completed.then((_) {
      done = true;
    });
    const codec = JSONMethodCodec();
    ByteData? response;
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          'flutter/navigation',
          codec.encodeMethodCall(const MethodCall('popRoute')),
          (v) => response = v,
        );
    expect(codec.decodeEnvelope(response!), true);
    await t.pump();
    var ms = 0, both = 0, samples = 0, neither = 0;
    while (!done && ms < 1000) {
      await t.pump(const Duration(milliseconds: 4));
      ms += 4;
      if (ms % 16 == 0 && !done) {
        final image = await advancedShot(t, key);
        var red = false, green = false;
        for (var i = 1; i < image.width - 1; i += 2) {
          final c = image.at(Offset(i.toDouble(), image.height / 2));
          red |= c.r > c.g + .03;
          green |= c.g > c.r + .03;
        }
        if (red && green) both++;
        if (!red && !green) neither++;
        samples++;
      }
    }
    expect(done, isTrue);
    expect(samples, greaterThan(0));
    expect(neither, 0);
    debugPrint(
      'BACK_SETTLE button=${ms}ms mixed=$both samples=$samples empty=$neither',
    );
    await t.pumpAndSettle();
  });
  testWidgets('back release on test clock', (t) async {
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        theme: buildXTheme(),
        home: const Scaffold(),
      ),
    );
    for (final p in [.05, .4, .85]) {
      final route = ForumMaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('detail')),
      );
      nav.currentState!.push(route);
      await t.pumpAndSettle();
      expect(await _send('startBackGesture', 0), true);
      await _send('updateBackGestureProgress', p);
      await t.pump();
      await _send('commitBackGesture');
      await t.pump();
      var ms = 0;
      while (nav.currentState!.userGestureInProgress && ms < 1000) {
        await t.pump(const Duration(milliseconds: 4));
        ms += 4;
      }
      debugPrint('BACK_SETTLE progress=$p time=${ms}ms');
      await t.pumpAndSettle();
      expect(nav.currentState!.canPop(), isFalse);
    }
  });
}

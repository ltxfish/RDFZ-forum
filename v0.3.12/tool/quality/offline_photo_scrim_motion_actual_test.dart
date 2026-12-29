// Real source/flight/end Hero geometry, not a fabricated design mock.
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
import 'advanced_test_support.dart';

Future<Object?> _back(String method, [Map<String, Object?>? args]) async {
  const codec = StandardMethodCodec();
  ByteData? reply;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        'flutter/backgesture',
        codec.encodeMethodCall(MethodCall(method, args)),
        (data) => reply = data,
      );
  return reply == null ? null : codec.decodeEnvelope(reply!);
}

Map<String, Object?> _event(double p) => {
  'touchOffset': <double>[5, 300],
  'progress': p,
  'swipeEdge': 0,
};

void main() {
  testWidgets(
    'actual Hero geometry and black scrim agree in push, predictive return and finger reversal',
    (t) async {
      advancedViewport(t);
      t.view.systemGestureInsets = const FakeViewPadding(left: 48, right: 48);
      await advancedCjk(t);
      const ch = MethodChannel('offline.photo.scrim.actual');
      final m =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(
        ch,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => m.setMockMethodCallHandler(ch, null));
      final store = ForumStore(channel: ch);
      await store.load();
      final root = GlobalKey();
      final prev = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(store: store),
          ),
        );
        await qaSettle(t);
        final source = find.byType(XPostImage).hitTestable().first;
        final photo = find.descendant(
          of: source,
          matching: find.byWidgetPredicate(
            (w) => w is RawImage && w.image != null,
          ),
        );
        for (int i = 0; i < 24 && photo.evaluate().isEmpty; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await t.pump(const Duration(milliseconds: 16));
        }
        expect(photo, findsWidgets);
        await qaSettle(t);
        final lower = find.descendant(of: source, matching: find.byType(Hero));
        final start = t.getRect(lower), original = t.element(source);
        final viewer = find.byType(XImageViewer, skipOffstage: false);
        final flight = find.byWidgetPredicate(
          (w) =>
              w is CustomPaint &&
              w.painter.runtimeType.toString() == '_FlightPainter',
        );
        final scrim = find.byKey(
          const Key('photo-viewer-scrim'),
          skipOffstage: false,
        );
        final observations =
            <({double raw, double alpha, double height, String phase})>[];
        await t.tap(source);
        for (int i = 0; i < 3 && viewer.evaluate().isEmpty; i++)
          await t.pump(Duration.zero);
        expect(viewer, findsOneWidget);
        final route = ModalRoute.of(t.element(viewer))!;
        void sample(String phase) {
          expect(flight, findsOneWidget);
          final height = t.getRect(flight).height;
          final alpha = t.widget<ColoredBox>(scrim).color.a;
          observations.add((
            raw: route.animation!.value,
            alpha: alpha,
            height: height,
            phase: phase,
          ));
        }

        for (int i = 1; i <= 18; i++) {
          await t.pump(const Duration(microseconds: 16667));
          if (i >= 3 && i <= 16 && flight.evaluate().isNotEmpty) {
            sample('push');
            await advancedShot(
              t,
              root,
              name: 'scrim-push-${i.toString().padLeft(2, '0')}',
            );
          }
        }
        await qaSettle(t);
        final destination = t.getRect(
          find.descendant(of: viewer, matching: find.byType(Hero)),
        );
        expect(destination.height, greaterThan(start.height));
        expect(await _back('startBackGesture', _event(0)), true);
        final progress = <double>[];
        for (final amount in [.12, .24, .36, .48, .56, .42, .24, .12]) {
          await _back('updateBackGestureProgress', _event(amount));
          await t.pump(const Duration(microseconds: 16667));
          sample('return');
          progress.add(observations.last.alpha);
          await advancedShot(
            t,
            root,
            name: 'scrim-return-${progress.length.toString().padLeft(2, '0')}',
          );
        }
        expect(progress[4], lessThan(progress[3]));
        expect(progress[6], greaterThan(progress[5]));
        await _back('cancelBackGesture');
        await qaSettle(t);
        expect(route.isCurrent, true);
        expect(route.animation!.value, 1);
        final before = Platform.environment['RDFZ_SCRIM_BEFORE'] == '1';
        double maxError(String phase) {
          var error = 0.0;
          for (final item in observations.where((s) => s.phase == phase)) {
            final geometry =
                ((item.height - start.height) /
                        (destination.height - start.height))
                    .clamp(0.0, 1.0);
            final e = (item.alpha - geometry).abs();
            if (e > error) error = e;
            debugPrint(
              '${item.phase} raw=${item.raw.toStringAsFixed(3)} actualHero=${geometry.toStringAsFixed(3)} scrim=${item.alpha.toStringAsFixed(3)}',
            );
          }
          return error;
        }

        final pushError = maxError('push'), returnError = maxError('return');
        expect(
          observations.where((s) => s.phase == 'push').length,
          greaterThan(6),
        );
        expect(observations.where((s) => s.phase == 'return').length, 8);
        debugPrint(
          'Real Hero / scrim mismatch max push=$pushError return=$returnError',
        );
        if (before) {
          expect(pushError, greaterThan(.12));
          expect(returnError, greaterThan(.12));
        } else {
          expect(pushError, lessThan(.045));
          expect(returnError, lessThan(.045));
        }
        await t.tap(find.byTooltip('关闭'));
        await qaSettle(t);
        expect(viewer, findsNothing);
        expect(t.element(source), same(original));
        expectSameRect(start, t.getRect(lower));
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        debugDefaultTargetPlatformOverride = prev;
        store.dispose();
      }
    },
  );
}

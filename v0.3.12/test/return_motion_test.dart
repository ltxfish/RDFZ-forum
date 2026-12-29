import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import '../tool/quality/advanced_test_support.dart';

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
  test('one real page per sample at 60, 90, 120 and 144Hz', () {
    for (final rate in [60, 90, 120, 144]) {
      double lastRight = 0, lastLeft = -.141;
      bool returned = false;
      for (int i = 0; i <= rate; i++) {
        final p = 1 - i / rate;
        final top = PageReturnMotion.pose(p, 0),
            bottom = PageReturnMotion.pose(1, p);
        expect(top.visible != bottom.visible, isTrue);
        final pose = top.visible ? top : bottom;
        expect(pose.shade, inInclusiveRange(0.0, .941));
        expect(pose.shift.abs(), lessThanOrEqualTo(.1401));
        if (top.visible) {
          expect(returned, isFalse);
          expect(top.shift, greaterThanOrEqualTo(lastRight));
          lastRight = top.shift;
        } else {
          returned = true;
          expect(bottom.shift, greaterThanOrEqualTo(lastLeft));
          lastLeft = bottom.shift;
        }
      }
      expect(returned, isTrue);
      expect(lastLeft, 0);
    }
  });

  for (final brightness in [Brightness.dark, Brightness.light]) {
    testWidgets(
      'toolbar and Android button have matching live pixels, no extra content builds $brightness',
      (t) async {
        advancedViewport(t);
        final key = GlobalKey(), nav = GlobalKey<NavigatorState>();
        var sourceBuilds = 0, detailBuilds = 0;
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              navigatorKey: nav,
              theme: buildXTheme(brightness: brightness),
              home: Builder(
                builder: (_) {
                  sourceBuilds++;
                  return const ColoredBox(color: Color(0xFF00AA00));
                },
              ),
            ),
          ),
        );
        double? toolbarDx;
        int? toolbarA, toolbarB;
        for (final system in [false, true]) {
          final route = ForumMaterialPageRoute<void>(
            builder: (c) {
              detailBuilds++;
              return const Scaffold(
                backgroundColor: Color(0xFFFF0000),
                body: SafeArea(child: BackButton()),
              );
            },
          );
          nav.currentState!.push(route);
          await t.pumpAndSettle();
          final from = sourceBuilds, to = detailBuilds;
          if (system) {
            expect(await _sendButton(), false);
            await _send('commitBackGesture');
          } else {
            await t.tap(find.byType(BackButton));
          }
          await t.pump();
          expect(route.animation!.status, AnimationStatus.reverse);
          // The earlier 48/130ms checkpoints expressed phases of a
          // 220ms route, not a required delay. Preserve the exact spatial
          // contract at those normalized phases for either actual clock.
          final budget = route.reverseTransitionDuration;
          Duration phase(int originalMs) => Duration(
            microseconds: (budget.inMicroseconds * originalMs / 220).round(),
          );
          final firstPhase = phase(48);
          final secondPhase = phase(130);
          await t.pump(firstPhase);
          final dx = t.getTopLeft(find.byType(BackButton)).dx;
          expect(dx, inInclusiveRange(24.0, 29.0));
          final a = (await advancedShot(t, key)).at(const Offset(180, 400));
          expect(a.r, greaterThan(a.g + .20));
          expect(a.g, closeTo(a.b, .01));
          await t.pump(secondPhase - firstPhase);
          final b = (await advancedShot(t, key)).at(const Offset(180, 400));
          expect(b.g, greaterThan(b.r + .05));
          expect(b.r, closeTo(b.b, .01));
          if (system) {
            expect(dx, closeTo(toolbarDx!, .001));
            expect(a.toARGB32(), toolbarA);
            expect(b.toARGB32(), toolbarB);
          } else {
            toolbarDx = dx;
            toolbarA = a.toARGB32();
            toolbarB = b.toARGB32();
          }
          // Observe real route removal at its true shorter budget, with the
          // same original 6ms post-clock allowance, not the old 226ms pause.
          await t.pump(budget + const Duration(milliseconds: 6) - secondPhase);
          await t.pump();
          expect(find.byType(BackButton), findsNothing);
          expect(detailBuilds, to);
          expect(sourceBuilds, from);
          expect(nav.currentState!.canPop(), isFalse);
          await t.pumpAndSettle();
        }
      },
    );
  }

  testWidgets(
    'predictive commit completes within button budget and cancel keeps route',
    (t) async {
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: buildXTheme(),
          home: const Scaffold(),
        ),
      );
      for (final p in [.05, .4, .85, 1.0]) {
        final route = ForumMaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('detail')),
        );
        nav.currentState!.push(route);
        await t.pumpAndSettle();
        for (final cancel in [true, false]) {
          expect(await _send('startBackGesture', 0), true);
          await _send('updateBackGestureProgress', p);
          await t.pump();
          final before = t.getTopLeft(find.text('detail'));
          await _send(cancel ? 'cancelBackGesture' : 'commitBackGesture');
          await t.pump();
          expect(t.getTopLeft(find.text('detail')), before);
          await t.pump(Duration(milliseconds: cancel ? 180 : 224));
          await t.pump();
          expect(nav.currentState!.userGestureInProgress, isFalse);
          expect(nav.currentState!.canPop(), cancel);
          expect(find.text('detail'), cancel ? findsOneWidget : findsNothing);
        }
      }
    },
  );

  testWidgets('rapid Back on a stacked route returns to the same root', (
    t,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        theme: buildXTheme(),
        home: const Scaffold(body: Text('root')),
      ),
    );
    final root = t.element(find.text('root'));
    for (final page in ['detail', 'next']) {
      nav.currentState!.push(
        ForumMaterialPageRoute<void>(
          builder: (_) => Scaffold(body: Text(page)),
        ),
      );
      await t.pumpAndSettle();
    }
    await t.binding.handlePopRoute();
    await t.pump();
    await t.pump(const Duration(milliseconds: 56));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(t.element(find.text('root')), same(root));
    expect(nav.currentState!.userGestureInProgress, isFalse);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'reactivate only dirty retained data and do not lose hidden changes',
    (t) async {
      const channel = MethodChannel('test.back.retained');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel);
      addTearDown(store.dispose);
      await store.load();
      var builds = 0;
      final body = Builder(
        builder: (c) {
          builds++;
          ForumScope.of(c);
          return const SizedBox();
        },
      );
      Future<void> show(bool active) => t.pumpWidget(
        RetainedForumScope(store: store, active: active, child: body),
      );
      await show(true);
      await show(false);
      await show(true);
      expect(builds, 1);
      await show(false);
      store.addPost('已更新', board: '本班级');
      await t.pump();
      expect(builds, 1);
      await show(true);
      expect(builds, 2);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}

Future<Object?> _sendButton() async {
  const codec = StandardMethodCodec();
  ByteData? reply;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        'flutter/backgesture',
        codec.encodeMethodCall(
          const MethodCall('startBackGesture', {
            'progress': 0.0,
            'touchOffset': null,
            'swipeEdge': 0,
          }),
        ),
        (data) => reply = data,
      );
  return codec.decodeEnvelope(reply!);
}

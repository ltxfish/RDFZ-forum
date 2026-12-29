import 'dart:io';
import 'package:tweaxy/settings/frame_sampling.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/media/controlled_gif.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import '../tool/quality/offline0312_native_predictive_card_actual_test.dart'
    show nativeBack;

void main() {
  testWidgets(
    'a manual frame sample survives navigation and stops on deadline or lifecycle change',
    (t) async {
      const host = MaterialApp(home: Scaffold(body: FrameSampling()));
      await t.pumpWidget(host);
      await t.tap(find.text('采样 12 秒'));
      await t.pump();
      expect(find.text('取消采样'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 14));
      await t.pumpWidget(host);
      expect(find.text('采样 12 秒'), findsOneWidget);
      await t.tap(find.text('采样 12 秒'));
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump();
      expect(find.textContaining('已取消本次采样'), findsOneWidget);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
    },
  );

  for (final hz in [60, 120]) {
    testWidgets(
      'Android back at $hz Hz filters only sparse high-rate samples and cancels cleanly',
      (t) async {
        final dt = Duration(microseconds: (1000000 / hz).round());
        t.view.display.refreshRate = hz.toDouble();
        addTearDown(t.view.display.resetRefreshRate);
        t.view.systemGestureInsets = const FakeViewPadding(left: 44, right: 44);
        addTearDown(t.view.resetSystemGestureInsets);
        final prefs = AppearanceController.memory()
          ..setMotion(MotionStyle.vivid);
        addTearDown(prefs.dispose);
        final nav = GlobalKey<NavigatorState>();
        await t.pumpWidget(
          AppearanceScope(
            controller: prefs,
            child: MaterialApp(
              navigatorKey: nav,
              theme: buildXTheme().copyWith(platform: TargetPlatform.android),
              home: const Scaffold(body: Text('underlay')),
            ),
          ),
        );
        final page = ForumMaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('top')),
        );
        nav.currentState!.push(page);
        await t.pumpAndSettle();
        double position() => page.animation!.value;
        double target(double p) => 1 - ForumNativeCardMotion.preview(p);
        Future<void> move(double p) async {
          await nativeBack(t, 'updateBackGestureProgress', progress: p);
          await t.pump(dt);
        }

        await nativeBack(t, 'startBackGesture', progress: 0);
        await move(.12);
        expect(position(), closeTo(target(.12), .0001));
        await t.pump(dt);
        await move(.62);
        if (hz == 120) {
          expect(position(), lessThan(target(.12)));
          expect(position(), greaterThan(target(.62)));
        } else {
          expect(position(), closeTo(target(.62), .0001));
        }
        await t.pump(dt);
        expect(position(), closeTo(target(.62), .0001));
        await move(.74);
        await move(.51);
        expect(
          position(),
          closeTo(target(.51), .0001),
          reason: 'fresh reverse sample wins',
        );
        await t.pump(dt);
        await move(.9);
        final released = position();
        await nativeBack(t, 'cancelBackGesture');
        await t.pump(dt);
        expect(position(), greaterThanOrEqualTo(released - .0001));
        await t.pumpAndSettle();
        expect(position(), 1);
        expect(find.text('top'), findsOneWidget);
        expect(t.binding.transientCallbackCount, 0);
      },
    );
  }

  testWidgets(
    'quick tab revisit keeps authorized frame, expiry and revocation drop it',
    (t) async {
      await MediaPlaybackPreferences.setDataSaver(false);
      final visible = ValueNotifier(true), legal = ValueNotifier(true);
      addTearDown(visible.dispose);
      addTearDown(legal.dispose);
      final gif = File('test/fixtures/v4_media/photo-1.img').absolute.path;
      final pixels = find.descendant(
        of: find.byType(ControlledGifPhoto),
        matching: find.byType(RawImage),
      );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: visible,
              builder: (_, on, child) => TickerMode(enabled: on, child: child!),
              child: SizedBox(
                width: 220,
                height: 180,
                child: ControlledGifPhoto(
                  source: gif,
                  asset: false,
                  fit: BoxFit.cover,
                  decodeSize: (w, h) => ui.TargetImageSize(width: w, height: h),
                  fallback: const SizedBox.shrink(),
                  showControls: false,
                  retainAuthorizedFrameWhileCovered: true,
                  authorization: legal,
                  allowed: () => legal.value,
                ),
              ),
            ),
          ),
        ),
      );
      Future<ui.Image> first() async {
        for (var i = 0; i < 30 && pixels.evaluate().isEmpty; i++) {
          await t.pump(const Duration(milliseconds: 50));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        return t.widget<RawImage>(pixels).image!;
      }

      final frame = await first();
      visible.value = false;
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      expect(t.widget<RawImage>(pixels).image, same(frame));
      visible.value = true;
      await t.pump();
      expect(t.widget<RawImage>(pixels).image, same(frame));
      visible.value = false;
      await t.pump();
      await t.pump(const Duration(milliseconds: 2100));
      expect(pixels, findsNothing);
      expect(frame.debugDisposed, isTrue);
      visible.value = true;
      await t.pump();
      final resumed = await first();
      visible.value = false;
      await t.pump();
      legal.value = false;
      await t.pump();
      expect(pixels, findsNothing);
      expect(resumed.debugDisposed, isTrue);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}

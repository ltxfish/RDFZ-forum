import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'offline0312_native_predictive_card_actual_test.dart' show nativeBack;

// A reproducible event trace. These are framework counts, never GPU timings.
void main() {
  const dt = Duration(microseconds: 8333);
  testWidgets('profile: replay six taps from the clip at 120 Hz', (t) async {
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(792, 1760);
    t.view.display.refreshRate = 120;
    addTearDown(t.view.reset);
    addTearDown(t.view.display.resetRefreshRate);
    final prefs = AppearanceController.memory()..setMotion(MotionStyle.vivid);
    addTearDown(prefs.dispose);
    await t.pumpWidget(
      AppearanceScope(
        controller: prefs,
        child: MaterialApp(
          theme: buildXTheme(),
          home: const Scaffold(body: XProfilePage()),
        ),
      ),
    );
    await t.pumpAndSettle();
    final oldBuild = debugOnRebuildDirtyWidget, oldPaint = debugOnProfilePaint;
    var builds = 0, paints = 0, peak = 0, previous = 0;
    debugOnRebuildDirtyWidget = (el, f) {
      builds++;
      oldBuild?.call(el, f);
    };
    debugOnProfilePaint = (obj) {
      paints++;
      oldPaint?.call(obj);
    };
    Future<void> tick(int n) async {
      for (int i = 0; i < n; i++) {
        await t.pump(dt);
        if (builds - previous > peak) peak = builds - previous;
        previous = builds;
      }
    }

    try {
      for (final (tab, frames) in [
        ('回复', 23),
        ('媒体', 21),
        ('帖子', 11),
        ('喜欢', 32),
        ('媒体', 19),
        ('帖子', 56),
      ]) {
        final g = await t.startGesture(t.getCenter(find.text(tab)));
        await tick(4);
        await g.up();
        await tick(frames - 4);
      }
    } finally {
      debugOnRebuildDirtyWidget = oldBuild;
      debugOnProfilePaint = oldPaint;
    }
    debugPrint('PROFILE builds=$builds paints=$paints peak=$peak');
    await t.pumpAndSettle();
    expect(find.text('还没有帖子'), findsOneWidget);
    expect(
      t.getCenter(find.byKey(const Key('profile-tab-indicator'))).dx,
      closeTo(t.getCenter(find.text('帖子')).dx, .5),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('ordinary reading transition opacity layer lifetime', (t) async {
    Future<int> count(int length, bool reverse) async {
      int n = 0;
      for (int i = 0; i * 8333 < length; i++) {
        final p = i * 8333 / length;
        await t.pumpWidget(
          ForumPageTurn(
            page: reverse ? 1 - p : p,
            cover: 0,
            background: Colors.white,
            rtl: false,
            reading: true,
            child: const RepaintBoundary(child: ColoredBox(color: Colors.red)),
          ),
          duration: dt,
        );
        if (t.layers.whereType<OpacityLayer>().isNotEmpty) n++;
      }
      return n;
    }

    final enter = await count(SceneMotion.readingEnter.inMicroseconds, false);
    final leave = await count(SceneMotion.readingExit.inMicroseconds, true);
    debugPrint('LAYERS enter=$enter leave=$leave');
    expect(enter, greaterThan(0));
    expect(leave, greaterThan(0));
  });
  for (final hz in [90, 120]) {
    testWidgets('sparse periodic Android input at $hz Hz', (t) async {
      final dt = Duration(microseconds: (1000000 / hz).round());
      t.view.display.refreshRate = hz.toDouble();
      addTearDown(t.view.display.resetRefreshRate);
      t.view.systemGestureInsets = const FakeViewPadding(left: 44, right: 44);
      addTearDown(t.view.resetSystemGestureInsets);
      final prefs = AppearanceController.memory()..setMotion(MotionStyle.vivid);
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
      for (final frames in [2, 3, 4]) {
        await move(.12);
        const p = .32;
        for (int i = 1; i < frames; i++) {
          await t.pump(dt);
        }
        final start = position();
        final end = target(p);
        await move(p);
        final steps = <double>[];
        var previous = start;
        for (int i = 0; i < frames; i++) {
          if (i > 0) await t.pump(dt);
          steps.add((position() - previous) / (end - start));
          previous = position();
        }
        debugPrint(
          'STEPS $hz $frames ' +
              steps.map((v) => v.toStringAsFixed(4)).join(','),
        );
        expect(position(), closeTo(end, .0001));
        expect(steps, everyElement(inInclusiveRange(-.0001, 1.0001)));
      }
      await nativeBack(t, 'cancelBackGesture');
      await t.pumpAndSettle();
      expect(position(), 1);
      expect(t.binding.transientCallbackCount, 0);
    });
  }
}

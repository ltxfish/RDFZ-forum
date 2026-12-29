import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../tool/quality/developer_frame_sampling.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/x_theme.dart';

void main() {
  testWidgets(
    'frame sampling only runs on request, stops after 15 s plus batch drain and can be cleared',
    (t) async {
      final session = FrameSampling();
      addTearDown(session.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(),
          home: FrameSamplingPage(session: session),
        ),
      );
      expect(session.running, false);
      expect(session.report, isNull);
      session.start(0);
      expect(session.running, false);
      session.start(120);
      await t.pump();
      final origin = t.binding.currentSystemFrameTimeStamp.inMicroseconds;
      ui.FrameTiming sample(int offset, int width) {
        final start = origin + offset;
        return ui.FrameTiming(
          vsyncStart: start,
          buildStart: start + 100,
          buildFinish: start + 100 + width,
          rasterStart: start + 200 + width,
          rasterFinish: start + 1200 + width,
          rasterFinishWallTime: start + 1200 + width,
        );
      }

      session.start(60); // ignore duplicate starts
      expect(session.running, true);
      await t.pump(const Duration(seconds: 15));
      expect(session.finishing, true);
      expect(find.text('正在汇总帧数据'), findsOneWidget);
      // A batch can straddle both ends of the requested interval.
      t.platformDispatcher.onReportTimings!([
        sample(-20000, 18000),
        sample(0, 4000),
        sample(14980000, 9500),
        sample(15000000, 18000),
      ]);
      await t.pump(const Duration(seconds: 1));
      expect(session.running, false);
      expect(session.report!.metrics['refreshHz'], 120);
      expect(session.report!.metrics['frames'], 2);
      expect(session.report!.metrics['worstAtMicros'], 14980000);
      expect(session.report!.metrics['observedStageOverBudget'], 1);
      expect(find.text('9.50 ms'), findsOneWidget);
      expect(find.text('本次结果'), findsOneWidget);
      await t.tap(find.text('清除结果'));
      await t.pumpAndSettle();
      expect(session.report, isNull);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'sampling survives route removal but cancels on background or before first frame',
    (t) async {
      final session = FrameSampling();
      addTearDown(session.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(),
          home: FrameSamplingPage(session: session),
        ),
      );
      session.start(90);
      session.clear();
      session.start(120);
      await t.pump();
      await t.pumpWidget(const SizedBox());
      expect(session.running, true);
      session.didChangeAppLifecycleState(AppLifecycleState.paused);
      await t.pump(const Duration(seconds: 18));
      expect(session.running, false);
      expect(session.report, isNull);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'developer sampling page remains narrow accessible with working start and cancel',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 740);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final session = FrameSampling();
      addTearDown(session.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(),
          home: FrameSamplingPage(session: session),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(FrameSamplingPage), findsOneWidget);
      final control = find.byKey(const Key('frame-sampling-control'));
      await t.ensureVisible(control);
      await t.tap(control);
      await t.pumpAndSettle();
      expect(session.running, true);
      await t.ensureVisible(control);
      await t.tap(control);
      await t.pumpAndSettle();
      expect(session.running, false);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'narrow actual settings no longer exposes the developer frame sampler',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 740);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(),
          home: SettingsPrivacyPage(
            handle: 'rdfzer',
            onClearLocalData: () async => true,
          ),
        ),
      );
      await t.pumpAndSettle();
      final scroller = find.byType(Scrollable).first;
      void absent() {
        expect(
          find.byKey(const Key('frame-sampling-entry'), skipOffstage: false),
          findsNothing,
        );
        expect(find.text('帧耗时测试', skipOffstage: false), findsNothing);
        expect(find.text('流畅度诊断', skipOffstage: false), findsNothing);
        expect(find.byType(FrameSamplingPage), findsNothing);
      }

      absent();
      final pos = t.state<ScrollableState>(scroller).position;
      for (var i = 0; i < 20 && pos.extentAfter > .5; i++) {
        await t.drag(scroller, const Offset(0, -180));
        await t.pumpAndSettle();
        absent();
      }
      expect(pos.extentAfter, lessThanOrEqualTo(.5));
      final about = find.text('关于人大附中论坛');
      if (about.evaluate().isEmpty || about.hitTestable().evaluate().isEmpty) {
        await t.drag(scroller, const Offset(0, 180));
        await t.pumpAndSettle();
      }
      await t.ensureVisible(about);
      await t.pumpAndSettle();
      expect(about.hitTestable(), findsOneWidget);
      await t.tap(about.hitTestable());
      await t.pumpAndSettle();
      expect(find.byType(AboutForumPage), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}

import 'dart:ui' as ui;
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/widgets/motion/motion_frame_audit.dart';

ui.FrameTiming sample(int build, int raster, int i) => ui.FrameTiming(
  vsyncStart: 0,
  buildStart: 100,
  buildFinish: 100 + build,
  rasterStart: 100 + build + 100,
  rasterFinish: 100 + build + 100 + raster,
  rasterFinishWallTime: 100 + build + 100 + raster,
  frameNumber: i,
);

void main() {
  test(
    'reports independent UI/raster deadlines at 60/90/120 Hz; not invented display drops',
    () {
      final timings = [
        sample(4000, 5000, 1),
        sample(10000, 6000, 2),
        sample(3500, 12500, 3),
        sample(18000, 20000, 4),
      ];
      final r60 = MotionFrameReport.fromTimings(timings, refreshHz: 60);
      final r90 = MotionFrameReport.fromTimings(timings, refreshHz: 90);
      final r120 = MotionFrameReport.fromTimings(
        timings,
        refreshHz: 120,
        ignoredAfterCapacity: 2,
      );
      expect(r60.metrics['observedStageOverBudget'], 1);
      expect(r90.metrics['observedStageOverBudget'], 2);
      expect(r120.metrics['observedStageOverBudget'], 3);
      expect(r120.metrics['buildOverBudget'], 2);
      expect(r120.metrics['rasterOverBudget'], 2);
      expect(r120.metrics['overTwoPeriods'], 1);
      expect(r60.metrics['overTwoPeriods'], 0);
      expect(r120.metrics['largestStageMicros'], 20000);
      expect(r120.metrics['observedStageOverBudgetRate'], .75);
      expect(r120.metrics['deadlineMicros'], closeTo(8333.33, .1));
      expect(r120.metrics['ignoredAfterCapacity'], 2);
      expect(jsonDecode(r120.toJson())['build']['p95us'], 18000);
      expect(r120.metrics.containsKey('droppedFrames'), false);
      expect(
        MotionFrameReport.fromTimings([], refreshHz: 120).metrics['frames'],
        0,
      );
      expect(
        () => MotionFrameReport.fromTimings(timings, refreshHz: 0),
        throwsArgumentError,
      );
    },
  );
}

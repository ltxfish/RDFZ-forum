import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Optional in-memory renderer measurements for *profile/release on device*.
/// This is not a benchmark inferred from exported video or a widget-test
/// synthetic clock. In steady state, compare the two pipeline stages
/// separately against measured display period; build+raster may overlap.
///
/// Started only on explicit opt-in from the frame sampling page. No text,
/// student identities, paths or network activity are captured or logged.
class MotionFrameAudit {
  MotionFrameAudit({this.maxSamples = 3600}) : assert(maxSamples > 0);

  final int maxSamples;
  final List<ui.FrameTiming> _frames = [];
  bool _running = false;
  int _discarded = 0;

  bool get running => _running;
  int get samples => _frames.length;

  int? _startUs, _endUs;

  void start({Duration? fromVsync, Duration? window}) {
    assert(window == null || fromVsync != null);
    if (_running) return;
    _startUs = fromVsync?.inMicroseconds;
    _endUs = window == null ? null : _startUs! + window.inMicroseconds;
    _frames.clear();
    _discarded = 0;
    _running = true;
    WidgetsBinding.instance.addTimingsCallback(_collect);
  }

  void _collect(List<ui.FrameTiming> values) {
    if (!_running) return;
    for (final value in values) {
      final vsync = value.timestampInMicroseconds(ui.FramePhase.vsyncStart);
      if (_startUs != null && vsync < _startUs!) continue;
      if (_endUs != null && vsync >= _endUs!) continue;
      if (_frames.length < maxSamples) {
        _frames.add(value);
      } else {
        // A bounded sample avoids unbounded allocation in long sessions.
        _discarded++;
      }
    }
  }

  /// Flutter reports timings in batches (especially release mode). Include a
  /// quiet wait of 1 second before stopping a run; do not infer missing
  /// timings, and report [ignoredAfterCapacity].
  MotionFrameReport stop({required double refreshHz}) {
    if (_running) WidgetsBinding.instance.removeTimingsCallback(_collect);
    _running = false;
    return MotionFrameReport.fromTimings(
      _frames,
      refreshHz: refreshHz,
      ignoredAfterCapacity: _discarded,
    );
  }

  void dispose() {
    if (_running) WidgetsBinding.instance.removeTimingsCallback(_collect);
    _running = false;
    _frames.clear();
  }
}

class MotionFrameReport {
  MotionFrameReport._(this.metrics);

  final Map<String, Object> metrics;

  static MotionFrameReport fromTimings(
    Iterable<ui.FrameTiming> timings, {
    required double refreshHz,
    int ignoredAfterCapacity = 0,
  }) {
    if (!refreshHz.isFinite || refreshHz <= 0) {
      throw ArgumentError.value(refreshHz, 'refreshHz');
    }
    final frames = timings.toList(growable: false);
    final period = 1000000 / refreshHz;
    final builds = <int>[], rasters = <int>[], totals = <int>[];
    var lateBuild = 0, lateRaster = 0, latePipeline = 0;
    int highWater = 0, worstAt = 0, severe = 0;
    final base = frames.isEmpty
        ? 0
        : frames.first.timestampInMicroseconds(ui.FramePhase.vsyncStart);
    for (final f in frames) {
      final build = f.buildDuration.inMicroseconds;
      final raster = f.rasterDuration.inMicroseconds;
      final total = f.totalSpan.inMicroseconds;
      builds.add(build);
      rasters.add(raster);
      totals.add(total);
      if (build > period) lateBuild++;
      if (raster > period) lateRaster++;
      if (math.max(build, raster) > period) latePipeline++;
      final stage = math.max(build, raster);
      if (stage > period * 2) severe++;
      if (stage > highWater) {
        highWater = stage;
        worstAt = f.timestampInMicroseconds(ui.FramePhase.vsyncStart) - base;
      }
    }
    Map<String, Object> dist(List<int> values) {
      if (values.isEmpty) return {'samples': 0};
      values.sort();
      int percentile(double p) =>
          values[(values.length * p).ceil().clamp(1, values.length) - 1];
      return {
        'samples': values.length,
        'p50us': percentile(.50),
        'p95us': percentile(.95),
        'p99us': percentile(.99),
        'maxus': values.last,
      };
    }

    return MotionFrameReport._({
      'timingKind': 'Flutter FrameTiming',
      'refreshHz': refreshHz,
      'deadlineMicros': period,
      'frames': frames.length,
      'ignoredAfterCapacity': ignoredAfterCapacity,
      'build': dist(builds),
      'raster': dist(rasters),
      'totalPipelineSpan': dist(totals),
      'buildOverBudget': lateBuild,
      'rasterOverBudget': lateRaster,
      // This is the number of observed frames on which at least one Flutter
      // pipeline stage exceeded the target period, NOT OS display drops/FPS.
      'observedStageOverBudget': latePipeline,
      'observedStageOverBudgetRate': frames.isEmpty
          ? 0
          : latePipeline / frames.length,
      'largestStageMicros': highWater,
      'worstAtMicros': worstAt,
      'overTwoPeriods': severe,
    });
  }

  String toJson() => jsonEncode(metrics);
}

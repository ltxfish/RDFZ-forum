import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

enum NavigationFrame {
  tab('底栏'),
  thread('帖子'),
  profile('个人页'),
  profileTab('个人页切栏'),
  back('侧滑起手'),
  release('侧滑松手'),
  results('分区和搜索结果');

  const NavigationFrame(this.label);
  final String label;
}

/// Optional in-memory renderer measurements for *profile/release on device*.
/// This is not a benchmark inferred from exported video or a widget-test
/// synthetic clock. In steady state, compare the two pipeline stages
/// separately against measured display period; build+raster may overlap.
///
/// Started only on explicit opt-in from the frame sampling page. No text,
/// student identities, paths or network activity are captured or logged.
class MotionFrameAudit {
  MotionFrameAudit({this.maxSamples = 3600}) : assert(maxSamples > 0);

  // The short opt-in About session is the only owner. FrameTiming can
  // arrive a second later, so pair by engine frame number, never by arrival
  // time or by a guessed frame interval. Do not record any content or IDs.
  static MotionFrameAudit? _navigation;
  final _starts = <int, NavigationFrame>{};

  // Callbacks between vsyncs still see the preceding frame number. Wait
  // for the next actual render tick and never cross sampling sessions.
  static void markNext(NavigationFrame action) {
    final owner = _navigation;
    if (owner == null) return;
    WidgetsBinding.instance.scheduleFrameCallback((_) {
      if (identical(_navigation, owner)) mark(action);
    });
  }

  static void mark(NavigationFrame action, {int? frameNumber}) {
    final owner = _navigation;
    if (owner == null || owner._starts.length >= owner.maxSamples) return;
    final id =
        frameNumber ??
        WidgetsBinding.instance.platformDispatcher.frameData.frameNumber;
    if (id >= 0) owner._starts.putIfAbsent(id, () => action);
  }

  final int maxSamples;
  final List<ui.FrameTiming> _frames = [];
  bool _running = false;
  int _discarded = 0;

  bool get running => _running;
  int get samples => _frames.length;

  int? _startUs, _endUs;

  void start({
    Duration? fromVsync,
    Duration? window,
    bool trackNavigation = false,
  }) {
    assert(window == null || fromVsync != null);
    if (_running) return;
    _starts.clear();
    if (trackNavigation) _navigation = this;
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
    if (identical(this, _navigation)) _navigation = null;
    final report = MotionFrameReport.fromTimings(
      _frames,
      refreshHz: refreshHz,
      ignoredAfterCapacity: _discarded,
    );
    if (_starts.isNotEmpty) {
      final matched = <NavigationFrame, List<int>>{};
      for (final frame in _frames) {
        final action = _starts.remove(frame.frameNumber);
        if (action == null) continue;
        (matched[action] ??= []).add(
          math.max(
            frame.buildDuration.inMicroseconds,
            frame.rasterDuration.inMicroseconds,
          ),
        );
      }
      report.metrics['firstFrames'] = {
        for (final entry in matched.entries)
          entry.key.name: {
            'samples': entry.value.length,
            'maxus': entry.value.reduce(math.max),
            'over120': entry.value.where((us) => us * 120 > 1000000).length,
          },
      };
      _starts.clear();
    }
    return report;
  }

  void dispose() {
    if (identical(this, _navigation)) _navigation = null;
    _starts.clear();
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
    // Keep idle gaps too. A median gives a sense of cadence during a
    // sustained interaction without claiming a presentation rate or
    // assuming that every idle vsync should have produced a Flutter frame.
    final intervals = <int>[];
    int? previousVsync;
    var lateBuild = 0, lateRaster = 0, latePipeline = 0;
    int highWater = 0, worstAt = 0, severe = 0;
    final base = frames.isEmpty
        ? 0
        : frames.first.timestampInMicroseconds(ui.FramePhase.vsyncStart);
    for (final f in frames) {
      final vsync = f.timestampInMicroseconds(ui.FramePhase.vsyncStart);
      if (previousVsync != null && vsync > previousVsync) {
        intervals.add(vsync - previousVsync);
      }
      previousVsync = vsync;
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
      'vsyncInterval': dist(intervals),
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

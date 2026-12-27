// Optional profile-only entry point for a PHYSICAL Flutter device, not production.
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:tweaxy/main.dart' as app;

Future<void> main() async {
  if (!kProfileMode) {
    throw StateError(
      'Use flutter run --profile -t tool/quality/device_profile.dart',
    );
  }
  WidgetsFlutterBinding.ensureInitialized();
  const warm = int.fromEnvironment('RDFZ_WARMUP_SECONDS', defaultValue: 8);
  const duration = int.fromEnvironment('RDFZ_SAMPLE_SECONDS', defaultValue: 20);
  const requested = int.fromEnvironment('RDFZ_TARGET_HZ');
  if (warm < 1 ||
      duration < 1 ||
      duration > 120 ||
      requested < 0 ||
      requested > 240)
    throw ArgumentError('Invalid profile interval or target frequency');
  final scheduler = SchedulerBinding.instance;
  final samples = <ui.FrameTiming>[];
  final reported =
      ui.PlatformDispatcher.instance.implicitView?.display.refreshRate;
  final hz = requested > 0
      ? requested.toDouble()
      : (reported != null && reported > 0 ? reported : 60.0);
  final budgetUs = 1000000 / hz;
  int? begin, end;
  var clipped = false;
  int pct(List<int> sorted, double q) => sorted[(q * sorted.length).ceil() - 1];
  Map<String, Object> stats(List<int> raw) {
    final sorted = [...raw]..sort();
    return {
      'p50_ms': pct(sorted, .50) / 1000,
      'p95_ms': pct(sorted, .95) / 1000,
      'p99_ms': pct(sorted, .99) / 1000,
      'over_budget_count': raw.where((us) => us > budgetUs).length,
    };
  }

  late final ui.TimingsCallback callback;
  void finish() {
    scheduler.removeTimingsCallback(callback);
    final result = <String, Object?>{
      'schema': 1,
      'kind': 'flutter_engine_frame_timing',
      'scenario': const String.fromEnvironment(
        'RDFZ_SCENARIO',
        defaultValue: 'manual_workload',
      ),
      'samples': samples.length,
      'duration_s': duration,
      'display_reported_hz': reported,
      'target_hz': hz,
      'frame_budget_ms': budgetUs / 1000,
      'clipped': clipped,
      'target_platform': defaultTargetPlatform.name,
    };
    if (samples.isNotEmpty && !clipped) {
      result['build'] = stats([
        for (final f in samples) f.buildDuration.inMicroseconds,
      ]);
      result['raster'] = stats([
        for (final f in samples) f.rasterDuration.inMicroseconds,
      ]);
      result['pipeline_latency'] = stats([
        for (final f in samples) f.totalSpan.inMicroseconds,
      ]);
      result['either_stage_over_budget'] = samples
          .where(
            (f) =>
                f.buildDuration.inMicroseconds > budgetUs ||
                f.rasterDuration.inMicroseconds > budgetUs,
          )
          .length;
    }
    // Deliberately no post text, screen contents, names or media paths in output.
    debugPrint('RDFZ_DEVICE_PROFILE ${jsonEncode(result)}');
  }

  callback = (frames) {
    if (frames.isEmpty) return;
    if (begin == null) {
      final first = frames.first.timestampInMicroseconds(
        ui.FramePhase.vsyncStart,
      );
      begin = first + warm * 1000000;
      end = begin! + duration * 1000000;
      // Allow delayed engine batches before removal; timestamps, not callback
      // arrival time, determine which frames actually count.
      Timer(Duration(seconds: warm + duration + 3), finish);
    }
    for (final f in frames) {
      final t = f.timestampInMicroseconds(ui.FramePhase.vsyncStart);
      if (t < begin! || t >= end!) continue;
      if (samples.length < 30000) {
        samples.add(f);
      } else {
        clipped = true;
      }
    }
  };
  scheduler.addTimingsCallback(callback);
  await app.main();
}

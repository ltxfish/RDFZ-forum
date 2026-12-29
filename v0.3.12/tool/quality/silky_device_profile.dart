// Run only on an explicitly designated test device/build in Flutter profile mode.
// Engine timing, not Android SurfaceFlinger/FrameTimeline presentation counts.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';

// No actual store reads, writes or student content even if the installed app
// happens to have a data directory. Explicitly supplied fixture videos only.
class _Memory implements BinaryMessenger {
  final codec = const StandardMethodCodec();
  @override
  Future<ByteData?>? send(String channel, ByteData? message) async {
    if (message == null) return null;
    final call = codec.decodeMethodCall(message);
    if (call.method == 'read') return codec.encodeSuccessEnvelope(_fixture());
    return codec.encodeSuccessEnvelope(null);
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {}
  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) async {
    callback?.call(null);
  }
}

final _epoch = DateTime.utc(2030, 1, 2);
String _fixture() {
  const requested = String.fromEnvironment('RDFZ_LOCAL_QA_VIDEO');
  final video =
      requested.isNotEmpty &&
          Post.validLocalVideoPath(requested) &&
          File(requested).existsSync()
      ? requested
      : null;
  return jsonEncode({
    'schema': 1,
    'mine': [
      for (int i = 0; i < 800; i++)
        {
          'id': 'probe-$i',
          'author': 'focus',
          'body': '合成校园样本 $i · interactive benchmark',
          'board': '本班级',
          'classId': i % 10 == 9 ? 'qa-other' : ForumStore.demoClass,
          'at': _epoch.millisecondsSinceEpoch - 8000 * i,
          if (i % 12 == 0) 'image': 'assets/campus.jpg',
          if (i % 12 == 2 && video != null) 'video': video,
        },
    ],
    'replies': [
      for (int i = 0; i < 800; i++)
        {
          'id': 'probe-comment-$i',
          'parent': 'probe-$i',
          'body': '合成评论',
          'author': 'orbit',
          'classId': i % 10 == 9 ? 'qa-other' : ForumStore.demoClass,
          'at': _epoch.millisecondsSinceEpoch + i,
        },
    ],
  });
}

Future<void> main() async {
  if (!kProfileMode)
    throw StateError(
      'Run this target with flutter run --profile on a dedicated test device.',
    );
  WidgetsFlutterBinding.ensureInitialized();
  const warm = int.fromEnvironment('RDFZ_WARMUP_SECONDS', defaultValue: 8),
      duration = int.fromEnvironment('RDFZ_SAMPLE_SECONDS', defaultValue: 20);
  if (warm < 1 || duration < 1 || duration > 120)
    throw ArgumentError('Invalid measurement window');
  final scheduler = SchedulerBinding.instance;
  final samples = <ui.FrameTiming>[];
  final reported =
      ui.PlatformDispatcher.instance.implicitView?.display.refreshRate;
  int? start, end;
  bool clipped = false;
  late final ui.TimingsCallback listener;
  Map<String, double> stats(List<int> data) {
    final sorted = [...data]..sort();
    double at(double q) => sorted[(q * sorted.length).ceil() - 1] / 1000;
    return {'p50_ms': at(.5), 'p95_ms': at(.95), 'p99_ms': at(.99)};
  }

  void finish() {
    scheduler.removeTimingsCallback(listener);
    final values = <String, Object?>{
      'kind': 'actual_flutter_engine_frame_timings',
      'scenario': const String.fromEnvironment(
        'RDFZ_SCENARIO',
        defaultValue: 'manual_synthetic_fixture',
      ),
      'window_s': duration,
      'samples': samples.length,
      'display_reported_hz': reported,
      'platform': defaultTargetPlatform.name,
      'clipped': clipped,
      'fixture_posts': 800,
      'fixture_replies': 800,
    };
    if (samples.isNotEmpty && !clipped) {
      values['build'] = stats([
        for (final f in samples) f.buildDuration.inMicroseconds,
      ]);
      values['raster'] = stats([
        for (final f in samples) f.rasterDuration.inMicroseconds,
      ]);
      values['pipeline_latency'] = stats([
        for (final f in samples) f.totalSpan.inMicroseconds,
      ]);
      values['nominal_budgets'] = {
        for (final hz in [60, 90, 120])
          '$hz': {
            'budget_ms': 1000 / hz,
            'build_over': samples
                .where((f) => f.buildDuration.inMicroseconds > 1000000 / hz)
                .length,
            'raster_over': samples
                .where((f) => f.rasterDuration.inMicroseconds > 1000000 / hz)
                .length,
            'either_stage_over': samples
                .where(
                  (f) =>
                      f.buildDuration.inMicroseconds > 1000000 / hz ||
                      f.rasterDuration.inMicroseconds > 1000000 / hz,
                )
                .length,
          },
      };
    }
    // Not rendered FPS, and no fixture filenames, student text or identifiers.
    debugPrint('RDFZ_SILKY_DEVICE ${jsonEncode(values)}');
  }

  listener = (frames) {
    if (frames.isEmpty) return;
    if (start == null) {
      start =
          frames.first.timestampInMicroseconds(ui.FramePhase.vsyncStart) +
          warm * 1000000;
      end = start! + duration * 1000000;
      Timer(Duration(seconds: warm + duration + 3), finish);
    }
    for (final f in frames) {
      final time = f.timestampInMicroseconds(ui.FramePhase.vsyncStart);
      if (time < start! || time >= end!) continue;
      if (samples.length < 30000)
        samples.add(f);
      else
        clipped = true;
    }
  };
  scheduler.addTimingsCallback(listener);
  final store = ForumStore(
    channel: MethodChannel(
      'quality.fixture',
      const StandardMethodCodec(),
      _Memory(),
    ),
    clock: () => _epoch,
  );
  unawaited(store.load());
  runApp(ForumApp(store: store));
}

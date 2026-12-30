import 'dart:async';
import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart' show CampusPalette;
import 'package:tweaxy/widgets/motion/motion_frame_audit.dart';

/// Opt-in, in-memory sample. The user may leave About and use any route.
/// Nothing is mounted over the routes and there is no per-frame UI counter.
class _Session extends ChangeNotifier with WidgetsBindingObserver {
  final _audit = MotionFrameAudit();
  Timer? _deadline;
  double _hz = 60;
  bool running = false;
  String? result;

  void start(double hz) {
    if (running || !hz.isFinite || hz <= 0) return;
    _hz = hz;
    running = true;
    result = null;
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    notifyListeners();
    // Use the same engine time base as FrameTiming. Release builds batch
    // reports, so allow an extra second for the final timings to arrive.
    binding.addPostFrameCallback((_) {
      if (!running) return;
      const span = Duration(seconds: 12);
      _audit.start(
        fromVsync: binding.currentSystemFrameTimeStamp,
        window: span,
        trackNavigation: true,
      );
      _deadline = Timer(span + const Duration(seconds: 1), _finish);
    });
    binding.ensureVisualUpdate();
  }

  void _finish() {
    if (!running) return;
    final metrics = _audit.stop(refreshHz: _hz).metrics;
    final frames = metrics['frames'] as int;
    if (frames == 0) {
      _reset('本次没有收到帧数据，请重新采样。');
      return;
    }
    String millis(Object? us) => ((us as int) / 1000).toStringAsFixed(2);
    String stage(String key) {
      final timings = metrics[key] as Map<String, Object>;
      return '${metrics['${key}OverBudget']} 帧超时，P95 为 ${millis(timings['p95us'])} 毫秒';
    }

    final intervals = metrics['vsyncInterval'] as Map<String, Object>;
    final cadence = (intervals['samples'] as int) >= 10
        ? '相邻帧起点间隔中位数 ${millis(intervals['p50us'])} 毫秒，包含操作间的停顿。'
        : '连续帧样本较少，请在采样期间反复切页。';
    final starts = metrics['firstFrames'] as Map<String, Map<String, int>>?;
    final lines = <String>[];
    for (final action in NavigationFrame.values) {
      final sample = starts?[action.name];
      if (sample == null) continue;
      lines.add(
        '${action.label}  ${sample['over120']}/${sample['samples']} 帧超过预算，最长 ${millis(sample['maxus'])} 毫秒',
      );
    }
    final firstFrames = lines.isEmpty
        ? ''
        : '\n切页首帧（按 120 Hz 的 8.33 毫秒计算）\n${lines.join('\n')}\n';
    final budget = (1000 / _hz).toStringAsFixed(2);
    _reset(
      '开始时系统报告 ${_hz.round()} Hz，每帧预算 $budget 毫秒。'
      '共 $frames 帧，${metrics['observedStageOverBudget']} 帧超时。\n'
      '构建  ${stage('build')}\n绘制  ${stage('raster')}\n'
      '最慢阶段 ${millis(metrics['largestStageMicros'])} 毫秒。$cadence\n$firstFrames'
      '以上为 Flutter 耗时，屏幕实际丢帧数需另行测量。',
    );
  }

  void _reset(String text) {
    _deadline?.cancel();
    _deadline = null;
    WidgetsBinding.instance.removeObserver(this);
    _audit.dispose();
    running = false;
    result = text;
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (running &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached)) {
      _reset('应用切到后台，已取消本次采样。');
    }
  }
}

class FrameSampling extends StatelessWidget {
  const FrameSampling({super.key});
  static final _session = _Session();

  @override
  Widget build(BuildContext context) {
    final palette = CampusPalette.of(context);
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '页面流畅度',
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _session.running
                  ? '正在采样，请返回论坛操作。约 13 秒后回到这里查看结果。'
                  : _session.result ?? '开始后连续重复同一个切页动作。仅在本机统计界面帧耗时。',
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 14,
                height: 1.4,
              ),
            ),
            TextButton.icon(
              key: const Key('forum-frame-sample'),
              onPressed: _session.running
                  ? () => _session._reset('已取消采样。')
                  : () => _session.start(View.of(context).display.refreshRate),
              icon: Icon(
                _session.running ? Icons.close : Icons.speed_rounded,
                size: 19,
              ),
              label: Text(_session.running ? '取消采样' : '采样 12 秒'),
            ),
          ],
        ),
      ),
    );
  }
}

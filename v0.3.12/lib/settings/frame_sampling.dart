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
      );
      _deadline = Timer(span + const Duration(seconds: 1), _finish);
    });
    binding.ensureVisualUpdate();
  }

  void _finish() {
    if (!running) return;
    final metrics = _audit.stop(refreshHz: _hz).metrics;
    final frames = metrics['frames'] as int;
    final late = metrics['observedStageOverBudget'];
    final budget = (1000 / _hz).toStringAsFixed(2);
    final worst = ((metrics['largestStageMicros'] as int) / 1000)
        .toStringAsFixed(1);
    _reset(
      frames == 0
          ? '本次没有收到帧数据，请重新采样。'
          : '按开始时的 ${_hz.round()} Hz 计算，每帧预算 $budget 毫秒。采到 $frames 帧，其中 $late 帧构建或绘制超时，最慢阶段耗时 $worst 毫秒。',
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
                  : _session.result ?? '开始后返回论坛，试试侧滑和展开帖子。仅在本机统计界面帧耗时。',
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

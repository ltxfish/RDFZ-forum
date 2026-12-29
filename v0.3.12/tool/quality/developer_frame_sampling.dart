import 'dart:async';
import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/motion_frame_audit.dart';
import 'package:tweaxy/widgets/visual/discovery.dart';
import 'package:tweaxy/widgets/visual/forum_color.dart';

/// Developer-only sampler. Not reachable from production routes.
/// Survives route changes so isolated QA can measure scrolling and transitions.
/// No periodic repaint, persistent storage or background measurement.
class FrameSampling extends ChangeNotifier with WidgetsBindingObserver {
  static final shared = FrameSampling();
  static const window = Duration(seconds: 15);
  final _audit = MotionFrameAudit();
  Timer? _timer;
  double? _hz;
  MotionFrameReport? _report;
  bool _running = false;
  bool _finishing = false;
  bool get running => _running;
  bool get finishing => _finishing;
  MotionFrameReport? get report => _report;

  void start(double hz) {
    if (_running || !hz.isFinite || hz <= 0) return;
    _report = null;
    _hz = hz;
    _running = true;
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    // Anchor to the first engine frame, not to wall clock. The raw timestamps
    // avoid time dilation and the scheduler's per-epoch offset.
    _timer = null;
    final generation = ++_generation;
    binding.scheduleFrameCallback((_) {
      if (!_running || _generation != generation) return;
      _audit.start(
        fromVsync: binding.currentSystemFrameTimeStamp,
        window: window,
      );
      _timer = Timer(window, () {
        _finishing = true;
        // Release builds deliver batches. Allow the last batch to arrive
        // while excluding any vsync after the original window.
        _timer = Timer(const Duration(seconds: 1), () => _end(save: true));
        notifyListeners();
      });
    });
    notifyListeners();
  }

  int _generation = 0;

  void _end({required bool save}) {
    _timer?.cancel();
    _timer = null;
    if (_running) {
      WidgetsBinding.instance.removeObserver(this);
      if (save) {
        _report = _audit.stop(refreshHz: _hz!);
      }
      _audit.dispose();
    }
    if (!save) {
      _report = null;
      _hz = null;
    }
    _running = false;
    _finishing = false;
    notifyListeners();
  }

  void clear() => _end(save: false);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached)
      clear();
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_running) WidgetsBinding.instance.removeObserver(this);
    _running = false;
    _audit.dispose();
    super.dispose();
  }
}

class FrameSamplingPage extends StatelessWidget {
  const FrameSamplingPage({super.key, required this.session});
  final FrameSampling session;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final hz = View.of(context).display.refreshRate;
    final known = hz.isFinite && hz > 0;
    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        title: const Text('帧耗时测试'),
        actions: [
          ListenableBuilder(
            listenable: session,
            builder: (_, __) => session.report == null
                ? const SizedBox.shrink()
                : TextButton(
                    onPressed: session.clear,
                    child: const Text('清除结果'),
                  ),
          ),
        ],
        backgroundColor: p.background,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: session,
          builder: (context, _) {
            final report = session.report?.metrics;
            final active = session.running;
            final hasFrames = report != null && (report['frames'] as int) > 0;
            final reference =
                report?['refreshHz'] as double? ?? session._hz ?? hz;
            final title = session.finishing
                ? '正在汇总帧数据'
                : active
                ? '正在采样'
                : report != null
                ? '本次结果'
                : '测一测滚动和转场';
            String duration(String key) {
              final m = report![key] as Map<String, Object>;
              return '${((m["p95us"] as int) / 1000).toStringAsFixed(2)} ms';
            }

            return ListView(
              padding: const EdgeInsets.only(top: 16, bottom: 24),
              children: [
                DiscoveryPanel(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const FunctionMark(
                          Icons.speed_rounded,
                          ForumTone.mint,
                          size: 46,
                        ),
                        const SizedBox(height: 14),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            title,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: p.primaryText,
                              fontSize: 20,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          active
                              ? '可以返回论坛滚动帖子、切换页面。采样结束后，回到这里查看结果。'
                              : report == null
                              ? '点击开始后，返回论坛操作 15 秒。等待 1 秒汇总数据，再回到这里查看结果。'
                              : hasFrames
                              ? 'P95 表示 95% 的采样帧在该阶段耗时不超过所示数值。'
                              : '没有收到帧数据，请重新采样并滚动页面。',
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.5,
                            color: p.secondaryText,
                          ),
                        ),
                        if (reference > 0 && reference.isFinite) ...[
                          const SizedBox(height: 14),
                          Text(
                            '参考刷新率 ${reference.toStringAsFixed(1)} Hz · 每帧 ${(1000 / reference).toStringAsFixed(2)} ms',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                              color: p.selectionAccent,
                            ),
                          ),
                        ] else
                          const Text('设备没有提供刷新率'),
                      ],
                    ),
                  ),
                ),
                if (report != null && hasFrames) ...[
                  const DiscoverySection('Flutter 渲染耗时'),
                  DiscoveryPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _reading('采样帧数', '${report["frames"]}'),
                        _reading('界面构建 P95', duration('build')),
                        _reading('栅格化 P95', duration('raster')),
                        _reading(
                          '超出预算的帧',
                          '${report["observedStageOverBudget"]} 帧',
                        ),
                        _reading('构建超时', '${report["buildOverBudget"]} 帧'),
                        _reading('栅格化超时', '${report["rasterOverBudget"]} 帧'),
                        _reading('超过两倍预算', '${report["overTwoPeriods"]} 帧'),
                        _reading(
                          '最慢阶段',
                          '${((report["largestStageMicros"] as int) / 1000).toStringAsFixed(3)} ms',
                        ),
                        _reading(
                          '距首帧',
                          '${((report["worstAtMicros"] as int) / 1000000).toStringAsFixed(2)} 秒',
                        ),
                        if (report['ignoredAfterCapacity'] != 0)
                          _reading(
                            '超出采样上限',
                            '${report["ignoredAfterCapacity"]} 帧',
                          ),
                      ],
                    ),
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: FilledButton(
                    key: const Key('frame-sampling-control'),
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accentFill,
                      foregroundColor: p.onAccent,
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: active
                        ? session.clear
                        : known
                        ? () => session.start(hz)
                        : null,
                    child: Text(
                      active
                          ? '取消采样'
                          : report == null
                          ? '开始采样 15 秒'
                          : '重新采样',
                    ),
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  child: Text(
                    '以开始时系统报告的刷新率为参考。构建或栅格化超过一帧预算时计一次。动态刷新率可能变化，统计无法直接反映屏幕实际帧率或掉帧数。\n\n仅在前台采样，切到后台会取消。结果只保留在本次运行的内存里。',
                    style: TextStyle(
                      color: p.secondaryText,
                      height: 1.55,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _reading(String name, String value) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 12,
      runSpacing: 4,
      children: [
        Text(name),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    ),
  );
}

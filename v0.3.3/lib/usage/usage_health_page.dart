import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart'
    show CampusPalette, XDims, kXFont, kXFontFallback;
import 'package:tweaxy/usage/usage_health.dart';

/// In-flow reminder, never a bottom snackbar obscuring a composer or nav.
/// Child identity is stable; the app body is not reconstructed on time ticks.
class UsageHealthReminderHost extends StatefulWidget {
  const UsageHealthReminderHost({
    super.key,
    required this.controller,
    required this.child,
    this.onGeometryChanged,
  });
  final UsageHealthController controller;
  final Widget child;
  final VoidCallback? onGeometryChanged;
  @override
  State<UsageHealthReminderHost> createState() =>
      _UsageHealthReminderHostState();
}

class _UsageHealthReminderHostState extends State<UsageHealthReminderHost> {
  late bool show;
  @override
  void initState() {
    super.initState();
    show = widget.controller.reminderVisible;
    widget.controller.addListener(_changed);
  }

  void _changed() {
    final wanted = widget.controller.reminderVisible;
    if (show == wanted || !mounted) return;
    widget.onGeometryChanged?.call();
    setState(() => show = wanted);
  }

  @override
  void didUpdateWidget(UsageHealthReminderHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
      show = widget.controller.reminderVisible;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keep the live Navigator in exactly the same element slot for both
    // states, preserving the route, editable/focus node and draft. Minute
    // updates alone never dirty this global layout.
    final palette = CampusPalette.of(context);
    return Column(
      children: [
        if (show)
          ColoredBox(
            color: palette.background,
            child: SafeArea(
              bottom: false,
              child: Material(
                color: palette.background,
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: palette.strongBorder,
                        width: .5,
                      ),
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
                  child: Row(
                    children: [
                      Icon(
                        Icons.schedule_outlined,
                        color: palette.secondaryText,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          label: '已达到今日使用目标，建议休息一下。',
                          child: const ExcludeSemantics(
                            child: Text('该休息了', key: Key('usage-reminder')),
                          ),
                        ),
                      ),
                      // This in-flow host is above the Navigator, so it
                      // cannot use a Tooltip's Overlay. A single labeled
                      // accessible action works here without another overlay.
                      Semantics(
                        button: true,
                        label: '关闭休息提醒',
                        onTap: widget.controller.dismissReminder,
                        child: ExcludeSemantics(
                          child: IconButton(
                            key: const Key('usage-reminder-dismiss'),
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            onPressed: widget.controller.dismissReminder,
                            icon: const Icon(Icons.close, size: 20),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        else
          const SizedBox.shrink(),
        Expanded(
          child: MediaQuery(
            data: show
                ? MediaQuery.of(context).removePadding(removeTop: true)
                : MediaQuery.of(context),
            child: widget.child,
          ),
        ),
      ],
    );
  }
}

class UsageHealthPage extends StatelessWidget {
  const UsageHealthPage({super.key, required this.controller});
  final UsageHealthController controller;

  String _duration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    if (hours > 0) return '$hours 小时 $minutes 分钟';
    if (minutes > 0) return '$minutes 分钟';
    return duration.inSeconds > 0 ? '${duration.inSeconds} 秒' : '0 分钟';
  }

  @override
  Widget build(BuildContext context) {
    final palette = CampusPalette.of(context);
    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        toolbarHeight: (MediaQuery.textScalerOf(context).scale(17) * 1.4 + 4)
            .clamp(XDims.toolbarHeight, double.infinity),
        backgroundColor: palette.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 0,
        leading: BackButton(color: palette.primaryText),
        title: Text(
          '本机使用提醒',
          style: TextStyle(
            fontSize: 17,
            fontFamily: kXFont,
            fontFamilyFallback: kXFontFallback,
            color: palette.primaryText,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Text('今日前台使用时长', style: TextStyle(color: palette.secondaryText)),
              const SizedBox(height: 4),
              Text(
                controller.ready
                    ? (controller.enabled ? _duration(controller.today) : '未开启')
                    : '—',
                key: const Key('usage-today'),
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 8),
              Text(
                '开启后仅统计前台时间。锁屏、后台和系统切换不计，每日零点重置。',
                style: TextStyle(color: palette.secondaryText),
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 12),
              Text('每日使用目标', style: Theme.of(context).textTheme.titleMedium),
              if (controller.loading)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('读取本机记录…'),
                ),
              if (controller.readError) ...[
                const Text('本机使用记录无法读取，尚未开始计时。'),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: controller.load,
                  child: const Text('重试读取'),
                ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => _clear(context),
                  child: const Text('关闭并清除记录'),
                ),
              ],
              if (controller.ready) ...[
                for (final minutes in usageBudgets)
                  RadioListTile<int>(
                    key: ValueKey('usage-budget-$minutes'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(minutes == 0 ? '关闭（不记录时长）' : '$minutes 分钟'),
                    value: minutes,
                    groupValue: controller.budgetMinutes,
                    onChanged: (value) {
                      if (value != null) {
                        if (value == 0 && controller.enabled)
                          unawaited(_clear(context));
                        else
                          unawaited(controller.setBudget(value));
                      }
                    },
                  ),
                if (controller.writeError) ...[
                  const Text(
                    '本机记录保存失败。当前时长仍在内存中，请重试保存。',
                    key: Key('usage-save-error'),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: controller.retrySave,
                    child: const Text('重试保存'),
                  ),
                ],
              ],
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 12),
              Text(
                '自愿的本机提醒，不核验年龄或身份，不是服务器强制限制。仅存本机时长和提醒设置，不关联账号或阅读内容。',
                style: TextStyle(color: palette.secondaryText),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _clear(BuildContext context) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('关闭并清除记录？'),
        content: const Text('今日累计时长将清零，本机不再统计。'),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (accepted == true) await controller.clear();
  }
}

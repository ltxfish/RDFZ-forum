import 'package:flutter/material.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';
import 'package:tweaxy/widgets/visual/campus_spacing.dart';

String campusActionLabel(CampusAction action) => switch (action) {
  CampusAction.publishPost => '发帖',
  CampusAction.replyPost => '回复',
  CampusAction.sendPrivateMessage => '私聊发送',
  CampusAction.createCommunity => '创建社群',
  CampusAction.joinCommunity => '加入社群',
  CampusAction.follow => '关注',
};

String _reason(CampusRestrictionReason reason) => switch (reason) {
  CampusRestrictionReason.communityRules => '社区规范',
  CampusRestrictionReason.safety => '账号安全',
  CampusRestrictionReason.review => '正在复核',
  CampusRestrictionReason.other => '账号限制',
};

String _deadline(DateTime? untilUtc) {
  if (untilUtc == null) return '解除时间以服务端为准。';
  final t = untilUtc.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '期限：${t.year}-${two(t.month)}-${two(t.day)} '
      '${two(t.hour)}:${two(t.minute)}，以服务端解除为准。';
}

/// Only a current trusted restriction relevant to this real action is shown.
/// This is inline informational content, not a covering SnackBar, fake
/// punishment, fake appeal, or way to infer another person's authority.
class CampusRestrictionNotice extends StatelessWidget {
  const CampusRestrictionNotice({
    super.key,
    required this.restriction,
    required this.action,
    this.preservesDraft = false,
    this.compact = false,
    this.updates,
    this.readCurrent,
  });

  final CampusRestriction? restriction;
  final CampusAction action;
  final bool preservesDraft, compact;
  // Compact details subscribe to the real account restriction, never retain
  // a stale captured reason after the service clears or changes it.
  final Listenable? updates;
  final CampusRestriction? Function()? readCurrent;

  @override
  Widget build(BuildContext context) {
    final denied = restriction;
    if (denied == null || !denied.denies(action)) {
      return const SizedBox.shrink();
    }
    final p = CampusPalette.of(context);
    if (compact && updates != null && readCurrent != null) {
      // Keep the reply footer usable at 320dp/200% with the real IME.
      // The button opens factual details, never a simulated appeal.
      return Semantics(
        key: ValueKey('campus-restriction-${action.name}'),
        liveRegion: true,
        child: TextButton(
          style: TextButton.styleFrom(
            foregroundColor: p.secondaryText,
            minimumSize: const Size(
              CampusSpacing.minTouch,
              CampusSpacing.minTouch,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: CampusSpacing.related,
            ),
            alignment: Alignment.centerLeft,
          ),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (dialog) => ListenableBuilder(
              listenable: updates!,
              builder: (context, _) {
                final current = readCurrent!();
                final stillDenied = current?.denies(action) ?? false;
                return AlertDialog(
                  title: Text(stillDenied ? '账号限制' : '限制已解除'),
                  content: SingleChildScrollView(
                    child: stillDenied
                        ? CampusRestrictionNotice(
                            restriction: current,
                            action: action,
                            preservesDraft: preservesDraft,
                          )
                        : const Text('当前操作已恢复。'),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(dialog).pop(),
                      child: const Text('知道了'),
                    ),
                  ],
                );
              },
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.lock_outline, size: 18, color: p.secondaryText),
              const SizedBox(width: CampusSpacing.related),
              Expanded(
                child: Text(
                  '${campusActionLabel(action)}受限 · 查看原因',
                  style: XText.body.copyWith(
                    color: p.secondaryText,
                    fontSize: 14,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, size: 18),
            ],
          ),
        ),
      );
    }
    final titleStyle = XText.name.copyWith(color: p.primaryText);
    final bodyStyle = XText.body.copyWith(
      color: p.secondaryText,
      fontSize: 14,
      height: 1.35,
    );
    return Semantics(
      key: ValueKey('campus-restriction-${action.name}'),
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(CampusSpacing.inset),
        decoration: BoxDecoration(
          color: CampusShape.layer(p),
          borderRadius: CampusShape.radius(CampusShape.groupRadius),
          border: Border.all(
            color: CampusShape.separator(p),
            width: CampusShape.hairline,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lock_outline, size: 20, color: p.secondaryText),
            const SizedBox(width: CampusSpacing.related),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${campusActionLabel(action)}受限 · ${_reason(denied.reason)}',
                    style: titleStyle,
                  ),
                  const SizedBox(height: CampusSpacing.micro),
                  Text(_deadline(denied.untilUtc), style: bodyStyle),
                  Text(
                    preservesDraft ? '草稿保留。申诉服务尚未接入。' : '申诉服务尚未接入。',
                    style: bodyStyle,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

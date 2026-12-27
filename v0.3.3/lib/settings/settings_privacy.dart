// X 风格「设置和隐私」页 + 「关于」页（本机体验版的本地选项）。
// 自包含：只依赖 Flutter SDK。清除数据通过回调交给 ForumStore。
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/onboarding/campus_sign_in.dart';
import 'package:tweaxy/usage/usage_health.dart';
import 'package:tweaxy/usage/usage_health_page.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/theme/x_theme.dart'
    show CampusPalette, XDims, kXFont, kXFontFallback;

const String kAppVersion = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: '0.3.3',
);
const int kAppBuild = int.fromEnvironment('APP_BUILD', defaultValue: 8);

/// 原版字符串（ui_strings_cn.txt 00026a31），原样保留换行。
const String kAboutBlurb = '非官方校园社区 · 本机体验版\n内含示例动态，内容仅存于此设备。';

/// TweaXy/cross-platform 的 MIT 许可证全文（Copyright (c) 2023 TweaXy）。
const String kTweaxyMitLicense = '''MIT License

Copyright (c) 2023 TweaXy

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.''';

/// X 的「设置和隐私」：顶部 AppBar（两行标题：设置 / @账号），
/// 搜索框占位，分组列表（图标 + 标题 + 灰色说明 + 右箭头）。
class SettingsPrivacyPage extends StatelessWidget {
  const SettingsPrivacyPage({
    super.key,
    required this.handle,
    required this.onClearLocalData,
    this.onOpenAccount,
  });

  /// 不带 @，例如 'rdfzer'
  final String handle;

  /// 总装实现：清空 SharedPreferences（campus.local save 空数据）并重置
  /// ForumStore 到示例数据。完成后本页会弹提示并返回首页。
  final Future<bool> Function() onClearLocalData;
  final VoidCallback? onOpenAccount;

  @override
  Widget build(BuildContext context) {
    unawaited(MediaPlaybackPreferences.ensureLoaded());
    final appearance = AppearanceScope.maybeOf(context);
    final usage = UsageHealthScope.maybeOf(context);
    final palette = CampusPalette.of(context);
    return Scaffold(
      backgroundColor: palette.background,
      appBar: _xAppBar(context, '设置', null),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
        children: [
          _SettingsGroup(
            children: [
              _SettingsTile(
                icon: Icons.person_outline,
                title: '你的账号',
                subtitle: '@$handle',
                onTap: onOpenAccount,
              ),
              _SettingsTile(
                icon: Icons.badge_outlined,
                title: '校园身份登录',
                value: '未核验',
                onTap: () => Navigator.of(context).push(
                  ForumMaterialPageRoute<void>(
                    builder: (routeContext) => CampusSignInPage(
                      localActionLabel: '返回本机体验',
                      onBack: () => Navigator.of(routeContext).maybePop(),
                      onLocalExperience: () =>
                          Navigator.of(routeContext).maybePop(),
                    ),
                  ),
                ),
              ),
              if (appearance != null) ...[
                _SettingsTile(
                  key: const Key('appearance-custom-entry'),
                  icon: Icons.palette_outlined,
                  title: '外观',
                  value: appearance.mode.label,
                  onTap: () => Navigator.of(context).push(
                    ForumMaterialPageRoute<void>(
                      builder: (_) => const AppearanceSettingsPage(),
                    ),
                  ),
                ),
                if (appearance.saveError != null)
                  _SettingsTile(
                    icon: Icons.refresh,
                    title: appearance.saveError!,
                    onTap: appearance.retrySave,
                  ),
              ],
              AnimatedBuilder(
                animation: Listenable.merge([
                  MediaPlaybackPreferences.dataSaver,
                  MediaPlaybackPreferences.loaded,
                ]),
                builder: (context, _) => SwitchListTile(
                  key: const Key('settings-data-saver'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  title: const Text('省流模式'),
                  subtitle: const Text('仅手动播放视频和 GIF'),
                  secondary: Icon(
                    Icons.data_saver_on_outlined,
                    size: 22,
                    color: palette.secondaryText,
                  ),
                  value: MediaPlaybackPreferences.dataSaver.value,
                  onChanged: MediaPlaybackPreferences.loaded.value
                      ? MediaPlaybackPreferences.setDataSaver
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _SettingsGroup(
            children: [
              if (usage != null)
                _SettingsTile(
                  icon: Icons.schedule_outlined,
                  title: '本机使用提醒',
                  onTap: () => Navigator.of(context).push(
                    ForumMaterialPageRoute<void>(
                      builder: (_) => UsageHealthPage(controller: usage),
                    ),
                  ),
                ),
              _SettingsTile(
                icon: Icons.lock_outline,
                title: '隐私和安全',
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => const AlertDialog(
                    title: Text('隐私和安全'),
                    content: Text(
                      '非官方本机体验版，帖子、群组和关注仅保存在此设备。未连接审核服务，不会实际公开到全校。',
                    ),
                  ),
                ),
              ),
              _SettingsTile(
                icon: Icons.notifications_none,
                title: '通知',
                value: '未连接服务',
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => const AlertDialog(
                    title: Text('通知'),
                    content: Text('本机体验版不会发送通知或群组邀请。'),
                  ),
                ),
              ),
              _SettingsTile(
                icon: Icons.logout,
                title: '退出登录',
                semanticsLabel: '退出登录，保留本机数据',
                key: const Key('settings-logout'),
                onTap: appearance == null
                    ? null
                    : () => _confirmLogout(context, appearance),
              ),
              _SettingsTile(
                icon: Icons.delete_outline,
                title: '清除本机数据',
                destructive: true,
                onTap: () => _confirmClear(context),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _SettingsTile(
            icon: Icons.info_outline,
            title: '关于人大附中论坛',
            value: 'v$kAppVersion',
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const AboutForumPage())),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout(
    BuildContext context,
    AppearanceController appearance,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('退出本机体验？'),
        content: const Text('回到校园身份登录页。帖子、私聊草稿、头像和设置仍保存在本机，不会清除数据。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    LocalReceipt.clear(context);
    // ForumApp replaces its Navigator at this session boundary so the old
    // private and editing routes cannot linger during a return animation.
    appearance.leaveLocalExperience();
  }

  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x665B7083),
      builder: (ctx) => Dialog(
        backgroundColor: CampusPalette.of(context).background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 40),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 原版字符串：'确认删除？' + '删除后无法恢复。'
                Text(
                  '确认删除？',
                  style: TextStyle(
                    fontFamily: kXFont,
                    fontFamilyFallback: kXFontFallback,
                    color: CampusPalette.of(context).primaryText,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '将清除本机个人资料（含头像和名片封面）、帖子、回复、社群、关注及使用记录，无法恢复。私聊记录不在此次范围，请在私聊页单独清除。',
                  style: TextStyle(
                    fontFamily: kXFont,
                    fontFamilyFallback: kXFontFallback,
                    color: CampusPalette.of(context).secondaryText,
                    fontSize: 15,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 24),
                _DialogPill(
                  text: '清除',
                  bg: CampusPalette.of(context).danger,
                  fg: CampusPalette.of(context).isDark
                      ? CampusPalette.of(context).background
                      : Colors.white,
                  onTap: () => Navigator.pop(ctx, true),
                ),
                const SizedBox(height: 12),
                _DialogPill(
                  text: '取消',
                  bg: Colors.transparent,
                  fg: CampusPalette.of(context).primaryText,
                  border: CampusPalette.of(context).strongBorder,
                  onTap: () => Navigator.pop(ctx, false),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final receipt = LocalReceipt.capture(context);
    final usage = context
        .getInheritedWidgetOfExactType<UsageHealthScope>()
        ?.controller;
    final forumCleared = await onClearLocalData();
    final usageCleared = forumCleared && (usage == null || await usage.clear());
    final cleared = forumCleared && usageCleared;
    if (!context.mounted || !(ModalRoute.isCurrentOf(context) ?? true)) return;
    if (!cleared) {
      receipt?.show('未能完整清除论坛及使用记录，请重试。');
      return;
    }
    // The confirmation belongs to the destination route, not an outgoing
    // bottom overlay that could cover Home's compose/navigation controls.
    LocalReceipt.popToRootWithReceipt(context, '本机论坛及使用记录已清除');
  }
}

/// 「关于」页：原版说明、版本、开源许可（TweaXy MIT 全文可展开）。
class AboutForumPage extends StatelessWidget {
  const AboutForumPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CampusPalette.of(context).background,
      appBar: _xAppBar(context, '关于', null),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, 20, 16, 4),
            child: Text(
              '人大附中论坛',
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: CampusPalette.of(context).primaryText,
                fontSize: 23,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Text(
              kAboutBlurb,
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: CampusPalette.of(context).secondaryText,
                fontSize: 15,
                height: 1.45,
              ),
            ),
          ),
          Divider(
            height: 0.5,
            thickness: 0.5,
            color: CampusPalette.of(context).divider,
          ),
          const _KV('版本', '$kAppVersion ($kAppBuild)'),
          const _KV('包名', 'campus.rdfz.forum'),
          Divider(
            height: 0.5,
            thickness: 0.5,
            color: CampusPalette.of(context).divider,
          ),
          const _SectionHeader('开源许可'),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              '本应用界面基于开源项目 TweaXy/cross-platform 修改，'
              '该项目以 MIT 许可证发布。',
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: CampusPalette.of(context).primaryText,
                fontSize: 15,
                height: 1.4,
              ),
            ),
          ),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              collapsedIconColor: CampusPalette.of(context).secondaryText,
              iconColor: CampusPalette.of(context).primaryText,
              title: Text(
                'TweaXy · MIT License',
                style: TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: CampusPalette.of(context).primaryText,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: SelectableText(
                    kTweaxyMitLicense,
                    style: TextStyle(
                      color: CampusPalette.of(context).secondaryText,
                      fontSize: 12,
                      height: 1.4,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ],
            ),
          ),
          ListTile(
            title: Text(
              'Flutter 及其他开源组件许可',
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: CampusPalette.of(context).primaryText,
                fontSize: 15,
              ),
            ),
            trailing: Icon(
              Icons.chevron_right,
              color: CampusPalette.of(context).secondaryText,
            ),
            onTap: () => showLicensePage(
              context: context,
              applicationName: '人大附中论坛',
              applicationVersion: kAppVersion,
            ),
          ),
        ],
      ),
    );
  }
}

PreferredSizeWidget _xAppBar(BuildContext context, String title, String? sub) {
  final textScaler = MediaQuery.textScalerOf(context);
  final titleHeight =
      (textScaler.scale(17) + (sub == null ? 0 : textScaler.scale(13))) * 1.4 +
      4;
  return AppBar(
    toolbarHeight: titleHeight.clamp(XDims.toolbarHeight, double.infinity),
    backgroundColor: CampusPalette.of(context).background,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    leading: BackButton(color: CampusPalette.of(context).primaryText),
    titleSpacing: 0,
    title: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontFamily: kXFont,
            fontFamilyFallback: kXFontFallback,
            color: CampusPalette.of(context).primaryText,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (sub != null)
          Text(
            sub,
            style: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: CampusPalette.of(context).secondaryText,
              fontSize: 13,
            ),
          ),
      ],
    ),
    bottom: PreferredSize(
      preferredSize: Size.fromHeight(0.5),
      child: Divider(
        height: 0.5,
        thickness: 0.5,
        color: CampusPalette.of(context).divider,
      ),
    ),
  );
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Material(
      color: CampusShape.paper(p),
      shape: RoundedRectangleBorder(
        borderRadius: CampusShape.radius(CampusShape.groupRadius),
        side: BorderSide(
          color: CampusShape.separator(p),
          width: CampusShape.hairline,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: CampusShape.hairline,
                thickness: CampusShape.hairline,
                color: CampusShape.separator(p),
                indent: 46,
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.semanticsLabel,
    this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle, value, semanticsLabel;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final c = destructive ? p.danger : p.primaryText;
    return Semantics(
      button: onTap != null,
      label: semanticsLabel,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: ShellContact(
          enabled: onTap != null,
          radius: 12,
          scale: 1,
          feedbackInsets: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 3,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 22,
                    color: destructive ? p.danger : p.secondaryText,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: c,
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            fontFamily: kXFont,
                            fontFamilyFallback: kXFontFallback,
                          ),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            style: TextStyle(
                              color: p.secondaryText,
                              fontSize: 13,
                              fontFamily: kXFont,
                              fontFamilyFallback: kXFontFallback,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (value != null)
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerRight,
                        widthFactor: 1,
                        child: ShellStateLabel(
                          value: value!,
                          style: TextStyle(
                            color: p.secondaryText,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  if (onTap != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: p.secondaryText,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _KV extends StatelessWidget {
  const _KV(this.k, this.v);
  final String k;
  final String v;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final labelStyle = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: p.primaryText,
      fontSize: 15,
    );
    final valueStyle = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: p.secondaryText,
      fontSize: 15,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stack =
              MediaQuery.textScalerOf(context).scale(15) > 22 ||
              constraints.maxWidth < 260;
          if (stack) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(k, style: labelStyle),
                const SizedBox(height: 4),
                Text(v, style: valueStyle),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(flex: 1, child: Text(k, style: labelStyle)),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: Text(v, style: valueStyle, textAlign: TextAlign.end),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);
  final String text;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: kXFont,
          fontFamilyFallback: kXFontFallback,
          color: CampusPalette.of(context).primaryText,
          fontSize: 20,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _DialogPill extends StatelessWidget {
  const _DialogPill({
    required this.text,
    required this.bg,
    required this.fg,
    required this.onTap,
    this.border,
  });
  final String text;
  final Color bg;
  final Color fg;
  final Color? border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      shape: StadiumBorder(
        side: border == null ? BorderSide.none : BorderSide(color: border!),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Center(
            child: Text(
              text,
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: fg,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

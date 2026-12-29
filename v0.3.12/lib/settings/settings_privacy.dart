import 'package:flutter/services.dart' show MethodChannel;
import 'settings_ink_glyph.dart';
import 'frame_sampling.dart';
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
  defaultValue: '0.3.12',
);
const int kAppBuild = int.fromEnvironment('APP_BUILD', defaultValue: 23);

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

class SettingsPrivacyPage extends StatefulWidget {
  const SettingsPrivacyPage({
    super.key,
    required this.handle,
    required this.onClearLocalData,
    this.onOpenAccount,
    this.name,
    this.avatar,
  });

  /// 不带 @，例如 'rdfzer'
  final String handle;

  /// 总装实现：清空 SharedPreferences（campus.local save 空数据）并重置
  /// ForumStore 到示例数据。完成后本页会弹提示并返回首页。
  final Future<bool> Function() onClearLocalData;
  final VoidCallback? onOpenAccount;
  final String? name;
  final Widget? avatar;

  @override
  State<SettingsPrivacyPage> createState() => _SettingsPrivacyPageState();
}

class _SettingsPrivacyPageState extends State<SettingsPrivacyPage> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    unawaited(MediaPlaybackPreferences.ensureLoaded());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _identity(CampusPalette p) => LayoutBuilder(
    builder: (context, constraints) {
      final name = widget.name ?? widget.handle;
      final handle = '@${widget.handle}';
      final base = DefaultTextStyle.of(context).style;
      final nameStyle = base.merge(
        TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 21,
          color: p.identityText,
        ),
      );
      final handleStyle = base.merge(
        TextStyle(color: p.identityText, fontSize: 14),
      );
      Size measure(String value, TextStyle style) {
        final painter = TextPainter(
          text: TextSpan(text: value, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
        )..layout();
        final size = painter.size;
        painter.dispose();
        return size;
      }

      // Keep the actual text and avatar in their natural reading order.
      final nameSize = measure(name, nameStyle);
      final handleSize = measure(handle, handleStyle);
      final available = constraints.maxWidth - 24 - 66 - 16;
      final horizontal =
          available >= 96 &&
          nameSize.width <= available &&
          handleSize.width <= available;
      final identity = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: horizontal
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Text(
            name,
            style: nameStyle,
            textAlign: horizontal ? TextAlign.start : TextAlign.center,
          ),
          Text(
            handle,
            style: handleStyle,
            textAlign: horizontal ? TextAlign.start : TextAlign.center,
          ),
        ],
      );
      final child = Semantics(
        button: widget.onOpenAccount != null,
        child: ShellContact(
          enabled: widget.onOpenAccount != null,
          radius: 16,
          scale: 1,
          wholeStateLayer: true,
          feedbackInsets: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 4,
          ),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onOpenAccount,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 18),
              child: horizontal
                  ? Row(
                      children: [
                        widget.avatar!,
                        const SizedBox(width: 16),
                        Expanded(child: identity),
                      ],
                    )
                  : Column(
                      children: [
                        widget.avatar!,
                        const SizedBox(height: 8),
                        identity,
                      ],
                    ),
            ),
          ),
        ),
      );

      // The existing compact-header fold ends at a 104dp scroll offset.
      // Only apply it if the entire row fits within that actual travel (8dp
      // list inset plus the header's 20dp padding and content). Taller or
      // stacked identities must scroll off naturally: opacity zero must
      // never leave a tappable, blank page region. Reduced mode always
      // uses the same natural scroll path.
      const foldTravel = 104.0;
      final textHeight = nameSize.height + handleSize.height;
      final compactHeight = 8 + 20 + (textHeight > 66 ? textHeight : 66);
      if (!horizontal ||
          compactHeight > foldTravel ||
          MediaQuery.disableAnimationsOf(context)) {
        return child;
      }
      return AnimatedBuilder(
        animation: _scroll,
        child: child,
        builder: (context, child) {
          final y = _scroll.hasClients ? _scroll.offset : 0.0;
          final fold = (y / foldTravel).clamp(0.0, 1.0);
          // Preserve the original compact header's finger-driven motion.
          return Transform.scale(
            alignment: Alignment.bottomCenter,
            scale: 1 - fold * .19 + (-y / 740).clamp(0.0, .08),
            child: Opacity(opacity: 1 - fold, child: child),
          );
        },
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final appearance = AppearanceScope.maybeOf(context);
    final usage = UsageHealthScope.maybeOf(context);
    final palette = CampusPalette.of(context);
    return Scaffold(
      backgroundColor: _settingsBackground(palette),
      appBar: _xAppBar(context, '设置', null, settings: true),
      body: ListView(
        controller: _scroll,
        padding: EdgeInsets.fromLTRB(
          12 + MediaQuery.paddingOf(context).left,
          8,
          12 + MediaQuery.paddingOf(context).right,
          20 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          if (widget.avatar != null) _identity(palette),
          _SettingsGroup(
            semanticLabel: '常用设置',
            children: [
              _SettingsTile(
                icon: Icons.person_outline,
                title: '你的账号',
                subtitle: widget.avatar == null
                    ? '@${widget.handle}'
                    : '资料、头像与名片',
                purposeParts: widget.avatar == null
                    ? null
                    : const ['资料', '头像', '名片'],
                identitySubtitle: widget.avatar == null,
                onTap: widget.onOpenAccount,
              ),
              _SettingsTile(
                icon: Icons.badge_outlined,
                title: appearance?.offlineLogin == true ? '校园身份' : '校园身份登录',
                value: appearance?.offlineLogin == true ? '离线版不可核验' : '未核验',
                onTap: appearance?.offlineLogin == true
                    ? () => showDialog<void>(
                        context: context,
                        builder: (dialog) => AlertDialog(
                          title: const Text('校园身份'),
                          content: const Text('此版本使用本地昵称登录，无法验证校园身份。'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(dialog),
                              child: const Text('知道了'),
                            ),
                          ],
                        ),
                      )
                    : () => Navigator.of(context).push(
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
                  subtitle: '主题、背景和动效',
                  purposeParts: const ['主题', '背景', '动效'],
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
              _SettingsTile(
                icon: Icons.lock_outline,
                title: '隐私和安全',
                subtitle: '数据保存与公开范围',
                purposeParts: const ['数据', '公开范围'],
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
                subtitle: '提醒与邀请',
                value: '未连接服务',
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => const AlertDialog(
                    title: Text('通知'),
                    content: Text('本机体验版不会发送通知或群组邀请。'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _SettingsGroup(
            semanticLabel: '使用偏好',
            children: [
              AnimatedBuilder(
                animation: Listenable.merge([
                  MediaPlaybackPreferences.dataSaver,
                  MediaPlaybackPreferences.loaded,
                ]),
                builder: (context, _) {
                  final ready = MediaPlaybackPreferences.loaded.value;
                  final saver = MediaPlaybackPreferences.dataSaver.value;
                  final playback = !ready
                      ? '读取中'
                      : saver
                      ? '仅手动播放'
                      : '可自动播放';
                  return ListTileTheme.merge(
                    minLeadingWidth: 30,
                    horizontalTitleGap: 12,
                    child: SwitchListTile(
                      key: const Key('settings-data-saver'),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                      ),
                      title: Text(
                        '省流模式',
                        style: TextStyle(
                          color: palette.primaryText,
                          fontWeight: FontWeight.w500,
                          fontSize: 16,
                        ),
                      ),
                      subtitle: Semantics(
                        label: '视频和 GIF $playback',
                        excludeSemantics: true,
                        child: Wrap(
                          spacing: 4,
                          children: [
                            for (final phrase in ['视频、GIF', playback])
                              Text(
                                phrase,
                                style: TextStyle(
                                  color: palette.secondaryText,
                                  fontSize: 13,
                                ),
                              ),
                          ],
                        ),
                      ),
                      secondary: _settingsGlyph(Icons.data_saver_on_outlined),
                      value: saver,
                      onChanged: ready
                          ? MediaPlaybackPreferences.setDataSaver
                          : null,
                    ),
                  );
                },
              ),
              if (usage != null)
                _SettingsTile(
                  icon: Icons.schedule_outlined,
                  title: '本机使用提醒',
                  subtitle: '使用时长与休息',
                  onTap: () => Navigator.of(context).push(
                    ForumMaterialPageRoute<void>(
                      builder: (_) => UsageHealthPage(controller: usage),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _SettingsGroup(
            semanticLabel: '关于',
            children: [
              _SettingsTile(
                icon: Icons.info_outline,
                title: '关于人大附中论坛',
                subtitle: '版本与开源许可',
                value: 'v$kAppVersion',
                onTap: () => Navigator.of(context).push(
                  ForumMaterialPageRoute<void>(
                    builder: (_) => const AboutForumPage(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _SettingsGroup(
            semanticLabel: '账户操作',
            children: [
              _SettingsTile(
                icon: Icons.logout,
                title: '退出登录',
                subtitle: '保留本机数据',
                semanticsLabel: '退出登录，保留本机数据',
                key: const Key('settings-logout'),
                onTap: appearance == null
                    ? null
                    : () => _confirmLogout(context, appearance),
              ),
              _SettingsTile(
                icon: Icons.delete_outline,
                title: '清除本机数据',
                subtitle: '清除后无法恢复',
                destructive: true,
                onTap: () => _confirmClear(context),
              ),
            ],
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
        content: Text(
          appearance.offlineLogin
              ? '回到登录页，已保存的内容和设置会保留。'
              : '回到校园身份登录页。帖子、私聊草稿、头像和设置仍保存在本机，不会清除数据。',
        ),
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
    final forumCleared = await widget.onClearLocalData();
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
  static final _package = const MethodChannel(
    'campus.local',
  ).invokeMethod<String>('packageName');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CampusPalette.of(context).canvas,
      appBar: _xAppBar(context, '关于', null),
      body: ListView(
        // AppBar already handles its own safe area. Keep all About content
        // including the version/actual license commands outside side cutouts.
        padding: EdgeInsets.only(
          left: MediaQuery.paddingOf(context).left,
          right: MediaQuery.paddingOf(context).right,
          bottom: 32,
        ),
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
          FutureBuilder<String?>(
            future: _package,
            builder: (_, snapshot) => _KV('包名', snapshot.data ?? '—'),
          ),
          Divider(
            height: 0.5,
            thickness: 0.5,
            color: CampusPalette.of(context).divider,
          ),
          const FrameSampling(),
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

PreferredSizeWidget _xAppBar(
  BuildContext context,
  String title,
  String? sub, {
  bool settings = false,
}) {
  final textScaler = MediaQuery.textScalerOf(context);
  final titleHeight =
      (textScaler.scale(17) + (sub == null ? 0 : textScaler.scale(13))) * 1.4 +
      4;
  return AppBar(
    toolbarHeight: titleHeight.clamp(XDims.toolbarHeight, double.infinity),
    centerTitle: true,
    scrolledUnderElevation: 0,
    backgroundColor: settings && !CampusPalette.of(context).hasBackdrop
        ? _settingsBackground(CampusPalette.of(context))
        : CampusPalette.of(context).background,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    leading: Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: settings
              ? CampusPalette.of(context).field
              : _panel(CampusPalette.of(context)),
        ),
        child: BackButton(color: CampusPalette.of(context).primaryText),
      ),
    ),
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
  );
}

// One optical family belongs to the existing settings commands. The
// chosen visual treatment is independent of actual command and theme state.
Widget _settingsGlyph(IconData icon) => SettingsInkGlyph(icon, seal: false);

Color _settingsBackground(CampusPalette p) => p.canvas;
Color _panel(CampusPalette p) {
  final base = p.isDark ? const Color(0xFF1A1B1F) : Colors.white;
  return p.hasBackdrop ? base.withValues(alpha: .81) : base;
}

/// Settings are commands, not a second arriving scene. The real route
/// still owns its paper turn and shadow. Each section exposes its actual
/// text and hit targets at their natural position as that route appears.
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children, required this.semanticLabel});
  final List<Widget> children;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final surface = p.isDark ? p.field : p.raisedSurface;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: semanticLabel,
      child: RepaintBoundary(
        child: Material(
          color: p.hasBackdrop ? surface.withValues(alpha: .90) : surface,
          borderRadius: BorderRadius.circular(p.panelRadius),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: CampusShape.hairline,
                    thickness: CampusShape.hairline,
                    color: p.divider.withValues(alpha: .62),
                    indent: 54,
                    endIndent: 12,
                  ),
                children[i],
              ],
            ],
          ),
        ),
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
    this.purposeParts,
    this.value,
    this.semanticsLabel,
    this.onTap,
    this.destructive = false,
    this.identitySubtitle = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle, value, semanticsLabel;
  final List<String>? purposeParts;
  final VoidCallback? onTap;
  final bool destructive, identitySubtitle;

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
          wholeStateLayer: true,
          scale: .978,
          feedbackInsets: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 3,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 53),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final base = DefaultTextStyle.of(context).style;
                  final titleStyle = base.merge(
                    TextStyle(
                      color: c,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                    ),
                  );
                  final subtitleStyle = base.merge(
                    TextStyle(
                      color: identitySubtitle
                          ? p.identityText
                          : p.secondaryText,
                      fontSize: 13,
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                    ),
                  );
                  final valueStyle = base.merge(
                    TextStyle(
                      color: icon == Icons.palette_outlined
                          ? p.selectionAccent
                          : p.secondaryText,
                      fontSize: 14,
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                    ),
                  );
                  double widthOf(String text, TextStyle style) {
                    final painter = TextPainter(
                      text: TextSpan(text: text, style: style),
                      textDirection: Directionality.of(context),
                      textScaler: MediaQuery.textScalerOf(context),
                      locale: Localizations.maybeLocaleOf(context),
                    )..layout();
                    final width = painter.width;
                    painter.dispose();
                    return width;
                  }

                  final contentWidth =
                      bounds.maxWidth - 42 - (onTap == null ? 0 : 26);
                  // A compact two-dimensional row becomes a reading column
                  // when real text needs the width. The glyph and arrow
                  // keep their visual alignment but never consume the word.
                  final inlineValue =
                      value != null &&
                      MediaQuery.textScalerOf(context).scale(16) < 24 &&
                      widthOf(title, titleStyle) +
                              widthOf(value!, valueStyle) +
                              12 <=
                          contentWidth;
                  Widget secondary() {
                    final words = purposeParts;
                    if (words == null)
                      return Text(subtitle!, style: subtitleStyle);
                    // Keep each real word together. Dots are small visual
                    // dividers, not full-width CJK characters taking space
                    // from 200% text. The whole original description is
                    // available to the same row's accessibility semantics.
                    return Semantics(
                      label: subtitle,
                      excludeSemantics: true,
                      child: Wrap(
                        spacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (var i = 0; i < words.length; i++)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(words[i], style: subtitleStyle),
                                if (i + 1 < words.length)
                                  Padding(
                                    padding: const EdgeInsets.only(left: 4),
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: subtitleStyle.color,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const SizedBox.square(
                                        dimension: 2.5,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    );
                  }

                  Widget liveValue() =>
                      ShellStateLabel(value: value!, style: valueStyle);
                  return Row(
                    children: [
                      _settingsGlyph(icon),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: titleStyle),
                            if (subtitle != null) secondary(),
                            if (value != null && !inlineValue)
                              Align(
                                alignment: Alignment.centerLeft,
                                heightFactor: 1,
                                child: liveValue(),
                              ),
                          ],
                        ),
                      ),
                      if (inlineValue) ...[
                        const SizedBox(width: 8),
                        liveValue(),
                      ],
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
                  );
                },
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

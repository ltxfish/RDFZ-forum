// X 风格「设置和隐私」页 + 「关于」页（本机体验版的本地选项）。
// 自包含：只依赖 Flutter SDK。清除数据通过回调交给 ForumStore。
import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

class _SC {
  static const bg = Color(0xFF000000);
  static const text = Color(0xFFE7E9EA);
  static const secondary = Color(0xFF71767B);
  static const divider = Color(0xFF2F3336);
  static const red = Color(0xFFF4212E);
  static const blue = Color(0xFF1D9BF0);
}

const String kAppVersion = '0.3.1';
const int kAppBuild = 5;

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
  final Future<void> Function() onClearLocalData;
  final VoidCallback? onOpenAccount;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _SC.bg,
      appBar: _xAppBar(context, '设置', '@$handle'),
      body: ListView(
        children: [
          const _SearchStub(),
          _SettingsTile(
            icon: Icons.person_outline,
            title: '你的账号',
            subtitle: '查看你的本机资料：昵称、简介和头像。',
            onTap: onOpenAccount,
          ),
          const _SettingsTile(
            icon: Icons.lock_outline,
            title: '隐私和安全',
            subtitle: '本机体验版不联网，帖子、群组和关注只保存在这台手机上。',
          ),
          const _SettingsTile(
            icon: Icons.notifications_none,
            title: '通知',
            subtitle: '本机体验版不会发送通知，也不会发送群组邀请。',
          ),
          _SettingsTile(
            icon: Icons.delete_outline,
            title: '清除本机数据',
            subtitle: '删除你发的帖子、回复、群组和关注，恢复成示例动态。',
            destructive: true,
            onTap: () => _confirmClear(context),
          ),
          _SettingsTile(
            icon: Icons.info_outline,
            title: '关于人大附中论坛',
            subtitle: '版本 $kAppVersion · 开源许可',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const AboutForumPage())),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x665B7083),
      builder: (ctx) => Dialog(
        backgroundColor: _SC.bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 40),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 原版字符串：'确认删除？' + '删除后无法恢复。'
              const Text('确认删除？',
                  style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                      color: _SC.text,
                      fontSize: 20,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              const Text('将清除本机上的所有帖子、回复、群组和关注。删除后无法恢复。',
                  style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                      color: _SC.secondary, fontSize: 15, height: 1.35)),
              const SizedBox(height: 24),
              _DialogPill(
                  text: '清除',
                  bg: _SC.red,
                  fg: Colors.white,
                  onTap: () => Navigator.pop(ctx, true)),
              const SizedBox(height: 12),
              _DialogPill(
                  text: '取消',
                  bg: Colors.transparent,
                  fg: _SC.text,
                  border: const Color(0xFF536471),
                  onTap: () => Navigator.pop(ctx, false)),
            ],
          ),
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await onClearLocalData();
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        backgroundColor: _SC.blue,
        behavior: SnackBarBehavior.floating,
        content: Text('本机数据已清除', style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: Colors.white)),
      ),
    );
    Navigator.of(context).popUntil((r) => r.isFirst);
  }
}

/// 「关于」页：原版说明、版本、开源许可（TweaXy MIT 全文可展开）。
class AboutForumPage extends StatelessWidget {
  const AboutForumPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _SC.bg,
      appBar: _xAppBar(context, '关于', null),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 20, 16, 4),
            child: Text('人大附中论坛',
                style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                    color: _SC.text,
                    fontSize: 23,
                    fontWeight: FontWeight.w800)),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Text(kAboutBlurb,
                style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                    color: _SC.secondary, fontSize: 15, height: 1.45)),
          ),
          const Divider(height: 0.5, thickness: 0.5, color: _SC.divider),
          const _KV('版本', '$kAppVersion ($kAppBuild)'),
          const _KV('包名', 'campus.rdfz.forum'),
          const Divider(height: 0.5, thickness: 0.5, color: _SC.divider),
          const _SectionHeader('开源许可'),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
                '本应用界面基于开源项目 TweaXy/cross-platform 修改，'
                '该项目以 MIT 许可证发布。',
                style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _SC.text, fontSize: 15, height: 1.4)),
          ),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              collapsedIconColor: _SC.secondary,
              iconColor: _SC.text,
              title: const Text('TweaXy · MIT License',
                  style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                      color: _SC.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w700)),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: SelectableText(kTweaxyMitLicense,
                      style: const TextStyle(
                          color: _SC.secondary,
                          fontSize: 12,
                          height: 1.4,
                          fontFamily: 'monospace')),
                ),
              ],
            ),
          ),
          ListTile(
            title: const Text('Flutter 及其他开源组件许可',
                style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _SC.text, fontSize: 15)),
            trailing:
                const Icon(Icons.chevron_right, color: _SC.secondary),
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
  return AppBar(
    backgroundColor: _SC.bg,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    leading: const BackButton(color: _SC.text),
    titleSpacing: 0,
    title: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                color: _SC.text, fontSize: 17, fontWeight: FontWeight.w700)),
        if (sub != null)
          Text(sub,
              style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _SC.secondary, fontSize: 13)),
      ],
    ),
    bottom: const PreferredSize(
      preferredSize: Size.fromHeight(0.5),
      child: Divider(height: 0.5, thickness: 0.5, color: _SC.divider),
    ),
  );
}

class _SearchStub extends StatelessWidget {
  const _SearchStub();
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: const Color(0xFF202327),
          borderRadius: BorderRadius.circular(20),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: const Row(children: [
          Icon(Icons.search, size: 18, color: _SC.secondary),
          SizedBox(width: 10),
          Text('搜索设置',
              style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _SC.secondary, fontSize: 15)),
        ]),
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final c = destructive ? _SC.red : _SC.text;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 22, color: destructive ? _SC.red : _SC.secondary),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                          color: c, fontSize: 15, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                          color: _SC.secondary, fontSize: 13, height: 1.35)),
                ],
              ),
            ),
            if (onTap != null)
              const Padding(
                padding: EdgeInsets.only(left: 8, top: 6),
                child: Icon(Icons.chevron_right, size: 20, color: _SC.secondary),
              ),
          ],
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(children: [
        Text(k, style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _SC.text, fontSize: 15)),
        const Spacer(),
        Text(v, style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, color: _SC.secondary, fontSize: 15)),
      ]),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);
  final String text;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(text,
          style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
              color: _SC.text, fontSize: 20, fontWeight: FontWeight.w800)),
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
          side: border == null ? BorderSide.none : BorderSide(color: border!)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Center(
            child: Text(text,
                style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                    color: fg, fontSize: 15, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }
}

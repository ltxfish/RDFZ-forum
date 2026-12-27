import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/profile/profile_image.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/media/attachment_feedback.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';

/// The profile editor only changes the current demo user's presentation.
/// Imported originals remain draft-owned until the durable profile write.
class LocalProfileEditor extends StatefulWidget {
  const LocalProfileEditor({super.key, required this.store});
  final ForumStore store;

  @override
  State<LocalProfileEditor> createState() => _LocalProfileEditorState();
}

class _LocalProfileEditorState extends State<LocalProfileEditor> {
  ForumStore get store => widget.store;
  late final _name = TextEditingController(text: store.me.name);
  late final _bio = TextEditingController(text: store.me.bio);
  final _nameFocus = FocusNode(), _bioFocus = FocusNode();
  late String? _avatar = store.me.avatarPath, _banner = store.me.bannerPath;
  final _imported = <String>{};
  final _import = AttachmentImportController();
  bool _busy = false;
  String? _failure;
  String? _picking;

  @override
  void dispose() {
    _import.dispose();
    _name.dispose();
    _bio.dispose();
    _nameFocus.dispose();
    _bioFocus.dispose();
    for (final path in _imported) {
      unawaited(store.discardPhoto(path));
    }
    super.dispose();
  }

  Future<void> _pick(bool avatar) async {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _picking = avatar ? 'avatar' : 'banner';
      _failure = null;
    });
    try {
      final path = await store.pickPhoto(progress: _import);
      if (path == null) return;
      if (!mounted || !Post.validNewPhotoPath(path) || !path.startsWith('/')) {
        await store.discardPhoto(path);
        if (mounted) setState(() => _failure = '无法使用该图片，请重新选择。');
        return;
      }
      _imported.add(path);
      setState(() {
        if (avatar) {
          _avatar = path;
        } else {
          _banner = path;
        }
      });
    } on PlatformException catch (error) {
      if (mounted && _import.phase != AttachmentImportPhase.failed)
        setState(() => _failure = error.message ?? '无法读取图片，请重试。');
    } catch (_) {
      if (mounted && _import.phase != AttachmentImportPhase.failed)
        setState(() => _failure = '无法读取图片，请重试。');
    } finally {
      if (mounted)
        setState(() {
          _busy = false;
          _picking = null;
        });
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_name.text.trim().isEmpty) {
      setState(() => _failure = '请输入昵称');
      _nameFocus.requestFocus();
      return;
    }
    if (_name.text.trim().runes.length > 24 || _bio.text.runes.length > 160) {
      setState(() => _failure = '昵称或简介过长，请缩短后保存。');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _failure = null;
      _busy = true;
    });
    final ok = await store.updateLocalProfile(
      _name.text,
      _bio.text,
      replaceImages: true,
      avatarPath: _avatar,
      bannerPath: _banner,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) _failure = '资料保存失败，已保留编辑内容，请重试。';
    });
    if (ok) {
      LocalReceipt.popWithReceipt<void>(
        context,
        null,
        '资料已保存在本机',
        tone: LocalReceiptTone.saved,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('编辑本机资料'),
          actions: [
            TextButton(
              key: const ValueKey('profile-save'),
              onPressed: _busy ? null : _save,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                shape: const StadiumBorder(),
              ),
              child: _busy && _picking == null
                  ? const Text('保存中')
                  : const Text('保存'),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            children: [
              AttachmentImportStatus(
                key: const ValueKey('profile-attachment-progress'),
                controller: _import,
              ),
              _mediaEditor(context),
              const SizedBox(height: 20),
              MotionTextField(
                key: const ValueKey('profile-name'),
                controller: _name,
                focusNode: _nameFocus,
                enabled: !_busy,
                maxLength: 24,
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _bioFocus.requestFocus(),
                style: TextStyle(fontSize: 17, color: p.primaryText),
                decoration: _profileField('昵称', p),
              ),
              const SizedBox(height: 10),
              MotionTextField(
                key: const ValueKey('profile-bio'),
                controller: _bio,
                focusNode: _bioFocus,
                enabled: !_busy,
                maxLength: 160,
                minLines: 2,
                maxLines: 5,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                style: TextStyle(
                  fontSize: 16,
                  height: 1.45,
                  color: p.primaryText,
                ),
                decoration: _profileField(
                  '简介',
                  p,
                ).copyWith(alignLabelWithHint: true),
              ),
              if (_busy && _picking == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      if (!reduce)
                        const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        Icon(
                          Icons.hourglass_top,
                          color: p.secondaryText,
                          size: 20,
                        ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(_picking == null ? '正在保存资料' : '正在读取本机图片'),
                      ),
                    ],
                  ),
                ),
              if (_failure != null)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(_failure!, style: TextStyle(color: p.danger)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _profileField(String label, CampusPalette p) =>
      InputDecoration(
        labelText: label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        filled: false,
        counterText: '',
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        labelStyle: TextStyle(fontSize: 14, color: p.secondaryText),
        floatingLabelStyle: TextStyle(fontSize: 17, color: p.secondaryText),
        border: UnderlineInputBorder(borderSide: BorderSide(color: p.divider)),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: p.divider),
        ),
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: p.schoolAccent, width: 1.3),
        ),
      );

  /// The editor previews the same cover/avatar relationship as the profile,
  /// rather than presenting two unrelated form boxes. Visible camera targets
  /// stay 48dp and never rely on a tiny text label or a color alone.
  Widget _mediaEditor(BuildContext context) {
    final p = CampusPalette.of(context);
    Widget image(String? path, IconData fallback) => path == null
        ? ColoredBox(
            color: p.field,
            child: Center(
              child: Icon(fallback, size: 30, color: p.secondaryText),
            ),
          )
        : ProfilePhoto(path: path, placeholder: fallback);

    // A small true circular camera mark at each image corner, not an
    // oversized white sticker. The original transparent 48dp target stays.
    Widget camera(bool avatar) => ShellContact(
      enabled: !_busy,
      radius: 16,
      feedbackSize: const Size.square(32),
      paintInkOverChild: true,
      scale: 1,
      child: SizedBox.square(
        dimension: 48,
        child: IconButton(
          key: ValueKey(avatar ? 'profile-pick-avatar' : 'profile-pick-banner'),
          tooltip: avatar ? '更换头像' : '更换名片封面',
          onPressed: _busy ? null : () => _pick(avatar),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          icon: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: p.background,
              border: Border.all(color: p.divider, width: .7),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.camera_alt_outlined,
              color: p.primaryText,
              size: 17,
            ),
          ),
          style: IconButton.styleFrom(
            minimumSize: const Size.square(48),
            maximumSize: const Size.square(48),
            padding: EdgeInsets.zero,
            shape: const CircleBorder(),
            overlayColor: Colors.transparent,
          ),
        ),
      ),
    );

    void remove(bool avatar) => setState(() {
      if (avatar) {
        _avatar = null;
      } else {
        _banner = null;
      }
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final coverHeight = (box.maxWidth / 3).clamp(100.0, 200.0);
            return SizedBox(
              height: coverHeight + 46,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: coverHeight,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: image(_banner, Icons.photo_outlined),
                    ),
                  ),
                  Positioned(right: 8, top: 8, child: camera(false)),
                  Positioned(
                    left: 12,
                    top: coverHeight - 42,
                    child: Container(
                      width: 88,
                      height: 88,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: p.background,
                      ),
                      child: ClipOval(
                        child: image(_avatar, Icons.person_outline),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 73,
                    top: coverHeight - 4,
                    child: camera(true),
                  ),
                ],
              ),
            );
          },
        ),
        if (_avatar != null || _banner != null)
          Wrap(
            spacing: 16,
            children: [
              if (_avatar != null)
                TextButton(
                  key: const ValueKey('profile-remove-avatar'),
                  onPressed: _busy ? null : () => remove(true),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    shape: const StadiumBorder(),
                    foregroundColor: p.secondaryText,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    textStyle: const TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  child: const Text('恢复默认头像'),
                ),
              if (_banner != null)
                TextButton(
                  key: const ValueKey('profile-remove-banner'),
                  onPressed: _busy ? null : () => remove(false),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    shape: const StadiumBorder(),
                    foregroundColor: p.secondaryText,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    textStyle: const TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  child: const Text('恢复默认封面'),
                ),
            ],
          ),
      ],
    );
  }
}

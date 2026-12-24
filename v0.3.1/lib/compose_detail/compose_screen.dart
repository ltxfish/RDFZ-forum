// X-style compose screen (发帖 / 回复).
//
// Layout follows X Android "compose post": top bar 取消 (left) + blue pill
// 发帖 (right); avatar column + multiline field; audience-style chip used as
// the 分区 picker; picked photo shown as a rounded colour card with ✕;
// bottom toolbar with media icons (blue) and the char-limit ring.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cd_common.dart';
import 'cd_store.dart';
import 'cd_style.dart';
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

class ComposeScreen extends StatefulWidget {
  const ComposeScreen({
    super.key,
    this.initialBoard = '全校',
    this.replyTo,
    this.groupId,
    this.groupName,
    this.pickPhotoOnOpen = false,
  });

  /// 0.3.1: FAB speed-dial 照片 — open the photo picker right away.
  final bool pickPhotoOnOpen;

  /// 0.3.1: posting inside a group — the post carries [groupId] and stays out
  /// of the public feed; the 分区 chip shows the group name instead.
  final String? groupId;
  final String? groupName;

  /// Board pre-selected (e.g. the feed tab the user came from).
  final String initialBoard;

  /// When set, the screen is in reply mode (hint 发布你的回复, button 回复).
  final CdPost? replyTo;

  /// Push helper. Resolves true when something was published.
  static Future<bool> open(
    BuildContext context, {
    String board = '全校',
    CdPost? replyTo,
    String? groupId,
    String? groupName,
    bool pickPhotoOnOpen = false,
  }) async {
    final r = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        fullscreenDialog: true,
        builder: (_) => ComposeScreen(
          initialBoard: board,
          replyTo: replyTo,
          groupId: groupId,
          groupName: groupName,
          pickPhotoOnOpen: pickPhotoOnOpen,
        ),
      ),
    );
    return r ?? false;
  }

  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();
  late String _board = kCdBoards.contains(widget.initialBoard)
      ? widget.initialBoard
      : kCdBoards.first;
  String? _photo;
  bool _picking = false;
  bool _posted = false;

  bool get _reply => widget.replyTo != null;
  int get _len => _text.text.characters.length;
  bool get _canPost =>
      (_text.text.trim().isNotEmpty || (!_reply && _photo != null)) && _len <= CdDims.charLimit;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focus.requestFocus();
      if (widget.pickPhotoOnOpen) _pickPhoto();
    });
  }

  @override
  void dispose() {
    if (!_posted) CdStore.discardPhoto(_photo);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    if (_picking || _reply) return;
    setState(() => _picking = true);
    try {
      final path = await CdStore.pickPhoto();
      if (path != null && mounted) {
        CdStore.discardPhoto(_photo);
        setState(() => _photo = path);
      }
    } on PlatformException catch (e) {
      if (mounted) cdToast(context, e.message ?? '无法打开图片');
    } catch (_) {
      if (mounted) cdToast(context, '无法打开图片');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _publish() {
    if (!_canPost) return;
    final body = _text.text.trim();
    if (_reply) {
      CdStore.addReply(widget.replyTo!.id, body);
    } else {
      CdStore.addPost(text: body, board: _board, image: _photo, groupId: widget.groupId);
    }
    _posted = true;
    HapticFeedback.lightImpact();
    Navigator.of(context).pop(true);
  }

  Future<void> _cancel() async {
    if (_text.text.trim().isEmpty && _photo == null) {
      Navigator.of(context).pop(false);
      return;
    }
    _focus.unfocus();
    final discard = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: CdColors.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(height: 8),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: CdColors.chipBorder,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: CdColors.error),
              title: Text(
                _reply ? '放弃这条回复' : '放弃这条帖子',
                style: const TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: CdColors.error,
                  fontSize: 16,
                ),
              ),
              onTap: () => Navigator.pop(c, true),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined, color: CdColors.text),
              title: const Text(
                '继续编辑',
                style: TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: CdColors.text,
                  fontSize: 16,
                ),
              ),
              onTap: () => Navigator.pop(c, false),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (discard == true && mounted) {
      Navigator.of(context).pop(false);
    } else {
      _focus.requestFocus();
    }
  }

  Future<void> _pickBoard() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: CdColors.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Text('选择分区', style: CdText.title),
            ),
            for (final b in kCdBoards)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(color: CdColors.blue, shape: BoxShape.circle),
                  child: Icon(_boardIcon(b), color: Colors.white, size: 22),
                ),
                title: Text(b, style: CdText.name.copyWith(fontSize: 16)),
                trailing: b == _board ? const Icon(Icons.check, color: CdColors.blue) : null,
                onTap: () => Navigator.pop(c, b),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _board = picked);
    _focus.requestFocus();
  }

  static IconData _boardIcon(String b) {
    switch (b) {
      case '本班级':
        return Icons.class_outlined;
      case '校园':
        return Icons.park_outlined;
      case '社团':
        return Icons.groups_outlined;
      default:
        return Icons.public;
    }
  }

  void _notYet() => cdToast(context, '本机体验版暂不支持');

  @override
  Widget build(BuildContext context) {
    final me = CdStore.me;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        backgroundColor: CdColors.bg,
        body: SafeArea(
          child: Column(
            children: <Widget>[
              _topBar(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(CdDims.sidePad, 4, CdDims.sidePad, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (_reply) _replyContext(),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          CdAvatar(me),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                if (!_reply) ...<Widget>[
                                  _boardChip(),
                                  const SizedBox(height: 6),
                                ] else
                                  _replyingTo(),
                                TextField(
                                  controller: _text,
                                  focusNode: _focus,
                                  maxLines: null,
                                  minLines: 3,
                                  keyboardType: TextInputType.multiline,
                                  cursorColor: CdColors.blue,
                                  style: CdText.compose,
                                  decoration: InputDecoration(
                                    isCollapsed: true,
                                    filled: false, // X composer: no field fill (theme fills search pills)
                                    contentPadding: const EdgeInsets.only(top: 8),
                                    border: InputBorder.none,
                                    hintText: _reply ? '发布你的回复' : '附中有什么新鲜事？',
                                    hintStyle: CdText.composeHint,
                                  ),
                                ),
                                if (_photo != null) ...<Widget>[
                                  const SizedBox(height: 12),
                                  CdMedia(
                                    _photo!,
                                    maxHeight: 360,
                                    onRemove: () {
                                      CdStore.discardPhoto(_photo);
                                      setState(() => _photo = null);
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              _bottomBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar() => SizedBox(
    height: 52,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: <Widget>[
          TextButton(
            onPressed: _cancel,
            style: TextButton.styleFrom(foregroundColor: CdColors.text),
            child: const Text(
              '取消',
              style: TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                fontSize: 16,
              ),
            ),
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: CdPill(label: _reply ? '回复' : '发帖', onTap: _canPost ? _publish : null),
          ),
        ],
      ),
    ),
  );

  /// Audience chip slot of X compose ("所有人 ▾") reused for 分区.
  Widget _boardChip() => InkWell(
    onTap: widget.groupId == null ? _pickBoard : null,
    borderRadius: BorderRadius.circular(999),
    child: Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: CdColors.chipBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            widget.groupId == null ? _board : (widget.groupName ?? '群组'),
            style: const TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: CdColors.blue,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 2),
          const Icon(Icons.keyboard_arrow_down, color: CdColors.blue, size: 18),
        ],
      ),
    ),
  );

  /// Thread line + original post preview above the reply composer (X style).
  Widget _replyContext() {
    final p = widget.replyTo!;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: CdDims.avatar,
            child: Column(
              children: <Widget>[
                CdAvatar(p.author),
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    color: CdColors.divider,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          p.author.name,
                          style: CdText.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (p.author.verified) const CdVerified(),
                      Flexible(
                        child: Text(
                          ' @${p.author.handle} · ${p.ago}',
                          style: CdText.muted,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(p.text, style: CdText.body, maxLines: 6, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _replyingTo() => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Text.rich(
      TextSpan(
        children: <InlineSpan>[
          const TextSpan(text: '回复 ', style: CdText.muted),
          TextSpan(
            text: '@${widget.replyTo!.author.handle}',
            style: const TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: CdColors.blue,
              fontSize: 15,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _bottomBar() {
    final typing = _len > 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (!_reply)
          const Padding(
            padding: EdgeInsets.fromLTRB(CdDims.sidePad, 6, CdDims.sidePad, 10),
            child: Row(
              children: <Widget>[
                Icon(Icons.public, color: CdColors.blue, size: 16),
                SizedBox(width: 6),
                Text(
                  '仅保存在本机',
                  style: TextStyle(
                    fontFamily: kXFont,
                    fontFamilyFallback: kXFontFallback,
                    color: CdColors.blue,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        const Divider(height: 1, thickness: 0.6, color: CdColors.divider),
        SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: <Widget>[
                _tool(Icons.image_outlined, _reply ? null : _pickPhoto, tip: '添加图片'),
                _tool(Icons.gif_box_outlined, _notYet),
                _tool(Icons.poll_outlined, _notYet),
                _tool(Icons.location_on_outlined, _notYet),
                const Spacer(),
                CdCharRing(length: _len),
                if (typing) ...<Widget>[
                  Container(
                    width: 1,
                    height: 28,
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    color: CdColors.divider,
                  ),
                  Container(
                    width: 24,
                    height: 24,
                    margin: const EdgeInsets.only(right: 10),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: CdColors.chipBorder),
                    ),
                    child: const Icon(Icons.add, size: 16, color: CdColors.blue),
                  ),
                ] else
                  const SizedBox(width: 10),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _tool(IconData icon, VoidCallback? onTap, {String? tip}) => IconButton(
    tooltip: tip,
    onPressed: onTap,
    visualDensity: VisualDensity.compact,
    icon: Icon(
      icon,
      size: 22,
      color: onTap == null || onTap == _notYet
          ? CdColors.blue.withValues(alpha: 0.5)
          : CdColors.blue,
    ),
  );
}

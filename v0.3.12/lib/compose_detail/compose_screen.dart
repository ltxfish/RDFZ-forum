import 'package:tweaxy/widgets/visual/forum_color.dart';
import 'package:tweaxy/widgets/motion/compose_portal.dart';
import 'package:tweaxy/media/media_contact.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/media/attachment_feedback.dart';
// Campus composer: audience is chosen explicitly; this build saves locally.

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';
import 'package:tweaxy/widgets/visual/campus_spacing.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/campus_flow/audience_copy.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/data/models.dart' show ForumStore;
import 'package:tweaxy/widgets/visual/campus_restriction_notice.dart';

import 'cd_common.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'cd_store.dart';
import 'cd_style.dart';
import 'discussion_motion.dart';
import 'reply_session.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/media/photo_mosaic.dart';
import 'package:tweaxy/widgets/motion/motion_attachment.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'package:tweaxy/widgets/motion/composer_input_growth.dart';
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

class ComposeScreen extends StatefulWidget {
  const ComposeScreen({
    super.key,
    this.initialBoard = '本班级',
    this.replyTo,
    this.groupId,
    this.groupName,
    this.pickPhotoOnOpen = false,
    this.pickVideoOnOpen = false,
    this.initialText = '',
    this.replyDraftStore,
  });

  /// 0.3.1: FAB speed-dial 照片 — open the photo picker right away.
  final bool pickPhotoOnOpen;
  final bool pickVideoOnOpen;
  final String initialText;

  /// When expanding the real compact reply, the full editor is another
  /// native view of that *same* session-bound draft, not a copied string.
  /// Other standalone composers keep their existing discard semantics.
  final ForumStore? replyDraftStore;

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
    String board = '本班级',
    CdPost? replyTo,
    String? groupId,
    String? groupName,
    bool pickPhotoOnOpen = false,
    bool pickVideoOnOpen = false,
    bool fromDock = false,
    String initialText = '',
    bool collapseToReply = false,
    VoidCallback? onReplyCollapseSettled,
  }) async {
    final replyDraftStore = collapseToReply && replyTo != null
        ? CdStore.of(context).forum
        : null;
    final route = ForumMaterialPageRoute<bool>(
      settings: fromDock
          ? const RouteSettings(name: ComposePortal.routeName)
          : null,
      fullscreenDialog: true,
      builder: (_) => ComposeScreen(
        initialBoard: board,
        replyTo: replyTo,
        groupId: groupId,
        groupName: groupName,
        pickPhotoOnOpen: pickPhotoOnOpen,
        pickVideoOnOpen: pickVideoOnOpen,
        initialText: initialText,
        replyDraftStore: replyDraftStore,
      ),
    );
    final r = await Navigator.of(context).push<bool>(route);
    // Returning the actual result must not wait for the exit animation.
    // The reader can immediately expose the durable reply and clear its
    // submission state. Only restoring native focus to its old EditableText
    // must wait for the outgoing native editor's actual route removal.
    if (replyDraftStore != null &&
        r != true &&
        onReplyCollapseSettled != null) {
      unawaited(route.completed.then<void>((_) => onReplyCollapseSettled()));
    }
    return r ?? false;
  }

  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  late final CdReplySession? _expandedReply =
      widget.replyDraftStore == null || widget.replyTo == null
      ? null
      : CdReplySession(widget.replyDraftStore!, widget.replyTo!.id);
  late final TextEditingController _text =
      _expandedReply?.controller ??
      TextEditingController(text: widget.initialText);
  late CdStore _store;
  CdStore? _draftOwner;
  bool _sessionClosed = false, _draftReleased = false;
  late final FocusNode _focus = _expandedReply?.focus ?? FocusNode();
  late String _board = kCdBoards.contains(widget.initialBoard)
      ? widget.initialBoard
      : '本班级';
  final List<String> _photos = [];
  String? _video;
  ForumFileAttachment? _file;
  final _attachmentImport = AttachmentImportController();
  Iterable<String> get _attachments sync* {
    yield* _photos;
    if (_video != null) yield _video!;
    if (_file != null) yield _file!.path;
  }

  bool get _hasAttachment =>
      _photos.isNotEmpty || _video != null || _file != null;
  bool _picking = false;
  bool _posted = false;
  bool _publishing = false;
  SendFeedbackPhase _publishPhase = SendFeedbackPhase.ready;
  SendOutcomeHandle? _publishOutcome;
  String? _previousText;
  bool _overlay = false;

  bool get _reply => widget.replyTo != null;
  bool get _school =>
      !_reply && requestsSchoolPublication(_board, groupId: widget.groupId);
  bool get _replyAllowed =>
      !_reply ||
      (_store.canDiscuss(widget.replyTo!.id) &&
          (_expandedReply?.allowed ?? true));
  bool get _groupAllowed =>
      widget.groupId == null || _store.forum.canReadGroupId(widget.groupId!);
  int get _len => _text.text.characters.length;
  CampusAction get _writeAction =>
      _reply ? CampusAction.replyPost : CampusAction.publishPost;
  bool get _restricted => !_store.forum.allowsCampusAction(_writeAction);
  bool get _canPost =>
      !_sessionClosed &&
      !_publishing &&
      !_store.forum.saveOutcomeUncertain &&
      _replyAllowed &&
      _groupAllowed &&
      !_restricted &&
      !_picking &&
      !composerHasComposition(_text) &&
      (_expandedReply?.canSend ?? true) &&
      (_text.text.trim().isNotEmpty || (!_reply && _hasAttachment)) &&
      _len <= CdDims.charLimit;

  @override
  void initState() {
    super.initState();
    _previousText = _text.text;
    _text.addListener(() {
      final edited = _previousText != _text.text;
      _previousText = _text.text;
      if (edited &&
          !_publishing &&
          (_publishPhase != SendFeedbackPhase.ready ||
              _publishOutcome?.isTerminal == true)) {
        _publishOutcome?.dismiss();
        _publishOutcome = null;
        if (mounted) setState(() => _publishPhase = SendFeedbackPhase.ready);
      }
      // Native field, send affordance and character ring own local controller
      // listeners. Selection-only motion cannot rebuild attachments/the page.
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.pickVideoOnOpen) {
        _pickVideo();
      } else if (widget.pickPhotoOnOpen) {
        _pickPhoto();
      } else {
        _focus.requestFocus();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = CdStore.of(context);
    ForumScope.of(context);
    _draftOwner ??= next;
    if (!_sessionClosed && !identical(_draftOwner!.forum, next.forum)) {
      // Account switch: no old text or selected pixels in the new scope's
      // first frame. An outstanding picker is cancelled; old bytes are
      // released only against the original owner/store.
      _sessionClosed = true;
      _publishOutcome?.dismiss();
      _publishOutcome = null;
      _releaseAttachmentDrafts();
      _photos.clear();
      _video = null;
      _file = null;
      unawaited(_attachmentImport.abort());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _focus.unfocus();
          _text.clear();
        }
      });
    }
    _store = next;
  }

  void _releaseAttachmentDrafts() {
    final owner = _draftOwner;
    if (_draftReleased || _posted || owner == null) return;
    _draftReleased = true;
    final paths = _attachments.toList();
    // A durable in-flight publication must keep all referenced files. The
    // original store's discardPhoto additionally checks its actual references.
    unawaited(() async {
      await owner.forum.lastSave;
      await owner.forum.lastSave;
      for (final path in paths) {
        await owner.discardPhoto(path);
      }
    }());
  }

  @override
  void dispose() {
    _publishOutcome?.dismiss();
    _releaseAttachmentDrafts();
    _attachmentImport.dispose();
    // The expanded session owns a separate real controller and focus;
    // disposing its view does not dispose the original reader's native input.
    if (_expandedReply != null) {
      _expandedReply.dispose();
    } else {
      _text.dispose();
      _focus.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhoto() => _pickAttachment(video: false);
  Future<void> _pickVideo() => _pickAttachment(video: true);

  bool _pickerOwnsActiveDraft(CdStore original) =>
      mounted &&
      !_sessionClosed &&
      identical(_store.forum, original.forum) &&
      !_restricted &&
      _groupAllowed &&
      (ModalRoute.isCurrentOf(context) ?? true);

  Future<void> _pickAttachment({required bool video}) async {
    if (_sessionClosed ||
        _picking ||
        _publishing ||
        _reply ||
        (!video && _photos.length >= 4))
      return;
    if (_restricted) return;
    final restoreFocus = _focus.hasFocus;
    _focus.unfocus();
    setState(() => _picking = true);
    final message = video ? '无法打开视频' : '无法打开图片';
    final store = _store;
    try {
      final path = video
          ? await store.pickVideo(progress: _attachmentImport)
          : await store.pickPhoto(progress: _attachmentImport);
      if (path == null) {
        if (restoreFocus && _pickerOwnsActiveDraft(store))
          _focus.requestFocus();
        return;
      }
      if (!_pickerOwnsActiveDraft(store)) {
        await store.discardPhoto(path);
        return;
      }
      if (!video && _photos.contains(path)) return;
      // A different media selection is a new candidate, not permission
      // to silently destroy an existing attachment. Confirm replacement
      // only after the new candidate was actually copied.
      final replacesPhoto = video && _photos.isNotEmpty;
      final replacesVideo = _video != null && _video != path;
      if (replacesPhoto || replacesVideo) {
        final original = replacesPhoto ? '${_photos.length} 张已选图片' : '已有视频';
        final replace = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(
              replacesPhoto
                  ? '改为视频？'
                  : video
                  ? '更换视频？'
                  : '改为图片？',
            ),
            content: Text('每帖可有一组图片或一个可预览视频。替换将移除$original，其他文件和文字仍保留。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('保留原附件'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('替换'),
              ),
            ],
          ),
        );
        if (!_pickerOwnsActiveDraft(store) || replace != true) {
          await store.discardPhoto(path);
          if (restoreFocus && _pickerOwnsActiveDraft(store))
            _focus.requestFocus();
          return;
        }
      }
      final replaced = video
          ? <String>[..._photos, if (_video != null) _video!]
          : <String>[if (_video != null) _video!];
      setState(() {
        if (video) {
          _photos.clear();
          _video = path;
        } else {
          _photos.add(path);
          _video = null;
        }
      });
      for (final old in replaced) {
        if (old != path) await store.discardPhoto(old);
      }
    } on PlatformException catch (e) {
      if (mounted &&
          !_sessionClosed &&
          _attachmentImport.phase != AttachmentImportPhase.failed)
        cdToast(context, e.message ?? message, tone: LocalReceiptTone.error);
    } catch (_) {
      if (mounted &&
          !_sessionClosed &&
          _attachmentImport.phase != AttachmentImportPhase.failed)
        cdToast(context, message, tone: LocalReceiptTone.error);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _pickFile() async {
    if (_sessionClosed ||
        _reply ||
        _restricted ||
        _picking ||
        _publishing ||
        _file != null)
      return;
    final store = _store;
    final restoreFocus = _focus.hasFocus;
    _focus.unfocus();
    setState(() => _picking = true);
    try {
      final file = await store.pickFile(progress: _attachmentImport);
      if (file == null) {
        if (restoreFocus && _pickerOwnsActiveDraft(store))
          _focus.requestFocus();
        return;
      }
      if (!_pickerOwnsActiveDraft(store)) {
        await store.discardPhoto(file.path);
        return;
      }
      setState(() => _file = file);
    } catch (_) {
      if (mounted &&
          !_sessionClosed &&
          _attachmentImport.phase != AttachmentImportPhase.failed) {
        cdToast(context, '读取文件失败，请重新选择', tone: LocalReceiptTone.error);
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _removeFile() {
    if (_publishing || _picking || _file == null) return;
    final path = _file!.path;
    setState(() => _file = null);
    unawaited(_store.discardPhoto(path));
  }

  void _removePhoto(int index) {
    if (_publishing || _picking || index < 0 || index >= _photos.length) return;
    final removed = _photos[index];
    setState(() => _photos.removeAt(index));
    unawaited(_store.discardPhoto(removed));
  }

  void _reorderPhotos(int from, int to) {
    if (_publishing || _picking || from < 0 || from >= _photos.length) return;
    if (to > from) to--;
    if (to < 0 || to >= _photos.length || from == to) return;
    setState(() {
      final item = _photos.removeAt(from);
      _photos.insert(to, item);
    });
    HapticFeedback.selectionClick();
  }

  void _removeVideo() {
    if (_publishing || _picking || _video == null) return;
    final removed = _video!;
    setState(() => _video = null);
    unawaited(_store.discardPhoto(removed));
  }

  void _explainPost() {
    if (_sessionClosed || _publishing) return;
    final reason = _store.forum.saveOutcomeUncertain
        ? ForumStore.storageUncertainEditorNotice
        : !_replyAllowed || !_groupAllowed
        ? '权限已变更'
        : _restricted
        ? '当前发言受限'
        : _picking
        ? '正在添加附件'
        : composerHasComposition(_text)
        ? '请先确认输入法选词'
        : _len > CdDims.charLimit
        ? '内容超出字数限制'
        : '请输入内容';
    if (!_store.forum.saveOutcomeUncertain &&
        _replyAllowed &&
        _groupAllowed &&
        !_restricted &&
        !_picking)
      _focus.requestFocus();
    LocalReceipt.capture(context)?.show(reason);
  }

  Future<void> _publish() async {
    if (!_canPost) return;
    final owner = _store;
    _publishOutcome?.dismiss();
    final outcome = _publishOutcome = SendOutcomeHandle.begin(
      context,
      message: '正在本机保存…',
      deferLocalLoader: true,
      localReceipt: true,
      intent: _reply
          ? SendOutcomeIntent.reply
          : _school
          ? SendOutcomeIntent.schoolApplication
          : SendOutcomeIntent.publish,
    );
    setState(() {
      _publishing = true;
      _publishPhase = SendFeedbackPhase.saving;
    });
    // Actual persistence and cleanup belong to the captured owner. A
    // replacement scope cannot render feedback or navigate with old results.
    final body = _text.text.trim(), school = _school;
    var ok = false;
    try {
      ok = _reply
          ? (_expandedReply != null
                ? await _expandedReply.send() != null
                : await owner.addReply(widget.replyTo!.id, body))
          : await owner.addPost(
              text: body,
              board: _board,
              photos: List.of(_photos),
              videoFile: _video,
              files: [if (_file != null) _file!],
              groupId: widget.groupId,
            );
    } catch (_) {}
    if (!mounted || _sessionClosed || !identical(owner.forum, _store.forum)) {
      outcome?.dismiss();
      return;
    }
    if (!ok && owner.forum.saveOutcomeUncertain) {
      setState(() {
        _publishing = false;
        _publishPhase = SendFeedbackPhase.ready;
      });
      // No confirmed native outcome: keep the draft and existing re-read
      // path. Do not show a success check or an ordinary no-commit failure.
      outcome?.dismiss();
      LocalReceipt.capture(context)?.show(
        ForumStore.storageUncertainEditorNotice,
        tone: LocalReceiptTone.error,
      );
      return;
    }
    if (!ok) {
      setState(() {
        _publishing = false;
        _publishPhase = _restricted || !_groupAllowed || !_replyAllowed
            ? SendFeedbackPhase.ready
            : SendFeedbackPhase.failed;
      });
      final message = !_groupAllowed
          ? '社群权限已失效，草稿仍在此处'
          : !_replyAllowed
          ? '讨论权限已失效，回复未保存'
          : _restricted
          ? '当前发言受限，草稿仍在此处'
          : '保存失败，草稿仍在此处，请重试';
      if (outcome != null) {
        outcome.fail(message);
      } else {
        LocalReceipt.capture(
          context,
        )?.show(message, tone: LocalReceiptTone.error);
      }
      return;
    }
    setState(() {
      _publishing = false;
      _publishPhase = SendFeedbackPhase.saved;
      _posted = true;
    });
    _focus.unfocus();
    HapticFeedback.lightImpact();
    final message = _reply
        ? '回复已保存在本机'
        : school
        ? '申请已保存在本班，尚未公开'
        : widget.groupId != null
        ? '已保存在本机群组'
        : '已保存在本班';
    // The actual return hands the existing ring to the destination route.
    // Disposing the old editor must not dismiss a legitimately transferred
    // success. Never pop an unrelated route if ownership has changed.
    _publishOutcome = null;
    ComposePortal.acknowledge(context);
    if (outcome?.completeAndPop(context, true, message) != true &&
        (ModalRoute.isCurrentOf(context) ?? true)) {
      LocalReceipt.popWithReceipt(
        context,
        true,
        message,
        tone: school ? LocalReceiptTone.pending : LocalReceiptTone.saved,
      );
    }
  }

  Future<void> _cancel() async {
    if (_publishing || _overlay) return;
    if (_expandedReply != null) {
      // A collapse is not a destructive discard. The live session keeps
      // committed text and native selection for the original reply field.
      // Do not silently turn an unfinished IME candidate into a ready draft.
      if (composerHasComposition(_text) && _replyAllowed) {
        _focus.requestFocus();
        LocalReceipt.capture(context)?.show('请先确认输入法选词');
        return;
      }
      _focus.unfocus();
      Navigator.of(context).pop(false);
      return;
    }
    if (_text.text.trim().isEmpty && !_hasAttachment) {
      Navigator.of(context).pop(false);
      return;
    }
    _overlay = true;
    final restoreFocus = _focus.hasFocus;
    _focus.unfocus();
    final discard = await showModalBottomSheet<bool>(
      context: context,
      sheetAnimationStyle: SceneMotion.sheet(context),
      backgroundColor: CdColors.of(context).sheet,
      barrierColor: CdColors.of(context).sheetScrim,
      shape: CdColors.of(context).sheetShape,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(height: 8),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: CdColors.of(context).chipBorder,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: CampusSpacing.related),
            ListTile(
              minTileHeight: CampusSpacing.minTouch,
              leading: Icon(
                Icons.delete_outline,
                color: CdColors.of(context).error,
              ),
              title: Text(
                _reply ? '放弃这条回复' : '放弃这条帖子',
                style: TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: CdColors.of(context).error,
                  fontSize: 16,
                ),
              ),
              onTap: () => Navigator.pop(c, true),
            ),
            ListTile(
              minTileHeight: CampusSpacing.minTouch,
              leading: Icon(
                Icons.edit_outlined,
                color: CdColors.of(context).text,
              ),
              title: Text(
                '继续编辑',
                style: TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: CdColors.of(context).text,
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
    if (!mounted) return;
    _overlay = false;
    if (discard == true) {
      Navigator.of(context).pop(false);
    } else if (restoreFocus) {
      _focus.requestFocus();
    }
  }

  Future<void> _pickBoard() async {
    if (_overlay || _publishing) return;
    _overlay = true;
    final restoreFocus = _focus.hasFocus;
    _focus.unfocus();
    final picked = await showModalBottomSheet<String>(
      context: context,
      sheetAnimationStyle: SceneMotion.sheet(context),
      backgroundColor: CdColors.of(context).sheet,
      barrierColor: CdColors.of(context).sheetScrim,
      shape: CdColors.of(context).sheetShape,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  CampusSpacing.section,
                  20,
                  CampusSpacing.micro,
                ),
                child: Text('发布范围', style: CdText.of(context).title),
              ),
              for (final b in ['本班级', '全校', '校园', '社团'])
                ListTile(
                  minTileHeight: CampusSpacing.minTouch,
                  minVerticalPadding: CampusSpacing.related,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  leading: Icon(
                    _boardIcon(b),
                    color: CdColors.of(context).muted,
                  ),
                  title: Text(
                    boardScopeLabel(b),
                    style: CdText.of(context).name.copyWith(fontSize: 16),
                  ),
                  selected: b == _board,
                  trailing: b == _board
                      ? Icon(Icons.check, color: CdColors.of(context).blue)
                      : null,
                  onTap: () => Navigator.pop(c, b),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    _overlay = false;
    if (picked != null && picked != _board) {
      setState(() => _board = picked);
      HapticFeedback.selectionClick();
    }
    if (restoreFocus) _focus.requestFocus();
  }

  static IconData _boardIcon(String b) => switch (b) {
    '本班级' => Icons.lock_outline,
    '校园' => Icons.park_outlined,
    '社团' => Icons.groups_outlined,
    _ => Icons.public,
  };

  Future<void> _showRules() async {
    if (_overlay || _publishing) return;
    _overlay = true;
    final restoreFocus = _focus.hasFocus;
    _focus.unfocus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      sheetAnimationStyle: SceneMotion.sheet(context),
      backgroundColor: CdColors.of(context).sheet,
      barrierColor: CdColors.of(context).sheetScrim,
      shape: CdColors.of(context).sheetShape,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            20,
            CampusSpacing.section,
            20,
            CampusSpacing.section,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('发布规则', style: CdText.of(context).title),
              const SizedBox(height: CampusSpacing.inset),
              Text('本班发帖无需预审。', style: CdText.of(context).body),
              const SizedBox(height: CampusSpacing.related),
              Text(
                '全校投稿先在本班留存至少 ${_store.dwellLabel}。',
                style: CdText.of(context).body,
              ),
              const SizedBox(height: CampusSpacing.related),
              Text(
                '拟接入 AI 审核；正文和班内评论均须通过审核。班内评论不会随帖公开。',
                style: CdText.of(context).body,
              ),
              const SizedBox(height: CampusSpacing.related),
              Text('含图片、视频或文件的投稿还需人工复核。', style: CdText.of(context).body),
              if (!_store.reviewConnected) ...[
                const SizedBox(height: CampusSpacing.related),
                Text('当前未连接审核服务，不会自动公开。', style: CdText.of(context).body),
              ],
              const SizedBox(height: CampusSpacing.inset),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.pop(c),
                  style: TextButton.styleFrom(
                    foregroundColor: CdColors.of(context).blue,
                  ),
                  child: const Text('知道了'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    _overlay = false;
    if (restoreFocus) _focus.requestFocus();
  }

  Widget _draftField() {
    final field = CdInputFrame(
      focus: _focus,
      openPaper: !_reply,
      padding: EdgeInsets.all(
        _reply ? CampusSpacing.related : CampusSpacing.inset,
      ),
      child: ComposerInputGrowth(
        controller: _text,
        alignment: _reply ? Alignment.topCenter : Alignment.bottomCenter,
        child: MotionTextField(
          controller: _text,
          inputFormatters: [
            TextInputFormatter.withFunction(
              (old, next) => _publishing ? old : next,
            ),
          ],
          focusNode: _focus,
          maxLines: null,
          minLines: _reply ? 1 : 3,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          cursorColor: CdColors.of(context).blue,
          style: CdText.of(context).compose,
          decoration: InputDecoration(
            isCollapsed: true,
            contentPadding: EdgeInsets.zero,
            filled: false,
            border: InputBorder.none,
            hintText: _reply ? '写下你的回复…' : '附中有什么新鲜事？',
            hintStyle: CdText.of(context).composeHint,
          ),
        ),
      ),
    );
    // A closed one-line reply frame follows the actual line. Its separate
    // touch surface is still at least 48dp; tapping its padding focuses
    // the same native editable without replacing text or selection.
    return !_reply
        ? field
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: _publishing ? null : _focus.requestFocus,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: CampusSpacing.minTouch,
              ),
              child: field,
            ),
          );
  }

  Widget _audienceRow() {
    final status = DiscussionValue(
      value: _school && !_store.reviewConnected ? '审核未连接 · 仅本机保存' : '仅本机保存',
      style: CdText.of(context).muted.copyWith(fontSize: 14),
    );
    if (!_school) {
      return Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: CampusSpacing.related,
        runSpacing: CampusSpacing.micro,
        children: [_boardChip(), status],
      );
    }
    // Scope and its actual rules belong on one control row. Keep the status
    // copy next to them rather than stranding a 48dp rules button on its own
    // row. At large text sizes the Wrap still lets both controls grow.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: CampusSpacing.micro,
          runSpacing: CampusSpacing.micro,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _boardChip(),
            TextButton(
              onPressed: _publishing ? null : _showRules,
              style: TextButton.styleFrom(
                foregroundColor: CdColors.of(context).blue,
                minimumSize: const Size(
                  CampusSpacing.minTouch,
                  CampusSpacing.minTouch,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: CampusSpacing.related,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: CampusShape.radius(CampusShape.contactRadius),
                ),
              ),
              child: const Text('发布规则'),
            ),
          ],
        ),
        const SizedBox(height: CampusSpacing.micro),
        status,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_sessionClosed)
      return Scaffold(
        appBar: AppBar(title: const Text('发帖')),
        body: const Center(child: Text('本机账户已切换，旧草稿已关闭。')),
      );
    final me = _store.me;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        backgroundColor: CdColors.of(context).palette.canvas,
        body: SafeArea(
          child: Column(
            children: <Widget>[
              _topBar(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    CdDims.sidePad,
                    4,
                    CdDims.sidePad,
                    16,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (_reply && _replyAllowed) _replyContext(),
                      if (!_reply) ...[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CdAvatar(me),
                            const SizedBox(width: CampusSpacing.related),
                            Expanded(child: _audienceRow()),
                          ],
                        ),
                        const SizedBox(height: CampusSpacing.inset),
                      ],
                      if (!_groupAllowed) ...[
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            '社群权限已失效，草稿保留。',
                            style: CdText.of(context).muted,
                          ),
                        ),
                        const SizedBox(height: CampusSpacing.related),
                      ],
                      if (_replyAllowed && _restricted) ...[
                        CampusRestrictionNotice(
                          restriction: _store.forum.campusRestriction,
                          action: _writeAction,
                          preservesDraft: true,
                        ),
                        const SizedBox(height: CampusSpacing.related),
                      ],
                      if (_replyAllowed)
                        _draftField()
                      else
                        Text('当前无法参与此讨论', style: CdText.of(context).body),
                      _attachmentPreview(),
                    ],
                  ),
                ),
              ),
              if (_reply) _replyStatusLine() else _bottomBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _attachmentPreview() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _mediaAttachmentPreview(),
      MotionAttachment(
        identity: _file?.path,
        enabled: !_picking && !_publishing,
        onRemove: _removeFile,
        child: _file == null
            ? null
            : ForumFileCard(
                name: _file!.name,
                bytes: _file!.bytes,
                onRemove: !_picking && !_publishing ? _removeFile : null,
              ),
      ),
      AttachmentImportStatus(controller: _attachmentImport),
    ],
  );

  Widget _mediaAttachmentPreview() {
    final editable = !_publishing && !_picking;
    final multi = _photos.length > 1;
    Widget? child;
    Object? identity;
    VoidCallback remove = () {};
    if (multi) {
      identity = 'draft-photos';
      child = ForumPhotoDraft(
        sources: List.of(_photos),
        onRemove: _removePhoto,
        onReorder: _reorderPhotos,
        onAdd: _pickPhoto,
        enabled: editable,
      );
    } else if (_photos.length == 1) {
      identity = _photos.single;
      remove = () => _removePhoto(0);
      child = Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(CampusShape.mediaRadius),
            child: AttachmentPhotoPreview(source: _photos.single),
          ),
          if (editable)
            Positioned(
              top: 0,
              right: 0,
              child: MediaIconContact(
                tooltip: '移除图片',
                onPressed: remove,
                onMedia: true,
                disc: const Color(0xAD000000),
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ),
        ],
      );
    } else if (_video != null) {
      identity = _video;
      remove = _removeVideo;
      child = Stack(
        children: [
          InlineForumVideo(
            key: ValueKey(_video),
            filePath: _video!,
            postId: 'draft-${_video!.hashCode}',
            autoplay: false,
          ),
          Positioned(
            top: 4,
            right: 4,
            child: MediaIconContact(
              tooltip: '移除视频',
              onPressed: editable ? remove : null,
              onMedia: true,
              disc: const Color(0xAD000000),
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ),
        ],
      );
    }
    return MotionAttachment(
      identity: identity,
      child: child,
      onRemove: remove,
      enabled: editable && !multi,
      allowSwipeRemove: _photos.length == 1,
    );
  }

  Widget _topBar() => SizedBox(
    height: 52,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: _expandedReply != null ? '收起回复' : '取消',
            onPressed: _publishing ? null : _cancel,
            icon: Icon(
              _expandedReply != null
                  ? Icons.close_fullscreen_rounded
                  : Icons.close,
              color: CdColors.of(context).text,
            ),
          ),
          Expanded(
            child: Text(
              _reply ? '回复帖子' : '发帖',
              style: CdText.of(context).title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _text,
              builder: (context, _, child) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _canPost || _publishing ? null : _explainPost,
                child: CdPill(
                  label: _reply
                      ? '回复'
                      : _school
                      ? '保存申请'
                      : '发布',
                  busy: _publishing,
                  compact:
                      _reply &&
                      MediaQuery.sizeOf(context).width <= 360 &&
                      MediaQuery.textScalerOf(context).scale(20) > 28,
                  phase: _restricted && !_publishing
                      ? SendFeedbackPhase.ready
                      : _publishPhase,
                  onTap: _canPost ? _publish : null,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  /// Compact scope control. The school choice is an application, not an
  /// immediate public send. A separate rules sheet avoids repeated tiny copy.
  Widget _boardChip() {
    final selectable = widget.groupId == null && !_publishing;
    final label = widget.groupId == null
        ? boardScopeLabel(_board)
        : _groupAllowed
        ? (widget.groupName ?? '本机群组')
        : '社群不可用';
    final c = CdColors.of(context);
    final corners = CampusShape.radius(24);
    return Semantics(
      button: selectable,
      label: selectable ? '选择发布范围' : null,
      child: Material(
        color: c.paperField,
        shape: RoundedRectangleBorder(
          borderRadius: corners,
          side: BorderSide(color: c.divider, width: CampusShape.outlineStroke),
        ),
        child: InkWell(
          onTap: selectable ? _pickBoard : null,
          borderRadius: corners,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: CampusSpacing.minTouch,
              minHeight: CampusSpacing.minTouch,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: CampusSpacing.inset,
                vertical: CampusSpacing.related,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    widget.groupId != null
                        ? Icons.groups_outlined
                        : _boardIcon(_board),
                    color: CdColors.of(context).muted,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: DiscussionValue(
                      value: label,
                      style: CdText.of(context).body,
                    ),
                  ),
                  if (selectable) ...[
                    const SizedBox(width: 4),
                    Icon(
                      Icons.keyboard_arrow_down,
                      color: CdColors.of(context).muted,
                      size: 18,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Thread line + original post preview above the reply composer (X style).
  Widget _replyContext() {
    final p = _store.post(widget.replyTo!.id)!;
    // On a narrow large-text composer, reflow the actual author identity
    // instead of truncating the user ID to an ambiguous prefix. Ordinary
    // density and the real role badge/metadata colors remain unchanged.
    final stackedIdentity =
        MediaQuery.sizeOf(context).width <= 360 &&
        MediaQuery.textScalerOf(context).scale(15) > 22;
    final authorName = Text(
      p.author.name,
      style: CdText.of(context).identity,
      overflow: stackedIdentity ? TextOverflow.visible : TextOverflow.ellipsis,
    );
    final badge = CampusIdentityBadge(authorId: p.author.id);
    final authorMeta = Text.rich(
      TextSpan(
        style: CdText.of(context).muted,
        children: [
          TextSpan(
            text: '${stackedIdentity ? '' : ' '}@${p.author.handle}',
            style: CdText.of(context).identityMeta,
          ),
          TextSpan(text: ' · ${p.ago}'),
        ],
      ),
      overflow: stackedIdentity ? TextOverflow.visible : TextOverflow.ellipsis,
    );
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
                    color: CdColors.of(context).divider,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: CampusSpacing.related),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: CampusSpacing.related),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (stackedIdentity) ...[
                    Row(
                      children: [
                        Flexible(child: authorName),
                        badge,
                      ],
                    ),
                    authorMeta,
                  ] else
                    Row(
                      children: [
                        Flexible(child: authorName),
                        badge,
                        Flexible(child: authorMeta),
                      ],
                    ),
                  const SizedBox(height: 2),
                  Text(
                    p.text,
                    style: CdText.of(context).body,
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Replies have no attachment toolbar. Keep the real persistence status and
  // length feedback near the keyboard, not a full-width empty loading-look
  // bar. The warning cannot scroll away with a long native editable.
  Widget _replyStatusLine() => ValueListenableBuilder<TextEditingValue>(
    valueListenable: _text,
    builder: (context, value, _) {
      final length = value.text.characters.length;
      final left = CdDims.charLimit - length;
      final closeToLimit = left <= CdDims.ringWarnAt;
      final text = left < 0
          ? '超${-left}字'
          : closeToLimit
          ? '余$left字'
          : '$length / ${CdDims.charLimit}';
      final status = CdText.of(context).muted;
      final countStyle = status.copyWith(
        color: left < 0 ? CdColors.of(context).error : status.color,
        fontWeight: closeToLimit ? FontWeight.w500 : FontWeight.w400,
      );
      return SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            CdDims.sidePad,
            CampusSpacing.micro,
            CdDims.sidePad,
            CampusSpacing.related,
          ),
          child: Semantics(
            key: const ValueKey('expanded-reply-length-state'),
            container: true,
            excludeSemantics: true,
            label:
                '仅本机保存。已输入 $length 字，最多 ${CdDims.charLimit} 字。'
                '${left < 0 ? '超出 ${-left} 字' : '剩余 $left 字'}',
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: CampusSpacing.related,
              runSpacing: CampusSpacing.micro,
              children: [
                Text('仅本机保存', style: status),
                if (closeToLimit) Text(text, style: countStyle),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _bottomBar() => Column(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Divider(height: 1, thickness: 0.6, color: CdColors.of(context).divider),
      SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: <Widget>[
              if (!_reply) ...[
                _tool(
                  Icons.image_outlined,
                  _picking || _publishing || _restricted || _photos.length >= 4
                      ? null
                      : _pickPhoto,
                  tip: '添加图片',
                ),
                _tool(
                  Icons.videocam_outlined,
                  _picking || _publishing || _restricted ? null : _pickVideo,
                  tip: '添加视频',
                ),
                _tool(
                  Icons.attach_file_rounded,
                  _picking || _publishing || _restricted || _file != null
                      ? null
                      : _pickFile,
                  tip: '添加文件',
                ),
              ],
              const Spacer(),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _text,
                builder: (_, value, child) =>
                    CdCharRing(length: value.text.characters.length),
              ),
              const SizedBox(width: 12),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _tool(IconData icon, VoidCallback? onTap, {String? tip}) {
    final tone = icon == Icons.image_outlined
        ? ForumTone.mint
        : icon == Icons.videocam_outlined
        ? ForumTone.violet
        : ForumTone.orange;
    final fg = tone.ink(CdColors.of(context).palette);
    final control = MediaIconContact(
      tooltip: tip ?? '',
      onPressed: onTap,
      foreground: fg,
      disc: fg.withValues(alpha: onTap == null ? .045 : .13),
      icon: Icon(icon, size: 22),
    );
    final route = ModalRoute.of(context)?.animation;
    if (route == null || MediaQuery.disableAnimationsOf(context))
      return control;
    final index = tone == ForumTone.mint
        ? 0
        : tone == ForumTone.violet
        ? 1
        : 2;
    // Stagger the attachment controls on the real route animation. Reverse
    // travel retraces the same path. The editor has no extra layout pass.
    final step = route.drive(
      CurveTween(
        curve: Interval(
          .19 + index * .09,
          .79 + index * .095,
          curve: Curves.easeOutBack,
        ),
      ),
    );
    return ScaleTransition(
      scale: step.drive(Tween(begin: .52, end: 1.0)),
      child: RotationTransition(
        turns: step.drive(Tween(begin: (index - 1) * .047, end: 0.0)),
        child: control,
      ),
    );
  }
}

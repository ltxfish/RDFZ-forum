import 'package:tweaxy/media/media_contact.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/media/gif_geometry.dart';
import 'package:tweaxy/theme/x_theme.dart';

/// A whole-file selection has a different lifecycle from any server upload.
/// Real byte progress is isolated to the small ring/label; the old draft stays
/// in place. All hit targets remain at least 48 dp.
class AttachmentImportStatus extends StatefulWidget {
  const AttachmentImportStatus({
    super.key,
    required this.controller,
    this.exporting = false,
  });
  final AttachmentImportController controller;
  final bool exporting;
  @override
  State<AttachmentImportStatus> createState() => _AttachmentImportStatusState();
}

class _AttachmentImportStatusState extends State<AttachmentImportStatus>
    with SingleTickerProviderStateMixin {
  final _row = GlobalKey();
  late final AnimationController _collapse;
  bool _wasShown = false, _reduced = false;
  double _exitHeight = 0;

  static bool _shown(AttachmentImportPhase phase) =>
      phase == AttachmentImportPhase.copying ||
      phase == AttachmentImportPhase.checking ||
      phase == AttachmentImportPhase.cancelling ||
      phase == AttachmentImportPhase.failed;

  @override
  void initState() {
    super.initState();
    _collapse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 110),
      value: 1,
    );
    _wasShown = _shown(widget.controller.phase);
    widget.controller.addListener(_phaseChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) {
      _collapse.stop();
      _exitHeight = 0;
    }
  }

  @override
  void didUpdateWidget(AttachmentImportStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_phaseChanged);
      _collapse.stop();
      _exitHeight = 0;
      _wasShown = _shown(widget.controller.phase);
      widget.controller.addListener(_phaseChanged);
    }
  }

  void _phaseChanged() {
    final shown = _shown(widget.controller.phase);
    if (shown == _wasShown) return;
    _wasShown = shown;
    if (shown || _reduced) {
      // A new real operation must be readable in its first frame. No fade
      // of the previous operation, and no size animation delaying its hit.
      _collapse.stop();
      _exitHeight = 0;
      return;
    }
    // Read the actually laid-out old status before the same controller
    // notification replaces it. Only this blank geometry survives; never
    // its loading text, cancellation command, semantics, or spinning ring.
    final box = _row.currentContext?.findRenderObject();
    _exitHeight = box is RenderBox && box.attached && box.hasSize
        ? box.size.height
        : 0;
    if (_exitHeight > 0) {
      _collapse.forward(from: 0);
    } else {
      _collapse.stop();
    }
    // The ListenableBuilder below consumes the same actual notification.
  }

  @override
  void dispose() {
    widget.controller.removeListener(_phaseChanged);
    _collapse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final c = widget.controller;
      final p = CampusPalette.of(context);
      final reduced = MediaQuery.disableAnimationsOf(context);
      final phase = c.phase;
      final show = _shown(phase);
      final label = switch (phase) {
        AttachmentImportPhase.copying => widget.exporting ? '正在另存副本' : '正在读取附件',
        AttachmentImportPhase.checking => '正在检查附件',
        AttachmentImportPhase.cancelling =>
          widget.exporting ? '正在取消另存' : '正在取消读取',
        AttachmentImportPhase.failed => c.error ?? '读取失败，请重新选择',
        _ => '',
      };
      final amount = phase == AttachmentImportPhase.copying && c.total != null
          ? '${attachmentSize(c.bytes)} / ${attachmentSize(c.total!)}'
          : phase == AttachmentImportPhase.copying && c.bytes > 0
          ? attachmentSize(c.bytes)
          : null;
      if (!show) {
        if (reduced || _exitHeight <= 0) {
          return const SizedBox.shrink(key: ValueKey('no-import'));
        }
        return AnimatedBuilder(
          animation: _collapse,
          builder: (_, __) => SizedBox(
            key: const ValueKey('no-import'),
            height:
                _exitHeight *
                (1 - Curves.easeOutCubic.transform(_collapse.value)),
          ),
        );
      }
      return KeyedSubtree(
        key: _row,
        child: RepaintBoundary(
          key: const ValueKey('attachment-import-state'),
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              padding: const EdgeInsets.fromLTRB(2, 4, 0, 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 26,
                    height: 36,
                    child: Center(
                      child: phase == AttachmentImportPhase.failed
                          ? Icon(
                              Icons.error_outline,
                              color: Theme.of(context).colorScheme.error,
                              size: 23,
                            )
                          : SizedBox(
                              width: 23,
                              height: 23,
                              child:
                                  reduced &&
                                      (c.fraction == null ||
                                          phase ==
                                              AttachmentImportPhase.checking)
                                  ? Icon(
                                      Icons.hourglass_top_rounded,
                                      color: p.secondaryText,
                                      size: 20,
                                    )
                                  : CircularProgressIndicator(
                                      value:
                                          phase ==
                                              AttachmentImportPhase.checking
                                          ? null
                                          : c.fraction,
                                      strokeWidth: 1.8,
                                      color: p.selectionAccent,
                                    ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            color: p.primaryText,
                            fontSize: 14,
                            height: 1.2,
                          ),
                        ),
                        if (amount != null)
                          Text(
                            amount,
                            style: TextStyle(
                              color: p.secondaryText,
                              fontSize: 13,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (c.canCancel)
                    MediaIconContact(
                      key: const ValueKey('cancel-attachment-import'),
                      tooltip: widget.exporting ? '取消另存附件' : '取消读取附件',
                      onPressed: c.cancel,
                      icon: const Icon(Icons.close_rounded, size: 19),
                    )
                  else if (phase == AttachmentImportPhase.failed)
                    MediaIconContact(
                      tooltip: '关闭读取失败提示',
                      onPressed: c.reset,
                      icon: const Icon(Icons.close_rounded, size: 19),
                    )
                  else
                    const SizedBox(width: 16),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Files are opaque local bytes, not image/video decoders or executable
/// content. No automatic launch, no hidden external URI or network access.
class ForumFileCard extends StatelessWidget {
  const ForumFileCard({
    super.key,
    required this.name,
    required this.bytes,
    this.onRemove,
    this.onSave,
    this.local = true,
    this.icon = Icons.insert_drive_file_outlined,
  });
  final String name;
  final int bytes;
  final VoidCallback? onRemove, onSave;
  final bool local;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final sizeText = attachmentSize(bytes);
    final metaStyle = TextStyle(
      fontSize: 13,
      height: 1.22,
      color: p.secondaryText,
    );
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.fromLTRB(2, 4, 0, 4),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Icon(icon, size: 22, color: p.secondaryText),
            ),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.24,
                    fontWeight: FontWeight.w500,
                    color: p.primaryText,
                  ),
                ),
                const SizedBox(height: 2),
                if (!local)
                  Text(sizeText, style: metaStyle, maxLines: 2)
                else
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final full = '$sizeText · 本机文件';
                      // This is an information group, not arbitrary CJK
                      // wrapping. Keep the normal actual one-line material
                      // exactly as before. If the real scaled line cannot
                      // fit, move the complete local-file label together
                      // onto its own natural line, with no orphan separator.
                      final measure = TextPainter(
                        text: TextSpan(
                          text: full,
                          style: DefaultTextStyle.of(
                            context,
                          ).style.merge(metaStyle),
                        ),
                        textDirection: Directionality.of(context),
                        textScaler: MediaQuery.textScalerOf(context),
                        maxLines: 1,
                      )..layout(maxWidth: constraints.maxWidth);
                      final fits = !measure.didExceedMaxLines;
                      measure.dispose();
                      if (fits) {
                        return Text(full, style: metaStyle, maxLines: 2);
                      }
                      return Semantics(
                        label: full,
                        excludeSemantics: true,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(sizeText, style: metaStyle),
                            Text('本机文件', style: metaStyle),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
          if (onSave != null)
            MediaIconContact(
              tooltip: '另存文件',
              onPressed: onSave,
              icon: const Icon(Icons.download_outlined, size: 21),
            ),
          if (onRemove != null)
            MediaIconContact(
              onPressed: onRemove,
              tooltip: '移除附件',
              icon: const Icon(Icons.close_rounded, size: 19),
            )
          else
            const SizedBox(width: 6),
        ],
      ),
    );
  }
}

/// The user chooses a new destination with the Android document picker.
/// It never opens the file in another app, uploads or grants whole-directory
/// access. Re-check authorization and cancel if the source record disappears.
Future<void> showAttachmentExport(
  BuildContext context, {
  required String name,
  required String mime,
  required int bytes,
  String? path,
  String? account,
  String? privateId,
  required Listenable authorization,
  required bool Function() allowed,
}) async {
  if (!allowed()) return;
  final expectedScope = context
      .getInheritedWidgetOfExactType<ForumScope>()
      ?.store;
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    sheetAnimationStyle: SceneMotion.sheet(context),
    builder: (_) => _AttachmentExportSheet(
      name: name,
      mime: mime,
      bytes: bytes,
      path: path,
      account: account,
      privateId: privateId,
      authorization: authorization,
      allowed: allowed,
      scopeStore: expectedScope,
    ),
  );
}

class _AttachmentExportSheet extends StatefulWidget {
  const _AttachmentExportSheet({
    required this.name,
    required this.mime,
    required this.bytes,
    this.path,
    this.account,
    this.privateId,
    required this.authorization,
    required this.allowed,
    this.scopeStore,
  });
  final String name, mime;
  final int bytes;
  final String? path, account, privateId;
  final Listenable authorization;
  final bool Function() allowed;
  final Object? scopeStore;
  @override
  State<_AttachmentExportSheet> createState() => _AttachmentExportSheetState();
}

class _AttachmentExportSheetState extends State<_AttachmentExportSheet> {
  final _progress = AttachmentImportController();
  late bool _allowed;
  bool _saved = false;
  @override
  void initState() {
    super.initState();
    _allowed = widget.allowed();
    widget.authorization.addListener(_check);
    _progress.addListener(_refresh);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final actual = context
        .dependOnInheritedWidgetOfExactType<ForumScope>()
        ?.store;
    if (_allowed &&
        widget.scopeStore != null &&
        !identical(actual, widget.scopeStore)) {
      _allowed = false;
      unawaited(_progress.abort());
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _check() {
    if (!_allowed || widget.allowed()) return;
    if (mounted) setState(() => _allowed = false);
    unawaited(_progress.abort());
  }

  Future<void> _save() async {
    if (!_allowed || !widget.allowed() || _progress.busy) return;
    setState(() => _saved = false);
    try {
      final result = await _progress.run(
        const MethodChannel('campus.local'),
        'exportAttachment',
        AttachmentKind.file,
        (value) => value == true,
        extra: {
          'name': widget.name,
          'mime': widget.mime,
          if (widget.path != null) 'path': widget.path!,
          if (widget.account != null) 'account': widget.account!,
          if (widget.privateId != null) 'id': widget.privateId!,
        },
      );
      if (mounted && _allowed && widget.allowed() && result == true)
        setState(() => _saved = true);
    } catch (_) {}
  }

  @override
  void dispose() {
    widget.authorization.removeListener(_check);
    _progress.removeListener(_refresh);
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final p = CampusPalette.of(c);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
        child: !_allowed
            ? const Padding(
                padding: EdgeInsets.all(16),
                child: Text('当前已无法访问这个附件。'),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('另存文件副本', style: Theme.of(c).textTheme.titleLarge),
                  const SizedBox(height: 10),
                  ForumFileCard(name: widget.name, bytes: widget.bytes),
                  const SizedBox(height: 8),
                  Text(
                    widget.account != null
                        ? '副本将保存到你主动选择的位置，可能由其他应用访问。原私聊记录不变。'
                        : '选择本机文件保存位置。原附件不变，不会自动打开文件。',
                    style: TextStyle(color: p.secondaryText),
                  ),
                  AttachmentImportStatus(
                    controller: _progress,
                    exporting: true,
                  ),
                  if (_saved)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: Text('副本已写入所选位置'),
                    ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _progress.busy || _saved ? null : _save,
                    child: Text(_saved ? '已另存' : '选择保存位置'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(c).pop(),
                    child: const Text('关闭'),
                  ),
                ],
              ),
      ),
    );
  }
}

/// An honest, stable-size local media preview; no perpetual skeleton shimmer.
/// Compact mosaic tiles use only an icon plus accessibility description.
class AttachmentPreviewPlaceholder extends StatelessWidget {
  const AttachmentPreviewPlaceholder({
    super.key,
    this.failed = false,
    this.compact = false,
    this.video = false,
  });
  final bool failed, compact, video;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final label = failed
        ? '无法预览附件'
        : video
        ? '正在预览视频'
        : '正在预览图片';
    return Semantics(
      label: label,
      child: ColoredBox(
        color: p.raisedSurface,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                failed
                    ? Icons.broken_image_outlined
                    : video
                    ? Icons.videocam_outlined
                    : Icons.image_outlined,
                color: p.secondaryText,
                size: compact ? 25 : 30,
              ),
              if (!compact) ...[
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(color: p.secondaryText, fontSize: 13),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class AttachmentPhotoPreview extends StatelessWidget {
  const AttachmentPhotoPreview({
    super.key,
    required this.source,
    this.maxHeight = 360,
  });
  final String source;
  final double maxHeight;
  @override
  Widget build(BuildContext context) => GifGeometryBuilder(
    source: source,
    builder: (context, wholeGif, aspect) => LayoutBuilder(
      builder: (_, c) {
        final width = c.maxWidth;
        final height = wholeGif
            ? gifPreviewSize(width, maxHeight, aspect).height
            : math.min(maxHeight, width * 9 / 16);
        return SizedBox(
          width: width,
          height: height,
          child: ColoredBox(
            color: CampusPalette.of(context).background,
            child: BoundedPhoto(
              image: localMediaProvider(source),
              fit: BoxFit.contain,
              width: width,
              height: height,
              loadingPlaceholder: const AttachmentPreviewPlaceholder(),
              errorBuilder: (_, __, ___) =>
                  const AttachmentPreviewPlaceholder(failed: true),
            ),
          ),
        );
      },
    ),
  );
}

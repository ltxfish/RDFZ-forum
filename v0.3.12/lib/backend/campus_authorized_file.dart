import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/backend/campus_media_repository.dart';
import 'package:tweaxy/media/media_contact.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';

/// No external open, fake download or arbitrary file path. All bytes come
/// from a new authenticated read of the exact server media id.
Future<void> openCampusAuthorizedFile(
  BuildContext context,
  CampusSessionController session,
  String mediaId, {
  String? name,
  bool Function()? allowed,
  Listenable? accessChanges,
}) async {
  if (session.session == null || !session.backend.configured) return;
  await Navigator.of(context).push<void>(
    ForumMaterialPageRoute<void>(
      builder: (_) => _AuthorizedTextFilePage(
        session: session,
        mediaId: mediaId,
        name: name ?? '文件附件',
        allowed: allowed,
        accessChanges: accessChanges,
      ),
    ),
  );
}

class CampusAuthorizedFile extends StatelessWidget {
  const CampusAuthorizedFile({
    super.key,
    required this.session,
    required this.mediaId,
    this.name,
    this.allowed,
    this.accessChanges,
  });
  final CampusSessionController session;
  final String mediaId;
  final String? name;
  final bool Function()? allowed;
  final Listenable? accessChanges;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return MediaContactRow(
      label: name ?? '文件附件',
      leading: Icon(
        Icons.insert_drive_file_outlined,
        size: 21,
        color: p.secondaryText,
      ),
      trailing: Icon(
        Icons.chevron_right_rounded,
        size: 18,
        color: p.secondaryText,
      ),
      onTap: session.session == null || allowed?.call() == false
          ? null
          : () => openCampusAuthorizedFile(
              context,
              session,
              mediaId,
              name: name,
              allowed: allowed,
              accessChanges: accessChanges,
            ),
    );
  }
}

class _AuthorizedTextFilePage extends StatefulWidget {
  const _AuthorizedTextFilePage({
    required this.session,
    required this.mediaId,
    required this.name,
    this.allowed,
    this.accessChanges,
  });
  final CampusSessionController session;
  final String mediaId, name;
  final bool Function()? allowed;
  final Listenable? accessChanges;
  @override
  State<_AuthorizedTextFilePage> createState() =>
      _AuthorizedTextFilePageState();
}

class _AuthorizedTextFilePageState extends State<_AuthorizedTextFilePage> {
  late final _cache = CampusMediaCache(widget.session);
  final _signal = CampusCancellation();
  String? _text, _error;
  bool get _allowed => _cache.valid && (widget.allowed?.call() ?? true);
  @override
  void initState() {
    super.initState();
    widget.session.addListener(_changed);
    widget.accessChanges?.addListener(_changed);
    unawaited(_load());
  }

  void _changed() {
    if (!mounted || _allowed) return;
    _signal.cancel();
    unawaited(_cache.close());
    setState(() {
      _text = null;
      _error = '当前无法查看附件。';
    });
  }

  Future<void> _load() async {
    CampusMaterializedMedia? file;
    try {
      if (!_allowed) return;
      file = await CampusMediaRepository(
        widget.session,
      ).materializeTextId(widget.mediaId, cache: _cache, cancellation: _signal);
      if (!mounted || !_allowed || file.path == null) return;
      final text = utf8.decode(await File(file.path!).readAsBytes());
      if (!mounted || !_allowed) return;
      setState(() => _text = text);
    } on FormatException {
      if (mounted && _allowed) setState(() => _error = '暂不支持预览此文件格式');
    } on CampusApiFailure catch (error) {
      if (mounted && _allowed)
        setState(
          () => _error = error.kind == CampusFailureKind.unsupported
              ? '暂不支持预览此文件格式'
              : error.message,
        );
    } catch (_) {
      if (mounted && _allowed) setState(() => _error = '文件读取失败');
    } finally {
      if (file != null) await file.close();
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_changed);
    widget.accessChanges?.removeListener(_changed);
    _signal.cancel();
    unawaited(_cache.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
    body: !_allowed
        ? const Center(child: Text('当前无法查看附件。'))
        : _error != null
        ? Center(child: Text(_error!))
        : _text == null
        ? const Center(child: CircularProgressIndicator())
        : SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: SelectableText(_text!),
          ),
  );
}

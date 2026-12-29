// Actual server discussion read/refresh/append component for post detail.
// The detail owner supplies an authorized projection and retains the optional
// draft across routes. Never fills missing/unavailable replies with demo data.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';
import 'campus_backend.dart';
import 'campus_feed_projection.dart';
import 'campus_publication_repository.dart';
import 'campus_publication_page.dart';

class CampusServerReplies extends StatefulWidget {
  const CampusServerReplies({
    super.key,
    required this.repository,
    required this.post,
    this.replyDraft,
    this.onPublication,
  });
  final CampusPublicationRepository repository;
  final CampusPostProjection post;

  /// Must be retained by the detail owner to resolve ambiguous submissions
  /// after a real back/navigation.
  final CampusServerPublicationDraft? replyDraft;
  final ValueChanged<CampusPublicationAck>? onPublication;

  @override
  State<CampusServerReplies> createState() => _CampusServerRepliesState();
}

class _CampusServerRepliesState extends State<CampusServerReplies> {
  final List<CampusServerReply> _items = [];
  CampusCancellation? _cancel;
  late int _epoch;
  late CampusServerPublicationDraft _draft;
  bool _loading = false, _loaded = false, _serverWrite = false, _denied = false;
  String? _cursor, _error;
  int _generation = 0;
  CampusPublicationRepository get _repo => widget.repository;
  bool get _authorized =>
      widget.post.access.read &&
      widget.post.access.readReplies &&
      _repo.session.isCurrent(_epoch);
  bool get _write =>
      _authorized &&
      !_denied &&
      _loaded &&
      _serverWrite &&
      widget.post.access.reply;

  CampusServerPublicationDraft _draftForPost() {
    final offered = widget.replyDraft;
    return offered != null && offered.reply?.post.id == widget.post.id
        ? offered
        : CampusServerPublicationDraft.reply(CampusReplyTarget(widget.post));
  }

  @override
  void initState() {
    super.initState();
    _epoch = _repo.session.epoch;
    _draft = _draftForPost();
    _draft.bind(_repo.session);
    _repo.session.addListener(_sessionChanged);
    if (_authorized) unawaited(_read());
  }

  @override
  void didUpdateWidget(covariant CampusServerReplies old) {
    super.didUpdateWidget(old);
    if (!identical(old.repository, widget.repository)) {
      old.repository.session.removeListener(_sessionChanged);
      _repo.session.addListener(_sessionChanged);
      _epoch = _repo.session.epoch;
      _reset();
      _draft = _draftForPost();
      _draft.bind(_repo.session);
      if (_authorized) unawaited(_read());
      return;
    }
    if (old.post.id != widget.post.id) {
      _reset();
      _draft = _draftForPost();
      _draft.bind(_repo.session);
      if (_authorized) unawaited(_read());
      return;
    }
    _draft.updateReplyTarget(CampusReplyTarget(widget.post));
    if (!_authorized) {
      _reset();
      return;
    }
    if (!old.post.access.readReplies ||
        old.post.revision != widget.post.revision) {
      _reset();
      unawaited(_read());
    }
  }

  void _reset() {
    _cancel?.cancel();
    _cancel = null;
    _generation++;
    _items.clear();
    _loading = false;
    _loaded = false;
    _cursor = null;
    _error = null;
    _serverWrite = false;
    _denied = false;
  }

  void _sessionChanged() {
    if (_repo.session.isCurrent(_epoch)) return;
    _reset();
    _draft.clear();
    if (mounted) setState(() {});
  }

  Future<void> _read({bool append = false}) async {
    if (!_authorized || _loading || (append && _cursor == null)) return;
    final generation = ++_generation;
    final signal = _cancel = CampusCancellation();
    final cursor = append ? _cursor : null;
    setState(() {
      _loading = true;
      _error = null;
      if (!append) {
        _items.clear();
        _loaded = false;
        _cursor = null;
        _serverWrite = false;
        _denied = false;
      }
    });
    try {
      final batch = await _repo.replies(
        widget.post,
        cursor: cursor,
        cancellation: signal,
      );
      if (!mounted ||
          generation != _generation ||
          !_authorized ||
          signal.isCancelled)
        return;
      final ids = _items.map((e) => e.reply.id).toSet();
      if (append && batch.items.any((e) => ids.contains(e.reply.id))) {
        throw const CampusApiFailure(CampusFailureKind.invalidResponse);
      }
      setState(() {
        _items.addAll(batch.items);
        _cursor = batch.nextCursor;
        _loaded = true;
        _serverWrite = batch.canReply;
        _denied = false;
      });
    } on CampusApiFailure catch (e) {
      if (!mounted ||
          generation != _generation ||
          !_authorized ||
          signal.isCancelled)
        return;
      setState(() {
        final denied =
            e.kind == CampusFailureKind.forbidden ||
            e.kind == CampusFailureKind.unauthenticated;
        if (denied || e.kind == CampusFailureKind.invalidResponse) {
          _items.clear();
          _loaded = false;
          _cursor = null;
          _serverWrite = false;
          _denied = denied;
        }
        _error = denied
            ? '讨论不可见'
            : e.kind == CampusFailureKind.unconfigured
            ? '服务暂不可用'
            : '加载失败';
      });
    } catch (_) {
      if (mounted && generation == _generation && _authorized) {
        setState(() => _error = '加载失败');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() {
          _loading = false;
          _cancel = null;
        });
      }
    }
  }

  Future<void> _reply() async {
    if (!_write) return;
    _draft.updateReplyTarget(CampusReplyTarget(widget.post));
    final result = await CampusServerComposePage.open(
      context,
      repository: _repo,
      draft: _draft,
    );
    if (!mounted || !_authorized || result == null) return;
    // The server may have invalidated the public parent after new discussion
    // material. Let the owner refresh its actual detail; also re-read the
    // authorized reply list rather than injecting a local row.
    _draft.updateReplyTarget(CampusReplyTarget(result.post));
    widget.onPublication?.call(result);
    if (mounted && _authorized) await _read();
  }

  @override
  void dispose() {
    _repo.session.removeListener(_sessionChanged);
    _cancel?.cancel();
    _generation++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    if (!_authorized)
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Text('讨论不可见'),
      );
    TextStyle meta = TextStyle(
      color: p.secondaryText,
      fontSize: 13,
      height: 1.35,
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '评论',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: p.primaryText,
                    fontFamily: kXFont,
                    fontFamilyFallback: kXFontFallback,
                  ),
                ),
              ),
              if (_write)
                TextButton(
                  onPressed: _reply,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: p.blue,
                  ),
                  child: const Text('回复'),
                ),
              IconButton(
                tooltip: '刷新回复',
                onPressed: _loading ? null : () => _read(),
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          for (final item in _items)
            Container(
              key: ValueKey('server-reply-${item.reply.id}'),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: p.divider, width: .5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        item.authorName,
                        style: TextStyle(
                          color: p.identityText,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          fontFamily: kXFont,
                          fontFamilyFallback: kXFontFallback,
                        ),
                      ),
                      CampusIdentityBadge(
                        authorId: item.reply.authorId,
                        verifiedRole: item.verifiedRole,
                        size: 14,
                      ),
                      Text(
                        '@${item.authorHandle}',
                        style: meta.copyWith(color: p.identityText),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.reply.text,
                    style: TextStyle(
                      color: p.primaryText,
                      fontSize: 16,
                      height: 1.45,
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                    ),
                  ),
                ],
              ),
            ),
          if (_error != null)
            CampusPublicationIssueView(
              message: _error!,
              action: _denied ? null : '重试',
              onAction: _loading || _denied
                  ? null
                  : () => _read(append: _loaded && _cursor != null),
            )
          else if (_loading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text('正在加载', style: meta),
            )
          else if (_loaded && _items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text('还没有回复', style: meta),
            )
          else if (_loaded && _cursor != null)
            Align(
              alignment: Alignment.center,
              child: TextButton(
                onPressed: () => _read(append: true),
                child: const Text('加载更多'),
              ),
            ),
        ],
      ),
    );
  }
}

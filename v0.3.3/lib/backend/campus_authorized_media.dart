import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/backend/campus_media_repository.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/media/media_contact.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';

/// No arbitrary URL and no credentials in a widget's URI. Read the opaque id
/// from the real backend, enforce actual image byte/MIME limits, and decode
/// through the existing bounded local-photo/GIF renderer.
class CampusAuthorizedImage extends StatelessWidget {
  const CampusAuthorizedImage({
    super.key,
    required this.session,
    required this.mediaId,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.allowed,
    this.accessChanges,
  });
  const CampusAuthorizedImage.fromId({
    Key? key,
    required CampusSessionController session,
    required String mediaId,
    BoxFit fit = BoxFit.cover,
    double? width,
    double? height,
    bool Function()? allowed,
    Listenable? accessChanges,
  }) : this(
         key: key,
         session: session,
         mediaId: mediaId,
         fit: fit,
         width: width,
         height: height,
         allowed: allowed,
         accessChanges: accessChanges,
       );

  final CampusSessionController session;
  final String mediaId;
  final BoxFit fit;
  final double? width, height;
  final bool Function()? allowed;
  final Listenable? accessChanges;

  @override
  Widget build(BuildContext context) => _AuthorizedAsset(
    session: session,
    mediaId: mediaId,
    kind: AttachmentKind.photo,
    fit: fit,
    width: width,
    height: height,
    allowed: allowed,
    accessChanges: accessChanges,
  );
}

/// The proposed backend currently exposes bounded authenticated content,
/// not a signed native seek/range streaming source. The real file is fetched
/// only after a user taps; media plays through the actual existing player.
/// This does not claim network autoplay or same-driver server fullscreen
/// before an authorized streaming/handoff contract is available.
class CampusAuthorizedVideo extends StatelessWidget {
  const CampusAuthorizedVideo({
    super.key,
    required this.session,
    required this.mediaId,
    this.aspectRatio = 16 / 9,
    this.allowed,
    this.accessChanges,
  });
  final CampusSessionController session;
  final String mediaId;
  final double aspectRatio;
  final bool Function()? allowed;
  final Listenable? accessChanges;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : 16 / 9,
    child: _AuthorizedAsset(
      session: session,
      mediaId: mediaId,
      kind: AttachmentKind.video,
      fit: BoxFit.contain,
      allowed: allowed,
      accessChanges: accessChanges,
    ),
  );
}

class _AuthorizedAsset extends StatefulWidget {
  const _AuthorizedAsset({
    required this.session,
    required this.mediaId,
    required this.kind,
    required this.fit,
    this.width,
    this.height,
    this.allowed,
    this.accessChanges,
  });
  final CampusSessionController session;
  final String mediaId;
  final AttachmentKind kind;
  final BoxFit fit;
  final double? width, height;
  final bool Function()? allowed;
  final Listenable? accessChanges;
  @override
  State<_AuthorizedAsset> createState() => _AuthorizedAssetState();
}

class _AuthorizedAssetState extends State<_AuthorizedAsset> {
  CampusMediaCache? _cache;
  CampusMaterializedMedia? _file;
  CampusCancellation? _signal;
  BoundedPhotoProvider? _provider;
  CampusRemoteSession? _captured;
  int _generation = 0;
  bool _loading = false, _requested = false, _failed = false;
  double? _fraction;
  bool get _allowed {
    if (!identical(_captured, widget.session.session) ||
        _captured == null ||
        !widget.session.backend.configured)
      return false;
    try {
      return widget.allowed?.call() ?? true;
    } catch (_) {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    _bind();
    if (widget.kind == AttachmentKind.photo) {
      _requested = true;
      unawaited(_load());
    }
  }

  void _bind() {
    _captured = widget.session.session;
    widget.session.addListener(_changed);
    widget.accessChanges?.addListener(_changed);
  }

  void _unbind(_AuthorizedAsset w) {
    w.session.removeListener(_changed);
    w.accessChanges?.removeListener(_changed);
  }

  @override
  void didUpdateWidget(covariant _AuthorizedAsset old) {
    super.didUpdateWidget(old);
    if (!identical(widget.session, old.session) ||
        widget.mediaId != old.mediaId ||
        widget.kind != old.kind ||
        !identical(widget.accessChanges, old.accessChanges)) {
      _unbind(old);
      _clear();
      _requested = widget.kind == AttachmentKind.photo;
      _bind();
      if (_requested) unawaited(_load());
    } else if (!_allowed) {
      _clear();
    }
  }

  void _changed() {
    if (!mounted) return;
    if (!_allowed) {
      _clear();
      setState(() {});
    } else if (_requested && _file == null && !_loading) {
      unawaited(_load());
    }
  }

  void _clear() {
    _generation++;
    _signal?.cancel();
    _signal = null;
    final provider = _provider;
    _provider = null;
    if (provider != null) unawaited(provider.evict().then<void>((_) {}));
    final file = _file;
    _file = null;
    if (file != null) unawaited(file.close());
    final cache = _cache;
    _cache = null;
    if (cache != null) unawaited(cache.close());
    _loading = false;
    _failed = false;
    _fraction = null;
  }

  Future<void> _load() async {
    if (!mounted || !_allowed || _loading) return;
    final generation = ++_generation;
    final cache = _cache ??= CampusMediaCache(widget.session);
    final signal = _signal = CampusCancellation();
    setState(() {
      _loading = true;
      _failed = false;
      _fraction = null;
    });
    CampusMaterializedMedia? opened;
    try {
      opened = await CampusMediaRepository(widget.session).materializeId(
        widget.mediaId,
        widget.kind,
        cache: cache,
        cancellation: signal,
        onProgress: (p) {
          if (mounted && generation == _generation && _allowed)
            setState(() => _fraction = p.fraction);
        },
      );
      if (!mounted || generation != _generation || !_allowed) return;
      final result = opened;
      setState(() {
        _file = result;
        _loading = false;
        _fraction = null;
      });
      opened = null;
    } catch (_) {
      if (mounted && generation == _generation && _allowed)
        setState(() {
          _failed = true;
          _loading = false;
          _fraction = null;
        });
    } finally {
      if (opened != null) await opened.close();
    }
  }

  @override
  void dispose() {
    _unbind(widget);
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final path = _allowed ? _file?.path : null;
    final photo = widget.kind == AttachmentKind.photo;
    Widget child;
    if (!_allowed) {
      child = ColoredBox(color: p.raisedSurface);
    } else if (path == null) {
      child = ColoredBox(
        color: p.raisedSurface,
        child: Center(
          child: _loading
              ? SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(
                    value: _fraction,
                    strokeWidth: 1.8,
                  ),
                )
              : MediaIconContact(
                  tooltip: _failed
                      ? '重新加载媒体'
                      : photo
                      ? '加载图片'
                      : '播放视频',
                  onPressed: () {
                    _requested = true;
                    unawaited(_load());
                  },
                  icon: Icon(
                    _failed
                        ? Icons.refresh_rounded
                        : photo
                        ? Icons.image_outlined
                        : Icons.play_arrow_rounded,
                  ),
                ),
        ),
      );
    } else if (photo) {
      child = LayoutBuilder(
        builder: (context, c) {
          final base = localMediaProvider(path);
          final budget = photoBudget(
            widget.width ?? (c.maxWidth.isFinite ? c.maxWidth : 320),
            widget.height ?? (c.maxHeight.isFinite ? c.maxHeight : 320),
            MediaQuery.devicePixelRatioOf(context),
            fit: widget.fit,
          );
          final provider = BoundedPhotoProvider(base, budget);
          if (_provider != provider) {
            final old = _provider;
            _provider = provider;
            if (old != null) unawaited(old.evict().then<void>((_) {}));
          }
          return BoundedPhoto(
            image: provider,
            width: widget.width,
            height: widget.height,
            fit: widget.fit,
          );
        },
      );
    } else {
      child = InlineForumVideo(
        filePath: path,
        postId: 'server-preview-${widget.mediaId}',
        autoplay: true,
        allowFullscreen: false,
      );
    }
    return SizedBox(width: widget.width, height: widget.height, child: child);
  }
}

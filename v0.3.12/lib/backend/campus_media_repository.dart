import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/backend/campus_media_types.dart';
import 'package:tweaxy/media/attachment_import.dart';

export 'campus_media_types.dart';

enum CampusUploadPurpose { directMessage, post, profile }

extension CampusUploadPurposeWire on CampusUploadPurpose {
  String get wireName => switch (this) {
    CampusUploadPurpose.directMessage => 'direct_message',
    CampusUploadPurpose.post => 'post',
    CampusUploadPurpose.profile => 'profile',
  };
}

enum CampusTransferPhase { preparing, transferring, verifying }

@immutable
class CampusTransferProgress {
  const CampusTransferProgress(this.phase, this.bytes, this.total);
  final CampusTransferPhase phase;
  final int bytes;
  final int? total;
  double? get fraction =>
      phase == CampusTransferPhase.transferring && total != null && total! > 0
      ? (bytes / total!).clamp(0.0, 1.0)
      : null;
}

/// A long byte stream must also be invalidated when logout or backend
/// replacement happens outside the controller.request() JSON calls.
class CampusMediaLease {
  CampusMediaLease(this.controller, CampusCancellation? cancellation)
    : signal = cancellation ?? CampusCancellation(),
      generation = controller.epoch,
      session =
          controller.session ??
          (throw const CampusApiFailure(CampusFailureKind.unauthenticated)),
      backend = controller.backend {
    if (!backend.configured) {
      throw const CampusApiFailure(CampusFailureKind.unconfigured);
    }
    controller.addListener(_changed);
  }

  final CampusSessionController controller;
  final CampusCancellation signal;
  final int generation;
  final CampusRemoteSession session;
  final CampusBackend backend;
  bool _closed = false;

  bool get current =>
      !_closed &&
      controller.isCurrent(generation) &&
      identical(controller.backend, backend) &&
      identical(controller.session, session);

  void _changed() {
    if (!current) signal.cancel();
  }

  void check() {
    if (!current) signal.cancel();
    signal.check();
  }

  void rejectAuth(CampusApiFailure error) {
    if (error.kind == CampusFailureKind.unauthenticated && current) {
      controller.clear();
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    controller.removeListener(_changed);
  }
}

/// Shared by the post, profile and direct-message server paths. No local
/// queue is a server acknowledgement. The original candidate remains a draft
/// until the caller's own message/post mutation is confirmed.
class CampusMediaRepository {
  const CampusMediaRepository(this.controller);
  final CampusSessionController controller;

  Future<CampusMediaRef> upload(
    CampusUploadCandidate candidate, {
    required CampusUploadPurpose purpose,
    String? targetId,
    String? profileSlot,
    required String mutationId,
    CampusCancellation? cancellation,
    ValueChanged<CampusTransferProgress>? onProgress,
  }) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{12,112}$').hasMatch(mutationId)) {
      throw const CampusApiFailure(CampusFailureKind.rejected);
    }
    if (purpose == CampusUploadPurpose.directMessage && targetId == null) {
      throw const CampusApiFailure(CampusFailureKind.rejected);
    }
    if (purpose == CampusUploadPurpose.profile &&
        (targetId == null ||
            !const {'avatar', 'banner'}.contains(profileSlot))) {
      throw const CampusApiFailure(CampusFailureKind.rejected);
    }
    if (purpose != CampusUploadPurpose.profile && profileSlot != null) {
      throw const CampusApiFailure(CampusFailureKind.rejected);
    }
    if (targetId != null) requireCampusResourceId(targetId);
    final lease = CampusMediaLease(controller, cancellation);
    String? uploadId;
    void report(CampusTransferPhase phase, int sent) {
      if (lease.current && !lease.signal.isCancelled) {
        onProgress?.call(CampusTransferProgress(phase, sent, candidate.bytes));
      }
    }

    try {
      lease.check();
      report(CampusTransferPhase.preparing, 0);
      final prepared = await controller.request(
        CampusOperation.prepareUpload,
        body: {
          ...candidate.metadata,
          'purpose': purpose.wireName,
          if (targetId != null) 'targetId': targetId,
          if (profileSlot != null) 'slot': profileSlot,
        },
        mutationId: '$mutationId-prepare',
        cancellation: lease.signal,
      );
      lease.check();
      uploadId = requireCampusResourceId(prepared['uploadId'], 'upload id');
      report(CampusTransferPhase.transferring, 0);
      final clock = Stopwatch()..start();
      var lastAt = -100, lastBytes = 0;
      final copied = await controller.upload(
        uploadId,
        candidate.openRead(),
        candidate.bytes,
        mutationId: '$mutationId-bytes',
        cancellation: lease.signal,
        onProgress: (sent, total) {
          if (total != candidate.bytes || sent < lastBytes || sent > total) {
            throw const CampusApiFailure(CampusFailureKind.invalidResponse);
          }
          lastBytes = sent;
          if (sent == total || clock.elapsedMilliseconds - lastAt >= 80) {
            lastAt = clock.elapsedMilliseconds;
            report(CampusTransferPhase.transferring, sent);
          }
        },
      );
      lease.check();
      // Local byte progress is not a durable server receipt. The content
      // endpoint must acknowledge the complete byte count before finalize.
      if (copied['receivedBytes'] != candidate.bytes) {
        throw const CampusApiFailure(CampusFailureKind.invalidResponse);
      }
      report(CampusTransferPhase.verifying, candidate.bytes);
      final finalized = await controller.request(
        CampusOperation.finalizeUpload,
        resourceId: uploadId,
        mutationId: '$mutationId-finalize',
        cancellation: lease.signal,
      );
      lease.check();
      final media = CampusMediaRef.fromJson(finalized['media']);
      if (media.bytes != candidate.bytes ||
          media.kind != candidate.kind ||
          media.mime != candidate.mime) {
        throw const CampusApiFailure(CampusFailureKind.invalidResponse);
      }
      return media;
    } on CampusApiFailure catch (e) {
      lease.rejectAuth(e);
      rethrow;
    } on FormatException {
      throw const CampusApiFailure(CampusFailureKind.invalidResponse);
    } on FileSystemException {
      throw const CampusApiFailure(CampusFailureKind.rejected);
    } finally {
      // Cancellation really stops reading/sending. If the same verified
      // session still exists, request cleanup separately; never use a revoked
      // session's token. A failed/uncertain network result is *not* cancelled
      // and retries keep the same idempotency keys. Server TTL owns orphan TTL.
      if (lease.signal.isCancelled && lease.current && uploadId != null) {
        unawaited(
          controller
              .request(
                CampusOperation.cancelUpload,
                resourceId: uploadId,
                mutationId: '$mutationId-cancel',
              )
              .then<void>((_) {}, onError: (Object _, StackTrace __) {}),
        );
      }
      lease.close();
    }
  }

  /// The backend authorizes every requested media resource; its response is
  /// streamed to a fresh app-private cache for the active viewing route.
  /// This is never a public URL, automatic download of the feed, or proof
  /// that the user has exported a permanent copy.
  Future<CampusMaterializedMedia> materialize(
    CampusMediaRef media, {
    required CampusMediaCache cache,
    CampusCancellation? cancellation,
    ValueChanged<CampusTransferProgress>? onProgress,
  }) => _materialize(
    media.id,
    media.kind,
    cache: cache,
    expected: media,
    cancellation: cancellation,
    onProgress: onProgress,
  );

  /// Feed/profile projections may know only the opaque server resource id and
  /// kind. Actual response headers and bounded bytes, not a constructed URL
  /// or assumed photo metadata, determine the preview file.
  Future<CampusMaterializedMedia> materializeId(
    String mediaId,
    AttachmentKind kind, {
    required CampusMediaCache cache,
    CampusCancellation? cancellation,
    ValueChanged<CampusTransferProgress>? onProgress,
  }) {
    if (kind == AttachmentKind.file) {
      throw const CampusApiFailure(CampusFailureKind.unsupported);
    }
    return _materialize(
      requireCampusResourceId(mediaId),
      kind,
      cache: cache,
      cancellation: cancellation,
      onProgress: onProgress,
    );
  }

  /// Opaque file resource from a production feed projection. Only supported
  /// textual content may enter the small, non-executing preview. No external
  /// open, downloads to public paths or standing permission to read other ids.
  Future<CampusMaterializedMedia> materializeTextId(
    String mediaId, {
    required CampusMediaCache cache,
    CampusCancellation? cancellation,
    ValueChanged<CampusTransferProgress>? onProgress,
  }) => _materialize(
    requireCampusResourceId(mediaId),
    AttachmentKind.file,
    cache: cache,
    cancellation: cancellation,
    onProgress: onProgress,
    textOnly: true,
  );

  Future<CampusMaterializedMedia> _materialize(
    String id,
    AttachmentKind kind, {
    CampusMediaRef? expected,
    bool textOnly = false,
    required CampusMediaCache cache,
    CampusCancellation? cancellation,
    ValueChanged<CampusTransferProgress>? onProgress,
  }) async {
    if (!cache.valid || !identical(cache.controller, controller)) {
      throw const CampusApiFailure(CampusFailureKind.cancelled);
    }
    final lease = CampusMediaLease(controller, cancellation);
    File? file;
    IOSink? sink;
    var success = false;
    try {
      lease.check();
      void report(CampusTransferProgress p) {
        if (lease.current && !lease.signal.isCancelled) onProgress?.call(p);
      }

      report(
        const CampusTransferProgress(CampusTransferPhase.preparing, 0, null),
      );
      final response = await controller.readMedia(
        id,
        cancellation: lease.signal,
      );
      lease.check();
      final length = response.length;
      final header = response.contentType
          ?.split(';')
          .first
          .trim()
          .toLowerCase();
      final maximum = textOnly
          ? 256 * 1024
          : kind == AttachmentKind.photo
          ? campusPhotoMaxBytes
          : campusMediaMaxBytes;
      final mime = expected?.mime ?? header;
      final allowedKind =
          expected != null ||
          switch (kind) {
            AttachmentKind.photo => const {
              'image/jpeg',
              'image/png',
              'image/gif',
              'image/webp',
            }.contains(mime),
            AttachmentKind.video => const {
              'video/mp4',
              'video/quicktime',
              'video/webm',
              'video/3gpp',
              'video/x-matroska',
            }.contains(mime),
            AttachmentKind.file =>
              textOnly &&
                  const {
                    'text/plain',
                    'text/markdown',
                    'text/csv',
                    'application/json',
                  }.contains(mime),
          };
      if (textOnly && (!allowedKind || (length != null && length > maximum))) {
        lease.signal.cancel();
        throw const CampusApiFailure(CampusFailureKind.unsupported);
      }
      if (mime == null ||
          !allowedKind ||
          (length != null &&
              (length <= 0 ||
                  length > maximum ||
                  expected != null && length != expected.bytes)) ||
          (expected != null &&
              header != null &&
              header != expected.mime &&
              header != 'application/octet-stream')) {
        lease.signal.cancel();
        throw const CampusApiFailure(CampusFailureKind.invalidResponse);
      }
      file = await cache.allocateMime(mime);
      lease.check();
      sink = file.openWrite();
      var received = 0;
      final clock = Stopwatch()..start();
      var previousAt = -100;
      final exact = expected?.bytes ?? length;
      Stream<List<int>> bounded() async* {
        await for (final chunk in response.bytes) {
          lease.check();
          received += chunk.length;
          if (received > (exact ?? maximum)) {
            throw CampusApiFailure(
              textOnly && exact == null
                  ? CampusFailureKind.unsupported
                  : CampusFailureKind.invalidResponse,
            );
          }
          yield chunk;
          if (clock.elapsedMilliseconds - previousAt >= 80 ||
              received == exact) {
            previousAt = clock.elapsedMilliseconds;
            report(
              CampusTransferProgress(
                CampusTransferPhase.transferring,
                received,
                exact,
              ),
            );
          }
        }
      }

      await sink.addStream(bounded());
      await sink.flush();
      await sink.close();
      sink = null;
      lease.check();
      if (received <= 0 ||
          exact != null && received != exact ||
          await file.length() != received) {
        throw const CampusApiFailure(CampusFailureKind.invalidResponse);
      }
      success = true;
      return CampusMaterializedMedia._(
        file,
        id,
        mime,
        received,
        cache,
        expected,
      );
    } on CampusApiFailure catch (e) {
      lease.rejectAuth(e);
      rethrow;
    } on FileSystemException {
      throw const CampusApiFailure(CampusFailureKind.rejected);
    } finally {
      if (!success) {
        lease.signal.cancel();
        if (sink != null) {
          try {
            await sink.close();
          } catch (_) {}
        }
        if (file != null) await cache.remove(file);
      }
      lease.close();
    }
  }
}

/// One private cache directory, scoped to a route/account epoch. Never retain
/// a user-independent downloaded file between authorizations.
class CampusMediaCache {
  CampusMediaCache(this.controller)
    : _generation = controller.epoch,
      _session = controller.session {
    controller.addListener(_sessionChanged);
  }

  final CampusSessionController controller;
  final int _generation;
  final CampusRemoteSession? _session;
  Future<Directory>? _opening;
  Directory? _directory;
  final Set<File> _files = {};
  bool _closed = false;
  Future<void>? _closing;
  int _nonce = 0;

  bool get valid =>
      !_closed &&
      _session != null &&
      controller.isCurrent(_generation) &&
      identical(controller.session, _session);

  void _sessionChanged() {
    if (!valid) unawaited(close());
  }

  Future<Directory> _newDirectory() async {
    final root = await Directory.systemTemp.resolveSymbolicLinks();
    // On Android insist on an app-private path. The test host uses its own
    // OS temp root; neither path can be set by a remote response.
    if (Platform.isAndroid &&
        !RegExp(
          r'^/data/(?:user(?:_de)?/[0-9]+/|data/)campus[.]rdfz[.]forum/cache(?:/|$)',
        ).hasMatch(root)) {
      throw const CampusApiFailure(CampusFailureKind.forbidden);
    }
    return Directory(root).createTemp('rdfz-server-media-');
  }

  Future<File> allocateMime(String mime) async {
    if (!valid) throw const CampusApiFailure(CampusFailureKind.cancelled);
    final dir = _directory ?? await (_opening ??= _newDirectory());
    if (!valid) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
      throw const CampusApiFailure(CampusFailureKind.cancelled);
    }
    _directory = dir;
    final suffix = switch (mime) {
      'image/jpeg' => 'jpg',
      'image/png' => 'png',
      'image/gif' => 'gif',
      'image/webp' => 'webp',
      'video/mp4' => 'mp4',
      'video/quicktime' => 'mov',
      'video/webm' => 'webm',
      'video/3gpp' => '3gp',
      'video/x-matroska' => 'mkv',
      _ => 'bin',
    };
    final file = File('${dir.path}/media_${++_nonce}.$suffix');
    _files.add(file);
    return file;
  }

  Future<void> remove(File file) async {
    if (!_files.remove(file)) return;
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    controller.removeListener(_sessionChanged);
    for (final file in List<File>.of(_files)) {
      await remove(file);
    }
    Directory? dir = _directory;
    if (dir == null) {
      try {
        dir = await _opening;
      } catch (_) {}
    }
    if (dir != null &&
        dir.path.split('/').last.startsWith('rdfz-server-media-')) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }
}

class CampusMaterializedMedia {
  CampusMaterializedMedia._(
    this._file,
    this.id,
    this.mime,
    this.bytes,
    this._cache,
    this.media,
  );
  final File _file;
  final String id, mime;
  final int bytes;
  final CampusMediaRef? media;
  final CampusMediaCache _cache;
  bool _closed = false;
  String? get path => !_closed && _cache.valid ? _file.path : null;
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _cache.remove(_file);
  }
}

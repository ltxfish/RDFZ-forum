import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/backend/campus_media_repository.dart';
import 'package:tweaxy/media/attachment_import.dart';

/// Reuse only the native user-selected file bridge. No ForumStore, old draft
/// JSON, seed identity, or old local queue is loaded by the production path.
Future<CampusUploadCandidate?> pickCampusForumAttachment(
  CampusSessionController session,
  AttachmentKind kind, {
  required AttachmentImportController progress,
  CampusCancellation? cancellation,
  MethodChannel channel = const MethodChannel('campus.local'),
}) async {
  final lease = CampusMediaLease(session, cancellation);
  String? selectedPath;
  CampusUploadCandidate? result;
  void abort() {
    progress.abort();
  }

  lease.signal.addListener(abort);
  Future<void> discard(String path) =>
      channel.invokeMethod<void>('discardPhoto', path);
  try {
    lease.check();
    if (kind == AttachmentKind.file) {
      final file = await progress.run(
        channel,
        'file',
        kind,
        (raw) => ForumFileAttachment.fromJson(raw as Map),
      );
      if (file == null) return null;
      selectedPath = file.path;
      lease.check();
      result = await CampusUploadCandidate.fromForum(
        path: file.path,
        kind: kind,
        name: file.name,
        mime: file.mime,
        bytes: file.bytes,
        discard: () => discard(file.path),
      );
    } else {
      final method = kind == AttachmentKind.photo ? 'photo' : 'video';
      final path = await progress.run(
        channel,
        method,
        kind,
        (raw) => raw as String,
      );
      if (path == null) return null;
      selectedPath = path;
      lease.check();
      result = await CampusUploadCandidate.fromForum(
        path: path,
        kind: kind,
        discard: () => discard(path),
      );
    }
    lease.check();
    return result;
  } catch (_) {
    if (result != null) {
      try {
        await result.discard();
      } catch (_) {}
    } else if (selectedPath != null) {
      try {
        await discard(selectedPath);
      } catch (_) {}
    }
    rethrow;
  } finally {
    lease.signal.removeListener(abort);
    lease.close();
  }
}

Future<CampusUploadCandidate?> pickCampusProfilePhoto(
  BuildContext context,
  CampusSessionController session, {
  required AttachmentImportController progress,
  CampusCancellation? cancellation,
}) => pickCampusForumAttachment(
  session,
  AttachmentKind.photo,
  progress: progress,
  cancellation: cancellation,
);

/// Convenience for a caller that doesn't maintain an editable image draft.
/// A caller that needs to retry without reselecting uses
/// pickCampusProfilePhoto + CampusMediaRepository.upload on its retained
/// candidate and stable mutation id instead.
Future<String?> pickAndUploadProfile(
  BuildContext context,
  CampusSessionController session,
  String purpose, {
  AttachmentImportController? progress,
  CampusCancellation? cancellation,
  ValueChanged<CampusTransferProgress>? onProgress,
}) async {
  if (!const {'avatar', 'banner'}.contains(purpose))
    throw const CampusApiFailure(CampusFailureKind.rejected);
  final signal = cancellation ?? CampusCancellation();
  final owner = session.session?.memberId;
  if (owner == null)
    throw const CampusApiFailure(CampusFailureKind.unauthenticated);
  final generation = session.epoch;
  final ownProgress = progress == null;
  final actualProgress = progress ?? AttachmentImportController();
  CampusUploadCandidate? candidate;
  try {
    candidate = await pickCampusProfilePhoto(
      context,
      session,
      progress: actualProgress,
      cancellation: signal,
    );
    if (candidate == null) return null;
    if (!session.isCurrent(generation) || session.session?.memberId != owner)
      throw const CampusApiFailure(CampusFailureKind.cancelled);
    final ref = await CampusMediaRepository(session).upload(
      candidate,
      purpose: CampusUploadPurpose.profile,
      targetId: owner,
      profileSlot: purpose,
      mutationId: newCampusMutationId(),
      cancellation: signal,
      onProgress: onProgress,
    );
    return ref.id;
  } finally {
    if (candidate != null) {
      try {
        await candidate.discard();
      } catch (_) {}
    }
    if (ownProgress) actualProgress.dispose();
  }
}

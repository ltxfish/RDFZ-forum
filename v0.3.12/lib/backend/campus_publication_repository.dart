// Proposed authenticated RDFZ v1 publication contract, not a discovered API.
// A transport 2xx is NOT a publication ACK. No ForumStore, local IDs, class
// guesses, optimistic posts, or client-clock promotion. Inject the shared
// authenticated controller and exact feed codec agreed with the service.
import 'package:characters/characters.dart';
import 'package:tweaxy/data/campus_identity.dart';
import 'campus_backend.dart';
import 'campus_feed_projection.dart';

enum CampusReviewPhase {
  classOnly,
  holding,
  queued,
  reviewing,
  needsHuman,
  blocked,
  approved,
}

enum CampusServerAction {
  publishPost,
  publishReply,
  follow,
  createCommunity,
  joinCommunity,
  sendMessage,
  moderate,
}

class CampusRemoteRestrictions {
  const CampusRemoteRestrictions._({
    required this.memberId,
    required this.revision,
    required this.permissions,
    this.reason,
    this.endsAt,
  });
  final String memberId;
  final int revision;
  final Map<CampusServerAction, bool> permissions;
  final String? reason;
  final DateTime? endsAt;

  // A deadline is information only. Never grant based on the phone clock.
  bool allows(CampusServerAction action) => permissions[action] == true;
}

class CampusPublishTarget {
  const CampusPublishTarget.classRoom()
    : kind = CampusAudienceKind.classRoom,
      communityId = null;
  const CampusPublishTarget.wholeSchool()
    : kind = CampusAudienceKind.wholeSchool,
      communityId = null;
  const CampusPublishTarget.community(this.communityId)
    : kind = CampusAudienceKind.community;
  final CampusAudienceKind kind;
  final String? communityId;
  bool get isApplication => kind == CampusAudienceKind.wholeSchool;

  Map<String, Object?> wire() {
    if (kind == CampusAudienceKind.community) {
      _inputId(communityId);
    } else if (communityId != null) {
      _reject();
    }
    return {
      'kind': kind.name,
      if (communityId != null) 'resourceId': communityId,
    };
  }
}

/// Read access and reply authorization originate from the same server
/// projection used by the actual feed/detail. No user-selectable role grants.
class CampusReplyTarget {
  const CampusReplyTarget(this.post);
  final CampusPostProjection post;
}

/// One explicit user intent. Payload and key are immutable and bound to an
/// authenticated account epoch. Retry only this exact object on an ambiguous
/// acknowledgement, never regenerate a key or mutate its payload.
class CampusPublicationIntent {
  CampusPublicationIntent._({
    required this.mutationId,
    required this.owner,
    required this.epoch,
    required this.text,
    required this.mediaIds,
    this.target,
    this.reply,
  });
  final String mutationId, owner, text;
  final int epoch;
  final List<String> mediaIds;
  final CampusPublishTarget? target;
  final CampusReplyTarget? reply;
  bool get isReply => reply != null;
}

class CampusReplyProjection {
  const CampusReplyProjection._({
    required this.id,
    required this.postId,
    required this.authorId,
    required this.revision,
    required this.text,
    required this.createdAt,
    required this.audience,
    required this.canEdit,
    required this.canDelete,
  });
  final String id, postId, authorId, text;
  final int revision;
  final DateTime createdAt;
  final CampusPostAudience audience;
  final bool canEdit, canDelete;
}

/// A server-authorized reply read projection. Roles are optional display
/// metadata from the authenticated projection, never permission grants.
class CampusServerReply {
  const CampusServerReply({
    required this.reply,
    required this.authorName,
    required this.authorHandle,
    this.verifiedRole,
  });
  final CampusReplyProjection reply;
  final String authorName, authorHandle;
  final CampusVerifiedRole? verifiedRole;
}

class CampusServerReplyBatch {
  const CampusServerReplyBatch({
    required this.postId,
    required this.postRevision,
    required this.canReply,
    required this.items,
    this.nextCursor,
  });
  final String postId;
  final int postRevision;
  final bool canReply;
  final List<CampusServerReply> items;
  final String? nextCursor;
}

class CampusPublicationAck {
  const CampusPublicationAck._({
    required this.mutationId,
    required this.post,
    required this.reviewPhase,
    required this.canEdit,
    required this.canDelete,
    this.reply,
  });
  final String mutationId;
  final CampusPostProjection post;
  final CampusReviewPhase reviewPhase;
  final bool canEdit, canDelete;
  final CampusReplyProjection? reply;

  /// For the authorized owning post, not a duplicated global HUD paragraph.
  String? get workflowLabel => switch (reviewPhase) {
    CampusReviewPhase.classOnly || CampusReviewPhase.approved => null,
    CampusReviewPhase.holding => '班内留存中',
    CampusReviewPhase.queued => '待审核',
    CampusReviewPhase.reviewing => '审核中',
    CampusReviewPhase.needsHuman => '待人工复核',
    CampusReviewPhase.blocked => '未通过审核',
  };
}

enum CampusPublicationIssueKind {
  unavailable,
  authentication,
  restricted,
  rejected,
  unknown,
  busy,
}

class CampusPublicationIssue {
  const CampusPublicationIssue(this.kind);
  final CampusPublicationIssueKind kind;
  bool get ambiguous => kind == CampusPublicationIssueKind.unknown;
  String get message => switch (kind) {
    CampusPublicationIssueKind.unavailable => '服务暂不可用',
    CampusPublicationIssueKind.authentication => '请重新登录',
    CampusPublicationIssueKind.restricted => '当前操作受限',
    CampusPublicationIssueKind.rejected => '未提交，请重试',
    CampusPublicationIssueKind.unknown => '结果待确认',
    CampusPublicationIssueKind.busy => '正在处理',
  };
}

class CampusPublicationResult {
  const CampusPublicationResult._(this.ack, this.issue);
  final CampusPublicationAck? ack;
  final CampusPublicationIssue? issue;
  bool get accepted => ack != null;
  factory CampusPublicationResult.accepted(CampusPublicationAck ack) =>
      CampusPublicationResult._(ack, null);
  factory CampusPublicationResult.issue(CampusPublicationIssueKind kind) =>
      CampusPublicationResult._(null, CampusPublicationIssue(kind));
}

class CampusPublicationRepository {
  CampusPublicationRepository(
    this.session, {
    this.codec = const ProposedCampusFeedCodec(),
  });
  final CampusSessionController session;
  final CampusFeedCodec codec;
  final Set<String> _inFlight = {};

  CampusRemoteSession _current() {
    if (!session.backend.configured) {
      throw const CampusApiFailure(CampusFailureKind.unconfigured);
    }
    return session.session ??
        (throw const CampusApiFailure(CampusFailureKind.unauthenticated));
  }

  bool owns(CampusPublicationIntent intent) =>
      session.isCurrent(intent.epoch) &&
      session.session?.memberId == intent.owner;

  CampusPublicationIntent preparePost({
    required CampusPublishTarget target,
    required String text,
    List<String> mediaIds = const [],
  }) {
    final member = _current();
    target.wire();
    final body = text.trim();
    if (body.characters.length > 280 ||
        (body.isEmpty && mediaIds.isEmpty) ||
        mediaIds.length > 5 ||
        mediaIds.toSet().length != mediaIds.length)
      _reject();
    for (final id in mediaIds) {
      _mediaInputId(id);
    }
    return CampusPublicationIntent._(
      mutationId: newCampusMutationId(),
      owner: member.memberId,
      epoch: session.epoch,
      text: body,
      mediaIds: List.unmodifiable(mediaIds),
      target: target,
    );
  }

  CampusPublicationIntent prepareReply({
    required CampusReplyTarget target,
    required String text,
  }) {
    final member = _current();
    final post = target.post;
    final body = text.trim();
    if (!post.access.read || !post.access.readReplies || !post.access.reply) {
      throw const CampusApiFailure(CampusFailureKind.forbidden);
    }
    if (body.isEmpty || body.characters.length > 280) _reject();
    _inputId(post.id);
    // Only a service-authorized class/community discussion may be written.
    if (post.audience.kind == CampusAudienceKind.classRoom &&
        (member.classId == null ||
            post.audience.resourceId != member.classId)) {
      throw const CampusApiFailure(CampusFailureKind.forbidden);
    }
    return CampusPublicationIntent._(
      mutationId: newCampusMutationId(),
      owner: member.memberId,
      epoch: session.epoch,
      text: body,
      mediaIds: const [],
      reply: target,
    );
  }

  /// Proposed GET /v1/me/restrictions. Missing flags are denied, not inferred
  /// from teacher badges, names, client clock, or a prior cached user.
  Future<CampusRemoteRestrictions> restrictions({
    CampusCancellation? cancellation,
  }) async {
    final member = _current();
    final raw = await session.request(
      CampusOperation.restrictions,
      cancellation: cancellation,
    );
    if (_wireId(raw['memberId']) != member.memberId) _invalid();
    final rev = _revision(raw['revision']);
    final rawPermissions = _map(raw['permissions']);
    final permissions = <CampusServerAction, bool>{};
    for (final action in CampusServerAction.values) {
      final value = rawPermissions[action.name];
      permissions[action] = value == null ? false : _flag(value);
    }
    DateTime? until;
    if (raw['endsAt'] != null) until = _time(raw['endsAt']);
    final reason = raw['reason'] == null
        ? null
        : _string(raw['reason'], max: 240);
    return CampusRemoteRestrictions._(
      memberId: member.memberId,
      revision: rev,
      permissions: Map.unmodifiable(permissions),
      reason: reason,
      endsAt: until,
    );
  }

  /// Proposed authenticated GET /v1/posts/{id}/replies. Reply read ACL
  /// is independent of reply write capability: a restriction on posting
  /// must never synthesize an empty or erase a legitimately readable page.
  Future<CampusServerReplyBatch> replies(
    CampusPostProjection post, {
    String? cursor,
    CampusCancellation? cancellation,
  }) async {
    final member = _current();
    if (!post.access.read ||
        !post.access.readReplies ||
        (post.audience.kind == CampusAudienceKind.classRoom &&
            !_sameClass(post.audience, member))) {
      throw const CampusApiFailure(CampusFailureKind.forbidden);
    }
    _inputId(post.id);
    if (cursor != null && (cursor.isEmpty || cursor.length > 4096)) _reject();
    final raw = await session.request(
      CampusOperation.postReplies,
      resourceId: post.id,
      query: {if (cursor != null) 'cursor': cursor},
      cancellation: cancellation,
    );
    if (_wireId(raw['postId']) != post.id) _invalid();
    final revision = _revision(raw['postRevision']);
    if (revision < post.revision) _invalid();
    final access = _map(raw['access']);
    if (!_flag(access['read'])) {
      throw const CampusApiFailure(CampusFailureKind.forbidden);
    }
    final canReply = _flag(access['reply']);
    final rows = raw['items'];
    if (rows is! List || rows.length > 100) _invalid();
    final items = <CampusServerReply>[];
    final seen = <String>{};
    for (final entry in rows) {
      final r = _map(entry);
      final id = _wireId(r['id']);
      if (!seen.add(id) || _wireId(r['postId']) != post.id) _invalid();
      final authorId = _wireId(r['authorId']);
      final author = _map(r['author']);
      if (_wireId(author['id']) != authorId) _invalid();
      final audience = _audience(r['audience']);
      if (post.audience.kind == CampusAudienceKind.community) {
        if (audience.kind != CampusAudienceKind.community ||
            audience.resourceId != post.audience.resourceId)
          _invalid();
      } else if (!_sameClass(audience, member)) {
        // The public parent does not make its class-only replies public.
        _invalid();
      }
      final perm = _map(r['access']);
      if (!_flag(perm['read'])) _invalid();
      final role = switch (author['role']) {
        'teacher' => CampusVerifiedRole.teacher,
        'schoolLeader' => CampusVerifiedRole.schoolLeader,
        'student' => CampusVerifiedRole.student,
        _ => null,
      };
      items.add(
        CampusServerReply(
          reply: CampusReplyProjection._(
            id: id,
            postId: post.id,
            authorId: authorId,
            revision: _revision(r['revision']),
            text: _string(r['text'], max: 50000, empty: false),
            createdAt: _time(r['createdAt']),
            audience: audience,
            canEdit: _flag(perm['edit']),
            canDelete: _flag(perm['delete']),
          ),
          authorName: _string(author['name'], max: 160, empty: false),
          authorHandle: _string(author['handle'], max: 160, empty: false),
          verifiedRole: role,
        ),
      );
    }
    final next = raw['nextCursor'] == null
        ? null
        : _string(raw['nextCursor'], max: 4096, empty: false);
    if (next != null && next == cursor) _invalid();
    return CampusServerReplyBatch(
      postId: post.id,
      postRevision: revision,
      canReply: canReply && post.access.reply,
      items: List.unmodifiable(items),
      nextCursor: next,
    );
  }

  /// Mutations are committed only by a matching, complete, authoritative ACK.
  /// Network/timeout/malformed success are *ambiguous*, not definite failures;
  /// the caller must retain payload and key for an idempotent replay.
  Future<CampusPublicationResult> execute(
    CampusPublicationIntent intent, {
    CampusCancellation? cancellation,
  }) async {
    if (!session.backend.configured) {
      return CampusPublicationResult.issue(
        CampusPublicationIssueKind.unavailable,
      );
    }
    if (!owns(intent)) {
      return CampusPublicationResult.issue(
        CampusPublicationIssueKind.authentication,
      );
    }
    if (!_inFlight.add(intent.mutationId)) {
      return CampusPublicationResult.issue(CampusPublicationIssueKind.busy);
    }
    final member = session.session!;
    final operation = intent.isReply
        ? CampusOperation.publishReply
        : CampusOperation.publishPost;
    try {
      final raw = await session.request(
        operation,
        resourceId: intent.reply?.post.id,
        mutationId: intent.mutationId,
        cancellation: cancellation,
        body: {
          'mutationId': intent.mutationId,
          'text': intent.text,
          if (intent.target != null) 'audience': intent.target!.wire(),
          if (!intent.isReply) 'mediaIds': intent.mediaIds,
          if (intent.reply != null) 'postRevision': intent.reply!.post.revision,
        },
      );
      if (!owns(intent)) {
        return CampusPublicationResult.issue(
          CampusPublicationIssueKind.authentication,
        );
      }
      if (_wireId(raw['mutationId']) != intent.mutationId ||
          raw['kind'] != operation.name)
        _invalid();
      final accepted = _flag(raw['accepted']);
      if (!accepted) {
        return CampusPublicationResult.issue(
          CampusPublicationIssueKind.rejected,
        );
      }
      // An ACK contains the same read-safe projection as the feed codec.
      final post = codec.decodePost(_map(raw['post']));
      if (post.revision < 1) _invalid();
      final phase = _enum(CampusReviewPhase.values, raw['reviewPhase']);
      final perms = _map(raw['permissions']);
      final canEdit = _flag(perms['edit']);
      final canDelete = _flag(perms['delete']);
      CampusReplyProjection? reply;
      if (!intent.isReply) {
        if (post.author.id != member.memberId ||
            post.text != intent.text ||
            !_sameIds(post.media.map((m) => m.id).toList(), intent.mediaIds))
          _invalid();
        final target = intent.target!;
        switch (target.kind) {
          case CampusAudienceKind.classRoom:
            if (!_sameClass(post.audience, member) ||
                phase != CampusReviewPhase.classOnly)
              _invalid();
          case CampusAudienceKind.wholeSchool:
            // The server is authoritative. An accepted application may be
            // class-visible pending; a school-visible ACK needs approved.
            if (post.audience.kind == CampusAudienceKind.wholeSchool) {
              if (phase != CampusReviewPhase.approved) _invalid();
            } else {
              if (!_sameClass(post.audience, member) ||
                  phase == CampusReviewPhase.classOnly ||
                  phase == CampusReviewPhase.approved)
                _invalid();
            }
          case CampusAudienceKind.community:
            if (post.audience.kind != CampusAudienceKind.community ||
                post.audience.resourceId != target.communityId ||
                phase != CampusReviewPhase.classOnly)
              _invalid();
        }
      } else {
        final old = intent.reply!.post;
        if (post.id != old.id ||
            post.revision <= old.revision ||
            !post.access.readReplies)
          _invalid();
        final r = _map(raw['reply']);
        final audience = _audience(r['audience']);
        final access = _map(r['access']);
        if (!_flag(access['read']) ||
            _wireId(r['postId']) != old.id ||
            _wireId(r['authorId']) != member.memberId ||
            _string(r['text'], max: 50000, empty: false) != intent.text)
          _invalid();
        if (old.audience.kind == CampusAudienceKind.community) {
          if (audience.kind != CampusAudienceKind.community ||
              audience.resourceId != old.audience.resourceId ||
              post.audience.kind != CampusAudienceKind.community ||
              post.audience.resourceId != old.audience.resourceId)
            _invalid();
        } else {
          // Class replies never leak into a school-wide projection.
          if (!_sameClass(audience, member)) _invalid();
          if (post.audience.kind == CampusAudienceKind.classRoom) {
            if (!_sameClass(post.audience, member) ||
                phase == CampusReviewPhase.approved)
              _invalid();
          } else if (post.audience.kind != CampusAudienceKind.wholeSchool ||
              phase != CampusReviewPhase.approved)
            _invalid();
        }
        final replyRevision = _revision(r['revision']);
        if (replyRevision < 1) _invalid();
        reply = CampusReplyProjection._(
          id: _wireId(r['id']),
          postId: old.id,
          authorId: member.memberId,
          revision: replyRevision,
          text: intent.text,
          createdAt: _time(r['createdAt']),
          audience: audience,
          canEdit: _flag(access['edit']),
          canDelete: _flag(access['delete']),
        );
      }
      return CampusPublicationResult.accepted(
        CampusPublicationAck._(
          mutationId: intent.mutationId,
          post: post,
          reviewPhase: phase,
          canEdit: canEdit,
          canDelete: canDelete,
          reply: reply,
        ),
      );
    } on CampusApiFailure catch (e) {
      if (!owns(intent)) {
        return CampusPublicationResult.issue(
          CampusPublicationIssueKind.authentication,
        );
      }
      // A timeout/conflict or a rejected 2xx envelope without the
      // matching business ACK can still be an already accepted mutation.
      // Retain the exact idempotency key instead of offering a fresh write.
      final status = e.status;
      if (e.kind == CampusFailureKind.rejected &&
          (status == null ||
              status == 408 ||
              status == 409 ||
              (status >= 200 && status < 300))) {
        return CampusPublicationResult.issue(
          CampusPublicationIssueKind.unknown,
        );
      }
      return CampusPublicationResult.issue(switch (e.kind) {
        CampusFailureKind.unconfigured ||
        CampusFailureKind.unsupported => CampusPublicationIssueKind.unavailable,
        CampusFailureKind.unauthenticated =>
          CampusPublicationIssueKind.authentication,
        CampusFailureKind.forbidden => CampusPublicationIssueKind.restricted,
        CampusFailureKind.rejected ||
        CampusFailureKind.rateLimited => CampusPublicationIssueKind.rejected,
        CampusFailureKind.timeout ||
        CampusFailureKind.network ||
        CampusFailureKind.invalidResponse ||
        CampusFailureKind.cancelled => CampusPublicationIssueKind.unknown,
      });
    } catch (_) {
      // No unrecognized exception is interpreted as a server confirmation.
      return CampusPublicationResult.issue(CampusPublicationIssueKind.unknown);
    } finally {
      _inFlight.remove(intent.mutationId);
    }
  }
}

bool _sameClass(CampusPostAudience audience, CampusRemoteSession member) =>
    member.classId != null &&
    audience.kind == CampusAudienceKind.classRoom &&
    audience.resourceId == member.classId;
bool _sameIds(List<String> a, List<String> b) =>
    a.length == b.length &&
    List.generate(a.length, (i) => a[i] == b[i]).every((v) => v);
Never _invalid() =>
    throw const CampusApiFailure(CampusFailureKind.invalidResponse);
Never _reject() => throw const CampusApiFailure(CampusFailureKind.rejected);
Map<String, Object?> _map(Object? v) {
  if (v is! Map<String, Object?>) _invalid();
  return v;
}

String _string(Object? v, {required int max, bool empty = true}) {
  if (v is! String || v.length > max || (!empty && v.trim().isEmpty))
    _invalid();
  return v;
}

bool _validId(Object? v) =>
    v is String &&
    v.isNotEmpty &&
    v.length <= 256 &&
    v != '.' &&
    v != '..' &&
    !v.codeUnits.any((c) => c < 33 || c == 127);
void _inputId(Object? v) {
  if (!_validId(v)) _reject();
}

void _mediaInputId(String v) {
  _inputId(v);
  if (v.contains('/') ||
      v.contains('\\') ||
      v.startsWith('file:') ||
      v.startsWith('asset:') ||
      v.startsWith('content:'))
    _reject();
}

String _wireId(Object? v) {
  if (!_validId(v)) _invalid();
  return v as String;
}

bool _flag(Object? v) {
  if (v is! bool) _invalid();
  return v;
}

int _revision(Object? v) {
  if (v is! int || v < 0 || v > 9007199254740991) _invalid();
  return v;
}

DateTime _time(Object? v) {
  if (v is! String) _invalid();
  final parsed = DateTime.tryParse(v);
  if (parsed == null || !parsed.isUtc) _invalid();
  return parsed;
}

T _enum<T extends Enum>(List<T> values, Object? raw) {
  for (final v in values) {
    if (v.name == raw) return v;
  }
  _invalid();
}

CampusPostAudience _audience(Object? raw) {
  final m = _map(raw);
  final kind = _enum(CampusAudienceKind.values, m['kind']);
  final id = m['resourceId'] == null ? null : _wireId(m['resourceId']);
  if ((kind != CampusAudienceKind.wholeSchool) != (id != null)) _invalid();
  return CampusPostAudience(kind, resourceId: id);
}

import 'package:tweaxy/data/campus_identity.dart';
import 'campus_backend.dart';

/// Wire vocabulary only for the explicitly agreed proposed RDFZ v1 protocol.
/// No legacy Post.fromJson, default identity, ranking or seeded data.
enum CampusFeedKind {
  recommended,
  following,
  classRoom,
  wholeSchool,
  campus,
  community,
  bookmarks,
  profile,
  detail,
}

class CampusFeedScope {
  const CampusFeedScope(this.kind, {this.resourceId});
  final CampusFeedKind kind;
  final String? resourceId;
  @override
  bool operator ==(Object other) =>
      other is CampusFeedScope &&
      kind == other.kind &&
      resourceId == other.resourceId;
  @override
  int get hashCode => Object.hash(kind, resourceId);
  void validate() {
    final needsId =
        kind == CampusFeedKind.community ||
        kind == CampusFeedKind.profile ||
        kind == CampusFeedKind.detail;
    if (needsId != (resourceId != null)) _invalid();
    if (needsId) _id(resourceId);
  }
}

enum CampusAudienceKind { classRoom, wholeSchool, community }

class CampusPostAudience {
  const CampusPostAudience(this.kind, {this.resourceId});
  final CampusAudienceKind kind;
  final String? resourceId;
}

enum CampusMediaKind { image, gif, video, file }

class CampusFeedMediaRef {
  const CampusFeedMediaRef({
    required this.id,
    required this.kind,
    this.name,
    this.aspect,
  });

  /// Opaque server resource ID. The authenticated media resolver must check
  /// access every time; never turn this into a local filesystem path or URL.
  final String id;
  final CampusMediaKind kind;
  final String? name;
  final double? aspect;
}

class CampusReactionProjection {
  const CampusReactionProjection({
    required this.active,
    required this.revision,
    this.count,
  });
  final bool active;
  final int revision;
  final int? count;
  bool same(CampusReactionProjection other) =>
      active == other.active &&
      revision == other.revision &&
      count == other.count;
}

class CampusAuthorProjection {
  const CampusAuthorProjection({
    required this.id,
    required this.name,
    required this.handle,
    this.avatarMediaId,
    this.role,
    required this.following,
    required this.canFollow,
    required this.canUnfollow,
  });
  final String id, name, handle;
  final String? avatarMediaId;
  final CampusVerifiedRole? role;
  final CampusReactionProjection following;
  final bool canFollow, canUnfollow;
  CampusAuthorProjection withFollowing(CampusReactionProjection state) =>
      CampusAuthorProjection(
        id: id,
        name: name,
        handle: handle,
        avatarMediaId: avatarMediaId,
        role: role,
        following: state,
        canFollow: canFollow,
        canUnfollow: canUnfollow,
      );
}

class CampusPostAccess {
  const CampusPostAccess({
    required this.read,
    required this.readReplies,
    required this.reply,
    required this.like,
    required this.repost,
    required this.bookmark,
    required this.share,
  });
  final bool read, readReplies, reply, like, repost, bookmark, share;
}

class CampusPostProjection {
  const CampusPostProjection({
    required this.id,
    required this.revision,
    required this.author,
    required this.text,
    required this.createdAt,
    required this.audience,
    required this.access,
    required this.like,
    required this.repost,
    required this.bookmark,
    required this.replyCount,
    required this.views,
    this.media = const [],
  });
  final String id, text;
  final int revision, views;
  final CampusAuthorProjection author;
  final DateTime createdAt;
  final CampusPostAudience audience;
  final CampusPostAccess access;
  final CampusReactionProjection like, repost, bookmark;

  /// Null means not authorized to reveal discussion; never render as zero.
  final int? replyCount;
  final List<CampusFeedMediaRef> media;
  bool get liked => like.active;
  bool get reposted => repost.active;
  bool get bookmarked => bookmark.active;
  int get likes => like.count!;
  int get reposts => repost.count!;
  CampusPostProjection withReaction(
    CampusFeedMutationKind kind,
    CampusReactionProjection state,
  ) => CampusPostProjection(
    id: id,
    revision: revision,
    author: kind == CampusFeedMutationKind.following
        ? author.withFollowing(state)
        : author,
    text: text,
    createdAt: createdAt,
    audience: audience,
    access: access,
    like: kind == CampusFeedMutationKind.like ? state : like,
    repost: kind == CampusFeedMutationKind.repost ? state : repost,
    bookmark: kind == CampusFeedMutationKind.bookmark ? state : bookmark,
    replyCount: replyCount,
    views: views,
    media: media,
  );
  CampusReactionProjection reaction(CampusFeedMutationKind kind) =>
      switch (kind) {
        CampusFeedMutationKind.like => like,
        CampusFeedMutationKind.repost => repost,
        CampusFeedMutationKind.bookmark => bookmark,
        CampusFeedMutationKind.following => author.following,
      };
  bool allows(CampusFeedMutationKind kind, bool target) =>
      access.read &&
      switch (kind) {
        CampusFeedMutationKind.like => access.like,
        CampusFeedMutationKind.repost => access.repost,
        CampusFeedMutationKind.bookmark => access.bookmark,
        CampusFeedMutationKind.following =>
          target ? author.canFollow : author.canUnfollow,
      };
}

enum CampusFeedReadKind { first, refresh, append }

enum CampusFeedMerge { replace, prepend, append }

class CampusFeedRequest {
  const CampusFeedRequest(this.scope, this.kind, {this.cursor, this.snapshot});
  final CampusFeedScope scope;
  final CampusFeedReadKind kind;
  final String? cursor, snapshot;
}

class CampusFeedRevocation {
  const CampusFeedRevocation(this.id, this.revision);
  final String id;
  final int revision;
}

class CampusFeedArrival {
  const CampusFeedArrival(this.id, this.sequence);
  final String id;
  final int sequence;
}

class CampusFeedBatch {
  const CampusFeedBatch({
    required this.scope,
    required this.mode,
    required this.posts,
    required this.snapshot,
    required this.nextCursor,
    required this.revoked,
    required this.removedIds,
    required this.arrivals,
  });
  final CampusFeedScope scope;
  final CampusFeedMerge mode;
  final List<CampusPostProjection> posts;
  final String snapshot;
  final String? nextCursor;
  final List<CampusFeedRevocation> revoked;
  final Set<String> removedIds;
  final List<CampusFeedArrival> arrivals;
}

enum CampusFeedMutationKind { like, repost, bookmark, following }

class CampusFeedMutationIntent {
  const CampusFeedMutationIntent({
    required this.kind,
    required this.resourceId,
    required this.desired,
    required this.mutationId,
  });
  final CampusFeedMutationKind kind;
  final String resourceId, mutationId;
  final bool desired;
}

class CampusFeedMutationReceipt {
  const CampusFeedMutationReceipt({
    required this.kind,
    required this.resourceId,
    required this.mutationId,
    required this.accepted,
    required this.state,
    required this.revoked,
  });
  final CampusFeedMutationKind kind;
  final String resourceId, mutationId;
  final bool accepted;
  final CampusReactionProjection state;
  final List<CampusFeedRevocation> revoked;
}

class CampusFeedRequestParts {
  const CampusFeedRequestParts({
    this.resourceId,
    this.body = const {},
    this.query = const {},
  });
  final String? resourceId;
  final Map<String, Object?> body;
  final Map<String, String> query;
}

abstract class CampusFeedCodec {
  CampusFeedRequestParts readParts(CampusFeedRequest request);
  CampusFeedBatch decodeRead(
    Map<String, Object?> raw,
    CampusFeedRequest request,
  );
  CampusFeedRequestParts mutationParts(CampusFeedMutationIntent intent);
  CampusFeedMutationReceipt decodeMutation(
    Map<String, Object?> raw,
    CampusFeedMutationIntent intent,
  );
  CampusPostProjection decodePost(Map<String, Object?> raw);
  CampusFeedBatch decodeDetail(Map<String, Object?> raw, CampusFeedScope scope);
  CampusAuthorProjection decodeAuthor(Map<String, Object?> raw);
}

/// Contract proposal, not discovery of any deployed API. Construct only when
/// explicitly using rdfz-v1 or a server that agrees to this exact projection.
class ProposedCampusFeedCodec implements CampusFeedCodec {
  const ProposedCampusFeedCodec();

  @override
  CampusFeedRequestParts readParts(CampusFeedRequest request) {
    request.scope.validate();
    return CampusFeedRequestParts(
      resourceId: request.scope.resourceId,
      query: {
        'scope': request.scope.kind.name,
        'mode': request.kind.name,
        if (request.scope.kind == CampusFeedKind.profile)
          'userId': request.scope.resourceId!,
        if (request.cursor case final cursor?) 'cursor': cursor,
        if (request.snapshot case final snapshot?) 'snapshot': snapshot,
      },
    );
  }

  @override
  CampusFeedBatch decodeRead(
    Map<String, Object?> raw,
    CampusFeedRequest request,
  ) {
    final scope = _map(raw['scope']);
    final decodedScope = CampusFeedScope(
      _enum(CampusFeedKind.values, scope['kind']),
      resourceId: scope['resourceId'] == null ? null : _id(scope['resourceId']),
    );
    decodedScope.validate();
    if (decodedScope != request.scope) _invalid();
    final mode = _enum(CampusFeedMerge.values, raw['mode']);
    final validMode = switch (request.kind) {
      CampusFeedReadKind.first => mode == CampusFeedMerge.replace,
      CampusFeedReadKind.refresh => mode != CampusFeedMerge.append,
      CampusFeedReadKind.append => mode == CampusFeedMerge.append,
    };
    if (!validMode) _invalid();
    final snapshot = _opaque(raw['snapshot']);
    if (request.kind == CampusFeedReadKind.append &&
        snapshot != request.snapshot)
      _invalid();
    final posts = _list(
      raw['posts'],
      max: 100,
    ).map((p) => decodePost(_map(p))).toList(growable: false);
    final ids = posts.map((p) => p.id).toSet();
    if (ids.length != posts.length) _invalid();
    final revoked = _revoked(raw['revoked']);
    final removed = _list(raw['removedIds'], max: 500).map(_id).toSet();
    // The server must never return contradictory authorization in one page.
    if (revoked.any((r) => ids.contains(r.id)) || removed.any(ids.contains))
      _invalid();
    final arrivals = _list(raw['arrivals'], max: 100)
        .map((item) {
          final a = _map(item);
          return CampusFeedArrival(_id(a['id']), _count(a['sequence']));
        })
        .toList(growable: false);
    if (arrivals.map((a) => a.id).toSet().length != arrivals.length ||
        arrivals.map((a) => a.sequence).toSet().length != arrivals.length ||
        arrivals.any((a) => !ids.contains(a.id)))
      _invalid();
    return CampusFeedBatch(
      scope: decodedScope,
      mode: mode,
      posts: List.unmodifiable(posts),
      snapshot: snapshot,
      nextCursor: raw['nextCursor'] == null ? null : _opaque(raw['nextCursor']),
      revoked: revoked,
      removedIds: Set.unmodifiable(removed),
      arrivals: List.unmodifiable(arrivals),
    );
  }

  @override
  CampusFeedBatch decodeDetail(
    Map<String, Object?> raw,
    CampusFeedScope scope,
  ) {
    final post = decodePost(_map(raw['post']));
    if (scope.kind != CampusFeedKind.detail || post.id != scope.resourceId)
      _invalid();
    final revoked = _revoked(raw['revoked']);
    if (revoked.any((r) => r.id == post.id)) _invalid();
    return CampusFeedBatch(
      scope: scope,
      mode: CampusFeedMerge.replace,
      posts: [post],
      snapshot: 'detail',
      nextCursor: null,
      revoked: revoked,
      removedIds: const {},
      arrivals: const [],
    );
  }

  @override
  CampusAuthorProjection decodeAuthor(Map<String, Object?> author) =>
      CampusAuthorProjection(
        id: _id(author['id']),
        name: _str(author['name'], max: 160),
        handle: _str(author['handle'], max: 160),
        avatarMediaId: author['avatarMediaId'] == null
            ? null
            : _id(author['avatarMediaId']),
        role: switch (author['role']) {
          'student' => CampusVerifiedRole.student,
          'teacher' => CampusVerifiedRole.teacher,
          'schoolLeader' => CampusVerifiedRole.schoolLeader,
          _ => null,
        },
        following: _reaction(author['following']),
        canFollow: _bool(author['canFollow']),
        canUnfollow: _bool(author['canUnfollow']),
      );

  @override
  CampusPostProjection decodePost(Map<String, Object?> raw) {
    final author = _map(raw['author']),
        audience = _map(raw['audience']),
        access = _map(raw['access']);
    final readable = _bool(access['read']);
    if (!readable) _invalid();
    final canReply = _bool(access['reply']);
    final canReadReplies = _bool(access['readReplies']);
    final replyCount = raw['replyCount'] == null
        ? null
        : _count(raw['replyCount']);
    if ((!canReadReplies && replyCount != null) ||
        (canReadReplies && replyCount == null) ||
        (canReply && !canReadReplies))
      _invalid();
    final kind = _enum(CampusAudienceKind.values, audience['kind']);
    final audienceId = audience['resourceId'] == null
        ? null
        : _id(audience['resourceId']);
    if ((kind != CampusAudienceKind.wholeSchool) != (audienceId != null))
      _invalid();
    final created = DateTime.tryParse(_str(raw['createdAt'], max: 64));
    if (created == null || !created.isUtc) _invalid();
    final media = _list(raw['media'], max: 16)
        .map((item) {
          final m = _map(item);
          final ratio = m['aspect'];
          if (ratio != null &&
              (ratio is! num || !ratio.isFinite || ratio < .05 || ratio > 20))
            _invalid();
          return CampusFeedMediaRef(
            id: _id(m['id']),
            kind: _enum(CampusMediaKind.values, m['kind']),
            name: m['name'] == null ? null : _str(m['name'], max: 255),
            aspect: (ratio as num?)?.toDouble(),
          );
        })
        .toList(growable: false);
    if (media.map((m) => m.id).toSet().length != media.length) _invalid();
    return CampusPostProjection(
      id: _id(raw['id']),
      revision: _count(raw['revision']),
      text: _str(raw['text'], max: 50000, empty: true),
      createdAt: created,
      author: decodeAuthor(author),
      audience: CampusPostAudience(kind, resourceId: audienceId),
      access: CampusPostAccess(
        read: readable,
        readReplies: canReadReplies,
        reply: canReply,
        like: _bool(access['like']),
        repost: _bool(access['repost']),
        bookmark: _bool(access['bookmark']),
        share: _bool(access['share']),
      ),
      like: _reaction(raw['like'], requireCount: true),
      repost: _reaction(raw['repost'], requireCount: true),
      bookmark: _reaction(raw['bookmark']),
      replyCount: replyCount,
      views: _count(raw['views']),
      media: List.unmodifiable(media),
    );
  }

  @override
  CampusFeedRequestParts mutationParts(CampusFeedMutationIntent intent) =>
      CampusFeedRequestParts(
        resourceId: _id(intent.resourceId),
        body: {'kind': intent.kind.name, 'desired': intent.desired},
      );
  @override
  CampusFeedMutationReceipt decodeMutation(
    Map<String, Object?> raw,
    CampusFeedMutationIntent intent,
  ) {
    final kind = _enum(CampusFeedMutationKind.values, raw['kind']);
    final resourceId = _id(raw['resourceId']),
        mutationId = _id(raw['mutationId']);
    if (kind != intent.kind ||
        resourceId != intent.resourceId ||
        mutationId != intent.mutationId)
      _invalid();
    final actual = _reaction(
      raw['state'],
      requireCount:
          kind == CampusFeedMutationKind.like ||
          kind == CampusFeedMutationKind.repost,
    );
    final accepted = _bool(raw['accepted']);
    if (accepted && actual.active != intent.desired) _invalid();
    return CampusFeedMutationReceipt(
      kind: kind,
      resourceId: resourceId,
      mutationId: mutationId,
      accepted: accepted,
      state: actual,
      revoked: _revoked(raw['revoked']),
    );
  }

  static CampusReactionProjection _reaction(
    Object? value, {
    bool requireCount = false,
  }) {
    final m = _map(value);
    final count = m['count'] == null ? null : _count(m['count']);
    if (requireCount && count == null) _invalid();
    final active = _bool(m['active']);
    if (active && count == 0) _invalid();
    return CampusReactionProjection(
      active: active,
      revision: _count(m['revision']),
      count: count,
    );
  }

  static List<CampusFeedRevocation> _revoked(Object? value) {
    final list = _list(value, max: 500)
        .map((item) {
          final m = _map(item);
          return CampusFeedRevocation(_id(m['id']), _count(m['revision']));
        })
        .toList(growable: false);
    if (list.map((r) => r.id).toSet().length != list.length) _invalid();
    return List.unmodifiable(list);
  }
}

Never _invalid() =>
    throw const CampusApiFailure(CampusFailureKind.invalidResponse);
Map<String, Object?> _map(Object? value) {
  if (value is! Map<String, Object?>) _invalid();
  return value;
}

List<Object?> _list(Object? value, {required int max}) {
  if (value is! List<Object?> || value.length > max) _invalid();
  return value;
}

String _str(Object? value, {required int max, bool empty = false}) {
  if (value is! String ||
      value.length > max ||
      (!empty && value.trim().isEmpty))
    _invalid();
  return value;
}

String _id(Object? value) {
  final s = _str(value, max: 256);
  if (s == '.' || s == '..' || s.codeUnits.any((u) => u < 33 || u == 127))
    _invalid();
  return s;
}

String _opaque(Object? value) => _str(value, max: 4096);
int _count(Object? value) {
  if (value is! int || value < 0 || value > 9007199254740991) _invalid();
  return value;
}

bool _bool(Object? value) {
  if (value is! bool) _invalid();
  return value;
}

T _enum<T extends Enum>(List<T> values, Object? value) {
  for (final v in values) {
    if (v.name == value) return v;
  }
  _invalid();
}

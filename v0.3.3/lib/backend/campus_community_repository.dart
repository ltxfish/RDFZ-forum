import 'package:flutter/widgets.dart';

import 'campus_backend.dart';

/// Typed projection for the proposed RDFZ v1 community contract. IDs,
/// capabilities and membership belong to the authenticated service, never
/// local display names, seed data, old preferences, or a caller's claimed role.
enum CampusCommunityMembership { none, pending, member, moderator, owner }

CampusCommunityMembership _membership(Object? value) => switch (value) {
  'pending' => CampusCommunityMembership.pending,
  'member' => CampusCommunityMembership.member,
  'moderator' => CampusCommunityMembership.moderator,
  'owner' => CampusCommunityMembership.owner,
  _ => CampusCommunityMembership.none,
};

Never _invalid() =>
    throw const CampusApiFailure(CampusFailureKind.invalidResponse);
Never _forbidden() => throw const CampusApiFailure(CampusFailureKind.forbidden);
Never _cancelled() => throw const CampusApiFailure(CampusFailureKind.cancelled);

Map<String, Object?> _object(Object? raw) {
  if (raw is! Map || raw.keys.any((key) => key is! String)) _invalid();
  return Map<String, Object?>.from(raw);
}

String _identifier(Object? raw) {
  if (raw is! String ||
      raw.isEmpty ||
      raw.length > 256 ||
      raw == '.' ||
      raw == '..' ||
      raw.codeUnits.any((u) => u < 32 || u == 127)) {
    _invalid();
  }
  return raw;
}

String _text(Object? raw, {required int limit, bool nonEmpty = false}) {
  if (raw == null && !nonEmpty) return '';
  if (raw is! String ||
      raw.length > limit ||
      (nonEmpty && raw.trim().isEmpty)) {
    _invalid();
  }
  return raw;
}

String? _optionalText(Object? raw, {required int limit}) =>
    raw == null ? null : _text(raw, limit: limit, nonEmpty: true);

@immutable
class CampusCommunityPermissions {
  const CampusCommunityPermissions._({
    required this.canJoin,
    required this.canLeave,
    required this.canReadMembers,
    required this.canReadPosts,
    required this.canPost,
    required this.canUpdate,
    required this.canDelete,
  });
  final bool canJoin, canLeave, canReadMembers, canReadPosts, canPost;
  final bool canUpdate, canDelete;

  factory CampusCommunityPermissions._parse(
    Object? raw,
    bool joined,
    bool pending,
  ) {
    final map = raw == null ? const <String, Object?>{} : _object(raw);
    bool granted(String key) => map[key] == true;
    return CampusCommunityPermissions._(
      canJoin: !joined && !pending && granted('canJoin'),
      canLeave: joined && granted('canLeave'),
      canReadMembers: joined && granted('canReadMembers'),
      canReadPosts: joined && granted('canReadPosts'),
      canPost: joined && granted('canReadPosts') && granted('canPost'),
      canUpdate: joined && granted('canUpdate'),
      canDelete: joined && granted('canDelete'),
    );
  }
}

@immutable
class CampusCommunitySummary {
  const CampusCommunitySummary._({
    required this.id,
    required this.name,
    required this.intro,
    required this.listed,
    required this.membership,
    required this.permissions,
    required this.memberCount,
    required this.ownerId,
    required this.revision,
    required int epoch,
    required String viewerId,
    required int requestOrder,
  }) : _epoch = epoch,
       _viewerId = viewerId,
       _requestOrder = requestOrder;

  final String id, name, intro;
  final bool listed;
  final CampusCommunityMembership membership;
  final CampusCommunityPermissions permissions;

  /// Service-total, not the length of the locally loaded page. Null is unknown.
  final int? memberCount;
  final String? ownerId, revision;
  final int _epoch, _requestOrder;
  final String _viewerId;

  bool get joined => switch (membership) {
    CampusCommunityMembership.member ||
    CampusCommunityMembership.moderator ||
    CampusCommunityMembership.owner => true,
    _ => false,
  };
  bool get pending => membership == CampusCommunityMembership.pending;

  factory CampusCommunitySummary._parse(
    Object? raw, {
    required int epoch,
    required String viewerId,
    required int requestOrder,
  }) {
    final m = _object(raw);
    final id = _identifier(m['id']);
    final membership = _membership(m['membership']);
    final joined =
        membership == CampusCommunityMembership.member ||
        membership == CampusCommunityMembership.moderator ||
        membership == CampusCommunityMembership.owner;
    final total = m['memberCount'];
    if (total != null && (total is! int || total < 0)) _invalid();
    if (m['listed'] is! bool) _invalid();
    // Unjoined summaries never expose a private roster, member count or owner.
    return CampusCommunitySummary._(
      id: id,
      name: _text(m['name'], limit: 256, nonEmpty: true),
      intro: _text(m['intro'], limit: 4096),
      listed: m['listed'] as bool,
      membership: membership,
      permissions: CampusCommunityPermissions._parse(
        m['permissions'],
        joined,
        membership == CampusCommunityMembership.pending,
      ),
      memberCount: joined ? total as int? : null,
      ownerId: joined && m['ownerId'] != null
          ? _identifier(m['ownerId'])
          : null,
      revision: _optionalText(m['revision'], limit: 256),
      epoch: epoch,
      viewerId: viewerId,
      requestOrder: requestOrder,
    );
  }
}

@immutable
class CampusCommunityMember {
  const CampusCommunityMember._({
    required this.id,
    required this.displayName,
    required this.handle,
    required this.avatarMediaId,
    required this.membership,
  });
  final String id, displayName;
  final String? handle, avatarMediaId;
  final CampusCommunityMembership membership;

  factory CampusCommunityMember._parse(Object? raw) {
    final m = _object(raw);
    final membership = _membership(m['membership']);
    if (membership == CampusCommunityMembership.none ||
        membership == CampusCommunityMembership.pending) {
      _invalid();
    }
    // No phone, identity-verification secrets, or private member metadata
    // belongs in the visible member-list DTO.
    return CampusCommunityMember._(
      id: _identifier(m['id']),
      displayName: _text(m['displayName'], limit: 256, nonEmpty: true),
      handle: _optionalText(m['handle'], limit: 128),
      avatarMediaId: m['avatarMediaId'] == null
          ? null
          : _identifier(m['avatarMediaId']),
      membership: membership,
    );
  }
}

/// The feed repository owns the full post DTO. Community routes still verify
/// the stable post/group IDs before passing a detached record to that mapper.
@immutable
class CampusCommunityPost {
  const CampusCommunityPost._(this.id, this.communityId, this.payload);
  final String id, communityId;
  final Map<String, Object?> payload;
  factory CampusCommunityPost._parse(Object? raw, String communityId) {
    final m = _object(raw);
    final actualId = _identifier(m['communityId']);
    if (actualId != communityId) _invalid();
    return CampusCommunityPost._(
      _identifier(m['id']),
      actualId,
      Map.unmodifiable(m),
    );
  }
}

@immutable
class CampusCommunityResultPage<T> {
  CampusCommunityResultPage(Iterable<T> items, this.nextCursor)
    : items = List<T>.unmodifiable(items);
  final List<T> items;
  final String? nextCursor;
  bool get hasMore => nextCursor != null;
}

/// No cache or local success substitute. Each accepted response is scoped to
/// the current remote account, epoch and a monotonically ordered group action.
/// UI adapters may retain the last confirmed display state, but must clear
/// private data on logout, authorization failure and withdrawal.
class CampusCommunityRepository {
  CampusCommunityRepository(this.controller);
  final CampusSessionController controller;

  int _epoch = -1;
  int _sequence = 0;
  final Map<String, int> _visibilityBarriers = {};
  final Set<String> _pendingMutations = {};
  final Set<String> _withdrawn = {};

  (int, String) _scope() {
    if (!controller.backend.configured) {
      throw const CampusApiFailure(CampusFailureKind.unconfigured);
    }
    final current = controller.session;
    if (current == null) {
      throw const CampusApiFailure(CampusFailureKind.unauthenticated);
    }
    if (_epoch != controller.epoch) {
      _epoch = controller.epoch;
      _visibilityBarriers.clear();
      _pendingMutations.clear();
      _withdrawn.clear();
    }
    return (_epoch, current.memberId);
  }

  void _check((int, String) scope) {
    if (!controller.isCurrent(scope.$1) ||
        controller.session?.memberId != scope.$2) {
      _cancelled();
    }
  }

  Map<String, String> _paging(String? cursor, int limit) {
    if (limit < 1 ||
        limit > 100 ||
        (cursor != null && (cursor.isEmpty || cursor.length > 2048))) {
      throw const CampusApiFailure(CampusFailureKind.rejected);
    }
    return {'limit': '$limit', if (cursor != null) 'cursor': cursor};
  }

  String? _next(Map<String, Object?> response) =>
      _optionalText(response['nextCursor'], limit: 2048);

  List<Object?> _items(Map<String, Object?> response) {
    final items = response['items'];
    if (items is! List || items.length > 100) _invalid();
    return List<Object?>.of(items);
  }

  void _ensureFresh(CampusCommunitySummary g, (int, String) scope) {
    _check(scope);
    if (g._epoch != scope.$1 ||
        g._viewerId != scope.$2 ||
        g._requestOrder < (_visibilityBarriers[g.id] ?? 0) ||
        _pendingMutations.contains(g.id)) {
      _cancelled();
    }
  }

  /// A UI adapter must re-check this before showing cached private content.
  /// Old DTOs become unusable as soon as a mutation or revocation begins.
  bool isCurrent(CampusCommunitySummary community) {
    try {
      _ensureFresh(community, _scope());
      return true;
    } on CampusApiFailure {
      return false;
    }
  }

  bool mayReadPosts(CampusCommunitySummary community) =>
      isCurrent(community) &&
      community.joined &&
      community.permissions.canReadPosts &&
      !_withdrawn.contains(community.id);

  bool mayReadMembers(CampusCommunitySummary community) =>
      isCurrent(community) &&
      community.joined &&
      community.permissions.canReadMembers &&
      !_withdrawn.contains(community.id);

  CampusCommunitySummary _summary(
    Object? data,
    (int, String) scope,
    int order, {
    String? expectedId,
    bool mutationResult = false,
  }) {
    _check(scope);
    final g = CampusCommunitySummary._parse(
      data,
      epoch: scope.$1,
      viewerId: scope.$2,
      requestOrder: order,
    );
    if (expectedId != null && g.id != expectedId) _invalid();
    if (order < (_visibilityBarriers[g.id] ?? 0) ||
        (!mutationResult && _pendingMutations.contains(g.id))) {
      _cancelled();
    }
    // No late directory snapshot can restore access after leave/delete.
    if (_withdrawn.contains(g.id) && g.joined && !mutationResult) {
      _cancelled();
    }
    // An authoritative newer summary, including revocation, supersedes any
    // preceding capability projection in the same account epoch.
    _visibilityBarriers[g.id] = order;
    return g;
  }

  Future<CampusCommunityResultPage<CampusCommunitySummary>> _list(
    CampusOperation op, {
    String? cursor,
    int limit = 30,
    String? query,
    CampusCancellation? cancellation,
  }) async {
    final scope = _scope();
    final order = ++_sequence;
    final response = await controller.request(
      op,
      query: {
        ..._paging(cursor, limit),
        if (query != null && query.trim().isNotEmpty) 'query': query.trim(),
      },
      cancellation: cancellation,
    );
    _check(scope);
    final result = <CampusCommunitySummary>[];
    final seen = <String>{};
    for (final raw in _items(response)) {
      final g = _summary(raw, scope, order);
      if (!seen.add(g.id)) _invalid();
      if (op == CampusOperation.discoverCommunities && !g.listed && !g.joined)
        continue;
      if (op == CampusOperation.myCommunities && !g.joined && !g.pending)
        continue;
      result.add(g);
    }
    return CampusCommunityResultPage(result, _next(response));
  }

  Future<CampusCommunityResultPage<CampusCommunitySummary>> myCommunities({
    String? cursor,
    int limit = 30,
    CampusCancellation? cancellation,
  }) => _list(
    CampusOperation.myCommunities,
    cursor: cursor,
    limit: limit,
    cancellation: cancellation,
  );

  Future<CampusCommunityResultPage<CampusCommunitySummary>>
  discoverCommunities({
    String query = '',
    String? cursor,
    int limit = 30,
    CampusCancellation? cancellation,
  }) {
    if (query.length > 128) {
      throw const CampusApiFailure(CampusFailureKind.rejected);
    }
    return _list(
      CampusOperation.discoverCommunities,
      cursor: cursor,
      limit: limit,
      query: query,
      cancellation: cancellation,
    );
  }

  Future<CampusCommunitySummary> communityDetail(
    String id, {
    CampusCancellation? cancellation,
  }) async {
    final scope = _scope();
    final order = ++_sequence;
    final data = await controller.request(
      CampusOperation.communityDetail,
      resourceId: _identifier(id),
      cancellation: cancellation,
    );
    return _summary(data['community'], scope, order, expectedId: id);
  }

  Future<CampusCommunityResultPage<CampusCommunityMember>> members(
    CampusCommunitySummary community, {
    String? cursor,
    int limit = 50,
    CampusCancellation? cancellation,
  }) async {
    final scope = _scope();
    _ensureFresh(community, scope);
    if (!community.joined ||
        !community.permissions.canReadMembers ||
        _withdrawn.contains(community.id)) {
      _forbidden();
    }
    final data = await _readAuthorized(
      CampusOperation.communityMembers,
      community,
      scope,
      _paging(cursor, limit),
      cancellation,
    );
    final items = _items(data).map(CampusCommunityMember._parse).toList();
    if (items.map((m) => m.id).toSet().length != items.length) _invalid();
    return CampusCommunityResultPage(items, _next(data));
  }

  Future<CampusCommunityResultPage<CampusCommunityPost>> posts(
    CampusCommunitySummary community, {
    String? cursor,
    int limit = 30,
    CampusCancellation? cancellation,
  }) async {
    final scope = _scope();
    _ensureFresh(community, scope);
    if (!community.joined ||
        !community.permissions.canReadPosts ||
        _withdrawn.contains(community.id)) {
      _forbidden();
    }
    final data = await _readAuthorized(
      CampusOperation.communityPosts,
      community,
      scope,
      _paging(cursor, limit),
      cancellation,
    );
    final items = _items(
      data,
    ).map((raw) => CampusCommunityPost._parse(raw, community.id)).toList();
    if (items.map((m) => m.id).toSet().length != items.length) _invalid();
    return CampusCommunityResultPage(items, _next(data));
  }

  Future<Map<String, Object?>> _readAuthorized(
    CampusOperation op,
    CampusCommunitySummary community,
    (int, String) scope,
    Map<String, String> query,
    CampusCancellation? cancellation,
  ) async {
    try {
      final result = await controller.request(
        op,
        resourceId: community.id,
        query: query,
        cancellation: cancellation,
      );
      _ensureFresh(community, scope);
      return result;
    } on CampusApiFailure catch (error) {
      if (error.kind == CampusFailureKind.forbidden &&
          controller.isCurrent(scope.$1)) {
        // All preceding permission projections become unusable; callers
        // clear the roster/posts and obtain an authoritative fresh detail.
        _visibilityBarriers[community.id] = ++_sequence;
      }
      rethrow;
    }
  }

  Map<String, Object?> _draft(String name, String intro, bool listed) {
    final n = name.trim(), i = intro.trim();
    if (n.isEmpty || n.characters.length > 16 || i.characters.length > 4096) {
      throw const CampusApiFailure(
        CampusFailureKind.rejected,
        code: 'INVALID_GROUP_TEXT',
      );
    }
    // Never accept ownerId, member IDs, actor role or a local timestamp.
    return {'name': n, 'intro': i, 'listed': listed};
  }

  void _mutationId(String id) {
    if (id.isEmpty ||
        id.length > 128 ||
        id.codeUnits.any((c) => c < 33 || c > 126)) {
      throw const CampusApiFailure(
        CampusFailureKind.rejected,
        code: 'INVALID_MUTATION_ID',
      );
    }
  }

  Future<CampusCommunitySummary> createCommunity({
    required String name,
    required String intro,
    required bool listed,
    required String mutationId,
    CampusCancellation? cancellation,
  }) async {
    final scope = _scope();
    _mutationId(mutationId);
    final order = ++_sequence;
    final data = await controller.request(
      CampusOperation.createCommunity,
      body: _draft(name, intro, listed),
      mutationId: mutationId,
      cancellation: cancellation,
    );
    final g = _summary(data['community'], scope, order, mutationResult: true);
    // A successful HTTP envelope without a confirmed membership is not
    // reported as creation success.
    if (!g.joined || g.membership != CampusCommunityMembership.owner)
      _invalid();
    return g;
  }

  Future<CampusCommunitySummary> updateCommunity(
    CampusCommunitySummary community, {
    required String name,
    required String intro,
    required bool listed,
    required String mutationId,
    CampusCancellation? cancellation,
  }) async {
    if (!community.permissions.canUpdate) _forbidden();
    final rev = community.revision;
    if (rev == null) _invalid();
    final result = await _mutate(
      CampusOperation.updateCommunity,
      community,
      mutationId: mutationId,
      body: {..._draft(name, intro, listed), 'revision': rev},
      cancellation: cancellation,
    );
    return result;
  }

  Future<CampusCommunitySummary> joinCommunity(
    CampusCommunitySummary community, {
    required String mutationId,
    CampusCancellation? cancellation,
  }) async {
    if (!community.listed ||
        !community.permissions.canJoin ||
        community.joined ||
        community.pending)
      _forbidden();
    final result = await _mutate(
      CampusOperation.joinCommunity,
      community,
      mutationId: mutationId,
      cancellation: cancellation,
    );
    // Pending application is a valid server state, not joined membership.
    if (!result.joined && !result.pending) _invalid();
    return result;
  }

  Future<CampusCommunitySummary> leaveCommunity(
    CampusCommunitySummary community, {
    required String mutationId,
    CampusCancellation? cancellation,
  }) async {
    if (!community.joined || !community.permissions.canLeave) _forbidden();
    final result = await _mutate(
      CampusOperation.leaveCommunity,
      community,
      mutationId: mutationId,
      cancellation: cancellation,
    );
    if (result.joined || result.pending) _invalid();
    _withdrawn.add(community.id);
    return result;
  }

  Future<CampusCommunitySummary> _mutate(
    CampusOperation op,
    CampusCommunitySummary community, {
    Map<String, Object?> body = const {},
    required String mutationId,
    CampusCancellation? cancellation,
  }) async {
    final scope = _scope();
    _ensureFresh(community, scope);
    _mutationId(mutationId);
    final id = community.id;
    if (!_pendingMutations.add(id)) _cancelled();
    final order = ++_sequence;
    _visibilityBarriers[id] = order;
    // A new explicit authorized join intent allows a subsequent *fresh*
    // service detail to confirm enrollment, even if the join response is lost
    // or application approval occurs later. Old pre-intent reads remain
    // rejected by the barrier; no capability is granted here.
    if (op == CampusOperation.joinCommunity) _withdrawn.remove(id);
    try {
      final data = await controller.request(
        op,
        resourceId: id,
        body: body,
        mutationId: mutationId,
        cancellation: cancellation,
      );
      return _summary(
        data['community'],
        scope,
        order,
        expectedId: id,
        mutationResult: true,
      );
    } finally {
      if (controller.isCurrent(scope.$1)) _pendingMutations.remove(id);
    }
  }

  Future<void> deleteCommunity(
    CampusCommunitySummary community, {
    required String mutationId,
    CampusCancellation? cancellation,
  }) async {
    final scope = _scope();
    _ensureFresh(community, scope);
    if (!community.permissions.canDelete) _forbidden();
    final revision = community.revision;
    if (revision == null) _invalid();
    _mutationId(mutationId);
    final id = community.id;
    if (!_pendingMutations.add(id)) _cancelled();
    _visibilityBarriers[id] = ++_sequence;
    try {
      final data = await controller.request(
        CampusOperation.deleteCommunity,
        resourceId: id,
        body: {'revision': revision},
        mutationId: mutationId,
        cancellation: cancellation,
      );
      _check(scope);
      if (data['deleted'] != true || data['id'] != id) _invalid();
      _withdrawn.add(id);
    } finally {
      if (controller.isCurrent(scope.$1)) _pendingMutations.remove(id);
    }
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'campus_backend.dart';
import 'campus_feed_projection.dart';

export 'campus_feed_projection.dart';

class CampusFeedSnapshot {
  const CampusFeedSnapshot({
    this.posts = const [],
    this.loaded = false,
    this.loading,
    this.nextCursor,
    this.failure,
    this.arrivals = const [],
  });
  final List<CampusPostProjection> posts;
  final bool loaded;
  final CampusFeedReadKind? loading;
  final String? nextCursor;
  final CampusApiFailure? failure;
  final List<CampusFeedArrival> arrivals;
  bool get hasMore => nextCursor != null;
}

enum CampusMutationStatus {
  confirmed,
  unchanged,
  superseded,
  rejected,
  uncertain,
  cancelled,
}

class CampusMutationOutcome {
  const CampusMutationOutcome(this.status, {this.actual, this.failure});
  final CampusMutationStatus status;
  final CampusReactionProjection? actual;
  final CampusApiFailure? failure;
}

class _ScopeState {
  List<CampusPostProjection> rows = [];
  final Set<String> cursorHistory = {};
  String? cursor, snapshot;
  int generation = 0, arrivalWatermark = -1;
  CampusFeedReadKind? loading;
  CampusCancellation? cancellation;
  Future<CampusFeedSnapshot>? flight;
  CampusApiFailure? failure;
  bool loaded = false;
  List<CampusFeedArrival> arrivals = [];
  List<String> readingIds = const [];
  double readingPixels = 0;
}

typedef _ReactionKey = (CampusFeedMutationKind, String);

class _MutationState {
  _MutationState(this.scope, this.desired, this.known);
  CampusFeedScope scope;
  bool desired;
  CampusReactionProjection known;
  Completer<CampusMutationOutcome>? waiter;
  CampusFeedMutationIntent? attempt;
  CampusCancellation? cancellation;
  bool running = false, uncertain = false;
  int generation = 0;
  void finish(CampusMutationOutcome outcome) {
    final w = waiter;
    waiter = null;
    if (w != null && !w.isCompleted) w.complete(outcome);
  }
}

/// Session-memory-only read and mutation coordinator. All data is a server
/// projection. No disk cache, fallback posts, optimistic counts, client
/// ranking, local identity/approval or inferred network success.
class CampusFeedRepository extends ChangeNotifier {
  CampusFeedRepository({
    required this.session,
    required this.codec,
    String Function()? mutationIds,
  }) : _mutationIds = mutationIds ?? newCampusMutationId,
       _epoch = session.epoch {
    session.addListener(_sessionChanged);
  }
  final CampusSessionController session;
  final CampusFeedCodec codec;
  final String Function() _mutationIds;
  final Map<CampusFeedScope, _ScopeState> _scopes = {};
  final Map<String, int> _revoked = {};
  final Map<_ReactionKey, _MutationState> _mutations = {};
  final Map<String, int> _likeReceipts = {};
  // Only authenticated ACKs in this account memory; prevents a stale read
  // from resurrecting a relation the server already confirmed removed.
  final Map<_ReactionKey, CampusReactionProjection> _confirmed = {};
  final Map<String, CampusAuthorProjection> _profileAuthors = {};
  int _epoch, _receiptSerial = 0;
  bool _disposed = false;

  bool get authorized =>
      !_disposed && session.session != null && _epoch == session.epoch;
  void _sessionChanged() {
    if (_epoch == session.epoch && session.session != null) return;
    _epoch = session.epoch;
    _reset();
    _notify();
  }

  void _reset() {
    for (final s in _scopes.values) {
      s.generation++;
      s.cancellation?.cancel();
      s.rows.clear();
    }
    _scopes.clear();
    for (final m in _mutations.values) {
      m.generation++;
      m.cancellation?.cancel();
      m.finish(const CampusMutationOutcome(CampusMutationStatus.cancelled));
    }
    _mutations.clear();
    _confirmed.clear();
    _revoked.clear();
    _likeReceipts.clear();
    _profileAuthors.clear();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    session.removeListener(_sessionChanged);
    _disposed = true;
    _reset();
    super.dispose();
  }

  CampusFeedSnapshot state(CampusFeedScope scope) {
    if (!authorized) return const CampusFeedSnapshot();
    final s = _scopes[scope];
    if (s == null) return const CampusFeedSnapshot();
    return CampusFeedSnapshot(
      posts: List.unmodifiable(s.rows),
      loaded: s.loaded,
      loading: s.loading,
      nextCursor: s.cursor,
      failure: s.failure,
      arrivals: List.unmodifiable(s.arrivals),
    );
  }

  CampusPostProjection? post(CampusFeedScope scope, String id) {
    if (!authorized) return null;
    for (final p in _scopes[scope]?.rows ?? const <CampusPostProjection>[]) {
      if (p.id == id) return p;
    }
    return null;
  }

  bool containsAuthorized(String postId) {
    if (!authorized) return false;
    final cutoff = _revoked[postId] ?? -1;
    return _scopes.values.any(
      (s) => s.rows.any(
        (p) => p.id == postId && p.access.read && p.revision > cutoff,
      ),
    );
  }

  static CampusFeedScope detailScope(String id) =>
      CampusFeedScope(CampusFeedKind.detail, resourceId: id);
  Future<CampusPostProjection> getPostDetail(String id) async {
    final scope = detailScope(id);
    await refresh(scope);
    final projected = post(scope, id);
    if (projected == null)
      throw const CampusApiFailure(CampusFailureKind.forbidden);
    return projected;
  }

  /// Only hand in a strictly decoded, current authenticated profile response
  /// (never a locally inferred name/role). Callers capture the request epoch.
  void observeProfileAuthor(
    CampusAuthorProjection author, {
    required int epoch,
  }) {
    if (!authorized || epoch != _epoch) return;
    final current = _profileAuthors[author.id];
    final follow = _latest((
      CampusFeedMutationKind.following,
      author.id,
    ), author.following);
    if (current != null && current.following.revision > follow.revision) return;
    _profileAuthors[author.id] = author.withFollowing(follow);
    _notify();
  }

  CampusAuthorProjection? profileAuthor(String id) =>
      authorized ? _profileAuthors[id] : null;
  void forgetProfileAuthor(String id) {
    _profileAuthors.remove(id);
    _cancelMissingMutations();
    _notify();
  }

  /// Non-persisted reading coordinates contain only stable currently
  /// authorized IDs, never copied bodies or players. Session changes clear
  /// them together with the projected data.
  List<String> readingIds(CampusFeedScope scope) => authorized
      ? List.unmodifiable(_scopes[scope]?.readingIds ?? const [])
      : const [];
  double readingPixels(CampusFeedScope scope) =>
      authorized ? (_scopes[scope]?.readingPixels ?? 0) : 0;
  void recordReading(
    CampusFeedScope scope,
    Iterable<String> ids,
    double pixels,
  ) {
    final s = _scopes[scope];
    if (!authorized || s == null) return;
    final alive = s.rows.map((p) => p.id).toSet();
    s.readingIds = ids.where(alive.contains).toList(growable: false);
    s.readingPixels = pixels.isFinite && pixels > 0 ? pixels : 0;
  }

  /// A monotonically increasing event ID, only for the user's accepted local
  /// false→true intent. A newly mounted tile takes the value as baseline.
  int likeReceipt(String id) => authorized ? (_likeReceipts[id] ?? 0) : 0;
  bool? pendingDesired(CampusFeedMutationKind kind, String id) =>
      authorized ? _mutations[(kind, id)]?.desired : null;
  bool isUncertain(CampusFeedMutationKind kind, String id) =>
      authorized && (_mutations[(kind, id)]?.uncertain ?? false);
  void consumeArrivals(CampusFeedScope scope, Iterable<int> sequences) {
    final s = _scopes[scope];
    if (!authorized || s == null) return;
    final set = sequences.toSet();
    s.arrivals.removeWhere((event) => set.contains(event.sequence));
    // Already delivered by the consumer; no extra rebuild loop.
  }

  Future<CampusFeedSnapshot> loadFirst(CampusFeedScope scope) {
    if (state(scope).loaded) return Future.value(state(scope));
    return _load(scope, CampusFeedReadKind.first);
  }

  Future<CampusFeedSnapshot> refresh(CampusFeedScope scope) => _load(
    scope,
    state(scope).loaded ? CampusFeedReadKind.refresh : CampusFeedReadKind.first,
  );
  Future<CampusFeedSnapshot> loadMore(CampusFeedScope scope) {
    final s = state(scope);
    if (!s.loaded) return loadFirst(scope);
    if (!s.hasMore) return Future.value(s);
    return _load(scope, CampusFeedReadKind.append);
  }

  CampusOperation _readOperation(CampusFeedScope scope) => switch (scope.kind) {
    CampusFeedKind.community => CampusOperation.communityPosts,
    CampusFeedKind.detail => CampusOperation.postDetail,
    _ => CampusOperation.feed,
  };
  Future<CampusFeedSnapshot> _load(
    CampusFeedScope scope,
    CampusFeedReadKind kind,
  ) {
    scope.validate();
    if (!authorized)
      return Future.error(
        const CampusApiFailure(CampusFailureKind.unauthenticated),
      );
    final s = _scopes.putIfAbsent(scope, _ScopeState.new);
    if (s.flight != null &&
        (s.loading == kind ||
            kind == CampusFeedReadKind.append ||
            s.loading == CampusFeedReadKind.first))
      return s.flight!;
    final previous = s.cancellation;
    final signal = CampusCancellation();
    final generation = ++s.generation, epoch = _epoch;
    previous?.cancel();
    final request = CampusFeedRequest(
      scope,
      kind,
      cursor: kind == CampusFeedReadKind.append ? s.cursor : null,
      snapshot: kind == CampusFeedReadKind.first ? null : s.snapshot,
    );
    s.loading = kind;
    s.failure = null;
    s.cancellation = signal;
    final completion = Completer<CampusFeedSnapshot>();
    s.flight = completion.future;
    unawaited(_executeRead(s, request, generation, epoch, signal, completion));
    _notify();
    return completion.future;
  }

  Future<void> _executeRead(
    _ScopeState s,
    CampusFeedRequest request,
    int generation,
    int epoch,
    CampusCancellation signal,
    Completer<CampusFeedSnapshot> completion,
  ) async {
    bool current() =>
        authorized &&
        _epoch == epoch &&
        s.generation == generation &&
        !signal.isCancelled &&
        identical(_scopes[request.scope], s);
    CampusApiFailure? failure;
    try {
      final parts = request.scope.kind == CampusFeedKind.detail
          ? CampusFeedRequestParts(resourceId: request.scope.resourceId)
          : codec.readParts(request);
      final raw = await session.request(
        _readOperation(request.scope),
        resourceId: parts.resourceId,
        body: parts.body,
        query: parts.query,
        cancellation: signal,
      );
      if (!current()) throw const CampusApiFailure(CampusFailureKind.cancelled);
      final batch = request.scope.kind == CampusFeedKind.detail
          ? codec.decodeDetail(raw, request.scope)
          : codec.decodeRead(raw, request);
      if (batch.scope != request.scope)
        throw const CampusApiFailure(CampusFailureKind.invalidResponse);
      // Apply explicit authorization revocations before publishing anything.
      _applyRevocations(batch.revoked);
      _merge(s, request, batch);
    } on CampusApiFailure catch (e) {
      failure = e;
      if (current()) {
        s.failure = e;
        if (e.kind == CampusFailureKind.forbidden ||
            e.kind == CampusFailureKind.invalidResponse) {
          if (e.kind == CampusFailureKind.forbidden &&
              request.scope.kind == CampusFeedKind.detail) {
            _applyRevocations([
              CampusFeedRevocation(request.scope.resourceId!, 0),
            ]);
          }
          s.rows.clear();
          s.arrivals.clear();
          s.readingIds = const [];
          s.readingPixels = 0;
          s.cursor = null;
          s.snapshot = null;
          s.cursorHistory.clear();
          s.loaded = false;
          _cancelMissingMutations();
        }
      }
    } catch (_) {
      failure = const CampusApiFailure(CampusFailureKind.invalidResponse);
      if (current()) s.failure = failure;
    } finally {
      if (current()) {
        s.loading = null;
        s.cancellation = null;
        s.flight = null;
        _notify();
      } else {
        failure = const CampusApiFailure(CampusFailureKind.cancelled);
      }
      if (failure == null)
        completion.complete(state(request.scope));
      else
        completion.completeError(failure);
    }
  }

  CampusPostProjection _fresh(
    CampusPostProjection old,
    CampusPostProjection next,
  ) {
    // Equal projection version is immutable; never accept changed body/ACL
    // under the same version. Reaction versions are independently monotonic.
    if (next.revision == old.revision &&
        (next.author.id != old.author.id ||
            next.author.role != old.author.role ||
            next.audience.kind != old.audience.kind ||
            next.audience.resourceId != old.audience.resourceId ||
            next.access.readReplies != old.access.readReplies ||
            next.access.reply != old.access.reply ||
            next.access.like != old.access.like ||
            next.access.repost != old.access.repost ||
            next.access.bookmark != old.access.bookmark ||
            next.access.share != old.access.share))
      throw const CampusApiFailure(CampusFailureKind.invalidResponse);
    var result = next.revision > old.revision ? next : old;
    for (final kind in CampusFeedMutationKind.values) {
      if (kind == CampusFeedMutationKind.following &&
          old.author.id != next.author.id)
        continue;
      final a = old.reaction(kind), b = next.reaction(kind);
      result = result.withReaction(kind, a.revision >= b.revision ? a : b);
    }
    return result;
  }

  void _merge(_ScopeState s, CampusFeedRequest request, CampusFeedBatch batch) {
    final nextCursor = batch.nextCursor;
    if (request.kind == CampusFeedReadKind.append &&
        (batch.mode != CampusFeedMerge.append ||
            batch.snapshot != request.snapshot ||
            (nextCursor != null &&
                (nextCursor == request.cursor ||
                    s.cursorHistory.contains(nextCursor))))) {
      throw const CampusApiFailure(CampusFailureKind.invalidResponse);
    }
    final oldById = {for (final p in s.rows) p.id: p};
    final incoming = <CampusPostProjection>[];
    final seen = <String>{};
    final excludedMembershipIds = <String>{};
    for (final p in batch.posts) {
      if (!p.access.read || !seen.add(p.id))
        throw const CampusApiFailure(CampusFailureKind.invalidResponse);
      if (p.audience.kind == CampusAudienceKind.classRoom &&
          p.audience.resourceId != session.session?.classId) {
        _applyRevocations([CampusFeedRevocation(p.id, p.revision)]);
        throw const CampusApiFailure(CampusFailureKind.invalidResponse);
      }
      if ((request.scope.kind == CampusFeedKind.wholeSchool &&
              p.audience.kind != CampusAudienceKind.wholeSchool) ||
          (request.scope.kind == CampusFeedKind.community &&
              (p.audience.kind != CampusAudienceKind.community ||
                  p.audience.resourceId != request.scope.resourceId)) ||
          (request.scope.kind == CampusFeedKind.profile &&
              p.author.id != request.scope.resourceId)) {
        throw const CampusApiFailure(CampusFailureKind.invalidResponse);
      }
      if (p.revision <= (_revoked[p.id] ?? -1)) continue;
      if (batch.removedIds.contains(p.id)) continue;
      final previous = oldById[p.id];
      var row = previous == null ? p : _fresh(previous, p);
      for (final kind in CampusFeedMutationKind.values) {
        final key = (
          kind,
          kind == CampusFeedMutationKind.following ? row.author.id : row.id,
        );
        final actual = row.reaction(kind), confirmed = _confirmed[key];
        if (confirmed != null) {
          if (confirmed.revision == actual.revision && !confirmed.same(actual))
            throw const CampusApiFailure(CampusFailureKind.invalidResponse);
          if (confirmed.revision > actual.revision)
            row = row.withReaction(kind, confirmed);
          if (actual.revision > confirmed.revision) _confirmed.remove(key);
        }
      }
      // A stale relationship page cannot reinsert an already confirmed
      // unfollow/unbookmark. Only a later server state can reintroduce it.
      if ((request.scope.kind == CampusFeedKind.following &&
              !row.author.following.active) ||
          (request.scope.kind == CampusFeedKind.bookmarks && !row.bookmarked)) {
        excludedMembershipIds.add(row.id);
        continue;
      }
      incoming.add(row);
    }
    final fetched = {for (final p in incoming) p.id: p};
    final old = s.rows
        .where(
          (p) =>
              !batch.removedIds.contains(p.id) &&
              !excludedMembershipIds.contains(p.id),
        )
        .toList();
    // Existing IDs in deltas update in place. Server-authoritative replace is
    // allowed to reorder. Nothing is ranked or added from a device clock.
    final leading = incoming.where((p) => !oldById.containsKey(p.id)).toList();
    final updated = old.map((p) => fetched[p.id] ?? p).toList();
    final result = switch (batch.mode) {
      CampusFeedMerge.replace => incoming,
      CampusFeedMerge.prepend => [...leading, ...updated],
      CampusFeedMerge.append => [...updated, ...leading],
    };
    // Just the genuinely newly leading, explicitly marked arrival IDs.
    // Never animate first/history pages, dedupe reorders, or restored ACL.
    final oldIds = oldById.keys.toSet();
    final leadingIds = <String>{};
    if (s.loaded && request.kind == CampusFeedReadKind.refresh) {
      for (final p in result) {
        if (oldIds.contains(p.id)) break;
        if (!_revoked.containsKey(p.id)) leadingIds.add(p.id);
      }
    }
    final watermark = s.arrivalWatermark;
    final events = batch.arrivals
        .where((a) => leadingIds.contains(a.id) && a.sequence > watermark)
        .toList();
    for (final arrival in batch.arrivals) {
      if (arrival.sequence > s.arrivalWatermark)
        s.arrivalWatermark = arrival.sequence;
    }
    final resultIds = result.map((p) => p.id).toSet();
    s.arrivals.removeWhere(
      (a) => !resultIds.contains(a.id) || events.any((e) => e.id == a.id),
    );
    s.arrivals.addAll(events.take(3));
    s.rows = result;
    if (s.readingIds.any((id) => !resultIds.contains(id))) {
      s.readingIds = const [];
      s.readingPixels = 0;
    }
    if (request.kind != CampusFeedReadKind.append) s.cursorHistory.clear();
    if (request.cursor case final cursor?) s.cursorHistory.add(cursor);
    s.cursor = nextCursor;
    s.snapshot = batch.snapshot;
    s.loaded = true;
    s.failure = null;
    _cancelMissingMutations();
  }

  void _applyRevocations(List<CampusFeedRevocation> values) {
    for (final rev in values) {
      var highest = rev.revision;
      for (final bucket in _scopes.values) {
        for (final p in bucket.rows) {
          if (p.id == rev.id && p.revision > highest) highest = p.revision;
        }
        bucket.rows.removeWhere((p) => p.id == rev.id);
        bucket.arrivals.removeWhere((a) => a.id == rev.id);
        if (bucket.readingIds.contains(rev.id)) {
          bucket.readingIds = const [];
          bucket.readingPixels = 0;
        }
      }
      if (highest > (_revoked[rev.id] ?? -1)) _revoked[rev.id] = highest;
      _likeReceipts.remove(rev.id);
      for (final kind in CampusFeedMutationKind.values) {
        if (kind != CampusFeedMutationKind.following)
          _confirmed.remove((kind, rev.id));
      }
    }
    _cancelMissingMutations();
  }

  Iterable<CampusPostProjection> _candidates(
    CampusFeedScope scope,
    _ReactionKey key,
  ) => (_scopes[scope]?.rows ?? const <CampusPostProjection>[]).where(
    (p) => key.$1 == CampusFeedMutationKind.following
        ? p.author.id == key.$2
        : p.id == key.$2,
  );
  CampusAuthorProjection? _profileCandidate(
    CampusFeedScope scope,
    _ReactionKey key,
  ) =>
      key.$1 == CampusFeedMutationKind.following &&
          scope.kind == CampusFeedKind.profile &&
          scope.resourceId == key.$2
      ? _profileAuthors[key.$2]
      : null;
  CampusReactionProjection? _allowed(
    CampusFeedScope scope,
    _ReactionKey key,
    bool desired,
  ) {
    if (!authorized ||
        (key.$1 == CampusFeedMutationKind.following &&
            session.session?.memberId == key.$2))
      return null;
    for (final p in _candidates(scope, key)) {
      if (p.allows(key.$1, desired)) return p.reaction(key.$1);
    }
    final author = _profileCandidate(scope, key);
    if (author != null && (desired ? author.canFollow : author.canUnfollow))
      return author.following;
    return null;
  }

  void _cancelMissingMutations() {
    for (final entry in _mutations.entries.toList()) {
      final m = entry.value;
      if (_candidates(m.scope, entry.key).isEmpty &&
          _profileCandidate(m.scope, entry.key) == null) {
        _mutations.remove(entry.key);
        m.generation++;
        m.cancellation?.cancel();
        m.finish(const CampusMutationOutcome(CampusMutationStatus.cancelled));
      }
    }
  }

  CampusReactionProjection _latest(
    _ReactionKey key,
    CampusReactionProjection fallback,
  ) {
    var latest = fallback;
    final confirmed = _confirmed[key];
    if (confirmed != null && confirmed.revision > latest.revision)
      latest = confirmed;
    for (final s in _scopes.keys) {
      for (final p in _candidates(s, key)) {
        final value = p.reaction(key.$1);
        if (value.revision > latest.revision) latest = value;
      }
    }
    if (key.$1 == CampusFeedMutationKind.following) {
      final author = _profileAuthors[key.$2];
      if (author != null && author.following.revision > latest.revision)
        latest = author.following;
    }
    return latest;
  }

  void _project(_ReactionKey key, CampusReactionProjection actual) {
    final known = _confirmed[key];
    if (known == null || actual.revision >= known.revision)
      _confirmed[key] = actual;
    if (key.$1 == CampusFeedMutationKind.following) {
      final author = _profileAuthors[key.$2];
      if (author != null && author.following.revision <= actual.revision)
        _profileAuthors[key.$2] = author.withFollowing(actual);
    }
    for (final entry in _scopes.entries) {
      final s = entry.value;
      final same = _candidates(entry.key, key).map((p) => p.id).toSet();
      s.rows = s.rows
          .map(
            (p) =>
                same.contains(p.id) &&
                    p.reaction(key.$1).revision <= actual.revision
                ? p.withReaction(key.$1, actual)
                : p,
          )
          .toList();
      // Unfollowing / unbookmarking modifies only the corresponding list,
      // not underlying read authorization. Adding never inserts fake rows.
      final removal =
          !actual.active &&
          ((key.$1 == CampusFeedMutationKind.following &&
                  entry.key.kind == CampusFeedKind.following) ||
              (key.$1 == CampusFeedMutationKind.bookmark &&
                  entry.key.kind == CampusFeedKind.bookmarks));
      if (removal) {
        if (s.readingIds.any(same.contains)) {
          s.readingIds = const [];
          s.readingPixels = 0;
        }
        s.rows.removeWhere((p) => same.contains(p.id));
        s.arrivals.removeWhere((a) => same.contains(a.id));
        // Invalidate any in-flight page using the obsolete relationship set.
        s.generation++;
        s.cancellation?.cancel();
        s.flight = null;
        s.loading = null;
        s.cancellation = null;
        s.cursor = null;
        s.snapshot = null;
        s.cursorHistory.clear();
      }
    }
  }

  Future<CampusMutationOutcome> mutate(
    CampusFeedScope scope,
    CampusFeedMutationKind kind,
    String resourceId,
    bool desired,
  ) {
    final key = (kind, resourceId);
    final source = _allowed(scope, key, desired);
    if (source == null)
      return Future.value(
        const CampusMutationOutcome(
          CampusMutationStatus.rejected,
          failure: CampusApiFailure(CampusFailureKind.forbidden),
        ),
      );
    final known = _latest(key, source);
    final existing = _mutations[key];
    if (existing == null && known.active == desired)
      return Future.value(
        CampusMutationOutcome(CampusMutationStatus.unchanged, actual: known),
      );
    final m = existing ?? _MutationState(scope, desired, known);
    if (m.waiter != null && m.desired == desired && m.running)
      return m.waiter!.future;
    m.finish(
      CampusMutationOutcome(CampusMutationStatus.superseded, actual: m.known),
    );
    m.scope = scope;
    m.desired = desired;
    m.waiter = Completer<CampusMutationOutcome>();
    final future = m.waiter!.future;
    _mutations[key] = m;
    if (!m.running) _startMutation(key, m);
    _notify();
    return future;
  }

  Future<CampusMutationOutcome> retryMutation(
    CampusFeedMutationKind kind,
    String id,
  ) {
    final m = _mutations[(kind, id)];
    if (m == null)
      return Future.value(
        const CampusMutationOutcome(CampusMutationStatus.cancelled),
      );
    return mutate(m.scope, kind, id, m.desired);
  }

  void _startMutation(_ReactionKey key, _MutationState m) {
    m.running = true;
    m.uncertain = false;
    unawaited(_drain(key, m, _epoch, m.generation));
  }

  CampusOperation _mutationOperation(CampusFeedMutationKind kind) =>
      switch (kind) {
        CampusFeedMutationKind.like ||
        CampusFeedMutationKind.repost => CampusOperation.setReaction,
        CampusFeedMutationKind.bookmark => CampusOperation.setBookmark,
        CampusFeedMutationKind.following => CampusOperation.setFollowing,
      };
  Future<void> _drain(
    _ReactionKey key,
    _MutationState m,
    int epoch,
    int generation,
  ) async {
    bool current() =>
        authorized &&
        _epoch == epoch &&
        m.generation == generation &&
        identical(_mutations[key], m);
    final start = m.known.active;
    void done(CampusMutationOutcome outcome, {bool cue = false}) {
      if (!current()) return;
      // Final actual server projection, then one local cue if it is the current
      // accepted intent (never for intermediate, remote refresh or failure).
      _project(key, m.known);
      if (cue &&
          key.$1 == CampusFeedMutationKind.like &&
          m.known.active &&
          !start)
        _likeReceipts[key.$2] = ++_receiptSerial;
      _mutations.remove(key);
      m.running = false;
      m.finish(outcome);
      _notify();
    }

    try {
      while (current()) {
        final allowed = _allowed(m.scope, key, m.attempt?.desired ?? m.desired);
        if (allowed == null) {
          done(
            CampusMutationOutcome(
              CampusMutationStatus.rejected,
              actual: m.known,
              failure: const CampusApiFailure(CampusFailureKind.forbidden),
            ),
          );
          return;
        }
        m.known = _latest(key, m.known);
        if (m.attempt == null && m.known.active == m.desired) {
          done(
            CampusMutationOutcome(
              CampusMutationStatus.unchanged,
              actual: m.known,
            ),
          );
          return;
        }
        final intent = m.attempt ??= CampusFeedMutationIntent(
          kind: key.$1,
          resourceId: key.$2,
          desired: m.desired,
          mutationId: _mutationIds(),
        );
        final signal = CampusCancellation();
        m.cancellation = signal;
        final parts = codec.mutationParts(intent);
        CampusFeedMutationReceipt receipt;
        try {
          final raw = await session.request(
            _mutationOperation(key.$1),
            resourceId: parts.resourceId,
            body: parts.body,
            query: parts.query,
            mutationId: intent.mutationId,
            cancellation: signal,
          );
          if (!current()) return;
          receipt = codec.decodeMutation(raw, intent);
          if (receipt.kind != key.$1 ||
              receipt.resourceId != key.$2 ||
              receipt.mutationId != intent.mutationId ||
              (receipt.accepted && receipt.state.active != intent.desired))
            throw const CampusApiFailure(CampusFailureKind.invalidResponse);
          _applyRevocations(receipt.revoked);
          if (!current()) {
            _notify();
            return;
          }
          final latest = _latest(key, m.known);
          if (receipt.state.revision == latest.revision &&
              !receipt.state.same(latest))
            throw const CampusApiFailure(CampusFailureKind.invalidResponse);
          if (receipt.state.revision < latest.revision) {
            // A later verified projection superseded the old receipt. Do not
            // replay an acknowledged idempotency key forever or celebrate the
            // stale response; respect the newest actual server state.
            m.known = latest;
            m.attempt = null;
            m.cancellation = null;
            if (m.desired != intent.desired) continue;
            done(
              CampusMutationOutcome(
                CampusMutationStatus.superseded,
                actual: latest,
              ),
            );
            return;
          }
          m.known = receipt.state;
        } on CampusApiFailure catch (e) {
          if (!current()) return;
          if (const {
            CampusFailureKind.forbidden,
            CampusFailureKind.rejected,
            CampusFailureKind.unconfigured,
            CampusFailureKind.unsupported,
          }.contains(e.kind)) {
            m.attempt = null;
            if (m.desired != intent.desired) continue;
            done(
              CampusMutationOutcome(
                CampusMutationStatus.rejected,
                actual: m.known,
                failure: e,
              ),
            );
            return;
          }
          // Ambiguous timeout/disconnect/malformed receipt might have committed.
          // Keep the original intent and idempotency key; retry it explicitly.
          m.running = false;
          m.uncertain = true;
          m.cancellation = null;
          m.finish(
            CampusMutationOutcome(
              CampusMutationStatus.uncertain,
              actual: m.known,
              failure: e,
            ),
          );
          _notify();
          return;
        }
        m.attempt = null;
        m.cancellation = null;
        if (m.desired != intent.desired) continue;
        done(
          CampusMutationOutcome(
            receipt.accepted
                ? CampusMutationStatus.confirmed
                : CampusMutationStatus.rejected,
            actual: m.known,
            failure: receipt.accepted
                ? null
                : const CampusApiFailure(CampusFailureKind.rejected),
          ),
          cue: receipt.accepted && intent.desired,
        );
        return;
      }
    } catch (_) {
      if (!current()) return;
      m.running = false;
      m.uncertain = true;
      m.cancellation = null;
      m.finish(
        CampusMutationOutcome(
          CampusMutationStatus.uncertain,
          actual: m.known,
          failure: const CampusApiFailure(CampusFailureKind.invalidResponse),
        ),
      );
      _notify();
    }
  }
}

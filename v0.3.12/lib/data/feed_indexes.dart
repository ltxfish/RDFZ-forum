part of 'models.dart';

/// Keep the existing mutable List API (including tests/migrations) but count
/// structural changes. Indexes cache *keys and object references*, never
/// authorization decisions or private comment views.
class _VersionedList<E> extends ListBase<E> {
  final List<E> _items = [];
  int version = 0;
  @override
  int get length => _items.length;
  @override
  set length(int value) {
    _items.length = value;
    version++;
  }

  @override
  E operator [](int index) => _items[index];
  @override
  void operator []=(int index, E value) {
    _items[index] = value;
    version++;
  }

  @override
  Iterator<E> get iterator => _items.iterator;
  @override
  void add(E value) {
    _items.add(value);
    version++;
  }

  @override
  void addAll(Iterable<E> iterable) {
    version++;
    try {
      _items.addAll(iterable);
    } finally {
      version++;
    }
  }

  @override
  void clear() {
    _items.clear();
    version++;
  }

  @override
  void insert(int index, E element) {
    _items.insert(index, element);
    version++;
  }

  @override
  void insertAll(int index, Iterable<E> iterable) {
    version++;
    try {
      _items.insertAll(index, iterable);
    } finally {
      version++;
    }
  }

  @override
  bool remove(Object? value) {
    final changed = _items.remove(value);
    if (changed) version++;
    return changed;
  }

  @override
  E removeAt(int index) {
    final value = _items.removeAt(index);
    version++;
    return value;
  }

  @override
  E removeLast() {
    final value = _items.removeLast();
    version++;
    return value;
  }

  @override
  void removeWhere(bool Function(E) test) {
    version++;
    try {
      _items.removeWhere(test);
    } finally {
      version++;
    }
  }

  @override
  void retainWhere(bool Function(E) test) {
    version++;
    try {
      _items.retainWhere(test);
    } finally {
      version++;
    }
  }

  @override
  void removeRange(int start, int end) {
    version++;
    _items.removeRange(start, end);
  }

  @override
  void replaceRange(int start, int end, Iterable<E> replacements) {
    version++;
    try {
      _items.replaceRange(start, end, replacements);
    } finally {
      version++;
    }
  }

  @override
  void sort([int Function(E, E)? compare]) {
    version++;
    try {
      _items.sort(compare);
    } finally {
      version++;
    }
  }

  @override
  void shuffle([Random? random]) {
    version++;
    try {
      _items.shuffle(random);
    } finally {
      version++;
    }
  }
}

/// IDs and class membership on Reply/Post are final; a structure generation
/// captures insert/remove/load/reset/rollback. Read permission is rechecked
/// on every lookup: an approved post can be revoked or clock-held at any time.
class _FeedIndexes {
  int _postVersion = -1, _replyVersion = -1;
  final Map<String, List<Post>> _postsById = {};
  final Map<String, List<Reply>> _repliesByParent = {};
  final Map<(String, String), int> _replyCountsByClass = {};
  final Map<(String, String?), List<Reply>> _sortedReplies = {};

  void clear() {
    _postVersion = -1;
    _replyVersion = -1;
    _postsById.clear();
    _repliesByParent.clear();
    _replyCountsByClass.clear();
    _sortedReplies.clear();
  }

  List<Post> postsForId(_VersionedList<Post> posts, String id) {
    if (_postVersion != posts.version) {
      _postsById.clear();
      for (final p in posts) {
        (_postsById[p.id] ??= []).add(p);
      }
      _postVersion = posts.version;
    }
    return _postsById[id] ?? const [];
  }

  void _ensureReplies(_VersionedList<Reply> replies) {
    if (_replyVersion == replies.version) return;
    _repliesByParent.clear();
    _replyCountsByClass.clear();
    _sortedReplies.clear();
    for (final r in replies) {
      (_repliesByParent[r.postId] ??= []).add(r);
      final key = (r.postId, r.classId);
      _replyCountsByClass.update(key, (n) => n + 1, ifAbsent: () => 1);
    }
    _replyVersion = replies.version;
  }

  List<Reply> rawReplies(_VersionedList<Reply> replies, String postId) {
    _ensureReplies(replies);
    return _repliesByParent[postId] ?? const [];
  }

  int count(_VersionedList<Reply> replies, Post p) {
    _ensureReplies(replies);
    return p.groupId != null
        ? (_repliesByParent[p.id]?.length ?? 0)
        : (_replyCountsByClass[(p.id, p.classId)] ?? 0);
  }

  List<Reply> sortedReplies(_VersionedList<Reply> replies, Post p) {
    _ensureReplies(replies);
    final key = (p.id, p.groupId != null ? null : p.classId);
    return List.of(
      _sortedReplies.putIfAbsent(key, () {
        final matches = (_repliesByParent[p.id] ?? const <Reply>[])
            .where((r) => p.groupId != null || r.classId == p.classId)
            .toList();
        matches.sort((a, b) => a.at.compareTo(b.at));
        return matches;
      }),
    );
  }
}

/// Cache ranked and chronological ordering by an exact eligible-object list
/// (identity comparison) and live engagement/follow fields. A caller must
/// provide fresh allowed candidates on EVERY access. No stale approval or
/// filtered private text can leak through a cached ranking.
class _CampusFeedCache {
  List<Post> _eligible = const [];
  List<(int, int, bool)> _signals = const [];
  List<Post>? _ranked, _chronological;
  int? _minute;

  void clear() {
    _eligible = const [];
    _signals = const [];
    _ranked = null;
    _chronological = null;
    _minute = null;
  }

  List<Post> order(
    List<Post> candidates,
    Set<String> following,
    DateTime now, {
    required bool chronological,
  }) {
    if (!_same(candidates, _eligible)) {
      _eligible = List.of(candidates);
      _ranked = null;
      _chronological = null;
    }
    if (chronological) {
      _chronological ??= List.of(candidates)..sort(_byTime);
      return List.of(_chronological!);
    }
    // Suppress pointless reorder on per-frame rebuilds: freshness scores
    // are recalculated per minute, not per millisecond. Eligibility uses
    // the actual clock, including clock rollback and dwell deadlines.
    final minute = now.millisecondsSinceEpoch ~/ 60000;
    final signals = [
      for (final p in candidates)
        (p.likes, p.reposts, following.contains(p.authorId)),
    ];
    if (_ranked == null ||
        _minute != minute ||
        !listEquals(signals, _signals)) {
      _signals = signals;
      _minute = minute;
      _ranked = rankCampus(
        candidates.map(
          (p) => CampusRankItem(
            p,
            p.id,
            p.classId,
            p.at,
            p.likes,
            p.reposts,
            following.contains(p.authorId),
          ),
        ),
        DateTime.fromMillisecondsSinceEpoch(minute * 60000, isUtc: true),
      );
    }
    return List.of(_ranked!);
  }

  static int _byTime(Post a, Post b) {
    final t = b.at.compareTo(a.at);
    return t == 0 ? a.id.compareTo(b.id) : t;
  }

  static bool _same(List<Post> a, List<Post> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }
}

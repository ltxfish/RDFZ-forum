// Client-side offline prototype only. Server must authenticate class
// membership, enforce visibility, use authoritative clocks and verify receipts.
import 'dart:math' as math;

class CampusSession {
  final String memberId, classId;
  const CampusSession({required this.memberId, required this.classId});
  bool belongsTo(String id) => classId.isNotEmpty && id == classId;
}

abstract class CampusReviewGateway {
  Future<CampusVerdict> review(CampusReviewInput input);
}

enum CampusVerdict { approved, blocked, needsHuman, unavailable }

enum CampusPhase {
  classOnly,
  holding,
  queued,
  reviewing,
  needsHuman,
  blocked,
  approved,
}

class CampusReviewInput {
  final String postId;
  final int revision;
  final String body;
  // No identity metadata. Free text is NOT anonymized: real online integration
  // needs consent, data minimization/redaction and retention rules.
  final List<String> classComments;
  final bool hasAttachment;
  CampusReviewInput({
    required this.postId,
    required this.revision,
    required this.body,
    required Iterable<String> classComments,
    required this.hasAttachment,
  }) : classComments = List<String>.unmodifiable(classComments);
}

class PublicationState {
  PublicationState({this.revision = 0, this.holdReason, this.editedAtMs});
  int revision;
  String? holdReason;
  int? editedAtMs;
  // Never restore an authorization from an untrusted client cache.
  int? approvedRevision;
  int? activeRevision;
  void changed() {
    revision++;
    approvedRevision = null;
    activeRevision = null;
  }

  Map<String, Object?> toJson() => {
    'revision': revision,
    if (holdReason != null) 'hold': holdReason,
    if (editedAtMs != null) 'editedAtMs': editedAtMs,
  };
  factory PublicationState.restore(Object? raw) {
    if (raw is! Map) return PublicationState();
    final rev = raw['revision'], hold = raw['hold'];
    return PublicationState(
      revision: rev is int && rev >= 0 ? rev : 0,
      editedAtMs: raw['editedAtMs'] is int ? raw['editedAtMs'] as int : null,
      holdReason: hold == null
          ? null
          : hold == 'blocked'
          ? 'blocked'
          : 'human',
    );
  }
}

class CampusRankItem<T> {
  final T value;
  final String id, classKey;
  final int createdMs, likes, reposts;
  final bool followed;
  const CampusRankItem(
    this.value,
    this.id,
    this.classKey,
    this.createdMs,
    this.likes,
    this.reposts,
    this.followed,
  );
}

// Input already filtered for approved posts. Never rank on private comments,
// sensitive attributes, clicks or screen time.
List<T> rankCampus<T>(
  Iterable<CampusRankItem<T>> input,
  DateTime now, {
  bool chronological = false,
}) {
  final pool = input.toList(), ms = now.millisecondsSinceEpoch;
  double score(CampusRankItem<T> p) {
    final hours = math.max(0, ms - p.createdMs) / 3600000;
    final engagement = math.min(
      12.0,
      2.5 * math.log(1 + math.max(0, p.likes)) +
          1.5 * math.log(1 + math.max(0, p.reposts)),
    );
    return 100 / (1 + hours / 18) + engagement + (p.followed ? 4 : 0);
  }

  // Compute the logarithms and time-decay once per candidate, not once per
  // comparison. Scores remain exactly the same as the prior ranking rule.
  final scoreByItem = {
    if (!chronological)
      for (final item in pool) item: score(item),
  };
  pool.sort((a, b) {
    final byScore = chronological
        ? 0
        : scoreByItem[b]!.compareTo(scoreByItem[a]!);
    if (byScore != 0) return byScore;
    final byTime = b.createdMs.compareTo(a.createdMs);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  });
  if (chronological) return pool.map((p) => p.value).toList();
  // Each class contributes its best remaining candidate to a min-heap.
  // The numeric index is the already-determined rank; selecting alternatives
  // does not recalculate any score. O(n log numberOfClasses), not O(n*classes).
  final next = List<int>.filled(pool.length, -1);
  final byClass = <String, int>{};
  for (var i = pool.length - 1; i >= 0; i--) {
    final clazz = pool[i].classKey;
    next[i] = byClass[clazz] ?? -1;
    byClass[clazz] = i;
  }
  final heap = _RankHeap();
  for (final i in byClass.values) {
    heap.push(i);
  }
  String? last;
  var run = 0;
  final result = <T>[];
  while (heap.isNotEmpty) {
    var index = heap.pop();
    if (run >= 2 && pool[index].classKey == last && heap.isNotEmpty) {
      final deferred = index;
      index = heap.pop();
      heap.push(deferred);
    }
    final item = pool[index];
    result.add(item.value);
    if (next[index] >= 0) heap.push(next[index]);
    run = item.classKey == last ? run + 1 : 1;
    last = item.classKey;
  }
  return result;
}

class _RankHeap {
  final List<int> _items = [];
  bool get isNotEmpty => _items.isNotEmpty;
  void push(int value) {
    var i = _items.length;
    _items.add(value);
    while (i > 0) {
      final parent = (i - 1) ~/ 2;
      if (_items[parent] <= value) break;
      _items[i] = _items[parent];
      i = parent;
    }
    _items[i] = value;
  }

  int pop() {
    final head = _items.first, last = _items.removeLast();
    if (_items.isEmpty) return head;
    var i = 0;
    while (true) {
      final left = 2 * i + 1;
      if (left >= _items.length) break;
      final right = left + 1;
      final child = right < _items.length && _items[right] < _items[left]
          ? right
          : left;
      if (_items[child] >= last) break;
      _items[i] = _items[child];
      i = child;
    }
    _items[i] = last;
    return head;
  }
}

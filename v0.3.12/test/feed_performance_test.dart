import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/data/models.dart';

const _count = 3000;
const _classes = 60;
final _now = DateTime.utc(2026, 12, 25, 12);
final _clock = _now.millisecondsSinceEpoch;

ForumStore syntheticForum() {
  final s = ForumStore(clock: () => _now);
  s.posts.clear();
  s.replies.clear();
  final random = Random(1206);
  for (var i = 0; i < _count; i++) {
    final classId = i % 3 == 0 ? ForumStore.demoClass : 'demo-${i % _classes}';
    final p = Post(
      id: 'synthetic-p-$i',
      authorId: 'synthetic-u-${i % 700}',
      classId: classId,
      body: const ['旧书交换', '社团招新', '校庆志愿者', '物理小实验'][i % 4],
      board: i % 5 == 0 ? '本班级' : ForumStore.publicBoard,
      at:
          _clock -
          (24 + random.nextInt(96)) * 3600000 -
          random.nextInt(3600000),
      likes: random.nextInt(160),
      reposts: random.nextInt(24),
    );
    if (i % 7 != 0 && i % 5 != 0) p.publication.approvedRevision = 0;
    if (i % 97 == 0) p.publication.holdReason = 'human';
    s.posts.add(p);
    for (var j = 0; j < 4; j++) {
      s.replies.add(
        Reply(
          id: 'synthetic-r-$i-$j',
          postId: p.id,
          classId: classId,
          authorId: 'synthetic-u-$j',
          body: '本班讨论 $j',
          at: p.at + 5000 * (4 - j),
        ),
      );
    }
    if (i % 11 == 0) {
      s.replies.add(
        Reply(
          id: 'foreign-$i',
          postId: p.id,
          classId: 'other',
          authorId: 'synthetic-foreign',
          body: '不得进入讨论',
          at: p.at + 25000,
        ),
      );
    }
  }
  return s;
}

int medianMicros(void Function() op, {int runs = 7}) {
  op(); // warm up
  final measurements = <int>[];
  for (var i = 0; i < runs; i++) {
    final stopwatch = Stopwatch()..start();
    op();
    measurements.add(stopwatch.elapsedMicroseconds);
  }
  measurements.sort();
  return measurements[measurements.length ~/ 2];
}

void main() {
  test('large synthetic school/class feed and reply-query fixture', () {
    final s = syntheticForum();
    final reviewed = s.posts.where(s.inSchool).map((p) => p.id).toSet();
    final school = s.feedFor('全校');
    expect(school.map((p) => p.id).toSet(), reviewed);
    expect(s.feed.map((p) => p.id).toSet(), reviewed);
    expect(
      s.feedFor('本班级').every((p) => p.classId == ForumStore.demoClass),
      isTrue,
    );
    final watch = medianMicros(() {
      var count = 0;
      for (final p in s.posts) {
        count += s.visibleReplyCount(p);
      }
      // 1000 current-class posts x four valid replies. No foreign counts.
      expect(count, 4000);
    });
    var n = 0;
    final feed = medianMicros(() {
      for (final tab in ForumStore.tabs) {
        n += s.feedFor(tab).length;
      }
    });
    final byId = medianMicros(() {
      for (final p in s.posts) {
        if (s.postById(p.id) != null) n++;
      }
    });
    expect(n, greaterThan(0));
    // Report host timings, not frame rate; timings are not CI pass criteria.
    // ignore: avoid_print
    print(
      'synthetic_feed_us=$feed synthetic_reply_counts_us=$watch synthetic_id_lookups_us=$byId',
    );
    s.dispose();
  });

  test(
    'warm school ranking never caches class access, revision, holds or clock authorization',
    () {
      var now = _now;
      final s = ForumStore(clock: () => now);
      s.posts.clear();
      final foreign = Post(
        id: 'remote',
        authorId: 'a',
        classId: 'foreign',
        body: '候选',
        at: now.millisecondsSinceEpoch - 86400000,
      );
      foreign.publication.approvedRevision = 0;
      s.posts.add(foreign);
      expect(s.feed, [foreign]);
      expect(s.feedFor('全校'), contains(foreign));
      expect(s.postById(foreign.id), same(foreign));
      // Even inside one ranking minute and without notifyListeners, roll back one ms.
      now = now.subtract(const Duration(milliseconds: 1));
      expect(s.feed, isEmpty);
      expect(s.feedFor('全校'), isEmpty);
      expect(s.postById(foreign.id), isNull);
      now = _now;
      expect(s.feed, contains(foreign));
      foreign.publication.changed();
      expect(s.feed, isEmpty);
      foreign.publication.approvedRevision = foreign.publication.revision;
      expect(s.feed, contains(foreign));
      foreign.publication.holdReason = 'human';
      expect(s.feed, isEmpty);
      expect(s.postById(foreign.id), isNull);
      foreign.publication.holdReason = null;
      s.hidden.add(foreign.id);
      expect(s.feed, isEmpty);
      s.hidden.remove(foreign.id);
      expect(s.feed, contains(foreign));
      s.posts.clear();
      expect(s.feed, isEmpty);
      expect(s.postById(foreign.id), isNull);
    },
  );
  test(
    'reply indexes use live structural generation and class scope, outputs are detached',
    () {
      final s = ForumStore();
      final p = Post(id: 'local', authorId: 'a', body: '本班');
      s.posts.add(p);
      s.replies.add(
        Reply(id: 'r1', postId: p.id, authorId: 'a', body: '甲', at: 2),
      );
      expect(s.visibleReplyCount(p), 1);
      s.replies.add(
        Reply(id: 'r2', postId: p.id, authorId: 'b', body: '乙', at: 1),
      );
      final privateWrong = Reply(
        id: 'r3',
        postId: p.id,
        authorId: 'c',
        body: '跨班',
        classId: 'foreign',
      );
      s.replies.add(privateWrong);
      final sorted = s.repliesTo(p);
      expect(sorted.map((r) => r.id), ['r2', 'r1']);
      sorted.clear();
      expect(s.visibleReplyCount(p), 2);
      s.replies.removeWhere((r) {
        s.visibleReplyCount(
          p,
        ); // reentrant observation must not freeze a stale index
        return r.id == 'r1';
      });
      expect(s.visibleReplyCount(p), 1);
      expect(s.repliesTo(p).map((r) => r.id), ['r2']);
      s.replies.clear();
      expect(s.visibleReplyCount(p), 0);
      final copy = s.feed;
      copy.clear();
      expect(s.feed, isNotEmpty);
    },
  );

  test(
    'heap diversity yields same output as straightforward reference algorithm',
    () {
      final rng = Random(181);
      for (final numClasses in [1, 2, 10, 90]) {
        final items = List.generate(
          600,
          (i) => CampusRankItem(
            i,
            'id-$i',
            'class-${rng.nextInt(numClasses)}',
            _clock - rng.nextInt(800000000),
            rng.nextInt(100),
            rng.nextInt(30),
            rng.nextBool(),
          ),
        );
        double score(CampusRankItem<int> x) {
          final hours = max(0, _clock - x.createdMs) / 3600000;
          return 100 / (1 + hours / 18) +
              min(12, 2.5 * log(1 + x.likes) + 1.5 * log(1 + x.reposts)) +
              (x.followed ? 4 : 0);
        }

        final sorted = List.of(items)
          ..sort((a, b) {
            final by = score(b).compareTo(score(a));
            if (by != 0) return by;
            final time = b.createdMs.compareTo(a.createdMs);
            return time != 0 ? time : a.id.compareTo(b.id);
          });
        String? last;
        var run = 0;
        final expected = <int>[];
        while (sorted.isNotEmpty) {
          var idx = 0;
          if (run >= 2 && sorted.first.classKey == last) {
            final next = sorted.indexWhere((p) => p.classKey != last);
            if (next >= 0) idx = next;
          }
          final p = sorted.removeAt(idx);
          expected.add(p.value);
          run = p.classKey == last ? run + 1 : 1;
          last = p.classKey;
        }
        expect(rankCampus(items, _now), expected);
      }
    },
  );
}

import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';

/// Deterministic synthetic campus data; no student or remote storage.
class _Disk {
  var raw = '{}';
  var writes = 0;
  var pending = 0;
  var maxPending = 0;
  var failNext = false;
  bool captureLog = false;
  final written = <Map<String, dynamic>>[];
  Completer<void>? gate;
  Future<Object?> call(MethodCall call) async {
    switch (call.method) {
      case 'read':
        return raw;
      case 'save':
        writes++;
        pending++;
        if (pending > maxPending) maxPending = pending;
        try {
          final held = gate;
          gate = null;
          if (held != null) await held.future;
          if (failNext) {
            failNext = false;
            throw PlatformException(code: 'write');
          }
          raw = call.arguments as String;
          if (captureLog)
            written.add((jsonDecode(raw) as Map).cast<String, dynamic>());
        } finally {
          pending--;
        }
        return null;
      default:
        return null;
    }
  }
}

final epoch = DateTime.utc(2026, 12, 25);

Map<String, Object> fixture([int count = 4000]) => {
  'schema': 1,
  'mine': List.generate(
    count,
    (i) => {
      'id': 'p$i',
      'author': ForumStore.meId,
      'board': '本班级',
      'body': '合成测试校园讨论 $i ${List.filled(30, '校园').join()}',
      'at': epoch.millisecondsSinceEpoch - i * 1000,
    },
  ),
  'replies': List.generate(
    count * 2,
    (i) => {
      'id': 'r$i',
      'parent': 'p${i % count}',
      'author': ForumStore.meId,
      'body': '合成回复 $i',
      'at': epoch.millisecondsSinceEpoch + i,
    },
  ),
};
int percentile(List<int> values, double percentile) {
  final sorted = [...values]..sort();
  return sorted[((sorted.length - 1) * percentile).round()];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('perf.disk');
  late _Disk disk;
  setUp(() {
    disk = _Disk();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, disk.call);
  });
  Future<ForumStore> load() async {
    final s = ForumStore(channel: channel, clock: () => epoch);
    await s.load();
    return s;
  }

  test(
    'synthetic large store: local startup and high-frequency action latency',
    () async {
      disk.raw = jsonEncode(fixture());
      final loadTimes = <int>[];
      // repeat on same fixed fixture, keep storage read/JSON parse in the measurement
      for (var i = 0; i < 4; i++) {
        final timer = Stopwatch()..start();
        final reading = await load();
        loadTimes.add(timer.elapsedMicroseconds);
        expect(reading.posts.length, greaterThan(4000));
        expect(reading.replies.length, greaterThan(8000));
        reading.dispose();
      }
      final store = await load();
      final post = store.postById('p0')!;
      final gate = Completer<void>();
      disk.gate = gate;
      final samples = <int>[];
      final total = Stopwatch()..start();
      // Hold first durable write to simulate a busy device storage queue.
      // For fairness in before/after, each interaction is timed synchronously.
      for (var i = 0; i < 24; i++) {
        final w = Stopwatch()..start();
        store.toggleLike(post);
        samples.add(w.elapsedMicroseconds);
        expect(post.liked, i.isEven);
      }
      gate.complete();
      expect(await store.lastSave, isTrue);
      final totalMicros = total.elapsedMicroseconds;
      expect(disk.maxPending, 1);
      expect(
        (jsonDecode(disk.raw)['likes'] as List).contains(post.id),
        isFalse,
      );
      // Host timing only; no FPS claims or flaky time-threshold assertions.
      // ignore: avoid_print
      print(
        'FLUID_DATA_BENCH load_median_us=${percentile(loadTimes, 0.5)} '
        'action_p50_us=${percentile(samples, 0.5)} action_p95_us=${percentile(samples, 0.95)} '
        'native_writes=${disk.writes} durable_burst_us=$totalMicros',
      );
      store.dispose();
    },
  );

  test(
    'pending engagement merges while one durable write is blocked',
    () async {
      final s = await load();
      final p = s.postById('s1')!;
      final gate = Completer<void>();
      disk.gate = gate;
      s.toggleLike(p);
      final first = s.lastSave;
      await Future<void>.delayed(Duration.zero);
      expect(disk.writes, 1);
      for (var i = 0; i < 25; i++) {
        s.toggleLike(p);
      }
      s.toggleBookmark(p);
      s.toggleFollow('focus');
      final finalBatch = s.lastSave;
      expect(finalBatch, isNot(same(first)));
      expect(postFlags(s, p), [false, true, true]);
      expect(disk.writes, 1);
      gate.complete();
      expect(await first, isTrue);
      expect(await finalBatch, isTrue);
      expect(disk.writes, 2);
      final restored = await load();
      expect(postFlags(restored, restored.postById(p.id)!), [
        false,
        true,
        true,
      ]);
      expect(disk.maxPending, 1);
    },
  );
  test(
    'structural save boundaries and group snapshots are never merged',
    () async {
      disk.captureLog = true;
      final s = await load();
      final p = s.postById('s1')!;
      s.toggleLike(p);
      final prior = s.lastSave;
      final group = s.createGroup('甲组', intro: '创建时的简介');
      final created = s.lastSave;
      s.toggleBookmark(p);
      final after = s.lastSave;
      s.updateGroup(group, intro: '更新后的简介', listed: true);
      final updated = s.lastSave;
      expect(identical(prior, created), isFalse);
      expect(identical(created, after), isFalse);
      expect(identical(after, updated), isFalse);
      expect(await updated, isTrue);
      expect(disk.written, hasLength(4));
      expect(disk.written[0]['groups'], isEmpty);
      // A new local community cannot fabricate other peoples' membership.
      // Structural boundaries must still keep the detached earlier metadata.
      expect((disk.written[1]['groups'] as List).single['members'], [
        ForumStore.meId,
      ]);
      expect((disk.written[2]['groups'] as List).single['members'], [
        ForumStore.meId,
      ]);
      expect((disk.written[3]['groups'] as List).single['members'], [
        ForumStore.meId,
      ]);
      expect((disk.written[1]['groups'] as List).single['body'], '创建时的简介');
      expect((disk.written[2]['groups'] as List).single['body'], '创建时的简介');
      expect((disk.written[3]['groups'] as List).single['body'], '更新后的简介');
      expect((disk.written[1]['groups'] as List).single['listed'], isFalse);
      expect((disk.written[3]['groups'] as List).single['listed'], isTrue);
    },
  );
  test(
    'failed engagement batch stays retryable and preserves last intended state',
    () async {
      final s = await load();
      final p = s.postById('s1')!;
      disk.failNext = true;
      s.toggleLike(p);
      s.toggleBookmark(p);
      expect(await s.lastSave, isFalse);
      expect(s.saveError, isNotNull);
      expect(p.liked, isTrue);
      expect(p.bookmarked, isTrue);
      expect(await s.save(), isTrue);
      expect(s.saveError, isNull);
      final restored = await load();
      final q = restored.postById(p.id)!;
      expect(q.liked, isTrue);
      expect(q.bookmarked, isTrue);
    },
  );
  test(
    'failed distinct post commit and later reactions leave no phantom post',
    () async {
      final s = await load();
      final p = s.postById('s1')!;
      final gate = Completer<void>();
      disk.gate = gate;
      disk.failNext = true;
      final pending = s.publishPost('不应保存', board: '本班级');
      await Future<void>.delayed(Duration.zero);
      s.toggleBookmark(p);
      s.toggleLike(p);
      gate.complete();
      expect(await pending, isFalse);
      expect(await s.lastSave, isTrue);
      final restored = await load();
      expect(restored.posts.any((p) => p.body == '不应保存'), isFalse);
      expect(restored.postById(p.id)!.liked, isTrue);
      expect(restored.postById(p.id)!.bookmarked, isTrue);
      expect(disk.maxPending, 1);
    },
  );
  test('load and confirmed reset wait for pending reaction writes', () async {
    final s = await load();
    final p = s.postById('s1')!;
    final gate = Completer<void>();
    disk.gate = gate;
    s.toggleLike(p);
    s.toggleBookmark(p);
    final pending = s.lastSave;
    final reset = s.resetLocal();
    gate.complete();
    expect(await pending, isTrue);
    expect(await reset, isTrue);
    final restored = await load();
    final q = restored.postById(p.id)!;
    expect(q.liked, isFalse);
    expect(q.bookmarked, isFalse);
  });
  test(
    'cached rows stay detached across revisions, public export and writes',
    () async {
      final s = await load();
      final p = s.addPost('原正文', board: '本班级');
      final r = s.addReply(p, '原评论');
      expect(await s.lastSave, isTrue);
      disk.captureLog = true;
      final publicMap = (s.toJson()['mine'] as List).single as Map;
      publicMap['body'] = '不应影响内部快照';
      (publicMap['publication'] as Map)['hold'] = 'blocked';

      final gate = Completer<void>();
      disk.gate = gate;
      s.toggleLike(p);
      final original = s.lastSave;
      await Future<void>.delayed(Duration.zero);
      expect(s.editMyCampusText(p, '改正文'), isTrue);
      expect(s.editMyClassReply(r, '改评论'), isTrue);
      p.publication.holdReason =
          'human'; // also catches direct state field changes
      s.toggleBookmark(p);
      gate.complete();
      expect(await original, isTrue);
      expect(await s.lastSave, isTrue);
      final first = (disk.written.first['mine'] as List).single as Map;
      final last = (disk.written.last['mine'] as List).single as Map;
      expect(first['body'], '原正文');
      expect(first['publication']['hold'], isNull);
      expect((disk.written.first['replies'] as List).single['body'], '原评论');
      expect(last['body'], '改正文');
      expect(last['publication']['hold'], 'human');
      expect((disk.written.last['replies'] as List).single['body'], '改评论');
      expect(last['publication']['approvedRevision'], isNull);
    },
  );
}

List<bool> postFlags(ForumStore s, Post p) => [
  p.liked,
  p.bookmarked,
  s.isFollowing('focus'),
];

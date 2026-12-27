import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/data/models.dart';

class _Gateway implements CampusReviewGateway {
  final inputs = <CampusReviewInput>[];
  Future<CampusVerdict> Function(CampusReviewInput) answer = (_) async =>
      CampusVerdict.approved;
  @override
  Future<CampusVerdict> review(CampusReviewInput input) {
    inputs.add(input);
    return answer(input);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('campus.test.publication');
  var now = DateTime.utc(2026, 1);
  String data = '{}';
  void advance([int h = 24]) => now = now.add(Duration(hours: h));
  ForumStore store({
    _Gateway? gateway,
    String member = 'rdfzer',
    String clazz = ForumStore.demoClass,
  }) => ForumStore(
    channel: channel,
    campusSession: CampusSession(memberId: member, classId: clazz),
    campusReviewer: gateway,
    clock: () => now,
  );
  setUp(() {
    now = DateTime.utc(2026, 1);
    data = '{}';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'read') return data;
          if (call.method == 'save') data = call.arguments as String;
          return null;
        });
  });
  test(
    'class posts available immediately, never promoted, even after dwell',
    () async {
      final g = _Gateway();
      final s = store(gateway: g);
      await s.load();
      final p = s.addPost('课后读书', board: '本班级');
      expect(s.feedFor('本班级'), contains(p));
      advance(72);
      await s.refreshCampusReviews();
      expect(g.inputs, isEmpty);
      expect(s.feedFor('全校'), isNot(contains(p)));
      expect(s.feedFor('为你推荐'), isNot(contains(p)));
    },
  );
  test('school candidacy stays in class; reviews post AND comments', () async {
    final g = _Gateway();
    final s = store(gateway: g);
    await s.load();
    final p = s.addPost('招募读书伙伴');
    s.addReply(p, '同班讨论');
    advance(23);
    await s.reviewIfDue(p);
    expect(g.inputs, isEmpty);
    expect(s.feedFor('全校'), isNot(contains(p)));
    advance(1);
    await s.reviewIfDue(p);
    expect(g.inputs.single.body, p.body);
    expect(g.inputs.single.classComments, ['同班讨论']);
    expect(s.feedFor('全校'), contains(p));
    final outsider = store(member: 'other', clazz: 'different');
    outsider.posts.add(p);
    outsider.replies.addAll(s.replies);
    expect(outsider.postById(p.id), same(p));
    expect(outsider.repliesTo(p), isEmpty);
    expect(outsider.visibleReplyCount(p), 0);
    expect(() => outsider.addReply(p, '越班回复'), throwsStateError);
    expect(outsider.feedFor('本班级'), isNot(contains(p)));
  });
  test('outage, timeout analogue and unconfigured AI never publish', () async {
    final s = store();
    await s.load();
    final p = s.addPost('候选');
    advance();
    await s.refreshCampusReviews();
    expect(s.phaseOf(p), CampusPhase.queued);
    expect(s.feed, isNot(contains(p)));
    final g = _Gateway()..answer = (_) async => throw StateError('offline');
    final s2 = store(gateway: g);
    await s2.load();
    final p2 = s2.addPost('候选');
    advance();
    await s2.reviewIfDue(p2);
    expect(s2.phaseOf(p2), CampusPhase.queued);
  });
  test(
    'changed discussion invalidates pending AND completed reviews',
    () async {
      final g = _Gateway();
      final s = store(gateway: g);
      await s.load();
      final p = s.addPost('校庆');
      advance();
      final wait = Completer<CampusVerdict>();
      g.answer = (_) => wait.future;
      final first = s.reviewIfDue(p);
      final r = s.addReply(p, '新问题');
      wait.complete(CampusVerdict.approved);
      await first;
      expect(s.phaseOf(p), CampusPhase.queued);
      g.answer = (_) async => CampusVerdict.approved;
      await s.reviewIfDue(p);
      expect(s.inSchool(p), isTrue);
      expect(await s.deleteReply(r), isTrue);
      expect(s.inSchool(p), isFalse);
      await s.reviewIfDue(p);
      expect(s.inSchool(p), isTrue);
      s.flagForReview(p);
      expect(s.inSchool(p), isFalse);
      expect(s.phaseOf(p), CampusPhase.needsHuman);
    },
  );
  test(
    'editing body restarts dwell; editing class comments requires fresh review',
    () async {
      final g = _Gateway();
      final s = store(gateway: g);
      await s.load();
      final p = s.addPost('第一版');
      final r = s.addReply(p, '原评论');
      advance();
      await s.reviewIfDue(p);
      expect(s.inSchool(p), isTrue);
      expect(s.editMyCampusText(p, '第二版'), isTrue);
      expect(s.phaseOf(p), CampusPhase.holding);
      advance();
      await s.reviewIfDue(p);
      expect(g.inputs.last.body, '第二版');
      expect(s.editMyClassReply(r, '改过的评论'), isTrue);
      expect(s.phaseOf(p), CampusPhase.queued);
      await s.reviewIfDue(p);
      expect(g.inputs.last.classComments, ['改过的评论']);
    },
  );
  test(
    'blocked, appealed and image-only reviews cannot auto-promote',
    () async {
      final g = _Gateway()..answer = (_) async => CampusVerdict.blocked;
      final s = store(gateway: g);
      await s.load();
      final p = s.addPost('候选');
      advance();
      await s.reviewIfDue(p);
      expect(s.phaseOf(p), CampusPhase.blocked);
      s.appeal(p);
      await s.reviewIfDue(p);
      expect(s.phaseOf(p), CampusPhase.needsHuman);
      final photo = s.addPost('看这张图', image: 'local.png');
      advance();
      g.answer = (_) async => CampusVerdict.approved;
      await s.reviewIfDue(photo);
      expect(s.phaseOf(photo), CampusPhase.needsHuman);
    },
  );
  test(
    'restoring local cache cannot grant publication, prior holds persist',
    () async {
      final s = store(gateway: _Gateway());
      await s.load();
      final p = s.addPost('草稿');
      advance();
      await s.reviewIfDue(p);
      expect(s.inSchool(p), isTrue);
      await s.save();
      final json = jsonDecode(data) as Map<String, dynamic>;
      (json['mine'] as List).single['approvedRevision'] = 0;
      data = jsonEncode(json);
      final reboot = store();
      await reboot.load();
      final restored = reboot.postById(p.id)!;
      expect(reboot.inSchool(restored), isFalse);
      reboot.flagForReview(restored);
      await reboot.save();
      final next = store();
      await next.load();
      expect(next.phaseOf(next.postById(p.id)!), CampusPhase.needsHuman);
    },
  );
  test(
    'other classes cannot read pending post through lookup/search/repost/profile/bookmarks',
    () {
      final own = store();
      final p = own.addPost('private');
      p.bookmarked = true;
      p.reposted = true;
      final outsider = store(member: 'other', clazz: 'other-class');
      outsider.posts.add(p);
      expect(outsider.postById(p.id), isNull);
      expect(outsider.search('private'), isEmpty);
      expect(outsider.postsBy(p.authorId), isNot(contains(p)));
      expect(outsider.bookmarks, isNot(contains(p)));
      expect(() => outsider.addReply(p, 'test'), throwsStateError);
    },
  );
  test(
    'older clients/unknown board cannot implicitly grant school visibility',
    () {
      final s = store();
      final p = Post.fromJson({'id': 'legacy', 'body': '正文', 'board': '世博会'});
      s.posts.add(p);
      expect(s.inSchool(p), isFalse);
      expect(s.feedFor('本班级'), contains(p));
    },
  );
  test(
    'ranking caps popularity, prioritizes freshness and diversifies classes',
    () {
      final t = now.millisecondsSinceEpoch;
      final rows = [
        CampusRankItem('A1', 'A1', 'A', t, 10, 0, false),
        CampusRankItem('A2', 'A2', 'A', t - 100, 9, 0, false),
        CampusRankItem('A3', 'A3', 'A', t - 200, 8, 0, false),
        CampusRankItem('B1', 'B1', 'B', t - 300, 1, 0, false),
        CampusRankItem(
          'old',
          'old',
          'C',
          t - 10 * 86400000,
          999999999,
          999999999,
          true,
        ),
      ];
      expect(rankCampus(rows, now), ['A1', 'A2', 'B1', 'A3', 'old']);
      expect(rankCampus(rows.reversed, now, chronological: true), [
        'A1',
        'A2',
        'A3',
        'B1',
        'old',
      ]);
    },
  );
}

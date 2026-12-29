import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/backend/campus_feed_repository.dart';
import 'package:tweaxy/backend/campus_online_feed_page.dart';
import 'package:tweaxy/widgets/motion/reaction_motion.dart';
import 'package:tweaxy/widgets/post_tile.dart';

const home = CampusFeedScope(CampusFeedKind.recommended);
const follow = CampusFeedScope(CampusFeedKind.following);
const school = CampusFeedScope(CampusFeedKind.wholeSchool);

class _Call {
  _Call(
    this.op,
    this.id,
    this.body,
    this.query,
    this.token,
    this.mutation,
    this.cancellation,
  );
  final CampusOperation op;
  final String? id, token, mutation;
  final Map<String, Object?> body;
  final Map<String, String> query;
  final CampusCancellation? cancellation;
  final pending = Completer<Map<String, Object?>>();
}

class _Backend extends UnavailableCampusBackend {
  final calls = <_Call>[];
  @override
  bool get configured => true;
  @override
  Future<Map<String, Object?>> request(
    CampusOperation operation, {
    String? resourceId,
    Map<String, Object?> body = const {},
    Map<String, String> query = const {},
    String? accessToken,
    String? mutationId,
    CampusCancellation? cancellation,
  }) {
    if (operation == CampusOperation.verifyOtp)
      return Future.value({
        'accessToken': 'fixture-token',
        'expiresAt': DateTime.now()
            .add(const Duration(hours: 1))
            .toUtc()
            .toIso8601String(),
        'member': {
          'id': 'viewer',
          'classId': 'class-A',
          'name': '测试账户',
          'handle': 'viewer',
          'role': 'student',
        },
        'capabilities': [],
      });
    final call = _Call(
      operation,
      resourceId,
      body,
      query,
      accessToken,
      mutationId,
      cancellation,
    );
    calls.add(call);
    return call.pending.future;
  }

  _Call get last => calls.last;
}

Map<String, Object?> _reaction(bool active, int revision, [int? count]) => {
  'active': active,
  'revision': revision,
  if (count != null) 'count': count,
};
Map<String, Object?> item(
  String id, {
  int revision = 1,
  bool liked = false,
  int count = 9,
  int reactionRevision = 1,
  String person = 'author',
  String audience = 'wholeSchool',
  String? classId,
  bool reply = true,
  bool? readReplies,
  bool following = true,
  String? role,
  String? text,
}) => {
  'id': id,
  'revision': revision,
  'text': text ?? '真实返回 $id',
  'createdAt': '2026-12-26T12:00:00Z',
  'author': {
    'id': person,
    'name': '校园读者',
    'handle': 'student',
    'following': _reaction(following, 1),
    'canFollow': true,
    'canUnfollow': true,
    if (role != null) 'role': role,
  },
  'audience': {'kind': audience, if (classId != null) 'resourceId': classId},
  'access': {
    'read': true,
    'readReplies': readReplies ?? reply,
    'reply': reply,
    'like': true,
    'repost': true,
    'bookmark': true,
    'share': true,
  },
  'like': _reaction(liked, reactionRevision, count),
  'repost': _reaction(false, 1, 3),
  'bookmark': _reaction(false, 1),
  'replyCount': (readReplies ?? reply) ? 4 : null,
  'views': 30,
  'media': [],
};
Map<String, Object?> batch(
  CampusFeedScope scope,
  List<Map<String, Object?>> posts, {
  String mode = 'replace',
  String snapshot = 'set-1',
  String? cursor,
  List<Map<String, Object?>> revoked = const [],
  List<String> removed = const [],
  List<Map<String, Object?>> arrivals = const [],
}) => {
  'scope': {
    'kind': scope.kind.name,
    if (scope.resourceId != null) 'resourceId': scope.resourceId,
  },
  'mode': mode,
  'posts': posts,
  'snapshot': snapshot,
  'nextCursor': cursor,
  'revoked': revoked,
  'removedIds': removed,
  'arrivals': arrivals,
};
Map<String, Object?> ack(
  _Call c, {
  required bool active,
  required int revision,
  int? count,
  bool accepted = true,
  List<Map<String, Object?>> revoked = const [],
}) => {
  'kind': c.body['kind'],
  'resourceId': c.id,
  'mutationId': c.mutation,
  'accepted': accepted,
  'state': _reaction(active, revision, count),
  'revoked': revoked,
};

Future<void> _login(CampusSessionController session) => session
    .verifyOtp(
      name: '测试',
      phone: 'fixture-no-network',
      code: 'fixture',
      challengeId: 'fixture',
    )
    .then((_) {});
Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
}

List<String> ids(CampusFeedSnapshot s) => s.posts.map((p) => p.id).toList();

void main() {
  late _Backend backend;
  late CampusSessionController session;
  late CampusFeedRepository repo;
  var serial = 0;
  setUp(() async {
    backend = _Backend();
    session = CampusSessionController(backend: backend);
    await _login(session);
    repo = CampusFeedRepository(
      session: session,
      codec: const ProposedCampusFeedCodec(),
      mutationIds: () => 'test-intent-${++serial}',
    );
  });
  tearDown(() {
    repo.dispose();
    session.dispose();
  });

  Future<void> load(
    CampusFeedScope scope,
    List<Map<String, Object?>> posts, {
    String? cursor,
  }) async {
    final request = repo.loadFirst(scope);
    backend.last.pending.complete(batch(scope, posts, cursor: cursor));
    await request;
  }

  test(
    'real ordered cursor, single flight, dedup, historical arrival silent',
    () async {
      final a = repo.loadFirst(home), b = repo.loadFirst(home);
      expect(identical(a, b), true);
      expect(backend.calls.length, 1);
      expect(backend.last.token, 'fixture-token');
      backend.last.pending.complete(
        batch(
          home,
          [item('one'), item('two')],
          cursor: 'opaque-1',
          arrivals: [
            {'id': 'one', 'sequence': 10},
          ],
        ),
      );
      await a;
      expect(repo.state(home).arrivals, isEmpty);
      final append = repo.loadMore(home);
      expect(backend.last.query['cursor'], 'opaque-1');
      expect(backend.last.query['snapshot'], 'set-1');
      backend.last.pending.complete(
        batch(
          home,
          [item('two', revision: 2), item('three')],
          mode: 'append',
          cursor: 'opaque-2',
        ),
      );
      await append;
      expect(ids(repo.state(home)), ['one', 'two', 'three']);
      expect(repo.post(home, 'two')!.revision, 2);
      final refresh = repo.refresh(home);
      backend.last.pending.complete(
        batch(
          home,
          [item('new'), item('one', revision: 2)],
          mode: 'prepend',
          cursor: 'opaque-3',
          snapshot: 'set-2',
          arrivals: [
            {'id': 'new', 'sequence': 11},
            {'id': 'one', 'sequence': 12},
          ],
        ),
      );
      await refresh;
      expect(ids(repo.state(home)), ['new', 'one', 'two', 'three']);
      expect(repo.state(home).arrivals.map((a) => a.id), ['new']);
      repo.consumeArrivals(home, [11]);
      expect(repo.state(home).arrivals, isEmpty);
    },
  );

  test(
    'refresh cancels paging and late response cannot restore revoked rows across scopes',
    () async {
      await load(home, [item('one'), item('two')], cursor: 'next');
      await load(follow, [item('one')]);
      final append = repo.loadMore(home), old = backend.last;
      final handled = expectLater(
        append,
        throwsA(
          isA<CampusApiFailure>().having(
            (e) => e.kind,
            'kind',
            CampusFailureKind.cancelled,
          ),
        ),
      );
      final refresh = repo.refresh(home);
      expect(old.cancellation!.isCancelled, true);
      backend.last.pending.complete(
        batch(
          home,
          [item('two')],
          revoked: [
            {'id': 'one', 'revision': 2},
          ],
        ),
      );
      await refresh;
      old.pending.complete(
        batch(home, [item('one'), item('three')], mode: 'append'),
      );
      await handled;
      expect(ids(repo.state(home)), ['two']);
      expect(repo.state(follow).posts, isEmpty);
      final stale = repo.refresh(home);
      backend.last.pending.complete(
        batch(home, [item('one', revision: 1), item('two')]),
      );
      await stale;
      expect(ids(repo.state(home)), ['two']);
      final restored = repo.refresh(home);
      backend.last.pending.complete(
        batch(
          home,
          [item('one', revision: 3), item('two')],
          arrivals: [
            {'id': 'one', 'sequence': 21},
          ],
        ),
      );
      await restored;
      expect(ids(repo.state(home)), ['one', 'two']);
      expect(repo.state(home).arrivals, isEmpty);
    },
  );

  test(
    'class privacy and invalid projection are fail closed, 403 clears detail everywhere',
    () async {
      await load(home, [item('one', reply: false), item('two')]);
      expect(repo.post(home, 'one')!.replyCount, isNull);
      final detail = repo.getPostDetail('one');
      final detailFailure = expectLater(
        detail,
        throwsA(isA<CampusApiFailure>()),
      );
      expect(backend.last.op, CampusOperation.postDetail);
      backend.last.pending.completeError(
        const CampusApiFailure(CampusFailureKind.forbidden),
      );
      await detailFailure;
      expect(repo.post(home, 'one'), isNull);
      final refresh = repo.refresh(home);
      final invalid = expectLater(refresh, throwsA(isA<CampusApiFailure>()));
      backend.last.pending.complete(
        batch(home, [
          item('other-class', audience: 'classRoom', classId: 'class-B'),
        ]),
      );
      await invalid;
      expect(repo.state(home).posts, isEmpty);
      final malformed = item('school', reply: false)..['replyCount'] = 42;
      final failed = repo.loadFirst(school);
      final denied = expectLater(failed, throwsA(isA<CampusApiFailure>()));
      backend.last.pending.complete(batch(school, [malformed]));
      await denied;
      expect(repo.state(school).posts, isEmpty);
    },
  );

  test(
    'only real server ACK updates count and one local like cue; remote syncing stays quiet',
    () async {
      await load(home, [item('one')]);
      final operation = repo.mutate(
        home,
        CampusFeedMutationKind.like,
        'one',
        true,
      );
      expect(repo.post(home, 'one')!.liked, false);
      expect(repo.post(home, 'one')!.likes, 9);
      expect(repo.likeReceipt('one'), 0);
      expect(repo.pendingDesired(CampusFeedMutationKind.like, 'one'), true);
      final c = backend.last;
      expect(c.op, CampusOperation.setReaction);
      expect(c.body, {'kind': 'like', 'desired': true});
      c.pending.complete(ack(c, active: true, revision: 2, count: 17));
      expect((await operation).status, CampusMutationStatus.confirmed);
      expect(repo.post(home, 'one')!.likes, 17);
      final receipt = repo.likeReceipt('one');
      expect(receipt, greaterThan(0));
      final refresh = repo.refresh(home);
      backend.last.pending.complete(
        batch(home, [
          item('one', liked: false, count: 16, reactionRevision: 3),
        ]),
      );
      await refresh;
      expect(repo.post(home, 'one')!.liked, false);
      final sync = repo.refresh(home);
      backend.last.pending.complete(
        batch(home, [item('one', liked: true, count: 19, reactionRevision: 4)]),
      );
      await sync;
      expect(repo.likeReceipt('one'), receipt);
      expect(repo.post(home, 'one')!.likes, 19);
    },
  );

  test(
    'rapid opposite intent stays one-flight, no intermediate false success',
    () async {
      await load(home, [item('one')]);
      final like = repo.mutate(home, CampusFeedMutationKind.like, 'one', true);
      final first = backend.last;
      final unlike = repo.mutate(
        home,
        CampusFeedMutationKind.like,
        'one',
        false,
      );
      expect((await like).status, CampusMutationStatus.superseded);
      expect(identical(first, backend.last), true);
      first.pending.complete(ack(first, active: true, revision: 2, count: 10));
      await _flush();
      final second = backend.last;
      expect(second.mutation, isNot(first.mutation));
      expect(second.body['desired'], false);
      expect(repo.post(home, 'one')!.liked, false);
      expect(repo.likeReceipt('one'), 0);
      second.pending.complete(
        ack(second, active: false, revision: 3, count: 12),
      );
      expect((await unlike).status, CampusMutationStatus.confirmed);
      expect(repo.post(home, 'one')!.likes, 12);
      expect(repo.likeReceipt('one'), 0);
    },
  );

  test(
    'ambiguous network retry reuses idempotency key; rejection never paints a cue',
    () async {
      await load(home, [item('one')]);
      final attempt = repo.mutate(
        home,
        CampusFeedMutationKind.like,
        'one',
        true,
      );
      final initial = backend.last;
      initial.pending.completeError(
        const CampusApiFailure(CampusFailureKind.timeout),
      );
      expect((await attempt).status, CampusMutationStatus.uncertain);
      expect(repo.isUncertain(CampusFeedMutationKind.like, 'one'), true);
      expect(repo.post(home, 'one')!.liked, false);
      final retry = repo.retryMutation(CampusFeedMutationKind.like, 'one');
      final next = backend.last;
      expect(next.mutation, initial.mutation);
      next.pending.complete(
        ack(next, accepted: false, active: false, revision: 1, count: 9),
      );
      expect((await retry).status, CampusMutationStatus.rejected);
      expect(repo.likeReceipt('one'), 0);
      expect(repo.pendingDesired(CampusFeedMutationKind.like, 'one'), isNull);
    },
  );

  test(
    'unfollow real ACK changes relationship list without granting or removing other read access',
    () async {
      await load(home, [item('one'), item('two', person: 'other')]);
      await load(follow, [item('one'), item('two', person: 'other')]);
      final operation = repo.mutate(
        home,
        CampusFeedMutationKind.following,
        'author',
        false,
      );
      final c = backend.last;
      expect(c.op, CampusOperation.setFollowing);
      c.pending.complete(ack(c, active: false, revision: 2));
      expect((await operation).status, CampusMutationStatus.confirmed);
      expect(ids(repo.state(follow)), ['two']);
      expect(ids(repo.state(home)), ['one', 'two']);
      expect(repo.post(home, 'one')!.author.following.active, false);
      final add = repo.mutate(
        home,
        CampusFeedMutationKind.following,
        'author',
        true,
      );
      final next = backend.last;
      next.pending.complete(ack(next, active: true, revision: 3));
      await add;
      expect(ids(repo.state(follow)), ['two']);
      expect(repo.post(home, 'one')!.author.following.active, true);
    },
  );

  test(
    'logout invalidates all private states, late mutation response cancelled',
    () async {
      await load(home, [item('one')]);
      final pending = repo.mutate(
        home,
        CampusFeedMutationKind.like,
        'one',
        true,
      );
      final c = backend.last;
      session.clear();
      expect(repo.state(home).posts, isEmpty);
      expect(repo.likeReceipt('one'), 0);
      expect(c.cancellation!.isCancelled, true);
      expect((await pending).status, CampusMutationStatus.cancelled);
      c.pending.complete(ack(c, active: true, revision: 2, count: 10));
      await _flush();
      expect(repo.state(home).posts, isEmpty);
    },
  );

  testWidgets(
    'actual PostTile controlled response: touch does not fake count; ACK cues, refresh does not',
    (t) async {
      await load(home, [item('one')]);
      var opened = '';
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CampusOnlineFeedPage(
              repository: repo,
              scope: home,
              onOpenPost: (p) => opened = p.id,
              onOpenProfile: (_) {},
            ),
          ),
        ),
      );
      await t.pump();
      ReactionGlyph glyph() => t.widget<ReactionGlyph>(
        find.descendant(
          of: find.byType(PostTile),
          matching: find.byWidgetPredicate(
            (w) => w is ReactionGlyph && !w.bookmark,
          ),
        ),
      );
      final heart = find.byKey(const ValueKey('heart-reaction'));
      expect(glyph().active, false);
      await t.tap(heart);
      await t.pump();
      expect(glyph().active, false);
      expect(t.widget<PostTile>(find.byType(PostTile)).data.likes, 9);
      expect(find.byType(ReactionGlyph), findsNWidgets(2));
      final c = backend.last;
      c.pending.complete(ack(c, active: true, revision: 2, count: 20));
      await t.pump();
      await t.pump(const Duration(milliseconds: 40));
      expect(glyph().active, true);
      expect(t.widget<PostTile>(find.byType(PostTile)).data.likes, 20);
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is LikeBurstPainter,
        ),
        findsOneWidget,
      );
      await t.pumpAndSettle();
      final cue = glyph().confirmedReceipt;
      final refresh = repo.refresh(home);
      backend.last.pending.complete(
        batch(home, [
          item('one', liked: false, reactionRevision: 3, count: 19),
        ]),
      );
      await refresh;
      await t.pumpAndSettle();
      final remote = repo.refresh(home);
      backend.last.pending.complete(
        batch(home, [item('one', liked: true, reactionRevision: 4, count: 25)]),
      );
      await remote;
      await t.pump();
      await t.pump(const Duration(milliseconds: 40));
      expect(glyph().confirmedReceipt, cue);
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is LikeBurstPainter,
        ),
        findsNothing,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('真实返回 one'));
      await t.pump();
      expect(opened, 'one');
      session.clear();
      await t.pump();
      expect(find.byType(PostTile), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'read-only discussion remains visible, shared detail card purges on revocation',
    (t) async {
      final detail = repo.getPostDetail('target');
      final c = backend.last;
      c.pending.complete({
        'post': item('target', reply: false, readReplies: true),
        'revoked': [],
      });
      final p = await detail;
      expect(p.access.reply, false);
      expect(p.access.readReplies, true);
      expect(p.replyCount, 4);
      final scope = CampusFeedRepository.detailScope('target');
      var open = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CampusOnlinePostCard(
              repository: repo,
              scope: scope,
              postId: 'target',
              onOpenProfile: (_) {},
              onOpenReplies: () => open++,
            ),
          ),
        ),
      );
      await t.pump();
      final semantics = t.ensureSemantics();
      try {
        final replySemantics = find.bySemanticsLabel('回复，4');
        expect(replySemantics, findsOneWidget);
        await t.tap(replySemantics);
        await t.pump();
        expect(open, 1);
        final revoke = repo.refresh(scope);
        final error = expectLater(revoke, throwsA(isA<CampusApiFailure>()));
        backend.last.pending.completeError(
          const CampusApiFailure(CampusFailureKind.forbidden),
        );
        await error;
        await t.pump();
        expect(find.byType(PostTile), findsNothing);
        await t.pumpWidget(const SizedBox.shrink());
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'authorized leading plus tail replacement preserves real reading coordinate',
    (t) async {
      final original = List.generate(18, (i) => item('p$i', text: '校园真实投影 $i'));
      await load(home, original);
      final scroll = ScrollController();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CampusOnlineFeedPage(
              repository: repo,
              scope: home,
              controller: scroll,
              onOpenProfile: (_) {},
              onOpenPost: (_) {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.drag(find.byType(ListView), const Offset(0, -520));
      await t.pumpAndSettle();
      expect(scroll.offset, greaterThan(100));
      final offset = scroll.offset;
      final before = find
          .byType(PostTile)
          .evaluate()
          .map((e) => e.widget as PostTile)
          .where((w) {
            final f = find.byWidget(w);
            return f.evaluate().isNotEmpty &&
                t.getRect(f).top >= 0 &&
                t.getRect(f).bottom <= 600;
          })
          .first;
      final tile = find.byWidgetPredicate(
        (w) => w is PostTile && w.data.id == before.data.id,
      );
      final top = t.getTopLeft(tile).dy;
      final refresh = repo.refresh(home);
      backend.last.pending.complete(
        batch(
          home,
          [item('new'), ...original, item('tail')],
          arrivals: [
            {'id': 'new', 'sequence': 91},
          ],
          snapshot: 'new-snapshot',
        ),
      );
      await refresh;
      await t.pumpAndSettle();
      expect(scroll.offset, closeTo(offset, 1e-6));
      expect(t.getTopLeft(tile).dy, closeTo(top, 1e-6));
      expect(find.text('查看更新'), findsOneWidget);
      await t.tap(find.text('查看更新'));
      await t.pumpAndSettle();
      expect(scroll.offset, closeTo(0, 1e-6));
      expect(
        find.byWidgetPredicate((w) => w is PostTile && w.data.id == 'new'),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox.shrink());
      scroll.dispose();
    },
  );
  test(
    'a stale relationship page cannot re-add removed follow, even with no other row cached',
    () async {
      await load(follow, [item('one')]);
      final un = repo.mutate(
        follow,
        CampusFeedMutationKind.following,
        'author',
        false,
      );
      final c = backend.last;
      c.pending.complete(ack(c, active: false, revision: 2));
      await un;
      expect(repo.state(follow).posts, isEmpty);
      final stale = repo.refresh(follow);
      backend.last.pending.complete(batch(follow, [item('one')]));
      await stale;
      expect(repo.state(follow).posts, isEmpty);
      expect(repo.containsAuthorized('one'), false);
      expect(repo.state(home).posts, isEmpty);
    },
  );
}

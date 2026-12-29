// Explicit proposed-v1 contract fixture. No deployed server, phone, local
// ForumStore or fabricated server-backed product data is used.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/backend/campus_feed_projection.dart';
import 'package:tweaxy/backend/campus_publication_page.dart';
import 'package:tweaxy/backend/campus_publication_repository.dart';
import 'package:tweaxy/backend/campus_server_replies.dart';
import 'package:tweaxy/compose_detail/cd_common.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';

typedef Response =
    Future<Map<String, Object?>> Function(
      CampusOperation operation,
      String? id,
      Map<String, Object?> body,
      String? mutation,
    );

class FixtureBackend implements CampusBackend {
  @override
  bool get configured => true;
  @override
  Uri get origin => Uri.parse('https://contract-fixture.invalid');
  Response? mutate;
  Map<String, Object?> permissions = {
    'publishPost': true,
    'publishReply': true,
  };
  String restrictionOwner = 'student-1';
  final calls = <(CampusOperation, String?, Map<String, Object?>, String?)>[];
  final queries = <Map<String, String>>[];

  @override
  Future<Map<String, Object?>> request(
    CampusOperation operation, {
    String? resourceId,
    Map<String, Object?> body = const {},
    Map<String, String> query = const {},
    String? accessToken,
    String? mutationId,
    CampusCancellation? cancellation,
  }) async {
    if (operation == CampusOperation.verifyOtp) {
      return {
        'accessToken': 'explicit-contract-fixture',
        'expiresAt': DateTime.now()
            .toUtc()
            .add(const Duration(hours: 1))
            .toIso8601String(),
        'member': {
          'id': 'student-1',
          'classId': 'class-1',
          'name': '示例',
          'handle': 'fixture',
          'role': 'student',
        },
        'capabilities': <String>[],
      };
    }
    expect(accessToken, 'explicit-contract-fixture');
    if (operation == CampusOperation.restrictions)
      return {
        'memberId': restrictionOwner,
        'revision': 8,
        'permissions': permissions,
        'reason': null,
        'endsAt': null,
      };
    calls.add((operation, resourceId, Map.of(body), mutationId));
    queries.add(Map.of(query));
    return await mutate!(operation, resourceId, body, mutationId);
  }

  @override
  Future<Map<String, Object?>> upload(
    String resourceId,
    Stream<List<int>> bytes,
    int length, {
    String? accessToken,
    String? mutationId,
    CampusCancellation? cancellation,
    CampusUploadProgress? onProgress,
  }) async => throw const CampusApiFailure(CampusFailureKind.unsupported);
  @override
  Future<CampusMediaStream> readMedia(
    String resourceId, {
    String? accessToken,
    CampusCancellation? cancellation,
  }) async => throw const CampusApiFailure(CampusFailureKind.unsupported);
  @override
  void close() {}
}

Future<CampusSessionController> signIn(FixtureBackend backend) async {
  final controller = CampusSessionController(backend: backend);
  await controller.verifyOtp(
    name: '示例',
    phone: 'fixture',
    code: 'fixture',
    challengeId: 'fixture',
  );
  return controller;
}

Map<String, Object?> reaction({bool counted = false}) => {
  'revision': 0,
  'active': false,
  if (counted) 'count': 0,
};
Map<String, Object?> post({
  required String text,
  String id = 'post-1',
  int revision = 1,
  String audience = 'classRoom',
  String? resourceId = 'class-1',
  String author = 'student-1',
  List<String> mediaIds = const [],
}) => {
  'id': id,
  'revision': revision,
  'text': text,
  'createdAt': '2026-12-26T00:00:00Z',
  'author': {
    'id': author,
    'name': '示例',
    'handle': 'fixture',
    'avatarMediaId': null,
    'role': 'student',
    'following': reaction(),
    'canFollow': false,
    'canUnfollow': false,
  },
  'audience': {'kind': audience, 'resourceId': resourceId},
  'access': {
    'read': true,
    'reply': true,
    'readReplies': true,
    'like': true,
    'repost': true,
    'bookmark': true,
    'share': true,
  },
  'like': reaction(counted: true),
  'repost': reaction(counted: true),
  'bookmark': reaction(),
  'replyCount': 0,
  'views': 0,
  'media': [
    for (final id in mediaIds) {'id': id, 'kind': 'image'},
  ],
};
Map<String, Object?> ack(
  String mutation,
  Map<String, Object?> post, {
  String phase = 'classOnly',
  String kind = 'publishPost',
  Map<String, Object?>? reply,
}) => {
  'accepted': true,
  'mutationId': mutation,
  'kind': kind,
  'post': post,
  'reviewPhase': phase,
  'permissions': {'edit': true, 'delete': true},
  if (reply != null) 'reply': reply,
};

void main() {
  test(
    'authoritative ACK, timeout replay same immutable mutation, no local media paths',
    () async {
      final b = FixtureBackend(), c = await signIn(b);
      addTearDown(c.dispose);
      final repo = CampusPublicationRepository(c);
      expect(
        () => repo.preparePost(
          target: const CampusPublishTarget.classRoom(),
          text: 'x',
          mediaIds: ['/local/picture.png'],
        ),
        throwsA(isA<CampusApiFailure>()),
      );
      final intent = repo.preparePost(
        target: const CampusPublishTarget.classRoom(),
        text: '内容',
        mediaIds: ['media-2', 'media-1'],
      );
      b.mutate = (op, id, body, m) async =>
          throw const CampusApiFailure(CampusFailureKind.timeout);
      final unknown = await repo.execute(intent);
      expect(unknown.accepted, isFalse);
      expect(unknown.issue!.ambiguous, isTrue);
      expect(b.calls.single.$3.containsKey('authorId'), isFalse);
      expect(b.calls.single.$3.containsKey('classId'), isFalse);
      b.mutate = (op, id, body, m) async =>
          ack(m!, post(text: '内容', mediaIds: ['media-2', 'media-1']));
      final result = await repo.execute(intent);
      expect(result.ack!.post.id, 'post-1');
      expect(b.calls.map((x) => x.$4).toSet(), {intent.mutationId});
      expect(b.calls.first.$3, b.calls.last.$3);
      // A forged/mismatched 2xx cannot show success.
      b.mutate = (op, id, body, m) async =>
          ack('different', post(text: '内容', mediaIds: ['media-2', 'media-1']));
      expect((await repo.execute(intent)).issue!.ambiguous, isTrue);
    },
  );

  test(
    'school application stays actual class-only until authoritative approval; foreign scope rejected',
    () async {
      final b = FixtureBackend(), c = await signIn(b);
      addTearDown(c.dispose);
      final repo = CampusPublicationRepository(c);
      final intent = repo.preparePost(
        target: const CampusPublishTarget.wholeSchool(),
        text: '申请',
      );
      b.mutate = (op, id, body, m) async =>
          ack(m!, post(text: '申请'), phase: 'holding');
      final first = await repo.execute(intent);
      expect(first.ack!.post.audience.kind, CampusAudienceKind.classRoom);
      expect(first.ack!.workflowLabel, '班内留存中');
      b.mutate = (op, id, body, m) async => ack(
        m!,
        post(text: '申请', audience: 'wholeSchool', resourceId: null),
        phase: 'holding',
      );
      expect((await repo.execute(intent)).issue!.ambiguous, isTrue);
      b.mutate = (op, id, body, m) async => ack(
        m!,
        post(text: '申请', resourceId: 'foreign-class'),
        phase: 'holding',
      );
      expect((await repo.execute(intent)).accepted, isFalse);
      b.mutate = (op, id, body, m) async => ack(
        m!,
        post(text: '申请', audience: 'wholeSchool', resourceId: null),
        phase: 'approved',
      );
      expect(
        (await repo.execute(intent)).ack!.reviewPhase,
        CampusReviewPhase.approved,
      );
    },
  );

  test(
    'reply revision and server-readable class scope required; absent restrictions deny',
    () async {
      final b = FixtureBackend(), c = await signIn(b);
      addTearDown(c.dispose);
      final repo = CampusPublicationRepository(c);
      final original = const ProposedCampusFeedCodec().decodePost(
        post(text: '旧帖'),
      );
      final intent = repo.prepareReply(
        target: CampusReplyTarget(original),
        text: '评论',
      );
      Map<String, Object?> reply(String scope, String? resource) => {
        'id': 'reply-1',
        'postId': 'post-1',
        'authorId': 'student-1',
        'revision': 1,
        'text': '评论',
        'createdAt': '2026-12-26T00:01:00Z',
        'audience': {'kind': scope, 'resourceId': resource},
        'access': {'read': true, 'edit': true, 'delete': true},
      };
      b.mutate = (op, id, body, m) async => ack(
        m!,
        post(text: '旧帖', revision: 2),
        kind: 'publishReply',
        reply: reply('wholeSchool', null),
      );
      expect((await repo.execute(intent)).accepted, isFalse);
      b.mutate = (op, id, body, m) async => ack(
        m!,
        post(text: '旧帖', revision: 2),
        kind: 'publishReply',
        reply: reply('classRoom', 'class-1'),
      );
      final a = await repo.execute(intent);
      expect(a.ack!.reply!.id, 'reply-1');
      expect(a.ack!.post.revision, 2);
      b.permissions = {'publishPost': true};
      expect(
        (await repo.restrictions()).allows(CampusServerAction.publishReply),
        isFalse,
      );
      expect(
        (await repo.restrictions()).allows(CampusServerAction.moderate),
        isFalse,
      );
      b.restrictionOwner = 'other';
      await expectLater(repo.restrictions(), throwsA(isA<CampusApiFailure>()));
    },
  );

  testWidgets(
    'real server composer route: unknown keeps exact intent across back and retry; typed ACK only then success',
    (t) async {
      final b = FixtureBackend(), c = await signIn(b);
      final repo = CampusPublicationRepository(c);
      final draft = CampusServerPublicationDraft.post()
        ..attachmentsPending = true;
      CampusPublicationAck? result;
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(brightness: Brightness.light),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: TextButton(
                  child: const Text('open-server-compose'),
                  onPressed: () async {
                    result = await CampusServerComposePage.open(
                      ctx,
                      repository: repo,
                      draft: draft,
                      // Contract-only tray fixture: an unresolved candidate
                      // blocks publication until explicitly removed.
                      attachmentBuilder:
                          (context, ids, editable, onIds, blocking) =>
                              TextButton(
                                onPressed: editable
                                    ? () {
                                        onIds(const []);
                                        blocking(false);
                                      }
                                    : null,
                                child: const Text('fixture-remove-unfinished'),
                              ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> open() async {
        await t.tap(find.text('open-server-compose'));
        await t.pumpAndSettle();
      }

      Finder action(String label) =>
          find.descendant(of: find.byType(CdPill), matching: find.text(label));
      await open();
      await t.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('server-publication-text')),
          matching: find.byType(TextField),
        ),
        '服务端草稿',
      );
      await t.pump();
      final disabled = find.descendant(
        of: find.byType(CdPill),
        matching: find.byType(TextButton),
      );
      expect(t.widget<TextButton>(disabled).onPressed, isNull);
      expect(b.calls, isEmpty);
      await t.tap(find.text('fixture-remove-unfinished'));
      await t.pump();
      expect(draft.attachmentsPending, isFalse);
      final gate = Completer<Map<String, Object?>>();
      b.mutate = (op, id, body, m) => gate.future;
      await t.tap(action('发布'));
      await t.pump(const Duration(milliseconds: 80));
      expect(find.text('正在加载'), findsOneWidget);
      expect(
        t.widget<SendOutcomeFeedback>(find.byType(SendOutcomeFeedback)).phase,
        SendOutcomePhase.loading,
      );
      expect(draft.text, '服务端草稿');
      gate.completeError(const CampusApiFailure(CampusFailureKind.network));
      await t.pump();
      await t.pump(const Duration(milliseconds: 120));
      expect(find.text('结果待确认'), findsOneWidget);
      expect(draft.unresolved, isTrue);
      expect(find.text('发布失败'), findsNothing);
      expect(result, isNull);
      // Real back/return retains original draft and exact request ID.
      await t.tap(find.byTooltip('关闭'));
      await t.pumpAndSettle();
      expect(draft.unresolved, isTrue);
      await open();
      expect(find.text('服务端草稿'), findsOneWidget);
      final retry = Completer<Map<String, Object?>>();
      b.mutate = (op, id, body, m) => retry.future;
      await t.tap(action('重试'));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('正在加载'), findsOneWidget);
      expect(b.calls[0].$4, b.calls[1].$4);
      expect(b.calls[0].$3, b.calls[1].$3);
      retry.complete(ack(b.calls.last.$4!, post(text: '服务端草稿')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 360));
      expect(result?.post.id, 'post-1');
      expect(find.text('发布成功'), findsOneWidget);
      expect(draft.text, isEmpty);
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox.shrink());
      c.dispose();
    },
  );
  test(
    'authoritative read ACL independent from write; pagination cursor and foreign class rejection',
    () async {
      final b = FixtureBackend(), c = await signIn(b);
      addTearDown(c.dispose);
      final repo = CampusPublicationRepository(c);
      final raw = post(text: '父帖');
      (raw['access'] as Map)['reply'] = false;
      final muted = const ProposedCampusFeedCodec().decodePost(raw);
      expect(muted.access.readReplies, isTrue);
      expect(muted.access.reply, isFalse);
      Map<String, Object?> row(String id, String classId) => {
        'id': id,
        'postId': 'post-1',
        'authorId': 'mate',
        'revision': 1,
        'author': {'id': 'mate', 'name': '同学', 'handle': 'mate'},
        'text': '评论',
        'createdAt': '2026-12-26T00:01:00Z',
        'audience': {'kind': 'classRoom', 'resourceId': classId},
        'access': {'read': true, 'edit': false, 'delete': false},
      };
      Map<String, Object?> batch(String classId, {String? cursor}) => {
        'postId': 'post-1',
        'postRevision': 1,
        'access': {'read': true, 'reply': false},
        'items': [row('r1', classId)],
        'nextCursor': cursor,
      };
      b.mutate = (op, id, body, m) async => batch('class-1', cursor: 'next-1');
      final one = await repo.replies(muted);
      expect(one.canReply, isFalse);
      expect(one.items.single.reply.text, '评论');
      expect(one.nextCursor, 'next-1');
      b.mutate = (op, id, body, m) async => batch('foreign-class');
      await expectLater(
        repo.replies(muted, cursor: 'next-1'),
        throwsA(isA<CampusApiFailure>()),
      );
      (raw['access'] as Map)['readReplies'] = false;
      raw['replyCount'] = null;
      final hidden = const ProposedCampusFeedCodec().decodePost(raw);
      final n = b.calls.length;
      await expectLater(repo.replies(hidden), throwsA(isA<CampusApiFailure>()));
      expect(b.calls.length, n);
    },
  );

  testWidgets(
    'real server replies component: error is not empty, muted visitor reads, paging then revoked clears',
    (t) async {
      final b = FixtureBackend(), c = await signIn(b);
      final repo = CampusPublicationRepository(c);
      final raw = post(text: '父帖');
      (raw['access'] as Map)['reply'] = false;
      final muted = const ProposedCampusFeedCodec().decodePost(raw);
      Map<String, Object?> row(String id, String text) => {
        'id': id,
        'postId': 'post-1',
        'authorId': 'mate',
        'revision': 1,
        'author': {'id': 'mate', 'name': '同学', 'handle': 'mate'},
        'text': text,
        'createdAt': '2026-12-26T00:01:00Z',
        'audience': {'kind': 'classRoom', 'resourceId': 'class-1'},
        'access': {'read': true, 'edit': false, 'delete': false},
      };
      Map<String, Object?> batch(
        List<Map<String, Object?>> items, {
        bool read = true,
        String? cursor,
      }) => {
        'postId': 'post-1',
        'postRevision': 1,
        'access': {'read': read, 'reply': false},
        'items': items,
        'nextCursor': cursor,
      };
      b.mutate = (op, id, body, m) async =>
          throw const CampusApiFailure(CampusFailureKind.network);
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(brightness: Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: CampusServerReplies(repository: repo, post: muted),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('加载失败'), findsOneWidget);
      expect(find.text('还没有回复'), findsNothing);
      b.mutate = (op, id, body, m) async =>
          batch([row('r1', '第一条授权讨论')], cursor: 'next-page');
      await t.tap(find.text('重试'));
      await t.pumpAndSettle();
      expect(find.text('第一条授权讨论'), findsOneWidget);
      expect(find.text('回复'), findsNothing);
      b.mutate = (op, id, body, m) async => batch([row('r2', '第二条授权讨论')]);
      await t.tap(find.text('加载更多'));
      await t.pumpAndSettle();
      expect(b.queries.last['cursor'], 'next-page');
      expect(find.text('第一条授权讨论'), findsOneWidget);
      expect(find.text('第二条授权讨论'), findsOneWidget);
      b.mutate = (op, id, body, m) async => batch([], read: false);
      await t.tap(find.byTooltip('刷新回复'));
      await t.pumpAndSettle();
      expect(find.text('讨论不可见'), findsOneWidget);
      expect(find.text('第一条授权讨论'), findsNothing);
      expect(find.text('第二条授权讨论'), findsNothing);
      expect(find.text('还没有回复'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      c.dispose();
    },
  );
}

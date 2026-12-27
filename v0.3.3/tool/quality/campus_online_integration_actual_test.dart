// Synthetic contract fixture. This runs the actual production shell and
// repositories, not a deployed backend or a legacy ForumStore.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/backend/campus_online_app.dart';
import 'package:tweaxy/backend/campus_online_coordinator.dart';
import 'package:tweaxy/backend/campus_online_profile.dart';
import 'package:tweaxy/backend/campus_publication_page.dart';
import 'package:tweaxy/direct_messages/server_direct_pages.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';

Map<String, Object?> _reaction(bool value, [int? count, int revision = 1]) => {
  'active': value,
  'revision': revision,
  if (count != null) 'count': count,
};
Map<String, Object?> _author(String id) => {
  'id': id,
  'name': id == 'account' ? '合成测试账号' : '校园读者',
  'handle': id,
  'role': id == 'account' ? 'student' : 'teacher',
  'following': _reaction(false),
  'canFollow': id != 'account',
  'canUnfollow': id != 'account',
};
Map<String, Object?> _post(
  String id,
  String body, {
  int revision = 1,
  String author = 'reader',
  int replies = 0,
}) => {
  'id': id,
  'revision': revision,
  'text': body,
  'createdAt': '2026-12-26T09:00:00Z',
  'author': _author(author),
  'audience': {'kind': 'classRoom', 'resourceId': 'class-1'},
  'access': {
    'read': true,
    'readReplies': true,
    'reply': true,
    'like': true,
    'repost': true,
    'bookmark': true,
    'share': true,
  },
  'like': _reaction(false, 0),
  'repost': _reaction(false, 0),
  'bookmark': _reaction(false),
  'replyCount': replies,
  'views': 3,
  'media': [],
};

class _Contract extends UnavailableCampusBackend {
  @override
  bool get configured => true;
  @override
  Uri get origin => Uri.parse('https://contract-fixture.invalid');
  final calls = <CampusOperation>[];
  final posts = <Map<String, Object?>>[_post('first', '校园测试动态')];
  final mutations = <String, Map<String, Object?>>{};
  Completer<Map<String, Object?>>? pending;
  bool blocked = false;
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
    calls.add(operation);
    cancellation?.check();
    if (operation == CampusOperation.verifyOtp)
      return {
        'accessToken': 'synthetic-integration-token',
        'expiresAt': DateTime.now()
            .toUtc()
            .add(const Duration(hours: 2))
            .toIso8601String(),
        'member': {
          'id': 'account',
          'classId': 'class-1',
          'name': '合成测试账号',
          'handle': 'account',
          'role': 'student',
        },
        'capabilities': [],
      };
    expect(accessToken, 'synthetic-integration-token');
    if (blocked && operation != CampusOperation.logout)
      throw const CampusApiFailure(
        CampusFailureKind.unauthenticated,
        status: 401,
      );
    switch (operation) {
      case CampusOperation.feed:
        final scope = query['scope']!;
        return {
          'scope': {
            'kind': scope,
            if (query['userId'] != null) 'resourceId': query['userId'],
          },
          'mode': 'replace',
          'posts': scope == 'bookmarks' ? [] : posts,
          'snapshot': 'page-1',
          'nextCursor': null,
          'revoked': [],
          'removedIds': [],
          'arrivals': [],
        };
      case CampusOperation.myCommunities:
      case CampusOperation.discoverCommunities:
      case CampusOperation.conversations:
        return {'items': [], 'nextCursor': null};
      case CampusOperation.postDetail:
        return {
          'post': posts.firstWhere((post) => post['id'] == resourceId),
          'revoked': [],
        };
      case CampusOperation.postReplies:
        return {
          'postId': resourceId,
          'postRevision': posts.firstWhere(
            (post) => post['id'] == resourceId,
          )['revision'],
          'access': {'read': true, 'reply': true},
          'items': [],
          'nextCursor': null,
        };
      case CampusOperation.restrictions:
        return {
          'memberId': 'account',
          'revision': 1,
          'permissions': {'publishPost': true, 'publishReply': true},
        };
      case CampusOperation.publishPost:
        expect(mutationId, isNotNull);
        expect(body.containsKey('classId'), false);
        expect(body.containsKey('authorId'), false);
        final old = mutations[mutationId];
        if (old != null) return old;
        final draft = body['text'] as String;
        final gate = pending = Completer<Map<String, Object?>>();
        final accepted = await gate.future;
        cancellation?.check();
        if (accepted['accepted'] == true) {
          final post = _post('published', draft, author: 'account');
          posts.insert(0, post);
          final ack = {
            'accepted': true,
            'mutationId': mutationId,
            'kind': 'publishPost',
            'post': post,
            'reviewPhase': 'classOnly',
            'permissions': {'edit': true, 'delete': true},
          };
          mutations[mutationId!] = ack;
          return ack;
        }
        throw const CampusApiFailure(CampusFailureKind.rejected, status: 422);
      case CampusOperation.search:
        expect(query['q'], '校园');
        return {
          'items': [
            {
              'kind': 'post',
              'id': 'first',
              'title': '校园测试动态',
              'subtitle': '服务返回的测试结果',
            },
          ],
          'nextCursor': null,
        };
      case CampusOperation.profile:
        return {
          'profile': {
            ..._author(resourceId!),
            'bio': '服务确认的简介',
            'revision': 1,
            'permissions': {'edit': resourceId == 'account'},
            'counts': {'followers': 2, 'following': 1},
          },
        };
      case CampusOperation.logout:
        return {'accepted': true};
      default:
        throw const CampusApiFailure(CampusFailureKind.unsupported);
    }
  }
}

Future<void> _frames(WidgetTester t, [int count = 28]) async {
  for (var i = 0; i < count; i++)
    await t.pump(const Duration(milliseconds: 16));
}

void main() {
  testWidgets(
    'actual server-only shell moves between real repositories and never publishes before ACK',
    (t) async {
      final semantics = t.ensureSemantics();
      final originalError = FlutterError.onError;
      FlutterError.onError = (details) {
        debugPrint(details.exceptionAsString());
        debugPrint(details.stack?.toString());
        originalError?.call(details);
      };
      final backend = _Contract();
      final session = CampusSessionController(backend: backend);
      final appearance = AppearanceController.memory(initialDark: false);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(396, 880);
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });
      await session.verifyOtp(
        name: '合成测试',
        phone: '000000',
        code: '000000',
        challengeId: 'synthetic-only',
      );
      await t.pumpWidget(
        CampusOnlineApp(
          appearance: appearance,
          session: session,
          authenticatedBuilder: (_, controller) =>
              CampusOnlineCoordinator(session: controller),
        ),
      );
      try {
        await _frames(t);
        expect(find.byType(ForumScope), findsNothing);
        expect(find.text('校园测试动态'), findsOneWidget);
        expect(backend.calls, contains(CampusOperation.feed));
        // Real route: feed card -> detail -> authoritative comments.
        await t.tap(find.text('校园测试动态').hitTestable());
        await _frames(t);
        expect(find.text('帖子').hitTestable(), findsOneWidget);
        expect(backend.calls, contains(CampusOperation.postDetail));
        expect(backend.calls, contains(CampusOperation.postReplies));
        expect(find.text('校园测试动态').hitTestable(), findsOneWidget);
        await t.pageBack();
        await _frames(t);
        // Send through the actual composer, with a controlled real future.
        await t.tap(find.byKey(const Key('nav-compose')));
        await _frames(t);
        expect(find.byType(CampusServerComposePage), findsOneWidget);
        await t.enterText(
          find.byKey(const ValueKey('server-publication-text')),
          '这是一条合成契约测试投稿',
        );
        await _frames(t, 6);
        await t.tap(find.text('发布').hitTestable());
        await _frames(t, 8);
        expect(backend.pending, isNotNull);
        expect(backend.posts.length, 1);
        expect(
          find.text('正在加载').hitTestable(),
          findsNothing,
        ); // center is visual/pointer-transparent
        expect(find.byType(SendOutcomeFeedback), findsOneWidget);
        expect(find.text('发布成功'), findsNothing);
        backend.pending!.complete({'accepted': true});
        await _frames(t, 40);
        expect(backend.posts.length, 2);
        expect(backend.mutations.length, 1);
        expect(find.byType(CampusServerComposePage), findsNothing);
        expect(find.text('这是一条合成契约测试投稿').hitTestable(), findsOneWidget);
        // Actual search and actual profile, not local inferred data.
        final navSearch = find.bySemanticsLabel('搜索').hitTestable();
        expect(navSearch, findsOneWidget);
        await t.tap(navSearch);
        await _frames(t);
        final search = find.byType(MotionTextField).hitTestable();
        expect(search, findsOneWidget);
        await t.enterText(search, '校园');
        await t.testTextInput.receiveAction(TextInputAction.search);
        await _frames(t);
        expect(find.text('服务返回的测试结果'), findsOneWidget);
        await t.tap(find.bySemanticsLabel('我的').hitTestable());
        await _frames(t);
        expect(
          find.byType(CampusOnlineProfilePage).hitTestable(),
          findsOneWidget,
        );
        expect(find.text('服务确认的简介').hitTestable(), findsOneWidget);
        // Private messages have a real separate server query and empty response;
        // not a seeded local account or an implicit delivered message.
        await t.tap(find.byTooltip('私信').hitTestable());
        await _frames(t);
        expect(find.byType(ServerDirectMessagesPage), findsOneWidget);
        expect(backend.calls, contains(CampusOperation.conversations));
        session.clear();
        await _frames(t);
        expect(find.byType(ServerDirectMessagesPage), findsNothing);
        expect(find.byType(CampusOnlineCoordinator), findsNothing);
        expect(find.byKey(const Key('campus-sign-in')), findsOneWidget);
        expect(find.byKey(const Key('campus-sign-in-local')), findsNothing);
        expect(t.takeException(), isNull);
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        session.dispose();
        appearance.dispose();
        FlutterError.onError = originalError;
        semantics.dispose();
      }
    },
  );
}

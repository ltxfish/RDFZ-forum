import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/backend/campus_community_repository.dart';
import 'package:tweaxy/pages/campus_community_page.dart';
import 'package:tweaxy/settings/campus_service_status_page.dart';
import 'package:tweaxy/theme/x_theme.dart';

import 'advanced_test_support.dart';

// Synthetic protocol transport only. No host lookup, HTTP, SMS, saved account or
// private data. All state below is supplied to the actual production widgets.
class _FixtureBackend implements CampusBackend {
  _FixtureBackend({this.configured = true});
  @override
  final bool configured;
  @override
  Uri? get origin => configured ? Uri.parse('https://fixture.invalid') : null;
  String membership = 'none';
  String name = '造型社';
  String intro = '摄影与绘画';
  bool listed = true, memberRead = true, postRead = true, ready = true;
  bool pendingJoin = false, wrongPost = false, failCreate = false;
  bool joinAckLost = false, leaveAckLost = false;
  String userId = 'fixture-reader';
  String id = 'fixture-community';
  Completer<Map<String, Object?>>? delayedPosts;
  final calls =
      <
        (
          CampusOperation,
          String?,
          Map<String, Object?>,
          Map<String, String>,
          String?,
          String?,
        )
      >[];
  Map<String, Object?> get group => {
    'id': id,
    'name': name,
    'intro': intro,
    'listed': listed,
    'membership': membership,
    'memberCount': 4,
    'ownerId': 'fixture-owner',
    'revision': 'r1',
    'permissions': {
      'canJoin': true,
      'canLeave': true,
      'canReadMembers': memberRead,
      'canReadPosts': postRead,
      'canPost': true,
      'canUpdate': membership == 'owner',
      'canDelete': membership == 'owner',
    },
  };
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
    calls.add((
      operation,
      resourceId,
      Map.of(body),
      Map.of(query),
      accessToken,
      mutationId,
    ));
    cancellation?.check();
    switch (operation) {
      case CampusOperation.verifyOtp:
        return {
          'accessToken': 'fixture-token',
          'expiresAt': DateTime.now()
              .add(const Duration(days: 1))
              .toIso8601String(),
          'member': {
            'id': userId,
            'name': '测试成员',
            'handle': 'fixture',
            'role': 'student',
          },
          'capabilities': <String>[],
        };
      case CampusOperation.health:
        return {'ready': ready};
      case CampusOperation.myCommunities:
        return {
          'items': membership == 'none' ? <Object?>[] : [group],
        };
      case CampusOperation.discoverCommunities:
        return {
          'items': [group],
        };
      case CampusOperation.communityDetail:
        return {'community': group};
      case CampusOperation.joinCommunity:
        membership = pendingJoin ? 'pending' : 'member';
        if (joinAckLost) {
          joinAckLost = false;
          throw const CampusApiFailure(CampusFailureKind.timeout);
        }
        return {'community': group};
      case CampusOperation.leaveCommunity:
        membership = 'none';
        if (leaveAckLost) {
          leaveAckLost = false;
          throw const CampusApiFailure(CampusFailureKind.timeout);
        }
        return {'community': group};
      case CampusOperation.communityMembers:
        return {
          'items': [
            {
              'id': 'fixture-person',
              'displayName': '造型社成员',
              'membership': 'member',
            },
          ],
        };
      case CampusOperation.communityPosts:
        if (delayedPosts != null) return delayedPosts!.future;
        return {
          'items': [
            {
              'id': 'fixture-post',
              'communityId': wrongPost ? 'another' : id,
              'body': '社团作品分享',
            },
          ],
        };
      case CampusOperation.createCommunity:
        if (failCreate) throw const CampusApiFailure(CampusFailureKind.network);
        name = body['name'] as String;
        intro = body['intro'] as String;
        listed = body['listed'] as bool;
        membership = 'owner';
        return {'community': group};
      case CampusOperation.updateCommunity:
        name = body['name'] as String;
        intro = body['intro'] as String;
        listed = body['listed'] as bool;
        return {'community': group};
      case CampusOperation.deleteCommunity:
        membership = 'none';
        return {'id': id, 'deleted': true};
      default:
        throw const CampusApiFailure(CampusFailureKind.unsupported);
    }
  }

  @override
  void close() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _verify(CampusSessionController c) async {
  await c.verifyOtp(
    name: '测试',
    phone: '00000000000',
    code: '000000',
    challengeId: 'fixture-not-sms',
  );
}

Matcher _failure(CampusFailureKind kind) =>
    isA<CampusApiFailure>().having((e) => e.kind, 'kind', kind);
Widget _host(
  CampusSessionController c,
  Widget child,
  GlobalKey key, {
  Brightness brightness = Brightness.light,
}) => CampusBackendScope(
  controller: c,
  child: RepaintBoundary(
    key: key,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildXTheme(brightness: brightness),
      home: child,
    ),
  ),
);
Future<void> _disposeHost(WidgetTester t, CampusSessionController c) async {
  await t.pumpWidget(const SizedBox());
  await t.pump();
  c.dispose();
}

void main() {
  test(
    'actual typed contract: nonmembers cannot read despite malicious grants; pending is not membership; confirmed join, revocation and deletion',
    () async {
      final b = _FixtureBackend(), c = CampusSessionController(backend: b);
      addTearDown(c.dispose);
      await _verify(c);
      final r = CampusCommunityRepository(c);
      final notMember = (await r.discoverCommunities(query: '造型')).items.single;
      expect(notMember.memberCount, isNull);
      expect(notMember.ownerId, isNull);
      expect(r.mayReadPosts(notMember), isFalse);
      expect(r.mayReadMembers(notMember), isFalse);
      await expectLater(
        r.posts(notMember),
        throwsA(_failure(CampusFailureKind.forbidden)),
      );
      expect(
        b.calls.where((v) => v.$1 == CampusOperation.communityPosts),
        isEmpty,
      );
      b.pendingJoin = true;
      final pending = await r.joinCommunity(notMember, mutationId: 'join-1');
      expect(pending.pending, isTrue);
      expect(pending.joined, isFalse);
      await expectLater(
        r.members(pending),
        throwsA(_failure(CampusFailureKind.forbidden)),
      );
      b.pendingJoin = false;
      b.membership = 'none';
      final directory = await r.communityDetail(b.id);
      final member = await r.joinCommunity(directory, mutationId: 'join-2');
      expect(member.joined, isTrue);
      expect(r.mayReadPosts(member), isTrue);
      expect((await r.members(member)).items.single.displayName, '造型社成员');
      expect((await r.posts(member)).items.single.communityId, b.id);
      b.wrongPost = true;
      await expectLater(
        r.posts(member),
        throwsA(_failure(CampusFailureKind.invalidResponse)),
      );
      b.wrongPost = false;
      b.delayedPosts = Completer();
      final oldRead = r.posts(member);
      final rejected = expectLater(
        oldRead,
        throwsA(_failure(CampusFailureKind.cancelled)),
      );
      final left = await r.leaveCommunity(member, mutationId: 'leave-1');
      expect(left.joined, isFalse);
      expect(r.mayReadPosts(member), isFalse);
      b.delayedPosts!.complete({
        'items': [
          {'id': 'late', 'communityId': b.id},
        ],
      });
      await rejected;
      b.delayedPosts = null;
      b.membership = 'member';
      await expectLater(
        r.communityDetail(b.id),
        throwsA(_failure(CampusFailureKind.cancelled)),
      );
      b.membership = 'none';
      final fresh = await r.communityDetail(b.id);
      b.pendingJoin = true;
      final newApplication = await r.joinCommunity(fresh, mutationId: 'join-3');
      expect(newApplication.pending, isTrue);
      expect(r.mayReadPosts(newApplication), isFalse);
      b.membership = 'member';
      b.pendingJoin = false;
      final rejoined = await r.communityDetail(b.id);
      expect(r.mayReadPosts(rejoined), isTrue);
      b.membership = 'none';
      final revoked = await r.communityDetail(b.id);
      expect(revoked.joined, isFalse);
      expect(r.mayReadMembers(rejoined), isFalse);
      final created = await r.createCommunity(
        name: '真实拟议社群',
        intro: '说明',
        listed: true,
        mutationId: 'create-1',
      );
      expect(created.membership, CampusCommunityMembership.owner);
      final call = b.calls.last;
      expect(call.$3, {'name': '真实拟议社群', 'intro': '说明', 'listed': true});
      expect(call.$5, 'fixture-token');
      expect(call.$6, 'create-1');
      await r.deleteCommunity(created, mutationId: 'delete-1');
      expect(r.mayReadMembers(created), isFalse);
    },
  );
  test(
    'account changes cancel outstanding private reads and old DTOs',
    () async {
      final b = _FixtureBackend()..membership = 'member';
      final c = CampusSessionController(backend: b);
      addTearDown(c.dispose);
      await _verify(c);
      final r = CampusCommunityRepository(c);
      final group = await r.communityDetail(b.id);
      b.delayedPosts = Completer();
      final pending = r.posts(group);
      final rejected = expectLater(
        pending,
        throwsA(_failure(CampusFailureKind.cancelled)),
      );
      c.clear();
      b.userId = 'different-fixture';
      await _verify(c);
      b.delayedPosts!.complete({
        'items': [
          {'id': 'private', 'communityId': b.id},
        ],
      });
      await rejected;
      expect(r.mayReadPosts(group), isFalse);
      expect(r.mayReadMembers(group), isFalse);
    },
  );
  for (final narrow in [false, true]) {
    testWidgets(
      '${narrow ? '320/200 dark' : '396 light'} actual discover, join, read, leave and service status',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        final b = _FixtureBackend(), c = CampusSessionController(backend: b);
        await _verify(c);
        final key = GlobalKey();
        await t.pumpWidget(
          _host(
            c,
            const CampusCommunityPage(),
            key,
            brightness: narrow ? Brightness.dark : Brightness.light,
          ),
        );
        await qaSettle(t);
        await t.tap(find.text('发现社群'));
        await qaSettle(t);
        expect(find.text('造型社'), findsOneWidget);
        await advancedShot(
          t,
          key,
          name: '${narrow ? 'narrow-dark' : 'light'}-01-discover',
        );
        await t.tap(find.text('造型社'));
        await qaSettle(t);
        expect(find.byKey(const Key('online-community-join')), findsOneWidget);
        expect(find.text('社团作品分享'), findsNothing);
        expect(
          t.getSize(find.byKey(const Key('online-community-join'))).height,
          greaterThanOrEqualTo(48 - 1e-6),
        );
        await t.tap(find.byKey(const Key('online-community-join')));
        await qaSettle(t);
        // Actual service confirmed membership; only now may read private posts.
        expect(
          b.calls.any((v) => v.$1 == CampusOperation.communityPosts),
          isTrue,
        );
        expect(find.text('社团作品分享'), findsOneWidget);
        await advancedShot(
          t,
          key,
          name: '${narrow ? 'narrow-dark' : 'light'}-02-joined',
        );
        await t.tap(find.text('成员'));
        await qaSettle(t);
        expect(find.text('造型社成员'), findsOneWidget);
        await t.ensureVisible(find.byKey(const Key('online-community-leave')));
        await t.tap(find.byKey(const Key('online-community-leave')));
        await qaSettle(t);
        await t.tap(find.text('退出').last);
        await qaSettle(t);
        expect(find.text('造型社成员'), findsNothing);
        expect(find.text('社团作品分享'), findsNothing);
        expect(find.byKey(const Key('online-community-join')), findsOneWidget);
        await advancedShot(
          t,
          key,
          name: '${narrow ? 'narrow-dark' : 'light'}-03-left',
        );
        await _disposeHost(t, c);
      },
    );
  }
  testWidgets(
    'lost join/leave acknowledgement resolved by fresh service detail; new intents get new keys',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final b = _FixtureBackend()
        ..joinAckLost = true
        ..leaveAckLost = true;
      final c = CampusSessionController(backend: b);
      await _verify(c);
      final key = GlobalKey();
      await t.pumpWidget(
        _host(c, const CampusCommunityPage(initialDiscovery: true), key),
      );
      await qaSettle(t);
      await t.tap(find.text('造型社'));
      await qaSettle(t);
      Future<void> join() async {
        await t.tap(find.byKey(const Key('online-community-join')));
        await qaSettle(t);
        expect(find.text('社团作品分享'), findsOneWidget);
        expect(find.text('请求超时，请重试。'), findsNothing);
      }

      Future<void> leave() async {
        await t.tap(find.byKey(const Key('online-community-leave')));
        await qaSettle(t);
        await t.tap(find.text('退出').last);
        await qaSettle(t);
        expect(find.text('社团作品分享'), findsNothing);
        expect(find.text('请求超时，请重试。'), findsNothing);
      }

      await join();
      await leave();
      b.joinAckLost = true;
      b.leaveAckLost = true;
      await join();
      await leave();
      final joins = b.calls
          .where((v) => v.$1 == CampusOperation.joinCommunity)
          .map((v) => v.$6)
          .toSet();
      final leaves = b.calls
          .where((v) => v.$1 == CampusOperation.leaveCommunity)
          .map((v) => v.$6)
          .toSet();
      expect(joins.length, 2);
      expect(leaves.length, 2);
      await _disposeHost(t, c);
    },
  );
  testWidgets(
    'actual create keeps draft and idempotency key on failure, then navigates only on service acknowledgement',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final b = _FixtureBackend()..failCreate = true;
      final c = CampusSessionController(backend: b);
      await _verify(c);
      final key = GlobalKey();
      await t.pumpWidget(_host(c, const CampusCommunityPage(), key));
      await qaSettle(t);
      await t.tap(find.byKey(const Key('online-community-create')));
      await qaSettle(t);
      final name = find.descendant(
        of: find.byKey(const Key('online-community-editor-name')),
        matching: find.byType(EditableText),
      );
      final intro = find.descendant(
        of: find.byKey(const Key('online-community-editor-intro')),
        matching: find.byType(EditableText),
      );
      await t.enterText(name, '山色摄影社');
      await t.enterText(intro, '周末摄影');
      await t.pump();
      await advancedShot(t, key, name: 'light-04-create-draft-fixture');
      await t.tap(find.byKey(const Key('online-community-editor-submit')));
      await qaSettle(t);
      expect(
        find.byKey(const Key('online-community-editor-submit')),
        findsOneWidget,
      );
      expect(t.widget<EditableText>(name).controller.text, '山色摄影社');
      expect(t.widget<EditableText>(intro).controller.text, '周末摄影');
      expect(find.text('网络连接失败，请重试。'), findsOneWidget);
      final prior = b.calls.last.$6;
      b.failCreate = false;
      await t.tap(find.byKey(const Key('online-community-editor-submit')));
      await qaSettle(t);
      expect(
        find.byKey(const Key('online-community-editor-submit')),
        findsNothing,
      );
      expect(find.text('山色摄影社'), findsOneWidget);
      final writes = b.calls
          .where((v) => v.$1 == CampusOperation.createCommunity)
          .toList();
      expect(writes.length, 2);
      expect(writes.last.$6, prior);
      expect(writes.last.$3, {
        'name': '山色摄影社',
        'intro': '周末摄影',
        'listed': false,
      });
      await advancedShot(t, key, name: 'light-05-create-confirmed-fixture');
      await _disposeHost(t, c);
    },
  );
  testWidgets(
    'service health only on explicit tap; false readiness never claims success; true confirmed reachability',
    (t) async {
      advancedViewport(t, narrow: true, reduced: true);
      await advancedCjk(t);
      final b = _FixtureBackend()..ready = false;
      final unconfigured = _FixtureBackend(configured: false);
      final c = CampusSessionController(backend: unconfigured);
      final key = GlobalKey();
      await t.pumpWidget(
        _host(
          c,
          const CampusServiceStatusPage(),
          key,
          brightness: Brightness.dark,
        ),
      );
      await qaSettle(t);
      expect(unconfigured.calls, isEmpty);
      expect(find.text('未配置服务'), findsOneWidget);
      expect(
        t
            .widget<OutlinedButton>(
              find.byKey(const Key('campus-service-check')),
            )
            .onPressed,
        isNull,
      );
      await advancedShot(t, key, name: 'narrow-dark-00-service-unconfigured');
      c.replaceBackend(b);
      await qaSettle(t);
      expect(b.calls, isEmpty);
      expect(find.text('已配置 · 尚未检查'), findsOneWidget);
      await t.tap(find.byKey(const Key('campus-service-check')));
      await qaSettle(t);
      expect(find.text('暂时不可用'), findsOneWidget);
      expect(find.text('服务可达'), findsNothing);
      expect(b.calls.single.$1, CampusOperation.health);
      expect(b.calls.single.$3, isEmpty);
      expect(b.calls.single.$5, isNull);
      b.ready = true;
      await t.tap(find.byKey(const Key('campus-service-check')));
      await qaSettle(t);
      expect(find.text('服务可达'), findsOneWidget);
      await advancedShot(
        t,
        key,
        name: 'narrow-dark-04-service-confirmed-fixture',
      );
      await _disposeHost(t, c);
    },
  );
}

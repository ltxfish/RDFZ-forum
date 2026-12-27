// Synthetic authoritative restriction fixture; never targets a real person,
// sends an appeal, or asserts an actual backend penalty. Real local store/
// composer/reply entry points and actual persistence callbacks.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/campus_identity.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import '../quality/advanced_test_support.dart';
import 'local_receipt_integration_test.dart' as evidence;

class _Disk extends MethodChannel {
  _Disk() : super('restriction.fixture.local');
  Completer<void>? gate;
  String? lastSnapshot;
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    if (method == 'read') return '{}' as T?;
    if (method == 'save') {
      final wait = gate;
      gate = null;
      if (wait != null) await wait.future;
      lastSnapshot = arguments as String;
    }
    return null;
  }
}

CampusRestriction denied(Set<CampusAction> actions) => CampusRestriction(
  denied: actions,
  reason: CampusRestrictionReason.communityRules,
  // Deliberately elapsed: a client clock can never restore authority.
  untilUtc: DateTime.utc(2020, 1, 2),
);

Finder notice(CampusAction action) =>
    find.byKey(ValueKey('campus-restriction-${action.name}'));

Finder get send =>
    find.byWidgetPredicate((w) => w is IconButton && w.tooltip == '保存回复');

Future<void> mountApp(
  WidgetTester t,
  GlobalKey key,
  ForumStore store,
  AppearanceController theme,
  CampusIdentityDirectory identities,
) async {
  await t.pumpWidget(
    RepaintBoundary(
      key: key,
      child: ForumApp(
        store: store,
        appearance: theme,
        campusIdentities: identities,
      ),
    ),
  );
  await evidence.settle(t);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'trusted restriction blocks real composer/reply but preserves draft and restores',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final directory = CampusRestrictionDirectory();
      final s = ForumStore(channel: _Disk(), campusRestrictions: directory);
      await s.load();
      // Even a synthetic leadership badge is not an enforcement capability.
      final identities = CampusIdentityDirectory()
        ..updateFromVerifiedServer(
          viewerId: s.campusSession.memberId,
          roles: {s.campusSession.memberId: CampusVerifiedRole.schoolLeader},
        );
      final theme = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      );
      final key = GlobalKey(), semantics = t.ensureSemantics();
      try {
        await mountApp(t, key, s, theme, identities);
        await t.tap(find.text('本班').hitTestable().first);
        await evidence.settle(t);
        await t.tap(evidence.fab.first);
        await evidence.settle(t);
        expect(find.byType(ComposeScreen), findsOneWidget);
        const draft = '本机草稿：周五读书讨论。';
        await t.enterText(find.byType(TextField).last, draft);
        await evidence.settle(t);
        final publish = find.widgetWithText(TextButton, '发布');
        expect(t.widget<TextButton>(publish).onPressed, isNotNull);
        directory.updateFromVerifiedServer(
          viewerId: 'different-account',
          restriction: denied({CampusAction.publishPost}),
        );
        await evidence.settle(t);
        expect(notice(CampusAction.publishPost), findsNothing);
        expect(t.widget<TextButton>(publish).onPressed, isNotNull);
        final before = s.posts.length;
        directory.updateFromVerifiedServer(
          viewerId: s.campusSession.memberId,
          restriction: denied({
            CampusAction.publishPost,
            CampusAction.replyPost,
          }),
        );
        await evidence.settle(t);
        expect(notice(CampusAction.publishPost), findsOneWidget);
        expect(t.widget<TextButton>(publish).onPressed, isNull);
        expect(
          t
              .widget<MotionTextField>(find.byType(MotionTextField).last)
              .controller
              .text,
          draft,
        );
        // No local clock auto-unban, no trust from a schoolLeader badge.
        expect(s.allowsCampusAction(CampusAction.publishPost), isFalse);
        expect(await s.publishPost('受限绕过测试', board: '本班级'), isFalse);
        await t.tap(publish, warnIfMissed: false);
        await evidence.settle(t);
        expect(s.posts.length, before);
        expect(find.text('草稿保留。申诉服务尚未接入。'), findsOneWidget);
        await evidence.shot(t, key, 'restriction-compose');
        directory.updateFromVerifiedServer(
          viewerId: s.campusSession.memberId,
          restriction: null,
        );
        await evidence.settle(t);
        expect(notice(CampusAction.publishPost), findsNothing);
        expect(t.widget<TextButton>(publish).onPressed, isNotNull);
        await t.tap(publish.hitTestable());
        await evidence.settle(t);
        final p = s.posts.singleWhere((p) => p.body == draft);
        expect(s.feedFor('本班级'), contains(p));
        expect(s.inSchool(p), isFalse);
        await t.tap(find.text(draft).hitTestable().first);
        await evidence.settle(t);
        expect(find.byType(PostDetailScreen), findsOneWidget);
        const replyDraft = '回复草稿仍可编辑。';
        await t.enterText(find.byType(TextField).last, replyDraft);
        await evidence.settle(t);
        expect(t.widget<IconButton>(send).onPressed, isNotNull);
        directory.updateFromVerifiedServer(
          viewerId: s.campusSession.memberId,
          restriction: denied({CampusAction.replyPost}),
        );
        await evidence.settle(t);
        expect(notice(CampusAction.replyPost), findsOneWidget);
        expect(t.widget<IconButton>(send).onPressed, isNull);
        expect(
          t
              .widget<MotionTextField>(find.byType(MotionTextField).last)
              .controller
              .text,
          replyDraft,
        );
        expect(
          s.canDiscuss(p),
          isTrue,
        ); // Read authorization is not a write role.
        expect(await s.publishReplyReceipt(p.id, '受限绕过回复'), isNull);
        await t.tap(send, warnIfMissed: false);
        await evidence.settle(t);
        expect(s.repliesTo(p), isEmpty);
        await evidence.shot(t, key, 'restriction-reply');
        await t.tap(notice(CampusAction.replyPost).hitTestable());
        await evidence.settle(t);
        expect(find.text('账号限制'), findsOneWidget);
        expect(find.text('草稿保留。申诉服务尚未接入。'), findsOneWidget);
        await evidence.shot(t, key, 'restriction-details');
        directory.updateFromVerifiedServer(
          viewerId: s.campusSession.memberId,
          restriction: null,
        );
        await evidence.settle(t);
        expect(find.text('限制已解除'), findsOneWidget);
        expect(find.text('账号限制'), findsNothing);
        await t.tap(find.text('知道了').hitTestable());
        await evidence.settle(t);
        expect(notice(CampusAction.replyPost), findsNothing);
        expect(t.widget<IconButton>(send).onPressed, isNotNull);
        expect(
          t
              .widget<MotionTextField>(find.byType(MotionTextField).last)
              .controller
              .text,
          replyDraft,
        );
        await t.tap(send.hitTestable());
        await evidence.settle(t);
        expect(s.repliesTo(p).where((r) => r.body == replyDraft), hasLength(1));
        await evidence.shot(t, key, 'restriction-restored');
      } finally {
        semantics.dispose();
        await evidence.finish(t, s, theme);
        directory.dispose();
        identities.dispose();
      }
    },
  );

  test(
    'trusted restriction during local durable save rolls back new record, not old approval',
    () async {
      final disk = _Disk(), directory = CampusRestrictionDirectory();
      final s = ForumStore(channel: disk, campusRestrictions: directory);
      await s.load();
      try {
        directory.updateFromVerifiedServer(
          viewerId: s.campusSession.memberId,
          restriction: denied({
            CampusAction.publishPost,
            CampusAction.replyPost,
          }),
        );
        expect(() => s.addPost('blocked'), throwsStateError);
        expect(
          () => s.addReply(s.postById('s2')!, 'blocked'),
          throwsStateError,
        );
        directory.clear();
        expect(
          await s.publishPost('unknown group', groupId: 'not-a-community'),
          isFalse,
        );
        final gate = Completer<void>();
        disk.gate = gate;
        const first = 'pending local post';
        final result = s.publishPost(first, board: '本班级');
        expect(s.posts.any((p) => p.body == first), isTrue);
        directory.updateFromVerifiedServer(
          viewerId: s.campusSession.memberId,
          restriction: denied({CampusAction.publishPost}),
        );
        gate.complete();
        expect(await result, isFalse);
        expect(s.posts.any((p) => p.body == first), isFalse);
        expect(disk.lastSnapshot, isNot(contains(first)));
        directory.clear();
        final p = s.postById('s2')!;
        expect(s.inSchool(p), isTrue);
        final replyGate = Completer<void>();
        disk.gate = replyGate;
        const second = 'pending local reply';
        final reply = s.publishReplyReceipt(p.id, second);
        expect(s.replies.any((r) => r.body == second), isTrue);
        directory.updateFromVerifiedServer(
          viewerId: s.campusSession.memberId,
          restriction: denied({CampusAction.replyPost}),
        );
        replyGate.complete();
        expect(await reply, isNull);
        expect(s.replies.any((r) => r.body == second), isFalse);
        expect(disk.lastSnapshot, isNot(contains(second)));
        expect(s.inSchool(p), isFalse); // no unsafe restored approval
        expect(s.canDiscuss(p), isTrue);
      } finally {
        s.dispose();
        directory.dispose();
      }
    },
  );

  test(
    'explicit follow/community capability guards and safe cancellation',
    () async {
      final disk = _Disk(), directory = CampusRestrictionDirectory();
      final s = ForumStore(channel: disk, campusRestrictions: directory);
      await s.load();
      try {
        // A publish restriction alone never invents a following prohibition.
        directory.updateFromVerifiedServer(
          viewerId: s.campusSession.memberId,
          restriction: denied({CampusAction.publishPost}),
        );
        expect(s.setFollowing('read', true), isTrue);
        expect(s.isFollowing('read'), isTrue);
        directory.updateFromVerifiedServer(
          viewerId: s.campusSession.memberId,
          restriction: denied({
            CampusAction.follow,
            CampusAction.createCommunity,
            CampusAction.joinCommunity,
          }),
        );
        expect(s.setFollowing('read', false), isFalse); // safe withdrawal
        expect(s.isFollowing('read'), isFalse);
        expect(
          s.setFollowing('read', true),
          isFalse,
        ); // explicit new grant denied
        final entries = s.discoverableCommunities;
        final sample = entries.firstWhere((g) => g.isDemo && g.listed);
        final previousGroups = s.groups.length;
        expect(await s.createCommunity('本机限制测试社群'), isNull);
        expect(await s.joinCommunity(sample.id), isFalse);
        expect(s.groups.length, previousGroups);
        expect(s.canReadGroupId(sample.id), isFalse);
        directory.clear();
        final local = await s.createCommunity('本机限制测试社群');
        expect(local, isNotNull);
        final group = local!;
        expect(s.canReadGroupId(group.id), isTrue);
        expect(await s.publishPost('社群中的正常本机帖', groupId: group.id), isTrue);
        final saved = s.posts.singleWhere((p) => p.body == '社群中的正常本机帖');
        expect(s.canReadCampusPost(saved), isTrue);
        directory.updateFromVerifiedServer(
          viewerId: s.campusSession.memberId,
          restriction: denied({
            CampusAction.publishPost,
            CampusAction.replyPost,
          }),
        );
        expect(await s.publishPost('被限制的群帖', groupId: group.id), isFalse);
        expect(await s.publishReplyReceipt(saved.id, '被限制的群回复'), isNull);
        expect(s.canReadCampusPost(saved), isTrue); // not an invented read ban
      } finally {
        await s.lastSave;
        s.dispose();
        directory.dispose();
      }
    },
  );

  testWidgets(
    '320dp 200% text IME restricted reply stays anchored and editable',
    (t) async {
      advancedViewport(t, narrow: true);
      await advancedCjk(t);
      final directory = CampusRestrictionDirectory();
      final s = ForumStore(channel: _Disk(), campusRestrictions: directory);
      await s.load();
      final identities = CampusIdentityDirectory();
      final theme = AppearanceController.memory(
        initialDark: true,
        welcomePending: false,
      );
      final key = GlobalKey(), semantics = t.ensureSemantics();
      try {
        await mountApp(t, key, s, theme, identities);
        final p = s.postById('s2')!;
        // Actual discussion route from current authorized class navigation.
        unawaited(
          PostDetailScreen.open(
            t.element(evidence.fab.first),
            p.id,
            focusReply: true,
          ),
        );
        await evidence.settle(t);
        final field = find.byKey(const ValueKey('discussion-input'));
        expect(field, findsOneWidget);
        await t.tap(field);
        await evidence.settle(t);
        t.view.viewInsets = const FakeViewPadding(bottom: 400);
        await evidence.settle(t);
        const draft = '窄屏草稿不丢。';
        await t.enterText(find.byType(TextField).last, draft);
        await evidence.settle(t);
        final bottom = t.getRect(field).bottom;
        directory.updateFromVerifiedServer(
          viewerId: s.campusSession.memberId,
          restriction: denied({CampusAction.replyPost}),
        );
        await evidence.settle(t);
        expect(notice(CampusAction.replyPost), findsOneWidget);
        expect(
          t.getSize(notice(CampusAction.replyPost)).height,
          greaterThanOrEqualTo(47.9),
        );
        expect(t.getRect(field).bottom, closeTo(bottom, 2));
        expect(t.widget<MotionTextField>(field).controller.text, draft);
        expect(t.widget<IconButton>(send).onPressed, isNull);
        await evidence.shot(t, key, 'restriction-narrow-ime');
        directory.updateFromVerifiedServer(
          viewerId: s.campusSession.memberId,
          restriction: null,
        );
        await evidence.settle(t);
        expect(notice(CampusAction.replyPost), findsNothing);
        expect(t.getRect(field).bottom, closeTo(bottom, 2));
        expect(t.widget<MotionTextField>(field).controller.text, draft);
        expect(t.widget<IconButton>(send).onPressed, isNotNull);
        t.view.viewInsets = FakeViewPadding.zero;
        t.testTextInput.hide();
        await evidence.settle(t);
        await t.tap(send.hitTestable());
        await evidence.settle(t);
        expect(s.repliesTo(p).where((r) => r.body == draft), hasLength(1));
        await evidence.shot(t, key, 'restriction-narrow-restored');
      } finally {
        semantics.dispose();
        await evidence.finish(t, s, theme);
        directory.dispose();
        identities.dispose();
      }
    },
  );
}

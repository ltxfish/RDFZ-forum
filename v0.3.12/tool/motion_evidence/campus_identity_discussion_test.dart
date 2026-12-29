// Synthetic identities supplied through the same future-server projection.
// No login, real personnel records, SMS or network are involved.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/campus_identity.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import '../quality/advanced_test_support.dart';
import 'local_receipt_integration_test.dart' as evidence;

class _Disk extends MethodChannel {
  const _Disk() : super('identity.discussion.fixture.local');
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async =>
      method == 'read' ? '{}' as T? : null;
}

const teacher = 'fixture-teacher';
const leader = 'fixture-leader';
const student = 'fixture-student';
const roles = {
  teacher: CampusVerifiedRole.teacher,
  leader: CampusVerifiedRole.schoolLeader,
  student: CampusVerifiedRole.student,
};
const body = '周五图书馆读书会，欢迎在班内补充安排。';
const leaderReply = '建议先登记参加人数。';
const studentReply = '我也想参加，放学后见。';

Finder badge(Finder scope, String author, CampusVerifiedRole role) =>
    find.descendant(
      of: scope,
      matching: find.byKey(ValueKey('campus-identity-$author-${role.name}')),
    );

Future<void> mountApp(
  WidgetTester t,
  GlobalKey key,
  ForumStore store,
  AppearanceController theme,
  CampusIdentityDirectory directory,
) async {
  await t.pumpWidget(
    RepaintBoundary(
      key: key,
      child: ForumApp(
        store: store,
        appearance: theme,
        campusIdentities: directory,
      ),
    ),
  );
  await evidence.settle(t);
}

void fictionalThread(ForumStore s) {
  final now = DateTime.now().millisecondsSinceEpoch;
  // Synthetic names/roles deliberately restored from the test adapter only.
  s.users[teacher] = const UserProfile(
    id: teacher,
    name: '陈老师（示例）',
    handle: '@fixture-teacher',
    glyph: AvatarGlyph.book,
  );
  s.users[leader] = const UserProfile(
    id: leader,
    name: '林老师（示例）',
    handle: '@fixture-leader',
    glyph: AvatarGlyph.person,
  );
  // Even a misleading name and the historical boolean must not mint a mark.
  s.users[student] = const UserProfile(
    id: student,
    name: '校领导（未核验示例）',
    handle: '@fixture-student',
    glyph: AvatarGlyph.person,
    verified: true,
  );
  s.posts
    ..clear()
    ..add(
      Post(
        id: 'identity-thread',
        authorId: teacher,
        body: body,
        board: '本班级',
        replyCount: 2,
        at: now,
      ),
    );
  s.replies
    ..clear()
    ..addAll([
      Reply(
        id: 'identity-r1',
        postId: 'identity-thread',
        authorId: leader,
        body: leaderReply,
        at: now,
      ),
      Reply(
        id: 'identity-r2',
        postId: 'identity-thread',
        authorId: student,
        body: studentReply,
        at: now + 1,
      ),
    ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final dark in [false, true]) {
    testWidgets(
      'trusted discussion author roles and revocation ${dark ? "dark" : "light"}',
      (t) async {
        advancedViewport(t);
        await advancedCjk(t);
        final s = ForumStore(channel: const _Disk());
        await s.load();
        fictionalThread(s);
        final directory = CampusIdentityDirectory();
        final theme = AppearanceController.memory(
          initialDark: dark,
          welcomePending: false,
        );
        final key = GlobalKey(), semantics = t.ensureSemantics();
        final mode = dark ? 'dark' : 'light';
        final detail = find.byType(PostDetailScreen);
        final compose = find.byType(ComposeScreen);
        final sheet = find.byKey(const ValueKey('discussion-surface'));
        Finder teacherBad(Finder scope) =>
            badge(scope, teacher, CampusVerifiedRole.teacher);
        Finder leaderBad(Finder scope) =>
            badge(scope, leader, CampusVerifiedRole.schoolLeader);
        try {
          await mountApp(t, key, s, theme, directory);
          await t.tap(find.text('本班').hitTestable().first);
          await evidence.settle(t);
          await t.tap(find.text(body).hitTestable().first);
          await evidence.settle(t);
          expect(detail, findsOneWidget);
          // No client-entered name, legacy boolean or unverified local account
          // becomes a teacher/leader mark.
          expect(teacherBad(detail), findsNothing);
          expect(leaderBad(detail), findsNothing);
          expect(
            find.descendant(of: detail, matching: find.byIcon(Icons.verified)),
            findsNothing,
          );
          await evidence.shot(t, key, '$mode-unverified-detail');
          directory.updateFromVerifiedServer(
            viewerId: s.campusSession.memberId,
            roles: roles,
          );
          await evidence.settle(t);
          expect(teacherBad(detail), findsOneWidget);
          expect(leaderBad(detail), findsOneWidget);
          expect(
            badge(detail, student, CampusVerifiedRole.teacher),
            findsNothing,
          );
          expect(
            badge(detail, student, CampusVerifiedRole.schoolLeader),
            findsNothing,
          );
          expect(t.getSemantics(teacherBad(detail)).label, contains('已核验教师'));
          expect(t.getSemantics(leaderBad(detail)).label, contains('已核验校领导'));
          expect(find.text(studentReply), findsOneWidget);
          await evidence.shot(t, key, '$mode-trusted-detail');
          await t.tap(find.byTooltip('全屏回复').hitTestable());
          await evidence.settle(t);
          expect(compose, findsOneWidget);
          expect(teacherBad(compose), findsOneWidget);
          await evidence.shot(t, key, '$mode-reply-context');
          await t.tap(find.byTooltip('取消').hitTestable().first);
          await evidence.settle(t);
          expect(detail, findsOneWidget);
          await t.tap(find.byType(BackButton).hitTestable().first);
          await evidence.settle(t);
          final tile = find.byKey(const ValueKey('post-identity-thread'));
          final replyAction = find
              .descendant(of: tile, matching: find.bySemanticsLabel('回复，2'))
              .hitTestable();
          expect(replyAction, findsOneWidget);
          await t.tap(replyAction);
          await evidence.settle(t);
          expect(sheet, findsOneWidget);
          expect(teacherBad(sheet), findsOneWidget);
          expect(leaderBad(sheet), findsOneWidget);
          await evidence.shot(t, key, '$mode-trusted-sheet');
          directory.updateFromVerifiedServer(
            viewerId: 'other-account',
            roles: roles,
          );
          await evidence.settle(t);
          expect(teacherBad(sheet), findsNothing);
          expect(leaderBad(sheet), findsNothing);
          expect(find.text(leaderReply), findsOneWidget);
          directory.updateFromVerifiedServer(
            viewerId: s.campusSession.memberId,
            roles: roles,
          );
          await evidence.settle(t);
          expect(leaderBad(sheet), findsOneWidget);
          directory.clear();
          await t.pump();
          expect(teacherBad(sheet), findsNothing);
          expect(leaderBad(sheet), findsNothing);
          expect(find.text(leaderReply), findsOneWidget);
          expect(realPermissionUnchanged(s), isTrue);
          await evidence.shot(t, key, '$mode-revoked-sheet');
        } finally {
          semantics.dispose();
          await evidence.finish(t, s, theme);
          directory.dispose();
        }
      },
    );
  }

  testWidgets('foreign trusted teacher still cannot see another class replies', (
    t,
  ) async {
    advancedViewport(t, narrow: true);
    await advancedCjk(t);
    final s = ForumStore(
      channel: const _Disk(),
      campusSession: const CampusSession(
        memberId: 'foreign-fixture',
        classId: 'another-class',
      ),
    );
    await s.load();
    final directory = CampusIdentityDirectory()
      ..updateFromVerifiedServer(
        viewerId: 'foreign-fixture',
        roles: {
          'foreign-fixture': CampusVerifiedRole.teacher,
          'orbit': CampusVerifiedRole.teacher,
          'focus': CampusVerifiedRole.schoolLeader,
        },
      );
    final theme = AppearanceController.memory(
      initialDark: false,
      welcomePending: false,
    );
    final key = GlobalKey(), semantics = t.ensureSemantics();
    try {
      await mountApp(t, key, s, theme, directory);
      final p = s.postById('s2')!;
      expect(s.canDiscuss(p), isFalse);
      // Actual production route, using live home context for the curated
      // school-visible post. No change to its class audience or reply records.
      final context = t.element(find.byKey(const Key('nav-compose')).first);
      // ignore: unawaited_futures
      PostDetailScreen.open(context, p.id);
      await evidence.settle(t);
      final detail = find.byType(PostDetailScreen);
      expect(detail, findsOneWidget);
      expect(
        badge(detail, 'orbit', CampusVerifiedRole.teacher),
        findsOneWidget,
      );
      expect(
        badge(detail, 'focus', CampusVerifiedRole.schoolLeader),
        findsNothing,
      );
      expect(find.text('班内讨论仅原班可见'), findsOneWidget);
      // v10.1 identity fixture captured a real missing name at this width:
      // badge + follow used all of the row. Verify actual last glyph box,
      // not merely the Text widget's existence or full semantics string.
      final author = s.user(p.authorId).name;
      final name = find.descendant(of: detail, matching: find.text(author));
      expect(name, findsOneWidget);
      final paragraph = t.renderObject<RenderParagraph>(name);
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(
          baseOffset: author.length - 1,
          extentOffset: author.length,
        ),
      );
      expect(
        boxes,
        isNotEmpty,
        reason: 'the name’s final glyph is visibly laid out',
      );
      expect(boxes.last.right, lessThanOrEqualTo(paragraph.size.width + .5));
      expect(t.getSize(name).width, greaterThan(100));
      final follow = find.widgetWithText(TextButton, '关注').hitTestable();
      final more = find.byTooltip('更多').hitTestable();
      expect(follow, findsOneWidget);
      expect(more, findsOneWidget);
      expect(t.getSize(follow).height, greaterThanOrEqualTo(47.9));
      expect(t.getSize(more).width, greaterThanOrEqualTo(47.9));
      expect(t.getSize(more).height, greaterThanOrEqualTo(47.9));
      expect(
        t.getTopLeft(follow).dy,
        greaterThanOrEqualTo(t.getBottomRight(name).dy),
      );
      // ignore: avoid_print
      print(
        'IDENTITY_NARROW authorWidth=${t.getSize(name).width.toStringAsFixed(1)} lastGlyphRight=${boxes.last.right.toStringAsFixed(1)} follow=${t.getSize(follow)} more=${t.getSize(more)}',
      );
      expect(find.text('算我一个，我带三脚架。'), findsNothing);
      expect(find.byKey(const ValueKey('discussion-input')), findsNothing);
      await evidence.shot(t, key, 'narrow-foreign-teacher');
    } finally {
      semantics.dispose();
      await evidence.finish(t, s, theme);
      directory.dispose();
    }
  });
}

bool realPermissionUnchanged(ForumStore s) =>
    s.canDiscuss(s.postById('identity-thread')!) &&
    !s.inSchool(s.postById('identity-thread')!);

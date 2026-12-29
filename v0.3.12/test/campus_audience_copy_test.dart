import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/adapters.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/campus_flow/audience_copy.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/cd_store.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/theme/x_theme.dart' show CampusPalette;

class _Approved implements CampusReviewGateway {
  @override
  Future<CampusVerdict> review(CampusReviewInput input) async =>
      CampusVerdict.approved;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('campus.test.copy');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late DateTime now;
  ForumStore store({
    String member = ForumStore.meId,
    String clazz = ForumStore.demoClass,
    bool review = false,
    Duration dwell = const Duration(hours: 24),
  }) => ForumStore(
    channel: channel,
    campusSession: CampusSession(memberId: member, classId: clazz),
    campusReviewer: review ? _Approved() : null,
    clock: () => now,
    classDwell: dwell,
  );
  setUp(() {
    now = DateTime.utc(2026, 1);
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? '{}' : null,
    );
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  Widget screen(
    ForumStore s,
    Widget home, {
    bool dark = false,
    double scale = 1,
  }) => ForumScope(
    store: s,
    child: MaterialApp(
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: home,
    ),
  );
  test(
    'only the real author sees pending workflow, with no offline approval claims',
    () async {
      final own = store();
      await own.load();
      final p = own.addPost('候选正文', board: '校园');
      final c = own.addPost('本班正文', board: '本班级');
      final peer = store(member: 'peer');
      await peer.load();
      peer.posts.add(p);
      final outsider = store(member: 'other', clazz: 'other-class');
      await outsider.load();
      outsider.posts.add(p);
      expect(ownSubmissionStatus(own, p), '待送审 · 仅本机');
      expect(toTile(own, p).reviewStatus, '待送审 · 仅本机');
      expect(ownSubmissionStatus(peer, p), isNull);
      expect(detailAudience(peer, p), '仅本班');
      expect(await CdStore(peer).deletePost(p.id), isFalse);
      expect(detailAudience(outsider, p), isEmpty);
      expect(ownSubmissionStatus(own, c), isNull);
      now = now.add(const Duration(days: 3));
      await own.refreshCampusReviews();
      expect(own.inSchool(p), isFalse);
      expect(ownSubmissionStatus(own, p), '待送审 · 仅本机');
      own.flagForReview(p);
      expect(ownSubmissionStatus(own, p), '待人工复核 · 仅本机');
    },
  );
  testWidgets(
    'class default is concise; school choice discloses rules and saves only as class candidate',
    (t) async {
      final s = store(dwell: const Duration(minutes: 90));
      await s.load();
      await t.pumpWidget(screen(s, const ComposeScreen()));
      await t.pumpAndSettle();
      expect(find.text('本班'), findsOneWidget);
      expect(find.text('仅本机保存'), findsOneWidget);
      expect(find.text('发布规则'), findsNothing);
      expect(find.text('发布'), findsOneWidget);
      await t.tap(find.text('本班'));
      await t.pumpAndSettle();
      expect(find.text('发布范围'), findsOneWidget);
      await t.tap(find.text('申请全校'));
      await t.pumpAndSettle();
      expect(find.text('保存申请'), findsOneWidget);
      expect(find.text('审核未连接 · 仅本机保存'), findsOneWidget);
      expect(find.textContaining('班内评论均须通过审核'), findsNothing);
      await t.tap(find.text('发布规则'));
      await t.pumpAndSettle();
      expect(find.textContaining('90 分钟'), findsOneWidget);
      expect(find.textContaining('正文和班内评论均须通过审核'), findsOneWidget);
      expect(find.textContaining('班内评论不会随帖公开'), findsOneWidget);
      expect(find.textContaining('还需人工复核'), findsOneWidget);
      expect(find.textContaining('未连接审核服务'), findsOneWidget);
      await t.tap(find.text('知道了'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '天文小组');
      await t.pump();
      await t.tap(find.text('保存申请'));
      await t.pumpAndSettle();
      expect(s.feedFor('本班级').where((p) => p.body == '天文小组'), hasLength(1));
      expect(s.feedFor('全校').any((p) => p.body == '天文小组'), isFalse);
    },
  );
  testWidgets(
    'other classes see approved body but no comments, count, composer or false empty-thread prompt',
    (t) async {
      final owner = store(review: true);
      await owner.load();
      final p = owner.addPost('全校可读正文');
      final privateReply = owner.addReply(p, '原班隐私评论内容');
      now = now.add(const Duration(hours: 24));
      await owner.reviewIfDue(p);
      expect(owner.inSchool(p), isTrue);
      final outsider = store(member: 'other', clazz: 'other-class');
      await outsider.load();
      outsider.posts.add(p);
      outsider.replies.addAll(owner.replies);
      final outsiderCd = CdStore(outsider);
      final likesBefore = privateReply.likes;
      outsiderCd.toggleReplyLike(privateReply.id);
      expect(privateReply.likes, likesBefore);
      expect(await outsiderCd.deleteReply(privateReply.id), isFalse);
      expect(await outsiderCd.deletePost(p.id), isFalse);
      await t.pumpWidget(
        screen(outsider, PostDetailScreen(postId: p.id), dark: true),
      );
      await t.pumpAndSettle();
      expect(find.text('全校可读正文'), findsOneWidget);
      expect(find.text('全校'), findsOneWidget);
      expect(find.text('班内讨论仅原班可见'), findsOneWidget);
      expect(find.text('原班隐私评论内容'), findsNothing);
      expect(find.text('班内讨论'), findsNothing);
      expect(find.text('还没有回复'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.byTooltip('回复'), findsNothing);
      expect(find.byTooltip('全屏回复'), findsNothing);
      await t.tap(find.byTooltip('更多'));
      await t.pumpAndSettle();
      expect(find.text('删除帖子'), findsNothing);
      await t.tapAt(const Offset(12, 12));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      owner.flagForReview(p);
      outsider.notifyListeners();
      await t.pumpAndSettle();
      expect(find.text('全校可读正文'), findsNothing);
      expect(find.text('这条帖子已不存在'), findsOneWidget);
    },
  );
  testWidgets(
    'class detail has one scope and permitted actions; both themes remain legible and narrow accessible layout fits',
    (t) async {
      t.view.physicalSize = const Size(380, 760);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final s = store();
      await s.load();
      final p = s.addPost('本班的帖子', board: '本班级');
      s.addReply(p, '班内讨论测试');
      for (final dark in [false, true]) {
        await t.pumpWidget(
          screen(s, PostDetailScreen(postId: p.id), dark: dark, scale: 1.3),
        );
        await t.pumpAndSettle();
        expect(find.text('仅本班'), findsOneWidget);
        expect(find.text('班内讨论'), findsOneWidget);
        expect(find.text('班内讨论不会随帖公开'), findsNothing);
        expect(find.text('班内讨论测试'), findsOneWidget);
        expect(find.byTooltip('转发'), findsNothing);
        expect(find.byTooltip('分享'), findsNothing);
        expect(find.byTooltip('回复'), findsOneWidget);
        final expected = dark
            ? CampusPalette.dark.background
            : CampusPalette.light.background;
        expect(
          t.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
          expected,
        );
        expect(t.takeException(), isNull);
      }
    },
  );
}

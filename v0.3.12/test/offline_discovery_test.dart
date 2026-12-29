import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/pages/groups_bookmarks.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/x_theme.dart';

class _Memory implements DirectMessageStorage {
  String? raw;
  @override
  Future<String?> read(String account) async => raw;
  @override
  Future<void> write(String account, String json) async {
    raw = json;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<ForumStore> open(WidgetTester t, {bool narrow = false}) async {
    const channel = MethodChannel('discovery-test');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? '{}' : null,
    );
    addTearDown(() => m.setMockMethodCallHandler(channel, null));
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = narrow ? const Size(320, 720) : const Size(396, 860);
    addTearDown(t.view.reset);
    if (narrow) {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    }
    final store = ForumStore(channel: channel);
    addTearDown(store.dispose);
    await store.load();
    await t.pumpWidget(
      ForumApp(
        store: store,
        appearance: AppearanceController.memory(initialDark: narrow),
      ),
    );
    await t.pumpAndSettle();
    return store;
  }

  HomeShellState home(WidgetTester t) =>
      t.state<HomeShellState>(find.byType(HomeShell));
  NavigatorState nav(WidgetTester t) =>
      Navigator.of(t.element(find.byType(HomeShell)));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f.hitTestable().first);
    await t.pumpAndSettle();
  }

  Future<void> finish(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  testWidgets(
    'discovery matches handle, board and title together, excludes class posts from suggestions and results',
    (t) async {
      final s = await open(t);
      final private = s.addPost('明信片内容仅本班', board: '本班级');
      await s.lastSave;
      home(t).select(HomeShell.search);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('preview-s1')), findsOneWidget);
      await tap(t, find.byKey(const Key('search-live-field')));
      final field = find.byKey(const Key('search-editor'));
      await t.enterText(field, '明信片');
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey('preview-${private.id}')), findsNothing);
      await t.enterText(field, '社团  @FOCUS 明信片');
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('preview-s1')), findsOneWidget);
      await tap(t, find.text('搜索「社团  @FOCUS 明信片」'));
      expect(find.byKey(const Key('post-s1')), findsOneWidget);
      expect(find.byKey(Key('post-${private.id}')), findsNothing);
      await finish(t);
    },
  );

  testWidgets(
    'saved categories combine with text and reset without editing bookmarks',
    (t) async {
      final s = await open(t);
      for (final id in ['s1', 's2']) {
        s.toggleBookmark(s.postById(id)!);
      }
      await s.lastSave;
      home(t).select(HomeShell.bookmarks);
      await t.pumpAndSettle();
      await tap(t, find.text('图片'));
      expect(find.byKey(const Key('post-s1')), findsOneWidget);
      expect(find.byKey(const Key('post-s2')), findsNothing);
      await t.enterText(find.byKey(const Key('bookmark-filter')), '月亮');
      await t.pumpAndSettle();
      await tap(t, find.text('重置筛选'));
      expect(find.byKey(const Key('post-s2')), findsOneWidget);
      expect(s.bookmarks.length, 2);
      await finish(t);
    },
  );

  testWidgets('saved route sorts class posts by time or likes', (t) async {
    final s = await open(t);
    final post = s.addPost('刚刚发布', board: '本班级');
    s.toggleBookmark(s.postById('s1')!);
    s.toggleBookmark(post);
    await s.lastSave;
    nav(t).pushNamed(AppRoutes.bookmarks);
    await t.pumpAndSettle();
    final own = find.byKey(Key('post-${post.id}'));
    final seed = find.byKey(const Key('post-s1'));
    await tap(t, find.text('默认顺序'));
    await tap(
      t,
      find.ancestor(
        of: find.text('点赞最多'),
        matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
      ),
    );
    expect(t.getTopLeft(seed).dy, lessThan(t.getTopLeft(own).dy));
    await tap(t, find.text('点赞最多'));
    await tap(
      t,
      find.ancestor(
        of: find.text('最新发布'),
        matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
      ),
    );
    expect(t.getTopLeft(own).dy, lessThan(t.getTopLeft(seed).dy));
    await finish(t);
  });

  testWidgets(
    'local inbox filters drafts and pending, never exposes the message body through contact search',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(420, 820);
      addTearDown(t.view.reset);
      final direct = DirectMessageStore(
        account: 'rdfzer',
        peers: const [
          DirectPeer('orbit', '晚风与星轨'),
          DirectPeer('focus', '光影社'),
          DirectPeer('read', '爱读书'),
        ],
        storage: _Memory(),
        allowsContact: () => true,
      );
      addTearDown(direct.dispose);
      await direct.ensureLoaded();
      await direct.requestContact('orbit');
      expect((await direct.queueLocal('orbit', '不可检索的正文')).ok, true);
      expect((await direct.saveDraft('focus', '保密草稿')).ok, true);
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(),
          home: DirectMessagesPage(store: direct),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, find.text('草稿'));
      expect(find.text('光影社'), findsOneWidget);
      expect(find.text('晚风与星轨'), findsNothing);
      expect(find.text('保密草稿'), findsNothing);
      await tap(t, find.text('未发送'));
      expect(find.text('晚风与星轨'), findsOneWidget);
      expect(find.text('光影社'), findsNothing);
      await tap(t, find.text('联系人'));
      final field = find.byKey(const Key('direct-search'));
      await t.enterText(field, '不可检索的正文');
      await t.pumpAndSettle();
      expect(find.text('没有匹配的联系人'), findsOneWidget);
      await t.enterText(field, '@READ');
      await t.pumpAndSettle();
      expect(find.text('爱读书'), findsOneWidget);
      expect(find.text('光影社'), findsNothing);
      await finish(t);
    },
  );

  testWidgets(
    'directory searches metadata, grants access after joining and separates owned groups',
    (t) async {
      final s = await open(t);
      await s.createCommunity('天文观测小组');
      final navigator = nav(t);
      navigator.pushNamed(AppRoutes.groups);
      await t.pumpAndSettle();
      await tap(t, find.text('加入社群'));
      await t.enterText(find.byKey(const Key('community-search')), '摄影 影像');
      await t.pumpAndSettle();
      expect(find.text('阅读交流'), findsNothing);
      await tap(t, find.text('校园摄影'));
      expect(find.text('帖子'), findsNothing);
      await tap(t, find.text('加入社群'));
      expect(s.canReadGroupId('local-demo-photo-community'), isTrue);
      expect(find.text('帖子'), findsOneWidget);
      navigator.pop();
      await t.pumpAndSettle();
      navigator.pop();
      await t.pumpAndSettle();
      await tap(t, find.text('我创建的'));
      expect(find.text('天文观测小组'), findsOneWidget);
      expect(find.text('校园摄影'), findsNothing);
      await tap(t, find.text('我加入的'));
      expect(find.text('天文观测小组'), findsNothing);
      expect(find.text('校园摄影'), findsOneWidget);
      await finish(t);
    },
  );

  testWidgets(
    'dark 320dp, large text and reduced motion across discovery pages',
    (t) async {
      await open(t, narrow: true);
      home(t).select(HomeShell.search);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      home(t).select(HomeShell.bookmarks);
      await t.pumpAndSettle();
      await tap(t, find.text('图片'));
      expect(t.takeException(), isNull);
      nav(t).pushNamed(AppRoutes.groups);
      await t.pumpAndSettle();
      expect(find.byType(GroupsPage), findsOneWidget);
      await tap(t, find.text('校园摄影'));
      expect(find.byType(GroupPage), findsOneWidget);
      await finish(t);
    },
  );
}

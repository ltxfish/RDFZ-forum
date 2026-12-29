import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/main.dart' as app;
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/compose_portal.dart';
import 'package:tweaxy/widgets/x_bottom_nav.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const local = MethodChannel('campus.local');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  String data = '{}';
  Map<String, Object?> preferences = {};
  setUp(() {
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (_) async => null,
    );
    data = '{}';
    preferences = {'welcomeDone': false};
    messenger.setMockMethodCallHandler(local, (call) async {
      switch (call.method) {
        case 'read':
          return data;
        case 'save':
          data = call.arguments as String;
          break;
        case 'readAppearance':
          return preferences;
        case 'writeAppearance':
          preferences = Map<String, Object?>.from(call.arguments as Map);
          break;
      }
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(local, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Finder key(String value) => find.byKey(Key(value));
  late ForumStore store;
  Future<HomeShellState> ready(WidgetTester t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(396, 855);
    addTearDown(t.view.reset);
    store = ForumStore();
    addTearDown(store.dispose);
    await store.load();
    await t.pumpWidget(
      app.ForumApp(store: store, appearance: AppearanceController.memory()),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    return t.state<HomeShellState>(find.byType(HomeShell));
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  testWidgets(
    'production entry requires local login even with an existing preference',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(396, 855);
      addTearDown(t.view.reset);
      preferences['welcomeDone'] = true;
      await app.main();
      await t.pump();
      await t.pumpAndSettle();
      expect(find.byType(HomeShell), findsNothing);
      expect(key('local-login'), findsOneWidget);
      await t.tap(key('local-login'));
      await t.pumpAndSettle();
      expect(find.byType(HomeShell), findsOneWidget);
      expect(preferences['welcomeDone'], true);
      expect(ForumStore.instance.loaded, true);
      expect(ForumStore.instance.posts, isNotEmpty);
      await close(t);
    },
  );

  testWidgets(
    'offline login validates, retains a written nickname and returns after leaving',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 600);
      addTearDown(t.view.reset);
      final disk = ForumStore();
      addTearDown(disk.dispose);
      await disk.load();
      final appearance = AppearanceController.memory()..prepareOfflineLogin();
      addTearDown(appearance.dispose);
      await t.pumpWidget(
        app.ForumApp(store: disk, appearance: appearance, nativeLaunch: true),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('清空昵称'));
      await t.pumpAndSettle();
      await t.tap(key('local-login'));
      await t.pumpAndSettle();
      expect(find.text('请输入昵称'), findsOneWidget);
      await t.enterText(key('local-nickname'), '晚风');
      await t.tap(key('local-login'));
      await t.pumpAndSettle();
      expect(find.text('登录成功'), findsNothing); // live Home confirms success
      expect(disk.me.name, '晚风');
      expect(find.byType(HomeShell), findsOneWidget);
      appearance.leaveLocalExperience();
      await t.pumpAndSettle();
      expect(find.text('晚风'), findsOneWidget);
      expect(find.byType(HomeShell), findsNothing);
      await close(t);
    },
  );

  testWidgets(
    'dock reselect moves focus, topic overflow and author links have destinations',
    (t) async {
      final home = await ready(t);
      final p = store.postById('s1')!;
      store.toggleBookmark(p);
      await store.lastSave;
      Future<void> slot(int i) async {
        final r = t.getRect(key('forum-dock'));
        await t.tapAt(Offset(r.left + r.width * (i + .5) / 5, r.center.dy));
        await t.pumpAndSettle();
      }

      await slot(1);
      await t.tap(find.byTooltip('更多选项 · 全校').hitTestable());
      await t.pumpAndSettle();
      expect(find.text('复制名称'), findsOneWidget);
      await t.tap(find.text('搜索相关帖子'));
      await t.pumpAndSettle();
      expect(find.text('最新'), findsOneWidget);
      await slot(1);
      expect(
        t
            .widget<EditableText>(find.byType(EditableText).hitTestable().first)
            .focusNode
            .hasFocus,
        true,
      );
      await slot(3);
      await slot(3);
      expect(
        t.widget<MotionTextField>(key('bookmark-filter')).focusNode.hasFocus,
        true,
      );
      await t.tap(
        find
            .byTooltip('${store.users[p.authorId]!.name}的主页')
            .hitTestable()
            .first,
      );
      await t.pumpAndSettle();
      expect(
        t.widget<XProfilePage>(find.byType(XProfilePage).last).userId,
        p.authorId,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      home.select(HomeShell.home);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
      await t.pumpAndSettle();
      await t.tap(find.text('正在关注').hitTestable().last);
      await t.pumpAndSettle();
      expect(find.text('关注同学后，就能在这里看到他们的公开动态。'), findsOneWidget);
      await close(t);
    },
  );

  testWidgets(
    'composer follows full Pinyin input and rejects unconfirmed sends, then commits exactly once',
    (t) async {
      await ready(t);
      final n = store.posts.length;
      await t.tap(key('nav-compose'));
      await t.pumpAndSettle();
      final field = find.byType(MotionTextField).hitTestable().last;
      final motion = t.state<MotionTextFieldState>(field);
      void input(String text, bool composing) {
        t.testTextInput.updateEditingValue(
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
            composing: composing
                ? TextRange(start: 0, end: text.length)
                : TextRange.empty,
          ),
        );
      }

      input('chuntian', true);
      await t.pumpAndSettle();
      await t.tap(find.text('发布'));
      await t.pumpAndSettle();
      expect(store.posts.length, n);
      expect(find.text('请先确认输入法选词'), findsOneWidget);
      final start = motion.paintedCaretRect!.left;
      input('春天', false);
      await t.pump();
      expect(motion.isCaretMoving, isTrue);
      await t.pump(const Duration(milliseconds: 54));
      final middle = motion.paintedCaretRect!.left;
      await t.pump(const Duration(milliseconds: 130));
      expect(middle, inExclusiveRange(motion.paintedCaretRect!.left, start));
      await t.tap(find.text('发布'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('发布成功'), findsOneWidget);
      expect(t.getCenter(key('send-outcome-card')).dy, lessThan(110));
      await t.pumpAndSettle();
      expect(store.posts.length, n + 1);
      expect(store.posts.where((p) => p.body == '春天'), hasLength(1));
      await close(t);
    },
  );

  testWidgets(
    'dock preview follows a drag and releases from its painted point',
    (t) async {
      final home = await ready(t);
      final bar = key('forum-dock');
      final r = t.getRect(bar);
      Offset slot(double i) =>
          Offset(r.left + (i + .5) * r.width / 5, r.center.dy);
      double pos() =>
          (t.widget<CustomPaint>(bar).painter as DockSelectionPainter).position;
      final finger = await t.startGesture(slot(0));
      await finger.moveTo(slot(1.15));
      await t.pump();
      await finger.moveTo(slot(2.8));
      await t.pump();
      expect(pos(), closeTo(2.8, .02));
      expect(home.index, HomeShell.home);
      await finger.up();
      await t.pump();
      expect(home.index, HomeShell.bookmarks);
      expect(pos(), closeTo(2.8, .02));
      await t.pumpAndSettle();
      expect(pos(), 3);
      await t.dragFrom(slot(3), slot(2) - slot(3));
      await t.pumpAndSettle();
      expect(home.index, HomeShell.bookmarks);
      expect(find.byType(ComposePortal), findsNothing);
      home.select(HomeShell.profile);
      await t.pump();
      await t.pump(const Duration(milliseconds: 65));
      final mid = pos();
      expect(mid, inExclusiveRange(3.0, 4.0));
      home.select(HomeShell.home);
      await t.pump();
      expect(pos(), closeTo(mid, .001));
      await t.pumpAndSettle();
      expect(pos(), 0);
      await close(t);
    },
  );

  testWidgets(
    'composer opens from the real plus, stays editable and retracts',
    (t) async {
      await ready(t);
      final origin = t.getCenter(key('nav-compose'));
      await t.tap(key('nav-compose'));
      await t.pump();
      await t.pump();
      final clip = find.byKey(
        const Key('compose-aperture'),
        skipOffstage: false,
      );
      RRect shape() =>
          t.widget<ClipRRect>(clip).clipper!.getClip(t.getSize(clip));
      expect(shape().outerRect.center, origin);
      await t.pump(const Duration(milliseconds: 70));
      expect(shape().height, inExclusiveRange(32.0, 855.0));
      await t.pumpAndSettle();
      expect(shape().height, 855);
      await t.tap(find.byTooltip('取消'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(shape().height, inExclusiveRange(32.0, 855.0));
      await t.pumpAndSettle();
      expect(clip, findsNothing);
      await close(t);
    },
  );

  testWidgets(
    'offline post, reply, bookmark survive reload and filter with undo',
    (t) async {
      final home = await ready(t);
      final s = store;
      expect(await s.publishPost('周末 Star 星图', board: '本班级'), true);
      final post = s.posts.singleWhere((p) => p.body.contains('星图'));
      expect(await s.publishReply(post.id, '一起去！'), true);
      s.toggleBookmark(post);
      s.toggleBookmark(s.postById('s1')!);
      await s.lastSave;
      await s.load();
      expect(s.repliesTo(s.postById(post.id)!).single.body, '一起去！');
      expect(s.bookmarks.length, 2);
      expect(s.search('星图'), isEmpty);
      home.select(HomeShell.bookmarks);
      await t.pumpAndSettle();
      final field = key('bookmark-filter');
      await t.enterText(field, '本班 star');
      await t.pumpAndSettle();
      expect(key('post-${post.id}'), findsOneWidget);
      expect(key('post-s1'), findsNothing);
      await t.enterText(field, 'zzzzz');
      await t.pumpAndSettle();
      expect(find.text('没有匹配的收藏'), findsOneWidget);
      await t.tap(find.byTooltip('清空搜索'));
      await t.pumpAndSettle();
      expect(key('post-s1'), findsOneWidget);
      await t.tap(key('bookmark-reaction').hitTestable().first);
      await t.pumpAndSettle();
      expect(s.bookmarks.length, 1);
      await t.tap(find.text('撤销'));
      await t.pumpAndSettle();
      expect(s.bookmarks.length, 2);
      await close(t);
    },
  );

  testWidgets(
    'appearance preview has independent navigation and persists presets',
    (t) async {
      final home = await ready(t);
      await t.tap(key('home-customize'));
      await t.pumpAndSettle();
      await t.tap(key('appearance-style-halo'));
      await t.pumpAndSettle();
      await t.tap(key('appearance-style-off'));
      await t.pumpAndSettle();
      final e = t.element(key('appearance-dock-preview'));
      expect(MediaQuery.disableAnimationsOf(e), true);
      expect(AppearanceScope.of(e).dock, DockStyle.halo);
      expect(home.index, HomeShell.home);
      await t.pageBack();
      await t.pumpAndSettle();
      home.select(HomeShell.profile);
      await t.pump();
      expect(
        (t.widget<CustomPaint>(key('forum-dock')).painter
                as DockSelectionPainter)
            .position,
        4,
      );
      await close(t);
    },
  );

  test(
    'native preference serialization restores and clears optional fields',
    () async {
      final a = AppearanceController();
      a.setMotion(MotionStyle.quick);
      a.setDock(DockStyle.line);
      await a.settled;
      final b = AppearanceController();
      await b.load();
      expect(b.motion, MotionStyle.quick);
      expect(b.dock, DockStyle.line);
      b.resetAppearance();
      await b.settled;
      await a.load();
      expect(a.motion, MotionStyle.vivid);
      expect(a.dock, DockStyle.capsule);
      a.dispose();
      b.dispose();
    },
  );
}

// Actual Flutter app + virtual-clock frame sampling, not physical device FPS.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'advanced_test_support.dart';

class _Harness {
  _Harness(this.store, this.appearance, this.boundary);
  final ForumStore store;
  final AppearanceController appearance;
  final GlobalKey boundary;
  static Future<_Harness> mount(
    WidgetTester t, {
    bool narrow = false,
    bool reduced = false,
    bool dark = false,
    bool pixels = false,
  }) async {
    advancedViewport(t, narrow: narrow, reduced: reduced);
    if (pixels) {
      final dir = Platform.environment['CJK_FONT_DIR'];
      final sdk = Platform.environment['FLUTTER_ROOT'];
      if (dir == null || sdk == null)
        fail('Capture requires CJK_FONT_DIR and FLUTTER_ROOT');
      await t.runAsync(() async {
        final regular = ByteData.sublistView(
          File('$dir/NotoSansSC-Regular.otf').readAsBytesSync(),
        );
        final bold = ByteData.sublistView(
          File('$dir/NotoSansSC-Bold.otf').readAsBytesSync(),
        );
        for (final family in ['Roboto', 'FlutterTest']) {
          await (FontLoader(family)
                ..addFont(Future.value(regular))
                ..addFont(Future.value(bold)))
              .load();
        }
        final material = File(
          '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        );
        if (material.existsSync()) {
          await (FontLoader('MaterialIcons')..addFont(
                Future.value(ByteData.sublistView(material.readAsBytesSync())),
              ))
              .load();
        }
      });
    }
    const c = MethodChannel('campus.local');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
      c,
      (call) async => call.method == 'read' ? '{}' : null,
    );
    addTearDown(() => m.setMockMethodCallHandler(c, null));
    final store = ForumStore();
    final a = AppearanceController.memory(
      initialDark: dark,
      welcomePending: false,
    );
    await t.runAsync(store.load);
    final k = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: k,
        child: ForumApp(store: store, appearance: a),
      ),
    );
    await qaSettle(t);
    for (final e in find.byType(Image).evaluate()) {
      await t.runAsync(() => precacheImage((e.widget as Image).image, e));
    }
    await t.pump();
    return _Harness(store, a, k);
  }

  Future<void> dispose(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    appearance.dispose();
    store.dispose();
  }
}

class _Recorder {
  _Recorder(this.t, this.root) : dir = _open();
  static Directory? _open() {
    final path = Platform.environment['V4_SHELL_FILM_DIR'];
    if (path == null) return null;
    return Directory(path)..createSync(recursive: true);
  }

  final WidgetTester t;
  final GlobalKey root;
  final Directory? dir;
  final frames = <String>[];
  int n = 0;
  Future<void> shot([int hold = 1]) async {
    if (dir == null) return;
    if (Platform.environment['V4_SHELL_STILLS_ONLY'] == '1' && hold == 1)
      return;
    final rb =
        root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final name = 'frame-' + (n++).toString().padLeft(4, '0') + '.png';
    await t.runAsync(() async {
      final im = await rb.toImage(pixelRatio: 1.25);
      try {
        final b = (await im.toByteData(format: ui.ImageByteFormat.png))!;
        File(dir!.path + '/' + name).writeAsBytesSync(
          b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes),
        );
      } finally {
        im.dispose();
      }
    });
    for (var i = 0; i < hold; i++) frames.add(name);
    File(dir!.path + '/frames.txt').writeAsStringSync(frames.join('\n') + '\n');
  }

  Future<void> steps([int count = 1]) async {
    for (var i = 0; i < count; i++) {
      await t.pump(const Duration(microseconds: 41667));
      await shot();
    }
    expect(t.takeException(), isNull);
  }
}

Finder nav(String label) => qaSemanticButton(label).last;
Finder field() =>
    find.byKey(const Key('search-live-field')).hitTestable().first;
Finder editor() => find
    .descendant(
      of: find.byKey(const Key('search-editor')),
      matching: find.byType(TextField),
    )
    .hitTestable();
ShellNavMotion navState(WidgetTester t) =>
    t.widget<ShellNavMotion>(find.byType(ShellNavMotion));

void main() {
  testWidgets(
    'actual shell: drag ink, retarget nav, search geometry/IME/history, profile restore, switch and drawer',
    (t) async {
      final capture = Platform.environment['V4_SHELL_FILM_DIR'] != null;
      final h = await _Harness.mount(t, pixels: capture);
      final r = _Recorder(t, h.boundary);
      await r.shot(14);
      final tab = t
          .widget<XHomeTabBar>(find.byType(XHomeTabBar).hitTestable().first)
          .controller!;
      final initial = tab.index;
      final ink = find.byKey(const Key('home-channel-indicator')).first;
      final start = t.getRect(ink);
      final view = find.byType(TabBarView).hitTestable().first;
      final finger = await t.startGesture(t.getCenter(view));
      for (var i = 0; i < 7; i++) {
        await finger.moveBy(const Offset(-18, 0));
        await r.steps();
      }
      expect(
        tab.animation!.value,
        inExclusiveRange(initial.toDouble(), initial + 1.0),
      );
      expect(t.getRect(ink).center.dx, greaterThan(start.center.dx));
      expect(t.getRect(ink).width, greaterThan(start.width));
      for (var i = 0; i < 7; i++) {
        await finger.moveBy(const Offset(18, 0));
        await r.steps();
      }
      // Let release velocity decay so this exercises a genuine cancelled drag,
      // not an intentional fling into the preceding channel.
      await t.pump(const Duration(milliseconds: 180));
      await r.shot(4);
      await finger.up();
      await r.steps(5);
      await qaSettle(t);
      expect(tab.index, initial);
      expect(t.getRect(ink).center.dx, closeTo(start.center.dx, 1));
      debugPrint('V4_SHELL: home drag and reversal verified');
      await t.tap(find.text('全校').hitTestable().first);
      await r.steps(7);
      await qaSettle(t);
      await r.shot(10);

      await t.tap(nav('搜索'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 38));
      await r.shot();
      final moving = navState(t),
          weights = List.generate(4, navState(t).weight);
      expect(moving.selected, HomeShell.search);
      expect(weights[0], inExclusiveRange(0, 1));
      expect(weights[1], inExclusiveRange(0, 1));
      final search = t.state(find.byType(XSearchPage));
      await t.tap(nav('我的'));
      await t.pump();
      final redirected = navState(t);
      for (var i = 0; i < 4; i++)
        expect(redirected.weight(i), closeTo(weights[i], .03));
      await r.steps(6);
      await qaSettle(t);
      expect(navState(t).weight(HomeShell.profile), 1);
      await t.tap(nav('搜索'));
      await r.steps(6);
      await qaSettle(t);
      expect(t.state(find.byType(XSearchPage)), same(search));
      debugPrint('V4_SHELL: root bar retarget and page identity verified');
      await r.shot(8);

      final closed = t.getRect(field());
      await t.tap(field());
      await t.pump();
      expect(t.getRect(field()).width, closeTo(closed.width, 1));
      await r.shot();
      await t.pump(const Duration(milliseconds: 64));
      await r.shot();
      expect(
        t.getRect(field()).width,
        inExclusiveRange(closed.width + 2, closed.width + 36),
      );
      await r.steps(5);
      await qaSettle(t);
      expect(t.getRect(field()).width, closeTo(closed.width + 36, 1));
      expect(t.widget<TextField>(editor()).focusNode!.hasFocus, isTrue);
      // Inject only actual window metrics; do not fake an Android keyboard image.
      // Capture excludes these temporary blank lower-screen test-engine surfaces.
      t.view.viewInsets = const FakeViewPadding(bottom: 30);
      await t.pump();
      expect(navState(t).keyboardInset, 15);
      t.view.viewInsets = const FakeViewPadding(bottom: 440);
      await t.pump();
      expect(navState(t).keyboardInset, 220);
      expect(qaSemanticButton('首页'), findsNothing);
      debugPrint('V4_SHELL: field geometry and actual inset dispatch verified');
      t.view.viewInsets = const FakeViewPadding();
      await t.pump();
      await t.enterText(editor(), '月');
      await r.steps(3);
      await t.enterText(editor(), '月亮');
      await r.steps(3);
      await t.testTextInput.receiveAction(TextInputAction.search);
      await r.steps(7);
      await qaSettle(t);
      expect(find.textContaining('月亮特别亮').hitTestable(), findsWidgets);
      await r.shot(10);
      await t.tap(find.text('最新').hitTestable().first);
      await r.steps(6);
      await qaSettle(t);
      await t.tap(field());
      await qaSettle(t);
      await t.enterText(editor(), '未提交草稿');
      await Navigator.of(t.element(find.byType(XSearchPage))).maybePop();
      await qaSettle(t);
      expect(navState(t).selected, HomeShell.search);
      debugPrint('V4_SHELL: single search-first root back verified');
      expect(find.text('月亮').hitTestable(), findsWidgets);
      expect(find.textContaining('月亮特别亮').hitTestable(), findsWidgets);

      await t.tap(qaSemanticButton('返回').first);
      await qaSettle(t);
      await t.tap(field());
      await qaSettle(t);
      final recent = find
          .byKey(const ValueKey('search-recent-月亮'))
          .hitTestable();
      expect(recent, findsOneWidget);
      await r.shot(8);
      final swipe = await t.startGesture(t.getCenter(recent));
      for (var i = 0; i < 10; i++) {
        await swipe.moveBy(const Offset(-34, 0));
        await r.steps();
      }
      await swipe.up();
      await r.steps(8);
      await qaSettle(t);
      expect(recent, findsNothing);
      expect(find.text('撤销'), findsOneWidget);
      await r.shot(8);
      await t.tap(find.text('撤销'));
      await qaSettle(t);
      expect(recent, findsOneWidget);
      debugPrint('V4_SHELL: search history dismissal and undo verified');
      await t.enterText(editor(), '光影社');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await qaSettle(t);
      final wasFollowing = h.store.isFollowing('focus');
      final beforeFollow = find
          .widgetWithText(TextButton, wasFollowing ? '已关注' : '关注')
          .hitTestable()
          .first;
      final followSize = t.getSize(beforeFollow);
      await t.tap(beforeFollow);
      await r.steps(5);
      await qaSettle(t);
      expect(h.store.isFollowing('focus'), !wasFollowing);
      final afterFollow = find
          .widgetWithText(TextButton, wasFollowing ? '关注' : '已关注')
          .hitTestable()
          .first;
      expect(t.getSize(afterFollow).width, closeTo(followSize.width, 1));
      await t.tap(afterFollow);
      await qaSettle(t);
      expect(h.store.isFollowing('focus'), wasFollowing);
      debugPrint(
        'V4_SHELL: stable-width follow and actual saved state verified',
      );
      await t.tap(qaSemanticButton('返回').first);
      await qaSettle(t);

      const localNotes = [
        '图书馆角落的光线很好，读书也安静。',
        '下周想把社团的照片整理成一本小册子。',
        '晚自习前把今天的想法都记了下来。',
        '操场旁边的银杏叶又落满一地。',
        '昨天借的书看了一半，准备周末读完。',
        '想和同班同学练习一会儿羽毛球。',
        '美术教室今天的窗外很好看。',
        '把物理笔记重新整理了一遍。',
        '今天尝试了一个新的摄影角度。',
        '校园广播的音乐节目挺有意思。',
        '放学前一起讨论了课上的一道题。',
        '给下次读书会准备了一段分享。',
        '午休时画了几张速写。',
        '周五想去看看社团展板。',
        '课间和朋友聊起最近读的书。',
        '今天终于把那个小项目做完了。',
        '下次活动想带上自己的笔记本。',
        '给这一周的校园生活留个纪念。',
      ];
      for (final note in localNotes) {
        h.store.addPost(note, board: '本班级');
      }
      await qaSettle(t);
      await t.tap(nav('我的'));
      await r.steps(6);
      await qaSettle(t);
      final profile = find.byType(XProfilePage);
      final scroll = find
          .descendant(of: profile, matching: find.byType(CustomScrollView))
          .first;
      final controller = t.widget<CustomScrollView>(scroll).controller!;
      // Jump only to establish a test reading position; user-facing capture
      // begins at the resulting position, not a fabricated scroll movie.
      controller.jumpTo(660);
      await qaSettle(t);
      final old = controller.offset;
      expect(old, greaterThan(500));
      final pInk = find.byKey(const Key('profile-tab-indicator'));
      final oldInk = t.getRect(pInk);
      await r.shot(10);
      await t.tap(find.text('回复').hitTestable().first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      await r.shot();
      expect(t.getRect(pInk).center.dx, greaterThan(oldInk.center.dx));
      await r.steps(6);
      await qaSettle(t);
      expect(find.text('还没有回复').hitTestable(), findsWidgets);
      await r.shot(10);
      await t.tap(find.text('帖子').hitTestable().first);
      await r.steps(7);
      await qaSettle(t);
      expect(controller.offset, closeTo(old, 1));
      debugPrint('V4_SHELL: personalized tab motion and offsets verified');
      await t.tap(qaSemanticButton('更多').first);
      await r.steps(9);
      await qaSettle(t);
      expect(find.byType(SettingsPrivacyPage), findsOneWidget);
      MediaPlaybackPreferences.loaded.value = true;
      MediaPlaybackPreferences.dataSaver.value = false;
      await t.pump();
      final saver = find.byKey(const Key('settings-data-saver'));
      expect(t.widget<SwitchListTile>(saver).value, isFalse);
      await r.shot(10);
      await t.tap(saver);
      await r.steps(8);
      await qaSettle(t);
      expect(t.widget<SwitchListTile>(saver).value, isTrue);
      await r.shot(10);
      MediaPlaybackPreferences.dataSaver.value = false;
      await Navigator.of(
        t.element(find.byType(SettingsPrivacyPage)),
      ).maybePop();
      await qaSettle(t);
      await t.tap(nav('首页'));
      await r.steps(6);
      await qaSettle(t);
      await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
      await r.steps(9);
      await qaSettle(t);
      expect(find.byType(Drawer), findsOneWidget);
      await r.shot(12);
      await t.tapAt(const Offset(382, 430));
      await r.steps(8);
      await qaSettle(t);
      await r.shot(10);
      expect(t.takeException(), isNull);
      await h.dispose(t);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
  testWidgets(
    '320dp 200% reduced motion keeps search reachable and nav snaps',
    (t) async {
      final h = await _Harness.mount(
        t,
        narrow: true,
        reduced: true,
        dark: true,
      );
      await t.tap(nav('搜索'));
      await t.pump();
      expect(navState(t).weight(HomeShell.search), 1);
      final closed = t.getRect(field());
      await t.tap(field());
      await t.pump();
      expect(t.getRect(field()).width, closeTo(closed.width + 36, 1));
      expect(editor(), findsOneWidget);
      await t.enterText(editor(), '天文');
      expect(t.takeException(), isNull);
      await h.dispose(t);
    },
  );
}

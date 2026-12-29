import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/widgets/visual/forum_color.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/forum_backdrop.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';

import '../tool/quality/advanced_test_support.dart'
    show advancedCjk, advancedShot;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('campus.local');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ForumStore store;
  late AppearanceController appearance;
  late Map<String, Object?> preferences;
  bool refuseSave = false;
  String? picked;
  final shots = Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null;
  late GlobalKey boundary;
  Finder key(String name) => find.byKey(Key(name));
  setUp(() async {
    picked = null;
    refuseSave = false;
    preferences = {};
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'read') return '{}';
      if (call.method == 'readAppearance') return preferences;
      if (call.method == 'pickBackdrop') return picked;
      if (call.method == 'writeAppearance')
        preferences = Map<String, Object?>.from(call.arguments as Map);
      if (call.method == 'save' && refuseSave)
        throw PlatformException(code: 'disk-full');
      return null;
    });

    boundary = GlobalKey();
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
  });
  Future<void> start(
    WidgetTester t, {
    bool login = false,
    bool small = false,
  }) async {
    appearance = AppearanceController(welcomePending: false);
    store = ForumStore(channel: channel);
    addTearDown(store.dispose);
    addTearDown(appearance.dispose);
    await store.load();
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = small ? const Size(320, 640) : const Size(396, 880);
    t.view.padding = const FakeViewPadding(top: 32, bottom: 14);
    t.view.viewPadding = const FakeViewPadding(top: 32, bottom: 14);
    addTearDown(t.view.reset);
    if (shots) await advancedCjk(t);
    if (login) appearance.prepareOfflineLogin();
    await t.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: ForumApp(
          store: store,
          appearance: appearance,
          nativeLaunch: login,
        ),
      ),
    );
    await t.pump();
    await t.pumpAndSettle();
  }

  Future<void> capture(WidgetTester t, String name) async {
    if (!shots) return;
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await t.pumpAndSettle();
    await advancedShot(t, boundary, name: name);
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.tap(finder);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  testWidgets(
    'settings first live anchor and persistent identity colours survive theme changes',
    (t) async {
      await start(t);
      final main = find.byType(HomeShell);
      await capture(t, 'feed7');
      final nav = Navigator.of(t.element(main));
      nav.pushNamed(AppRoutes.settings);
      await t.pump();
      await t.pump(const Duration(milliseconds: 160));
      final entry = key('appearance-custom-entry');
      // The existing route still moves horizontally. Settings no longer
      // imposes an independent fade/vertical stagger on commands that the
      // real live destination already exposes. Verify the first painted
      // route owns the same row geometry and no extra local animation.
      final liveBounds = t.getRect(entry);
      final liveElement = t.element(entry);
      final liveRoute = ModalRoute.of(liveElement)!;
      expect(liveRoute.isCurrent, isTrue);
      expect(liveRoute.animation!.value, lessThan(1));
      expect(entry.hitTestable(), findsOneWidget);
      var reachedLivePage = false;
      liveElement.visitAncestorElements((e) {
        final w = e.widget;
        if (w is ForumPageTurn) {
          expect(PageReturnMotion.pose(w.page, w.cover).visible, isTrue);
          reachedLivePage = true;
          return false;
        }
        if (w is FadeTransition) {
          expect(w.opacity.value, closeTo(1, .000001));
        }
        if (w is Opacity) {
          expect(w.opacity, closeTo(1, .000001));
        }
        if (w is SlideTransition) {
          expect(w.position.value, Offset.zero);
        }
        return true;
      });
      expect(reachedLivePage, isTrue);
      await t.pumpAndSettle();
      final settledBounds = t.getRect(entry);
      expect(t.element(entry), same(liveElement));
      expect(settledBounds.top, closeTo(liveBounds.top, .001));
      expect(settledBounds.width, closeTo(liveBounds.width, .001));
      expect(settledBounds.height, closeTo(liveBounds.height, .001));
      expect(find.byType(ForumAvatar), findsWidgets);
      await capture(t, 'settings7');
      final p = CampusPalette.of(t.element(entry));
      expect(ForumTone.author('@focus'), equals(ForumTone.author('focus')));
      expect(
        ForumTone.author('orbit').ink(p),
        isNot(ForumTone.author('focus').ink(p)),
      );
      appearance.setMode(CampusAppearanceMode.light);
      await t.pumpAndSettle();
      await capture(t, 'settingslight');
      nav.pop();
      await t.pumpAndSettle();
      appearance.setMotion(MotionStyle.off);
      await t.pumpAndSettle();
      nav.pushNamed(AppRoutes.settings);
      await t.pump();
      await t.pump();
      final fixed = t.getTopLeft(entry);
      await t.pumpAndSettle();
      expect(t.getTopLeft(entry), fixed);
      await end(t);
    },
  );

  testWidgets(
    'local results skip a short loader, show a long write and cancel a pending receipt',
    (t) async {
      await start(t);
      SendOutcomeHandle begin() => SendOutcomeHandle.begin(
        t.element(find.byType(HomeShell)),
        localReceipt: true,
        deferLocalLoader: true,
        message: '写入中',
        intent: SendOutcomeIntent.publish,
      )!;
      final fast = begin();
      await t.pump(const Duration(milliseconds: 70));
      expect(find.text('正在加载'), findsNothing);
      fast.succeed('已写入');
      await t.pump();
      expect(find.text('发布成功'), findsOneWidget);
      final cancelled = begin();
      await t.pump();
      cancelled.dismiss();
      await t.pump(const Duration(milliseconds: 160));
      expect(find.byType(SendOutcomeFeedback), findsNothing);
      final slow = begin();
      await t.pump();
      await t.pump(const Duration(milliseconds: 170));
      expect(find.text('正在加载'), findsOneWidget);
      slow.fail('写入失败');
      await t.pump();
      expect(
        t.widget<SendOutcomeFeedback>(find.byType(SendOutcomeFeedback)).phase,
        SendOutcomePhase.failure,
      );
      await t.pump(const Duration(milliseconds: 120));
      expect(find.text('发布失败'), findsOneWidget);
      slow.dismiss();
      await end(t);
    },
  );

  testWidgets(
    'post from profile lands first and result remains pinned through IME dismissal',
    (t) async {
      await start(t);
      store.addPost('上次发布的帖子');
      await t.pumpAndSettle();
      t.state<HomeShellState>(find.byType(HomeShell)).select(HomeShell.profile);
      await t.pumpAndSettle();
      await tap(t, key('nav-compose'));
      t.view.viewInsets = const FakeViewPadding(bottom: 310);
      t.view.padding = const FakeViewPadding(top: 32);
      await t.pumpAndSettle();
      await t.enterText(find.byType(EditableText).hitTestable().last, '操场上的月亮');
      await t.pumpAndSettle();
      await capture(t, 'composer7');
      await t.tap(find.text('发布'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      final receipt = key('send-outcome-card');
      expect(find.text('发布成功'), findsOneWidget);
      final y = t.getCenter(receipt).dy;
      expect(y, closeTo(72, 1));
      for (final height in [230.0, 105.0, 0.0]) {
        t.view.viewInsets = FakeViewPadding(bottom: height);
        await t.pump(const Duration(milliseconds: 40));
        expect(t.getCenter(receipt).dy, closeTo(y, 1));
      }
      await t.pumpAndSettle();
      expect(store.postsBy(ForumStore.meId).first.body, '操场上的月亮');
      expect(key('profile-latest-post'), findsOneWidget);
      expect(
        t.widget<XProfilePage>(find.byType(XProfilePage)).posts.first.text,
        '操场上的月亮',
      );
      await capture(t, 'published7');
      await end(t);
    },
  );

  testWidgets(
    'login uses the live mark, enters once and keeps the original profile',
    (t) async {
      await start(t, login: true);
      expect(key('login-campus-motion'), findsOneWidget);
      await capture(t, 'login');
      await t.tap(key('local-login'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 65));
      expect(key('local-nickname'), findsNothing);
      expect(key('home-login-entrance'), findsOneWidget);
      expect(find.byType(HomeShell), findsOneWidget);
      final dy = t.getTopLeft(find.byType(HomeShell)).dy;
      expect(dy, 0, reason: 'live content never waits for the brand handoff');
      expect(find.text('登录成功'), findsNothing);
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.byType(HomeShell)).dy, 0);
      await end(t);
    },
  );

  testWidgets(
    'theme, full page style, background, gallery cancellation and persisted strength',
    (t) async {
      await start(t);
      final original = t.element(find.byType(HomeShell));
      await tap(t, key('home-customize'));
      await tap(t, key('appearance-mode-light'));
      expect(appearance.mode, CampusAppearanceMode.light);
      await tap(t, key('appearance-style-halo'));
      expect(CampusPalette.of(t.element(key('appearance-preview'))).soft, true);
      await capture(t, 'style');
      await tap(t, key('appearance-background'));
      await tap(t, key('background-campus'));
      await capture(t, 'background');
      await tap(t, key('background-photo'));
      expect(appearance.background, ForumBackground.campus);
      await tap(t, key('background-mist'));
      final slider = key('background-strength');
      await t.tapAt(t.getCenter(slider) + const Offset(80, 0));
      await t.pumpAndSettle();
      expect(appearance.strength, greaterThan(55));
      await t.pageBack();
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      expect(t.element(find.byType(HomeShell)), same(original));
      final palette = CampusPalette.of(original);
      expect(palette.background, isNot(Colors.white));
      expect(palette.canvas, Colors.transparent);
      expect(
        find.byWidgetPredicate(
          (w) => w is ForumBackdrop && w.kind == ForumBackground.mist,
        ),
        findsWidgets,
      );
      await capture(t, 'home');
      final pixels = await advancedShot(t, boundary);
      expect(
        pixels.at(const Offset(3, 156)),
        isNot(pixels.at(const Offset(3, 704))),
        reason:
            'The finished launch cover must not hide the gradient behind the feed.',
      );
      await appearance.settled;
      final fresh = AppearanceController();
      await fresh.load();
      expect(fresh.strength, appearance.strength);
      expect(fresh.dock, DockStyle.halo);
      expect(fresh.background, ForumBackground.mist);
      expect(fresh.mode, CampusAppearanceMode.light);
      fresh.dispose();
      await end(t);
    },
  );

  testWidgets(
    'background chooser remains usable at 320 dp and enlarged system text',
    (t) async {
      await start(t, small: true);
      await tap(t, key('home-customize'));
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      await tap(t, key('appearance-background'));
      await t.ensureVisible(key('background-mist'));
      await tap(t, key('background-mist'));
      await t.ensureVisible(key('background-strength'));
      await t.pumpAndSettle();
      expect(key('background-strength').hitTestable(), findsOneWidget);
      await end(t);
    },
  );

  testWidgets(
    'reply grows up, keeps its keyboard and removes the success row, on sheet and detail',
    (t) async {
      await start(t);
      for (final sheet in [true, false]) {
        PostDetailScreen.open(
          t.element(find.byType(HomeShell)),
          's2',
          focusReply: sheet,
        );
        await t.pumpAndSettle();
        final field = key('discussion-input');
        final frame = key('discussion-input-outline');
        expect(field, findsOneWidget);
        await tap(t, field);
        final editable = find.descendant(
          of: field,
          matching: find.byType(EditableText),
        );
        final previous = t.element(editable);
        final rect = t.getRect(frame);
        expect(rect.height, greaterThanOrEqualTo(48));
        expect(
          t.getSize(find.byTooltip('保存回复')).shortestSide,
          greaterThanOrEqualTo(48),
        );
        expect(
          t.getSize(find.byTooltip('全屏回复')).shortestSide,
          greaterThanOrEqualTo(48),
        );
        await t.enterText(editable, '明天\n一起去');
        await t.pumpAndSettle();
        expect(t.getRect(frame).bottom, closeTo(rect.bottom, 1));
        expect(t.getRect(frame).height, greaterThan(rect.height + 10));
        expect(t.element(editable), same(previous));
        final value = sheet ? '你好' : '明天见';
        await t.enterText(editable, value);
        await t.pumpAndSettle();
        if (sheet) await capture(t, 'draft');
        await tap(t, find.byTooltip('保存回复'));
        await t.pump(const Duration(seconds: 3));
        await t.pumpAndSettle();
        expect(store.replies.where((r) => r.body == value), hasLength(1));
        expect(find.text('回复已保存在本机'), findsNothing);
        expect(t.getRect(frame).bottom, closeTo(rect.bottom, 1));
        final send = t.widget<SendFeedbackButton>(
          find.byType(SendFeedbackButton).hitTestable().first,
        );
        expect(send.phase, SendFeedbackPhase.ready);
        expect(t.widget<EditableText>(editable).controller.text, isEmpty);
        if (sheet) await capture(t, 'reply');
        Navigator.of(t.element(field)).pop();
        await t.pumpAndSettle();
      }
      await end(t);
    },
  );

  testWidgets(
    'IME preedit never submits and a failed write retains the editable draft',
    (t) async {
      await start(t, small: true);
      PostDetailScreen.open(
        t.element(find.byType(HomeShell)),
        's2',
        focusReply: true,
      );
      await t.pumpAndSettle();
      await tap(t, key('discussion-input'));
      t.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'nihao',
          selection: TextSelection.collapsed(offset: 5),
          composing: TextRange(start: 0, end: 5),
        ),
      );
      await t.pumpAndSettle();
      final send = find.byTooltip('保存回复');
      expect(
        t
            .widget<SendFeedbackButton>(
              find.byType(SendFeedbackButton).hitTestable().first,
            )
            .onPressed,
        isNull,
      );
      await t.enterText(find.byType(EditableText).hitTestable().first, '暂时不能丢');
      await t.pumpAndSettle();
      refuseSave = true;
      await tap(t, send);
      expect(find.text('回复保存失败，草稿已保留'), findsOneWidget);
      expect(find.text('暂时不能丢'), findsOneWidget);
      refuseSave = false;
      await tap(t, send);
      expect(store.replies.where((r) => r.body == '暂时不能丢'), hasLength(1));
      await end(t);
    },
  );

  testWidgets(
    'photo picker stores the private copy and removal restores the page',
    (t) async {
      await start(t);
      await tap(t, key('home-customize'));
      await tap(t, key('appearance-background'));
      picked = File('assets/campus.jpg').absolute.path;
      await tap(t, key('background-photo'));
      await appearance.settled;
      expect(appearance.photo, picked);
      expect(preferences['backdropPath'], picked);
      expect(appearance.background, ForumBackground.photo);
      await tap(t, find.text('移除背景照片'));
      await appearance.settled;
      expect(appearance.background, ForumBackground.plain);
      expect(preferences['backdropPath'], isNull);
      await end(t);
    },
  );

  testWidgets(
    'a 320 dp discussion clears the IME with large type and keeps focus',
    (t) async {
      await start(t, small: true);
      appearance.setDock(DockStyle.line);
      appearance.setBackground(ForumBackground.mist);
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      PostDetailScreen.open(
        t.element(find.byType(HomeShell)),
        's2',
        focusReply: true,
      );
      await t.pumpAndSettle();
      await tap(t, key('discussion-input'));
      t.view.viewInsets = const FakeViewPadding(bottom: 265);
      t.view.padding = const FakeViewPadding(top: 32);
      await t.pumpAndSettle();
      final frame = key('discussion-input-outline');
      final base = t.getRect(frame).bottom;
      expect(base, lessThanOrEqualTo(640 - 265));
      final editable = find.descendant(
        of: frame,
        matching: find.byType(EditableText),
      );
      await t.enterText(editable, '明天\n下午\n见');
      await t.pumpAndSettle();
      expect(t.getRect(frame).bottom, closeTo(base, 1));
      expect(t.widget<EditableText>(editable).focusNode.hasFocus, isTrue);
      await capture(t, 'large-reply');
      await end(t);
    },
  );

  testWidgets(
    'quick navigation uses a shorter route, reduced navigation remains stationary',
    (t) async {
      await start(t);
      appearance.setMotion(MotionStyle.quick);
      await t.pumpAndSettle();
      await t.tap(key('home-customize'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(
        ModalRoute.of(
          t.element(key('appearance-background')),
        )!.transitionDuration,
        const Duration(milliseconds: 190),
      );
      await t.pumpAndSettle();
      appearance.setMotion(MotionStyle.off);
      await t.pumpAndSettle();
      await tap(t, key('appearance-background'));
      expect(
        ModalRoute.of(t.element(key('background-mist')))!.transitionDuration,
        Duration.zero,
      );
      await end(t);
    },
  );

  test(
    'old preferences and removed files reset safely without erasing the chosen mode',
    () async {
      appearance = AppearanceController(welcomePending: false);
      addTearDown(appearance.dispose);
      preferences = {
        'dark': false,
        'backdrop': 'photo',
        'backdropStrength': -1,
      };
      await appearance.load();
      expect(appearance.mode, CampusAppearanceMode.light);
      expect(appearance.background, ForumBackground.plain);
      expect(appearance.strength, 55);
      appearance.usePhoto('/local/forum_backdrops/photo123.jpg');
      await appearance.settled;
      expect(preferences['backdrop'], 'photo');
      appearance.removePhoto();
      await appearance.settled;
      expect(preferences.containsKey('backdropPath'), isFalse);
      expect(appearance.background, ForumBackground.plain);
      expect(appearance.mode, CampusAppearanceMode.light);
    },
  );
}

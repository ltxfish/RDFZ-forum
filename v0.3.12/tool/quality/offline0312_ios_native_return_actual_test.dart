// Flutter's real iOS-target Cupertino edge recognizer and route paints.
// Run on the pinned Linux engine; not an Apple-device or OS gesture recording.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/pages/saved_posts.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

final candidate = Platform.environment['RDFZ_IOS_RETURN_STAGE'] != 'before';
const dt = Duration(microseconds: 16667);
Finder settings({bool offstage = false}) =>
    find.byType(SettingsPrivacyPage, skipOffstage: !offstage);
Finder appearance({bool offstage = false}) =>
    find.byType(AppearanceSettingsPage, skipOffstage: !offstage);
Finder row({bool offstage = false}) =>
    find.byKey(const Key('appearance-custom-entry'), skipOffstage: !offstage);
List<double> rects(Rect r) => [r.left, r.top, r.width, r.height];
void rectNear(Rect a, Rect b, [double tolerance = .06]) {
  for (var i = 0; i < 4; i++) {
    expect(rects(a)[i], closeTo(rects(b)[i], tolerance));
  }
}

void trace(WidgetTester t, String name, Object value) {
  final e = advancedCaptureDirectory(t);
  if (e == null) return;
  e.createSync(recursive: true);
  File('${e.path}/$name.json').writeAsStringSync(jsonEncode(value));
}

void iosViewport(
  WidgetTester t, {
  bool narrow = false,
  bool systemReduced = false,
}) {
  advancedViewport(t, narrow: narrow, reduced: systemReduced);
  // Representative notch + home-indicator layout; not device-golden claims.
  t.view.padding = const FakeViewPadding(top: 118, bottom: 68);
  t.view.viewPadding = const FakeViewPadding(top: 118, bottom: 68);
}

Future<void> enterSettings(WidgetTester t) async {
  await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
  await qaSettle(t);
  final drawer = find.byType(Drawer, skipOffstage: false);
  final entry = find.descendant(of: drawer, matching: find.text('设置'));
  if (entry.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      entry,
      160,
      scrollable: find
          .descendant(of: drawer, matching: find.byType(Scrollable))
          .first,
    );
  }
  await t.ensureVisible(entry);
  await qaSettle(t);
  expect(entry.hitTestable(), findsOneWidget);
  await t.tap(entry.hitTestable());
  await qaSettle(t);
  expect(settings(), findsOneWidget);
}

Future<TestGesture> beginEdge(WidgetTester t, double y, double travel) async {
  final g = await t.startGesture(Offset(2, y));
  await g.moveBy(const Offset(24, 0));
  await t.pump(dt);
  await g.moveBy(Offset(travel - 24, 0));
  await t.pump(dt);
  return g;
}

void main() {
  for (final spec in [
    (
      label: '396-light-vivid',
      narrow: false,
      off: false,
      quick: false,
      systemReduced: false,
    ),
    (
      label: '320-200-dark-off',
      narrow: true,
      off: true,
      quick: false,
      systemReduced: false,
    ),
    (
      label: '396-light-quick',
      narrow: false,
      off: false,
      quick: true,
      systemReduced: false,
    ),
    (
      label: '320-200-dark-system-reduced',
      narrow: true,
      off: false,
      quick: false,
      systemReduced: true,
    ),
  ]) {
    testWidgets(
      'actual iOS settings native pointer return ${spec.label}',
      (t) async {
        iosViewport(t, narrow: spec.narrow, systemReduced: spec.systemReduced);
        final reduced = spec.off || spec.systemReduced;
        await advancedCjk(t);
        final sem = t.ensureSemantics();
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const local = MethodChannel('campus.local');
        messenger.setMockMethodCallHandler(
          local,
          (c) async => c.method == 'read' ? '{}' : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(local, null));
        final store = ForumStore();
        await store.load();
        final ac =
            AppearanceController.memory(
              initialDark: spec.narrow,
              welcomePending: false,
            )..setMotion(
              spec.off
                  ? MotionStyle.off
                  : spec.quick
                  ? MotionStyle.quick
                  : MotionStyle.vivid,
            );
        final root = GlobalKey();
        final frames = <Map<String, Object?>>[];
        Future<void> capture(
          String name,
          ModalRoute<dynamic> route,
          ModalRoute<dynamic> parent,
        ) async {
          final child = appearance(offstage: true);
          final bg = settings(offstage: true);
          frames.add({
            'phase': name,
            'virtual_us': t.binding.clock.now().microsecondsSinceEpoch,
            'gesture': route.navigator?.userGestureInProgress,
            'route': route.animation?.value,
            'foreground': child.evaluate().isEmpty
                ? null
                : rects(t.getRect(child)),
            'background': bg.evaluate().isEmpty ? null : rects(t.getRect(bg)),
            'parentCurrent': parent.isCurrent,
          });
          await advancedShot(t, root, name: '${spec.label}-$name');
        }

        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: ac),
            ),
          );
          await qaSettle(t);
          await enterSettings(t);
          final source = t.element(settings());
          final parent = ModalRoute.of(source)!;
          final scrollFinder = find
              .descendant(of: settings(), matching: find.byType(Scrollable))
              .first;
          final scroll = t.state<ScrollableState>(scrollFinder).position;
          if (row().evaluate().isEmpty)
            await t.scrollUntilVisible(row(), 75, scrollable: scrollFinder);
          await t.ensureVisible(row());
          await qaSettle(t);
          final offset = scroll.pixels,
              rowRect = t.getRect(row()),
              initialParent = t.getRect(settings());
          await advancedShot(t, root, name: '${spec.label}-parent');
          await t.tap(row().hitTestable());
          await qaSettle(t);
          expect(appearance(), findsOneWidget);
          final child = t.element(appearance());
          final route = ModalRoute.of(child)!;
          expect(Theme.of(child).platform, TargetPlatform.iOS);
          expect(route.animation!.value, 1);
          expect(route.popGestureEnabled, isTrue);
          if (spec.quick) {
            expect(
              route.transitionDuration,
              Duration(milliseconds: candidate ? 190 : 500),
            );
            expect(
              route.reverseTransitionDuration,
              Duration(milliseconds: candidate ? 160 : 500),
            );
          }
          final initial = t.getRect(appearance());
          final y = initial.height * .48;
          await capture('initial', route, parent);
          final g = await beginEdge(t, y, initial.width * .32);
          expect(route.navigator!.userGestureInProgress, isTrue);
          expect(route.animation!.value, lessThan(.95));
          expect(parent.isCurrent, isFalse);
          expect(row(offstage: true).hitTestable(), findsNothing);
          final held = t.getRect(appearance(offstage: true));
          await capture('held', route, parent);
          if (reduced && candidate) {
            rectNear(held, initial);
            expect(route.reverseTransitionDuration, Duration.zero);
            expect(route.transitionDuration, Duration.zero);
          } else {
            expect(held.left, greaterThan(initial.left + initial.width * .17));
            expect(held.width, closeTo(initial.width, .05));
            expect(held.height, closeTo(initial.height, .05));
          }
          if (!reduced) {
            // The real parent's previously visible controls cannot acquire
            // input or accessibility while the genuine SDK swipe is held.
            expect(
              t.semantics.simulatedAccessibilityTraversal().where(
                (n) => n.label.contains('你的账号'),
              ),
              isEmpty,
            );
            await g.moveBy(Offset(-initial.width * .16, 0));
            await t.pump(dt);
            expect(t.getRect(appearance()).left, lessThan(held.left));
            await capture('reversed', route, parent);
          }
          await g.cancel();
          await t.pump();
          await capture('cancel-000', route, parent);
          for (var i = 1; i <= 24; i++) {
            await t.pump(dt);
            await capture(
              'cancel-${i.toString().padLeft(3, '0')}',
              route,
              parent,
            );
          }
          await qaSettle(t);
          expect(t.element(appearance()), same(child));
          rectNear(t.getRect(appearance()), initial);
          expect(route.isCurrent, isTrue);
          expect(route.navigator!.userGestureInProgress, isFalse);
          final commit = await beginEdge(t, y, initial.width * .76);
          final last = t.getRect(appearance());
          expect(route.animation!.value, lessThan(.5));
          await t.pump(const Duration(milliseconds: 100));
          await capture('commit-held', route, parent);
          await commit.up();
          await t.pump();
          if (reduced && candidate) {
            expect(parent.isCurrent, isTrue);
            expect(
              row().hitTestable(),
              findsOneWidget,
              reason:
                  'reduced real native commit restores input in its first paint',
            );
          }
          if (!reduced) rectNear(t.getRect(appearance(offstage: true)), last);
          await capture('commit-000', route, parent);
          for (var i = 1; i <= 24; i++) {
            await t.pump(dt);
            await capture(
              'commit-${i.toString().padLeft(3, '0')}',
              route,
              parent,
            );
          }
          await qaSettle(t);
          expect(t.element(settings()), same(source));
          expect(parent.isCurrent, isTrue);
          expect(scroll.pixels, offset);
          rectNear(t.getRect(row()), rowRect);
          rectNear(t.getRect(settings()), initialParent);
          expect(row().hitTestable(), findsOneWidget);
          expect(appearance(offstage: true), findsNothing);
          // Existing wallpaper customization is part of the same iOS route
          // contract. The actual app page body carries the selected paper,
          // not merely the small in-settings background preview.
          if (spec.label == '396-light-vivid') {
            await t.tap(row().hitTestable());
            await qaSettle(t);
            final actualPage = t.element(appearance());
            final list = find
                .descendant(of: appearance(), matching: find.byType(ListView))
                .first;
            final listRect = t.getRect(list);
            final plain = await advancedShot(
              t,
              root,
              name: 'ios-actual-plain-paper',
            );
            final backdrops = find
                .byKey(const Key('appearance-background'))
                .hitTestable();
            expect(backdrops, findsOneWidget);
            await t.tap(backdrops);
            await qaSettle(t);
            final mist = find.byKey(const Key('background-mist'));
            if (mist.evaluate().isEmpty) {
              final scroll = find.byType(Scrollable).hitTestable().last;
              await t.scrollUntilVisible(mist, 80, scrollable: scroll);
            }
            await t.ensureVisible(mist);
            await qaSettle(t);
            expect(mist.hitTestable(), findsOneWidget);
            await t.tap(mist.hitTestable());
            await qaSettle(t);
            expect(ac.background, ForumBackground.mist);
            await t.pageBack();
            await qaSettle(t);
            expect(t.element(appearance()), same(actualPage));
            rectNear(t.getRect(list), listRect);
            final actual = await advancedShot(
              t,
              root,
              name: 'ios-actual-mist-paper',
            );
            final palette = CampusPalette.of(t.element(appearance()));
            expect(palette.hasBackdrop, isTrue);
            // Actual list's 12dp horizontal padding supplies unoccluded paper
            // outside the demo and all text.
            final point = Offset(listRect.left + 5, listRect.top + 30);
            final paint = actual.at(point);
            final view = t.getRect(appearance());
            final vector = view.size.bottomRight(Offset.zero);
            final position = point - view.topLeft;
            final t0 =
                (position.dx * vector.dx + position.dy * vector.dy) /
                (vector.dx * vector.dx + vector.dy * vector.dy);
            final base = palette.background;
            final intensity = .18 * ac.strength / 100;
            final start = Color.lerp(
              base,
              palette.accentFill,
              intensity * 1.25,
            )!;
            final last = Color.lerp(
              base,
              const Color(0xff7760ac),
              intensity * .92,
            )!;
            final expected = t0 < .46
                ? Color.lerp(start, base, t0 / .46)!
                : Color.lerp(base, last, (t0 - .46) / .54)!;
            double difference(Color a, Color b) =>
                (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();
            final measured = difference(paint, expected);
            trace(t, 'ios-wallpaper-actual', {
              'plain': plain.at(point).toARGB32(),
              'mist': paint.toARGB32(),
              'gradient': expected.toARGB32(),
              'distance': measured,
              'point': [point.dx, point.dy],
            });
            if (candidate) {
              expect(
                measured,
                lessThan(.075),
                reason:
                    'true route paper follows actual mist, not a transparent or opaque black fallback',
              );
              expect(
                actual.changedIn(
                  plain,
                  Rect.fromLTWH(listRect.left + 3, listRect.top + 22, 6, 70),
                  threshold: 3,
                ),
                greaterThan(70),
              );
            } else {
              expect(
                measured,
                greaterThan(.075),
                reason: 'probe the suspected absent actual iOS route paper',
              );
            }
          }
          expect(t.takeException(), isNull);
          trace(t, '${spec.label}-ios-route-trace', frames);
        } finally {
          sem.dispose();
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          ac.dispose();
          store.dispose();
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }

  testWidgets(
    'actual iOS exposed saved underlay follows real authority without acquiring input',
    (t) async {
      iosViewport(t);
      await advancedCjk(t);
      final sem = t.ensureSemantics();
      const local = MethodChannel('campus.local');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        local,
        (c) async => c.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(local, null));
      final store = ForumStore();
      final ac = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      );
      await store.load();
      final group = store.discoverableCommunities.firstWhere(
        (g) => g.listed && !store.canReadGroupId(g.id),
      );
      expect(await store.joinCommunity(group.id), isTrue);
      for (final old in store.bookmarks.toList()) store.toggleBookmark(old);
      final secret = store.addPost(
        '权限更新测试，这段文字只在真实授权期间可读。第二行第三行检测预测边缘真正露出父页面时是否仍展示旧帖子。',
        groupId: group.id,
      );
      expect(store.toggleBookmark(secret), isTrue);
      await store.lastSave;
      final root = GlobalKey();
      final item = find.byKey(
        ValueKey('post-${secret.id}'),
        skipOffstage: false,
      );
      Iterable<RetainedForumScope> scopes() => t.widgetList<RetainedForumScope>(
        find.byType(RetainedForumScope, skipOffstage: false),
      );
      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(store: store, appearance: ac),
          ),
        );
        await qaSettle(t);
        final shell = t.state<HomeShellState>(find.byType(HomeShell));
        await t.tap(qaSemanticButton('收藏').last);
        await qaSettle(t);
        expect(shell.index, HomeShell.bookmarks);
        expect(item.hitTestable(), findsOneWidget);
        final old = t.element(item.hitTestable());
        final oldRect = t.getRect(item.hitTestable());
        final parent = ModalRoute.of(old)!;
        final body = find
            .descendant(
              of: item,
              matching: find.text(secret.body, findRichText: true),
            )
            .hitTestable();
        expect(body, findsOneWidget);
        await t.tap(body);
        await qaSettle(t);
        final details = find.byType(PostDetailScreen, skipOffstage: false);
        expect(details, findsOneWidget);
        final detail = t.element(details);
        final route = ModalRoute.of(detail)!;
        final original = t.getRect(details);
        final g = await beginEdge(
          t,
          original.height * .48,
          original.width * .43,
        );
        expect(route.navigator!.userGestureInProgress, isTrue);
        final held = t.getRect(details);
        expect(held.left, greaterThan(80));
        expect(parent.isCurrent, isFalse);
        expect(route.isCurrent, isTrue);
        expect(
          find.byType(SavedPostsPage, skipOffstage: false).hitTestable(),
          findsNothing,
        );
        expect(item.hitTestable(), findsNothing);
        expect(scopes().where((s) => s.active), isEmpty);
        expect(
          scopes().where((s) => s.observeCovered),
          hasLength(candidate ? 1 : 0),
        );
        final under = t.getRect(item);
        final before = await advancedShot(t, root, name: 'authority-held');
        expect(await store.leaveCommunity(group.id), isTrue);
        expect(store.postById(secret.id), isNull);
        await t.pump();
        rectNear(t.getRect(details), held);
        expect(find.text('这条帖子已不存在'), findsOneWidget);
        final after = await advancedShot(
          t,
          root,
          name: 'authority-revoked-first',
        );
        final exposed = under.intersect(
          Rect.fromLTRB(0, 0, held.left - 1, before.height.toDouble()),
        );
        expect(exposed.width, greaterThan(24));
        expect(exposed.height, greaterThan(24));
        final changed = before.changedIn(after, exposed);
        trace(t, 'ios-authority-trace', {
          'candidate': candidate,
          'held': rects(held),
          'parent': rects(under),
          'originalParent': rects(oldRect),
          'secretStillMounted': old.mounted,
          'visibleChangedPixels': changed,
        });
        if (candidate) {
          expect(old.mounted, isFalse);
          expect(item, findsNothing);
          expect(
            changed,
            greaterThan(30),
            reason:
                'actually exposed previous paint reflects first true authority revocation',
          );
        } else {
          // The baseline lacks the data-only exposed-surface observer.
          expect(old.mounted, isTrue);
          expect(item, findsOneWidget);
        }
        expect(scopes().where((s) => s.active), isEmpty);
        await g.cancel();
        await qaSettle(t);
        expect(t.element(details), same(detail));
        expect(route.isCurrent, isTrue);
        expect(scopes().where((s) => s.observeCovered), isEmpty);
        if (candidate) {
          final done = await beginEdge(
            t,
            original.height * .48,
            original.width * .76,
          );
          expect(route.animation!.value, lessThan(.5));
          await t.pump(const Duration(milliseconds: 100));
          await done.up();
          await t.pump();
          expect(parent.isCurrent, isTrue);
          expect(route.animation!.value, greaterThan(0));
          expect(
            scopes().where((s) => s.observeCovered),
            hasLength(1),
            reason:
                'visible previous root observes data through the real native commit tail',
          );
          expect(
            scopes().where((s) => s.active),
            isEmpty,
            reason:
                'no media/focus/input activation while foreground still paints',
          );
          expect(
            find.byType(SavedPostsPage, skipOffstage: false).hitTestable(),
            findsNothing,
          );
          await advancedShot(t, root, name: 'authority-native-commit-first');
        } else {
          await t.pageBack();
        }
        await qaSettle(t);
        expect(t.state<HomeShellState>(find.byType(HomeShell)), same(shell));
        expect(shell.index, HomeShell.bookmarks);
        expect(item, findsNothing);
        expect(scopes().where((s) => s.active), hasLength(1));
        expect(scopes().where((s) => s.observeCovered), isEmpty);
        await advancedShot(t, root, name: 'authority-returned');
        expect(t.takeException(), isNull);
      } finally {
        sem.dispose();
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        ac.dispose();
        store.dispose();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}

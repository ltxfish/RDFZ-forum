// Real 0.3.12 offline ForumApp routes and local seeded data. Direct 32ms/16ms
// Flutter engine frames, not a fabricated design mock or device benchmark.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/compose_portal.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/x_bottom_nav.dart';
import 'advanced_test_support.dart';

final baseline = Platform.environment['OFFLINE_SHELL_BEFORE'] == '1';
Finder dock() => find.byKey(const Key('forum-dock'));
Finder nav(String label) => qaSemanticButton(label).last;
Finder drawerItem(String label) =>
    find.descendant(of: find.byType(Drawer), matching: find.text(label));
Finder activeKey(int i) => find.byKey(ValueKey('shell-nav-ink-$i'));

Future<void> systemBack(WidgetTester t) async {
  // Actual platform route callback; no private method/animation commands.
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  await t.binding.handlePopRoute();
}

void main() {
  for (final narrow in baseline ? [false] : [false, true]) {
    testWidgets(
      'offline app dock finger, real drawer endpoint and Back ${narrow ? '320dp 200% reduced' : '396dp'} ${baseline ? 'before' : 'after'}',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        const channel = MethodChannel('campus.local');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final sem = t.ensureSemantics();
        final store = ForumStore();
        final appearance = AppearanceController.memory(
          initialDark: narrow,
          welcomePending: false,
        );
        final boundary = GlobalKey();
        await t.runAsync(store.load);
        final tag = narrow ? 'narrow-dark' : 'light';
        Future<AdvancedShot> shot(String name) =>
            advancedShot(t, boundary, name: '$tag-$name');
        bool liveDrawer() =>
            find.byType(Drawer, skipOffstage: false).evaluate().isNotEmpty;
        int activeCount() => t
            .widgetList<RetainedForumScope>(
              find.byType(RetainedForumScope, skipOffstage: false),
            )
            .where((w) => w.active)
            .length;
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          final home = t.state<HomeShellState>(find.byType(HomeShell));
          expect(home.index, HomeShell.home);
          expect(activeCount(), 1);
          Rect bar() => t.getRect(dock());
          Offset slot(double i) {
            final r = bar();
            return Offset(r.left + r.width * (i + .5) / 5, r.center.dy);
          }

          double pos() =>
              (t.widget<CustomPaint>(dock()).painter as DockSelectionPainter)
                  .position;
          List<double> weights() => List.generate(
            4,
            (i) =>
                (t.widget<CustomPaint>(activeKey(i)).painter
                        as ShellNavInkPainter)
                    .weight,
          );
          void sameWeights(List<double> a, List<double> b) {
            for (var i = 0; i < 4; i++) expect(b[i], closeTo(a[i], .002));
          }

          final bounds = bar();
          final resting = await shot('dock-000');
          final finger = await t.startGesture(slot(0));
          var frame = 1;
          for (final x in [0.65, 1.15, 1.62, 2.05, 2.45, 2.8]) {
            await finger.moveTo(slot(x));
            await t.pump(const Duration(milliseconds: 16));
            if (!narrow)
              await shot('dock-${(frame++).toString().padLeft(3, '0')}');
            expect(home.index, HomeShell.home);
            expect(activeCount(), 1);
            expect(t.widget<Semantics>(nav('首页')).properties.selected, isTrue);
          }
          expect(pos(), closeTo(2.8, .02));
          final held = await shot('dock-held');
          final preview = baseline ? null : weights();
          if (!baseline) {
            expect(preview![0], closeTo(0, .02));
            expect(preview[1], closeTo(.1, .02));
            expect(preview[2], closeTo(.9, .02));
            expect(preview[3], closeTo(0, .02));
            expect(preview.reduce((a, b) => a + b), closeTo(1, .002));
            // The selector and the actual icon repaint without moving the
            // target. Not a fake alternate navigation state.
            final glyphRect = t.getRect(activeKey(2));
            expect(resting.changedIn(held, glyphRect), greaterThan(4));
          }
          await finger.up();
          await t.pump();
          expect(home.index, HomeShell.bookmarks);
          if (!narrow) {
            expect(pos(), closeTo(2.8, .02));
            if (!baseline) sameWeights(preview!, weights());
          } else
            expect(pos(), 3);
          for (var i = 0; i < 11; i++) {
            await t.pump(const Duration(milliseconds: 32));
            if (!narrow)
              await shot('dock-release-${i.toString().padLeft(3, '0')}');
          }
          await qaSettle(t);
          expect(pos(), 3);
          expectSameRect(bounds, bar());
          final cancelled = await t.startGesture(slot(3));
          await cancelled.moveTo(slot(4));
          await t.pump(const Duration(milliseconds: 16));
          expect(pos(), closeTo(4, .02));
          final cancelWeights = baseline ? null : weights();
          await shot('cancel-held');
          await cancelled.cancel();
          await t.pump();
          if (!baseline) {
            expect(home.index, HomeShell.bookmarks);
            if (!narrow) {
              expect(pos(), closeTo(4, .02));
              sameWeights(cancelWeights!, weights());
            }
          } else {
            print('BASE_DOCK_CANCEL $tag selected=${home.index}');
          }
          await qaSettle(t);
          if (!baseline) {
            expect(home.index, HomeShell.bookmarks);
            expect(pos(), 3);
          }
          await shot('cancel-settled');
          if (home.index != HomeShell.bookmarks) {
            await t.tap(nav('收藏'));
            await qaSettle(t);
          }
          await t.dragFrom(slot(3), slot(2) - slot(3));
          await qaSettle(t);
          expect(home.index, HomeShell.bookmarks);
          expect(find.byType(ComposePortal), findsNothing);
          await t.tap(nav('首页'));
          await qaSettle(t);
          expect(home.index, HomeShell.home);
          print(
            'DOCK_CONTINUITY $tag held=2.8 committed=${HomeShell.bookmarks} preview=$preview',
          );
          Future<void> openMenu() async {
            await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
            await qaSettle(t);
            expect(liveDrawer(), isTrue);
            expect(activeCount(), 0);
          }

          Future<void> choose(
            String label, {
            bool verifyContact = false,
          }) async {
            final target = drawerItem(label);
            if (target.evaluate().isEmpty) {
              await t.scrollUntilVisible(
                target,
                160,
                scrollable: find
                    .descendant(
                      of: find.byType(Drawer),
                      matching: find.byType(Scrollable),
                    )
                    .first,
              );
            }
            await t.ensureVisible(target);
            await qaSettle(t);
            expect(target.hitTestable(), findsOneWidget);
            if (verifyContact && !baseline && !narrow) {
              final row = find
                  .ancestor(of: target, matching: find.byType(InkWell))
                  .first;
              final rect = t.getRect(row);
              final resting = await shot('drawer-contact-before');
              final finger = await t.startGesture(
                t.getCenter(target.hitTestable()),
              );
              await t.pump(const Duration(milliseconds: 16));
              final held = await shot('drawer-contact-first-16ms');
              expect(
                resting.changedIn(held, rect, threshold: 4),
                greaterThan(0),
              );
              await finger.up();
            } else {
              await t.tap(target.hitTestable());
            }
            await t.pump();
          }

          await openMenu();
          await shot('drawer-profile-000');
          await choose('个人主页', verifyContact: true);
          if (!baseline && !narrow) {
            expect(liveDrawer(), isTrue);
            expect(
              home.index,
              HomeShell.profile,
              reason:
                  'actual selection is immediate under native closing panel',
            );
            expect(find.byType(XProfilePage).hitTestable(), findsNothing);
            expect(activeCount(), 0);
          }
          var closed = -1,
              arrived = !baseline && home.index == HomeShell.profile ? 0 : -1;
          for (var i = 1; i <= 18; i++) {
            await t.pump(const Duration(milliseconds: 32));
            if (!narrow)
              await shot('drawer-profile-${i.toString().padLeft(3, '0')}');
            if (!liveDrawer() && closed < 0) closed = i;
            if (home.index == HomeShell.profile && arrived < 0) arrived = i;
            if (!baseline && liveDrawer()) {
              expect(home.index, HomeShell.profile);
              expect(activeCount(), 0);
              expect(find.byType(XProfilePage).hitTestable(), findsNothing);
              final m = t.widget<ShellNavMotion>(
                find.byType(ShellNavMotion).first,
              );
              expect(
                m.arrival.value,
                Offset.zero,
                reason: 'no second full page arrival underneath drawer',
              );
            }
          }
          await qaSettle(t);
          expect(closed, greaterThan(0));
          if (baseline) {
            expect(arrived, greaterThanOrEqualTo(1));
          } else {
            expect(arrived, 0);
            final m = t.widget<ShellNavMotion>(
              find.byType(ShellNavMotion).first,
            );
            expect(m.arrival.value, Offset.zero);
          }
          expect(find.byType(XProfilePage).hitTestable(), findsOneWidget);
          expect(home.index, HomeShell.profile);
          expect(activeCount(), 1);
          print('DRAWER_TAB $tag closed=$closed arrived=$arrived');
          await systemBack(t);
          await qaSettle(t);
          expect(home.index, HomeShell.home);
          // Cancel an actual queued menu selection while its native panel is
          // still painted; a second back must not leave or open another page.
          if (!baseline && !narrow) {
            // A newly selected retained destination is reversible until the
            // real closing panel is gone. Second Back restores original tab
            // and no hidden destination ever receives a live touch.
            await openMenu();
            await choose('个人主页');
            expect(home.index, HomeShell.profile);
            expect(liveDrawer(), isTrue);
            expect(activeCount(), 0);
            await systemBack(t);
            await qaSettle(t);
            expect(home.index, HomeShell.home);
            expect(liveDrawer(), isFalse);
            expect(find.byType(XProfilePage).hitTestable(), findsNothing);
            expect(activeCount(), 1);
            await openMenu();
            await choose('设置');
            expect(liveDrawer(), isTrue);
            expect(find.byType(SettingsPrivacyPage), findsNothing);
            await systemBack(t);
            await qaSettle(t);
            expect(liveDrawer(), isFalse);
            expect(find.byType(SettingsPrivacyPage), findsNothing);
            expect(home.index, HomeShell.home);
            expect(activeCount(), 1);
          }
          await openMenu();
          await shot('drawer-settings-000');
          await choose('设置');
          for (var i = 1; i <= 18; i++) {
            await t.pump(const Duration(milliseconds: 32));
            if (!narrow)
              await shot('drawer-settings-${i.toString().padLeft(3, '0')}');
            if (!baseline && liveDrawer())
              expect(
                find.byType(SettingsPrivacyPage, skipOffstage: false),
                findsNothing,
              );
          }
          await qaSettle(t);
          expect(
            find.byType(SettingsPrivacyPage).hitTestable(),
            findsOneWidget,
          );
          expect(activeCount(), 0);
          expect(liveDrawer(), isFalse);
          await systemBack(t);
          await qaSettle(t);
          expect(home.index, HomeShell.home);
          expect(activeCount(), 1);
          expect(find.byType(SettingsPrivacyPage), findsNothing);
          expect(t.takeException(), isNull);
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          sem.dispose();
          appearance.dispose();
          store.dispose();
        }
      },
    );
  }
}

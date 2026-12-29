// Actual production shell and real pointer taps, not widget-only mocks.
// A virtual 120Hz sampling clock is not a phone-performance benchmark.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/x_bottom_nav.dart';
import 'advanced_test_support.dart';

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'actual retained wrapper configurations and real route drawer activity $narrow',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: false);
        await advancedCjk(t);
        const channel = MethodChannel('offline0312.shell.aspects');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final store = ForumStore(channel: channel);
        await store.load();
        addTearDown(store.dispose);
        final a = AppearanceController.memory(
          initialDark: narrow,
          welcomePending: false,
        );
        addTearDown(a.dispose);
        final sem = t.ensureSemantics();
        try {
          final screen = GlobalKey();
          final prefix = narrow ? 'narrow' : 'ordinary';
          await t.pumpWidget(
            RepaintBoundary(
              key: screen,
              child: ForumApp(store: store, appearance: a),
            ),
          );
          await qaSettle(t);
          final shell = t.state<HomeShellState>(find.byType(HomeShell));
          const labels = ['首页', '搜索', '收藏', '我的'];
          final allTabs = find.byType(RetainedForumScope, skipOffstage: false);
          void activeExactly(int index) {
            expect(shell.index, index);
            expect(
              t.widgetList<RetainedForumScope>(allTabs).where((w) => w.active),
              hasLength(1),
            );
          }

          Future<void> go(int index) async {
            await t.tap(qaSemanticButton(labels[index]).last);
            // The authoritative selection changes in the pointer handler.
            expect(shell.index, index);
            await t.pump();
            activeExactly(index);
            await qaSettle(t);
          }

          for (final index in [1, 2, 3, 0]) {
            await go(index);
          }
          final search = find.byType(XSearchPage, skipOffstage: false).first;
          final profile = find.byType(XProfilePage, skipOffstage: false).first;
          final searchElement = t.element(search);
          final profileElement = t.element(profile);
          Finder retainedDock(int index) => find.byWidgetPredicate(
            (w) => w is XBottomNav && w.currentIndex == index,
            skipOffstage: false,
          );
          final dockElements = [
            for (int i = 0; i < 4; i++) t.element(retainedDock(i)),
          ];
          void retainedDockIdentity(int selected) {
            for (int i = 0; i < 4; i++) {
              expect(t.element(retainedDock(i)), same(dockElements[i]));
              if (i != selected)
                expect(retainedDock(i).hitTestable(), findsNothing);
            }
          }

          // Show that cached pages still receive the actual authoritative changes
          // when selected; never keep a stale private/permission projection.
          final post = store.postById('s2')!;
          final wasBookmarked = post.bookmarked;
          if (!wasBookmarked) store.toggleBookmark(post);
          await store.lastSave;
          await go(2);
          expect(find.textContaining('晚自习前的十分钟').hitTestable(), findsWidgets);
          await go(0);

          final oldHook = debugOnRebuildDirtyWidget;
          final phases = <String, Map<String, int>>{};
          String? phase;
          var otherDock = 0,
              otherArrival = 0,
              inactiveSearch = 0,
              hiddenScopeWrappers = 0;
          var from = 0, to = 0;
          debugOnRebuildDirtyWidget = (e, builtOnce) {
            oldHook?.call(e, builtOnce);
            if (phase == null) return;
            final w = e.widget;
            if (w is RetainedForumScope) {
              int? index;
              e.visitAncestorElements((ancestor) {
                final node = ancestor.widget;
                if (node is HeroMode && node.key is ValueKey<String>) {
                  final key = (node.key as ValueKey<String>).value;
                  if (key.startsWith('tab-')) {
                    index = int.tryParse(key.substring(4));
                    return false;
                  }
                }
                return true;
              });
              if (index != null && index != from && index != to)
                hiddenScopeWrappers++;
            }
            final String? type = switch (w) {
              XBottomNav() => 'dock:${w.currentIndex}',
              ShellContentArrival() => 'arrival:${w.index}',
              XSearchPage() => 'search-page',
              XProfilePage() => 'profile-page',
              _ => null,
            };
            if (type == null) return;
            phases
                .putIfAbsent(phase, () => <String, int>{})
                .update(type, (v) => v + 1, ifAbsent: () => 1);
            if (w is XBottomNav &&
                w.currentIndex != from &&
                w.currentIndex != to)
              otherDock++;
            if (w is ShellContentArrival && w.index != from && w.index != to)
              otherArrival++;
            if (w is XSearchPage &&
                from != HomeShell.search &&
                to != HomeShell.search)
              inactiveSearch++;
          };
          try {
            for (final (n, index) in [2, 3, 0, 1, 0, 3, 2, 0].indexed) {
              from = shell.index;
              to = index;
              phase = '$n:$from>$to';
              await t.tap(qaSemanticButton(labels[index]).last);
              expect(shell.index, index);
              await t.pump();
              activeExactly(index);
              retainedDockIdentity(index);
              for (int i = 0; i < 27; i++) {
                await t.pump(const Duration(microseconds: 8333));
                if (i == 3 || i == 13 || i == 25) {
                  await advancedShot(t, screen, name: '$prefix-tab-$n-$i');
                }
              }
              await qaSettle(t);
              phase = null;
            }
          } finally {
            debugOnRebuildDirtyWidget = oldHook;
          }
          expect(t.element(search), same(searchElement));
          expect(t.element(profile), same(profileElement));
          debugPrint(
            'SHELL ASPECTS $prefix hiddenDock=$otherDock hiddenArrival=$otherArrival hiddenSearch=$inactiveSearch hiddenScopeWrappers=$hiddenScopeWrappers phases=$phases',
          );
          {
            expect(
              otherDock,
              0,
              reason:
                  'unrelated retained dock does not rebuild from purely selected-destination changes',
            );
            expect(
              otherArrival,
              0,
              reason: 'unrelated retained arrival does not rebuild',
            );
            expect(
              inactiveSearch,
              0,
              reason:
                  'unrelated destination changes do not rebuild the retained search editor',
            );
          }
          if (Platform.environment['RDFZ_RETAINED_WRAPPER_CANDIDATE'] == '1') {
            expect(
              hiddenScopeWrappers,
              0,
              reason: 'same inactive wrapper is retained',
            );
          }
          // Real route and drawer gates must still deactivate the previous
          // destination while it is covered, then reactivate exactly once.
          await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
          await qaSettle(t);
          expect(find.byType(Drawer), findsOneWidget);
          expect(
            t.widgetList<RetainedForumScope>(allTabs).where((w) => w.active),
            isEmpty,
          );
          // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
          await t.binding.handlePopRoute();
          await qaSettle(t);
          expect(find.byType(Drawer), findsNothing);
          activeExactly(HomeShell.home);
          await t.tap(find.byKey(const Key('nav-compose')).hitTestable().first);
          await qaSettle(t);
          expect(find.byType(ComposeScreen), findsOneWidget);
          expect(
            t.widgetList<RetainedForumScope>(allTabs).where((w) => w.active),
            isEmpty,
          );
          await t.tap(find.byTooltip('取消').hitTestable().first);
          await qaSettle(t);
          expect(find.byType(ComposeScreen), findsNothing);
          activeExactly(HomeShell.home);
          await go(HomeShell.search);
          await t.tap(
            find.byKey(const Key('search-live-field')).hitTestable().first,
          );
          await qaSettle(t);
          final editor = find
              .descendant(
                of: find.byKey(const Key('search-editor')),
                matching: find.byType(EditableText),
              )
              .hitTestable()
              .first;
          await t.enterText(editor, '校园');
          await t.pump();
          final native = t.element(editor);
          t.view.viewInsets = const FakeViewPadding(bottom: 550);
          await t.pump();
          // Actual system Back first consumes the real IME, not the root tab.
          // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
          await t.binding.handlePopRoute();
          await t.pump();
          expect(shell.index, HomeShell.search);
          expect(t.element(editor), same(native));
          expect(t.widget<EditableText>(editor).controller.text, '校园');
          t.view.viewInsets = const FakeViewPadding();
          await t.pump();
          await qaSettle(t);
          await go(HomeShell.home);
          // Actual data mutation while a profile is hidden must be seen on reentry.
          expect(await store.updateLocalProfile('真实身份变更', '本机状态'), isTrue);
          await go(HomeShell.profile);
          expect(find.text('真实身份变更').hitTestable(), findsWidgets);
          expect(t.element(profile), same(profileElement));
          await advancedShot(t, screen, name: '$prefix-updated-profile');
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
          await qaSettle(t);
        } finally {
          sem.dispose();
        }
      },
    );
  }
}

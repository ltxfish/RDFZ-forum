// Render real offline ForumApp while the native drawer still exists.
// This is a synthetic on-device permission fixture, not a live school account.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/pages/saved_posts.dart';
import 'package:tweaxy/theme/appearance_controller.dart';

import 'advanced_test_support.dart';

void main() {
  testWidgets(
    'visible covered drawer destination immediately obeys real group leave, second Back restores origin',
    (t) async {
      advancedViewport(t);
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
      final store = ForumStore(clock: () => DateTime(2026, 12, 28, 7));
      final appearance = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      );
      final boundary = GlobalKey();
      late Post secret;
      late Group group;
      // Persistence futures and the mock channel stay in the same test
      // scheduler as the store; do not await a fake-zone tail from runAsync.
      await store.load();
      group = store.discoverableCommunities.firstWhere(
        (g) => g.listed && !store.canReadGroupId(g.id),
      );
      expect(await store.joinCommunity(group.id), isTrue);
      expect(store.ownsCommunity(group), isFalse);
      for (final old in store.bookmarks.toList()) {
        store.toggleBookmark(old);
      }
      secret = store.addPost(
        '权限撤销测试，只在当前社群真实授权期间可读。这段独特正文不会留在退出后的收藏中。',
        groupId: group.id,
      );
      expect(store.toggleBookmark(secret), isTrue);
      await store.lastSave;
      expect(store.canReadGroupId(group.id), isTrue);
      expect(store.bookmarks.map((p) => p.id), [secret.id]);
      final row = find.byKey(ValueKey('post-${secret.id}'));
      Finder drawer() => find.byType(Drawer, skipOffstage: false);
      Iterable<RetainedForumScope> scopes() => t.widgetList<RetainedForumScope>(
        find.byType(RetainedForumScope, skipOffstage: false),
      );
      Future<AdvancedShot> image(String name) =>
          advancedShot(t, boundary, name: name);
      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: ForumApp(store: store, appearance: appearance),
          ),
        );
        await qaSettle(t);
        final shell = t.state<HomeShellState>(find.byType(HomeShell));
        // Populate the genuine retained SavedPostsPage once, then leave it.
        await t.tap(qaSemanticButton('收藏').last);
        await qaSettle(t);
        expect(shell.index, HomeShell.bookmarks);
        expect(row.hitTestable(), findsOneWidget);
        expect(t.getRect(row).height, greaterThan(40));
        await t.tap(qaSemanticButton('首页').last);
        await qaSettle(t);
        expect(shell.index, HomeShell.home);
        expect(row.hitTestable(), findsNothing);
        await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
        await qaSettle(t);
        expect(drawer(), findsOneWidget);
        final target = find.descendant(
          of: drawer(),
          matching: find.text('我的收藏'),
        );
        await t.ensureVisible(target);
        await qaSettle(t);
        expect(target.hitTestable(), findsOneWidget);
        await t.tap(target.hitTestable());
        await t.pump();
        expect(shell.index, HomeShell.bookmarks);
        expect(drawer(), findsOneWidget);
        expect(row, findsOneWidget);
        expect(row.hitTestable(), findsNothing);
        expect(scopes().where((s) => s.active), isEmpty);
        expect(scopes().where((s) => s.observeCovered), hasLength(1));
        expect(scopes().where((s) => s.observesStore), hasLength(1));

        await t.pump(const Duration(milliseconds: 192));
        expect(drawer(), findsOneWidget);
        final panel = t.getRect(drawer());
        final rowBox = t.getRect(row);
        // Real exposed right-hand pixels, not an offstage child or a screenshot
        // reused from the old destination, make the revoke check meaningful.
        final exposed = rowBox.intersect(
          Rect.fromLTRB(
            panel.right + 3,
            24,
            t.view.physicalSize.width / t.view.devicePixelRatio,
            t.view.physicalSize.height / t.view.devicePixelRatio - 16,
          ),
        );
        expect(exposed.width, greaterThan(20));
        expect(exposed.height, greaterThan(20));
        final oldImage = await image('covered-authorized-first-exposed');
        final oldElement = t.element(row);
        final oldWidget = oldElement.widget;

        final left = await store.leaveCommunity(group.id);
        expect(left, isTrue);
        expect(store.canReadGroupId(group.id), isFalse);
        expect(store.postById(secret.id), isNull);
        expect(store.bookmarks, isEmpty);
        // No virtual time advances: the same visible drawer geometry paints
        // the true new authority, while all interaction gates remain closed.
        await t.pump();
        expect(drawer(), findsOneWidget);
        expectSameRect(panel, t.getRect(drawer()), tolerance: .001);
        expect(oldElement.mounted, isFalse);
        expect(find.byWidget(oldWidget), findsNothing);
        expect(row, findsNothing);
        expect(find.byType(SavedPostsPage).hitTestable(), findsNothing);
        expect(scopes().where((s) => s.active), isEmpty);
        expect(scopes().where((s) => s.observeCovered), hasLength(1));
        final cleared = await image('covered-revoked-first-frame');
        final changedPixels = oldImage.changedIn(cleared, exposed);
        expect(changedPixels, greaterThan(30));
        print(
          'VISIBLE_DRAWER_AUTHORITY frameDeltaMs=0 panel=$panel '
          'row=$rowBox exposed=$exposed changedPixels=$changedPixels',
        );

        // Actual platform Back before the panel reaches its native endpoint.
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        await t.binding.handlePopRoute();
        await qaSettle(t);
        expect(drawer(), findsNothing);
        expect(shell.index, HomeShell.home);
        expect(scopes().where((s) => s.active), hasLength(1));
        expect(scopes().where((s) => s.observeCovered), isEmpty);
        expect(row, findsNothing);
        await image('second-back-restores-home');
        await t.tap(qaSemanticButton('收藏').last);
        await qaSettle(t);
        expect(shell.index, HomeShell.bookmarks);
        expect(row, findsNothing);
        expect(store.postById(secret.id), isNull);
        expect(find.byType(SavedPostsPage).hitTestable(), findsOneWidget);
        await image('bookmarks-after-real-revocation');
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

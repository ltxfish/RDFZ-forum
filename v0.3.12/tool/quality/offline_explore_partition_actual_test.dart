// Production ForumApp -> retained search/discover. No private method calls.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'advanced_test_support.dart';

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'discover preserves section order, reading boundary and empty state ($narrow)',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        const c = MethodChannel('campus.local');
        final m =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        m.setMockMethodCallHandler(
          c,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => m.setMockMethodCallHandler(c, null));
        final sem = t.ensureSemantics();
        final s = ForumStore(clock: () => DateTime.utc(2026, 1, 10));
        final app = AppearanceController.memory(
          initialDark: narrow,
          welcomePending: false,
        );
        final root = GlobalKey();
        try {
          await t.runAsync(s.load);
          s.posts.clear();
          const num = 300;
          const boards = ['全校', '校园', '社团'];
          for (var i = 0; i < num; i++) {
            s.posts.add(
              Post(
                id: 'audit-$i',
                authorId: 'court',
                body: '检索样帖 $i',
                board: boards[i % 3],
                at: 1000000 + i,
                likes: i,
                reposts: i % 3,
                classId: 'another-class',
                publication: PublicationState()..approvedRevision = 0,
              ),
            );
          }
          s.posts.add(
            Post(
              id: 'class-only',
              authorId: 'court',
              body: '不该出现的班内帖',
              board: '本班级',
              classId: 'another-class',
              at: 1,
            ),
          );
          expect(s.feed, hasLength(num));
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: s, appearance: app),
            ),
          );
          await qaSettle(t);
          await t.tap(qaSemanticButton('搜索').last);
          await qaSettle(t);
          final page = find.byType(XSearchPage).hitTestable().first;
          XSearchPage data() => t.widget<XSearchPage>(page);
          expect(data().posts.map((p) => p.id), s.feed.map((p) => p.id));
          expect(data().posts.any((p) => p.id == 'class-only'), isFalse);
          Finder onPage(Finder f) => find.descendant(of: page, matching: f);
          Finder tab(String label) => find.descendant(
            of: onPage(find.byType(TabBar)),
            matching: find.text(label),
          );
          List<String> top() => t
              .widgetList<InkWell>(onPage(find.byType(InkWell)))
              .map((x) => x.key)
              .whereType<ValueKey<String>>()
              .map((k) => k.value)
              .where((x) => x.startsWith('preview-'))
              .toList();
          List<String> expectedTop() {
            final ranked = List.of(data().posts)
              ..sort(
                (a, b) => (b.likes + 2 * b.reposts).compareTo(
                  a.likes + 2 * a.reposts,
                ),
              );
            return [for (final p in ranked.take(3)) 'preview-${p.id}'];
          }

          expect(top(), expectedTop());
          const tag = 'discovery';
          await advancedShot(t, root, name: '$tag-$narrow-home');
          // Previously approved content is withdrawn via the real store boundary.
          final old = s.posts[num - 1];
          expect(top(), contains('preview-${old.id}'));
          final saved = s.recordLocalReview(old);
          await t.pump();
          expect(data().posts.any((p) => p.id == old.id), isFalse);
          expect(top(), isNot(contains('preview-${old.id}')));
          expect(await t.runAsync(() => saved), isNotNull);
          await qaSettle(t);
          expect(top(), expectedTop());
          await advancedShot(t, root, name: '$tag-$narrow-revoked');
          // Section feeds use original authorized adapter order, not heat order.
          await t.ensureVisible(tab('校园'));
          await t.tap(tab('校园'));
          await qaSettle(t);
          final allowed = s.feed.where((p) => p.board == '校园').toList();
          expect(
            onPage(find.byKey(ValueKey('post-${allowed.first.id}'))),
            findsOneWidget,
          );
          final rows = [
            for (final post in allowed)
              if (onPage(
                find.byKey(ValueKey('post-${post.id}')),
              ).evaluate().isNotEmpty)
                post.id,
          ];
          expect(rows, isNotEmpty);
          for (var i = 1; i < rows.length; i++) {
            final prior = t
                .getTopLeft(onPage(find.byKey(ValueKey('post-${rows[i - 1]}'))))
                .dy;
            final next = t
                .getTopLeft(onPage(find.byKey(ValueKey('post-${rows[i]}'))))
                .dy;
            expect(next, greaterThan(prior));
          }
          await advancedShot(t, root, name: '$tag-$narrow-section');
          // Query uses the native editor; it is independent of discovery's one-build partitions.
          // Reselect the actual bottom search button, since the floating search
          // header may be scrolled off after ensuring a section is visible.
          await t.tap(qaSemanticButton('搜索').last);
          await qaSettle(t);
          final edit = onPage(find.byType(EditableText)).hitTestable().first;
          await t.enterText(edit, '检索样帖 298');
          await t.testTextInput.receiveAction(TextInputAction.search);
          await qaSettle(t);
          expect(data().posts.any((p) => p.id == old.id), isFalse);
          expect(find.text('最新').hitTestable(), findsOneWidget);
          expect(find.byKey(const ValueKey('post-audit-298')), findsWidgets);
          await advancedShot(t, root, name: '$tag-$narrow-query');
          await t.tap(onPage(qaSemanticButton('返回')).first.hitTestable());
          await qaSettle(t);
          await t.ensureVisible(tab('校园'));
          await t.tap(tab('校园'));
          await qaSettle(t);
          // Replacing the store's authorized rows must not retain earlier results.
          s.posts.clear();
          await s.refreshCampusReviews();
          await t.pump();
          await qaSettle(t);
          expect(data().posts, isEmpty);
          expect(onPage(find.text('「校园」还没有帖子')), findsOneWidget);
          expect(
            onPage(find.byKey(const ValueKey('post-audit-298'))),
            findsNothing,
          );
          expect(t.takeException(), isNull);
          await advancedShot(t, root, name: '$tag-$narrow-empty');
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          sem.dispose();
          s.dispose();
          app.dispose();
        }
      },
    );
  }
  testWidgets('new account never inherits an old discovery bucket', (t) async {
    advancedViewport(t);
    await advancedCjk(t);
    const channel = MethodChannel('campus.local');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? '{}' : null,
    );
    addTearDown(() => m.setMockMethodCallHandler(channel, null));
    final sem = t.ensureSemantics();
    final old = ForumStore();
    final fresh = ForumStore(
      campusSession: const CampusSession(
        memberId: 'other-account',
        classId: '',
      ),
    );
    final a = AppearanceController.memory(
      initialDark: false,
      welcomePending: false,
    );
    final root = GlobalKey();
    try {
      await t.runAsync(old.load);
      await t.runAsync(fresh.load);
      final secret = Post(
        id: 'only-old-account',
        authorId: 'court',
        body: '旧会话检索项',
        at: 1,
        likes: 500000,
        publication: PublicationState()..approvedRevision = 0,
      );
      old.posts.add(secret);
      fresh.posts.add(secret);
      expect(old.feed, contains(secret));
      expect(fresh.feed, isEmpty);
      Widget host(ForumStore s) => RepaintBoundary(
        key: root,
        child: ForumApp(store: s, appearance: a),
      );
      await t.pumpWidget(host(old));
      await qaSettle(t);
      await t.tap(qaSemanticButton('搜索').last);
      await qaSettle(t);
      expect(
        find.byKey(const ValueKey('preview-only-old-account')),
        findsOneWidget,
      );
      await t.pumpWidget(host(fresh));
      // No pumpAndSettle or await before checking the replacement frame.
      expect(
        find.byKey(const ValueKey('preview-only-old-account')),
        findsNothing,
      );
      expect(
        t
            .widgetList<XSearchPage>(
              find.byType(XSearchPage, skipOffstage: false),
            )
            .expand((page) => page.posts)
            .any((post) => post.id == secret.id),
        isFalse,
      );
      await qaSettle(t);
      // The production shell resets navigation on an actual store/session
      // replacement. Re-enter discovery using the replacement account.
      expect(
        t.state<HomeShellState>(find.byType(HomeShell)).index,
        isNot(HomeShell.search),
      );
      await t.tap(qaSemanticButton('搜索').last);
      await qaSettle(t);
      final current = find.byType(XSearchPage).hitTestable().first;
      expect(t.widget<XSearchPage>(current).posts, isEmpty);
      expect(
        find.byKey(const ValueKey('preview-only-old-account')),
        findsNothing,
      );
    } finally {
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      sem.dispose();
      old.dispose();
      fresh.dispose();
      a.dispose();
    }
  });
}

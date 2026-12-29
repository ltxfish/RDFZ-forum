// Actual root ForumApp entry, actual stored local community catalogue and
// original popup silhouette. Frames are actual virtual engine rasters only.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'advanced_test_support.dart';

void main() {
  testWidgets(
    'actual root discovery menu unfolds and visible search dispatch stays immediate',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      const local = MethodChannel('offline0312.real.menu.demo');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        local,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(local, null));
      final store = ForumStore(channel: local);
      await store.load();
      final appearance = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      );
      final semantics = t.ensureSemantics();
      final screen = GlobalKey();
      Future<void> shot(String name) => advancedShot(t, screen, name: name);
      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: screen,
            child: ForumApp(store: store, appearance: appearance),
          ),
        );
        await qaSettle(t);
        final home = t.state<HomeShellState>(find.byType(HomeShell));
        await t.tap(qaSemanticButton('搜索').last);
        expect(home.index, HomeShell.search);
        await qaSettle(t);
        final search = find.byType(XSearchPage);
        expect(search, findsOneWidget);
        final more = find.byTooltip('更多选项 · 校园摄影');
        final scroll = find
            .descendant(
              of: search,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .hitTestable()
            .first;
        if (more.evaluate().isEmpty) {
          await t.scrollUntilVisible(
            more,
            170,
            scrollable: scroll,
            maxScrolls: 25,
          );
          await qaSettle(t);
        }
        if (more.hitTestable().evaluate().isEmpty) {
          await Scrollable.ensureVisible(
            t.element(more.first),
            alignment: .4,
            duration: Duration.zero,
          );
          await qaSettle(t);
        }
        expect(more.hitTestable(), findsOneWidget);
        await shot('menu-source');
        await t.tap(more.hitTestable());
        await t.pump();
        final panel = find.byKey(const ValueKey('discovery-menu-clip'));
        expect(panel, findsOneWidget);
        const step = Duration(microseconds: 16667);
        for (int i = 0; i < 20; i++) {
          await t.pump(step);
          await shot('menu-open-${i.toString().padLeft(3, '0')}');
        }
        await qaSettle(t);
        expect(panel, findsOneWidget);
        final result = find.byKey(const PageStorageKey('search-results'));
        expect(result, findsNothing);
        await t.tap(find.text('搜索相关帖子').hitTestable());
        await t.pump();
        expect(
          result,
          findsOneWidget,
          reason: 'actual search results mount at the first selected pop frame',
        );
        expect(
          panel,
          findsOneWidget,
          reason: 'the actual original shadow/shape continues closing',
        );
        await shot('menu-close-000');
        for (int i = 1; i <= 4; i++) {
          await t.pump(const Duration(milliseconds: 16));
          await shot('menu-close-${i.toString().padLeft(3, '0')}');
        }
        expect(panel, findsOneWidget);
        expect(result, findsOneWidget);
        for (int i = 5; i <= 14; i++) {
          await t.pump(step);
          await shot('menu-close-${i.toString().padLeft(3, '0')}');
        }
        await qaSettle(t);
        expect(panel, findsNothing);
        expect(result, findsOneWidget);
        expect(home.index, HomeShell.search);
        await shot('menu-settled');
        expect(t.takeException(), isNull);
      } finally {
        semantics.dispose();
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        appearance.dispose();
        store.dispose();
      }
    },
  );
}

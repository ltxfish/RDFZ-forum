// Actual production SavedPostsPage, three independent aesthetic candidates.
// Seed bookmarks only to exercise empty/filled/filter states; all visible
// mutations, reset, nav, search, removal and undo use the real public UI.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/pages/saved_posts.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/visual/discovery.dart';
import 'advanced_test_support.dart';

final variant =
    Platform.environment['RDFZ_SAVED_AESTHETIC_VARIANT'] ?? 'baseline';

void main() {
  for (final spec in [
    (name: '396-light', narrow: false, dark: false, custom: false),
    (name: '396-dark', narrow: false, dark: true, custom: false),
    (name: '320-dark-200', narrow: true, dark: true, custom: false),
    (name: '396-teal', narrow: false, dark: false, custom: true),
  ]) {
    testWidgets(
      'actual saved paper hierarchy, real filters and retained records ${spec.name}',
      (t) async {
        advancedViewport(t, narrow: spec.narrow, reduced: spec.narrow);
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
        await store.load();
        final appearance = AppearanceController.memory(
          initialDark: spec.dark,
          welcomePending: false,
        );
        if (spec.custom) appearance.setAccent(CampusAccent.teal);
        final root = GlobalKey();
        Future<AdvancedShot> shot(String label) =>
            advancedShot(t, root, name: '${spec.name}-$label');
        Finder row(String label) => find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.label == label &&
              w.properties.button == true,
        );
        Future<void> realTap(Finder f) async {
          if (f.hitTestable().evaluate().isEmpty) {
            await t.ensureVisible(f.first);
            await qaSettle(t);
          }
          expect(f.hitTestable(), findsWidgets);
          await t.tap(f.hitTestable().first);
          await qaSettle(t);
        }

        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          expect(store.bookmarks, isEmpty);
          final nav = qaSemanticButton('收藏').last;
          await realTap(nav);
          final shell = t.state<HomeShellState>(find.byType(HomeShell));
          expect(shell.index, HomeShell.bookmarks);
          final page = find.byType(SavedPostsPage);
          expect(page, findsOneWidget);
          final p = CampusPalette.of(t.element(page));
          expect(find.text('我的收藏'), findsOneWidget);
          final titleMark = find
              .descendant(of: page, matching: find.byType(FunctionMark))
              .first;
          final emptyMark = find.descendant(
            of: find.byType(DiscoveryEmpty),
            matching: find.byType(FunctionMark),
          );
          final titleRect = t.getRect(titleMark),
              emptyRect = t.getRect(emptyMark);
          expect(titleRect.size, const Size(32, 32));
          expect(emptyRect.size, const Size(56, 56));
          final first = await shot('empty');
          final titleInkSurface = first.at(
            titleRect.topLeft + const Offset(7, 7),
          );
          final emptyInkSurface = first.at(
            emptyRect.topLeft + const Offset(12, 12),
          );
          final all = row('全部，0 项'), pictures = row('图片，0 项');
          expect(all, findsOneWidget);
          expect(pictures, findsOneWidget);
          final a = t.getRect(all), b = t.getRect(pictures);
          expect(a.height, greaterThanOrEqualTo(48));
          expect(b.height, greaterThanOrEqualTo(48));
          final selectedPaint = first.at(Offset(a.left + 8, a.center.dy));
          final inactivePaint = first.at(Offset(b.left + 8, b.center.dy));
          expect(selectedPaint.toARGB32(), isNot(inactivePaint.toARGB32()));
          if (variant == 'baseline') {
            expect(titleInkSurface.toARGB32(), isNot(p.surface.toARGB32()));
            expect(emptyInkSurface.toARGB32(), isNot(p.surface.toARGB32()));
            expect(inactivePaint.toARGB32(), p.field.toARGB32());
          } else {
            expect(emptyInkSurface.toARGB32(), p.surface.toARGB32());
            expect(inactivePaint.toARGB32(), p.surface.toARGB32());
            if (variant == 'ink')
              expect(titleInkSurface.toARGB32(), p.surface.toARGB32());
            if (variant == 'outline')
              expect(titleInkSurface.toARGB32(), isNot(p.surface.toARGB32()));
          }
          expect(t.widget<Semantics>(all).properties.selected, isTrue);
          await realTap(pictures);
          expect(find.text('没有匹配的收藏'), findsOneWidget);
          expect(t.widget<Semantics>(pictures).properties.selected, isTrue);
          await shot('filtered-empty');
          await realTap(find.text('重置筛选'));
          expect(find.text('我的收藏'), findsOneWidget);
          expect(t.widget<Semantics>(all).properties.selected, isTrue);
          // Seed the same real permitted local posts, then operate only through
          // the production saved view/real native keyboard and undo button.
          store.toggleBookmark(store.postById('s1')!);
          store.toggleBookmark(store.postById('s2')!);
          await store.lastSave;
          await qaSettle(t);
          expect(store.bookmarks.length, 2);
          final picturesWithData = row('图片，1 项');
          await realTap(picturesWithData);
          expect(find.byKey(const Key('post-s1')), findsOneWidget);
          expect(find.byKey(const Key('post-s2')), findsNothing);
          await shot('real-filtered-data');
          final filter = find.byKey(const Key('bookmark-filter'));
          await realTap(filter);
          await t.enterText(filter, 'zzzzz');
          await qaSettle(t);
          expect(find.text('没有匹配的收藏'), findsOneWidget);
          await realTap(find.text('重置筛选'));
          expect(store.bookmarks.length, 2);
          final bookmark = find.byKey(const Key('bookmark-reaction'));
          await realTap(bookmark);
          expect(store.bookmarks.length, 1);
          await realTap(find.text('撤销'));
          expect(store.bookmarks.length, 2);
          await shot('actual-undo-restored');
          print(
            'SAVED_REAL_AESTHETIC ${spec.name} $variant title=${titleInkSurface.toARGB32().toRadixString(16)} empty=${emptyInkSurface.toARGB32().toRadixString(16)} inactive=${inactivePaint.toARGB32().toRadixString(16)} selected=${selectedPaint.toARGB32().toRadixString(16)} actualTitleRect=$titleRect actualEmptyRect=$emptyRect actualFilterRects=$a $b',
          );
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

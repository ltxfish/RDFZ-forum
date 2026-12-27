// Same fixture and assertions on v9 and the compact candidate; only real
// ForumApp routes, durable mock disk responses and engine-rendered pixels.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import '../motion_evidence/local_receipt_integration_test.dart' as evidence;
import 'advanced_test_support.dart';

Finder _receipt() => find.byKey(const ValueKey('local-receipt'));
Finder _warning() => find.byKey(const ValueKey('save-error-region'));
Finder _retry() => find.byKey(const ValueKey('save-error-retry')).hitTestable();
Finder _search() => find
    .descendant(of: find.byType(XHomeHeader), matching: find.byTooltip('搜索'))
    .hitTestable();

void _metric(WidgetTester t, String label, Finder target) {
  final r = t.getRect(target);
  // ignore: avoid_print
  print('DENSITY $label x=${r.left} y=${r.top} w=${r.width} h=${r.height}');
}

void _touch(WidgetTester t, Finder target) {
  expect(target, findsOneWidget);
  final r = t.getRect(target);
  // Floating transforms may return 47.99999999999999 for exactly 48dp.
  expect(r.width + 1e-6, greaterThanOrEqualTo(48));
  expect(r.height + 1e-6, greaterThanOrEqualTo(48));
}

void main() {
  for (final narrow in [false, true]) {
    final prefix = narrow ? 'dark-narrow-2x' : 'light-standard';
    testWidgets(
      'actual $prefix compact feedback preserves publish, retry, toolbar and undo',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        final channel = const MethodChannel('campus.local');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        bool failSave = false;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'read') return '{}';
          if (call.method == 'save' && failSave) {
            throw PlatformException(code: 'density-probe-failed-write');
          }
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final s = ForumStore();
        await t.runAsync(s.load);
        final a = AppearanceController.memory(
          initialDark: narrow,
          welcomePending: false,
        );
        final boundary = GlobalKey();
        final semantics = t.ensureSemantics();
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: ForumApp(store: s, appearance: a),
            ),
          );
          await qaSettle(t);
          // Actual compose action and persisted class post.
          await t.ensureVisible(find.text('本班').first);
          await qaSettle(t);
          await t.tap(find.text('本班').hitTestable().first);
          await qaSettle(t);
          await t.tap(evidence.fab.first);
          await qaSettle(t);
          expect(find.byType(ComposeScreen), findsOneWidget);
          const body = '周五放学后一起去图书馆。';
          await t.enterText(find.byType(TextField).last, body);
          await t.pump();
          await t.tap(find.text('发布').hitTestable().first);
          await qaSettle(t);
          expect(s.feedFor('本班级').any((p) => p.body == body), isTrue);
          expect(find.bySemanticsLabel('已保存在本班'), findsOneWidget);
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is Text &&
                  w.key == const ValueKey('send-outcome-label') &&
                  w.data == '发布成功',
            ),
            findsOneWidget,
          );
          expect(_receipt(), findsOneWidget);
          expect(evidence.fab, findsOneWidget);
          _metric(t, '$prefix receipt-info', _receipt());
          _metric(t, '$prefix compose-button', evidence.fab.first);
          await evidence.shot(t, boundary, '$prefix-01-info');
          await t.tap(evidence.fab.first);
          await qaSettle(t);
          expect(find.byType(ComposeScreen), findsOneWidget);
          expect(_receipt(), findsNothing);
          await Navigator.of(t.element(find.byType(ComposeScreen))).maybePop();
          await qaSettle(t);

          // Actual public-row options and persisted review/undo; no privacy bypass.
          await t.ensureVisible(find.text('全校').first);
          await qaSettle(t);
          await t.tap(find.text('全校').hitTestable().first);
          await qaSettle(t);
          final row = find.byKey(const ValueKey('post-s2'));
          if (row.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              row,
              160,
              scrollable: find.byType(Scrollable).last,
            );
          }
          final rawMore = find.descendant(
            of: row,
            matching: find.byTooltip('更多'),
          );
          expect(rawMore, findsOneWidget);
          // At 200% a tall post cannot be wholly scrolled into view: scroll
          // its actual menu target well inside the reading viewport instead.
          await Scrollable.ensureVisible(
            t.element(rawMore),
            alignment: .3,
            duration: Duration.zero,
          );
          await qaSettle(t);
          final more = rawMore.hitTestable();
          expect(more, findsOneWidget);
          await t.tap(more);
          await qaSettle(t);
          await t.tap(find.text('标记需人工复核（本机）').hitTestable().first);
          await qaSettle(t);
          final undo = find.widgetWithText(TextButton, '撤销').hitTestable();
          expect(_receipt(), findsOneWidget);
          _touch(t, undo);
          _metric(t, '$prefix receipt-action', _receipt());
          _metric(t, '$prefix undo-button', undo);
          await evidence.shot(t, boundary, '$prefix-02-undo');
          await t.tap(undo);
          await qaSettle(t);
          expect(find.text('已撤销本机标记；公开仍需审核'), findsOneWidget);
          expect(s.inSchool(s.posts.singleWhere((p) => p.id == 's2')), isFalse);
          expect(find.byType(HomeShell), findsOneWidget);

          // Reveal the actual scroll-away header before exercising the
          // persistent error/toolbar contract, just as a reader scrolls up.
          if (_search().evaluate().isEmpty) {
            await t.dragFrom(const Offset(150, 300), const Offset(0, 180));
            await qaSettle(t);
          }
          // Real durable write fails. The top warning owns its height; both
          // the retry and real search toolbar remain live throughout.
          failSave = true;
          expect(await t.runAsync(s.save), isFalse);
          await qaSettle(t);
          expect(_warning(), findsOneWidget);
          _touch(t, _retry());
          expect(_search(), findsOneWidget);
          expect(
            t.getRect(_search()).top,
            greaterThanOrEqualTo(t.getRect(_warning()).bottom - .8),
          );
          _metric(t, '$prefix save-warning', _warning());
          _metric(t, '$prefix retry-button', _retry());
          await evidence.shot(t, boundary, '$prefix-03-storage');
          await t.tap(_search());
          await qaSettle(t);
          expect(find.byType(XSearchPage), findsOneWidget);
          failSave = false;
          await t.tap(_retry());
          for (var i = 0; i < 35 && s.saveError != null; i++) {
            await t.pump(const Duration(milliseconds: 16));
            await t.runAsync(
              () async =>
                  Future<void>.delayed(const Duration(milliseconds: 12)),
            );
          }
          await qaSettle(t);
          expect(s.saveError, isNull);
          expect(_warning(), findsNothing);
          expect(find.byType(XSearchPage), findsOneWidget);
          expect(t.takeException(), isNull);
        } finally {
          semantics.dispose();
          await evidence.finish(t, s, a);
        }
      },
    );
  }
}

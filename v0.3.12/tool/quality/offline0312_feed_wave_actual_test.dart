// Real ForumApp retained feed and native PageView horizontal gesture. Local
// synthetic class posts only extend the original authorized reading surface.
// These are Flutter engine frames, not physical Android frame timing.
import 'dart:io';
import 'dart:math' as math;
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/x_home_scaffold.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:flutter/rendering.dart';
import 'package:tweaxy/widgets/motion/feed_wave.dart';
import 'advanced_test_support.dart';

final _before =
    Platform.environment['RDFZ_0312_CHANNEL_CHROME_VARIANT'] == 'before';
Finder _strip() => find.byKey(const Key('channel-scroll-strip'));
Finder _feed(String channel) => find.byKey(
  channel == '本班级' ? const Key('feed') : PageStorageKey('feed-$channel'),
);
ScrollPosition _scroll(WidgetTester t, String channel) => t
    .state<ScrollableState>(
      find
          .descendant(
            of: _feed(channel),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Scrollable &&
                  axisDirectionToAxis(w.axisDirection) == Axis.vertical,
            ),
          )
          .first,
    )
    .position;

void main() {
  for (final narrow in _before ? [false] : [false, true]) {
    testWidgets(
      'real horizontal channel switch from deep reading to fresh top ${narrow ? '320/200%' : '396dp'} ${_before ? 'diagnostic' : 'corrected'}',
      (t) async {
        advancedViewport(t, narrow: narrow);
        await advancedCjk(t);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const local = MethodChannel('campus.local');
        messenger.setMockMethodCallHandler(
          local,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(local, null));
        final appearance = AppearanceController.memory(
          initialDark: narrow,
          welcomePending: false,
        )..setMotion(MotionStyle.vivid);
        final store = ForumStore();
        await t.runAsync(store.load);
        final now = DateTime.now().millisecondsSinceEpoch;
        for (var i = 0; i < 30; i++) {
          store.posts.add(
            Post(
              id: 'chrome-channel-fixture-$i',
              authorId: const ['focus', 'read', 'orbit', 'radio'][i % 4],
              body: '午休校园交流第${i + 1}项。午后的图书馆和操场，欢迎同班同学分享自己的阅读。',
              board: '本班级',
              classId: ForumStore.demoClass,
              // Use the same fixed age convention as genuine seed rows, so
              // an advancing wall clock cannot change reading-pixel evidence.
              timeLabel: '12小时',
              at: now - i,
            ),
          );
        }
        expect(store.feedFor('本班级').length, greaterThanOrEqualTo(30));
        final global = GlobalKey();
        final tag = narrow ? 'narrow-dark' : 'light';
        Future<AdvancedShot> shot(String name) =>
            advancedShot(t, global, name: '$tag-$name');
        final sem = t.ensureSemantics();
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: global,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          TabController tabs() => t.widget<TabBar>(_strip()).controller!;
          final classIndex = ForumStore.tabs.indexOf('本班级');
          final targetIndex = ForumStore.tabs.indexOf('全校');
          if (tabs().index != classIndex) {
            await t.tap(find.text('本班').hitTestable().first);
            await qaSettle(t);
          }
          final shell = t.state<XHomeScaffoldState>(
            find.byType(XHomeScaffold).first,
          );
          expect(tabs().index, classIndex);
          expect(shell.progress.value, closeTo(0, .001));
          expect(_scroll(t, '本班级').pixels, closeTo(0, .001));
          expect(
            find
                .byKey(const ValueKey('post-chrome-channel-fixture-0'))
                .hitTestable(),
            findsOneWidget,
          );
          await shot('initial-top');
          final view = find.byType(PageView).first;
          // A real vertical drag, not jumpTo or a manufactured offset.
          await t.dragFrom(
            t.getCenter(view) + const Offset(0, 130),
            const Offset(0, -490),
          );
          await qaSettle(t);
          final deep = _scroll(t, '本班级').pixels;
          expect(deep, greaterThan(180));
          expect(shell.progress.value, greaterThan(.98));
          expect(find.text('本班').hitTestable(), findsNothing);
          final oldNav = shell.navProgress.value;
          final oldReadingFrame = await shot('old-reading-deep');
          final firstReadingRow = find
              .byWidgetPredicate(
                (w) =>
                    w.key is ValueKey<String> &&
                    (w.key! as ValueKey<String>).value.startsWith('post-'),
              )
              .hitTestable()
              .first;
          final readingKey = t.widget(firstReadingRow).key!;
          final readingRect = t.getRect(firstReadingRow);
          // The first actually readable row may be one of the original
          // authorized posts rather than a synthetic extension row. Record
          // its real expanded/collapsed body and rendered paragraph, not an
          // assumption about which author ranks first at this width.
          Finder readingBody(Finder row) =>
              find.descendant(of: row, matching: find.byType(XExpandableText));
          expect(readingBody(firstReadingRow), findsOneWidget);
          final sourceBody = t
              .widget<XExpandableText>(readingBody(firstReadingRow))
              .text;
          expect(sourceBody, isNotEmpty);
          Finder readingText(Finder row) => find
              .descendant(of: readingBody(row), matching: find.byType(RichText))
              .first;
          expect(readingText(firstReadingRow), findsOneWidget);
          final renderedBody = t
              .renderObject<RenderParagraph>(readingText(firstReadingRow))
              .text
              .toPlainText();
          expect(renderedBody, isNotEmpty);
          final readingTextRect = t.getRect(readingText(firstReadingRow));
          final region = t.getRect(view);
          final waveTrace = <Map<String, Object?>>[];
          var waveRebuilds = 0;
          final oldBuildHook = debugOnRebuildDirtyWidget;
          addTearDown(() => debugOnRebuildDirtyWidget = oldBuildHook);
          // Flutter 3.32 only sets its debugBuiltOnce flag when global
          // debugPrintRebuildDirtyWidgets is enabled. Count actual repeat
          // calls for identical live Elements instead, including the rows
          // already mounted before the gesture. Exclude all inner PostTile
          // AnimatedBuilders and newly mounted wrappers from this counter.
          bool isWaveBuilder(Element element) {
            if (element.widget is! AnimatedBuilder) return false;
            var owned = false;
            element.visitAncestorElements((ancestor) {
              if (ancestor.widget is PostTile) return false;
              if (ancestor.widget is FeedWave) {
                owned = true;
                return false;
              }
              return true;
            });
            return owned;
          }

          final seenWaveBuilders = Set<Element>.identity();
          void trackWaveBuilds() {
            seenWaveBuilders.addAll(
              find
                  .byType(AnimatedBuilder, skipOffstage: false)
                  .evaluate()
                  .where(isWaveBuilder),
            );
            debugOnRebuildDirtyWidget = (element, builtOnce) {
              oldBuildHook?.call(element, builtOnce);
              if (isWaveBuilder(element) && !seenWaveBuilders.add(element)) {
                waveRebuilds++;
              }
            };
          }

          void readWave(String phase, int frame) {
            final rows = find.descendant(
              of: _feed('全校'),
              matching: find.byType(PostTile),
            );
            final xs = <double>[];
            for (final element in rows.evaluate()) {
              final rect = t.getRect(find.byWidget(element.widget));
              if (rect.intersect(region).isEmpty) continue;
              xs.add(rect.left);
            }
            final spread = xs.length < 2
                ? 0.0
                : xs.reduce(math.max) - xs.reduce(math.min);
            waveTrace.add({
              'phase': phase,
              'frame': frame,
              'actualPage': tabs().animation!.value,
              'rowXs': xs,
              'spreadDp': spread,
              'waveRebuilds': waveRebuilds,
            });
          }

          final start = Offset(region.right - 45, region.center.dy);
          if (!_before) {
            // A short real sideways gesture is canceled before committing.
            // The chrome follows the visible destination but returns to the
            // original hidden geometry together with the old chosen page.
            final cancelled = await t.startGesture(start);
            for (var i = 1; i <= 5; i++) {
              await cancelled.moveTo(
                start - Offset(region.width * .22 * i / 5, 0),
              );
              await t.pump(const Duration(milliseconds: 16));
            }
            final preview = (tabs().animation!.value - classIndex).clamp(
              0.0,
              1.0,
            );
            expect(preview, greaterThan(.08));
            expect(shell.progress.value, closeTo(1 - preview, .025));
            expect(shell.navProgress.value, closeTo(1 - preview, .025));
            await shot('cancel-held');
            await cancelled.cancel();
            await qaSettle(t);
            expect(tabs().index, classIndex);
            expect(_scroll(t, '本班级').pixels, closeTo(deep, 1.0));
            expect(shell.progress.value, closeTo(1, .001));
            expect(shell.navProgress.value, closeTo(1, .002));
            await shot('cancel-restored');
          }
          trackWaveBuilds();
          final g = await t.startGesture(start);
          for (var i = 1; i <= 10; i++) {
            await g.moveTo(start - Offset(region.width * .79 * i / 10, 0));
            await t.pump(const Duration(milliseconds: 16));
            readWave('held', i);
            final page = tabs().animation!.value;
            final destinationShare = (page - classIndex).clamp(0.0, 1.0);
            if (!_before) {
              expect(shell.progress.value, closeTo(1 - destinationShare, .025));
              expect(
                shell.navProgress.value,
                closeTo(1 - destinationShare, .025),
              );
            }
            debugPrint(
              'CHANNEL_CHROME_HELD $tag frame=$i page=$page header=${shell.progress.value} nav=${shell.navProgress.value}',
            );
            if (!_before || i == 1 || i == 5 || i == 10) {
              await shot('horizontal-held-${i.toString().padLeft(2, '0')}');
            }
          }
          await g.up();
          await t.pump();
          for (var i = 0; i < 8; i++) {
            await t.pump(const Duration(milliseconds: 32));
            if (!_before || i == 0 || i == 3 || i == 7)
              await shot('horizontal-release-${i.toString().padLeft(2, '0')}');
          }
          await qaSettle(t);
          expect(tabs().index, targetIndex);
          expect(tabs().indexIsChanging, isFalse);
          final targetPixels = _scroll(t, '全校').pixels;
          final header = shell.progress.value;
          final nav = shell.navProgress.value;
          final titleReachable = find
              .descendant(of: _strip(), matching: find.text('全校'))
              .hitTestable()
              .evaluate()
              .isNotEmpty;
          await shot('fresh-channel-top');
          debugPrint(
            'CHANNEL_CHROME $tag oldDepth=$deep oldNav=$oldNav newPixels=$targetPixels header=$header nav=$nav titleReachable=$titleReachable',
          );
          expect(targetPixels, closeTo(0, .001));
          if (_before) {
            // Diagnostic retains truth whether or not the hypothesis reproduces.
            expect(header, inInclusiveRange(0.0, 1.0));
          } else {
            expect(
              header,
              closeTo(0, .001),
              reason: 'fresh top cannot inherit a fully hidden header',
            );
            expect(
              nav,
              closeTo(0, .002),
              reason: 'real top has available navigation',
            );
            expect(titleReachable, isTrue);
          }
          // Reverse from the actual fresh channel. The existing reading memo
          // must remain intact irrespective of the header reconciliation.
          final reverse = await t.startGesture(
            Offset(region.left + 45, region.center.dy),
          );
          for (var i = 1; i <= 10; i++) {
            await reverse.moveTo(
              Offset(
                region.left + 45 + region.width * .79 * i / 10,
                region.center.dy,
              ),
            );
            await t.pump(const Duration(milliseconds: 16));
            readWave('reverse', i);
            if (!_before) {
              final share = (targetIndex - tabs().animation!.value).clamp(
                0.0,
                1.0,
              );
              expect(shell.progress.value, closeTo(share, .025));
              expect(shell.navProgress.value, closeTo(share, .025));
            }
            if (!_before || i == 1 || i == 5 || i == 10)
              await shot('reverse-held-${i.toString().padLeft(2, '0')}');
          }
          await reverse.up();
          if (!_before) {
            await t.pump();
            for (var i = 0; i < 8; i++) {
              await t.pump(const Duration(milliseconds: 32));
              await shot('reverse-release-${i.toString().padLeft(2, '0')}');
            }
          }
          await qaSettle(t);
          expect(tabs().index, classIndex);
          debugOnRebuildDirtyWidget = oldBuildHook;
          final actualMulti = waveTrace
              .where((row) => (row['rowXs'] as List).length >= 2)
              .toList();
          expect(actualMulti, isNotEmpty);
          final maxSpread = actualMulti
              .map((row) => row['spreadDp'] as double)
              .reduce(math.max);
          debugPrint(
            'FEED_WAVE_REAL $tag spread=$maxSpread builds=$waveRebuilds',
          );
          final out = Platform.environment['RDFZ_ADVANCED_QA_DIR'];
          if (out != null) {
            File('$out/$tag-wave-trace.json').writeAsStringSync(
              const JsonEncoder.withIndent(' ').convert(waveTrace),
            );
          }
          final aligned =
              Platform.environment['RDFZ_0312_WAVE_VARIANT'] == 'aligned';
          if (aligned) {
            expect(maxSpread, lessThan(1e-5));
            expect(waveRebuilds, 0);
          } else {
            expect(maxSpread, greaterThan(3));
            expect(waveRebuilds, greaterThan(0));
          }
          final restored = _scroll(t, '本班级').pixels;
          expect(restored, closeTo(deep, 1.0));
          final restoredFrame = await shot('old-reading-restored');
          debugPrint(
            'CHANNEL_CHROME_RETURN $tag restoredDepth=$restored header=${shell.progress.value}',
          );
          if (!_before) {
            // Both the actual list offset AND the old reading window are
            // restored. Showing the new channel's bars on the old deep page
            // would obscure the exact text the user was reading.
            expect(shell.progress.value, closeTo(1, .001));
            expect(shell.navProgress.value, closeTo(1, .002));
            final oldRow = find.byKey(readingKey).hitTestable();
            expect(oldRow, findsOneWidget);
            expectSameRect(t.getRect(oldRow), readingRect);
            expect(readingBody(oldRow), findsOneWidget);
            expect(
              t.widget<XExpandableText>(readingBody(oldRow)).text,
              sourceBody,
            );
            expect(readingText(oldRow), findsOneWidget);
            expect(
              t
                  .renderObject<RenderParagraph>(readingText(oldRow))
                  .text
                  .toPlainText(),
              renderedBody,
            );
            expectSameRect(t.getRect(readingText(oldRow)), readingTextRect);
            final visibleTextRect = readingTextRect.intersect(region);
            expect(visibleTextRect.height, greaterThan(0));
            final textChanges = oldReadingFrame.changedIn(
              restoredFrame,
              visibleTextRect,
            );
            expect(
              textChanges,
              0,
              reason: 'same actual visible body text and position',
            );
            final visibleReading = Rect.fromLTWH(0, 28, region.width, 98);
            final changed = oldReadingFrame.changedIn(
              restoredFrame,
              visibleReading,
            );
            debugPrint(
              'CHANNEL_CHROME_READING_PIXELS $tag changedTopInk=$changed bodyInkDiff=$textChanges readingKey=$readingKey restoredRect=${t.getRect(oldRow)}',
            );
            expect(
              changed,
              lessThan(10),
              reason:
                  'old visible reading ink must not be covered by borrowed chrome',
            );
            // A real reverse vertical finger brings the old bar up normally;
            // the immediate tap path is independent of the horizontal return.
            await t.dragFrom(
              t.getCenter(view) - const Offset(0, 100),
              const Offset(0, 180),
            );
            await qaSettle(t);
            expect(shell.progress.value, closeTo(0, .001));
            expect(shell.navProgress.value, closeTo(0, .002));
            final revealedDepth = _scroll(t, '本班级').pixels;
            expect(revealedDepth, greaterThan(0));
            final school = find
                .descendant(of: _strip(), matching: find.text('全校'))
                .hitTestable();
            expect(school, findsOneWidget);
            await t.tap(school);
            await t.pump();
            expect(tabs().index, targetIndex);
            await qaSettle(t);
            expect(_scroll(t, '全校').pixels, closeTo(0, .001));
            expect(shell.progress.value, closeTo(0, .001));
            await shot('tap-fresh-immediate');
            final own = find
                .descendant(of: _strip(), matching: find.text('本班'))
                .hitTestable();
            expect(own, findsOneWidget);
            await t.tap(own);
            await t.pump();
            expect(tabs().index, classIndex);
            await qaSettle(t);
            expect(_scroll(t, '本班级').pixels, closeTo(revealedDepth, 1.0));
            expect(shell.progress.value, closeTo(0, .001));
            expect(shell.navProgress.value, closeTo(0, .002));
            await shot('tap-old-real-reveal');
          }
          expect(t.takeException(), isNull);
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          sem.dispose();
          store.dispose();
          appearance.dispose();
        }
      },
    );
  }
}

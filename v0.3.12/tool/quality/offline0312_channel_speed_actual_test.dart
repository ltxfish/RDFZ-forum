// Actual offline ForumApp pointer timing, native TabController and PageView.
// All fixtures are synthetic on-device seed data. Virtual milliseconds are
// interaction geometry timings, not physical Android FPS or a server record.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'advanced_test_support.dart';

final _candidate =
    Platform.environment['RDFZ_0312_CHANNEL_SPEED_CANDIDATE'] == '1';
final _style = Platform.environment['RDFZ_0312_CHANNEL_SPEED_STYLE'];
const _step = Duration(milliseconds: 16);
Finder _strip() => find.byKey(const Key('channel-scroll-strip'));
Finder _tab(String key) =>
    find.byKey(ValueKey('home-channel-$key')).hitTestable();
Finder _feed(String board) => find.byKey(
  board == '本班级' ? const Key('feed') : PageStorageKey('feed-$board'),
);
Finder _rows(String board) => find.descendant(
  of: _feed(board),
  matching: find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('post-'),
  ),
);
bool _hit(Finder finder) => finder.hitTestable().evaluate().isNotEmpty;
double _visibleWidth(WidgetTester t, Finder finder) {
  if (finder.evaluate().isEmpty) return 0;
  final r = t.getRect(finder.first);
  final viewport =
      Offset.zero & (t.view.physicalSize / t.view.devicePixelRatio);
  return r.overlaps(viewport) ? r.intersect(viewport).width : 0;
}

void main() {
  for (final style in MotionStyle.values) {
    if (_style != null && _style != style.name) continue;
    final narrow = style == MotionStyle.off;
    testWidgets(
      'actual channel tap first ink, target first hit, immediate selection and live reverse ${style.name} ${_candidate ? 'candidate' : 'baseline'}',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        final sem = t.ensureSemantics();
        const local = MethodChannel('campus.local');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          local,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(local, null));
        final store = ForumStore();
        await store.load();
        final appearance = AppearanceController.memory(
          initialDark: narrow,
          welcomePending: false,
        )..setMotion(style);
        final boundary = GlobalKey();
        final stage = style.name;
        Future<AdvancedShot> shot(String name) =>
            advancedShot(t, boundary, name: '$stage-$name');
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          TabController tabs() => t.widget<TabBar>(_strip()).controller!;
          final classIndex = ForumStore.tabs.indexOf('本班级');
          final schoolIndex = ForumStore.tabs.indexOf('全校');
          if (tabs().index != classIndex) {
            await t.tap(_tab('本班级'));
            await qaSettle(t);
          }
          expect(tabs().index, classIndex);
          expect(_hit(_rows('本班级')), isTrue);
          final school = _tab('全校');
          expect(school, findsOneWidget);
          final touch = t.getRect(school);
          expect(touch.width, greaterThanOrEqualTo(48 - .000001));
          expect(touch.height, greaterThanOrEqualTo(48 - .000001));
          final before = await shot('school-before');
          final finger = await t.startGesture(touch.center);
          await t.pump(_step);
          final held = await shot('school-held16');
          final ink = before.changedIn(held, touch, threshold: 4);
          // Holding a tab is visual feedback only, not selection.
          expect(tabs().index, classIndex);
          await finger.up();
          await t.pump();
          expect(tabs().index, schoolIndex);
          final samples = <Map<String, Object?>>[];
          int? firstPresent, firstHit, firstSettled;
          final fullWidth = t.view.physicalSize.width / t.view.devicePixelRatio;
          for (var i = 0; i <= 24; i++) {
            if (i > 0) await t.pump(_step);
            final ms = i * _step.inMilliseconds;
            final present = _rows('全校').evaluate().isNotEmpty;
            final hit = _hit(_rows('全校'));
            final page = tabs().animation!.value;
            final width = _visibleWidth(t, _feed('全校'));
            final done =
                !tabs().indexIsChanging &&
                (page - schoolIndex).abs() < .001 &&
                width >= fullWidth - .75;
            if (present) firstPresent ??= ms;
            if (hit) firstHit ??= ms;
            if (done) firstSettled ??= ms;
            samples.add({
              'ms': ms,
              'selected': tabs().index,
              'page': page,
              'visibleWidth': width,
              'actualPostPresent': present,
              'actualPostHit': hit,
              'settled': done,
            });
            await shot('school-${ms.toString().padLeft(3, '0')}');
          }
          expect(firstPresent, isNotNull);
          expect(firstHit, isNotNull);
          expect(firstSettled, isNotNull);
          expect(tabs().index, schoolIndex);
          expect(_hit(_rows('全校')), isTrue);
          if (_candidate) {
            expect(ink, greaterThan(0), reason: 'first genuine contact ink');
            final limit = switch (style) {
              MotionStyle.vivid => 240,
              MotionStyle.quick => 176,
              MotionStyle.off => 16,
            };
            expect(firstHit!, lessThanOrEqualTo(limit));
            expect(firstSettled!, lessThanOrEqualTo(limit));
          }

          if (!narrow) {
            // Real reverse tap while the first native slide is in flight.
            // A new index takes effect instantly, but the motion starts from
            // its actual painted page value, not a completed counterfactual.
            await t.tap(_tab('本班级'));
            await t.pump();
            expect(tabs().index, classIndex);
            await t.pump(const Duration(milliseconds: 48));
            final inFlight = tabs().animation!.value;
            expect(inFlight, greaterThan(classIndex));
            expect(inFlight, lessThan(schoolIndex));
            final liveSchool = t.getRect(_feed('全校'));
            final liveClass = t.getRect(_feed('本班级'));
            final previousBody = await shot('reverse-before');
            await t.tap(_tab('全校'));
            await t.pump();
            expect(tabs().index, schoolIndex);
            final restart = tabs().animation!.value;
            expect(restart, closeTo(inFlight, .025));
            // The actual PageView render positions must also remain joined;
            // the controller alone could otherwise mask a physical warp.
            expectSameRect(liveSchool, t.getRect(_feed('全校')), tolerance: .75);
            expectSameRect(liveClass, t.getRect(_feed('本班级')), tolerance: .75);
            final nextBody = await shot('reverse-zero');
            final body = Rect.fromLTWH(
              0,
              132,
              fullWidth,
              t.view.physicalSize.height / t.view.devicePixelRatio - 210,
            );
            print(
              'CHANNEL_REVERSE_PAINT $stage '
              'school=$liveSchool class=$liveClass '
              'bodyChangedAtZero=${previousBody.changedIn(nextBody, body)}',
            );
            for (var i = 1; i <= 20; i++) {
              await t.pump(_step);
              await shot('reverse-${(i * 16).toString().padLeft(3, '0')}');
            }
            await qaSettle(t);
            expect(tabs().index, schoolIndex);
            expect(tabs().animation!.value, closeTo(schoolIndex, .001));
            expect(_hit(_rows('全校')), isTrue);
            print(
              'CHANNEL_REVERSE $stage held=$inFlight restart=$restart '
              'selected=${tabs().index}',
            );
          } else {
            // Reduced-motion still changes the real destination on tap.
            await t.tap(_tab('本班级'));
            await t.pump();
            expect(tabs().index, classIndex);
            await qaSettle(t);
            expect(_hit(_rows('本班级')), isTrue);
          }

          final result = {
            'stage': stage,
            'firstContactInk': ink,
            'firstSelectedMs': 0,
            'firstRealPostPresentMs': firstPresent,
            'firstRealPostHitMs': firstHit,
            'settledMs': firstSettled,
            'touchWidth': touch.width,
            'touchHeight': touch.height,
            'samples': samples,
          };
          final summary = Map.of(result)..remove('samples');
          print('CHANNEL_SPEED ${jsonEncode(summary)}');
          final dir = Platform.environment['RDFZ_ADVANCED_QA_DIR'];
          if (dir != null) {
            File('$dir/$stage-channel-timing.json')
              ..createSync(recursive: true)
              ..writeAsStringSync(
                const JsonEncoder.withIndent('  ').convert(result),
              );
          }
          expect(t.takeException(), isNull);
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          appearance.dispose();
          store.dispose();
          sem.dispose();
        }
      },
    );
  }
}

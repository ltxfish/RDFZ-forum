// Actual recommendation→class (non-adjacent) in the real ForumApp.
// Pixel-owned underline/pill, native TabController/PageView and actual
// text/lock geometry, including 320dp/200% and real appearance route.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/x_home_scaffold.dart';
import 'advanced_test_support.dart';

final _candidate =
    Platform.environment['RDFZ_CLASS_INDICATOR_CANDIDATE'] == '1';
const _step = Duration(microseconds: 16667);
Finder _strip() => find.byKey(const Key('channel-scroll-strip'));
Finder _tab(String id) => find.byKey(ValueKey('home-channel-$id'));
Finder _channel(String id) =>
    find.byKey(ValueKey('channel-page-$id'), skipOffstage: false);
Finder _label() => find.descendant(of: _tab('本班级'), matching: find.text('本班'));
Finder _lock() =>
    find.descendant(of: _tab('本班级'), matching: find.byIcon(Icons.lock_outline));

Map<String, Object?> _rect(Rect? r) => r == null
    ? {}
    : {
        'left': r.left,
        'top': r.top,
        'width': r.width,
        'height': r.height,
        'centerX': r.center.dx,
      };

Map<String, Object?> _ink(
  AdvancedShot frame,
  Rect strip,
  Color paper,
  bool line,
) {
  int delta(Color a) =>
      ((a.r - paper.r).abs() * 255 +
              (a.g - paper.g).abs() * 255 +
              (a.b - paper.b).abs() * 255)
          .round();
  final left = strip.left.ceil().clamp(0, frame.width - 1);
  final right = strip.right.floor().clamp(0, frame.width);
  List<int> best = [];
  var chosenY = strip.bottom - 3;
  // Choose the longest contiguous actual mark, above text ink for the
  // capsule and through the 2dp line for minimalist mode.
  final ys = line
      ? [strip.bottom - 4.0, strip.bottom - 3.0, strip.bottom - 2.0]
      : [strip.top + 9.0, strip.top + 10.0, strip.top + 11.0, strip.top + 12.0];
  for (final y in ys) {
    final runs = <List<int>>[];
    List<int> current = [];
    for (int x = left; x < right; x++) {
      final d = delta(frame.at(Offset(x + .5, y)));
      final mark = line ? d >= 24 : (d >= 14 && d <= 210);
      if (mark) {
        current.add(x);
      } else if (current.isNotEmpty) {
        runs.add(current);
        current = [];
      }
    }
    if (current.isNotEmpty) runs.add(current);
    for (final run in runs)
      if (run.length > best.length) {
        best = run;
        chosenY = y;
      }
  }
  if (best.length < 3) return {'visible': false};
  final leftX = best.first.toDouble(), rightX = (best.last + 1).toDouble();
  final sampleX = leftX + best.length * .22;
  final fill = frame.at(Offset(sampleX, chosenY));
  int top = strip.bottom.floor(), bottom = strip.top.ceil();
  for (int y = strip.top.ceil(); y < strip.bottom.floor(); y++) {
    final c = frame.at(Offset(sampleX, y + .5));
    final difference =
        (c.r - fill.r).abs() + (c.g - fill.g).abs() + (c.b - fill.b).abs();
    if (difference < .07 && delta(c) >= 14) {
      top = math.min(top, y);
      bottom = math.max(bottom, y + 1);
    }
  }
  return {
    'visible': true,
    'left': leftX,
    'right': rightX,
    'centerX': (leftX + rightX) / 2,
    'width': rightX - leftX,
    'height': bottom > top ? bottom - top : 0,
    'color': fill.toARGB32(),
    'sampleY': chosenY,
    'inkLuma': fill.computeLuminance(),
  };
}

Future<void> _reach(WidgetTester t, Finder f) async {
  if (f.hitTestable().evaluate().isEmpty) {
    if (f.evaluate().isEmpty) {
      final scroll = find
          .descendant(
            of: find.byType(AppearanceSettingsPage),
            matching: find.byType(Scrollable),
          )
          .first;
      await t.scrollUntilVisible(f, 170, scrollable: scroll, maxScrolls: 30);
    }
    await Scrollable.ensureVisible(t.element(f.first), alignment: .5);
    await qaSettle(t);
  }
  expect(f.hitTestable(), findsOneWidget);
}

void main() {
  for (final spec in [
    (name: '396-light-capsule', narrow: false, dark: false, line: false),
    (name: '396-dark-line', narrow: false, dark: true, line: true),
    (name: '320-200-light-line', narrow: true, dark: false, line: true),
  ]) {
    testWidgets('actual class non-adjacent ink and lock ${spec.name}', (
      t,
    ) async {
      advancedViewport(t, narrow: spec.narrow);
      await advancedCjk(t);
      final sem = t.ensureSemantics();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const ch = MethodChannel('campus.local');
      messenger.setMockMethodCallHandler(
        ch,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(ch, null));
      final store = ForumStore(clock: () => DateTime.utc(2026, 12, 28, 4));
      await t.runAsync(store.load);
      final appearance = AppearanceController.memory(
        initialDark: spec.dark,
        welcomePending: false,
      )..setMotion(MotionStyle.vivid);
      final root = GlobalKey();
      Future<AdvancedShot> shot(String n) =>
          advancedShot(t, root, name: '${spec.name}-$n');
      final trace = <Map<String, Object?>>[];
      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(store: store, appearance: appearance),
          ),
        );
        await qaSettle(t);
        if (spec.line) {
          var entry = find.byTooltip('自定义外观').hitTestable();
          if (entry.evaluate().isEmpty) {
            await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
            await qaSettle(t);
            entry = find.byTooltip('自定义外观').hitTestable();
          }
          expect(entry, findsOneWidget);
          await t.tap(entry);
          await qaSettle(t);
          expect(find.byType(AppearanceSettingsPage), findsOneWidget);
          final line = find.byKey(const Key('appearance-style-line'));
          await _reach(t, line);
          await t.tap(line.hitTestable());
          await qaSettle(t);
          expect(appearance.dock, DockStyle.line);
          // ignore: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member
          await t.binding.handlePopRoute();
          await qaSettle(t);
          expect(find.byType(AppearanceSettingsPage), findsNothing);
        }
        expect(_strip(), findsOneWidget);
        final tabs = t.widget<TabBar>(_strip()).controller!;
        final style = CampusPalette.of(t.element(_strip()));
        final c = ForumStore.tabs.indexOf('本班级');
        final r = ForumStore.tabs.indexOf('为你推荐');
        expect(
          c - r,
          greaterThan(1),
          reason: 'Actual recommendation→class is non-adjacent',
        );
        final shell = t.state<XHomeScaffoldState>(
          find.byType(XHomeScaffold).first,
        );
        Future<void> reachTab(String id) async {
          final x = _tab(id);
          expect(x, findsOneWidget);
          if (x.hitTestable().evaluate().isEmpty) {
            await Scrollable.ensureVisible(t.element(x), alignment: .5);
            await qaSettle(t);
          }
          expect(x.hitTestable(), findsOneWidget);
          expect(t.getSize(x).width, greaterThanOrEqualTo(48 - 1e-6));
          expect(t.getSize(x).height, greaterThanOrEqualTo(48 - 1e-6));
        }

        Future<Map<String, Object?>> sample(String name, int i) async {
          final frame = await shot('$name-${i.toString().padLeft(3, '0')}');
          final strip = t.getRect(_strip());
          Rect? box(Finder f) =>
              f.evaluate().isEmpty ? null : t.getRect(f.first);
          final row = {
            'action': name,
            'frame': i,
            'virtualUs': t.binding.clock.now().microsecondsSinceEpoch,
            'controller': identityHashCode(tabs),
            'index': tabs.index,
            'previousIndex': tabs.previousIndex,
            'changing': tabs.indexIsChanging,
            'clock': tabs.animation!.value,
            'ink': _ink(frame, strip, style.background, spec.line),
            'strip': _rect(strip),
            'label': _rect(box(_label())),
            'lock': _rect(box(_lock())),
            'classTab': _rect(box(_tab('本班级'))),
            'recommendedPage': _rect(box(_channel('为你推荐'))),
            'classPage': _rect(box(_channel('本班级'))),
            'followingPage': _rect(box(_channel('正在关注'))),
            'header': shell.progress.value,
            'dock': shell.navProgress.value,
          };
          trace.add(row);
          return row;
        }

        await reachTab('为你推荐');
        await t.tap(_tab('为你推荐').hitTestable());
        await qaSettle(t);
        expect(tabs.index, r);
        await reachTab('本班级');
        final before = await sample('before', 0);
        final finger = await t.startGesture(
          t.getCenter(_tab('本班级').hitTestable()),
        );
        await t.pump(const Duration(milliseconds: 16));
        await sample('held', 0);
        expect(tabs.index, r);
        await finger.up();
        await t.pump();
        expect(tabs.index, c);
        for (int i = 0; i <= 18; i++) {
          if (i > 0) await t.pump(_step);
          final f = await sample('to-class', i);
          expect(f['index'], c);
          expect(f['controller'], before['controller']);
        }
        await qaSettle(t);
        expect(tabs.index, c);
        expect(tabs.animation!.value, closeTo(c, .001));
        expect(_label(), findsOneWidget);
        expect(_lock(), findsOneWidget);
        final end = await sample('class-settled', 0);
        final ink = end['ink'] as Map<String, Object?>;
        final label = end['label'] as Map<String, Object?>;
        final tab = end['classTab'] as Map<String, Object?>;
        expect(
          ink['visible'],
          true,
          reason: 'Actual selected stroke must be visible',
        );
        final center =
            (ink['centerX'] as double) - (label['centerX'] as double);
        final width = (ink['width'] as double) - (label['width'] as double);
        if (spec.line) {
          if (_candidate) {
            expect(center.abs(), lessThanOrEqualTo(1.25));
            expect(width.abs(), lessThanOrEqualTo(2.1));
          } else {
            expect(
              center.abs(),
              greaterThan(3),
              reason:
                  'Real old line follows entire tab/lock, not two characters',
            );
            expect(
              (ink['centerX'] as double) - (tab['centerX'] as double),
              closeTo(0, 1.8),
            );
          }
        }
        // The real clock and destination page are monotonic, while the
        // old decorative height/width pulse actually restarts at index 1.
        final direct = trace.where((f) => f['action'] == 'to-class').toList();
        double clock(Map<String, Object?> f) => f['clock'] as double;
        Map<String, Object?> mark(Map<String, Object?> f) =>
            f['ink'] as Map<String, Object?>;
        for (var i = 1; i < direct.length; i++) {
          expect(
            clock(direct[i]),
            greaterThanOrEqualTo(clock(direct[i - 1]) - .001),
          );
          final prev = direct[i - 1]['classPage'] as Map<String, Object?>;
          final next = direct[i]['classPage'] as Map<String, Object?>;
          if (prev.isNotEmpty && next.isNotEmpty) {
            expect(
              next['left'] as double,
              lessThanOrEqualTo((prev['left'] as double) + .01),
            );
          }
        }
        // Compare actual ink at each half of the same non-adjacent move.
        // The native geometry may widen once; do not impose a fake second
        // pulse on the marker whenever its clock crosses an intermediate tab.
        final moving = direct
            .where((f) => clock(f) > .2 && clock(f) < 1.8)
            .toList();
        if (!spec.line) {
          final heights = moving.map((f) => mark(f)['height'] as int).toList();
          if (_candidate) {
            expect(
              heights.reduce(math.max) - heights.reduce(math.min),
              lessThanOrEqualTo(1),
            );
            expect(
              heights.reduce(math.min),
              greaterThanOrEqualTo((ink['height'] as int) - 1),
            );
          } else {
            final first = moving
                .where((f) => clock(f) < 1)
                .map((f) => mark(f)['height'] as int)
                .reduce(math.min);
            final second = moving
                .where((f) => clock(f) > 1.2)
                .map((f) => mark(f)['height'] as int)
                .reduce(math.min);
            final midpoint = moving.firstWhere((f) => clock(f) >= 1);
            expect(
              (mark(midpoint)['height'] as int) - first,
              greaterThanOrEqualTo(2),
            );
            expect(
              (mark(midpoint)['height'] as int) - second,
              greaterThanOrEqualTo(2),
            );
          }
        } else if (_candidate) {
          final widths = moving.map((f) => mark(f)['width'] as double).toList();
          expect(
            widths.reduce(math.max) - widths.reduce(math.min),
            lessThanOrEqualTo(3),
          );
        }
        // Ordinary real rapid reversal before the non-adjacent PageView
        // has arrived. Both actual visible pages and indicator are sampled.
        if (!spec.narrow) {
          await reachTab('为你推荐');
          await t.tap(_tab('为你推荐').hitTestable());
          await t.pump();
          for (int i = 0; i < 4; i++) {
            if (i > 0) await t.pump(_step);
            await sample('reverse-travel', i);
          }
          final held = tabs.animation!.value;
          expect(held, inExclusiveRange(r.toDouble(), c.toDouble()));
          await t.tap(_tab('本班级').hitTestable());
          await t.pump();
          expect(tabs.index, c);
          final restart = tabs.animation!.value;
          expect(restart, closeTo(held, .035));
          for (int i = 0; i <= 18; i++) {
            if (i > 0) await t.pump(_step);
            await sample('rapid-back', i);
          }
          await qaSettle(t);
          expect(tabs.index, c);
          expect(tabs.animation!.value, closeTo(c, .001));
          final next = await sample('rapid-settled', 0);
          expect(next['controller'], before['controller']);
        } else {
          await reachTab('为你推荐');
          await t.tap(_tab('为你推荐').hitTestable());
          await qaSettle(t);
          expect(tabs.index, r);
          await reachTab('本班级');
          await t.tap(_tab('本班级').hitTestable());
          await qaSettle(t);
          expect(tabs.index, c);
          await sample('rapid-settled', 0);
        }
        expect(_lock(), findsOneWidget);
        expect(t.takeException(), isNull);
        final dest = Platform.environment['RDFZ_ADVANCED_QA_DIR'];
        if (dest != null)
          File('$dest/${spec.name}-class-trace.json')
            ..createSync(recursive: true)
            ..writeAsStringSync(
              jsonEncode({
                'name': spec.name,
                'centerError': center,
                'widthError': width,
                'trace': trace,
              }),
            );
        debugPrint(
          'CLASS_ACTUAL ${spec.name} line=${spec.line} centerError=$center widthError=$width.',
        );
      } finally {
        sem.dispose();
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        appearance.dispose();
        store.dispose();
      }
    });
  }
}

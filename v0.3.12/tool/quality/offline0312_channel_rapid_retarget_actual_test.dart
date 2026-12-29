// Actual ForumApp, rapid non-adjacent user-selected channels. Test the
// native viewport's rendered panel identities, never just its tab clock.
// No physical display/Android timing claims or external student records.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/x_home_scaffold.dart';
import 'advanced_test_support.dart';

final candidate = Platform.environment['RDFZ_CHANNEL_STABLE_PAGER'] == '1';
const step = Duration(microseconds: 16667);
const recommended = '为你推荐', classId = '本班级', following = '正在关注';
Finder strip() => find.byKey(const Key('channel-scroll-strip'));
Finder tab(String id) => find.byKey(ValueKey('home-channel-$id'));
Finder panel(String id) =>
    find.byKey(ValueKey('channel-page-$id'), skipOffstage: false);
Finder viewport() => find
    .descendant(of: find.byType(XHomeScaffold), matching: find.byType(PageView))
    .first;

Map<String, Object?> rect(Rect? r) => r == null
    ? {}
    : {'left': r.left, 'top': r.top, 'width': r.width, 'height': r.height};

void main() {
  for (final spec in [
    (
      name: '396-light-vivid',
      narrow: false,
      dark: false,
      motion: MotionStyle.vivid,
    ),
    (
      name: '396-dark-quick',
      narrow: false,
      dark: true,
      motion: MotionStyle.quick,
    ),
    (
      name: '320-200-dark-vivid',
      narrow: true,
      dark: true,
      motion: MotionStyle.vivid,
    ),
    (
      name: '320-200-light-reduced',
      narrow: true,
      dark: false,
      motion: MotionStyle.off,
    ),
  ]) {
    testWidgets('actual nonadjacent rapid channel identity ${spec.name}', (
      t,
    ) async {
      advancedViewport(
        t,
        narrow: spec.narrow,
        reduced: spec.motion == MotionStyle.off,
      );
      await advancedCjk(t);
      final sem = t.ensureSemantics();
      const local = MethodChannel('campus.local');
      final m =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(
        local,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => m.setMockMethodCallHandler(local, null));
      final store = ForumStore(clock: () => DateTime.utc(2026, 12, 28, 4));
      await t.runAsync(store.load);
      final a = AppearanceController.memory(
        initialDark: spec.dark,
        welcomePending: false,
      )..setMotion(spec.motion);
      final root = GlobalKey();
      final trace = <Map<String, Object?>>[];
      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(store: store, appearance: a),
          ),
        );
        await qaSettle(t);
        final tabs = t.widget<TabBar>(strip()).controller!;
        final r = ForumStore.tabs.indexOf(recommended),
            c = ForumStore.tabs.indexOf(classId);
        expect(c - r, greaterThan(1));
        Rect? panelRect(String id) =>
            panel(id).evaluate().isEmpty ? null : t.getRect(panel(id).first);
        Future<void> reach(String id) async {
          if (tab(id).hitTestable().evaluate().isEmpty) {
            await Scrollable.ensureVisible(t.element(tab(id)), alignment: .5);
            await qaSettle(t);
          }
          expect(tab(id).hitTestable(), findsOneWidget);
        }

        Future<Map<String, double>> capture(String action, int frame) async {
          final vp = t.getRect(viewport());
          final widths = <String, double>{};
          final positions = <String, Object?>{};
          for (final id in ForumStore.tabs) {
            final box = panelRect(id);
            widths[id] = box != null && box.overlaps(vp)
                ? box.intersect(vp).width
                : 0;
            positions[id] = rect(box);
          }
          trace.add({
            'action': action,
            'frame': frame,
            'virtualUs': t.binding.clock.now().microsecondsSinceEpoch,
            'index': tabs.index,
            'clock': tabs.animation!.value,
            'pageViewport': rect(vp),
            'actualPanel': positions,
            'visibleWidth': widths,
          });
          await advancedShot(
            t,
            root,
            name: '${spec.name}-$action-${frame.toString().padLeft(3, '0')}',
          );
          return widths;
        }

        await reach(classId);
        await t.tap(tab(classId).hitTestable());
        await qaSettle(t);
        expect(tabs.index, c);
        await reach(recommended);
        // Both non-adjacent targets must be real simultaneous controls; do not
        // insert a settling fake movement between the two user taps.
        expect(tab(classId).hitTestable(), findsOneWidget);
        await capture('old-class', 0);
        await t.tap(tab(recommended).hitTestable());
        await t.pump();
        expect(tabs.index, r);
        for (var i = 0; i <= 3; i++) {
          if (i > 0) await t.pump(step);
          await capture('toward-recommended', i);
        }
        final beforeClass = panelRect(classId),
            beforeRecommended = panelRect(recommended);
        final beforeClock = tabs.animation!.value;
        if (spec.motion != MotionStyle.off) {
          expect(beforeClock, inExclusiveRange(r.toDouble(), c.toDouble()));
          expect(beforeClass, isNotNull);
          expect(beforeRecommended, isNotNull);
        }
        expect(tab(classId).hitTestable(), findsOneWidget);
        await t.tap(tab(classId).hitTestable());
        await t.pump();
        expect(tabs.index, c);
        final afterClass = panelRect(classId),
            afterRecommended = panelRect(recommended);
        if (spec.motion != MotionStyle.off)
          expect(tabs.animation!.value, closeTo(beforeClock, .035));
        if (candidate && spec.motion != MotionStyle.off) {
          expect(afterClass, isNotNull);
          expect(afterRecommended, isNotNull);
          expectSameRect(beforeClass!, afterClass!, tolerance: 1);
          expectSameRect(beforeRecommended!, afterRecommended!, tolerance: 1);
        }
        double unrelatedMax = 0, uncoveredMax = 0;
        final vp = t.getRect(viewport());
        for (var i = 0; i <= 18; i++) {
          if (i > 0) await t.pump(step);
          final visible = await capture('return-class', i);
          final unrelated = visible.entries
              .where((e) => e.key != classId && e.key != recommended)
              .fold(0.0, (a, e) => a + e.value);
          final allowed = (visible[classId] ?? 0) + (visible[recommended] ?? 0);
          unrelatedMax = unrelated > unrelatedMax ? unrelated : unrelatedMax;
          final uncovered = vp.width - allowed - unrelated;
          uncoveredMax = uncovered > uncoveredMax ? uncovered : uncoveredMax;
        }
        await qaSettle(t);
        expect(tabs.index, c);
        expect(tabs.animation!.value, closeTo(c, .001));
        expect(panel(classId).hitTestable(), findsOneWidget);
        final out = advancedCaptureDirectory(t);
        if (out != null) {
          out.createSync(recursive: true);
          File('${out.path}/${spec.name}-rapid.json').writeAsStringSync(
            jsonEncode({
              'trace': trace,
              'unrelatedMax': unrelatedMax,
              'uncoveredMax': uncoveredMax,
              'beforeClass': rect(beforeClass),
              'afterClass': rect(afterClass),
              'beforeRecommended': rect(beforeRecommended),
              'afterRecommended': rect(afterRecommended),
            }),
          );
        }
        debugPrint(
          'RAPID_CHANNEL_REAL ${spec.name} unrelatedMax=$unrelatedMax uncoveredMax=$uncoveredMax before=$beforeClass/$beforeRecommended after=$afterClass/$afterRecommended',
        );
        if (candidate) {
          expect(unrelatedMax, lessThanOrEqualTo(1));
          expect(uncoveredMax, lessThanOrEqualTo(1));
        } else if (spec.motion != MotionStyle.off)
          expect(
            unrelatedMax,
            greaterThan(8),
            reason:
                'Baseline native nonadjacent warp should reproduce the unrelated third page flash',
          );
        else
          expect(unrelatedMax, lessThanOrEqualTo(1));
        expect(t.takeException(), isNull);
      } finally {
        sem.dispose();
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        a.dispose();
        store.dispose();
      }
    });
  }
}

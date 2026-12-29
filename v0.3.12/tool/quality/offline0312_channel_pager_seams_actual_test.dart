// Actual ForumApp seam checks for the same known wrong-page regression.
// Public PageView and real user events, no fake page or screenshot layer.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/x_home_scaffold.dart';
import 'advanced_test_support.dart';

const r = '为你推荐', c = '本班级', s = '全校';
const dt = Duration(microseconds: 16667);
Finder tab(String id) => find.byKey(ValueKey('home-channel-$id')).hitTestable();
Finder panel(String id) =>
    find.byKey(ValueKey('channel-page-$id'), skipOffstage: false);
Finder view() => find
    .descendant(of: find.byType(XHomeScaffold), matching: find.byType(PageView))
    .first;
TabController tabs(WidgetTester t) =>
    t.widget<TabBar>(find.byKey(const Key('channel-scroll-strip'))).controller!;
Rect? box(WidgetTester t, String id) =>
    panel(id).evaluate().isEmpty ? null : t.getRect(panel(id).first);

Map<String, double> visible(WidgetTester t, Iterable<String> ids) {
  final viewport = t.getRect(view());
  return {
    for (final id in ids)
      id: (box(t, id)?.intersect(viewport).width ?? 0).clamp(0, viewport.width),
  };
}

void onlyReal(WidgetTester t, Set<String> allowed) {
  final v = visible(t, ForumStore.tabs);
  final actual = v.entries
      .where((x) => allowed.contains(x.key))
      .fold(0.0, (a, b) => a + b.value);
  final unrelated = v.entries
      .where((x) => !allowed.contains(x.key))
      .fold(0.0, (a, b) => a + b.value);
  expect(
    unrelated,
    lessThanOrEqualTo(1),
    reason: 'No unrelated real panel may be exposed',
  );
  expect(
    actual,
    closeTo(t.getRect(view()).width, 1),
    reason: 'No blank or fake content instead of intended real panels',
  );
}

void main() {
  testWidgets(
    'actual third target and native grasp of in-flight nonadjacent channels',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      const local = MethodChannel('campus.local');
      final m =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(
        local,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => m.setMockMethodCallHandler(local, null));
      final sem = t.ensureSemantics();
      final store = ForumStore(clock: () => DateTime.utc(2026, 12, 28, 4));
      await t.runAsync(store.load);
      final appearance = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      )..setMotion(MotionStyle.vivid);
      final root = GlobalKey();
      final trace = <Map<String, Object?>>[];
      Future<void> sample(String action, int i) async {
        final widths = visible(t, ForumStore.tabs);
        final actualLogical =
            ((widths[r] ?? 0) * ForumStore.tabs.indexOf(r) +
                (widths[c] ?? 0) * ForumStore.tabs.indexOf(c)) /
            t.getRect(view()).width;
        if (action.startsWith('grab-')) {
          expect(
            tabs(t).animation!.value,
            closeTo(actualLogical, .055),
            reason:
                'The real top selection clock must follow the two actually visible logical panels including hold, drag, and native release',
          );
        }
        trace.add({
          'action': action,
          'frame': i,
          'virtualUs': t.binding.clock.now().microsecondsSinceEpoch,
          'index': tabs(t).index,
          'clock': tabs(t).animation!.value,
          'visible': widths,
          if (action.startsWith('grab-'))
            'expectedActualLogical': actualLogical,
          if (action.startsWith('grab-'))
            'actualClockError': (tabs(t).animation!.value - actualLogical)
                .abs(),
        });
        await advancedShot(
          t,
          root,
          name: '$action-${i.toString().padLeft(3, '0')}',
        );
      }

      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(store: store, appearance: appearance),
          ),
        );
        await qaSettle(t);
        for (final id in [r, c, s]) expect(tab(id), findsOneWidget);
        await t.tap(tab(c));
        await qaSettle(t);
        await t.tap(tab(r));
        await t.pump();
        await t.pump(dt * 3);
        onlyReal(t, {r, c});
        final beforeR = box(t, r)!, beforeC = box(t, c)!;
        await sample('third-before', 0);
        await t.tap(tab(s));
        await t.pump();
        expect(tabs(t).index, ForumStore.tabs.indexOf(s));
        expectSameRect(beforeR, box(t, r)!, tolerance: 1);
        expectSameRect(beforeC, box(t, c)!, tolerance: 1);
        for (var i = 0; i <= 18; i++) {
          if (i > 0) await t.pump(dt);
          onlyReal(t, {r, c, s});
          await sample('third-turn', i);
        }
        await qaSettle(t);
        expect(panel(s).hitTestable(), findsOneWidget);
        onlyReal(t, {s});
        // Genuine user's finger takes the moving PageView, not a controller jump.
        await t.tap(tab(c));
        await qaSettle(t);
        await t.tap(tab(r));
        await t.pump();
        await t.pump(dt * 3);
        final originalC = box(t, c)!, originalR = box(t, r)!;
        final viewport = t.getRect(view());
        final point = Offset(viewport.center.dx, viewport.top + 230);
        await sample('grab-before', 0);
        final finger = await t.startGesture(point);
        await t.pump();
        expectSameRect(originalC, box(t, c)!, tolerance: 1);
        expectSameRect(originalR, box(t, r)!, tolerance: 1);
        onlyReal(t, {r, c});
        await sample('grab-held', 0);
        // Holding must not let the cancelled animation Future jump its two panels.
        await t.pump(dt * 2);
        expectSameRect(originalC, box(t, c)!, tolerance: 1);
        expectSameRect(originalR, box(t, r)!, tolerance: 1);
        onlyReal(t, {r, c});
        await sample('grab-still-held', 0);
        await finger.moveBy(const Offset(-65, 0));
        await t.pump(dt);
        await sample('grab-drag', 1);
        onlyReal(t, {r, c});
        await finger.moveBy(const Offset(-45, 0));
        await t.pump(dt);
        await sample('grab-drag', 2);
        onlyReal(t, {r, c});
        final moved = box(t, c)!;
        expect(
          moved.left,
          lessThan(originalC.left - 20),
          reason: 'The actual native page must follow the real finger',
        );
        await finger.cancel();
        for (var i = 0; i <= 20; i++) {
          if (i > 0) await t.pump(dt);
          onlyReal(t, {r, c});
          await sample('grab-cancel', i);
        }
        await qaSettle(t);
        final selected = ForumStore.tabs[tabs(t).index];
        expect([r, c], contains(selected));
        expect(panel(selected).hitTestable(), findsOneWidget);
        onlyReal(t, {selected});
        expect(t.takeException(), isNull);
        final out = advancedCaptureDirectory(t);
        if (out != null) {
          out.createSync(recursive: true);
          File(
            '${out.path}/third-grab-seam.json',
          ).writeAsStringSync(jsonEncode(trace));
        }
      } finally {
        sem.dispose();
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        appearance.dispose();
        store.dispose();
      }
    },
  );

  testWidgets('actual revoked private channel during nonadjacent accepted turn', (
    t,
  ) async {
    advancedViewport(t);
    await advancedCjk(t);
    const local = MethodChannel('campus.local');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var disk = '{}';
    m.setMockMethodCallHandler(local, (call) async {
      if (call.method == 'read') return disk;
      if (call.method == 'save') disk = call.arguments as String;
      return null;
    });
    addTearDown(() => m.setMockMethodCallHandler(local, null));
    final store = ForumStore(clock: () => DateTime.utc(2026, 12, 28, 4));
    await t.runAsync(store.load);
    const demo = 'local-demo-photo-community', secret = '摄影社成员真实授权测试正文';
    expect(await store.joinCommunity(demo), isTrue);
    store.addPost(secret, groupId: demo);
    await store.lastSave;
    final a = AppearanceController.memory(
      initialDark: false,
      welcomePending: false,
    )..setMotion(MotionStyle.vivid);
    final root = GlobalKey();
    final sem = t.ensureSemantics();
    try {
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: ForumApp(store: store, appearance: a),
        ),
      );
      await qaSettle(t);
      // Read the actual retained header while the genuine popup is
      // dismissing. The popup choice itself is separately hit-tested.
      XHomeTabBar top() =>
          t.widget<XHomeTabBar>(find.byType(XHomeTabBar).first);
      expect(top().tabIds, contains('community:$demo'));
      expect(find.text(secret), findsNothing);
      await t.tap(find.byKey(const Key('all-home-channels')).hitTestable());
      await qaSettle(t);
      final menu = find.text('校园摄影').hitTestable();
      expect(menu, findsOneWidget);
      await t.tap(menu);
      var accepted = false;
      for (var i = 0; i < 40; i++) {
        await t.pump(dt);
        if (top().tabIds![top().controller!.index] == 'community:$demo' &&
            top().controller!.indexIsChanging) {
          accepted = true;
          break;
        }
      }
      expect(
        accepted,
        isTrue,
        reason:
            'Real user overflow selection accepted while the native page turn is still in flight',
      );
      await advancedShot(t, root, name: 'rapid-revoke-pending');
      expect(await store.leaveCommunity(demo), isTrue);
      await t.pump(); // The first actual frame after revoked authority.
      expect(store.canReadGroupId(demo), isFalse);
      expect(top().tabIds, isNot(contains('community:$demo')));
      expect(find.text(secret, skipOffstage: false), findsNothing);
      expect(panel('community:$demo'), findsNothing);
      await advancedShot(t, root, name: 'rapid-revoke-first');
      await qaSettle(t);
      expect(top().tabIds![top().controller!.index], c);
      expect(find.text(secret, skipOffstage: false), findsNothing);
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

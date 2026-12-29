// Reference-motivated Android predictive Back: actual Settings → Appearance.
// The channel is the SDK's real callback, driven here by deterministic test
// values; the phone's gesture arrow, physical FPS and touch timing are not simulated.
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

import 'offline0312_native_predictive_card_actual_test.dart'
    show dt, nativeBack, settings, appearance, row, values, rectNear;

class _ActivePopVeto extends PopEntry<Object?> {
  @override
  final ValueNotifier<bool> canPopNotifier = ValueNotifier(false);
}

void main() {
  for (final spec in [
    (name: '396-dark', narrow: false, reduced: false, edge: 1),
    (name: '320-200-light', narrow: true, reduced: false, edge: 0),
  ]) {
    testWidgets(
      'actual Android cancel and regrasp settings appearance ${spec.name}',
      (t) async {
        advancedViewport(t, narrow: spec.narrow, reduced: spec.reduced);
        t.view.systemGestureInsets = const FakeViewPadding(left: 44, right: 44);
        await advancedCjk(t);
        final sem = t.ensureSemantics();
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const local = MethodChannel('campus.local');
        messenger.setMockMethodCallHandler(
          local,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(local, null));
        final store = ForumStore();
        await store.load();
        final ac = AppearanceController.memory(
          initialDark: !spec.narrow,
          welcomePending: false,
        )..setMotion(spec.reduced ? MotionStyle.off : MotionStyle.vivid);
        final root = GlobalKey();
        Future<AdvancedShot> shot(String n) =>
            advancedShot(t, root, name: '${spec.name}-$n');
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: ac),
            ),
          );
          await qaSettle(t);
          await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
          await qaSettle(t);
          final drawer = find.byType(Drawer, skipOffstage: false);
          final entry = find.descendant(of: drawer, matching: find.text('设置'));
          if (entry.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              entry,
              160,
              scrollable: find
                  .descendant(of: drawer, matching: find.byType(Scrollable))
                  .first,
            );
          }
          await t.ensureVisible(entry);
          await qaSettle(t);
          expect(entry.hitTestable(), findsOneWidget);
          await t.tap(entry.hitTestable());
          await qaSettle(t);
          final source = t.element(settings());
          final parentRoute = ModalRoute.of(source)!;
          final pv = find
              .descendant(of: settings(), matching: find.byType(Scrollable))
              .first;
          final parentScroll = t.state<ScrollableState>(pv).position;
          if (row().evaluate().isEmpty)
            await t.scrollUntilVisible(row(), 90, scrollable: pv);
          await t.ensureVisible(row());
          await qaSettle(t);
          expect(row().hitTestable(), findsOneWidget);
          final anchor = parentScroll.pixels;
          expect(
            t.semantics.simulatedAccessibilityTraversal().where(
              (n) => n.label.contains('你的账号'),
            ),
            isNotEmpty,
          );
          Future<ModalRoute<dynamic>> open() async {
            expect(row().hitTestable(), findsOneWidget);
            await t.tap(row().hitTestable());
            await qaSettle(t);
            expect(appearance(), findsOneWidget);
            final route = ModalRoute.of(t.element(appearance()))!;
            expect(route.animation!.value, 1);
            expect(route.isCurrent, isTrue);
            return route;
          }

          final route = await open();
          final owner = t.element(appearance());
          final nav = route.navigator!;
          final improved =
              Platform.environment['RDFZ_REGRASP_STAGE'] != 'before';
          final childRect = t.getRect(appearance());
          var n = 0;
          final trace = <Map<String, Object?>>[];
          final out = Platform.environment['RDFZ_ADVANCED_QA_DIR'];
          Future<void> frame(String event, {bool tick = true}) async {
            if (tick) await t.pump(dt);
            final rect = appearance().evaluate().isEmpty
                ? null
                : t.getRect(appearance());
            trace.add({
              'frame': n,
              'event': event,
              'us': t.binding.clock.now().microsecondsSinceEpoch,
              'route': route.animation?.value,
              'rect': rect == null ? null : values(rect),
              'current': route.isCurrent,
              'gesture': nav.userGestureInProgress,
            });
            if (out != null && !spec.narrow) {
              await shot('regrasp-${n.toString().padLeft(3, '0')}');
            }
            n++;
          }

          try {
            await frame('initial', tick: false);
            expect(
              await nativeBack(
                t,
                'startBackGesture',
                edge: spec.edge,
                progress: 0,
              ),
              true,
            );
            for (var i = 1; i <= 7; i++) {
              await nativeBack(
                t,
                'updateBackGestureProgress',
                edge: spec.edge,
                progress: i * .12,
                y: .625 + i * .012,
              );
              await frame('first drag');
            }
            await nativeBack(t, 'cancelBackGesture');
            await frame('release cancel');
            await frame('spring back');
            final atGrab = t.getRect(appearance());
            final v = route.animation!.value;
            expect(v, allOf(greaterThan(.66), lessThan(1)));
            expect(nav.userGestureInProgress, isTrue);
            final grabbed = await nativeBack(
              t,
              'startBackGesture',
              edge: spec.edge,
              progress: 0,
              y: .28,
            );
            expect(grabbed, improved);
            await frame('second touch');
            final grabFrame = t.getRect(appearance());
            if (improved) {
              rectNear(atGrab, grabFrame);
              expect(t.element(appearance()), same(owner));
              expect(row().hitTestable(), findsNothing);
            }
            for (var i = 1; i <= 6; i++) {
              await nativeBack(
                t,
                'updateBackGestureProgress',
                edge: spec.edge,
                progress: i / 6,
                y: .28 + i * .01,
              );
              await frame('second drag');
              if (improved && i == 1) {
                expect(route.animation!.value, lessThan(v));
                expect(
                  t.getRect(appearance()).width,
                  lessThan(grabFrame.width),
                );
              }
            }
            if (improved)
              expect(
                t.getRect(appearance()).width,
                closeTo(.90 * childRect.width, .025),
              );
            // Cancel once more. The SDK sends the gesture to the owning
            // route only; an unclaimed stream gets no synthetic navigation.
            await nativeBack(t, 'cancelBackGesture');
            for (var i = 0; i < 16; i++) await frame('second cancel settle');
            expect(t.element(appearance()), same(owner));
            expect(route.isCurrent, true);
            expect(nav.userGestureInProgress, false);
            rectNear(t.getRect(appearance()), childRect);
            // Reclaiming the in-flight visible pose is not permission to
            // cross an edge, eat the OS button, or bypass local navigation.
            expect(
              await nativeBack(
                t,
                'startBackGesture',
                edge: spec.edge,
                progress: 0,
              ),
              true,
            );
            await nativeBack(
              t,
              'updateBackGestureProgress',
              edge: spec.edge,
              progress: .7,
            );
            await t.pump(dt);
            await nativeBack(t, 'cancelBackGesture');
            await t.pump(dt);
            await t.pump(dt);
            expect(
              await nativeBack(
                t,
                'startBackGesture',
                edge: 1 - spec.edge,
                progress: 0,
              ),
              false,
            );
            expect(
              await nativeBack(t, 'startBackGesture', button: true),
              false,
            );
            final localHistory = LocalHistoryEntry();
            route.addLocalHistoryEntry(localHistory);
            expect(
              await nativeBack(
                t,
                'startBackGesture',
                edge: spec.edge,
                progress: 0,
              ),
              false,
            );
            localHistory.remove();
            // Exercise the deprecated route-level veto explicitly. Its
            // presence is not part of modern popDisposition, so checking
            // only PopScope would not cover this compatibility branch.
            final legacyVeto = () async => false;
            // ignore: deprecated_member_use
            route.addScopedWillPopCallback(legacyVeto);
            try {
              expect(route.popDisposition, RoutePopDisposition.pop);
              expect(route.animation!.value, lessThan(1));
              expect(nav.userGestureInProgress, true);
              expect(
                await nativeBack(
                  t,
                  'startBackGesture',
                  edge: spec.edge,
                  progress: 0,
                ),
                false,
              );
            } finally {
              // ignore: deprecated_member_use
              route.removeScopedWillPopCallback(legacyVeto);
            }
            final modernVeto = _ActivePopVeto();
            route.registerPopEntry(modernVeto);
            try {
              expect(route.popDisposition, RoutePopDisposition.doNotPop);
              expect(route.animation!.value, lessThan(1));
              expect(nav.userGestureInProgress, true);
              expect(
                await nativeBack(
                  t,
                  'startBackGesture',
                  edge: spec.edge,
                  progress: 0,
                ),
                false,
              );
            } finally {
              route.unregisterPopEntry(modernVeto);
              modernVeto.canPopNotifier.dispose();
            }
            await qaSettle(t);
            expect(route.isCurrent, true);
            expect(nav.userGestureInProgress, false);
            // A subsequent new gesture still has exactly one owner, and a
            // commit returns to the real previously visible settings row.
            expect(
              await nativeBack(
                t,
                'startBackGesture',
                edge: spec.edge,
                progress: 0,
              ),
              true,
            );
            await nativeBack(
              t,
              'updateBackGestureProgress',
              edge: spec.edge,
              progress: .90,
            );
            await t.pump(dt);
            if (improved) {
              await nativeBack(t, 'cancelBackGesture');
              await t.pump(dt);
              await t.pump(dt);
              expect(
                await nativeBack(
                  t,
                  'startBackGesture',
                  edge: spec.edge,
                  progress: 0,
                  y: .4,
                ),
                true,
              );
              await nativeBack(
                t,
                'updateBackGestureProgress',
                edge: spec.edge,
                progress: .80,
                y: .45,
              );
              await t.pump(dt);
            }
            await nativeBack(t, 'commitBackGesture');
            await qaSettle(t);
            expect(t.element(settings()), same(source));
            expect(parentRoute.isCurrent, true);
            expect(nav.userGestureInProgress, false);
            expect(row().hitTestable(), findsOneWidget);
            expect(parentScroll.pixels, closeTo(anchor, .025));
            expect(t.takeException(), isNull);
          } finally {
            if (out != null) {
              final dir = Directory(out)..createSync(recursive: true);
              File('${dir.path}/${spec.name}-regrasp.json').writeAsStringSync(
                const JsonEncoder.withIndent('  ').convert(trace),
              );
            }
          }
        } finally {
          sem.dispose();
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          ac.dispose();
          store.dispose();
        }
      },
    );
  }
}

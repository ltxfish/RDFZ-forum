// Actual retained ForumApp routes, original supplied 0.3.12 vs R6 vs restored.
// Same native input, live page geometry and Flutter raster at 16.667ms.
// No external account data, no physical FPS claims.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'advanced_test_support.dart';

const _step = Duration(microseconds: 16667);
final _stage = Platform.environment['RDFZ_TG_RETURN_STAGE'] ?? 'candidate';

Finder _detail({bool offstage = false}) =>
    find.byType(PostDetailScreen, skipOffstage: !offstage);
Finder _home({bool offstage = false}) =>
    find.byType(HomeShell, skipOffstage: !offstage);
Finder _back() => find
    .descendant(of: _detail(), matching: find.byType(BackButton))
    .hitTestable();

Future<Object?> _platform(
  WidgetTester t,
  String method, {
  double? progress,
  bool button = false,
}) async {
  const codec = StandardMethodCodec();
  ByteData? reply;
  final width = t.view.physicalSize.width / t.view.devicePixelRatio;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        'flutter/backgesture',
        codec.encodeMethodCall(
          MethodCall(
            method,
            button
                ? {'progress': 0.0, 'touchOffset': null, 'swipeEdge': 0}
                : progress == null
                ? null
                : {
                    'touchOffset': <double>[width - 11, 290],
                    'progress': progress,
                    'swipeEdge': 1,
                  },
          ),
        ),
        (b) => reply = b,
      );
  return reply == null ? null : codec.decodeEnvelope(reply!);
}

Map<String, Object?> _actualTurn(Finder target) {
  if (target.evaluate().isEmpty) return {};
  final ancestors = find
      .ancestor(
        of: target.first,
        matching: find.byType(ForumPageTurn, skipOffstage: false),
      )
      .evaluate()
      .toList();
  if (ancestors.isEmpty) return {};
  final states = ancestors.map((e) {
    final w = e.widget as ForumPageTurn;
    final strength = ForumPageTurn.paintedShadeStrength(e.findRenderObject()!);
    final q = PageReturnMotion.pose(w.page, w.cover, shadeStrength: strength);
    // Report the actually selected live predictive painter, not the old
    // single-layer formula when the user's new native card gesture is active.
    final card = w.nativeCard;
    return {
      'page': w.page,
      'cover': w.cover,
      'shift': card?.x ?? q.shift,
      'shade': card?.dim ?? q.shade,
      'strength': strength,
      'visible': card != null || q.visible,
      if (card != null)
        'nativeCard': {
          'foreground': card.foreground,
          'scale': card.scale,
          'x': card.x,
          'y': card.y,
          'radius': card.radius,
          'dim': card.dim,
        },
    };
  }).toList();
  states.sort(
    (a, b) => (b['shade']! as double).compareTo(a['shade']! as double),
  );
  return {
    ...states.first,
    'paintOwner': states.every((p) => p['visible'] == true),
    'turns': states,
  };
}

double _ink(AdvancedShot shot, Rect box, bool dark) {
  final r = box.intersect(
    Rect.fromLTWH(0, 0, shot.width.toDouble(), shot.height.toDouble()),
  );
  if (r.isEmpty) return 0;
  double ink = 0;
  var n = 0;
  for (int y = r.top.ceil(); y < r.bottom.floor(); y++) {
    for (int x = r.left.ceil(); x < r.right.floor(); x++) {
      final l = shot.lumaOf(Offset(x + .5, y + .5));
      ink += dark ? l : 1 - l;
      n++;
    }
  }
  return n == 0 ? 0 : ink / n;
}

void main() {
  for (final spec in [
    (name: '396-light', narrow: false, dark: false),
    (name: '320-200-dark', narrow: true, dark: true),
  ]) {
    testWidgets(
      'actual original TG return toolbar system predictive ${spec.name}',
      (t) async {
        advancedViewport(t, narrow: spec.narrow);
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
        final clock = DateTime.utc(2026, 12, 28, 4);
        final store = ForumStore(clock: () => clock);
        await store.load();
        final appearance = AppearanceController.memory(
          initialDark: spec.dark,
          welcomePending: false,
        )..setMotion(MotionStyle.vivid);
        final boundary = GlobalKey();
        final trace = <Map<String, Object?>>[];
        Future<AdvancedShot> capture(String n) =>
            advancedShot(t, boundary, name: '${spec.name}-$n');
        const id = 's7';
        final actual = store.postById(id)!;
        final tile = find.byWidgetPredicate(
          (w) => w is PostTile && w.data.id == id,
        );
        Finder body(Finder scope) => find.descendant(
          of: scope,
          matching: find.text(actual.body, findRichText: true),
        );
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          final homeState = t.state<HomeShellState>(_home());
          final scroll = find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .hitTestable()
              .first;
          final position = t.state<ScrollableState>(scroll).position;
          if (tile.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              tile,
              135,
              scrollable: scroll,
              maxScrolls: 22,
            );
            await qaSettle(t);
          }
          if (body(tile).hitTestable().evaluate().isEmpty) {
            await Scrollable.ensureVisible(
              t.element(tile.first),
              alignment: .45,
            );
            await qaSettle(t);
          }
          expect(body(tile).hitTestable(), findsOneWidget);
          final sourceElement = t.element(tile.hitTestable());
          final origin = position.pixels;
          final sourceRect = t.getRect(body(tile).hitTestable());
          final readySource = await capture('source');
          final baseInk = _ink(readySource, sourceRect, spec.dark);
          expect(baseInk, greaterThan(.01));

          Future<ModalRoute<dynamic>> open(String label) async {
            expect(body(tile).hitTestable(), findsOneWidget);
            await t.tap(body(tile).hitTestable());
            await qaSettle(t);
            final d = _detail();
            expect(d, findsOneWidget);
            expect(t.widget<PostDetailScreen>(d).postId, id);
            expect(_back(), findsOneWidget);
            final route = ModalRoute.of(t.element(d))!;
            expect(route.isCurrent, isTrue);
            expect(route.animation!.value, closeTo(1, .001));
            expect(
              route.reverseTransitionDuration.inMilliseconds,
              _stage == 'r6' ? 175 : 220,
            );
            expect(
              route.transitionDuration.inMilliseconds,
              _stage == 'original' ? 260 : 210,
            );
            await capture('$label-detail-settled');
            return route;
          }

          Future<void> sample(
            String label,
            int i,
            ModalRoute<dynamic> route,
          ) async {
            final d = _detail(offstage: true);
            final detailPose = _actualTurn(d);
            final sourcePose = _actualTurn(_home(offstage: true));
            final shot = await capture(
              '$label-${i.toString().padLeft(3, '0')}',
            );
            Rect? text;
            if (d.evaluate().isNotEmpty &&
                detailPose['paintOwner'] == true &&
                body(d).evaluate().isNotEmpty) {
              text = t.getRect(body(d).first);
            } else if (sourcePose['paintOwner'] == true &&
                body(tile).evaluate().isNotEmpty) {
              text = t.getRect(body(tile).first);
            }
            final entry = <String, Object?>{
              'action': label,
              'frame': i,
              'virtualUs': t.binding.clock.now().microsecondsSinceEpoch,
              'routeValue': d.evaluate().isNotEmpty
                  ? route.animation?.value
                  : null,
              'detail': detailPose,
              'source': sourcePose,
              'detailExists': d.evaluate().isNotEmpty,
              'sourceHit': body(tile).hitTestable().evaluate().isNotEmpty,
              'bodyRect': text?.toString(),
              'ink': text == null ? null : _ink(shot, text, spec.dark),
              'detailCurrent': d.evaluate().isNotEmpty
                  ? route.isCurrent
                  : false,
            };
            trace.add(entry);
          }

          void anchor() {
            expect(_detail(), findsNothing);
            expect(t.state<HomeShellState>(_home()), same(homeState));
            expect(position.pixels, closeTo(origin, .001));
            expect(t.element(tile.hitTestable()), same(sourceElement));
            expectSameRect(
              sourceRect,
              t.getRect(body(tile).hitTestable()),
              tolerance: .75,
            );
          }

          Future<void> reverseFrames(
            String label,
            ModalRoute<dynamic> route,
          ) async {
            await t.pump();
            for (int i = 0; i <= 15; i++) {
              if (i > 0) await t.pump(_step);
              await sample(label, i, route);
            }
            await qaSettle(t);
            anchor();
          }

          // Real visible toolbar press and actual system Back button both use
          // the native route controller, not a fake animation sample.
          var route = await open('toolbar');
          final finger = await t.startGesture(t.getCenter(_back()));
          await t.pump(const Duration(milliseconds: 16));
          await capture('toolbar-held');
          expect(route.isCurrent, isTrue);
          await finger.up();
          await reverseFrames('toolbar', route);
          route = await open('system');
          expect(await _platform(t, 'startBackGesture', button: true), false);
          await _platform(t, 'commitBackGesture');
          await reverseFrames('system', route);

          route = await open('predictive');
          final originalDetail = t.element(_detail());
          expect(await _platform(t, 'startBackGesture', progress: 0), true);
          var i = 0;
          for (final p in [.16, .36, .65, .86]) {
            await _platform(t, 'updateBackGestureProgress', progress: p);
            await t.pump(_step);
            expect(route.isCurrent, isTrue);
            await sample('hold-cancel', i++, route);
          }
          final held = route.animation!.value;
          // Android owns input during a predictive gesture. The concrete
          // BackButton geometry remains mounted, but is correctly not a
          // hit-testable competing action until cancellation settles.
          final mountedBack = find.descendant(
            of: _detail(offstage: true),
            matching: find.byType(BackButton, skipOffstage: false),
          );
          expect(mountedBack, findsOneWidget);
          final heldBack = t.getRect(mountedBack);
          await _platform(t, 'cancelBackGesture');
          await t.pump();
          expect(route.animation!.value, closeTo(held, .001));
          expectSameRect(heldBack, t.getRect(mountedBack), tolerance: .75);
          for (int f = 0; f <= 13; f++) {
            if (f > 0) await t.pump(_step);
            await sample('cancel', f, route);
          }
          await qaSettle(t);
          expect(t.element(_detail()), same(originalDetail));
          expect(_back(), findsOneWidget);
          expect(route.isCurrent, isTrue);
          expect(route.animation!.value, closeTo(1, .001));
          expect(
            Navigator.of(t.element(_detail())).userGestureInProgress,
            isFalse,
          );

          expect(await _platform(t, 'startBackGesture', progress: 0), true);
          i = 0;
          for (final p in [.18, .4, .68, .92]) {
            await _platform(t, 'updateBackGestureProgress', progress: p);
            await t.pump(_step);
            await sample('hold-commit', i++, route);
          }
          final committedStart = route.animation!.value;
          await _platform(t, 'commitBackGesture');
          await t.pump();
          expect(route.animation!.value, closeTo(committedStart, .001));
          for (int f = 0; f <= 15; f++) {
            if (f > 0) await t.pump(_step);
            await sample('commit', f, route);
          }
          await qaSettle(t);
          anchor();
          // An interrupted forward push was never fully settled. It must
          // reverse with its already-painted low strength, not flash into
          // the original stronger *settled return* style mid-gesture.
          await t.tap(body(tile).hitTestable());
          await t.pump();
          for (int f = 0; f < 20 && _back().evaluate().isEmpty; f++) {
            await t.pump(_step);
          }
          expect(_back(), findsOneWidget);
          route = ModalRoute.of(t.element(_detail()))!;
          expect(
            route.animation!.value,
            inExclusiveRange(PageReturnMotion.handoff, 1.0),
          );
          final beforeInterrupt = _actualTurn(_detail());
          expect(beforeInterrupt['strength'], .24);
          await sample('interrupted-push', 0, route);
          final valueBeforeInterrupt = route.animation!.value;
          await t.tap(_back());
          await t.pump();
          expect(route.animation!.value, closeTo(valueBeforeInterrupt, .001));
          expect(
            _actualTurn(_detail(offstage: true))['shade'],
            closeTo(beforeInterrupt['shade'] as double, 1e-9),
          );
          for (int f = 0; f <= 15; f++) {
            if (f > 0) await t.pump(_step);
            await sample('interrupted-return', f, route);
            for (final turn in [
              _actualTurn(_detail(offstage: true)),
              _actualTurn(_home(offstage: true)),
            ]) {
              if (turn['paintOwner'] == true && (turn['shade'] as double) > 0) {
                expect(turn['strength'], .24);
              }
            }
          }
          await qaSettle(t);
          anchor();
          // Buttons have the identical underlying route-clock trajectory.
          List<Map<String, Object?>> series(String n) =>
              trace.where((f) => f['action'] == n).toList();
          final a = series('toolbar'), b = series('system');
          expect(a.length, b.length);
          for (var j = 0; j < a.length; j++) {
            final x = a[j]['routeValue'] as double?,
                y = b[j]['routeValue'] as double?;
            if (x != null && y != null) expect(x, closeTo(y, .005));
          }
          final shades = trace
              .expand(
                (v) => [
                  (v['detail'] as Map)['shade'] ?? 0.0,
                  (v['source'] as Map)['shade'] ?? 0.0,
                ],
              )
              .whereType<double>()
              .toList();
          final peak = shades.reduce((a, b) => a > b ? a : b);
          if (_stage == 'r6')
            expect(peak, inExclusiveRange(.18, .241));
          else
            expect(peak, inExclusiveRange(.72, .941));
          final out = Platform.environment['RDFZ_ADVANCED_QA_DIR'];
          if (out != null)
            File('$out/${spec.name}-return-trace.json')
              ..createSync(recursive: true)
              ..writeAsStringSync(
                jsonEncode({
                  'stage': _stage,
                  'spec': spec.name,
                  'origin': origin,
                  'baseInk': baseInk,
                  'peakShade': peak,
                  'trace': trace,
                }),
              );
          debugPrint(
            'TG_ACTUAL $_stage ${spec.name}: peak=$peak, original anchor=$origin, controls unchanged, actual predictive cancel/commit.',
          );
          expect(t.takeException(), isNull);
        } finally {
          sem.dispose();
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          appearance.dispose();
          store.dispose();
        }
      },
    );
  }
}

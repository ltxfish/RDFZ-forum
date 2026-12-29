// Real offline settings navigation, actual owning route and rendered ink.
// No student records, server or device FPS claims; genuine widget taps and
// platform Back with Flutter test virtual timing.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';
import 'advanced_test_support.dart';

final _candidate = Platform.environment['RDFZ_SETTINGS_ENTRY_CANDIDATE'] == '1';
const _step = Duration(milliseconds: 16);
Finder _settings() => find.byType(SettingsPrivacyPage);
Finder _drawer() => find.byType(Drawer, skipOffstage: false);
Finder _row() => find.byKey(const Key('appearance-custom-entry'));
Finder _label(String name) =>
    find.descendant(of: _settings(), matching: find.text(name));
bool _hit(Finder finder) => finder.hitTestable().evaluate().isNotEmpty;
bool _ownsPaint(Finder target) {
  if (target.evaluate().isEmpty) return false;
  final turns = find
      .ancestor(of: target.first, matching: find.byType(ForumPageTurn))
      .evaluate();
  return turns.isNotEmpty &&
      turns.every((e) {
        final w = e.widget as ForumPageTurn;
        return PageReturnMotion.pose(w.page, w.cover).visible;
      });
}

// Walk the actual render ancestors, stopping before the common live page
// turn. A locally faded/translated settings section is independent of that
// global physical route shade, even if both are visible simultaneously.
Map<String, Object?> _localPaint(WidgetTester t, Finder target) {
  if (target.evaluate().isEmpty) return const {};
  final boundaries = <RenderObject, ForumPageTurn>{};
  for (final e
      in find
          .ancestor(of: target.first, matching: find.byType(ForumPageTurn))
          .evaluate()) {
    final render = e.findRenderObject();
    if (render != null) boundaries[render] = e.widget as ForumPageTurn;
  }
  RenderObject? node = t.renderObject(target.first);
  var alpha = 1.0, dx = 0.0, dy = 0.0, transformDeviation = 0.0;
  final layers = <Map<String, Object?>>[];
  while (node != null && !boundaries.containsKey(node)) {
    if (node is RenderAnimatedOpacity) {
      alpha *= node.opacity.value;
      layers.add({
        'type': 'RenderAnimatedOpacity',
        'value': node.opacity.value,
      });
    } else if (node is RenderOpacity) {
      alpha *= node.opacity;
      layers.add({'type': 'RenderOpacity', 'value': node.opacity});
    } else if (node is RenderFractionalTranslation && node.hasSize) {
      final x = node.translation.dx * node.size.width;
      final y = node.translation.dy * node.size.height;
      dx += x;
      dy += y;
      layers.add({'type': 'RenderFractionalTranslation', 'dx': x, 'dy': y});
    } else if (node is RenderTransform && node.child != null) {
      final actualMatrix = Matrix4.identity();
      node.applyPaintTransform(node.child!, actualMatrix);
      final m = actualMatrix.storage;
      for (var i = 0; i < 16; i++) {
        final expected = i % 5 == 0 ? 1.0 : 0.0;
        transformDeviation += (m[i] - expected).abs();
      }
      layers.add({'type': 'RenderTransform', 'deviation': transformDeviation});
    }
    node = node.parent;
  }
  final turn = node == null ? null : boundaries[node];
  final route = turn == null
      ? null
      : PageReturnMotion.pose(turn.page, turn.cover);
  return {
    'reachedLivePageTurn': turn != null,
    'localAlpha': alpha,
    'localDx': dx,
    'localDy': dy,
    'localTransformDeviation': transformDeviation,
    'routeShade': route?.shade,
    'routeShift': route?.shift,
    'routeVisible': route?.visible,
    'layers': layers,
  };
}

int _strongInk(AdvancedShot shot, Rect? box, Color surface) {
  if (box == null) return 0;
  final viewport = Rect.fromLTWH(
    0,
    0,
    shot.width.toDouble(),
    shot.height.toDouble(),
  );
  final r = viewport.intersect(box);
  if (r.isEmpty) return 0;
  var n = 0;
  for (var y = r.top.ceil(); y < r.bottom.floor(); y++) {
    for (var x = r.left.ceil(); x < r.right.floor(); x++) {
      if (contrastOf(shot.at(Offset(x + .5, y + .5)), surface) >= 4.5) n++;
    }
  }
  return n;
}

Rect? _rect(WidgetTester t, Finder f) =>
    f.evaluate().isEmpty ? null : t.getRect(f.first);
Future<void> _back(WidgetTester t) async {
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  await t.binding.handlePopRoute();
}

void main() {
  for (final spec in [
    (name: 'drawer-light-vivid', drawer: true, narrow: false),
    (name: 'profile-light-vivid', drawer: false, narrow: false),
    (name: 'drawer-dark-320-reduced', drawer: true, narrow: true),
  ]) {
    testWidgets(
      'actual Settings local duplicate layers and early live navigation ${spec.name} ${_candidate ? 'candidate' : 'baseline'}',
      (t) async {
        advancedViewport(t, narrow: spec.narrow, reduced: spec.narrow);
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
          initialDark: spec.narrow,
          welcomePending: false,
        )..setMotion(spec.narrow ? MotionStyle.off : MotionStyle.vivid);
        final root = GlobalKey();
        Future<AdvancedShot> shot(String name) =>
            advancedShot(t, root, name: '${spec.name}-$name');
        final labels = ['你的账号', '外观', '隐私和安全'];
        final surface = spec.narrow ? const Color(0xff1a1b1f) : Colors.white;
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          final shell = t.state<HomeShellState>(find.byType(HomeShell));
          if (!spec.drawer) {
            await t.tap(qaSemanticButton('我的').last);
            await qaSettle(t);
            expect(shell.index, HomeShell.profile);
          }
          final sourceIndex = shell.index;

          Future<Finder> trigger() async {
            expect(shell.index, sourceIndex);
            if (!spec.drawer) {
              expect(find.byType(XProfilePage), findsOneWidget);
              final more = find
                  .descendant(
                    of: find.byType(XProfilePage),
                    matching: qaSemanticButton('更多'),
                  )
                  .hitTestable();
              expect(more, findsOneWidget);
              return more;
            }
            await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
            await qaSettle(t);
            final target = find.descendant(
              of: _drawer(),
              matching: find.text('设置'),
            );
            if (target.evaluate().isEmpty) {
              // Large text makes this actual lazy Drawer item offscreen.
              // Physically scroll the real list into view before tapping.
              await t.scrollUntilVisible(
                target,
                160,
                scrollable: find
                    .descendant(
                      of: _drawer(),
                      matching: find.byType(Scrollable),
                    )
                    .first,
              );
            }
            await t.ensureVisible(target);
            await qaSettle(t);
            expect(target.hitTestable(), findsOneWidget);
            return target.hitTestable();
          }

          Future<void> release(Finder target) async {
            final finger = await t.startGesture(t.getCenter(target));
            await t.pump(_step);
            await finger.up();
            await t.pump();
          }

          final firstTrigger = await trigger();
          await shot('source-before');
          await release(firstTrigger);
          final samples = <Map<String, Object?>>[];
          const saveAt = {
            0,
            16,
            64,
            128,
            176,
            208,
            224,
            304,
            336,
            400,
            448,
            480,
            512,
            576,
            624,
            672,
            720,
            768,
            864,
          };
          for (var i = 0; i <= 54; i++) {
            if (i > 0) await t.pump(_step);
            final ms = i * _step.inMilliseconds;
            final actual = await advancedShot(
              t,
              root,
              name:
                  (saveAt.contains(ms) ||
                      (!spec.narrow &&
                          Platform.environment['RDFZ_SETTINGS_ENTRY_FULL_CAPTURE'] ==
                              '1'))
                  ? '${spec.name}-entry-${ms.toString().padLeft(3, '0')}'
                  : null,
            );
            final page = _settings();
            final live = page.evaluate().isNotEmpty;
            final current =
                live &&
                (ModalRoute.of(t.element(page.first))?.isCurrent ?? false);
            final own = live && _ownsPaint(page);
            final row = _row();
            final ink = <String, int>{
              for (final s in labels)
                s: own ? _strongInk(actual, _rect(t, _label(s)), surface) : 0,
            };
            samples.add({
              'ms': ms,
              'drawer': _drawer().evaluate().isNotEmpty,
              'settingsCurrent': current,
              'settingsOwnsPaint': own,
              'appearanceHit': _hit(row),
              'labelHits': {for (final s in labels) s: _hit(_label(s))},
              'ink': ink,
              'localPaint': own
                  ? {
                      for (final name in labels)
                        name: _localPaint(t, _label(name)),
                    }
                  : const {},
            });
          }
          await qaSettle(t);
          expect(_settings().hitTestable(), findsOneWidget);
          expect(_row().hitTestable(), findsOneWidget);
          final steady = await shot('settings-steady');
          final reference = {
            for (final s in labels)
              s: _strongInk(steady, _rect(t, _label(s)), surface),
          };
          expect(reference['外观'], greaterThan(30));
          expect(reference['你的账号'], greaterThan(30));
          int? first(bool Function(Map<String, Object?>) predicate) {
            for (final f in samples) {
              if (predicate(f)) return f['ms'] as int;
            }
            return null;
          }

          final current = first((f) => f['settingsCurrent'] == true);
          final owner = first((f) => f['settingsOwnsPaint'] == true);
          final hit = first(
            (f) => f['settingsOwnsPaint'] == true && f['appearanceHit'] == true,
          );
          final usable = first((f) {
            final ink = f['ink'] as Map<String, int>;
            return f['settingsOwnsPaint'] == true &&
                f['appearanceHit'] == true &&
                ink['外观']! >= reference['外观']! * .8 &&
                ink['你的账号']! >= reference['你的账号']! * .8;
          });
          expect(current, isNotNull);
          expect(owner, isNotNull);
          expect(hit, isNotNull);
          expect(usable, isNotNull);
          final firstOwnerSample = samples.firstWhere(
            (f) => f['settingsOwnsPaint'] == true,
          );
          final local =
              firstOwnerSample['localPaint']
                  as Map<String, Map<String, Object?>>;
          final ownerInk = firstOwnerSample['ink'] as Map<String, int>;
          for (final name in ['你的账号', '外观']) {
            final pose = local[name]!;
            expect(pose['reachedLivePageTurn'], isTrue);
            expect(pose['routeVisible'], isTrue);
            expect(ownerInk[name], greaterThan(0));
            if (_candidate || spec.narrow) {
              // This is a local-layer requirement. It does not alter or
              // ignore the common route shade's honest measurable tail.
              expect(pose['localAlpha'] as double, closeTo(1, .000001));
              expect(pose['localDx'] as double, closeTo(0, .000001));
              expect(pose['localDy'] as double, closeTo(0, .000001));
              expect(
                pose['localTransformDeviation'] as double,
                closeTo(0, .000001),
              );
            } else {
              // Baseline's real Settings stagger must appear in the actual
              // RenderObject chain, not merely be inferred from source.
              expect(pose['localAlpha'] as double, lessThan(.999));
              expect((pose['localDy'] as double).abs(), greaterThan(.01));
            }
          }
          final baselineDir =
              Platform.environment['RDFZ_SETTINGS_ENTRY_BASELINE_JSON_DIR'];
          if (_candidate && baselineDir != null) {
            final base =
                jsonDecode(
                      File(
                        '$baselineDir/${spec.name}-settings-entry.json',
                      ).readAsStringSync(),
                    )
                    as Map<String, dynamic>;
            expect(owner, base['firstActualPaintOwnerMs']);
            final oldInk = base['firstOwnerInk'] as Map<String, dynamic>;
            final oldLocal =
                base['firstOwnerLocalPaint'] as Map<String, dynamic>;
            for (final name in ['你的账号', '外观']) {
              final oldPose = oldLocal[name] as Map<String, dynamic>;
              expect(
                local[name]!['routeShade'] as double,
                closeTo((oldPose['routeShade'] as num).toDouble(), .000001),
              );
              expect(
                local[name]!['routeShift'] as double,
                closeTo((oldPose['routeShift'] as num).toDouble(), .000001),
              );
              if (spec.narrow) {
                // Disabled motion was already instant locally: do not claim
                // a new timing benefit or change its actual readable ink.
                expect(ownerInk[name], oldInk[name]);
              } else {
                // Shared route timing is identical. Require a material
                // increase in actual high-contrast text at its first owner.
                expect(
                  ownerInk[name]!,
                  greaterThan((oldInk[name] as int) * 1.2),
                );
              }
            }
          }
          // Retain the original meaningful identity fold during an actual
          // finger-driven vertical scroll. Do not confuse this motion with
          // a second decorative entrance of the settings page.
          final scrollable = find
              .descendant(
                of: _settings(),
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Scrollable &&
                      axisDirectionToAxis(w.axisDirection) == Axis.vertical,
                ),
              )
              .first;
          // On the ordinary 396x880 capture all settings actually fit.
          // Verify the unchanged real fold on a legitimate shorter mobile
          // viewport (396x640), without synthetic rows or fake scroll offsets,
          // then restore the original geometry before the early tap journey.
          final originalPhysicalSize = t.view.physicalSize;
          if (t.state<ScrollableState>(scrollable).position.maxScrollExtent <
              100) {
            t.view.physicalSize = Size(
              originalPhysicalSize.width,
              640 * t.view.devicePixelRatio,
            );
            await qaSettle(t);
          }
          final foldViewportDpHeight =
              t.view.physicalSize.height / t.view.devicePixelRatio;
          final position = t.state<ScrollableState>(scrollable).position;
          expect(position.maxScrollExtent, greaterThan(100));
          final viewport = t.getRect(scrollable);
          final gesturePoint = Offset(
            viewport.center.dx,
            viewport.top + viewport.height * .76,
          );
          final identity = _label(store.me.name);
          expect(identity, findsOneWidget);
          expect(position.pixels, closeTo(0, .001));
          final drag = await t.startGesture(gesturePoint);
          // Native ListView uses DragStartBehavior.start: cross actual slop
          // first, then deliver the real finger movement after acquisition.
          await drag.moveBy(const Offset(0, -24));
          await t.pump(_step);
          await drag.moveBy(const Offset(0, -34));
          await t.pump(_step);
          final depth = position.pixels;
          expect(depth, greaterThan(5));
          expect(depth, lessThan(104));
          final folded = _localPaint(t, identity);
          if (spec.narrow) {
            expect(folded['localAlpha'] as double, closeTo(1, .001));
            expect(
              folded['localTransformDeviation'] as double,
              closeTo(0, .001),
            );
          } else {
            expect(
              folded['localAlpha'] as double,
              closeTo(1 - depth / 104, .025),
            );
            expect(folded['localTransformDeviation'] as double, greaterThan(0));
          }
          await shot('actual-identity-fold-held');
          await drag.cancel();
          await qaSettle(t);
          expect(position.pixels, greaterThan(0));
          final reverse = await t.startGesture(gesturePoint);
          await reverse.moveBy(const Offset(0, 24));
          await t.pump(_step);
          await reverse.moveBy(Offset(0, position.pixels + 12));
          await t.pump(_step);
          await reverse.up();
          await qaSettle(t);
          expect(position.pixels, closeTo(0, 1.0));
          final restored = _localPaint(t, identity);
          expect(restored['localAlpha'] as double, closeTo(1, .01));
          expect(
            restored['localTransformDeviation'] as double,
            closeTo(0, 1.0),
          );
          await shot('actual-identity-fold-restored');
          if (t.view.physicalSize != originalPhysicalSize) {
            t.view.physicalSize = originalPhysicalSize;
            await qaSettle(t);
          }
          expect(
            t.state<ScrollableState>(scrollable).position.pixels,
            closeTo(0, 1.0),
          );

          final result = {
            'name': spec.name,
            'firstSettingsCurrentMs': current,
            'firstActualPaintOwnerMs': owner,
            'firstActualAppearanceHitMs': hit,
            'firstActualReadableAndHitMs': usable,
            'strongInkReference': reference,
            'firstOwnerInk': ownerInk,
            'firstOwnerLocalPaint': local,
            'identityRealFingerFold': {
              'viewportDpHeight': foldViewportDpHeight,
              'actualScrollDepthDp': depth,
              'alpha': folded['localAlpha'],
              'matrixDeviation': folded['localTransformDeviation'],
              'restoredScrollDp': position.pixels,
              'restoredAlpha': restored['localAlpha'],
            },
            'initialAbsolute32msHypothesisMet': usable! - hit! <= 32,
            'virtualNotDeviceFps': true,
            'samples': samples,
          };
          print(
            'SETTINGS_ENTRY_LOCAL_REAL ${jsonEncode(Map.of(result)..remove('samples'))}',
          );
          final dir = Platform.environment['RDFZ_ADVANCED_QA_DIR'];
          if (dir != null) {
            File('$dir/${spec.name}-settings-entry.json')
              ..createSync(recursive: true)
              ..writeAsStringSync(
                const JsonEncoder.withIndent('  ').convert(result),
              );
          }

          // Re-enter from the same true origin and activate the real Appearance
          // row at the first measured readable/interactive time, not after a
          // synthetic animation delay or a direct route push.
          await _back(t);
          await qaSettle(t);
          expect(_settings(), findsNothing);
          final secondTrigger = await trigger();
          await release(secondTrigger);
          for (var ms = 0; ms < usable; ms += 16) {
            await t.pump(_step);
          }
          expect(_ownsPaint(_settings()), isTrue);
          expect(_row().hitTestable(), findsOneWidget);
          await shot('actual-early-appearance-tap');
          await t.tap(_row().hitTestable());
          await t.pump();
          await qaSettle(t);
          expect(
            find.byType(AppearanceSettingsPage).hitTestable(),
            findsOneWidget,
          );
          await shot('actual-appearance-open');
          await _back(t);
          await qaSettle(t);
          expect(_settings().hitTestable(), findsOneWidget);
          expect(_row().hitTestable(), findsOneWidget);
          await shot('actual-settings-return');
          await _back(t);
          await qaSettle(t);
          expect(_settings(), findsNothing);
          expect(shell.index, sourceIndex);

          if (spec.drawer) {
            final cancelled = await trigger();
            await release(cancelled);
            if (_drawer().evaluate().isNotEmpty) {
              await _back(t);
              await qaSettle(t);
              expect(_settings(), findsNothing);
              expect(_drawer(), findsNothing);
              expect(shell.index, sourceIndex);
            }
          }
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

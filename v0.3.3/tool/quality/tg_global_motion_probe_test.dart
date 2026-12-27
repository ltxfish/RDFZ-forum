// Real ForumApp routes and Flutter-engine pixels. No Android hardware FPS
// claim: fixed virtual-time samples let us compare exactly the same inputs.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';
import 'advanced_test_support.dart';
import 'global_motion_v4_test.dart' as real;

final _out = Platform.environment['TG_GLOBAL_FRAMES'];
final _strict = Platform.environment['TG_GLOBAL_STRICT'] == '1';
const _step = Duration(microseconds: 33333);

class EngineClip {
  EngineClip(this.t, this.boundary, this.name);
  final WidgetTester t;
  final GlobalKey boundary;
  final String name;
  int number = 0;
  final phases = <String, int>{};
  void mark(String phase) => phases[phase] = number;

  Future<void> frame([Duration duration = _step]) async {
    await t.pump(duration);
    expect(t.takeException(), isNull);
    if (_out != null) {
      await t.runAsync(() async {
        final box =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final img = await box.toImage(pixelRatio: 1.5);
        try {
          final bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!;
          final file = File(
            '$_out/$name/f${number.toString().padLeft(4, '0')}.png',
          );
          file.parent.createSync(recursive: true);
          file.writeAsBytesSync(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          );
        } finally {
          img.dispose();
        }
      });
    }
    number++;
  }

  Future<void> frames(int count) async {
    for (var i = 0; i < count; i++) {
      await frame();
    }
  }

  void save(Map<String, Object?> data) {
    final json = {
      'virtualSampleIntervalUs': _step.inMicroseconds,
      'frames': number,
      'phases': phases,
      ...data,
    };
    if (_out != null) {
      final file = File('$_out/$name/metrics.json');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(json));
    }
    // ignore: avoid_print
    print('TG_GLOBAL $name ${jsonEncode(json)}');
  }
}

Future<(ForumStore, AppearanceController, GlobalKey)> _mount(
  WidgetTester t,
) async {
  await real.viewport(t);
  real.install(t);
  final store = ForumStore();
  await t.runAsync(store.load);
  final a = AppearanceController.memory(
    initialDark: false,
    welcomePending: false,
  );
  final k = GlobalKey();
  await t.pumpWidget(
    RepaintBoundary(
      key: k,
      child: ForumApp(store: store, appearance: a),
    ),
  );
  await real.settle(t);
  return (store, a, k);
}

int pixelDistance(Color a, Color b) =>
    ((a.r - b.r).abs() * 255).round() +
    ((a.g - b.g).abs() * 255).round() +
    ((a.b - b.b).abs() * 255).round();

void main() {
  testWidgets(
    'real bottom compose contact: pointer-local pixels, reversible press, no input activation on cancel',
    (t) async {
      final (s, a, k) = await _mount(t);
      final clip = EngineClip(t, k, 'actual-contact');
      final action = find.byKey(const Key('nav-compose')).hitTestable();
      final contact = find.descendant(
        of: action,
        matching: find.byType(ElasticPress),
      );
      expect(contact, findsOneWidget);
      final box = t.renderObject<RenderElasticPress>(contact);
      final rect = t.getRect(contact);
      expect(rect.width, greaterThanOrEqualTo(48 - 1e-6));
      expect(rect.height, greaterThanOrEqualTo(48 - 1e-6));
      final near = rect.centerLeft + const Offset(8, 0);
      final far = rect.centerRight - const Offset(8, 0);
      final builds = <String, int>{};
      final old = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        old?.call(element, builtOnce);
        final name = element.widget.runtimeType.toString();
        if (name == 'ElasticPress' || name == '_ElasticSurface') {
          builds[name] = (builds[name] ?? 0) + 1;
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = old);
      try {
        clip.mark('before real finger');
        await clip.frames(3);
        final before = await advancedShot(t, k);
        final g = await t.startGesture(near);
        clip.mark('pointer down, no activation');
        await clip.frame(Duration.zero);
        expect(find.byType(ComposeScreen), findsNothing);
        expect(box.contactScale, lessThan(1));
        final down = await advancedShot(t, k);
        final n = pixelDistance(before.at(near), down.at(near));
        final f = pixelDistance(before.at(far), down.at(far));
        expect(n, greaterThan(0));
        if (_strict) {
          expect(f, 0, reason: 'untouched far end must remain the live paper');
        }
        await clip.frames(3);
        clip.mark('cancel and rapid re-contact at far side');
        await g.cancel();
        await clip.frame(const Duration(milliseconds: 30));
        final middle = box.contactScale;
        final beforeRepress = await advancedShot(t, k);
        final second = await t.startGesture(far);
        await clip.frame(Duration.zero);
        final afterRepress = await advancedShot(t, k);
        final originJump = pixelDistance(
          beforeRepress.at(near),
          afterRepress.at(near),
        );
        final farJump = pixelDistance(
          beforeRepress.at(far),
          afterRepress.at(far),
        );
        expect(originJump, lessThanOrEqualTo(2));
        expect(farJump, lessThanOrEqualTo(2));
        expect((box.contactScale - middle).abs(), lessThan(.025));
        expect(t.getRect(contact), rect);
        expect(t.renderObject<RenderElasticPress>(contact), same(box));
        await clip.frames(4);
        await second.cancel();
        await clip.frames(8);
        await t.pumpAndSettle();
        expect(find.byType(ComposeScreen), findsNothing);
        expect(box.contactScale, 1);
        expect(box.contactColor, Colors.transparent);
        expect(t.getRect(contact), rect);
        final contactBuilds = builds.values.fold<int>(0, (a, b) => a + b);
        expect(contactBuilds, 0);
        await t.pump(const Duration(seconds: 2));
        expect(t.binding.hasScheduledFrame, isFalse);
        clip.mark('actual tap opens composer once');
        await t.tap(action);
        await clip.frames(10);
        await real.settle(t);
        expect(find.byType(ComposeScreen), findsOneWidget);
        await t.tap(find.byTooltip('取消').hitTestable().first);
        await real.settle(t);
        expect(find.byType(ComposeScreen), findsNothing);
        clip.save({
          'nearFirstPixelDeltaRGB': n,
          'farFirstPixelDeltaRGB': f,
          'nearRepressJumpRGB': originJump,
          'farRepressJumpRGB': farJump,
          'contactWidgetBuildsBeforeActivation': contactBuilds,
          'target': [rect.width, rect.height],
          'restHasScheduledFrame': false,
          'cancelDidNotActivate': true,
        });
      } finally {
        debugOnRebuildDirtyWidget = old;
        await real.teardown(t, s, a);
      }
    },
  );

  testWidgets(
    'actual settings route: same continuous page geometry and SDK predictive-back cancellation, retained paint',
    (t) async {
      final (s, a, k) = await _mount(t);
      final clip = EngineClip(t, k, 'actual-scene');
      await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
      await real.settle(t);
      final page = find.byType(SettingsPrivacyPage);
      final base = find.byType(HomeShell, skipOffstage: false);
      final counts = <String, int>{};
      final trace = <List<double>>[];
      final old = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        old?.call(element, builtOnce);
        final name = element.widget.runtimeType.toString();
        // ModalRoute itself asks its transition builder to run on every
        // tick. Count its scene wrappers and their own immediate visual
        // nodes, not unrelated post/list/widget builds within the page.
        const wrappers = {
          '_CoveredPlane',
          '_MovingPlaneEdge',
          'SlideTransition',
          '_RoutePlaneTransform',
        };
        var sceneVisual = wrappers.contains(name);
        if (const {
          'FractionalTranslation',
          'Transform',
          'Stack',
          'Positioned',
          'IgnorePointer',
          'ColoredBox',
          'DecoratedBox',
          'CustomPaint',
        }.contains(name)) {
          var depth = 0;
          element.visitAncestorElements((ancestor) {
            if (wrappers.contains(ancestor.widget.runtimeType.toString())) {
              sceneVisual = true;
              return false;
            }
            // The animated wrapper itself emits only a short visual chain.
            // Never attribute the actual page's own nested UI to it.
            return ++depth < 5 &&
                ancestor.widget.runtimeType.toString() != '_SceneTrack';
          });
        }
        if (sceneVisual) counts[name] = (counts[name] ?? 0) + 1;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = old);
      void sample() {
        trace.add([t.getTopLeft(page).dx, t.getCenter(base).dx]);
      }

      try {
        clip.mark('real drawer setting tap');
        await t.tap(find.text('设置').hitTestable().first);
        await clip.frame(Duration.zero);
        await clip.frame();
        expect(page, findsOneWidget);
        sample();
        counts.clear(); // exclude initial route construction.
        for (int i = 0; i < 5; i++) {
          await clip.frame();
          sample();
        }
        final entryBuilds = Map<String, int>.from(counts);
        if (_strict) {
          // The framework's own ModalRoute transition builds still occur;
          // our page trajectory no longer uses SlideTransition, and the
          // remaining render listeners/painters are measured below.
          expect(entryBuilds['SlideTransition'] ?? 0, 0);
        }
        await real.settle(t);
        expect(t.getTopLeft(page).dx, closeTo(0, .1));
        final state = t.element(page);
        clip.mark('platform prediction moves both planes');
        expect(await real.back('startBackGesture', real.event(0)), true);
        await clip.frame(Duration.zero);
        for (final p in [.1, .23, .38, .54, .45, .30]) {
          await real.back('updateBackGestureProgress', real.event(p));
          await clip.frame();
          sample();
          expect(t.getTopLeft(page).dx, closeTo(396 * p, 2));
        }
        final held = t.getTopLeft(page).dx;
        clip.mark('platform cancellation from exact current coordinate');
        await real.back('cancelBackGesture');
        await clip.frame(Duration.zero);
        expect(t.getTopLeft(page).dx, closeTo(held, 1));
        await clip.frames(9);
        await real.settle(t);
        expect(t.element(page), same(state));
        expect(t.getTopLeft(page).dx, closeTo(0, .1));
        await t.pump(const Duration(seconds: 2));
        expect(t.binding.hasScheduledFrame, isFalse);
        clip.mark('platform commit returns original forum');
        expect(await real.back('startBackGesture', real.event(0)), true);
        for (final p in [.14, .30, .50, .72, .90]) {
          await real.back('updateBackGestureProgress', real.event(p));
          await clip.frame();
        }
        await real.back('commitBackGesture');
        await clip.frames(10);
        await real.settle(t);
        expect(page, findsNothing);
        expect(base.hitTestable(), findsOneWidget);
        clip.save({
          'entryAnimatedWrapperBuilds': entryBuilds,
          'entryMeasuredVisualBuildTotal': entryBuilds.values.fold<int>(
            0,
            (a, b) => a + b,
          ),
          'sampledForegroundAndBackgroundX': trace,
          'retainedPageAfterCancel': true,
          'restHasScheduledFrame': false,
        });
      } finally {
        debugOnRebuildDirtyWidget = old;
        await real.teardown(t, s, a);
      }
    },
  );
}

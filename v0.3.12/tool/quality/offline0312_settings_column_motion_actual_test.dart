// Existing settings categories, not new controls. Real dock-style selection
// and real native settings state, sampled at 60Hz host virtual time.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

final candidate = Platform.environment['RDFZ_SETTINGS_COLUMN_CANDIDATE'] == '1';
const step = Duration(microseconds: 16667);
Finder settings() => find.byType(SettingsPrivacyPage);
Finder appearancePage() => find.byType(AppearanceSettingsPage);
Finder choice(DockStyle style) =>
    find.byKey(Key('appearance-style-${style.name}'));
Finder motionChoice(MotionStyle style) =>
    find.byKey(Key('appearance-style-${style.name}'));
bool selectedNow(WidgetTester t, Finder f) =>
    t
        .widget<Semantics>(
          find.descendant(of: f, matching: find.byType(Semantics)).first,
        )
        .properties
        .selected ==
    true;
Rect? actualIndicator(WidgetTester t, Finder choice) {
  final strip = find.ancestor(of: choice, matching: find.byType(Stack)).first;
  final marker = find.descendant(
    of: strip,
    matching: find.byType(AnimatedAlign),
  );
  if (marker.evaluate().isEmpty) return null;
  expect(marker, findsOneWidget);
  final fill = find.descendant(of: marker, matching: find.byType(DecoratedBox));
  expect(fill, findsOneWidget);
  return t.getRect(fill);
}

Future<void> reach(WidgetTester t, Finder page, Finder target) async {
  final scroll = find
      .descendant(of: page, matching: find.byType(Scrollable))
      .first;
  if (target.evaluate().isEmpty) {
    // A real previously visited setting can be above a lazy viewport.
    for (
      int i = 0;
      i < 25 &&
          target.evaluate().isEmpty &&
          t.state<ScrollableState>(scroll).position.pixels > .5;
      i++
    ) {
      await t.drag(scroll, const Offset(0, 260));
      await qaSettle(t);
    }
  }
  if (target.evaluate().isEmpty) {
    await t.scrollUntilVisible(target, 150, scrollable: scroll, maxScrolls: 25);
  }
  await t.ensureVisible(target);
  await qaSettle(t);
  expect(target.hitTestable(), findsOneWidget);
}

// Sample actual painted selection pigment rather than an inferred animation
// value. Take a narrow axis through the real selected area but outside its
// text/check glyphs. The widest contiguous pigment run is the one marker.
Map<String, Object?> readMarker(
  AdvancedShot frame,
  Rect span,
  bool vertical,
  Color expected,
) {
  int d(Color a) =>
      ((a.r - expected.r).abs() * 255 +
              (a.g - expected.g).abs() * 255 +
              (a.b - expected.b).abs() * 255)
          .round();
  final start = (vertical ? span.top : span.left).ceil();
  final end = (vertical ? span.bottom : span.right).floor();
  // In the actual 320/200 rendering, the text occupies the left 60dp
  // and checkmark the rightmost 18dp. The continuous real fill is y303–356
  // at the central scan lines; using x=left+9/12/15 crossed the CJK glyph.
  final lines = <double>[
    if (vertical)
      for (final fraction in [.40, .50, .60]) span.left + span.width * fraction
    else
      for (final delta in [9.0, 12.0, 15.0]) span.top + delta,
  ];
  List<int> best = [];
  var count = 0;
  for (final fixed in lines) {
    final runs = <List<int>>[];
    List<int> run = [];
    for (int v = start; v < end; v++) {
      final point = vertical ? Offset(fixed, v + .5) : Offset(v + .5, fixed);
      if (d(frame.at(point)) <= 6) {
        run.add(v);
      } else if (run.isNotEmpty) {
        runs.add(run);
        run = [];
      }
    }
    if (run.isNotEmpty) runs.add(run);
    for (final r in runs) {
      if (r.length > best.length) {
        best = r;
        count = runs.where((v) => v.length >= 8).length;
      }
    }
  }
  if (best.length < 6) return {'visible': false, 'runs': count};
  return {
    'visible': true,
    'center': (best.first + best.last + 1) / 2,
    'extent': best.length,
    'runs': count,
  };
}

void main() {
  for (final spec in [
    (name: '396-light-vivid', narrow: false, dark: false, reduced: false),
    (name: '320-200-dark-vivid', narrow: true, dark: true, reduced: false),
    (name: '320-200-light-reduced', narrow: true, dark: false, reduced: true),
  ]) {
    testWidgets(
      'actual settings column selected marker and native switch ${spec.name}',
      (t) async {
        advancedViewport(t, narrow: spec.narrow, reduced: spec.reduced);
        await advancedCjk(t);
        final sem = t.ensureSemantics();
        final bus =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const local = MethodChannel('campus.local');
        bus.setMockMethodCallHandler(
          local,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => bus.setMockMethodCallHandler(local, null));
        final oldSaver = MediaPlaybackPreferences.dataSaver.value;
        await MediaPlaybackPreferences.setDataSaver(false);
        final store = ForumStore(clock: () => DateTime.utc(2026, 12, 28, 4));
        await store.load();
        final a = AppearanceController.memory(
          initialDark: spec.dark,
          welcomePending: false,
        )..setMotion(spec.reduced ? MotionStyle.off : MotionStyle.vivid);
        final root = GlobalKey();
        final trace = <Map<String, Object?>>[];
        Future<AdvancedShot> shot(String name) =>
            advancedShot(t, root, name: '${spec.name}-$name');
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: a),
            ),
          );
          await qaSettle(t);
          final header = find.byType(XHomeHeader).first;
          await t.tap(
            find
                .descendant(of: header, matching: find.byTooltip('打开个人菜单'))
                .hitTestable(),
          );
          await qaSettle(t);
          final drawer = find.byType(Drawer, skipOffstage: false);
          final command = find.descendant(
            of: drawer,
            matching: find.text('设置'),
          );
          await reach(t, drawer, command);
          await t.tap(command.hitTestable());
          await qaSettle(t);
          expect(settings(), findsOneWidget);
          // The real switch already changes state upon the accepted tap. Keep
          // its direct response and see its actual pointer feedback separately.
          final saver = find.byKey(const Key('settings-data-saver'));
          await reach(t, settings(), saver);
          await shot('saver-idle');
          final pointer = await t.startGesture(
            t.getCenter(saver.hitTestable()),
          );
          await t.pump(step);
          await shot('saver-held-001');
          await t.pump(step);
          await shot('saver-held-002');
          expect(MediaPlaybackPreferences.dataSaver.value, isFalse);
          await pointer.cancel();
          await qaSettle(t);
          expect(MediaPlaybackPreferences.dataSaver.value, isFalse);
          await t.tap(saver.hitTestable());
          await t.pump();
          expect(MediaPlaybackPreferences.dataSaver.value, isTrue);
          await shot('saver-accepted');
          await qaSettle(t);
          await t.tap(saver.hitTestable());
          await qaSettle(t);
          expect(MediaPlaybackPreferences.dataSaver.value, isFalse);
          final entry = find.byKey(const Key('appearance-custom-entry'));
          await reach(t, settings(), entry);
          await t.tap(entry.hitTestable());
          await qaSettle(t);
          expect(appearancePage(), findsOneWidget);
          await reach(t, appearancePage(), choice(DockStyle.halo));
          // Center the real middle row so both endpoint hit regions are visible.
          await Scrollable.ensureVisible(
            t.element(choice(DockStyle.halo)),
            alignment: .5,
          );
          await qaSettle(t);
          // Actual two endpoints share the same strip, visible together.
          expect(choice(DockStyle.capsule).hitTestable(), findsOneWidget);
          expect(choice(DockStyle.line).hitTestable(), findsOneWidget);
          final first = t.getRect(choice(DockStyle.capsule));
          final second = t.getRect(choice(DockStyle.halo));
          final last = t.getRect(choice(DockStyle.line));
          final vertical =
              (first.center.dy - last.center.dy).abs() >
              (first.center.dx - last.center.dx).abs();
          expect(vertical, spec.narrow);
          // Store actual equal-size rows; no guessed y positions.
          if (vertical) {
            expect(first.height, closeTo(second.height, .5));
            expect(last.height, closeTo(first.height, .5));
          }
          final span = first.expandToInclude(last);
          final p = CampusPalette.of(t.element(appearancePage()));
          final fill = Color.alphaBlend(
            p.selectionAccent.withValues(alpha: .14),
            p.background,
          );
          Future<Map<String, Object?>> sample(String action, int i) async {
            final frame = await shot('$action-${i.toString().padLeft(3, '0')}');
            final m = readMarker(frame, span, vertical, fill);
            final row = {
              'action': action,
              'frame': i,
              'virtualUs': t.binding.clock.now().microsecondsSinceEpoch,
              'selected': a.dock.name,
              'marker': m,
              'actualIndicator': actualIndicator(
                t,
                choice(DockStyle.capsule),
              )?.toString(),
            };
            trace.add(row);
            return m;
          }

          final initial = await sample('before', 0);
          expect(initial['visible'], true);
          final startCenter = vertical ? first.center.dy : first.center.dx;
          final endCenter = vertical ? last.center.dy : last.center.dx;
          expect((initial['center'] as double), closeTo(startCenter, 5));
          await t.tap(choice(DockStyle.line).hitTestable());
          await t.pump();
          expect(a.dock, DockStyle.line);
          expect(selectedNow(t, choice(DockStyle.line)), isTrue);
          expect(selectedNow(t, choice(DockStyle.capsule)), isFalse);
          final frames = <Map<String, Object?>>[];
          for (int i = 0; i <= 20; i++) {
            if (i > 0) await t.pump(step);
            frames.add(await sample('select', i));
          }
          await qaSettle(t);
          final end = await sample('settled', 0);
          expect(end['visible'], true);
          expect(end['center'] as double, closeTo(endCenter, 5));
          final moving = frames
              .where((m) => m['visible'] == true)
              .map((m) => m['center'] as double)
              .toList();
          expect(moving, isNotEmpty);
          if (spec.narrow && !spec.reduced) {
            final between = moving
                .where((x) => x > startCenter + 8 && x < endCenter - 8)
                .length;
            expect(
              between,
              candidate ? greaterThanOrEqualTo(4) : 0,
              reason: candidate
                  ? 'One real indicator travels through intermediate actual positions'
                  : 'Baseline expanded style selection paints only endpoint, unlike ordinary strip',
            );
            if (candidate) {
              expect(
                frames
                    .where((m) => m['visible'] == true)
                    .every((m) => m['runs'] == 1),
                isTrue,
                reason:
                    'Only one actual painted selection surface during the complete move',
              );
              for (var j = 1; j < moving.length; j++)
                expect(moving[j], greaterThanOrEqualTo(moving[j - 1] - 1));
            }
          }
          if (spec.reduced) expect(moving.first, closeTo(endCenter, 5));
          // Quick real reverse must remain actionable; selected index changes
          // immediately, independently of the visual marker's remaining travel.
          await t.tap(choice(DockStyle.capsule).hitTestable());
          await t.pump();
          expect(a.dock, DockStyle.capsule);
          await t.pump(step * 3);
          final reverse = await sample('reverse-held', 0);
          final reverseLayout = actualIndicator(t, choice(DockStyle.capsule));
          await t.tap(choice(DockStyle.line).hitTestable());
          await t.pump();
          expect(a.dock, DockStyle.line);
          final redirected = await sample('redirect', 0);
          if (candidate && !spec.reduced) {
            final redirectedLayout = actualIndicator(
              t,
              choice(DockStyle.capsule),
            );
            expect(reverseLayout, isNotNull);
            expect(redirectedLayout, isNotNull);
            expect(
              (redirectedLayout!.center - reverseLayout!.center).distance,
              lessThanOrEqualTo(2),
            );
            expect(selectedNow(t, choice(DockStyle.line)), isTrue);
          }
          if (candidate &&
              !spec.reduced &&
              reverse['visible'] == true &&
              redirected['visible'] == true) {
            expect(
              (reverse['center'] as double) - (redirected['center'] as double),
              inInclusiveRange(-6, 6),
            );
          }
          await qaSettle(t);
          expect(a.dock, DockStyle.line);
          // Same shared strip also controls actual motion intensity. Test its
          // own accepted semantics, then the real reduction opt-out. No new
          // command and no fallback when the platform has disabled motion.
          if (candidate && !spec.reduced) {
            await reach(t, appearancePage(), motionChoice(MotionStyle.quick));
            await Scrollable.ensureVisible(
              t.element(motionChoice(MotionStyle.quick)),
              alignment: .5,
            );
            await qaSettle(t);
            expect(
              motionChoice(MotionStyle.vivid).hitTestable(),
              findsOneWidget,
            );
            expect(motionChoice(MotionStyle.off).hitTestable(), findsOneWidget);
            final vivid = t.getRect(motionChoice(MotionStyle.vivid));
            final quick = t.getRect(motionChoice(MotionStyle.quick));
            final off = t.getRect(motionChoice(MotionStyle.off));
            if (vertical) {
              expect(vivid.height, closeTo(quick.height, .5));
              expect(off.height, closeTo(quick.height, .5));
            }
            final axis = vertical ? (Offset o) => o.dy : (Offset o) => o.dx;
            final from = axis(vivid.center), to = axis(quick.center);
            expect(
              axis(actualIndicator(t, motionChoice(MotionStyle.vivid))!.center),
              closeTo(from, 1),
            );
            await t.tap(motionChoice(MotionStyle.quick).hitTestable());
            await t.pump();
            expect(a.motion, MotionStyle.quick);
            expect(selectedNow(t, motionChoice(MotionStyle.quick)), isTrue);
            int intermediate = 0;
            for (var i = 0; i <= 12; i++) {
              if (i > 0) await t.pump(step);
              final rect = actualIndicator(t, motionChoice(MotionStyle.vivid))!;
              final x = axis(rect.center);
              if (x > from + 2 && x < to - 2) intermediate++;
              await shot('intensity-quick-${i.toString().padLeft(3, '0')}');
              trace.add({
                'action': 'motion-quick',
                'frame': i,
                'virtualUs': t.binding.clock.now().microsecondsSinceEpoch,
                'selected': a.motion.name,
                'actualCenter': x,
              });
            }
            expect(intermediate, greaterThanOrEqualTo(2));
            await qaSettle(t);
            expect(
              axis(actualIndicator(t, motionChoice(MotionStyle.vivid))!.center),
              closeTo(to, 1),
            );
            await t.tap(motionChoice(MotionStyle.off).hitTestable());
            await t.pump();
            expect(a.motion, MotionStyle.off);
            expect(selectedNow(t, motionChoice(MotionStyle.off)), isTrue);
            expect(
              axis(actualIndicator(t, motionChoice(MotionStyle.vivid))!.center),
              closeTo(axis(off.center), 1),
            );
            await shot('intensity-off-first');
          }
          expect(t.takeException(), isNull);
          final out = advancedCaptureDirectory(t);
          if (out != null) {
            out.createSync(recursive: true);
            File(
              '${out.path}/${spec.name}-column-motion.json',
            ).writeAsStringSync(
              jsonEncode({
                'vertical': vertical,
                'first': first.toString(),
                'last': last.toString(),
                'trace': trace,
              }),
            );
          }
          debugPrint(
            'COLUMN_MARK_REAL ${spec.name} selected immediately, vertical=$vertical, centers=$moving',
          );
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          await MediaPlaybackPreferences.setDataSaver(oldSaver);
          sem.dispose();
          a.dispose();
          store.dispose();
        }
      },
    );
  }
}

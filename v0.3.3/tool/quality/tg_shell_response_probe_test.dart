// Actual app entry and virtual 16/20 ms engine frames. No physical FPS claim.
// This probe compiles on both v10.1 baseline and the candidate; after-only
// assertions use actual named paint nodes added by the candidate.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/x_bottom_nav.dart';
import 'package:tweaxy/widgets/x_icons.dart';
import 'advanced_test_support.dart';

Finder nav(String label) => qaSemanticButton(label).last;
Finder field() =>
    find.byKey(const Key('search-live-field')).hitTestable().first;
Finder editor() => find
    .descendant(
      of: find.byKey(const Key('search-editor')),
      matching: find.byType(TextField),
    )
    .hitTestable();
Finder clear() => find.byTooltip('清除搜索').hitTestable();
Finder menu() => find
    .byWidgetPredicate(
      (w) => w is PopupMenuButton<dynamic> && w.tooltip == '其他分区与排序',
    )
    .hitTestable()
    .first;
Finder activeNav(WidgetTester t) => find
    .byWidgetPredicate(
      (w) => w is XBottomNav && w.currentIndex == motion(t).selected,
    )
    .first;
ShellNavMotion motion(WidgetTester t) =>
    t.widget<ShellNavMotion>(find.byType(ShellNavMotion));
double clearScale(WidgetTester t) => t
    .widget<Transform>(find.byKey(const Key('search-clear-scale')))
    .transform
    .storage[0];
bool get revised => Platform.environment['TG_SHELL_VARIANT'] != 'before';

class Harness {
  Harness(this.store, this.appearance, this.boundary);
  final ForumStore store;
  final AppearanceController appearance;
  final GlobalKey boundary;
  static Future<Harness> mount(
    WidgetTester t, {
    bool narrow = false,
    bool reduced = false,
  }) async {
    advancedViewport(t, narrow: narrow, reduced: reduced);
    await advancedCjk(t);
    const c = MethodChannel('campus.local');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      c,
      (call) async => call.method == 'read' ? '{}' : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(c, null));
    final store = ForumStore(),
        a = AppearanceController.memory(
          initialDark: false,
          welcomePending: false,
        );
    await t.runAsync(store.load);
    final boundary = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: ForumApp(store: store, appearance: a),
      ),
    );
    await qaSettle(t);
    for (final e in find.byType(Image).evaluate()) {
      await t.runAsync(() => precacheImage((e.widget as Image).image, e));
    }
    // BoundedPhoto's real fade-in needs virtual time after decode.
    await t.pump(const Duration(milliseconds: 160));
    await qaSettle(t);
    return Harness(store, a, boundary);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    appearance.dispose();
    store.dispose();
  }
}

class Recorder {
  Recorder(this.t, this.h);
  final WidgetTester t;
  final Harness h;
  final path = Platform.environment['TG_SHELL_DIR'];
  final names = <String>[];
  Future<void> shot(String name) async {
    if (path == null) return;
    Directory(path!).createSync(recursive: true);
    final rb =
        h.boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await t.runAsync(() async {
      final image = await rb.toImage(pixelRatio: 1.25);
      try {
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        File('$path/$name.png').writeAsBytesSync(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
      } finally {
        image.dispose();
      }
    });
    names.add('$name.png');
  }

  void save(Map<String, Object> data) {
    if (path == null) return;
    File(
      '$path/metrics.json',
    ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(data));
    File('$path/frames.json').writeAsStringSync(jsonEncode(names));
  }
}

/// New actual home uses Flutter's scrollable TabBar and paints the stroke
/// from XSelectionStroke. Read its real engine raster center rather than
/// needing a hidden test-only indicator widget. Legacy compact capture can
/// still use its actual positioned render box.
Future<double> channelInkCenter(WidgetTester t, Harness h) async {
  final legacy = find.byKey(const Key('home-channel-indicator'));
  if (legacy.evaluate().isNotEmpty) return t.getRect(legacy.first).center.dx;
  final strip = find.byKey(const Key('channel-scroll-strip'));
  expect(strip, findsOneWidget);
  final bounds = t.getRect(strip);
  final bg = CampusPalette.of(t.element(strip)).headerBg.computeLuminance();
  final shot = await advancedShot(t, h.boundary);
  final hits = <int>[];
  final y = bounds.bottom - XSelectionStroke.bottomInset - 1;
  for (var x = bounds.left.ceil() + 2; x < bounds.right.floor() - 2; x++) {
    final color = shot.at(Offset(x.toDouble(), y));
    if ((color.computeLuminance() - bg).abs() > .10) hits.add(x);
  }
  expect(
    hits.length,
    greaterThan(4),
    reason: 'actual painted selection stroke',
  );
  return (hits.first + hits.last) / 2;
}

void main() {
  testWidgets(
    'actual shell: keep menu and editor stable, retarget nav and clear ink',
    (t) async {
      final h = await Harness.mount(t);
      final r = Recorder(t, h);
      final metrics = <String, Object>{};
      final bar = find.byType(XHomeTabBar).hitTestable().first;
      final ctrl = t.widget<XHomeTabBar>(bar).controller!;
      final initial = ctrl.index;
      final start = await channelInkCenter(t, h);
      final menuObjects = Set<Widget>.identity()..add(t.widget(menu()));
      final finger = await t.startGesture(
        t.getCenter(find.byType(TabBarView).hitTestable().first),
      );
      for (var i = 0; i < 7; i++) {
        await finger.moveBy(const Offset(-18, 0));
        await t.pump(const Duration(milliseconds: 16));
        menuObjects.add(t.widget(menu()));
        if (i == 2 || i == 6) await r.shot('channel-forward-$i');
      }
      expect(
        ctrl.animation!.value,
        inExclusiveRange(initial.toDouble(), initial + 1.0),
      );
      final middle = await channelInkCenter(t, h);
      expect(middle, greaterThan(start));
      for (var i = 0; i < 7; i++) {
        await finger.moveBy(const Offset(18, 0));
        await t.pump(const Duration(milliseconds: 16));
        menuObjects.add(t.widget(menu()));
        if (i == 2 || i == 6) await r.shot('channel-reverse-$i');
      }
      expect(await channelInkCenter(t, h), lessThan(middle));
      await t.pump(const Duration(milliseconds: 180));
      await finger.up();
      await qaSettle(t);
      expect(ctrl.index, initial);
      expect(await channelInkCenter(t, h), closeTo(start, 1));
      metrics['channelMenuDistinctWidgets14DragFrames'] = menuObjects.length;
      if (revised) expect(menuObjects.length, 1);

      await r.shot('nav-initial');
      await t.tap(nav('搜索'));
      await t.pump();
      expect(motion(t).selected, HomeShell.search);
      final initialNavWeights = <double>[];
      final navIcons = Set<Widget>.identity(),
          navPaints = Set<Widget>.identity();
      var maxNavOpacity = 0;
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 16));
        initialNavWeights.add(motion(t).weight(HomeShell.search));
        navIcons.addAll(
          t.widgetList<XIcon>(
            find.descendant(of: activeNav(t), matching: find.byType(XIcon)),
          ),
        );
        navPaints.addAll(
          t.widgetList<CustomPaint>(
            find.descendant(
              of: activeNav(t),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is CustomPaint &&
                    w.key is ValueKey &&
                    (w.key as ValueKey).value.toString().startsWith(
                      'shell-nav-ink-',
                    ),
              ),
            ),
          ),
        );
        final opacity = find
            .descendant(of: activeNav(t), matching: find.byType(Opacity))
            .evaluate()
            .length;
        if (opacity > maxNavOpacity) maxNavOpacity = opacity;
        await r.shot('nav-search-$i');
      }
      expect(initialNavWeights.first, greaterThan(0));
      expect(initialNavWeights.last, greaterThan(initialNavWeights.first));
      final before = List<double>.generate(4, motion(t).weight);
      final navRect = t.getRect(nav('我的'));
      expect(navRect.height, greaterThanOrEqualTo(48 - 1e-6));
      await t.tap(nav('我的'));
      await t.pump();
      final after = List<double>.generate(4, motion(t).weight);
      for (var i = 0; i < 4; i++) {
        expect(after[i], closeTo(before[i], .03));
      }
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 16));
        await r.shot('nav-retarget-$i');
      }
      await qaSettle(t);
      expect(motion(t).selected, HomeShell.profile);
      metrics['navSearchWeights16ms'] = initialNavWeights;
      metrics['navRetargetBefore'] = before;
      metrics['navRetargetAfter'] = after;
      metrics['navDistinctIconWidgets4AnimationFrames'] = navIcons.length;
      metrics['navDistinctInkPaintWidgets4AnimationFrames'] = navPaints.length;
      metrics['navMaxWidgetOpacity4AnimationFrames'] = maxNavOpacity;
      if (revised) {
        expect(navPaints.length, 2);
        expect(navIcons.length, 2);
        expect(maxNavOpacity, 0);
      }

      await t.tap(nav('搜索'));
      await qaSettle(t);
      final closed = t.getRect(field());
      await r.shot('search-closed');
      await t.tap(field());
      await t.pump();
      final editorObjects = Set<Widget>.identity()
        ..add(t.widget(find.byKey(const Key('search-editor'))));
      final widths = <double>[t.getRect(field()).width];
      for (var i = 0; i < 7; i++) {
        await t.pump(const Duration(milliseconds: 16));
        editorObjects.add(t.widget(find.byKey(const Key('search-editor'))));
        widths.add(t.getRect(field()).width);
        if (i % 2 == 0) await r.shot('search-expand-$i');
      }
      expect(widths.first, closeTo(closed.width, 1));
      expect(widths.last, greaterThan(widths.first));
      await qaSettle(t);
      expect(t.getRect(field()).width, closeTo(closed.width + 36, 1));
      expect(t.widget<TextField>(editor()).focusNode!.hasFocus, isTrue);
      metrics['nativeEditorDistinctWidgets8ChromeFrames'] =
          editorObjects.length;
      metrics['searchFieldWidths16ms'] = widths;
      if (revised) expect(editorObjects.length, 1);

      expect(clear(), findsNothing);
      await t.enterText(editor(), '月');
      await t.pump();
      await t.pump(const Duration(milliseconds: 16));
      expect(clear(), findsOneWidget);
      final target = t.getRect(clear());
      metrics['clearTargetDp'] = [target.width, target.height];
      if (revised) {
        expect(target.width, greaterThanOrEqualTo(48 - 1e-6));
        expect(target.height, greaterThanOrEqualTo(48 - 1e-6));
      }
      final scaleIn = revised ? clearScale(t) : 1.0;
      await r.shot('clear-in');
      await t.tap(clear());
      await t.pump();
      expect(t.widget<TextField>(editor()).controller!.text, isEmpty);
      expect(clear(), findsNothing);
      expect(t.widget<TextField>(editor()).focusNode!.hasFocus, isTrue);
      final same = revised ? clearScale(t) : 1.0;
      if (revised) expect(same, closeTo(scaleIn, .001));
      await t.pump(const Duration(milliseconds: 16));
      final retreat = revised ? clearScale(t) : 1.0;
      await r.shot('clear-retreat');
      await t.enterText(editor(), '月亮');
      await t.pump();
      final retarget = revised ? clearScale(t) : 1.0;
      if (revised) {
        expect(retreat, lessThan(same));
        expect(retarget, closeTo(retreat, .001));
      }
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 16));
        await r.shot('clear-retarget-$i');
      }
      await qaSettle(t);
      final end = revised ? clearScale(t) : 1.0;
      if (revised) expect(end, closeTo(1, .001));
      metrics['clearScaleInRetarget'] = [scaleIn, same, retreat, retarget, end];
      expect(t.widget<TextField>(editor()).controller!.text, '月亮');
      await Navigator.of(t.element(find.byType(HomeShell))).maybePop();
      await qaSettle(t);
      expect(editor(), findsNothing);
      await t.tap(nav('首页'));
      await qaSettle(t);

      // Drawer remains the native Scaffold's real input owner; no new gesture.
      final drawerButton = find.byTooltip('打开个人菜单').hitTestable().first;
      await t.tap(drawerButton);
      await qaSettle(t);
      expect(find.byType(Drawer).hitTestable(), findsOneWidget);
      await Navigator.of(t.element(find.byType(HomeShell))).maybePop();
      await qaSettle(t);
      expect(find.byType(Drawer).hitTestable(), findsNothing);
      expect(t.takeException(), isNull);
      final idleObjects = Set<Widget>.identity();
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 16));
        idleObjects.add(t.widget(menu()));
      }
      metrics['channelMenuDistinctWidgetsIdle6Frames'] = idleObjects.length;
      expect(idleObjects.length, 1);
      r.save(metrics);
      await h.close(t);
    },
  );

  testWidgets(
    'actual narrow reduced-motion shell: clear remains immediate and accessible',
    (t) async {
      final h = await Harness.mount(t, narrow: true, reduced: true);
      await t.tap(nav('搜索'));
      await qaSettle(t);
      await t.tap(field());
      await qaSettle(t);
      expect(t.widget<TextField>(editor()).focusNode!.hasFocus, isTrue);
      await t.enterText(editor(), '月亮');
      await t.pump();
      expect(clear(), findsOneWidget);
      if (revised) {
        expect(t.getSize(clear()).width, greaterThanOrEqualTo(48 - 1e-6));
        expect(t.getSize(clear()).height, greaterThanOrEqualTo(48 - 1e-6));
        expect(clearScale(t), 1);
      }
      await t.tap(clear());
      await t.pump();
      expect(t.widget<TextField>(editor()).controller!.text, isEmpty);
      expect(clear(), findsNothing);
      expect(t.widget<TextField>(editor()).focusNode!.hasFocus, isTrue);
      await Navigator.of(t.element(find.byType(HomeShell))).maybePop();
      await qaSettle(t);
      expect(editor(), findsNothing);
      await t.tap(nav('首页'));
      await qaSettle(t);
      await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
      await qaSettle(t);
      expect(find.byType(Drawer).hitTestable(), findsOneWidget);
      await Navigator.of(t.element(find.byType(HomeShell))).maybePop();
      await qaSettle(t);
      expect(t.takeException(), isNull);
      await h.close(t);
    },
  );
}

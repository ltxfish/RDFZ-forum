// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/widgets/x_home_scaffold.dart';
import 'advanced_test_support.dart'
    show advancedCaptureTimestamp, advancedWriteCaptureTimestamp;

const _head = '周五的读书交流';
const _long = '长文阅读实验：第二段讲校园生活。';
final _longBody = List.filled(20, _long).join();
const _local = MethodChannel('motion.feed.test');
final _capture = Platform.environment['RDFZ_FEED_MOTION'];
final _stillDir = Platform.environment['RDFZ_FEED_STILLS'];
final _before = Platform.environment['RDFZ_0312_REFRESH_VARIANT'] == 'before';
final _root = GlobalKey();
late DateTime _now;
bool _fontsLoaded = false;
final _haptic = <String>[];

class _ReviewGate implements CampusReviewGateway {
  final calls = <CampusReviewInput>[];
  Completer<CampusVerdict>? current;
  @override
  Future<CampusVerdict> review(CampusReviewInput input) {
    calls.add(input);
    current = Completer<CampusVerdict>();
    return current!.future;
  }
}

Future<void> _loadFonts(WidgetTester t) async {
  if ((_capture == null && _stillDir == null) || _fontsLoaded) return;
  final folder = Platform.environment['CJK_FONT_DIR'] ?? '';
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '';
  await t.runAsync(() async {
    for (final family in [
      'Roboto',
      'MiSans',
      'Noto Sans CJK SC',
      'NotoSansSC',
      'sans-serif',
      'FlutterTest',
      'MaterialIcons',
    ]) {
      final files = family == 'MaterialIcons'
          ? ['$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']
          : ['$folder/NotoSansSC-Regular.otf', '$folder/NotoSansSC-Bold.otf'];
      final loader = FontLoader(family);
      var loaded = false;
      for (final name in files) {
        final file = File(name);
        if (!file.existsSync()) continue;
        loader.addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())),
        );
        loaded = true;
      }
      if (!loaded)
        throw StateError(
          'Actual frame capture requires loaded CJK/material font: $family',
        );
      await loader.load();
    }
  });
  _fontsLoaded = true;
}

Future<(ForumStore, AppearanceController, Post?)> _setup(
  WidgetTester t, {
  bool dark = false,
  _ReviewGate? gateway,
  bool reduced = false,
  bool render = false,
}) async {
  _now = DateTime.now().add(const Duration(days: 7));
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = const Size(396 * 2, 880 * 2);
  t.view.padding = const FakeViewPadding(top: 48, bottom: 36);
  t.view.viewPadding = const FakeViewPadding(top: 48, bottom: 36);
  addTearDown(t.view.reset);
  if (reduced) {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    _local,
    (call) async => call.method == 'read' ? '{}' : null,
  );
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate')
      _haptic.add('${call.arguments}');
    return null;
  });
  _haptic.clear();
  addTearDown(() {
    messenger.setMockMethodCallHandler(_local, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });
  final store = ForumStore(
    channel: _local,
    clock: () => _now,
    classDwell: const Duration(hours: 2),
    campusReviewer: gateway,
  );
  await store.load();
  Post? candidate;
  if (gateway != null) {
    candidate = store.addPost('真实审核路径 · 本班候选', board: '全校');
  }
  for (int i = 0; i < 30; i++) {
    store.posts.add(
      Post(
        id: 'motion-row-$i',
        authorId: 'read',
        board: '本班级',
        classId: ForumStore.demoClass,
        body: i == 0
            ? _head
            : i == 1
            ? _longBody
            : '阅读位置 $i · 本班活动分享。',
        timeLabel: '刚刚',
        likes: i == 0 ? 0 : i,
        at: _now.millisecondsSinceEpoch + (30 - i) * 1000,
      ),
    );
  }
  final appearance = AppearanceController.memory(
    initialDark: dark,
    welcomePending: false,
  );
  if (render) await _loadFonts(t);
  await t.pumpWidget(
    RepaintBoundary(
      key: _root,
      child: ForumApp(store: store, appearance: appearance),
    ),
  );
  await t.pump();
  await t.pump(const Duration(seconds: 2));
  await t.pumpAndSettle();
  final classTab = find.text('本班').hitTestable();
  if (classTab.evaluate().isNotEmpty) {
    await t.tap(classTab.first);
    await t.pumpAndSettle();
  }
  expect(find.text(_head), findsOneWidget);
  if (gateway != null) _now = _now.add(const Duration(hours: 3));
  _haptic.clear();
  addTearDown(() {
    appearance.dispose();
    store.dispose();
  });
  return (store, appearance, candidate);
}

Finder _row(int index) => find.byKey(ValueKey('post-motion-row-$index'));

XPullToRefreshState _pull(WidgetTester t) => t.state(
  find
      .ancestor(of: find.text(_head), matching: find.byType(XPullToRefresh))
      .first,
);

ScrollPosition _position(WidgetTester t) => t
    .state<ScrollableState>(
      find
          .ancestor(
            of: _row(0),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Scrollable &&
                  axisDirectionToAxis(w.axisDirection) == Axis.vertical,
            ),
          )
          .first,
    )
    .position;

Future<void> _move(
  WidgetTester t,
  TestGesture finger,
  int frames,
  double dp, {
  Future<void> Function()? capture,
}) async {
  for (int i = 0; i < frames; i++) {
    await finger.moveBy(Offset(0, dp));
    await t.pump(const Duration(microseconds: 16667));
    if (capture != null) await capture();
  }
}

Future<void> _shot(
  WidgetTester t,
  String name,
  String? folder, {
  double ratio = 1.3,
}) async {
  if (folder == null) return;
  final sampleClock = advancedCaptureTimestamp(t);
  await t.runAsync(() async {
    final r =
        _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await r.toImage(pixelRatio: ratio);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$folder/$name.png');
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(
        bytes!.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      advancedWriteCaptureTimestamp(file, sampleClock);
    } finally {
      image.dispose();
    }
  });
}

Future<void> _finish(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump();
}

Finder _mark() => find.descendant(
  of: find.ancestor(of: _row(0), matching: find.byType(XPullToRefresh)).first,
  matching: find.byKey(const ValueKey('rdfz-pull-mark')),
);
double _morph(WidgetTester t) {
  if (_before) return 0;
  final dynamic p = t.widget<CustomPaint>(_mark()).painter;
  return p.resultMorphProgress as double;
}

Color _resultInk(WidgetTester t) {
  final dynamic p = t.widget<CustomPaint>(_mark()).painter;
  return p.resultInk as Color;
}

Finder _notice() => find.byKey(const ValueKey('refresh-header-feedback'));
Finder _receipt() => find.byKey(const ValueKey('local-receipt'));
Finder _tab(String label) => find
    .descendant(of: find.byType(XHomeTabBar), matching: find.text(label))
    .hitTestable();
Finder _markTap() => find.byKey(const Key('home-mark-tap')).hitTestable();
Finder _search() => find
    .descendant(of: find.byType(XHomeHeader), matching: find.byTooltip('搜索'))
    .hitTestable();
Finder _avatar() => find
    .descendant(
      of: find.byType(XHomeHeader),
      matching: find.byTooltip('打开个人菜单'),
    )
    .hitTestable();

Future<void> _startReal(
  WidgetTester t,
  _ReviewGate gate,
  int expected, {
  bool narrow = false,
}) async {
  final finger = await t.startGesture(
    Offset(narrow ? 160 : 210, narrow ? 290 : 245),
  );
  await _move(t, finger, 11, 28);
  expect(_pull(t).armed, isTrue);
  expect(gate.calls, hasLength(expected - 1));
  await finger.up();
  await t.pump();
  expect(gate.calls, hasLength(expected));
  expect(_pull(t).refreshing, isTrue);
}

Future<void> _awaitActualAckPaint(WidgetTester t, String label) async {
  final clock = t.binding.clock.now();
  final scaffold = t.state<XHomeScaffoldState>(find.byType(XHomeScaffold));
  debugPrint(
    'R6_HEADER_ACK_FIRST $label progress=${scaffold.progress.value} notice=${_notice().evaluate().length} fallback=${_receipt().evaluate().length} widgetFailed=${t.widget<XHomeHeader>(find.byType(XHomeHeader)).refreshFailed}',
  );
  if (_notice().evaluate().isEmpty) {
    // A result can finish its async save after the current test build. The
    // immediately requested next build is sampled at the SAME clock time;
    // no artificial milliseconds or additional minimum display delay.
    await t.pump(Duration.zero);
  }
  expect(t.binding.clock.now(), clock);
  debugPrint(
    'R6_HEADER_ACK_PAINT $label progress=${scaffold.progress.value} notice=${_notice().evaluate().length} fallback=${_receipt().evaluate().length}',
  );
}

void _expectHeaderStatus(
  WidgetTester t,
  bool narrow,
  Map<String, Rect> before,
) {
  final n = _notice();
  expect(n, findsOneWidget);
  expect(_receipt(), findsNothing);
  final sem = t.widget<Semantics>(n);
  expect(sem.properties.label, '刷新失败，请重试');
  expect(sem.properties.liveRegion, isTrue);
  expect(sem.properties.onTap, isNull);
  final statusText = find.descendant(of: n, matching: find.byType(Text));
  expect(statusText, findsOneWidget);
  final visible = t.widget<Text>(statusText).data;
  expect(visible, anyOf('刷新失败', '刷新失败，请重试'));
  if (narrow) expect(visible, '刷新失败');
  final rich = find.descendant(of: statusText, matching: find.byType(RichText));
  expect(rich, findsOneWidget);
  final paragraph = t.renderObject<RenderParagraph>(rich);
  expect(paragraph.didExceedMaxLines, isFalse);
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(
      baseOffset: 0,
      extentOffset: paragraph.text.toPlainText().length,
    ),
  );
  expect(boxes.map((b) => b.top.round()).toSet().length, 1);
  final sr = t.getRect(n);
  final header = t.getRect(find.byType(XHomeHeader));
  final tabs = t.getRect(find.byType(XHomeTabBar));
  expect(header.contains(sr.topLeft), isTrue);
  expect(sr.bottom, lessThanOrEqualTo(tabs.top + .001));
  expect(sr.overlaps(t.getRect(find.text(_head))), isFalse);
  for (final entry in {
    'mark': _markTap(),
    'search': _search(),
    'avatar': _avatar(),
  }.entries) {
    expect(entry.value, findsOneWidget);
    final r = t.getRect(entry.value);
    expect(r, before[entry.key]);
    expect(r.width, greaterThanOrEqualTo(48 - .001));
    expect(r.height, greaterThanOrEqualTo(48 - .001));
    expect(sr.overlaps(r), isFalse);
  }
  debugPrint(
    'R6_REFRESH_HEADER_ACTUAL narrow=$narrow text=$visible status=$sr tabs=$tabs',
  );
}

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'actual refresh header status ${narrow ? "320/200 reduced" : "396 vivid"} immediate ACK one reading line and real retry',
      (t) async {
        final gate = _ReviewGate();
        final (store, __, candidate) = await _setup(
          t,
          gateway: gate,
          render: _capture != null,
          dark: narrow,
          reduced: narrow,
        );
        if (narrow) {
          t.view.physicalSize = const Size(640, 1440);
          t.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          await t.pumpAndSettle();
        }
        final before = {
          'mark': t.getRect(_markTap()),
          'search': t.getRect(_search()),
          'avatar': t.getRect(_avatar()),
        };
        final prefix = narrow ? 'narrow' : 'ordinary';
        final position = _position(t);
        final original = t.getRect(_row(0));
        await _shot(t, '$prefix-original', _capture, ratio: 2);
        await _startReal(t, gate, 1, narrow: narrow);
        expect(_notice(), findsNothing);
        expect(_receipt(), findsNothing);
        await t.pump(const Duration(milliseconds: 166));
        final clock = t.binding.clock.now();
        final pending = _pull(t).pullDistance;
        gate.current!.completeError(
          StateError('real review unavailable fixture'),
        );
        await t.pump();
        expect(t.binding.clock.now(), clock);
        expect(store.inSchool(candidate!), isFalse);
        expect(_pull(t).refreshing, isFalse);
        await _awaitActualAckPaint(t, prefix);
        _expectHeaderStatus(t, narrow, before);
        if (!narrow) {
          expect(_morph(t), 0);
          expect(_pull(t).pullDistance, closeTo(pending, .001));
          expect(_resultInk(t), CampusPalette.of(t.element(_mark())).danger);
        } else {
          expect(_pull(t).pullDistance, 0);
        }
        await _shot(t, '$prefix-ack-000', _capture, ratio: 2);
        for (var i = 1; i <= 20; i++) {
          await t.pump(const Duration(microseconds: 16667));
          if (i == 1 || i == 4 || i == 7 || i == 12 || i == 20) {
            _expectHeaderStatus(t, narrow, before);
            await _shot(
              t,
              '$prefix-ack-${i.toString().padLeft(3, "0")}',
              _capture,
              ratio: 2,
            );
          }
        }
        expect(_pull(t).pullDistance, closeTo(0, .1));
        expect(position.pixels, closeTo(position.minScrollExtent, .5));
        expect(t.getRect(_row(0)).top, closeTo(original.top, .7));
        await _startReal(t, gate, 2, narrow: narrow);
        expect(_notice(), findsNothing);
        expect(_receipt(), findsNothing);
        expect(find.text('附中论坛'), findsOneWidget);
        expect(
          t.getRect(find.text('附中论坛')).bottom,
          lessThanOrEqualTo(t.getRect(find.byType(XHomeTabBar)).top + .001),
        );
        expect(_markTap(), findsOneWidget);
        await _shot(t, '$prefix-real-retry-first', _capture, ratio: 2);
        gate.current!.complete(CampusVerdict.approved);
        await t.pumpAndSettle();
        expect(store.inSchool(candidate), isTrue);
        expect(_notice(), findsNothing);
        expect(_receipt(), findsNothing);
        expect(t.takeException(), isNull);
        await _finish(t);
      },
    );
  }
  testWidgets(
    'actual refresh failure owner never resurfaces after channel roundtrip, then a truly visible failure clears on next tab',
    (t) async {
      final gate = _ReviewGate();
      final (store, __, candidate) = await _setup(
        t,
        gateway: gate,
        render: _capture != null,
      );
      await _startReal(t, gate, 1);
      final ctrl = t.widget<XHomeTabBar>(find.byType(XHomeTabBar)).controller!;
      final origin = ctrl.index;
      // Actual partial horizontal finger motion, reversed before commit.
      // A still-pending result must belong to this genuinely same channel.
      final region = t.getRect(find.byKey(const ValueKey('channel-page-本班级')));
      final start = Offset(region.right - 45, region.center.dy);
      final finger = await t.startGesture(start);
      for (var i = 1; i <= 5; i++) {
        await finger.moveTo(start - Offset(region.width * .22 * i / 5, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      expect((ctrl.animation!.value - origin).abs(), greaterThan(.03));
      for (var i = 4; i >= 0; i--) {
        await finger.moveTo(start - Offset(region.width * .22 * i / 5, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      await finger.cancel();
      await t.pumpAndSettle();
      expect(ctrl.index, origin);
      expect(ctrl.animation!.value, closeTo(origin.toDouble(), .001));
      gate.current!.completeError(
        StateError('actual canceled channel drag remains owner'),
      );
      await t.pump();
      await _awaitActualAckPaint(t, 'pending-native-cancel');
      expect(_notice(), findsOneWidget);
      await _shot(t, 'canceled-native-drag-still-owner', _capture, ratio: 2);
      await t.pump(const Duration(milliseconds: 300));
      await _startReal(t, gate, 2);
      final school = _tab('全校'), home = _tab('本班');
      expect(school, findsOneWidget);
      await t.tap(school);
      await t.pumpAndSettle();
      expect(home, findsOneWidget);
      await t.tap(home);
      await t.pumpAndSettle();
      gate.current!.completeError(
        StateError('late error from true departed channel'),
      );
      await t.pumpAndSettle();
      expect(store.inSchool(candidate!), isFalse);
      expect(_notice(), findsNothing);
      expect(_receipt(), findsNothing);
      await _shot(t, 'late-departed-never-resurrect', _capture, ratio: 2);
      await _startReal(t, gate, 3);
      gate.current!.completeError(StateError('current visible refresh failed'));
      await t.pump();
      await _awaitActualAckPaint(t, 'visible-owner-retry');
      expect(_notice(), findsOneWidget);
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(school);
      await t.pump();
      expect(_notice(), findsNothing);
      expect(_receipt(), findsNothing);
      expect(store.inSchool(candidate), isFalse);
      await _shot(t, 'actual-switch-first', _capture, ratio: 2);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await _finish(t);
    },
  );
  testWidgets(
    'actual deep accessibility refresh, hidden-header concise fallback and next real scroll dismisses',
    (t) async {
      final gate = _ReviewGate();
      final (store, __, candidate) = await _setup(
        t,
        gateway: gate,
        render: _capture != null,
      );
      final semHandle = t.ensureSemantics();
      try {
        // Real pointer sustained deep reading until the actual chrome hides.
        await t.dragFrom(const Offset(240, 580), const Offset(0, -520));
        await t.pumpAndSettle();
        final scaffold = t.state<XHomeScaffoldState>(
          find.byType(XHomeScaffold),
        );
        expect(scaffold.progress.value, greaterThan(.95));
        final page = find.byKey(const ValueKey('channel-page-本班级'));
        expect(page, findsOneWidget);
        final pull = t.state<XPullToRefreshState>(page);
        final accessible = find.descendant(
          of: page,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                (w.properties.customSemanticsActions?.keys.any(
                      (a) => a.label == '刷新动态',
                    ) ??
                    false),
          ),
        );
        expect(accessible, findsOneWidget);
        final node = t.getSemantics(accessible);
        final id = CustomSemanticsAction.getIdentifier(
          const CustomSemanticsAction(label: '刷新动态'),
        );
        expect(
          node.getSemanticsData().hasAction(ui.SemanticsAction.customAction),
          isTrue,
        );
        // Genuine semantics owner dispatch, not a direct function call.
        node.owner!.performAction(node.id, ui.SemanticsAction.customAction, id);
        await t.pump();
        expect(gate.calls, hasLength(1));
        expect(pull.refreshing, isTrue);
        gate.current!.completeError(
          StateError('real deep accessible refresh failed'),
        );
        await t.pump();
        await t.pump(Duration.zero);
        expect(store.inSchool(candidate!), isFalse);
        expect(_notice(), findsNothing);
        expect(_receipt(), findsOneWidget);
        expect(find.text('刷新失败，请重试'), findsOneWidget);
        expect(
          scaffold.progress.value,
          greaterThan(.95),
          reason: 'do not suddenly reveal header to show status',
        );
        final op = find.descendant(
          of: _receipt(),
          matching: find.byType(Opacity),
        );
        expect(op, findsNothing, reason: 'instant passive fallback');
        await _shot(t, 'deep-actual-fallback-ack', _capture, ratio: 2);
        // Actual reverse to reveal chrome: consume only our outdated fallback.
        await t.dragFrom(const Offset(240, 310), const Offset(0, 105));
        await t.pump();
        expect(_receipt(), findsNothing);
        expect(_notice(), findsNothing);
        await t.pumpAndSettle();
        await _shot(t, 'deep-real-next-gesture', _capture, ratio: 2);
        expect(t.takeException(), isNull);
        await _finish(t);
      } finally {
        semHandle.dispose();
      }
    },
  );
}

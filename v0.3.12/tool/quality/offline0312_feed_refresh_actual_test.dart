// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:async';
import 'dart:convert';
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

Finder _refreshNotice() =>
    find.byKey(const ValueKey('refresh-header-feedback'));
void _expectActualRefreshFailure(WidgetTester t) {
  expect(_refreshNotice(), findsOneWidget);
  expect(find.byKey(const ValueKey('local-receipt')), findsNothing);
  final properties = t.widget<Semantics>(_refreshNotice()).properties;
  expect(properties.label, '刷新失败，请重试');
  expect(properties.liveRegion, isTrue);
  final rendered = find.descendant(
    of: _refreshNotice(),
    matching: find.byType(Text),
  );
  expect(rendered, findsOneWidget);
  expect(t.widget<Text>(rendered).data, anyOf('刷新失败', '刷新失败，请重试'));
  expect(
    t.getRect(_refreshNotice()).bottom,
    lessThanOrEqualTo(t.getRect(find.byType(XHomeTabBar)).top + .001),
  );
}

Color _resultInk(WidgetTester t) {
  final dynamic p = t.widget<CustomPaint>(_mark()).painter;
  return p.resultInk as Color;
}

void main() {
  testWidgets(
    'actual feed pull release and true failure/retry result morph without extra delay',
    (t) async {
      final gate = _ReviewGate();
      final (store, _, candidate) = await _setup(
        t,
        gateway: gate,
        render: _capture != null,
      );
      final pull = _pull(t);
      final pos = _position(t);
      final original = t.getRect(_row(0));
      final trace = <Map<String, Object?>>[];
      var index = 0;
      Future<void> record(String stage) async {
        trace.add({
          'stage': stage,
          'index': index,
          'pull': pull.pullDistance,
          'morph': _morph(t),
          if (!_before) 'resultAlpha': _resultInk(t).a,
          if (!_before) 'resultColor': _resultInk(t).toARGB32(),
          'refreshing': pull.refreshing,
          'visibleToSchool': store.inSchool(candidate!),
        });
        expect(pos.pixels, closeTo(pos.minScrollExtent, .5));
        expect(
          t.getRect(_row(0)).top,
          closeTo(original.top + pull.pullDistance, .7),
        );
        await _shot(
          t,
          'pull-${(index++).toString().padLeft(3, '0')}',
          _capture,
          ratio: 2,
        );
      }

      await record('idle');
      final first = await t.startGesture(const Offset(210, 245));
      await _move(t, first, 11, 28, capture: () => record('pull'));
      expect(pull.armed, isTrue);
      final raw = pull.rawPullDistance;
      await _move(t, first, 3, -23, capture: () => record('reverse'));
      expect(pull.rawPullDistance, closeTo(raw - 69, .5));
      await _move(t, first, 3, 23, capture: () => record('rearm'));
      expect(pull.armed, isTrue);
      expect(_haptic.length, 1);
      expect(gate.calls, isEmpty);
      await first.up();
      await t.pump();
      expect(gate.calls, hasLength(1));
      expect(pull.refreshing, isTrue);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(microseconds: 16667));
        expect(_morph(t), 0);
        expect(store.inSchool(candidate!), isFalse);
        await record('failure-pending');
      }
      // The last pending painted mark is the result's precise starting shape.
      final pendingDistance = pull.pullDistance;
      gate.current!.completeError(StateError('fixture offline'));
      await t.pump();
      expect(pull.refreshing, isFalse);
      expect(_morph(t), closeTo(0, .0001));
      expect(pull.pullDistance, closeTo(pendingDistance, .001));
      if (!_before) {
        expect(_resultInk(t), CampusPalette.of(t.element(_mark())).danger);
      }
      await record('failure-ack');
      for (var i = 0; i < 24; i++) {
        await t.pump(const Duration(microseconds: 16667));
        await record('failure-result');
      }
      await t.pumpAndSettle();
      expect(pull.pullDistance, 0);
      expect(store.inSchool(candidate!), isFalse);
      _expectActualRefreshFailure(t);
      if (!_before) {
        expect(
          trace
              .where((f) => f['stage'] == 'failure-result')
              .any(
                (f) =>
                    (f['morph'] as double) > .98 &&
                    (f['pull'] as double) >= 30 &&
                    (f['resultAlpha'] as double) >= .99,
              ),
          isTrue,
          reason:
              'completed cross must be readable while real pocket is still open',
        );
        expect(
          trace
              .where((f) => f['stage'] == 'failure-result')
              .any(
                (f) =>
                    (f['pull'] as double) > 16 &&
                    (f['pull'] as double) < 24 &&
                    (f['resultAlpha'] as double) < .60,
              ),
          isTrue,
        );
        expect(
          trace
              .where((f) => f['stage'] == 'failure-result')
              .any(
                (f) =>
                    (f['pull'] as double) > 0 &&
                    (f['pull'] as double) <= 16 &&
                    (f['resultAlpha'] as double) == 0,
              ),
          isTrue,
        );
      }

      final retry = await t.startGesture(const Offset(210, 245));
      await _move(t, retry, 11, 28, capture: () => record('retry'));
      await retry.up();
      await t.pump();
      expect(gate.calls, hasLength(2));
      for (var i = 0; i < 9; i++) {
        await t.pump(const Duration(microseconds: 16667));
        expect(pull.refreshing, isTrue);
        expect(_morph(t), 0);
        await record('success-pending');
      }
      gate.current!.complete(CampusVerdict.approved);
      await t.pump();
      expect(store.inSchool(candidate), isTrue);
      expect(pull.refreshing, isFalse);
      expect(_morph(t), closeTo(0, .0001));
      if (!_before) {
        expect(_resultInk(t), CampusPalette.of(t.element(_mark())).success);
      }
      await record('success-ack');
      for (var i = 0; i < 24; i++) {
        await t.pump(const Duration(microseconds: 16667));
        await record('success-result');
      }
      await t.pumpAndSettle();
      expect(pull.pullDistance, 0);
      expect(t.getRect(_row(0)).top, closeTo(original.top, .7));
      expect(gate.calls, hasLength(2));
      expect(_refreshNotice(), findsNothing);
      expect(t.binding.transientCallbackCount, 0);
      if (!_before) {
        expect(
          trace
              .where((f) => f['stage'] == 'success-result')
              .any(
                (f) =>
                    (f['morph'] as double) > .98 && (f['pull'] as double) >= 18,
              ),
          isTrue,
        );
      }
      expect(t.takeException(), isNull);
      if (_capture != null)
        File('$_capture/result-trace.json').writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert({
            'variant': _before ? 'before' : 'stage2.1',
            'frames': trace,
          }),
        );
      await _finish(t);
    },
  );

  testWidgets(
    'actual reduced-motion 320/200 failure leaves post private and cancels pocket without a wait',
    (t) async {
      final gate = _ReviewGate();
      final (store, _, candidate) = await _setup(
        t,
        gateway: gate,
        reduced: true,
        dark: true,
        render: _capture != null,
      );
      t.view.physicalSize = const Size(640, 1440);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      final pull = _pull(t);
      final f = await t.startGesture(const Offset(160, 290));
      await _move(t, f, 11, 28);
      expect(pull.armed, isTrue);
      await f.up();
      await t.pump();
      expect(gate.calls, hasLength(1));
      expect(pull.refreshing, isTrue);
      await _shot(t, 'reduced-pending', _capture, ratio: 2);
      gate.current!.completeError(StateError('fixture unavailable'));
      await t.pump();
      expect(pull.pullDistance, 0);
      expect(store.inSchool(candidate!), isFalse);
      expect(_morph(t), 0);
      // The same zero-time frame is a strict no-delay boundary. The
      // actual title status is not a separate modal overlay.
      await t.pump();
      _expectActualRefreshFailure(t);
      expect(pull.pullDistance, 0);
      await _shot(t, 'reduced-failure', _capture, ratio: 2);
      expect(t.takeException(), isNull);
      await _finish(t);
    },
  );
}

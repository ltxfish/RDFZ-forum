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
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/reaction_motion.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/media/media_hero.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
import 'package:tweaxy/widgets/x_home_scaffold.dart';
import 'package:tweaxy/components/home/tabs_header.dart';

const _head = '周五的读书交流';
const _long = '长文阅读实验：第二段讲校园生活。';
final _longBody = List.filled(20, _long).join();
const _local = MethodChannel('motion.feed.test');
final _capture = Platform.environment['RDFZ_FEED_MOTION'];
final _stillDir = Platform.environment['RDFZ_FEED_STILLS'];
final _root = GlobalKey();
late DateTime _now;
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
  if (_capture == null && _stillDir == null) return;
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
          : [
              '$folder/NotoSansCJKsc-Regular.otf',
              '$folder/NotoSansCJKsc-Bold.otf',
            ];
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
      if (loaded) await loader.load();
    }
  });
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

Finder _heart() => find.descendant(
  of: _row(0),
  matching: find.byKey(const ValueKey('heart-reaction')),
);

Finder _bookmark() => find.descendant(
  of: _row(0),
  matching: find.byKey(const ValueKey('bookmark-reaction')),
);

ReactionShapePainter _paint(WidgetTester t, Finder f) =>
    t.widget<CustomPaint>(f).painter! as ReactionShapePainter;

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

ScrollPosition _classPosition(WidgetTester t) => t
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(const Key('feed')),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Scrollable &&
                  axisDirectionToAxis(w.axisDirection) == Axis.vertical,
            ),
          )
          .first,
    )
    .position;

Finder _receipt() => find.byKey(const ValueKey('local-receipt'));
Finder _refreshNotice() =>
    find.byKey(const ValueKey('refresh-header-feedback'));
void _expectActualRefreshFailure(WidgetTester t) {
  expect(_refreshNotice(), findsOneWidget);
  expect(_receipt(), findsNothing);
  final notice = t.widget<Semantics>(_refreshNotice()).properties;
  expect(notice.label, '刷新失败，请重试');
  expect(notice.liveRegion, isTrue);
  expect(notice.onTap, isNull);
  final visible = find.descendant(
    of: _refreshNotice(),
    matching: find.byType(Text),
  );
  expect(visible, findsOneWidget);
  expect(t.widget<Text>(visible).data, anyOf('刷新失败', '刷新失败，请重试'));
  expect(
    t.getRect(_refreshNotice()).bottom,
    lessThanOrEqualTo(t.getRect(find.byType(XHomeTabBar)).top + .001),
  );
}

Finder _composeNav() => find.byKey(const Key('nav-compose')).hitTestable();

Future<void> _failRefresh(WidgetTester t, _ReviewGate gate) async {
  final f = await t.startGesture(const Offset(210, 245));
  await _move(t, f, 11, 28);
  await f.up();
  await t.pump();
  expect(gate.current, isNotNull);
  gate.current!.completeError(StateError('fixture unavailable'));
  await t.pump(const Duration(milliseconds: 260));
  await t.pumpAndSettle();
}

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
    } finally {
      image.dispose();
    }
  });
}

Future<void> _finish(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump();
}

void main() {
  test(
    'one reversible non-linear pocket; segmentation does not change result',
    () {
      for (final raw in [0.0, 40.0, 190.0, 350.0, 700.0]) {
        expect(
          PullResistance.raw(PullResistance.visual(raw)),
          closeTo(raw, .001),
        );
      }
      expect(PullResistance.visual(180), lessThan(180));
      expect(PullResistance.slope(500), lessThan(PullResistance.slope(20)));
    },
  );

  testWidgets(
    'real home pull reverses through threshold before underlying scroll; one haptic, one request',
    (t) async {
      final gate = _ReviewGate();
      final (store, _, candidate) = await _setup(t, gateway: gate);
      final pull = _pull(t);
      final position = _position(t);
      final original = t.getRect(_row(0));
      final f = await t.startGesture(const Offset(210, 245));
      await _move(t, f, 11, 28);
      expect(pull.armed, isTrue);
      final raw = pull.rawPullDistance;
      await _move(t, f, 6, -24);
      expect(pull.rawPullDistance, closeTo(raw - 144, .5));
      expect(position.pixels, closeTo(position.minScrollExtent, .5));
      expect(pull.armed, isFalse);
      expect(
        t.getRect(_row(0)).top,
        closeTo(original.top + pull.pullDistance, .7),
      );
      await _move(t, f, 6, 24);
      expect(pull.rawPullDistance, closeTo(raw, .7));
      expect(pull.armed, isTrue);
      expect(_haptic.length, 1);
      expect(gate.calls, isEmpty);
      await f.up();
      await t.pump();
      expect(gate.calls, hasLength(1));
      expect(pull.refreshing, isTrue);
      gate.current!.complete(CampusVerdict.approved);
      await t.pumpAndSettle();
      expect(pull.pullDistance, 0);
      expect(store.inSchool(candidate!), isTrue);
      expect(t.takeException(), isNull);
      await _finish(t);
    },
  );

  testWidgets(
    'real reviewer failure leaves post private and refresh retries once',
    (t) async {
      final gate = _ReviewGate();
      final (store, _, candidate) = await _setup(t, gateway: gate);
      final pull = _pull(t);
      final f = await t.startGesture(const Offset(210, 245));
      await _move(t, f, 11, 28);
      await f.up();
      await t.pump();
      expect(gate.calls, hasLength(1));
      gate.current!.completeError(StateError('fixture offline'));
      await t.pump(const Duration(milliseconds: 250));
      await t.pumpAndSettle();
      _expectActualRefreshFailure(t);
      expect(store.inSchool(candidate!), isFalse);
      expect(pull.refreshing, isFalse);
      expect(pull.pullDistance, 0);
      final retry = await t.startGesture(const Offset(210, 245));
      await _move(t, retry, 11, 28);
      await retry.up();
      await t.pump();
      expect(gate.calls, hasLength(2));
      gate.current!.complete(CampusVerdict.approved);
      await t.pumpAndSettle();
      expect(store.inSchool(candidate), isTrue);
      expect(t.takeException(), isNull);
      await _finish(t);
    },
  );

  testWidgets(
    'real home reaction retargets ink and count before completion and toggles storage once',
    (t) async {
      final (s, _, __) = await _setup(t);
      final p = s.posts.firstWhere((x) => x.id == 'motion-row-0');
      final h = _heart(), b = _bookmark();
      final heartRect = t.getRect(h);
      expect(_paint(t, h).progress, 0);
      await t.tap(h);
      await t.pump();
      await t.pump(const Duration(milliseconds: 58));
      expect(p.likes, 1);
      expect(p.liked, isTrue);
      final middle = _paint(t, h).progress;
      expect(middle, inExclusiveRange(0.0, 1.0));
      expect(t.getRect(h), heartRect);
      await t.tap(h);
      await t.pump();
      expect(p.likes, 0);
      expect(p.liked, isFalse);
      expect(_paint(t, h).progress, closeTo(middle, .12));
      await t.pumpAndSettle();
      expect(_paint(t, h).progress, 0);
      await t.tap(b);
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      expect(p.bookmarked, isTrue);
      final mark = _paint(t, b).progress;
      expect(mark, inExclusiveRange(0.0, 1.0));
      await t.tap(b);
      await t.pumpAndSettle();
      expect(p.bookmarked, isFalse);
      expect(_paint(t, b).progress, 0);
      expect(_haptic.length, 4);
      expect(t.takeException(), isNull);
      await _finish(t);
    },
  );

  testWidgets(
    'new leading records preserve actual reader row; top return is native and interruptible',
    (t) async {
      final (s, _, __) = await _setup(t);
      final position = _position(t);
      position.jumpTo(1000);
      await t.pumpAndSettle();
      final visible = find.byType(PostTile).hitTestable().first;
      final shown = t.widget<PostTile>(visible).data.id;
      final exact = find.byKey(ValueKey('post-$shown'));
      final before = t.getRect(exact);
      final pixels = position.pixels;
      _now = _now.add(const Duration(hours: 3));
      final p = s.addPost('刚刚新增的真实班级帖子', board: '本班级');
      await t.pumpAndSettle();
      expect(t.getRect(exact), before);
      expect(position.pixels, pixels);
      expect(find.byKey(ValueKey('post-${p.id}')).hitTestable(), findsNothing);
      final notice = find.text('1 条新动态').hitTestable();
      expect(notice, findsOneWidget);
      await t.tap(notice);
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      final somewhere = position.pixels;
      expect(somewhere, inExclusiveRange(0.0, pixels));
      final stop = await t.startGesture(const Offset(190, 420));
      await stop.moveBy(const Offset(0, -25));
      await t.pump(const Duration(milliseconds: 80));
      await stop.up();
      await t.pumpAndSettle();
      expect(position.pixels, greaterThan(0));
      expect(notice, findsOneWidget);
      await t.tap(notice);
      await t.pumpAndSettle();
      expect(position.pixels, closeTo(position.minScrollExtent, .5));
      expect(find.text('刚刚新增的真实班级帖子'), findsOneWidget);
      expect(notice, findsNothing);
      expect(t.takeException(), isNull);
      await _finish(t);
    },
  );

  testWidgets(
    'reduced motion keeps reactions immediate and preserves touch semantics',
    (t) async {
      final (s, _, __) = await _setup(t, reduced: true);
      final p = s.posts.firstWhere((p) => p.id == 'motion-row-0');
      await t.tap(_heart());
      await t.pump();
      expect(p.liked, isTrue);
      expect(_paint(t, _heart()).progress, 1);
      await t.tap(_heart());
      await t.pump();
      expect(_paint(t, _heart()).progress, 0);
      expect(p.liked, isFalse);
      expect(t.takeException(), isNull);
      await _finish(t);
    },
  );

  testWidgets(
    'long paragraph reveals and folds without replacing post identity; long-press uses actual post menu',
    (t) async {
      await _setup(t);
      final position = _position(t);
      final long = find.descendant(
        of: _row(1),
        matching: find.byType(XExpandableText),
      );
      await t.ensureVisible(long);
      await t.pumpAndSettle();
      final element = t.element(_row(1));
      final before = t.getSize(long).height;
      await t.tap(long.hitTestable().first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 70));
      expect(t.getSize(long).height, greaterThan(before));
      final middle = t.getSize(long).height;
      await t.tapAt(t.getTopLeft(long) + const Offset(24, 12));
      await t.pump();
      expect(t.getSize(long).height, closeTo(middle, 2));
      await t.pumpAndSettle();
      expect(t.getSize(long).height, closeTo(before, .7));
      await t.tap(long.hitTestable().first);
      await t.pumpAndSettle();
      final after = t.getSize(long).height;
      expect(after, greaterThan(before));
      expect(t.element(_row(1)), same(element));
      final collapse = find.text('收起');
      await t.ensureVisible(collapse);
      await t.pumpAndSettle();
      await t.tap(collapse);
      await t.pumpAndSettle();
      expect(t.getSize(long).height, closeTo(before, .7));
      // Long-press should not open the post detail as a second route.
      position.jumpTo(0);
      await t.pumpAndSettle();
      await t.longPress(find.text(_head));
      await t.pumpAndSettle();
      expect(find.text('标记需人工复核（本机）'), findsOneWidget);
      expect(t.takeException(), isNull);
      await _finish(t);
    },
  );

  testWidgets(
    'capture actual home reaction and refresh motion, optional output',
    (t) async {
      if (_capture == null && _stillDir == null) return;
      final gate = _ReviewGate();
      final (store, _, candidate) = await _setup(
        t,
        gateway: gate,
        render: true,
      );
      final pull = _pull(t);
      var n = 0, simulationSteps = 0;
      // Step the real widget clock at 60Hz. Capture alternate logical frames
      // for a 30fps comparison clip with half the memory and PNG work.
      Future<void> photo() async {
        if (simulationSteps++ % 2 == 0) {
          await _shot(t, 'f${(n++).toString().padLeft(4, '0')}', _capture);
        }
      }

      Future<void> frames(int k) async {
        for (var i = 0; i < k; i++) {
          await t.pump(const Duration(microseconds: 16667));
          await photo();
        }
      }

      await _shot(t, 'home-light', _stillDir, ratio: 2);
      await frames(12);
      final finger = await t.startGesture(const Offset(210, 245));
      await _move(t, finger, 12, 22, capture: photo);
      expect(pull.armed, isTrue);
      await _shot(t, 'pull-armed', _stillDir, ratio: 2);
      await _move(t, finger, 7, -22, capture: photo);
      expect(pull.armed, isFalse);
      await finger.up();
      await frames(20);
      await t.pumpAndSettle();
      expect(gate.calls, isEmpty);
      final accepted = await t.startGesture(const Offset(210, 245));
      await _move(t, accepted, 12, 25, capture: photo);
      await accepted.up();
      await frames(20);
      expect(gate.calls, hasLength(1));
      gate.current!.completeError(StateError('fixture unavailable'));
      await frames(26);
      expect(store.inSchool(candidate!), isFalse);
      await _shot(t, 'refresh-failure', _stillDir, ratio: 2);
      await t.pumpAndSettle();
      _expectActualRefreshFailure(t);
      final retry = await t.startGesture(const Offset(210, 245));
      await _move(t, retry, 12, 25, capture: photo);
      await retry.up();
      await frames(16);
      gate.current!.complete(CampusVerdict.approved);
      await frames(22);
      await t.pumpAndSettle();
      expect(store.inSchool(candidate), isTrue);
      await t.tap(_heart());
      await frames(8);
      await _shot(t, 'heart-pending', _stillDir, ratio: 2);
      await t.tap(_heart());
      await frames(20);
      await t.tap(_bookmark());
      await frames(10);
      await _shot(t, 'bookmark-pending', _stillDir, ratio: 2);
      await t.tap(_bookmark());
      await frames(20);
      // Actual position/anchor route, using a local synthetic class post.
      final drag = await t.startGesture(const Offset(195, 605));
      await _move(t, drag, 12, -32, capture: photo);
      await drag.up();
      await frames(18);
      await t.pumpAndSettle();
      _now = _now.add(const Duration(hours: 1));
      store.addPost('一条新的班级动态', board: '本班级');
      await frames(14);
      final notice = find.text('1 条新动态').hitTestable();
      expect(notice, findsOneWidget);
      await _shot(t, 'new-post-notice', _stillDir, ratio: 2);
      await t.tap(notice);
      await frames(36);
      await t.pumpAndSettle();
      expect(find.text('一条新的班级动态'), findsOneWidget);
      await _shot(t, 'new-post-merged', _stillDir, ratio: 2);
      print(
        'V4 actual Flutter sample frames: $n, simulation stepping 60Hz, sampling 30Hz',
      );
      expect(t.takeException(), isNull);
      await _finish(t);
    },
  );
  testWidgets(
    'final review: class reading anchor and pending insert survive a distant channel',
    (t) async {
      final (store, _, _) = await _setup(t);
      final origin = _classPosition(t);
      origin.jumpTo(1200);
      await t.pumpAndSettle();
      origin.jumpTo(1000);
      await t.pumpAndSettle();
      final row = find.byType(PostTile).hitTestable().first;
      final id = t.widget<PostTile>(row).data.id;
      final actual = find.byKey(ValueKey('post-$id'));
      final before = t.getRect(actual);
      final pixels = origin.pixels;
      await t.tap(find.byTooltip('其他分区与排序').hitTestable().first);
      await t.pumpAndSettle();
      await t.tap(find.text('社团').hitTestable().first);
      await t.pumpAndSettle();
      _now = _now.add(const Duration(hours: 1));
      final added = store.addPost('远区期间到达的新班级动态', board: '本班级');
      await t.pumpAndSettle();
      await t.tap(find.text('本班').hitTestable().first);
      await t.pumpAndSettle();
      expect(
        _classPosition(t).pixels,
        closeTo(pixels, .75),
        reason: 'returning to a distant order must not reset the reader',
      );
      expect(actual, findsOneWidget);
      expect(
        t.getRect(actual),
        before,
        reason: 'pending leading records must not pull this paragraph downward',
      );
      expect(
        find.byKey(ValueKey('post-${added.id}')).hitTestable(),
        findsNothing,
      );
      final notice = find.text('1 条新动态').hitTestable();
      expect(notice, findsOneWidget);
      await t.tap(notice);
      await t.pumpAndSettle();
      expect(find.text(added.body), findsOneWidget);
      // The memo may retain identities, but never stale visible content.
      // Delete one real owned post while away and add a replacement; mixed
      // changes must not masquerade as a pure prepend or expose the old row.
      final again = _classPosition(t);
      again.jumpTo(1200);
      await t.pumpAndSettle();
      again.jumpTo(1000);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('其他分区与排序').hitTestable().first);
      await t.pumpAndSettle();
      await t.tap(find.text('社团').hitTestable().first);
      await t.pumpAndSettle();
      expect(await store.deletePost(added), isTrue);
      _now = _now.add(const Duration(hours: 1));
      final replacement = store.addPost('安全替代的新班级动态', board: '本班级');
      await t.pumpAndSettle();
      await t.tap(find.text('本班').hitTestable().first);
      await t.pumpAndSettle();
      expect(find.text('1 条新动态').hitTestable(), findsNothing);
      final returned = _classPosition(t);
      returned.jumpTo(returned.minScrollExtent);
      await t.pumpAndSettle();
      expect(find.text(added.body), findsNothing);
      expect(find.text(replacement.body), findsOneWidget);
      expect(t.takeException(), isNull);
      await _finish(t);
    },
  );

  testWidgets(
    'final review: failure receipt and rapid retry never obstruct the real write action',
    (t) async {
      final gate = _ReviewGate();
      final (store, _, candidate) = await _setup(t, gateway: gate);
      await _failRefresh(t, gate);
      expect(store.inSchool(candidate!), isFalse);
      _expectActualRefreshFailure(t);
      expect(_composeNav(), findsOneWidget);
      expect(
        t.getRect(_refreshNotice()).bottom,
        lessThan(t.getRect(_composeNav()).top),
        reason: 'informational feedback is not a bottom-navigation overlay',
      );

      final retry = await t.startGesture(const Offset(210, 245));
      await _move(t, retry, 11, 28);
      await retry.up();
      await t.pump();
      expect(gate.calls, hasLength(2));
      expect(
        _refreshNotice(),
        findsNothing,
        reason: 'accepting a retry consumes only its prior failure',
      );
      gate.current!.completeError(StateError('fixture unavailable again'));
      await t.pumpAndSettle();
      _expectActualRefreshFailure(t);
      expect(_composeNav(), findsOneWidget);
      await t.tap(_composeNav());
      await t.pumpAndSettle();
      expect(find.byType(ComposeScreen), findsOneWidget);
      expect(_refreshNotice(), findsNothing);
      expect(_receipt(), findsNothing);
      expect(t.takeException(), isNull);
      await _finish(t);
    },
  );

  testWidgets(
    'final review: pending refresh cannot resurrect its failure after switching root tabs',
    (t) async {
      final gate = _ReviewGate();
      final (store, _, candidate) = await _setup(t, gateway: gate);
      final finger = await t.startGesture(const Offset(210, 245));
      await _move(t, finger, 11, 28);
      await finger.up();
      await t.pump();
      expect(gate.calls, hasLength(1));
      // Navigate through the actual home header while a real request waits.
      await t.tap(find.byTooltip('搜索').hitTestable().first);
      await t.pumpAndSettle();
      gate.current!.completeError(StateError('late unavailable'));
      await t.pumpAndSettle();
      expect(store.inSchool(candidate!), isFalse);
      expect(_receipt(), findsNothing);
      expect(_refreshNotice(), findsNothing);
      expect(t.takeException(), isNull);
      await _finish(t);
    },
  );

  testWidgets(
    'final review: deletion outlives its removed row and profile feedback leaves controls live',
    (t) async {
      final (store, _, _) = await _setup(t);
      _now = _now.add(const Duration(hours: 1));
      final added = store.addPost('待本机删除的真实测试帖', board: '本班级');
      await t.pumpAndSettle();
      final row = find.byKey(ValueKey('post-${added.id}'));
      expect(row, findsOneWidget);
      await t.tap(
        find.descendant(of: row, matching: find.byTooltip('更多')).first,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('删除帖子').hitTestable().first);
      await t.pumpAndSettle();
      await t.tap(find.text('删除').hitTestable().first);
      await t.pumpAndSettle();
      expect(store.postById(added.id), isNull);
      expect(row, findsNothing);
      expect(find.text('已删除'), findsOneWidget);
      expect(_composeNav(), findsOneWidget);
      // Real immediate tab change clears old operation feedback.
      final profile = find.byTooltip('我的').hitTestable().first;
      await t.tap(profile);
      await t.pumpAndSettle();
      expect(find.text('已删除'), findsNothing);
      await t.tap(find.text('编辑资料').hitTestable().first);
      await t.pumpAndSettle();
      expect(find.text('编辑本机资料'), findsOneWidget);
      await t.enterText(
        find
            .descendant(
              of: find.byKey(const ValueKey('profile-name')),
              matching: find.byType(TextField),
            )
            .first,
        '本机编辑回执',
      );
      await t.tap(find.text('保存').hitTestable().first);
      await t.pumpAndSettle();
      expect(store.me.name, '本机编辑回执');
      expect(find.text('资料已保存在本机'), findsOneWidget);
      final home = find.byTooltip('首页').hitTestable().first;
      await t.tap(home);
      await t.pumpAndSettle();
      expect(find.text('资料已保存在本机'), findsNothing);
      expect(_composeNav(), findsOneWidget);
      expect(t.takeException(), isNull);
      await _finish(t);
    },
  );

  testWidgets(
    'final review: long media row restores position across viewer and keyboard before folding',
    (t) async {
      final (store, _, _) = await _setup(t);
      _now = _now.add(const Duration(hours: 1));
      final added = store.addPost(
        _longBody,
        board: '本班级',
        image: 'assets/campus.jpg',
      );
      await t.pumpAndSettle();
      final row = find.byKey(ValueKey('post-${added.id}'));
      final media = find.descendant(
        of: row,
        matching: find.byType(MediaPhotoAnchor),
      );
      final paragraph = find.descendant(
        of: row,
        matching: find.byType(XExpandableText),
      );
      await t.ensureVisible(media.first);
      await t.pumpAndSettle();
      final beforeViewer = _classPosition(t).pixels;
      await t.tap(media.hitTestable().first);
      await t.pumpAndSettle();
      expect(find.byType(XImageViewer), findsOneWidget);
      await t.tap(find.byTooltip('关闭').hitTestable().first);
      await t.pumpAndSettle();
      expect(find.byType(XImageViewer), findsNothing);
      expect(_classPosition(t).pixels, closeTo(beforeViewer, .75));
      final top = _classPosition(t);
      top.jumpTo(top.minScrollExtent);
      await t.pumpAndSettle();
      expect(paragraph.hitTestable(), findsOneWidget);
      await t.tap(paragraph.hitTestable().first);
      await t.pumpAndSettle();
      expect(find.text('收起'), findsOneWidget);
      // A nonzero, visible reading coordinate is more demanding than top
      // zero when the underlying route receives IME resize notifications.
      _classPosition(t).jumpTo(120);
      await t.pumpAndSettle();
      final scaffold = t.state<XHomeScaffoldState>(
        find.byType(XHomeScaffold).first,
      );
      scaffold.showBars();
      await t.pumpAndSettle();
      final beforeKeyboard = _classPosition(t).pixels;
      await t.tap(_composeNav());
      await t.pumpAndSettle();
      expect(find.byType(ComposeScreen), findsOneWidget);
      final field = find.byType(TextField).hitTestable().first;
      await t.showKeyboard(field);
      t.view.viewInsets = const FakeViewPadding(bottom: 560);
      await t.pumpAndSettle();
      expect(find.byTooltip('取消').hitTestable(), findsOneWidget);
      await t.tap(find.byTooltip('取消').hitTestable().first);
      t.view.viewInsets = const FakeViewPadding();
      await t.pumpAndSettle();
      expect(find.byType(ComposeScreen), findsNothing);
      expect(_classPosition(t).pixels, closeTo(beforeKeyboard, .75));
      final collapse = find.text('收起');
      expect(collapse, findsOneWidget);
      await t.ensureVisible(collapse);
      await t.pumpAndSettle();
      await t.tap(collapse);
      await t.pumpAndSettle();
      expect(row.hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      await _finish(t);
    },
  );
}

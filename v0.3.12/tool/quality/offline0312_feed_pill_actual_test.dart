import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart';
import 'advanced_test_support.dart'
    show advancedCaptureTimestamp, advancedWriteCaptureTimestamp;

final _before = Platform.environment['RDFZ_0312_PILL_VARIANT'] == 'before';
final _capture = Platform.environment['RDFZ_0312_PILL_CAPTURE'];
final _root = GlobalKey();
const _local = MethodChannel('tg.feed.arrival.fixture');
var _frame = 0;
late DateTime _now;
bool _fontsLoaded = false;

Finder _row(String id) => find.byKey(ValueKey('post-$id'));
Finder _cues() => find.byWidgetPredicate(
  (w) => w.runtimeType.toString() == 'FeedArrivalAvatar',
);

Future<void> _fonts(WidgetTester t) async {
  if (_capture == null || _fontsLoaded) return;
  final folder = Platform.environment['CJK_FONT_DIR'] ?? '';
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '';
  await t.runAsync(() async {
    for (final family in const [
      'Roboto',
      'MiSans',
      'Noto Sans CJK SC',
      'NotoSansSC',
      'sans-serif',
      'FlutterTest',
      'MaterialIcons',
    ]) {
      final paths = family == 'MaterialIcons'
          ? ['$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']
          : ['$folder/NotoSansSC-Regular.otf', '$folder/NotoSansSC-Bold.otf'];
      final loader = FontLoader(family);
      var loaded = false;
      for (final path in paths) {
        final f = File(path);
        if (!f.existsSync()) continue;
        loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
        loaded = true;
      }
      if (!loaded)
        throw StateError('Actual CJK/material font not loaded: $family');
      await loader.load();
    }
  });
  _fontsLoaded = true;
}

Future<void> _shot(WidgetTester t, {String? keyframe}) async {
  if (_capture == null) return;
  final sampleClock = advancedCaptureTimestamp(t);
  await t.runAsync(() async {
    final b =
        _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await b.toImage(pixelRatio: 1.5);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File(
        keyframe == null
            ? '$_capture/frames/${(_frame++).toString().padLeft(4, '0')}.png'
            : '$_capture/merge-keyframes/$keyframe.png',
      );
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(
        data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      advancedWriteCaptureTimestamp(file, sampleClock);
    } finally {
      image.dispose();
    }
  });
}

Future<(ForumStore, AppearanceController)> _boot(
  WidgetTester t, {
  bool narrow = false,
  bool reduced = false,
}) async {
  _now = DateTime.now().add(const Duration(days: 5));
  _frame = 0;
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = narrow ? const Size(640, 1440) : const Size(792, 1760);
  if (narrow) {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  if (reduced) {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  t.view.padding = const FakeViewPadding(top: 48, bottom: 36);
  t.view.viewPadding = const FakeViewPadding(top: 48, bottom: 36);
  addTearDown(t.view.reset);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    _local,
    (call) async => call.method == 'read' ? '{}' : null,
  );
  messenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => null,
  );
  addTearDown(() {
    messenger.setMockMethodCallHandler(_local, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });
  final store = ForumStore(channel: _local, clock: () => _now);
  await store.load();
  const authors = ['read', 'orbit', 'radio', 'focus'];
  const texts = [
    '午休在图书馆整理了一份新的社团书单。',
    '今天的天光真好，晚上一起去操场走走吧。',
    '周五有一场阅读分享，欢迎大家来交流。',
    '广播站正在征集下课铃后的校园声音。',
  ];
  for (var i = 0; i < 48; i++) {
    store.posts.add(
      Post(
        id: 'tg-arrival-fixture-$i',
        authorId: authors[i % authors.length],
        body: texts[i % texts.length],
        board: '本班级',
        classId: ForumStore.demoClass,
        timeLabel: '刚刚',
        likes: (i % 12) + 1,
        at: _now.millisecondsSinceEpoch - i * 1000 - 1000,
      ),
    );
  }
  final appearance = AppearanceController.memory(
    initialDark: narrow,
    welcomePending: false,
  )..setMotion(reduced ? MotionStyle.off : MotionStyle.vivid);
  await _fonts(t);
  await t.pumpWidget(
    RepaintBoundary(
      key: _root,
      child: ForumApp(store: store, appearance: appearance),
    ),
  );
  await t.pump();
  await t.pump(const Duration(seconds: 2));
  await t.pumpAndSettle();
  final tab = find.text('本班').hitTestable();
  if (tab.evaluate().isNotEmpty) {
    await t.tap(tab.first);
    await t.pumpAndSettle();
  }
  addTearDown(() {
    appearance.dispose();
    store.dispose();
  });
  expect(_row('tg-arrival-fixture-0'), findsOneWidget);
  expect(_cues(), findsNothing);
  return (store, appearance);
}

Post _add(ForumStore store, String body) {
  _now = _now.add(const Duration(seconds: 1));
  return store.addPost(body, board: '本班级');
}

ScrollPosition _position(WidgetTester t) => t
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

Finder _scroll() => find
    .descendant(
      of: find.byKey(const Key('feed')),
      matching: find.byWidgetPredicate(
        (w) =>
            w is Scrollable &&
            axisDirectionToAxis(w.axisDirection) == Axis.vertical,
      ),
    )
    .first;
Finder _notice(int count) => find.descendant(
  of: find.byType(NewPostsPill),
  matching: find.text('$count 条新动态'),
);
Finder _pillHit() => find
    .descendant(
      of: find.byType(NewPostsPill),
      matching: find.byWidgetPredicate((w) => w is InkWell && w.onTap != null),
    )
    .hitTestable();

Future<void> _finish(WidgetTester t) async {
  expect(t.takeException(), isNull);
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump();
}

void main() {
  testWidgets('actual new-post pill withdraws during real return, restores on '
      'reader interruption, and never exposes early arrival', (t) async {
    final (store, _) = await _boot(t);
    final pos = _position(t);
    // Genuine list gesture, not a fabricated scroll coordinate.
    await t.drag(_scroll(), const Offset(0, -700));
    await t.pumpAndSettle();
    expect(pos.pixels, greaterThan(450));
    final visible = find.byType(PostTile).hitTestable().first;
    final id = t.widget<PostTile>(visible).data.id;
    final anchor = t.getRect(_row(id));
    final pixels = pos.pixels;
    final p = _add(store, '操场旁新到的真实班内活动动态');
    await t.pumpAndSettle();
    expect(t.getRect(_row(id)), anchor);
    expect(pos.pixels, pixels);
    expect(_row(p.id).hitTestable(), findsNothing);
    expect(_notice(1).hitTestable(), findsOneWidget);
    expect(t.getSize(_pillHit()).shortestSide, greaterThanOrEqualTo(48 - 1e-6));
    await _shot(t, keyframe: 'reading-staged');
    final trace = <Map<String, Object?>>[];
    Future<void> sample(String phase, double ms, int count) async {
      trace.add({
        'stage': phase,
        'virtualMs': ms,
        'pixels': pos.pixels,
        'noticeHit': _notice(count).hitTestable().evaluate().isNotEmpty,
        'newPostVisible': _row(p.id).hitTestable().evaluate().isNotEmpty,
      });
      await _shot(t);
    }

    await t.tap(_notice(1).hitTestable());
    await t.pump();
    expect(pos.pixels, closeTo(pixels, 1e-6));
    if (_before) {
      expect(_notice(1).hitTestable(), findsOneWidget);
    } else {
      expect(_notice(1).hitTestable(), findsNothing);
      expect(_pillHit(), findsNothing);
    }
    for (var n = 0; n < 6; n++) {
      await t.pump(const Duration(microseconds: 16667));
      await sample('return-start', (n + 1) * 16.667, 1);
      if (!_before && n == 0) {
        expect(
          pixels - pos.pixels,
          greaterThan(2),
          reason: 'actual return visibly moves in the first 16.667ms',
        );
      }
    }
    if (!_before) {
      final faded = t.widget<Opacity>(
        find.ancestor(of: _notice(1), matching: find.byType(Opacity)).first,
      );
      expect(
        faded.opacity,
        lessThan(.30),
        reason: 'the old floating command quickly gives the reader space',
      );
    }
    expect(pos.pixels, inExclusiveRange(pos.minScrollExtent, pixels));
    expect(_row(p.id).hitTestable(), findsNothing);
    final gesture = await t.startGesture(const Offset(190, 420));
    await gesture.moveBy(const Offset(0, -42));
    await t.pump(const Duration(milliseconds: 60));
    await gesture.up();
    await t.pumpAndSettle();
    expect(pos.pixels, greaterThan(0));
    expect(_notice(1).hitTestable(), findsOneWidget);
    expect(_row(p.id).hitTestable(), findsNothing);
    await _shot(t, keyframe: 'interrupted-restored');

    // Retry while still away. Another genuine local arrival augments the count,
    // but must not put the moving pill back on top of the scrolling reader.
    await t.tap(_notice(1).hitTestable());
    await t.pump();
    final second = _add(store, '真正第二条新班内动态，返回途中收到');
    await t.pump();
    if (_before) {
      expect(_notice(2).hitTestable(), findsOneWidget);
    } else {
      expect(_notice(2).hitTestable(), findsNothing);
    }
    for (var n = 0; n < 50; n++) {
      await t.pump(const Duration(microseconds: 16667));
      await sample('return-retry', (n + 1) * 16.667, 2);
    }
    await t.pumpAndSettle();
    expect(pos.pixels, closeTo(pos.minScrollExtent, .5));
    expect(_row(p.id).hitTestable(), findsOneWidget);
    expect(_row(second.id).hitTestable(), findsOneWidget);
    expect(_notice(2).hitTestable(), findsNothing);
    expect(t.binding.transientCallbackCount, 0);
    await _shot(t, keyframe: 'at-real-top');
    if (_capture != null)
      File('$_capture/pill-trace.json').writeAsStringSync(
        const JsonEncoder.withIndent(
          '  ',
        ).convert({'variant': _before ? 'before' : 'stage3', 'frames': trace}),
      );
    await _finish(t);
  });

  testWidgets('actual 320/200% reduced-motion notice retains real contact and '
      'immediately joins existing records only at actual top', (t) async {
    final (store, _) = await _boot(t, narrow: true, reduced: true);
    final pos = _position(t);
    await t.drag(_scroll(), const Offset(0, -680));
    await t.pumpAndSettle();
    expect(pos.pixels, greaterThan(300));
    final p = _add(store, '实际新增的班内动态 · 减少动效');
    await t.pumpAndSettle();
    expect(_notice(1).hitTestable(), findsOneWidget);
    expect(t.getSize(_pillHit()).shortestSide, greaterThanOrEqualTo(48 - 1e-6));
    expect(_row(p.id).hitTestable(), findsNothing);
    await _shot(t, keyframe: 'narrow-reduced-notice');
    await t.tap(_notice(1).hitTestable());
    await t.pump();
    expect(pos.pixels, closeTo(pos.minScrollExtent, .5));
    await t.pumpAndSettle();
    expect(_row(p.id).hitTestable(), findsOneWidget);
    expect(_notice(1).hitTestable(), findsNothing);
    expect(t.binding.transientCallbackCount, 0);
    await _shot(t, keyframe: 'narrow-reduced-merged');
    await _finish(t);
  });
}

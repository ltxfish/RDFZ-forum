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
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/refresh_motion.dart';
import 'advanced_test_support.dart'
    show advancedCaptureTimestamp, advancedWriteCaptureTimestamp;

final _candidate =
    Platform.environment['RDFZ_0312_MARK_TOP_VARIANT'] == 'candidate';
final _capture = Platform.environment['RDFZ_0312_RETURN_SHARED_CAPTURE'];
final _unified =
    Platform.environment['RDFZ_0312_RETURN_SHARED_VARIANT'] == 'unified';
final _root = GlobalKey();
const _local = MethodChannel('offline.mark.top.fixture');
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
  MotionStyle motion = MotionStyle.vivid,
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
  )..setMotion(reduced ? MotionStyle.off : motion);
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
Future<void> _finish(WidgetTester t) async {
  expect(t.takeException(), isNull);
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump();
}

Finder _mark() => find.byKey(const Key('home-mark-tap')).hitTestable();
Finder _home() => find.byTooltip('首页').hitTestable();

Future<void> _deep(WidgetTester t, ScrollPosition position) async {
  // Genuine native pointer traversal rather than jumpTo/direct pixel mutation.
  await t.drag(_scroll(), const Offset(0, -600));
  await t.pumpAndSettle();
  await t.drag(_scroll(), const Offset(0, -580));
  await t.pumpAndSettle();
  expect(position.pixels, greaterThan(750));
  // Reveal actual chrome through a short opposite finger movement.
  for (var attempt = 0; attempt < 4 && _mark().evaluate().isEmpty; attempt++) {
    await t.drag(_scroll(), const Offset(0, 125));
    await t.pumpAndSettle();
  }
  expect(_mark(), findsOneWidget);
  expect(position.pixels, greaterThan(450));
}

void main() {
  for (final motion in [MotionStyle.vivid, MotionStyle.quick]) {
    testWidgets(
      'actual staged post share one return command for mark/Home ${motion.name}',
      (t) async {
        final (store, _) = await _boot(t, motion: motion);
        final pos = _position(t);
        final tag = motion.name;
        final trace = <Map<String, Object?>>[];
        await _deep(t, pos);
        final anchorBeforeArrival = pos.pixels;
        _now = _now.add(const Duration(seconds: 1));
        final pending = store.addPost('刚刚真实新增的一条班内动态', board: '本班级');
        await t.pump();
        await t.pumpAndSettle();
        expect(pos.pixels, closeTo(anchorBeforeArrival, .01));
        Finder notice() => find
            .descendant(
              of: find.byType(NewPostsPill),
              matching: find.text('1 条新动态'),
            )
            .hitTestable();
        expect(notice(), findsOneWidget);
        expect(_row(pending.id).hitTestable(), findsNothing);
        expect(
          t.getSize(_mark()).shortestSide,
          greaterThanOrEqualTo(48 - 1e-6),
        );
        await _shot(t, keyframe: '$tag-mark-pre');
        Future<void> read(String phase, int frame, double from) async {
          expect(_position(t), same(pos));
          trace.add({
            'phase': phase,
            'frame': frame,
            'ms': frame * 16.667,
            'offset': pos.pixels,
            'delta': from - pos.pixels,
            'atActualTop': pos.pixels <= pos.minScrollExtent + .01,
            'noticeHit': notice().evaluate().isNotEmpty,
            'pendingPostHit': _row(
              pending.id,
            ).hitTestable().evaluate().isNotEmpty,
            'firstPostHit': _row(
              'tg-arrival-fixture-0',
            ).hitTestable().evaluate().isNotEmpty,
          });
          await _shot(
            t,
            keyframe: '$tag-$phase-${frame.toString().padLeft(3, '0')}',
          );
          if (_unified) {
            expect(
              notice(),
              findsNothing,
              reason:
                  'the same already accepted return cannot retain competing pill hit',
            );
            final competing = find
                .descendant(
                  of: find.byType(NewPostsPill),
                  matching: find.byWidgetPredicate(
                    (w) => w is InkWell && w.onTap != null,
                  ),
                )
                .hitTestable();
            expect(competing, findsNothing);
          } else if (frame == 0) {
            expect(notice(), findsOneWidget);
          }
        }

        final beforeMark = pos.pixels;
        await t.tap(_mark());
        await t.pump();
        expect(pos.pixels, closeTo(beforeMark, .5));
        await read('mark', 0, beforeMark);
        for (var i = 1; i <= 6; i++) {
          await t.pump(const Duration(microseconds: 16667));
          await read('mark', i, beforeMark);
          if (i == 2) {
            // Same genuine command again mid-flight, no injected position.
            final atRetap = pos.pixels;
            expect(_mark(), findsOneWidget);
            await t.tap(_mark());
            await t.pump();
            expect(pos.pixels, closeTo(atRetap, .01));
            await _shot(t, keyframe: '$tag-real-mark-retap');
          }
        }
        final markFirst =
            trace.firstWhere(
                  (r) => r['phase'] == 'mark' && r['frame'] == 1,
                )['delta']
                as double;
        expect(markFirst, greaterThanOrEqualTo(0));
        if (_candidate)
          expect(
            markFirst,
            greaterThan(2),
            reason: 'accepted logo command visibly scrolls next real frame',
          );
        expect(pos.pixels, greaterThan(0));
        // Actual opposing native finger cancels the programmatic drive.
        final g = await t.startGesture(t.getCenter(_scroll()));
        await g.moveBy(const Offset(0, -90));
        await t.pump(const Duration(milliseconds: 60));
        await g.up();
        await t.pumpAndSettle();
        expect(pos.pixels, greaterThan(0));
        expect(_position(t), same(pos));
        expect(notice(), findsOneWidget);
        expect(_row(pending.id).hitTestable(), findsNothing);
        await _shot(t, keyframe: '$tag-interrupted');
        // The bottom navigation's selected Home is the other real entrance
        // to the same return command; reveal its existing touch target.
        for (
          var attempt = 0;
          attempt < 4 && _home().evaluate().isEmpty;
          attempt++
        ) {
          await t.drag(_scroll(), const Offset(0, 125));
          await t.pumpAndSettle();
        }
        expect(_home(), findsOneWidget);
        expect(
          t.getSize(_home()).shortestSide,
          greaterThanOrEqualTo(48 - 1e-6),
        );
        expect(pos.pixels, greaterThan(150));
        final beforeHome = pos.pixels;
        await t.tap(_home());
        await t.pump();
        expect(pos.pixels, closeTo(beforeHome, .5));
        await read('home', 0, beforeHome);
        for (var i = 1; i <= 52; i++) {
          await t.pump(const Duration(microseconds: 16667));
          await read('home', i, beforeHome);
          if (pos.pixels <= pos.minScrollExtent + .01 && i > 2) break;
        }
        await t.pumpAndSettle();
        expect(pos.pixels, closeTo(pos.minScrollExtent, .01));
        expect(_row('tg-arrival-fixture-0').hitTestable(), findsOneWidget);
        expect(_row(pending.id).hitTestable(), findsOneWidget);
        expect(notice(), findsNothing);
        expect(_position(t), same(pos));
        expect(t.binding.transientCallbackCount, 0);
        final homeFirst =
            trace.firstWhere(
                  (r) => r['phase'] == 'home' && r['frame'] == 1,
                )['delta']
                as double;
        expect(homeFirst, greaterThanOrEqualTo(0));
        if (_candidate)
          expect(
            homeFirst,
            greaterThan(2),
            reason: 'real Home reselect has immediate visible movement',
          );
        final diagnostic = {
          'variant': _candidate ? 'candidate' : 'base',
          'motion': tag,
          'markStart': beforeMark,
          'homeStart': beforeHome,
          'markFirst': markFirst,
          'homeFirst': homeFirst,
          'samples': trace,
        };
        debugPrint('R5_MARK_TOP_REAL ${jsonEncode(diagnostic)}');
        if (_capture != null)
          File('$_capture/$tag-scroll-trace.json').writeAsStringSync(
            const JsonEncoder.withIndent(' ').convert(diagnostic),
          );
        await _finish(t);
      },
    );
  }
  testWidgets(
    'actual 320/200 reduced school mark and Home jump at accepted first frame',
    (t) async {
      final (_, _) = await _boot(t, narrow: true, reduced: true);
      final pos = _position(t);
      await _deep(t, pos);
      expect(_mark(), findsOneWidget);
      await t.tap(_mark());
      await t.pump();
      expect(pos.pixels, closeTo(pos.minScrollExtent, .01));
      expect(_row('tg-arrival-fixture-0').hitTestable(), findsOneWidget);
      await _shot(t, keyframe: 'narrow-reduced-mark-first');
      await _deep(t, pos);
      expect(_home(), findsOneWidget);
      await t.tap(_home());
      await t.pump();
      expect(pos.pixels, closeTo(pos.minScrollExtent, .01));
      expect(_row('tg-arrival-fixture-0').hitTestable(), findsOneWidget);
      await _shot(t, keyframe: 'narrow-reduced-home-first');
      await _finish(t);
    },
  );
  testWidgets(
    'actual staged own post removed during accepted return is never resurrected on finger interruption',
    (t) async {
      final (store, _) = await _boot(t);
      final pos = _position(t);
      await _deep(t, pos);
      _now = _now.add(const Duration(seconds: 1));
      final pending = store.addPost('此条真实动态稍后被删除', board: '本班级');
      await t.pumpAndSettle();
      Finder notice() => find
          .descendant(
            of: find.byType(NewPostsPill),
            matching: find.text('1 条新动态'),
          )
          .hitTestable();
      expect(notice(), findsOneWidget);
      expect(_row(pending.id).hitTestable(), findsNothing);
      await t.tap(_mark());
      await t.pump();
      if (_unified) expect(notice(), findsNothing);
      await t.pump(const Duration(microseconds: 16667));
      // Genuine store deletion of the actual staged local own post, no
      // retained read model allowed to bring it back.
      expect(await store.deletePost(pending), isTrue);
      await t.pump();
      expect(store.postById(pending.id), isNull);
      final g = await t.startGesture(t.getCenter(_scroll()));
      await g.moveBy(const Offset(0, -90));
      await t.pump(const Duration(milliseconds: 60));
      await g.up();
      await t.pumpAndSettle();
      expect(pos.pixels, greaterThan(0));
      expect(notice(), findsNothing);
      expect(_row(pending.id), findsNothing);
      await _shot(t, keyframe: 'removed-staged-never-resurrected');
      await _finish(t);
    },
  );
}

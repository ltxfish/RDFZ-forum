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
import 'package:tweaxy/search_profile/profile_page.dart';

final _before = Platform.environment['RDFZ_ARRIVAL_BASELINE'] == 'true';
final _capture = Platform.environment['RDFZ_ARRIVAL_CAPTURE'];
final _root = GlobalKey();
const _local = MethodChannel('tg.feed.arrival.fixture');
var _frame = 0;
late DateTime _now;
bool _fontsLoaded = false;

Finder _row(String id) => find.byKey(ValueKey('post-$id'));
Finder _cues() => find.byWidgetPredicate(
  (w) => w.runtimeType.toString() == 'FeedArrivalAvatar',
);
Finder _cue(String id) => find.descendant(of: _row(id), matching: _cues());
dynamic _paint(WidgetTester t, Finder finder) => t.renderObject(finder);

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
          : [
              '$folder/NotoSansCJKsc-Regular.otf',
              '$folder/NotoSansCJKsc-Bold.otf',
            ];
      final loader = FontLoader(family);
      var loaded = false;
      for (final path in paths) {
        final f = File(path);
        if (!f.existsSync()) continue;
        loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
        loaded = true;
      }
      if (loaded) await loader.load();
    }
  });
  _fontsLoaded = true;
}

Future<void> _shot(WidgetTester t, {String? keyframe}) async {
  if (_capture == null) return;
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
    } finally {
      image.dispose();
    }
  });
}

Future<(ForumStore, AppearanceController)> _boot(WidgetTester t) async {
  _now = DateTime.now().add(const Duration(days: 5));
  _frame = 0;
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = const Size(792, 1760);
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
    initialDark: false,
    welcomePending: false,
  );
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

Future<void> _finish(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump();
  expect(t.takeException(), isNull);
}

Map<String, Object?> _sample(WidgetTester t, String id, int ms) {
  final cue = _cue(id);
  final render = cue.evaluate().isEmpty ? null : _paint(t, cue);
  final row = _row(id);
  final r = row.evaluate().isEmpty ? null : t.getRect(row);
  final rect = r == null ? null : [r.left, r.top, r.width, r.height];
  return {
    'ms': ms,
    'rowRect': rect,
    'progress': render == null ? 1.0 : render.progress,
    'avatarShiftDp': render == null ? 0.0 : render.visualShift,
    'inkAlpha': render == null ? 0.0 : render.inkAlpha,
    'renderPaints': render == null ? 0 : render.debugPaints,
    'scheduledTransientCallbacks': t.binding.transientCallbackCount,
  };
}

void main() {
  testWidgets('real feed arrival capture, fixed geometry, finite local paint', (
    t,
  ) async {
    final (store, _) = await _boot(t);
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(microseconds: 33333));
      await _shot(t);
    }
    final pos = _position(t);
    expect(pos.pixels, closeTo(pos.minScrollExtent, .1));
    final post = _add(store, '新到的本班示例 · 周五分享听过的校园故事。');
    await t.pump();
    final row = _row(post.id);
    expect(row, findsOneWidget);
    final rect = t.getRect(row);
    final avatar = find.descendant(of: row, matching: find.byType(TileAvatar));
    final avatarRect = t.getRect(avatar);
    final cue = _cue(post.id);
    if (_before) {
      expect(cue, findsNothing);
    } else {
      expect(cue, findsOneWidget);
      expect(_paint(t, cue).progress, lessThan(1));
      expect(_paint(t, cue).visualShift, greaterThan(0));
      expect(_paint(t, cue).size.width, greaterThanOrEqualTo(48));
      expect(_paint(t, cue).size.height, greaterThanOrEqualTo(48));
    }
    final trace = <Map<String, Object?>>[_sample(t, post.id, 0)];
    await _shot(t);
    final beforeHook = debugOnRebuildDirtyWidget;
    int rowBuilds = 0, feedBuilds = 0, projectedRowBuilds = 0;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      beforeHook?.call(element, builtOnce);
      final type = element.widget.runtimeType.toString();
      if (element.widget is PostTile) rowBuilds++;
      if (type == '_Feed') feedBuilds++;
      if (type == '_ProjectedPostRow') projectedRowBuilds++;
    };
    try {
      for (var i = 1; i <= 20; i++) {
        await t.pump(const Duration(microseconds: 16667));
        trace.add(_sample(t, post.id, (i * 16.667).round()));
        expect(t.getRect(row), rect);
        expect(t.getRect(avatar), avatarRect);
        if (i.isEven) await _shot(t);
      }
    } finally {
      debugOnRebuildDirtyWidget = beforeHook;
    }
    expect(rowBuilds, 0);
    expect(feedBuilds, 0);
    expect(projectedRowBuilds, 0);
    if (!_before) {
      expect(trace.any((m) => (m['inkAlpha'] as num) > .4), isTrue);
      expect(_paint(t, cue).progress, 1);
      expect(_paint(t, cue).visualShift, 0);
      expect(_paint(t, cue).inkAlpha, closeTo(0, .001));
      expect(
        (trace.last['renderPaints'] as int),
        greaterThan(trace.first['renderPaints'] as int),
      );
    }
    await t.pumpAndSettle();
    expect(t.binding.transientCallbackCount, 0);
    for (var i = 0; i < 7; i++) {
      await t.pump(const Duration(microseconds: 33333));
      await _shot(t);
    }

    // True reader-away staging: preserve exact visible row, then use the
    // existing real new-post pill and native top return to merge the record.
    pos.jumpTo(850);
    await t.pumpAndSettle();
    final visible = find.byType(PostTile).hitTestable().first;
    final shown = t.widget<PostTile>(visible).data.id;
    final anchor = t.getRect(_row(shown));
    final pixels = pos.pixels;
    await _shot(t, keyframe: '01-reading-anchor');
    final pending = _add(store, '另一条真实到达的班级示例 · 阅读位置保留。');
    await t.pumpAndSettle();
    expect(t.getRect(_row(shown)), anchor);
    expect(pos.pixels, pixels);
    expect(_row(pending.id).hitTestable(), findsNothing);
    expect(_cue(pending.id), findsNothing);
    final notice = find.text('1 条新动态').hitTestable();
    expect(notice, findsOneWidget);
    await _shot(t, keyframe: '02-staged-real-notice');
    await t.tap(notice);
    final mergeTrace = <Map<String, Object?>>[];
    bool pulseSeen = false;
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(microseconds: 33333));
      final m = _sample(t, pending.id, (i * 33.333).round());
      mergeTrace.add(m);
      if ((m['progress'] as num) < 1) pulseSeen = true;
      if (i % 5 == 0) {
        await _shot(t, keyframe: '03-return-${(i * 33.333).round()}ms');
      }
    }
    await t.pumpAndSettle();
    expect(pos.pixels, closeTo(pos.minScrollExtent, .5));
    expect(_row(pending.id).hitTestable(), findsOneWidget);
    expect(notice, findsNothing);
    expect(pulseSeen, !_before);
    expect(t.binding.transientCallbackCount, 0);
    await _shot(t, keyframe: '04-settled-merged');
    if (_capture != null) {
      final summary = {
        'baseline': _before,
        'initialLoadedRows': 48,
        'directArrival': trace,
        'afterRealNewPostsPill': mergeTrace,
        'postTileRebuildsDuringDirectCue': rowBuilds,
        'projectedRowRebuildsDuringDirectCue': projectedRowBuilds,
        'feedRebuildsDuringDirectCue': feedBuilds,
        'idleTransientCallbacks': t.binding.transientCallbackCount,
        'directCaptureFramesAt30Hz': _frame,
        'directCommitFrameIndex': 8,
        'directSimulationStepMicroseconds': 16667,
        'mergeSimulationStepMicroseconds': 33333,
      };
      File(
        '$_capture/trace.json',
      ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(summary));
    }
    expect(t.takeException(), isNull);
    await _finish(t);
  });

  testWidgets(
    'only live authorized new rows, at most three, interruption and old restoration',
    (t) async {
      final (store, _) = await _boot(t);
      final newIds = <String>[];
      for (var i = 0; i < 6; i++) {
        newIds.add(_add(store, '真实批次 $i · 本班动态').id);
      }
      await t.pump();
      final active = _cues().evaluate().where((e) {
        final r = e.renderObject as dynamic;
        return r.progress < 1;
      }).length;
      expect(active, greaterThan(0));
      expect(active, lessThanOrEqualTo(3));
      final latest = newIds.last;
      final finder = _cue(latest);
      expect(finder, findsOneWidget);
      final signal = (t.widget(finder) as dynamic).signal;
      await t.pump(const Duration(milliseconds: 48));
      expect(signal.value, inExclusiveRange(0.0, 1.0));

      // A true reader drag cancels paint only; the list remains responsive.
      final pos = _position(t);
      final initial = pos.pixels;
      await t.dragFrom(const Offset(210, 420), const Offset(0, -160));
      await t.pumpAndSettle();
      expect(pos.pixels, greaterThan(initial));
      expect(signal.value, 1);
      expect(t.binding.transientCallbackCount, 0);
      pos.jumpTo(0);
      await t.pumpAndSettle();
      expect(signal.value, 1);

      final removed = _add(store, '真实删除与旧记录恢复检查');
      await t.pump();
      final goneCue = _cue(removed.id);
      expect(goneCue, findsOneWidget);
      final goneSignal = (t.widget(goneCue) as dynamic).signal;
      // Real deletion removes the row; no animation may keep its image or
      // avatar alive. Injecting the same record simulates a later store
      // restoration with its original creation timestamp.
      expect(await store.deletePost(removed), isTrue);
      await t.pumpAndSettle();
      expect(_row(removed.id), findsNothing);
      expect(store.postById(removed.id), isNull);
      expect(goneSignal.value, 1);
      store.posts.add(removed);
      store.markViewed(removed);
      await t.pumpAndSettle();
      expect(_row(removed.id), findsOneWidget);
      expect(_cue(removed.id), findsNothing);

      // Actual cross-class feed authorization, not merely a hidden row. The
      // fixture represents an already held/approved school record, then
      // invalidates its real policy revision and restores a new approval.
      await t.tap(find.text('全校').hitTestable().first);
      await t.pumpAndSettle();
      final approved = Post(
        id: 'tg-approved-other-class',
        authorId: 'radio',
        board: '全校',
        classId: 'other-fixture-class',
        body: '真实学校渠道授权测试 · 外班已审核示例',
        at: _now.subtract(const Duration(days: 2)).millisecondsSinceEpoch,
      );
      approved.publication.approvedRevision = approved.publication.revision;
      store.posts.add(approved);
      store.markViewed(approved);
      await t.pump();
      expect(store.inSchool(approved), isTrue);
      expect(_cue(approved.id), findsOneWidget);
      final approvedSignal = (t.widget(_cue(approved.id)) as dynamic).signal;
      approved.publication.changed();
      store.markViewed(approved);
      await t.pumpAndSettle();
      expect(store.inSchool(approved), isFalse);
      expect(store.postById(approved.id), isNull);
      expect(_row(approved.id), findsNothing);
      expect(approvedSignal.value, 1);
      approved.publication.approvedRevision = approved.publication.revision;
      store.markViewed(approved);
      await t.pumpAndSettle();
      expect(store.inSchool(approved), isTrue);
      expect(_row(approved.id), findsOneWidget);
      expect(_cue(approved.id), findsNothing);
      expect(t.binding.transientCallbackCount, 0);
      await _finish(t);
    },
  );

  testWidgets(
    'leaving channel/root or reducing motion never resurrects old cues',
    (t) async {
      final (store, _) = await _boot(t);
      final first = _add(store, '离开频道前的新增');
      await t.pump();
      final firstSignal = (t.widget(_cue(first.id)) as dynamic).signal;
      await t.tap(find.text('全校').hitTestable().first);
      await t.pumpAndSettle();
      expect(firstSignal.value, 1);

      final hidden = _add(store, '未浏览本班时真实到达的记录');
      await t.pumpAndSettle();
      await t.tap(find.text('本班').hitTestable().first);
      await t.pumpAndSettle();
      expect(_row(hidden.id), findsOneWidget);
      expect(_cue(hidden.id), findsNothing);

      final live = _add(store, '回到本班之后的真实新动态');
      await t.pump();
      expect(_cue(live.id), findsOneWidget);
      final liveSignal = (t.widget(_cue(live.id)) as dynamic).signal;
      final avatar = find.descendant(
        of: _row(live.id),
        matching: find.byType(TileAvatar),
      );
      // The paint-only offset does not displace the meaningful avatar target.
      await t.tap(avatar.hitTestable().first);
      await t.pumpAndSettle();
      expect(find.byType(XProfilePage), findsOneWidget);
      expect(liveSignal.value, 1);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(_row(live.id).hitTestable(), findsOneWidget);

      final tabLive = _add(store, '离开首页之前的另一个真实新动态');
      await t.pump();
      final tabSignal = (t.widget(_cue(tabLive.id)) as dynamic).signal;
      await t.tap(find.byTooltip('我的').hitTestable().first);
      await t.pumpAndSettle();
      expect(tabSignal.value, 1);
      final away = _add(store, '在其他顶层tab时到达的记录');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('首页').hitTestable().first);
      await t.pumpAndSettle();
      expect(_row(away.id), findsOneWidget);
      expect(_cue(away.id), findsNothing);

      final again = _add(store, '切回首页后正在真正出现的动态');
      await t.pump();
      expect(_cue(again.id), findsOneWidget);
      final againSignal = (t.widget(_cue(again.id)) as dynamic).signal;
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.pumpAndSettle();
      expect(againSignal.value, 1);
      final reduced = _add(store, '减少动效模式实际收到的新动态');
      await t.pumpAndSettle();
      expect(_row(reduced.id), findsOneWidget);
      expect(_cue(reduced.id), findsNothing);
      expect(t.binding.transientCallbackCount, 0);
      await _finish(t);
    },
  );
}

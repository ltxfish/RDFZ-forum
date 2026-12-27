// Opt-in synthetic host workload. Not Android frame timing, FPS or a device test.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'qa_navigation.dart';

const _count = 800, _nScroll = 60;
final _epoch = DateTime.utc(2026, 12, 25, 10);

String _fixture() {
  final day = _epoch.millisecondsSinceEpoch;
  return jsonEncode({
    'schema': 1,
    'mine': [
      for (var i = 0; i < _count; i++)
        {
          'id': 'qa-$i',
          'author': 'focus',
          'body': '测试专用样本 $i · 校园观察记录，确认滚动以后仍能找到这条记录。',
          'board': '本班级',
          'classId': i % 10 == 9 ? 'other-fixture-class' : ForumStore.demoClass,
          'at': day - i * 8000,
          if (i % 12 == 0) 'image': 'assets/campus.jpg',
        },
    ],
    'replies': [
      for (var i = 0; i < _count; i++)
        {
          'id': 'reply-$i',
          'parent': 'qa-$i',
          'body': '仅供合成测试',
          'author': 'orbit',
          'at': day + i,
          'classId': i % 10 == 9 ? 'other-fixture-class' : ForumStore.demoClass,
        },
    ],
  });
}

// Opt-in diagnostic only. Keep the timed scenario on the light callback; type
// and ancestor attribution has a real cost. Flutter 3.32's builtOnce is only
// updated when verbose debug printing is enabled, so track identity ourselves.
class _BuildComposition {
  final _seen = Expando<bool>('observed element');
  final types = <String, int>{},
      repeats = <String, int>{},
      contexts = <String, int>{};
  void _inc(Map<String, int> map, String key) => map[key] = (map[key] ?? 0) + 1;
  void observe(Element e) {
    final type = e.widget.runtimeType.toString();
    _inc(types, type);
    if (_seen[e] == true) _inc(repeats, type);
    _seen[e] = true;
    var scope = 'outside';
    e.visitAncestorElements((a) {
      final n = a.widget.runtimeType.toString();
      if (n == 'PostTile' ||
          n == '_XAction' ||
          n == 'XHomeScaffold' ||
          n.contains('Chrome') ||
          n.contains('SceneMotion')) {
        scope = n;
        return false;
      }
      return true;
    });
    _inc(contexts, '$scope:$type');
  }

  void reset() {
    types.clear();
    repeats.clear();
    contexts.clear();
  }

  Map<String, Object> get json => {
    'types': types,
    'repeated_element_types': repeats,
    'nearest_relevant_ancestor': contexts,
  };
}

class _Probe {
  int all = 0, tiles = 0;
  void count(Element e, bool builtOnce) {
    all++;
    if (e.widget is PostTile) tiles++;
  }

  void reset() {
    all = 0;
    tiles = 0;
  }
}

double _quantile(List<int> data, double p) {
  final a = [...data]..sort();
  return a[(p * a.length).ceil() - 1] / 1000;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('app / fixed synthetic feed workload', (t) async {
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(792, 1760);
    t.view.padding = const FakeViewPadding(top: 48, bottom: 32);
    t.view.viewPadding = const FakeViewPadding(top: 48, bottom: 32);
    addTearDown(t.view.reset);
    final probe = _Probe();
    final previous = debugOnRebuildDirtyWidget;
    final composition = Platform.environment['RDFZ_BUILD_COMPOSITION'] == '1'
        ? _BuildComposition()
        : null;
    debugOnRebuildDirtyWidget = composition == null
        ? probe.count
        : (element, builtOnce) {
            probe.count(element, builtOnce);
            composition.observe(element);
          };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    const channel = MethodChannel('campus.local');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final fixture = _fixture();
    messenger.setMockMethodCallHandler(
      channel,
      (c) async => c.method == 'read' ? fixture : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final s = ForumStore(clock: () => _epoch);
    final load = Stopwatch()..start();
    await t.runAsync(s.load);
    load.stop();
    expect(s.loadError, isNull);
    expect(s.posts.length, greaterThanOrEqualTo(_count));
    final mount = Stopwatch()..start();
    probe.reset();
    await t.pumpWidget(ForumApp(store: s));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    mount.stop();
    final report = <String, Object?>{
      'fixture_posts': _count,
      'fixture_replies': _count,
      'view_dp': '396x880',
      'host_load_ms': load.elapsedMicroseconds / 1000,
      'host_mount_ms': mount.elapsedMicroseconds / 1000,
      'mount_dirty_builds': probe.all,
      'mount_post_tile_builds': probe.tiles,
      'mounted_tiles_including_offstage_before_tabs': find
          .byType(PostTile, skipOffstage: false)
          .evaluate()
          .length,
    };
    await qaChooseChannel(t, '本班级');
    final visible = s.feedFor('本班级');
    expect(
      visible.any((p) => p.id == 'qa-9'),
      isFalse,
      reason: 'other class private',
    );
    expect(visible.any((p) => p.id == 'qa-0'), isTrue);
    final scroll = find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .hitTestable()
        .first;
    final pos = t.state<ScrollableState>(scroll).position;
    final start = pos.pixels;
    final gesture = await t.startGesture(t.getCenter(scroll));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(0, -16));
      await t.pump(const Duration(milliseconds: 16));
    }
    final samples = <int>[];
    probe.reset();
    composition?.reset();
    for (var i = 0; i < _nScroll; i++) {
      final w = Stopwatch()..start();
      await gesture.moveBy(const Offset(0, -16));
      await t.pump(const Duration(milliseconds: 16));
      samples.add(w.elapsedMicroseconds);
    }
    final last = pos.pixels;
    if (composition != null)
      stdout.writeln('RDFZ_SCROLL_COMPOSITION ${jsonEncode(composition.json)}');
    expect(
      last - start,
      greaterThan(900),
      reason: 'actually moved through the list',
    );
    report.addAll({
      'measured_drag_steps': _nScroll,
      'drag_distance_including_warmup': last - start,
      'drag_dirty_builds': probe.all,
      'drag_tile_builds': probe.tiles,
      'host_drag_step_p50_ms': _quantile(samples, 0.50),
      'host_drag_step_p95_ms': _quantile(samples, 0.95),
    });
    await gesture.up();
    await t.pumpAndSettle();
    final hit = find.byType(PostTile).hitTestable().first;
    final id = t.widget<PostTile>(hit).data.id;
    final post = s.postById(id)!;
    final prior = post.liked;
    probe.reset();
    final interaction = Stopwatch()..start();
    s.toggleLike(post);
    await t.pump();
    await t.pumpAndSettle();
    interaction.stop();
    expect(post.liked, isNot(prior));
    expect(
      t
          .widgetList<PostTile>(find.byType(PostTile))
          .any((w) => w.data.id == id && w.data.liked == post.liked),
      isTrue,
    );
    report.addAll({
      'like_dirty_builds': probe.all,
      'like_post_tile_builds': probe.tiles,
      'host_like_through_settle_ms': interaction.elapsedMicroseconds / 1000,
      'mounted_tiles_including_offstage_after_scroll': find
          .byType(PostTile, skipOffstage: false)
          .evaluate()
          .length,
    });
    expect(t.takeException(), isNull);
    stdout.writeln('RDFZ_WORKLOAD_JSON ${jsonEncode(report)}');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    // Decode/encode isolates use real scheduling; outside all measured steps.
    bool? written;
    unawaited(s.lastSave.then((v) => written = v));
    for (int i = 0; i < 120 && written == null; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    expect(written, isTrue, reason: 'fixture writes finish durably');
    s.dispose();
  });
}

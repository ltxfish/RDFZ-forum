// Deterministic synthetic pointer replay against the real app. Host debug pump
// latency and build counts, not Android presented FPS or physical frame timing.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
import 'qa_navigation.dart';

const _posts = 800;
final _clock = DateTime.utc(2030, 1, 2);
String _fixture() => jsonEncode({
  'schema': 1,
  'mine': [
    for (int i = 0; i < _posts; i++)
      {
        'id': 'silky-$i',
        'author': 'focus',
        'body': '同一校园演示样本 $i · sample message',
        'board': '本班级',
        'classId': i % 10 == 9 ? 'qa-other' : ForumStore.demoClass,
        'at': _clock.millisecondsSinceEpoch - 8000 * i,
        if (i % 12 == 0) 'image': 'assets/campus.jpg',
        if (i % 12 == 2) 'video': '/fixture/forum_media/video-$i-1.mp4',
      },
  ],
  'replies': [
    for (int i = 0; i < _posts; i++)
      {
        'id': 'silky-comment-$i',
        'parent': 'silky-$i',
        'body': '合成评论',
        'author': 'orbit',
        'classId': i % 10 == 9 ? 'qa-other' : ForumStore.demoClass,
        'at': _clock.millisecondsSinceEpoch + i,
      },
  ],
});

class _Players {
  final entries = <_Driver>[];
  final faults = <String>[];
  int peakOpen = 0, peakPlaying = 0;
  List<_Driver> get open => entries.where((p) => !p.closed).toList();
  List<_Driver> get playing => entries.where((p) => p.isPlaying).toList();
  ForumPlaybackDriver create(String file) {
    final p = _Driver(this, file);
    entries.add(p);
    peakOpen = open.length > peakOpen ? open.length : peakOpen;
    return p;
  }
}

class _Driver implements ForumPlaybackDriver {
  _Driver(this.pool, this.file);
  final _Players pool;
  final String file;
  bool closed = false, isPlaying = false, muted = false;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> setMuted(bool v) async {
    if (closed) pool.faults.add('mute after close');
    muted = v;
  }

  @override
  Future<void> play() async {
    if (closed || !muted) pool.faults.add('unsafe play');
    isPlaying = true;
    final n = pool.playing.length;
    if (n > pool.peakPlaying) pool.peakPlaying = n;
  }

  @override
  Future<void> pause() async {
    isPlaying = false;
  }

  @override
  Future<void> dispose() async {
    if (closed) pool.faults.add('double close');
    closed = true;
    isPlaying = false;
  }

  @override
  double get aspectRatio => 16 / 9;
  @override
  Widget surface() => const ColoredBox(color: Colors.black);
}

class _Counter {
  final seen = Expando<bool>('observed element');
  int all = 0, repeat = 0, tiles = 0, repeatedTiles = 0;
  void reset() {
    all = repeat = tiles = repeatedTiles = 0;
  }

  void visit(Element e, bool ignored) {
    all++;
    final r = seen[e] ?? false;
    if (r) repeat++;
    seen[e] = true;
    if (e.widget is PostTile) {
      tiles++;
      if (r) repeatedTiles++;
    }
  }

  Map<String, int> get report => {
    'builds': all,
    'repeated': repeat,
    'tiles': tiles,
    'repeated_tiles': repeatedTiles,
  };
}

class _Replay {
  _Replay(this.t, this.hz, this.counter);
  final WidgetTester t;
  final int hz;
  final _Counter counter;
  Duration get tick => Duration(microseconds: (1000000 / hz).round());
  final samples = <int>[];
  final results = <String, Object>{};
  void begin() {
    samples.clear();
    counter.reset();
  }

  Future<void> step([Future<void> Function()? action]) async {
    final w = Stopwatch()..start();
    if (action != null) await action();
    await t.pump(tick);
    samples.add(w.elapsedMicroseconds);
  }

  Future<void> frames(int count) async {
    for (var i = 0; i < count; i++) await step();
  }

  Future<void> settle() async {
    // Guard against lingering tickers, while allowing a normal native route or
    // image return flight. No arbitrary pumpAndSettle default of 10 minutes.
    var frames = 0;
    while (t.binding.hasScheduledFrame && frames < hz * 2) {
      await step();
      frames++;
    }
    expect(
      frames,
      lessThan(hz * 2),
      reason: 'interactive transition should settle promptly',
    );
    expect(t.takeException(), isNull);
  }

  void end(String name) {
    final sorted = [...samples]..sort();
    double p(double x) => sorted[(x * sorted.length).ceil() - 1] / 1000;
    results[name] = {
      'samples': sorted.length,
      'host_input_plus_pump_p50_ms': p(.50),
      'host_input_plus_pump_p95_ms': p(.95),
      'host_input_plus_pump_p99_ms': p(.99),
      'host_wall_steps_over_nominal_budget': sorted
          .where((n) => n > 1000000 / hz)
          .length,
      ...counter.report,
    };
  }
}

Finder _sem(String label) => find
    .byWidgetPredicate(
      (w) =>
          w is Semantics &&
          w.properties.label == label &&
          w.properties.button == true,
    )
    .hitTestable();
Finder _postTile(String id) =>
    find.byWidgetPredicate((w) => w is PostTile && w.data.id == id);
Finder _postAction(String id, String label) => find
    .descendant(
      of: _postTile(id),
      matching: find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.button == true &&
            (w.properties.label ?? '').startsWith(label),
      ),
    )
    .hitTestable();
Finder _visibleScroll() => find
    .byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    )
    .hitTestable()
    .first;

Future<void> _loadFonts(WidgetTester t) async {
  final dir = Platform.environment['CJK_FONT_DIR'];
  if (dir == null) return;
  await t.runAsync(() async {
    final regular = File('$dir/NotoSansSC-Regular.otf').readAsBytesSync();
    final bold = File('$dir/NotoSansSC-Bold.otf').readAsBytesSync();
    for (final family in ['Roboto', 'FlutterTest'])
      await (FontLoader(family)
            ..addFont(Future.value(ByteData.sublistView(regular)))
            ..addFont(Future.value(ByteData.sublistView(bold))))
          .load();
  });
}

void main() {
  final targetEnv = Platform.environment['RDFZ_REPLAY_HZ'];
  final rates = targetEnv == null ? [60, 90, 120] : [int.parse(targetEnv)];
  for (final hz in rates) {
    testWidgets('full app interrupted gestures @${hz} synthetic Hz', (t) async {
      await _loadFonts(t);
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = const Size(792, 1760);
      t.view.padding = const FakeViewPadding(top: 48, bottom: 32);
      t.view.viewPadding = const FakeViewPadding(top: 48, bottom: 32);
      addTearDown(t.view.reset);
      final players = _Players();
      final group = ForumVideoCoordinator(createPlayer: players.create);
      final counter = _Counter();
      final old = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = counter.visit;
      addTearDown(() => debugOnRebuildDirtyWidget = old);
      final p = _Replay(t, hz, counter);
      const channel = MethodChannel('campus.local');
      final mess =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      int mockWrites = 0;
      String? persisted;
      mess.setMockMethodCallHandler(channel, (c) async {
        if (c.method == 'read') return _fixture();
        if (c.method == 'save') {
          mockWrites++;
          persisted = c.arguments as String;
        }
        return null;
      });
      addTearDown(() => mess.setMockMethodCallHandler(channel, null));
      final s = ForumStore(clock: () => _clock);
      await t.runAsync(s.load);
      expect(s.loadError, isNull);
      await t.pumpWidget(
        ForumVideoScope(
          coordinator: group,
          child: ForumApp(store: s),
        ),
      );
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      await qaChooseChannel(t, '本班级');
      final shell = t.state<HomeShellState>(find.byType(HomeShell));
      final nav = Navigator.of(t.element(find.byType(HomeShell)));
      expect(s.feedFor('本班级').any((x) => x.id == 'silky-9'), isFalse);
      final scroll = _visibleScroll();
      final pos = t.state<ScrollableState>(scroll).position;
      final first = pos.pixels;
      final gesture = await t.startGesture(t.getCenter(scroll));
      final delta = Offset(0, -1000 / hz);
      for (int i = 0; i < (hz * .2).round(); i++) {
        await gesture.moveBy(delta);
        await t.pump(p.tick);
      }
      p.begin();
      for (int i = 0; i < hz * 2; i++) {
        await p.step(() => gesture.moveBy(delta));
      }
      p.end('long_drag');
      expect(pos.pixels - first, greaterThan(1850));
      final travel = pos.pixels - first;
      // Interrupt actual finger movement with reversal; chrome must recover and
      // release without swallowing the next independent gesture.
      p.begin();
      for (int i = 0; i < (hz * .30).round(); i++) {
        await p.step(() => gesture.moveBy(Offset(0, 1000 / hz)));
      }
      await gesture.up();
      await p.settle();
      p.end('reversal_release');
      pos.jumpTo(0);
      await t.pumpAndSettle();
      final chosen = s.postById('silky-0')!;
      final prior = chosen.liked, saved = chosen.bookmarked;
      p.begin();
      for (int i = 0; i < 8; i++) {
        await p.step(() => t.tap(_postAction(chosen.id, '喜欢')));
        await p.frames(2);
        expect(
          s.postById(chosen.id)!.liked,
          i.isEven ? !prior : prior,
          reason: 'each like reaches the actual model',
        );
      }
      await p.settle();
      p.end('like_burst');
      expect(chosen.liked, prior);
      p.begin();
      for (int i = 0; i < 6; i++) {
        await p.step(() => t.tap(_postAction(chosen.id, '收藏')));
        await p.frames(1);
        expect(
          s.postById(chosen.id)!.bookmarked,
          i.isEven ? !saved : saved,
          reason: 'each bookmark reaches the actual model',
        );
      }
      await p.settle();
      p.end('bookmark_burst');
      expect(chosen.bookmarked, saved);
      // Rapid actual bottom navigation (no arbitrary settling between taps).
      p.begin();
      for (final label in ['搜索', '收藏', '我的', '首页', '搜索', '首页']) {
        expect(_sem(label), findsOneWidget);
        await p.step(() => t.tap(_sem(label)));
        await p.frames(2);
      }
      await p.settle();
      p.end('rapid_tabs');
      expect(shell.index, HomeShell.home);
      // A mid-entry reverse must preserve the real underlying feed.
      Future<void> openDetail() async {
        final tile = _postTile(chosen.id);
        final text = find
            .descendant(
              of: tile,
              matching: find.text(chosen.body, findRichText: true),
            )
            .hitTestable()
            .first;
        await t.tap(text);
      }

      p.begin();
      for (int i = 0; i < 3; i++) {
        await p.step(openDetail);
        await p.frames((hz * .08).round());
        expect(find.byType(PostDetailScreen), findsOneWidget);
        nav.pop();
        await p.step();
        await p.settle();
        expect(find.byType(PostDetailScreen), findsNothing);
      }
      p.end('interrupted_detail_push_pop');
      expect(nav.canPop(), isFalse);
      // Genuine edge-back gesture: cancel a short swipe, then complete a long swipe.
      await openDetail();
      await t.pumpAndSettle();
      p.begin();
      Future<void> edge(double amount) async {
        final g = await t.startGesture(const Offset(2, 340));
        for (int i = 0; i < 12; i++)
          await p.step(() => g.moveBy(Offset(amount / 12, 0)));
        await p.frames((hz * .16).round());
        await g.up();
        await p.settle();
      }

      await edge(70);
      expect(
        find.byType(PostDetailScreen),
        findsOneWidget,
        reason: 'short edge-back should cancel',
      );
      await edge(332);
      expect(
        find.byType(PostDetailScreen),
        findsNothing,
        reason: 'long edge-back commits',
      );
      p.end('edge_back_cancel_commit');
      // Composer push plus actual typing and native inset simulation. Popping
      // with a draft may intentionally prompt; skip destructive submission.
      p.begin();
      unawaited(nav.pushNamed(AppRoutes.compose));
      await p.step();
      await p.settle();
      expect(find.byType(ComposeScreen), findsOneWidget);
      t.view.viewInsets = const FakeViewPadding(bottom: 480);
      await p.step();
      t.view.resetViewInsets();
      await p.step();
      nav.pop();
      await p.step();
      await p.settle();
      expect(find.byType(ComposeScreen), findsNothing);
      p.end('composer_insets');
      // Actual photo widget -> Hero/viewer, interrupted short swipe, committed
      // dismissal. No native photo picker or student images.
      p.begin();
      final image = find
          .descendant(
            of: _postTile(chosen.id),
            matching: find.byType(XPostImage),
          )
          .hitTestable();
      expect(image, findsOneWidget);
      await p.step(() => t.tap(image));
      await p.settle();
      expect(find.byType(XImageViewer), findsOneWidget);
      Future<void> photoDrag(double distance) async {
        final g = await t.startGesture(const Offset(180, 400));
        for (var i = 0; i < 12; i++)
          await p.step(() => g.moveBy(Offset(0, distance / 12)));
        await p.frames((hz * .18).round());
        await g.up();
        await p.settle();
      }

      await photoDrag(70);
      expect(find.byType(XImageViewer), findsOneWidget);
      await photoDrag(280);
      expect(find.byType(XImageViewer), findsNothing);
      p.end('image_swipe_cancel_commit');
      expect(nav.canPop(), isFalse);
      // Stable visible video, app inactivity, then cover and resume. Exact
      // native resources aren't measured; the injectable decoder is synthetic.
      final video = _postTile('silky-2');
      await t.scrollUntilVisible(video, 160, scrollable: _visibleScroll());
      await t.ensureVisible(video);
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 200));
      await t.pump();
      expect(
        players.playing.length,
        1,
        reason: 'positive control: video actually started',
      );
      p.begin();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await p.step();
      expect(players.playing, isEmpty);
      await p.frames(2);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await p.step();
      await p.frames((hz * .20).ceil());
      await p.settle();
      expect(players.playing.length, 1);
      unawaited(nav.pushNamed(AppRoutes.post, arguments: PostArgs(chosen.id)));
      await p.step();
      await p.settle();
      expect(players.playing, isEmpty);
      nav.pop();
      await p.step();
      await p.settle();
      await p.frames((hz * .20).ceil());
      expect(players.playing.length, 1);
      p.end('video_background_cover_resume');
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      group.dispose();
      expect(players.open, isEmpty);
      expect(players.faults, isEmpty);
      expect(players.peakOpen, 1);
      expect(players.peakPlaying, 1);
      bool? savedOk;
      unawaited(s.lastSave.then((value) => savedOk = value));
      // Let compute isolates complete in real time, then flush their callbacks
      // in the fake test zone. This happens outside ALL measured interactions.
      for (int i = 0; i < 120 && savedOk == null; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump();
      }
      expect(savedOk, isTrue, reason: 'all queued writes drain durably');
      expect(mockWrites, greaterThan(0));
      final disk = jsonDecode(persisted!) as Map;
      expect((disk['likes'] as List).contains(chosen.id), prior);
      expect((disk['saved'] as List).contains(chosen.id), saved);
      stdout.writeln(
        'RDFZ_SILKY_STRESS ${jsonEncode({'synthetic_hz': hz, 'nominal_budget_ms': 1000 / hz, 'effective_initial_drag_dp': travel, 'fixture_posts': _posts, 'cjk_font_loaded': Platform.environment['CJK_FONT_DIR'] != null, 'simulated_peak_decoders': players.peakOpen, 'mock_native_save_calls': mockWrites, 'simulated_peak_playing': players.peakPlaying, 'scenarios': p.results})}',
      );
    });
  }
}

// Actual Flutter widget-engine pixels and local store interaction.
// Virtual sampling intervals are not physical-device FPS.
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
import 'package:tweaxy/widgets/motion/reaction_motion.dart';
import 'advanced_test_support.dart'
    show advancedCaptureTimestamp, advancedWriteCaptureTimestamp;

const _channel = MethodChannel('device.like.actual');
const _id = 'device-like-real-post';
const _body = '午休的图书馆很安静，刚好读完一页很喜欢的书。';
const _replyId = 'device-like-real-reply';
final _before = Platform.environment['RDFZ_0312_FEED_VARIANT'] == 'before';
final _out = Platform.environment['RDFZ_LIKE_CAPTURE'];
final _root = GlobalKey();
bool _loadedFonts = false;

class _Disk {
  String raw = '{}';
  String? clipboard;
  bool fail = false, copyFail = false;
  int writes = 0, copies = 0;
  void install() {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'read') return raw;
      if (call.method == 'save') {
        writes++;
        if (fail) throw PlatformException(code: 'disk-full');
        raw = call.arguments as String;
      }
      return null;
    });
    m.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copies++;
        if (copyFail) throw PlatformException(code: 'clipboard-unavailable');
        clipboard = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      m.setMockMethodCallHandler(_channel, null);
      m.setMockMethodCallHandler(SystemChannels.platform, null);
    });
  }
}

Future<void> _fonts(WidgetTester t) async {
  if (_out == null || _loadedFonts) return;
  final dir = Platform.environment['CJK_FONT_DIR'] ?? '';
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '';
  await t.runAsync(() async {
    final files = [
      for (final alternatives in [
        ['NotoSansCJKsc-Regular.otf', 'NotoSansSC-Regular.otf'],
        ['NotoSansCJKsc-Bold.otf', 'NotoSansSC-Bold.otf'],
      ])
        alternatives
            .map((n) => File('$dir/$n'))
            .firstWhere(
              (f) => f.existsSync(),
              orElse: () => File('$dir/${alternatives.first}'),
            ),
    ];
    for (final family in [
      'Roboto',
      'MiSans',
      'Noto Sans CJK SC',
      'NotoSansSC',
      'sans-serif',
      'FlutterTest',
      'MaterialIcons',
    ]) {
      final paths = family == 'MaterialIcons'
          ? [
              File(
                '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
              ),
            ]
          : files;
      final loader = FontLoader(family);
      var found = false;
      for (final f in paths) {
        if (!f.existsSync()) continue;
        found = true;
        loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      }
      if (found) await loader.load();
    }
  });
  _loadedFonts = true;
}

void _viewport(WidgetTester t, {bool narrow = false}) {
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = narrow ? const Size(640, 1440) : const Size(792, 1760);
  t.view.padding = const FakeViewPadding(top: 48, bottom: 36);
  t.view.viewPadding = const FakeViewPadding(top: 48, bottom: 36);
  if (narrow) {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  addTearDown(t.view.reset);
}

Future<(ForumStore, Post, Reply, AppearanceController)> _boot(
  WidgetTester t,
  _Disk d, {
  bool narrow = false,
  bool dark = false,
  MotionStyle motion = MotionStyle.vivid,
}) async {
  _viewport(t, narrow: narrow);
  await _fonts(t);
  d.install();
  final now = DateTime.now().add(const Duration(days: 3));
  final s = ForumStore(channel: _channel, clock: () => now);
  await s.load();
  final post = Post(
    id: _id,
    authorId: 'read',
    board: '本班级',
    body: _body,
    at: now.millisecondsSinceEpoch,
    likes: 9,
  );
  final reply = Reply(
    id: _replyId,
    postId: post.id,
    authorId: 'court',
    body: '带书一起看。',
    at: now.millisecondsSinceEpoch - 100,
    likes: 2,
  );
  s.posts.add(post);
  s.replies.add(reply);
  const authors = ['focus', 'orbit', 'radio', 'read'];
  for (var i = 0; i < 24; i++) {
    s.posts.add(
      Post(
        id: 'device-like-fill-$i',
        authorId: authors[i % 4],
        body: '课堂与校园日常的测试动态 ${i + 1}',
        board: '本班级',
        at: now.millisecondsSinceEpoch - (i + 1) * 10000,
        likes: i,
      ),
    );
  }
  final appearance = AppearanceController.memory(
    initialDark: dark,
    welcomePending: false,
  )..setMotion(motion);
  addTearDown(() {
    appearance.dispose();
    s.dispose();
  });
  await t.pumpWidget(
    RepaintBoundary(
      key: _root,
      child: ForumApp(store: s, appearance: appearance),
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
  expect(_row(_id), findsOneWidget);
  return (s, post, reply, appearance);
}

Finder _row(String id) => find.byKey(ValueKey('post-$id'));
Finder _inside(Finder owner, Finder inner) =>
    find.descendant(of: owner, matching: inner);
Finder _like(Finder owner) =>
    _inside(owner, find.bySemanticsLabel(RegExp(r'^喜欢(?:，|$)')));
Finder _heart(Finder owner) =>
    _inside(owner, find.byKey(const ValueKey('heart-reaction')));
Finder _burst([Finder? owner]) {
  final all = find.byKey(const ValueKey('like-burst'));
  return owner == null ? all : _inside(owner, all);
}

ReactionShapePainter _shape(WidgetTester t, Finder owner) =>
    t.widget<CustomPaint>(_heart(owner)).painter! as ReactionShapePainter;
dynamic _paintBurst(WidgetTester t, Finder f) =>
    t.widget<CustomPaint>(f).painter!;

Future<void> _shot(WidgetTester t, String name) async {
  if (_out == null) return;
  final sampleClock = advancedCaptureTimestamp(t);
  await t.runAsync(() async {
    final boundary =
        _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final im = await boundary.toImage(pixelRatio: 2);
    try {
      final bytes = (await im.toByteData(format: ui.ImageByteFormat.png))!;
      final file = File('$_out/$name.png');
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      advancedWriteCaptureTimestamp(file, sampleClock);
    } finally {
      im.dispose();
    }
  });
}

Future<void> _finish(WidgetTester t) async {
  expect(t.takeException(), isNull);
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'actual offline vivid like uninterrupted and mid-flight unlike/re-like seam',
    (t) async {
      final (s, p, _, _) = await _boot(t, _Disk());
      final row = _row(p.id);
      final like = _like(row).hitTestable();
      expect(like, findsOneWidget);
      final rect = t.getRect(like);
      final realRow = t.getRect(row);
      final heart = t.getRect(_heart(row));
      expect(rect.size.shortestSide, greaterThanOrEqualTo(48 - 1e-6));
      final samples = <Map<String, Object?>>[];
      void record(String phase, double virtualMs) {
        final shape = _shape(t, row);
        final burst = _burst(row);
        samples.add({
          'phase': phase,
          'virtualMs': virtualMs,
          'scale': shape.scale,
          'progress': shape.progress,
          'particles': burst.evaluate().isEmpty
              ? 0
              : _paintBurst(t, burst).visibleParticles,
          'actualCount': p.likes,
          'actualLiked': p.liked,
          'burstPresent': burst.evaluate().isNotEmpty,
          'activeClock': (shape.position is AnimationController)
              ? (shape.position as AnimationController).isAnimating
              : false,
          'ink': shape.outlineInk.toARGB32(),
          'particleAlpha': burst.evaluate().isEmpty
              ? 0.0
              : _paintBurst(t, burst).inkAlpha,
        });
        expect(t.getRect(row), realRow);
        expect(t.getRect(_heart(row)), heart);
        expect(t.getRect(like), rect);
      }

      await _shot(t, 'vivid-idle');
      await t.tap(like);
      await t.pump();
      expect(p.liked, isTrue);
      expect(p.likes, 10);
      expect(s.postById(p.id)!.liked, isTrue);
      final originalClock = _shape(t, row).position;
      for (var i = 0; i <= 30; i++) {
        if (i > 0) await t.pump(const Duration(microseconds: 16667));
        record('nominal', i * 16.667);
        expect(_shape(t, row).position, same(originalClock));
        await _shot(t, 'nominal-${i.toString().padLeft(3, '0')}');
      }
      expect(samples.any((r) => r['particles'] == 14), isTrue);
      expect(
        samples
            .where((r) => (r['virtualMs'] as double) >= 433)
            .every((r) => r['particles'] == 0),
        isTrue,
      );
      await t.pumpAndSettle();
      expect(_shape(t, row).progress, 1);
      expect(_shape(t, row).scale, 1);
      expect(_burst(), findsNothing);
      await t.tap(like);
      await t.pumpAndSettle();
      expect(p.liked, isFalse);
      expect(p.likes, 9);

      // At identical virtual time, sample before/after genuine rapid reversal.
      // The old sprite envelope jumps even though the underlying spring does
      // not; the optimized candidate must retain the actual painted scale.
      await t.tap(like);
      await t.pump();
      for (var i = 0; i <= 4; i++) {
        if (i > 0) await t.pump(const Duration(microseconds: 11111));
        record('compress', i * 11.111);
        await _shot(t, 'rapid-${i.toString().padLeft(3, '0')}');
      }
      final beforeReverse = _shape(t, row).scale;
      final beforePosition = _shape(t, row).progress;
      expect(_burst(row), findsOneWidget);
      await t.tap(like);
      await t.pump();
      expect(p.liked, isFalse);
      expect(p.likes, 9);
      expect(_shape(t, row).position, same(originalClock));
      expect(_shape(t, row).progress, closeTo(beforePosition, 1e-7));
      expect(_burst(row), findsNothing);
      record('reverse-seam', 44.444);
      final reverseJump = (_shape(t, row).scale - beforeReverse).abs();
      await _shot(t, 'rapid-005');
      if (_before) {
        expect(
          reverseJump,
          greaterThan(.30),
          reason: 'reproduce actual old visual discontinuity',
        );
      } else {
        expect(
          reverseJump,
          lessThan(.015),
          reason: 'same visible pose at the retarget',
        );
      }
      for (var i = 1; i <= 3; i++) {
        await t.pump(const Duration(microseconds: 11111));
        record('unlike', 44.444 + i * 11.111);
        await _shot(t, 'rapid-${(5 + i).toString().padLeft(3, '0')}');
      }

      final beforeRelike = _shape(t, row).scale;
      final posRelike = _shape(t, row).progress;
      await t.tap(like);
      await t.pump();
      expect(p.liked, isTrue);
      expect(p.likes, 10);
      expect(_shape(t, row).position, same(originalClock));
      expect(_shape(t, row).progress, closeTo(posRelike, 1e-7));
      final relikeJump = (_shape(t, row).scale - beforeRelike).abs();
      if (!_before) expect(relikeJump, lessThan(.015));
      record('relike-seam', 77.777);
      await _shot(t, 'rapid-009');
      for (var i = 1; i <= 40; i++) {
        await t.pump(const Duration(microseconds: 11111));
        record('relike', 77.777 + i * 11.111);
        await _shot(t, 'rapid-${(9 + i).toString().padLeft(3, '0')}');
      }
      if (!_before) {
        final afterRelike = samples
            .where((f) => f['phase'] == 'relike')
            .toList();
        expect(
          afterRelike.every((f) => (f['scale'] as double) >= .26 - 1e-7),
          isTrue,
        );
        expect(
          afterRelike.firstWhere(
                (f) => (f['scale'] as double) >= .75,
              )['virtualMs']
              as double,
          lessThanOrEqualTo(77.777 + 100.001),
          reason:
              'a repeated press must visibly recover instead of lingering at minimum',
        );
        expect(
          samples
              .where((f) => f['phase'] == 'nominal')
              .any(
                (f) => (f['scale'] as double) >= 1.30 && f['particles'] == 14,
              ),
          isTrue,
        );
      }
      await t.pumpAndSettle();
      expect(_burst(), findsNothing);
      expect(_shape(t, row).scale, 1);
      expect(p.likes, 10);
      expect(t.binding.transientCallbackCount, 0);
      final result = {
        'variant': _before ? 'before' : 'stage1.1',
        'reverseScaleJump': reverseJump,
        'relikeScaleJump': relikeJump,
        'virtualSamples': 'nominal 16.667ms; interruption 11.111ms',
        'samples': samples,
      };
      debugPrint('OFFLINE_0312_REACTION_TRACE ${jsonEncode(result)}');
      if (_out != null)
        File(
          '$_out/reaction-trace.json',
        ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(result));
      await _finish(t);
    },
  );

  testWidgets(
    'actual narrow quick mode finite cue, reduced mode state change without motion',
    (t) async {
      final (s, p, _, appearance) = await _boot(
        t,
        _Disk(),
        dark: true,
        narrow: true,
        motion: MotionStyle.quick,
      );
      final row = _row(p.id);
      final like = _like(row);
      // A default alignment of zero puts a large-type action under the
      // auto-hiding header. Center the real Scrollable target in the viewport
      // before exercising the preference change and actual hit geometry.
      await Scrollable.ensureVisible(t.element(like), alignment: .5);
      await t.pumpAndSettle();
      expect(like.hitTestable(), findsOneWidget);
      final rect = t.getRect(like);
      expect(rect.size.shortestSide, greaterThanOrEqualTo(48 - 1e-6));
      await t.tap(like.hitTestable());
      await t.pump();
      await t.pump(const Duration(milliseconds: 85));
      expect(p.liked, isTrue);
      expect(p.likes, 10);
      expect(_burst(row), findsOneWidget);
      await _shot(t, 'quick-narrow-085ms');
      await t.pump(const Duration(milliseconds: 155));
      if (_before) {
        expect(_burst(row), findsOneWidget);
      } else {
        expect(_burst(row), findsNothing);
      }
      expect(t.getRect(like), rect);
      await _shot(t, 'quick-narrow-240ms');
      await t.pumpAndSettle();
      expect(t.binding.transientCallbackCount, 0);
      appearance.setMotion(MotionStyle.off);
      await t.pumpAndSettle();
      await t.tap(like.hitTestable());
      await t.pump();
      expect(s.postById(p.id)!.liked, isFalse);
      expect(p.likes, 9);
      expect(_shape(t, row).progress, 0);
      expect(_shape(t, row).scale, 1);
      expect(_burst(row), findsNothing);
      expect(t.getRect(like), rect);
      await _shot(t, 'reduced-narrow-unlike');
      await t.pumpAndSettle();
      expect(t.binding.transientCallbackCount, 0);
      await _finish(t);
    },
  );
}

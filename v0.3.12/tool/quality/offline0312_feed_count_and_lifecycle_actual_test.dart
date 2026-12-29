// Actual Flutter widget-engine pixels and local store interaction.
// Virtual sampling intervals are not physical-device FPS.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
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
final _before = Platform.environment['RDFZ_0312_COUNT_VARIANT'] == 'before';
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
  int initialLikes = 9,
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
    likes: initialLikes,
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

class _CounterRead {
  const _CounterRead(this.value, this.color);
  final double value;
  final Color color;
  Map<String, Object> describe() => {'value': value, 'color': color.toARGB32()};
}

Finder _counter(Finder row) => _inside(_like(row), find.byType(ReactionCount));
Finder _heart(Finder row) =>
    _inside(row, find.byKey(const ValueKey('heart-reaction')));
Finder _burst(Finder row) =>
    _inside(row, find.byKey(const ValueKey('like-burst')));
ReactionShapePainter _shape(WidgetTester t, Finder row) =>
    t.widget<CustomPaint>(_heart(row)).painter! as ReactionShapePainter;
dynamic _burstPainter(WidgetTester t, Finder row) =>
    t.widget<CustomPaint>(_burst(row)).painter!;
_CounterRead _read(WidgetTester t, Finder row) {
  final owner = _counter(row);
  expect(owner, findsOneWidget);
  final rolling = t.widgetList<FractionalTranslation>(
    find.descendant(of: owner, matching: find.byType(FractionalTranslation)),
  );
  for (final face in rolling) {
    if (face.translation.dy <= 0 && face.child is ClipRect) {
      final faceText = (face.child! as ClipRect).child! as Text;
      return _CounterRead(
        double.parse(faceText.data!) - face.translation.dy,
        faceText.style!.color!,
      );
    }
  }
  final text = t.widget<Text>(
    find.descendant(of: owner, matching: find.byType(Text)).first,
  );
  return _CounterRead(double.parse(text.data!), text.style!.color!);
}

double _inkDelta(Color a, Color b) => math.sqrt(
  math.pow(a.r - b.r, 2) + math.pow(a.g - b.g, 2) + math.pow(a.b - b.b, 2),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'actual nominal and fast reverse keep complete integers, recognizable heart, '
    '14 original particles outside the count lane',
    (t) async {
      final (_, p, _, _) = await _boot(t, _Disk());
      final row = _row(p.id), like = _like(_row(p.id)).hitTestable();
      final hit = t.getRect(like), rect = t.getRect(row);
      expect(hit.size.shortestSide, greaterThanOrEqualTo(48 - 1e-6));
      final samples = <Map<String, Object?>>[];
      double minimum = 1.0, maxScale = 1.0;
      bool sawOldClipped = false, sawParticles = false;
      void read(String phase, int ms) {
        final actual = p.likes, shape = _shape(t, row);
        final counter = _counter(row);
        final texts = t
            .widgetList<Text>(_inside(counter, find.byType(Text)))
            .toList();
        final counterLabel = texts.map((x) => x.data!).join('/');
        final clipped = _inside(
          counter,
          find.byType(ClipRect),
        ).evaluate().isNotEmpty;
        if (_before) {
          sawOldClipped |= clipped;
        } else {
          expect(
            texts,
            hasLength(1),
            reason: 'only the actual integer is painted',
          );
          expect(counterLabel, '$actual');
          expect(clipped, isFalse, reason: 'no old integer fragments');
          expect(
            texts.single.style!.color,
            t.widget<ReactionCount>(counter).style.color,
          );
          expect(shape.scale, greaterThanOrEqualTo(.84 - 1e-8));
          final dynamic rs = shape;
          final Color ink = rs.outlineInk;
          final expected = Color.lerp(
            shape.neutral,
            shape.accent,
            p.liked
                ? math.max(shape.progress, .78)
                : math.min(shape.progress, .22),
          )!;
          expect(ink, expected);
        }
        final burst = _burst(row);
        if (burst.evaluate().isNotEmpty) {
          final dynamic painter = _burstPainter(t, row);
          if (painter.visibleParticles > 0) {
            sawParticles = true;
            expect(painter.visibleParticles, 14);
            if (!_before) {
              final burstRect = t.getRect(burst);
              final List<Rect> bounds = painter.visibleParticleBounds(
                burstRect.size,
              );
              expect(bounds, hasLength(14));
              final textRect = t.getRect(_inside(counter, find.byType(Text)));
              // The original radial layers may curve around the numeral,
              // never be painted over the adjacent complete integer.
              for (final dot in bounds) {
                expect(
                  dot.right + burstRect.left,
                  lessThanOrEqualTo(textRect.left - .5 + 1e-6),
                );
              }
            }
          }
        }
        expect(t.getRect(like), hit);
        expect(t.getRect(row), rect);
        minimum = math.min(minimum, shape.scale);
        maxScale = math.max(maxScale, shape.scale);
        samples.add({
          'phase': phase,
          'ms': ms,
          'actualCount': actual,
          'label': counterLabel,
          'clipped': clipped,
          'scale': shape.scale,
          'progress': shape.progress,
        });
      }

      await _shot(t, 'normal-idle');
      await t.tap(like);
      await t.pump();
      expect(p.likes, 10);
      expect(p.liked, isTrue);
      read('normal', 0);
      if (_before) {
        expect(_read(t, row).value, 9);
      }
      await _shot(t, 'normal-000');
      for (var i = 1; i <= 42; i++) {
        await t.pump(const Duration(microseconds: 11111));
        read('normal', i * 11);
        if (i % 2 == 0)
          await _shot(t, 'normal-${i.toString().padLeft(3, '0')}');
      }
      await t.pumpAndSettle();
      expect(_read(t, row).value, 10);
      expect(_burst(row), findsNothing);
      expect(sawParticles, isTrue);
      expect(maxScale, inInclusiveRange(1.30, 1.36));
      if (_before) {
        expect(minimum, lessThan(.4));
        expect(sawOldClipped, isTrue);
      } else {
        expect(minimum, greaterThanOrEqualTo(.84));
      }
      await t.tap(like);
      await t.pumpAndSettle();
      expect(p.likes, 9);
      await t.tap(like);
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      final before = _shape(t, row).scale;
      read('rapid-pre', 50);
      await _shot(t, 'rapid-000');
      await t.tap(like);
      await t.pump();
      expect(p.likes, 9);
      expect(p.liked, isFalse);
      read('rapid-reverse-zero', 50);
      expect(_shape(t, row).scale, closeTo(before, 1e-6));
      await _shot(t, 'rapid-001');
      await t.pump(const Duration(milliseconds: 20));
      read('rapid-reverse', 70);
      await _shot(t, 'rapid-002');
      final reverse = _shape(t, row).scale;
      await t.tap(like);
      await t.pump();
      expect(p.likes, 10);
      expect(p.liked, isTrue);
      read('rapid-relike-zero', 70);
      expect(_shape(t, row).scale, closeTo(reverse, 1e-6));
      await _shot(t, 'rapid-003');
      for (var i = 4; i < 30; i++) {
        await t.pump(const Duration(microseconds: 11111));
        read('rapid-relike', 70 + (i - 3) * 11);
        if (i % 2 == 0) await _shot(t, 'rapid-${i.toString().padLeft(3, '0')}');
      }
      await t.pumpAndSettle();
      expect(_read(t, row).value, 10);
      expect(_burst(row), findsNothing);
      expect(t.binding.transientCallbackCount, 0);
      final trace = {
        'variant': _before ? 'before' : 'after',
        'minScale': minimum,
        'maxScale': maxScale,
        'samples': samples,
      };
      debugPrint('0312_RECOGNIZABLE_TRACE ${jsonEncode(trace)}');
      if (_out != null)
        File(
          '$_out/count-trace.json',
        ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(trace));
      await _finish(t);
    },
  );
  testWidgets(
    'actual narrow dark 320/200 three-digit count is complete and action remains 48dp',
    (t) async {
      final (_, p, _, _) = await _boot(
        t,
        _Disk(),
        dark: true,
        narrow: true,
        initialLikes: 99,
      );
      final row = _row(p.id), like = _like(_row(p.id));
      await Scrollable.ensureVisible(t.element(like), alignment: .5);
      await t.pumpAndSettle();
      expect(like.hitTestable(), findsOneWidget);
      final rect = t.getRect(like);
      expect(rect.size.shortestSide, greaterThanOrEqualTo(48 - 1e-6));
      await t.tap(like.hitTestable());
      await t.pump();
      expect(p.likes, 100);
      expect(p.liked, isTrue);
      await _shot(t, 'narrow-100-first-paint');
      void check() {
        if (!_before) {
          final current = _inside(_counter(row), find.text('100'));
          expect(current, findsOneWidget);
          final paragraph = t.renderObject<RenderParagraph>(current);
          expect(
            paragraph.didExceedMaxLines,
            isFalse,
            reason: 'full three-digit count is visible',
          );
          final dynamic painter = _burst(row).evaluate().isEmpty
              ? null
              : _burstPainter(t, row);
          if (painter != null && painter.visibleParticles > 0) {
            final burstRect = t.getRect(_burst(row)),
                textRect = t.getRect(current);
            final List<Rect> bounds = painter.visibleParticleBounds(
              burstRect.size,
            );
            expect(bounds, hasLength(14));
            for (final dot in bounds)
              expect(
                dot.right + burstRect.left,
                lessThanOrEqualTo(textRect.left - .5 + 1e-6),
              );
          }
        }
        expect(t.getRect(like), rect);
      }

      check();
      await t.pump(const Duration(milliseconds: 230));
      check();
      await _shot(t, 'narrow-100-particles');
      await t.pumpAndSettle();
      expect(_read(t, row).value, 100);
      expect(t.binding.transientCallbackCount, 0);
      await _finish(t);
    },
  );
  testWidgets('actual detached reduced-motion post contact cannot drive '
      'disposed paint state or mutate a removed record', (t) async {
    final disk = _Disk();
    final (s, p, _, _) = await _boot(t, disk, motion: MotionStyle.off);
    final row = _row(p.id);
    final like = _like(row).hitTestable();
    expect(like, findsOneWidget);
    final finger = await t.startGesture(t.getCenter(like));
    await t.pump();
    expect(p.likes, 9);
    expect(p.liked, isFalse);
    final removal = await s.deletePost(p);
    expect(removal, isTrue);
    await t.pumpAndSettle();
    expect(s.postById(p.id), isNull);
    expect(row, findsNothing);
    final writes = disk.writes;
    await _shot(t, 'detached-held-record-removed');

    final details = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (error) {
      details.add(error);
      previous?.call(error);
    };
    try {
      await finger.up();
      await t.pump();
    } finally {
      FlutterError.onError = previous;
    }
    final error = t.takeException();
    if (_before) {
      expect(error, isA<FlutterError>());
      expect(error.toString(), contains('used after being disposed'));
    } else {
      expect(error, isNull);
      expect(details, isEmpty);
    }
    for (final d in details) {
      debugPrint(d.toString());
      debugPrintStack(stackTrace: d.stack);
    }
    expect(p.likes, 9);
    expect(p.liked, isFalse);
    expect(
      disk.writes,
      writes,
      reason: 'old PointerUp must not create another mutation',
    );
    expect(s.postById(p.id), isNull);
    await t.pumpAndSettle();
    expect(t.binding.transientCallbackCount, 0);
    if (_out != null)
      File('$_out/detached-pointer-trace.txt').writeAsStringSync(
        details
            .map(
              (d) => [
                d.exceptionAsString(),
                d.stack.toString(),
              ].join(String.fromCharCode(10)),
            )
            .join(String.fromCharCode(10)),
      );
    await _finish(t);
  });
}

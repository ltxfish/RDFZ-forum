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
import 'package:tweaxy/widgets/post_tile.dart';
import 'advanced_test_support.dart'
    show advancedCaptureTimestamp, advancedWriteCaptureTimestamp;

const _channel = MethodChannel('device.like.actual');
const _id = 'device-like-real-post';
const _replyId = 'device-like-real-reply';
final _out = Platform.environment['RDFZ_LIKE_CAPTURE'];
final _before = Platform.environment['RDFZ_0312_REVEAL_VARIANT'] == 'before';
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
    body: List.filled(20, '长文阅读实验：校园的午后，和同学分享一段阅读心得。自然保留上下文的阅读。').join('\n'),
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

Finder _long(Finder row) => _inside(row, find.byType(XExpandableText));
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'actual long paragraph direct expand and consecutive reverse probe',
    (t) async {
      final (_, p, _, _) = await _boot(t, _Disk());
      final row = _row(p.id), body = _long(_row(p.id));
      await Scrollable.ensureVisible(t.element(body), alignment: .2);
      await t.pumpAndSettle();
      expect(body.hitTestable(), findsOneWidget);
      final identity = t.element(row);
      final scroll = Scrollable.of(t.element(body)).position;
      final offset = scroll.pixels;
      final origin = t.getTopLeft(body);
      final base = t.getSize(body).height;
      final samples = <Map<String, Object?>>[];
      void read(String phase, double ms) {
        final expanded = t.widget<XExpandableText>(body).expanded;
        expect(t.element(row), same(identity));
        expect(Scrollable.of(t.element(body)).position, same(scroll));
        expect(scroll.pixels, closeTo(offset, 1e-6));
        expect(t.getTopLeft(body).dy, closeTo(origin.dy, 1e-6));
        samples.add({
          'phase': phase,
          'ms': ms,
          'height': t.getSize(body).height,
          'expanded': expanded,
        });
      }

      Future<void> tap() async {
        await t.tapAt(t.getTopLeft(body) + const Offset(22, 10));
        await t.pump();
      }

      await _shot(t, 'old-collapse-idle');
      read('idle', 0);
      await tap();
      expect(t.widget<XExpandableText>(body).expanded, isTrue);
      read('open', 0);
      double first = base;
      for (var i = 1; i <= 18; i++) {
        await t.pump(const Duration(microseconds: 16667));
        read('open', i * 16.667);
        if (i == 1) first = t.getSize(body).height;
        if (i <= 6 || i == 18)
          await _shot(t, 'open-${i.toString().padLeft(3, '0')}');
      }
      await t.pumpAndSettle();
      final full = t.getSize(body).height;
      expect(full, greaterThan(base + 100));
      expect(
        first,
        greaterThan(base),
        reason: 'visible geometry must respond immediately',
      );
      await tap();
      expect(t.widget<XExpandableText>(body).expanded, isFalse);
      read('close', 0);
      await _shot(t, 'full-fold-000');
      final foldSamples = <Map<String, Object?>>[];
      final nextRow = _row('device-like-fill-0');
      for (var i = 0; i <= 22; i++) {
        if (i > 0) await t.pump(const Duration(microseconds: 16667));
        read('full-fold', i * 16.667);
        final height = t.getSize(body).height;
        foldSamples.add({
          'ms': i * 16.667,
          'blankDp': height - base,
          'nextRowMounted': nextRow.evaluate().isNotEmpty,
          'nextRowHit': nextRow.hitTestable().evaluate().isNotEmpty,
          'tickerCount': t.binding.transientCallbackCount,
        });
        await _shot(t, 'full-fold-${i.toString().padLeft(3, '0')}');
      }
      if (_out != null) {
        File('$_out/full-fold-timing.json').writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(foldSamples),
        );
      }
      await t.pumpAndSettle();
      expect(t.getSize(body).height, closeTo(base, .01));
      // A tap during the first unfinished layout changes the actual user
      // intent; it is not a fake timer or direct state mutation.
      await tap();
      expect(t.widget<XExpandableText>(body).expanded, isTrue);
      read('triple-open', 0);
      await tap();
      expect(t.widget<XExpandableText>(body).expanded, isFalse);
      read('triple-close', 0);
      await tap();
      expect(t.widget<XExpandableText>(body).expanded, isTrue);
      read('triple-reopen', 0);
      await _shot(t, 'triple-reopen-zero');
      for (var i = 1; i <= 12; i++) {
        await t.pump(const Duration(microseconds: 16667));
        read('triple-reopen', i * 16.667);
        if (i <= 4 || i == 12)
          await _shot(t, 'triple-reopen-${i.toString().padLeft(3, '0')}');
        if (i == 2) {
          await tap();
          expect(t.widget<XExpandableText>(body).expanded, isFalse);
          read('reverse-again', i * 16.667);
          await _shot(t, 'reverse-again-zero');
        }
      }
      await t.pumpAndSettle();
      expect(t.getSize(body).height, closeTo(base, .01));
      final firstFraction = (first - base) / (full - base);
      final third =
          samples.firstWhere(
                (s) => s['phase'] == 'triple-reopen' && s['ms'] == 0,
              )['height']
              as double;
      final middle =
          samples.lastWhere(
                (s) => s['phase'] == 'triple-reopen' && s['ms'] == 33.334,
              )['height']
              as double;
      final reverse =
          samples.firstWhere((s) => s['phase'] == 'reverse-again')['height']
              as double;
      if (_before) {
        expect(
          third,
          closeTo(full, .01),
          reason: 'actual old consecutive target layout snaps fully open',
        );
        expect(firstFraction, greaterThan(.18));
      } else {
        expect(
          third,
          closeTo(base, .01),
          reason: 'no displayed-height jump at third true tap',
        );
        expect(
          reverse,
          closeTo(middle, 1e-6),
          reason: 'same actual presented height through interruption',
        );
        expect(
          firstFraction,
          inInclusiveRange(.02, .15),
          reason: 'real first new lines immediately, no old initial lurch',
        );
        expect(
          first - base,
          greaterThan(22),
          reason: 'at least a real line promptly visible',
        );
      }
      if (!_before) {
        final firstAfterReverse =
            samples.firstWhere(
                  (s) =>
                      s['phase'] == 'triple-reopen' &&
                      (s['ms'] as num) > 49 &&
                      (s['ms'] as num) < 51,
                )['height']
                as double;
        expect(
          firstAfterReverse,
          lessThan(middle),
          reason:
              'first following real 60Hz frame must move in latest fold direction',
        );
      }
      final trace = {
        'collapsedDp': base,
        'expandedDp': full,
        'firstDeltaDp': first - base,
        'firstFraction': (first - base) / (full - base),
        'samples': samples,
      };
      debugPrint('0312_LONG_REVEAL ${jsonEncode(trace)}');
      if (_out != null)
        File(
          '$_out/long-trace.json',
        ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(trace));
      expect(t.binding.transientCallbackCount, 0);
      await _finish(t);
    },
  );

  testWidgets(
    'actual narrow dark 320/200 reduced long paragraph opens and closes at first frame',
    (t) async {
      final (_, p, _, _) = await _boot(
        t,
        _Disk(),
        narrow: true,
        dark: true,
        motion: MotionStyle.off,
      );
      final row = _row(p.id), body = _long(_row(p.id));
      if (body.hitTestable().evaluate().isEmpty) {
        await Scrollable.ensureVisible(t.element(body), alignment: .45);
        await t.pumpAndSettle();
      }
      final original = t.element(row);
      final scroll = Scrollable.of(t.element(body)).position;
      final base = t.getSize(body).height;
      expect(body.hitTestable(), findsOneWidget);
      // Use the actual visible hit-testable center, not an upper body corner
      // which can lie behind the floating toolbar at 200%.
      final point = t.getCenter(body.hitTestable());
      await _shot(t, 'narrow-reduced-before');
      await t.tapAt(point);
      await t.pump();
      expect(t.widget<XExpandableText>(body).expanded, isTrue);
      expect(t.getSize(body).height, greaterThan(base + 100));
      expect(t.element(row), same(original));
      expect(Scrollable.of(t.element(body)).position, same(scroll));
      await _shot(t, 'narrow-reduced-expand-first');
      // The same actual point lies in the expanded paragraph; its center
      // would be below the viewport and is not a synthetic tap target.
      await t.tapAt(point);
      await t.pump();
      expect(t.widget<XExpandableText>(body).expanded, isFalse);
      expect(t.getSize(body).height, closeTo(base, .01));
      expect(t.element(row), same(original));
      await _shot(t, 'narrow-reduced-fold-first');
      await t.pumpAndSettle();
      expect(t.binding.transientCallbackCount, 0);
      await _finish(t);
    },
  );

  testWidgets(
    'actual 320/200 vivid long paragraph rapid reversal keeps visible point and begins folding promptly',
    (t) async {
      final (_, p, _, _) = await _boot(t, _Disk(), narrow: true, dark: true);
      final row = _row(p.id), body = _long(_row(p.id));
      if (body.hitTestable().evaluate().isEmpty) {
        await Scrollable.ensureVisible(t.element(body), alignment: .45);
        await t.pumpAndSettle();
      }
      expect(body.hitTestable(), findsOneWidget);
      final point = t.getCenter(body.hitTestable());
      final origin = t.getTopLeft(body);
      final element = t.element(row);
      final scroll = Scrollable.of(t.element(body)).position;
      final initial = scroll.pixels;
      final base = t.getSize(body).height;
      await t.tapAt(point);
      await t.pump();
      expect(t.widget<XExpandableText>(body).expanded, isTrue);
      await t.pump(const Duration(microseconds: 16667));
      expect(t.getSize(body).height, greaterThan(base));
      await _shot(t, 'narrow-vivid-open-001');
      await t.pump(const Duration(microseconds: 16667));
      final before = t.getSize(body).height;
      await t.tapAt(point);
      await t.pump();
      expect(t.widget<XExpandableText>(body).expanded, isFalse);
      expect(t.getSize(body).height, closeTo(before, 1e-6));
      await _shot(t, 'narrow-vivid-fold-zero');
      await t.pump(const Duration(microseconds: 16667));
      final firstBack = t.getSize(body).height;
      if (!_before) expect(firstBack, lessThan(before));
      await _shot(t, 'narrow-vivid-fold-first');
      await t.pumpAndSettle();
      expect(t.getSize(body).height, closeTo(base, .01));
      expect(t.element(row), same(element));
      expect(Scrollable.of(t.element(body)).position, same(scroll));
      expect(scroll.pixels, closeTo(initial, .02));
      expect(t.getTopLeft(body).dy, closeTo(origin.dy, .02));
      expect(t.binding.transientCallbackCount, 0);
      debugPrint(
        '0312_NARROW_REAL_REVEAL base=$base seam=$before firstBack=$firstBack',
      );
      await _finish(t);
    },
  );
}

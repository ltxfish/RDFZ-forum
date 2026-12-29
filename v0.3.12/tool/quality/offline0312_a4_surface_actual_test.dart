// Actual Flutter widget-engine pixels and local store interaction.
// Virtual sampling intervals are not physical-device FPS.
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
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/compose_detail/discussion_motion.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
import 'package:tweaxy/media/media_hero.dart';
import 'advanced_test_support.dart'
    show advancedCaptureTimestamp, advancedWriteCaptureTimestamp;

const _channel = MethodChannel('device.like.actual');
const _id = 'device-like-real-post';
const _body = '午休的图书馆很安静，刚好读完一页很喜欢的书。';
const _replyId = 'device-like-real-reply';
final _before =
    Platform.environment['RDFZ_0312_A4_SURFACE_VARIANT'] == 'before';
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
  bool photo = false,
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
    image: photo ? 'assets/campus.jpg' : null,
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

Finder _burst(Finder owner) =>
    _inside(owner, find.byKey(const ValueKey('like-burst')));
Finder _glyph(Finder owner) => _inside(owner, find.byType(ReactionGlyph));
Finder _number(Finder owner, String n) => _inside(owner, find.text(n));

Future<void> _checkCue(
  WidgetTester t,
  Finder owner,
  String count,
  String name, {
  required bool discussion,
}) async {
  final label = _number(owner, count);
  expect(label, findsOneWidget);
  final glyph = t.widget<ReactionGlyph>(_glyph(owner));
  expect(glyph.trailingCount, !_before);
  if (discussion) {
    expect(
      _inside(owner, find.byType(DiscussionValue)),
      _before ? findsOneWidget : findsNothing,
    );
    if (_before) {
      final clip = _inside(
        _inside(owner, find.byType(DiscussionValue)),
        find.byType(ClipRect),
      );
      expect(clip, findsOneWidget);
      final translation = t.widget<Transform>(
        _inside(clip, find.byType(Transform)),
      );
      expect(translation.transform.storage[13], greaterThan(4.8));
    } else {
      final counter = _inside(owner, find.byType(ReactionCount));
      expect(counter, findsOneWidget);
      expect(_inside(counter, find.byType(ClipRect)), findsNothing);
      expect(t.renderObject<RenderParagraph>(label).didExceedMaxLines, isFalse);
    }
  }
  await _shot(t, '$name-first-real-count');
  bool crossed = false, saw14 = false;
  for (final ms in [50, 70, 110]) {
    await t.pump(Duration(milliseconds: ms));
    final burst = _burst(owner);
    expect(burst, findsOneWidget);
    final p = t.widget<CustomPaint>(burst).painter! as LikeBurstPainter;
    if (p.visibleParticles == 14) {
      saw14 = true;
      final r = t.renderObject<RenderBox>(burst);
      final dots = p.visibleParticleBounds(r.size);
      expect(dots, hasLength(14));
      final countLeft = t.getTopLeft(label).dx;
      for (final dot in dots) {
        final edge = r.localToGlobal(Offset(dot.right, dot.center.dy)).dx;
        if (edge > countLeft - .5) crossed = true;
        if (!_before) expect(edge, lessThanOrEqualTo(countLeft - .5 + 1e-6));
      }
    }
    await _shot(t, '$name-cue-$ms');
  }
  expect(saw14, isTrue);
  if (_before)
    expect(
      crossed,
      isTrue,
      reason: 'the old unrestricted radial dots enter real count lane',
    );
  await t.pumpAndSettle();
  expect(_burst(owner), findsNothing);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'actual detail and reply like counts first-frame and finite particle lane',
    (t) async {
      final (_, p, r, _) = await _boot(t, _Disk());
      await t.tap(find.text(_body).hitTestable().first);
      await t.pumpAndSettle();
      expect(find.byType(PostDetailScreen), findsOneWidget);
      final detail = find.byKey(const ValueKey('detail-like'));
      await t.ensureVisible(detail);
      await t.pumpAndSettle();
      expect(detail.hitTestable(), findsOneWidget);
      expect(
        t.getRect(detail).size.shortestSide,
        greaterThanOrEqualTo(48 - 1e-6),
      );
      await t.tap(detail.hitTestable());
      await t.pump();
      expect(p.liked, isTrue);
      expect(p.likes, 10);
      await _checkCue(t, detail, '10', 'detail', discussion: true);
      final reply = find.byKey(ValueKey('reply-like-${r.id}'));
      await t.ensureVisible(reply);
      await t.pumpAndSettle();
      expect(reply.hitTestable(), findsOneWidget);
      expect(
        t.getRect(reply).size.shortestSide,
        greaterThanOrEqualTo(48 - 1e-6),
      );
      await t.tap(reply.hitTestable());
      await t.pump();
      expect(r.liked, isTrue);
      expect(r.likes, 3);
      await _checkCue(t, reply, '3', 'reply', discussion: true);
      expect(t.binding.transientCallbackCount, 0);
      await _finish(t);
    },
  );
  testWidgets(
    'actual opened photo viewer like does not draw particles onto confirmed digits',
    (t) async {
      final (_, p, _, _) = await _boot(t, _Disk(), photo: true);
      final row = _row(p.id);
      final source = _inside(row, find.byType(MediaPhotoAnchor)).hitTestable();
      expect(source, findsOneWidget);
      await t.tap(source);
      await t.pumpAndSettle();
      final viewer = find.byType(XImageViewer);
      expect(viewer, findsOneWidget);
      final like = _inside(
        viewer,
        find.bySemanticsLabel(RegExp(r'^喜欢(?:，|$)')),
      );
      expect(like.hitTestable(), findsOneWidget);
      expect(t.getRect(like).height, greaterThanOrEqualTo(48 - 1e-6));
      await t.tap(like.hitTestable());
      await t.pump();
      expect(p.liked, isTrue);
      expect(p.likes, 10);
      await _checkCue(t, like, '10', 'viewer', discussion: false);
      expect(t.binding.transientCallbackCount, 0);
      await _finish(t);
    },
  );
}

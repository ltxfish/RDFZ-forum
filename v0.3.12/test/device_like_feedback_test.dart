// Actual Flutter widget-engine pixels and local store interaction.
// Virtual sampling intervals are not physical-device FPS.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';
import 'package:tweaxy/widgets/motion/reaction_motion.dart';
import 'package:tweaxy/widgets/post_tile.dart';

const _channel = MethodChannel('device.like.actual');
const _id = 'device-like-real-post';
const _body = '午休的图书馆很安静，刚好读完一页很喜欢的书。';
const _replyId = 'device-like-real-reply';
final _baseline = Platform.environment['RDFZ_LIKE_BASELINE'] == 'true';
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

Future<(ForumStore, Post, Reply)> _boot(
  WidgetTester t,
  _Disk d, {
  bool narrow = false,
  bool dark = false,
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
  );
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
  return (s, post, reply);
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
    'real home like trace same geometry and bounded causal local paint',
    (t) async {
      final (_, p, _) = await _boot(t, _Disk());
      final row = _row(p.id);
      final action = _like(row).hitTestable();
      expect(action, findsOneWidget);
      expect(t.getSize(action).width, greaterThanOrEqualTo(48 - .0001));
      expect(t.getSize(action).height, greaterThanOrEqualTo(48 - .0001));
      final actionRect = t.getRect(action),
          glyphRect = t.getRect(_heart(row)),
          rowRect = t.getRect(row);
      expect(_shape(t, row).position, isNull);
      expect(_burst(), findsNothing);
      if (!_baseline) {
        final press = t.renderObject<RenderElasticPress>(
          _inside(action, find.byType(ElasticPress)),
        );
        final visual = press.feedbackRect.shift(
          press.localToGlobal(Offset.zero),
        );
        expect(visual.size, Size.square(glyphRect.width + 4));
        expect(
          (visual.center - glyphRect.center).distance,
          lessThanOrEqualTo(1),
        );
        expect(visual.right, lessThan(actionRect.right));
        // Press the numerals as part of the real action hit. Ink stays in the
        // glyph's actual circle; a cancel cannot toggle the real store.
        final held = await t.startGesture(
          Offset(actionRect.right - 8, actionRect.center.dy),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 85));
        expect(press.contactColor.a, greaterThan(0));
        expect(press.contactScale, 1);
        expect(t.getRect(action), actionRect);
        expect(p.liked, isFalse);
        expect(_burst(), findsNothing);
        await _shot(t, 'feed-like-held-local-ink');
        await held.cancel();
        await t.pumpAndSettle();
        expect(press.contactColor.a, 0);
        expect(p.liked, isFalse);
      }
      await _shot(t, 'sequence/0000');
      await t.tap(action);
      await t.pump();
      expect(p.liked, isTrue);
      expect(p.likes, 10);
      expect(_shape(t, row).position, isNotNull);
      final clock = _shape(t, row).position;
      int feedBuilds = 0, rowBuilds = 0, projectionBuilds = 0, glyphBuilds = 0;
      final hook = debugOnRebuildDirtyWidget;
      final trace = <Map<String, Object?>>[];
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        hook?.call(element, builtOnce);
        final name = element.widget.runtimeType.toString();
        if (name == '_Feed') feedBuilds++;
        if (name == '_ProjectedPostRow') projectionBuilds++;
        if (element.widget is PostTile) rowBuilds++;
        if (element.widget is ReactionGlyph) glyphBuilds++;
      };
      try {
        for (var i = 0; i <= 14; i++) {
          if (i > 0) await t.pump(const Duration(microseconds: 33333));
          expect(t.getRect(row), rowRect);
          expect(t.getRect(_heart(row)), glyphRect);
          expect(t.getRect(_like(row)), actionRect);
          expect(_shape(t, row).position, same(clock));
          final burst = _burst(row);
          int particles = 0, paints = 0;
          double alpha = 0, progress = 1;
          if (burst.evaluate().isNotEmpty) {
            expect(burst, findsOneWidget);
            final dynamic paint = _paintBurst(t, burst);
            expect(paint.clock, same(clock));
            particles = paint.visibleParticles as int;
            alpha = paint.inkAlpha as double;
            progress = paint.progress as double;
            paints = paint.debugPaints as int;
            expect(particles, lessThanOrEqualTo(14));
            final b = t.getRect(burst);
            expect(b.center, glyphRect.center);
            expect(b.height, lessThanOrEqualTo(48));
            expect(b.width, lessThanOrEqualTo(48));
          }
          trace.add({
            'ms': i * 33.333,
            'particles': particles,
            'opacity': alpha,
            'burstProgress': progress,
            'particlePaints': paints,
            'heartProgress': _shape(t, row).progress,
            'hitRect': [
              actionRect.left,
              actionRect.top,
              actionRect.width,
              actionRect.height,
            ],
          });
          await _shot(t, 'sequence/${(i + 1).toString().padLeft(4, '0')}');
        }
      } finally {
        debugOnRebuildDirtyWidget = hook;
      }
      expect(feedBuilds, 0);
      expect(rowBuilds, 0);
      expect(projectionBuilds, 0);
      expect(glyphBuilds, lessThanOrEqualTo(_baseline ? 0 : 1));
      if (_baseline) {
        expect(trace.every((f) => f['particles'] == 0), isTrue);
      } else {
        expect(
          trace.any((f) => f['particles'] == 14 && (f['opacity'] as num) > .34),
          isTrue,
        );
        expect(
          trace
              .where((f) => (f['ms'] as num) >= 433)
              .every((f) => f['particles'] == 0),
          isTrue,
        );
        expect(_burst(), findsNothing);
      }
      await t.pumpAndSettle();
      expect(_shape(t, row).progress, 1);
      expect(t.binding.transientCallbackCount, 0);
      final evidence = {
        'baseline': _baseline,
        'virtualSampleMs': 33.333,
        'actualStoreLiked': p.liked,
        'actualStoreCount': p.likes,
        'rowRebuildsDuringTicks': rowBuilds,
        'feedRebuildsDuringTicks': feedBuilds,
        'projectionRebuildsDuringTicks': projectionBuilds,
        'glyphRebuildsDuringTicks': glyphBuilds,
        'idleCallbacks': t.binding.transientCallbackCount,
        'trace': trace,
      };
      debugPrint('DEVICE_LIKE_TRACE ${jsonEncode(evidence)}');
      if (_out != null)
        File('$_out/trace.json').writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(evidence),
        );
      await _finish(t);
    },
  );

  if (!_baseline) {
    testWidgets(
      'real rapid reversal, projection rejection, route exit, detail and reply',
      (t) async {
        final (s, p, r) = await _boot(t, _Disk());
        final row = _row(p.id);
        final like = _like(row).hitTestable();
        final pointer = await t.startGesture(t.getCenter(like));
        await t.pump(const Duration(milliseconds: 44));
        await pointer.cancel();
        await t.pumpAndSettle();
        expect(p.liked, isFalse);
        expect(_burst(), findsNothing);

        await t.tap(like);
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));
        expect(p.liked, isTrue);
        final oldClock = _shape(t, row).position;
        final before = _shape(t, row).progress;
        expect(_burst(row), findsOneWidget);
        expect(_paintBurst(t, _burst(row)).visibleParticles, 14);
        await t.tap(like);
        await t.pump();
        expect(p.liked, isFalse);
        expect(p.likes, 9);
        expect(_burst(), findsNothing);
        expect(_shape(t, row).position, same(oldClock));
        expect(_shape(t, row).progress, closeTo(before, .12));
        await t.pump(const Duration(milliseconds: 30));
        await t.tap(like);
        await t.pump();
        await t.pump(const Duration(milliseconds: 33));
        expect(p.liked, isTrue);
        expect(p.likes, 10);
        expect(_burst(row), findsOneWidget);
        expect(_paintBurst(t, _burst(row)).clock, same(oldClock));
        await _shot(t, 'rapid-restarted-real-like');

        // Real OS reduction toggled DURING a burst: static current state only.
        t.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(
              disableAnimations: true,
              reduceMotion: true,
            );
        addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
        await t.pumpAndSettle();
        expect(_burst(), findsNothing);
        expect(_shape(t, row).progress, 1);
        await t.tap(like);
        await t.pump();
        expect(p.liked, isFalse);
        expect(_shape(t, row).progress, 0);
        expect(_burst(), findsNothing);
        t.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await t.pumpAndSettle();
        await t.tap(like);
        await t.pump();
        await t.pump(const Duration(milliseconds: 33));
        expect(_burst(row), findsOneWidget);

        // A real route push must settle the outgoing glyph and not replay the
        // already-liked state when the detail mounts.
        await t.tap(find.text(_body).hitTestable().first);
        await t.pumpAndSettle();
        expect(find.byType(PostDetailScreen), findsOneWidget);
        expect(
          find.byKey(const ValueKey('like-burst'), skipOffstage: false),
          findsNothing,
        );
        final detailLike = find
            .byKey(const ValueKey('detail-like'))
            .hitTestable();
        final detailBook = find
            .byKey(const ValueKey('detail-bookmark'))
            .hitTestable();
        expect(detailLike, findsOneWidget);
        await t.tap(detailLike);
        await t.pumpAndSettle();
        expect(p.liked, isFalse);
        expect(_burst(), findsNothing);
        await t.tap(detailLike);
        await t.pump();
        await t.pump(const Duration(milliseconds: 45));
        expect(p.liked, isTrue);
        expect(_burst(detailLike), findsOneWidget);
        await _shot(t, 'detail-real-like');
        await t.pumpAndSettle();
        await t.tap(detailBook);
        await t.pump(const Duration(milliseconds: 65));
        expect(p.bookmarked, isTrue);
        expect(_burst(), findsNothing);
        await t.pumpAndSettle();

        final replyLike = find.byKey(
          const ValueKey('reply-like-device-like-real-reply'),
        );
        await t.ensureVisible(replyLike);
        await t.pumpAndSettle();
        expect(replyLike.hitTestable(), findsOneWidget);
        await t.tap(replyLike.hitTestable());
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));
        expect(r.liked, isTrue);
        expect(r.likes, 3);
        expect(_burst(replyLike), findsOneWidget);
        await _shot(t, 'reply-real-like');
        // Authoritative loss removes content and any active local animation.
        s.posts.removeWhere((x) => x.id == p.id);
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        s.notifyListeners();
        await t.pumpAndSettle();
        expect(replyLike, findsNothing);
        expect(_burst(), findsNothing);
        expect(t.binding.transientCallbackCount, 0);
        await _finish(t);
      },
    );

    testWidgets('rejected optimistic tile never manufactures like particles', (
      t,
    ) async {
      _viewport(t);
      var intents = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(),
          home: Scaffold(
            body: PostTile(
              data: PostTileData(
                id: 'reject',
                authorName: '同学',
                handle: 'demo',
                text: '测试未提交关系',
                time: DateTime(2026, 12, 26),
                likes: 3,
              ),
              onLike: (_) {
                intents++;
              },
            ),
          ),
        ),
      );
      final like = find.bySemanticsLabel('喜欢，3').hitTestable();
      await t.tap(like);
      await t.pump();
      await t.pump(const Duration(milliseconds: 40));
      expect(intents, 1);
      expect(find.bySemanticsLabel('喜欢，4'), findsOneWidget);
      // The local optimistic icon responds, but the source projection did
      // not change. No celebration of an unconfirmed state.
      expect(_burst(), findsNothing);
      await t.pumpAndSettle();
      await _finish(t);
    });

    testWidgets(
      '320dp 200 percent dark real like stays local; copy feedback actual success and failure',
      (t) async {
        final disk = _Disk();
        final (s, p, _) = await _boot(t, disk, narrow: true, dark: true);
        final row = _row(p.id);
        final like = _like(row);
        await t.ensureVisible(like);
        await t.pumpAndSettle();
        expect(like.hitTestable(), findsOneWidget);
        final original = t.getRect(like), glyph = t.getRect(_heart(row));
        expect(original.shortestSide, greaterThanOrEqualTo(48 - .0001));
        await t.tap(like.hitTestable());
        await t.pump();
        await t.pump(const Duration(milliseconds: 40));
        expect(p.liked, isTrue);
        expect(_burst(row), findsOneWidget);
        expect(t.getRect(like), original);
        expect(t.getRect(_heart(row)), glyph);
        await _shot(t, '320dp-200percent-dark-like');
        await t.pumpAndSettle();
        expect(_burst(), findsNothing);
        // Real shared/public fixture: own-class peer's body is not copyable.
        // Open the actual authorized school post's more menu.
        // ensureVisible above genuinely scrolled the narrow feed, so the
        // auto-hiding channel bar is no longer hit-testable. Reveal it with
        // the same real upward-reading return gesture a user would use.
        final school = find.text('全校').hitTestable();
        final scroll = find.ancestor(
          of: row,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Scrollable &&
                axisDirectionToAxis(w.axisDirection) == Axis.vertical,
          ),
        );
        expect(scroll, findsOneWidget);
        final position = t.state<ScrollableState>(scroll).position;
        final beforeReturn = position.pixels;
        for (var i = 0; i < 3 && school.evaluate().isEmpty; i++) {
          await t.drag(scroll, const Offset(0, 260));
          await t.pumpAndSettle();
        }
        debugPrint('DEVICE_COPY_RETURN ${beforeReturn} → ${position.pixels}');
        expect(school, findsOneWidget);
        await t.tap(school);
        await t.pumpAndSettle();
        final visiblePublic = find.byType(PostTile).hitTestable().first;
        final publicId = t.widget<PostTile>(visiblePublic).data.id;
        final publicPost = s.postById(publicId)!;
        expect(s.inSchool(publicPost), isTrue);
        final public = _row(publicId);
        final moreTarget = _inside(public, find.bySemanticsLabel('更多'));
        await t.ensureVisible(moreTarget);
        await t.pumpAndSettle();
        final more = moreTarget.hitTestable();
        expect(more, findsOneWidget);
        expect(t.getSize(more).shortestSide, greaterThanOrEqualTo(48 - .0001));
        final pressFinder = _inside(more, find.byType(ElasticPress));
        expect(pressFinder, findsOneWidget);
        final down = await t.startGesture(t.getCenter(more));
        await t.pump(const Duration(milliseconds: 48));
        final press = t.renderObject<RenderElasticPress>(pressFinder);
        expect(press.contactScale, lessThan(1));
        expect(press.feedbackRect.size, const Size.square(24));
        await _shot(t, 'feed-more-held-local-ink');
        await down.cancel();
        await t.pumpAndSettle();
        expect(find.text('复制文字'), findsNothing);
        await t.tap(more);
        await t.pumpAndSettle();
        await t.tap(find.text('复制文字').hitTestable());
        await t.pumpAndSettle();
        expect(disk.copies, 1);
        expect(disk.clipboard, publicPost.body);
        expect(find.text('已复制文字'), findsOneWidget);
        await _shot(t, 'copy-real-success');
        await t.tap(more);
        await t.pumpAndSettle();
        disk.copyFail = true;
        await t.tap(find.text('复制文字').hitTestable());
        await t.pumpAndSettle();
        expect(disk.copies, 2);
        expect(find.text('复制失败，请重试'), findsOneWidget);
        expect(find.text('已复制文字'), findsNothing);
        expect(more.hitTestable(), findsOneWidget);
        await _shot(t, 'copy-real-failure');
        await _finish(t);
      },
    );
  }
}

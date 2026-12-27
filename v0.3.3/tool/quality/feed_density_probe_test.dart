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
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/x_bottom_nav.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/widgets/motion/reaction_motion.dart';

const _local = MethodChannel('density.probe');
final _out = Platform.environment['RDFZ_DENSITY_STILLS'];
final _variant = Platform.environment['RDFZ_DENSITY_VARIANT'] ?? 'top';
final _key = GlobalKey();
const _classBodies = [
  '午休在图书馆整理了一份社团书单。',
  '今天的天光真好。',
  '周五的课后交流：把大家最近喜欢的书带到教室，我们一起交换。',
  '想听听大家对校内摄影展的建议。',
  '这周的数学讨论很有意思，晚饭后再交流一道题。',
  '下课一起去操场走走吧。',
  '旧书交换活动还剩几个位置，有兴趣的同学欢迎参加。',
  '明天下午的读书分享，欢迎大家来听。',
  '广播站正在整理校园声音，欢迎分享一段你喜欢的文字。',
  '周末愉快！',
  '今天操场边的树影很漂亮。',
  '社团活动时间有变，具体信息见本班通知。',
];
const _authors = ['read', 'orbit', 'radio', 'focus'];

Future<void> _fonts(WidgetTester t) async {
  if (_out == null) return;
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
}

Future<void> _settle(WidgetTester t) async {
  await t.pumpAndSettle();
  if (_out != null) {
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        try {
          await precacheImage((e.widget as Image).image, e);
        } catch (_) {}
      }
    });
    await t.pumpAndSettle();
  }
}

Future<void> _shot(WidgetTester t, String name) async {
  if (_out == null) return;
  await t.runAsync(() async {
    final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await b.toImage(pixelRatio: 2);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$_out/$name.png');
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(
        data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

Finder _row(String id) => find.byKey(ValueKey('post-$id'));
Finder _inside(Finder row, Finder match) =>
    find.descendant(of: row, matching: match);
Finder _sem(Finder row, String prefix) =>
    _inside(row, find.bySemanticsLabel(RegExp('^$prefix(?:，|\$)')));
Finder _paragraph(Finder row) => _inside(row, find.byType(XExpandableText));
Finder _heart(Finder row) =>
    _inside(row, find.byKey(const ValueKey('heart-reaction')));
Finder _more(Finder row) => _inside(row, find.bySemanticsLabel('更多'));
List<double> _rect(Rect r) => [r.left, r.top, r.width, r.height];

Map<String, Object?> _geometry(WidgetTester t, Finder row) {
  final box = t.getRect(row);
  final paragraph = _paragraph(row);
  final img = _inside(row, find.byType(XPostImage));
  final like = _sem(row, '喜欢');
  final bookmark = _sem(row, '收藏');
  final more = _more(row);
  final rich = _inside(paragraph, find.byType(RichText));
  int? lines;
  if (rich.evaluate().length == 1) {
    final render = t.renderObject<RenderParagraph>(rich);
    final boxes = render.getBoxesForSelection(
      TextSelection(
        baseOffset: 0,
        extentOffset: render.text.toPlainText().length,
      ),
    );
    lines = boxes.map((b) => b.top.round()).toSet().length;
  }
  return {
    'row': _rect(box),
    if (paragraph.evaluate().isNotEmpty)
      'paragraph': _rect(t.getRect(paragraph)),
    if (lines != null) 'actualParagraphLines': lines,
    if (img.evaluate().isNotEmpty) 'media': _rect(t.getRect(img)),
    if (like.evaluate().isNotEmpty) 'like': _rect(t.getRect(like)),
    if (bookmark.evaluate().isNotEmpty) 'bookmark': _rect(t.getRect(bookmark)),
    if (more.evaluate().isNotEmpty) 'more': _rect(t.getRect(more)),
    'reply_authorized': _sem(row, '回复').evaluate().isNotEmpty,
  };
}

Map<String, Object?> _screen(WidgetTester t, List<String> ids, String channel) {
  final headerBottom = t.getRect(find.byType(XHomeTabBar).first).bottom;
  final navTop = t.getRect(find.byType(XBottomNav).first).top;
  final rows = <String, Object?>{};
  final complete = <String>[];
  for (final id in ids) {
    final row = _row(id);
    if (row.evaluate().isEmpty) continue;
    rows[id] = _geometry(t, row);
    final r = t.getRect(row);
    if (r.top >= headerBottom && r.bottom <= navTop) complete.add(id);
  }
  return {
    'headerBottom': headerBottom,
    'navTop': navTop,
    'completeVisiblePosts': complete,
    'rows': rows,
  };
}

void _target(WidgetTester t, Finder finder) {
  expect(finder, findsOneWidget);
  final size = t.getSize(finder);
  expect(size.width, greaterThanOrEqualTo(48));
  expect(size.height, greaterThanOrEqualTo(48));
}

void main() {
  testWidgets(
    'actual home density: same school and class fixtures, geometry and authorization',
    (t) async {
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
      addTearDown(() => messenger.setMockMethodCallHandler(_local, null));
      final now = DateTime.now().add(const Duration(days: 3));
      final store = ForumStore(channel: _local, clock: () => now);
      await store.load();
      for (var i = 0; i < _classBodies.length; i++) {
        store.posts.add(
          Post(
            id: 'density-row-$i',
            authorId: _authors[i % _authors.length],
            board: '本班级',
            classId: ForumStore.demoClass,
            timeLabel: '刚刚',
            body: _classBodies[i],
            likes: i + 1,
            at: now.millisecondsSinceEpoch + (_classBodies.length - i) * 1000,
          ),
        );
      }
      final appearance = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      );
      addTearDown(() {
        appearance.dispose();
        store.dispose();
      });
      await _fonts(t);
      await t.pumpWidget(
        RepaintBoundary(
          key: _key,
          child: ForumApp(store: store, appearance: appearance),
        ),
      );
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      await _settle(t);
      await t.tap(find.text('全校').hitTestable().first);
      await _settle(t);
      final schoolRows = const ['s1', 's2', 's3', 's6'];
      final first = _row('s1');
      final firstMedia = _inside(first, find.byType(XPostImage));
      expect(firstMedia, findsOneWidget);
      expect(
        t.getRect(firstMedia).left,
        closeTo(t.getRect(_paragraph(first)).left, .1),
      );
      expect(t.getSize(firstMedia).aspectRatio, closeTo(2, .02));
      expect(t.widget<XPostImage>(firstMedia).style.imageRadius, 20);
      for (final f in [_more(first), _sem(first, '喜欢'), _sem(first, '收藏')]) {
        _target(t, f);
      }
      final menu = t.getRect(_more(first));
      final body = t.getRect(_paragraph(first));
      expect(menu.overlaps(body), isFalse);
      if (_variant == 'actions') {
        expect(menu.top, greaterThanOrEqualTo(body.bottom));
      } else {
        expect(menu.top, lessThan(body.top));
      }
      final metrics = <String, Object?>{
        'variant': _variant,
        'school': _screen(t, schoolRows, '全校'),
      };
      await _shot(t, '01-school-light');
      if (_out != null) {
        File('$_out/metrics-partial.json').writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(metrics),
        );
      }
      final private = _row('s3');
      expect(_sem(private, '回复'), findsNothing);
      final publicLikeX = t.getRect(_sem(first, '喜欢')).left;
      final privateLike = _sem(private, '喜欢');
      if (_variant != 'before') {
        expect(t.getRect(privateLike).left, closeTo(publicLikeX, .1));
        expect(
          t.getRect(_sem(private, '收藏')).left,
          closeTo(t.getRect(_sem(first, '收藏')).left, .1),
        );
        if (privateLike.hitTestable().evaluate().isNotEmpty) {
          final blank = Offset(
            (t.getRect(_paragraph(private)).left +
                    t.getRect(privateLike).left) /
                2,
            t.getRect(privateLike).center.dy,
          );
          await t.tapAt(blank);
          await t.pumpAndSettle();
          expect(find.text('全校').hitTestable(), findsOneWidget);
          expect(_sem(private, '回复'), findsNothing);
        }
      }
      // One real positive and immediate negative reaction; no action geometry change.
      final h = _heart(first);
      if (h.hitTestable().evaluate().isNotEmpty) {
        final pos = t.getRect(h);
        final model = store.posts.firstWhere((p) => p.id == 's1');
        final likes = model.likes;
        final liked = model.liked;
        await t.tap(h);
        await t.pump();
        await t.pump(const Duration(milliseconds: 56));
        expect(model.liked, !liked);
        expect(model.likes, likes + (liked ? -1 : 1));
        final painting =
            t.widget<CustomPaint>(h).painter! as ReactionShapePainter;
        expect(painting.progress, inExclusiveRange(0.0, 1.0));
        expect(t.getRect(h), pos);
        await t.tap(h);
        await t.pumpAndSettle();
        expect(model.liked, liked);
        expect(model.likes, likes);
        expect(t.getRect(h), pos);
      }

      appearance.setDark(true);
      await _settle(t);
      await _shot(t, '02-school-dark');
      appearance.setDark(false);
      await _settle(t);
      await t.tap(find.text('本班').hitTestable().first);
      await _settle(t);
      final classRows = [
        for (var i = 0; i < _classBodies.length; i++) 'density-row-$i',
      ];
      metrics['class'] = _screen(t, classRows, '本班');
      for (final id in classRows.take(3)) {
        final r = _row(id);
        _target(t, _more(r));
        _target(t, _sem(r, '喜欢'));
        _target(t, _sem(r, '收藏'));
        expect(_paragraph(r), findsOneWidget);
        expect(t.getRect(_more(r)).overlaps(t.getRect(_paragraph(r))), isFalse);
      }
      await _shot(t, '03-class-light');
      if (_out != null) {
        File('$_out/metrics.json').writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(metrics),
        );
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump();
    },
  );

  testWidgets(
    '320dp 200% text keeps all real 48dp targets and no phantom reply',
    (t) async {
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = const Size(640, 1440);
      addTearDown(t.view.reset);
      await _fonts(t);
      var likes = 0, bookmarks = 0, more = 0, avatar = 0;
      await t.pumpWidget(
        RepaintBoundary(
          key: _key,
          child: MaterialApp(
            theme: buildXTheme(),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2)),
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: PostTile(
                      compactActions: true,
                      data: PostTileData(
                        id: 'narrow-density',
                        authorName: '人大附中校园阅读社团特别长的昵称',
                        handle: 'campus_reading_club',
                        text: '阅读和分享是我们共同的校园活动。欢迎来交流！',
                        time: DateTime(2026, 12, 25),
                        likes: 123456,
                        reviewStatus: '待送审 · 仅本机',
                      ),
                      onAvatarTap: () => avatar++,
                      onLike: (_) => likes++,
                      onBookmark: (_) => bookmarks++,
                      onMore: () => more++,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(t);
      final like = find.bySemanticsLabel('喜欢，123456');
      final mark = find.bySemanticsLabel('收藏');
      final overflow = find.bySemanticsLabel('更多');
      final author = find.bySemanticsLabel('人大附中校园阅读社团特别长的昵称的主页');
      for (final f in [like, mark, overflow, author]) {
        _target(t, f);
      }
      expect(find.bySemanticsLabel('回复'), findsNothing);
      expect(find.text('待送审 · 仅本机'), findsOneWidget);
      expect(
        t.getRect(overflow).top,
        lessThan(t.getRect(find.byType(XExpandableText)).top),
      );
      await _shot(t, '04-narrow-large-type');
      await t.ensureVisible(like);
      await t.tap(like);
      await t.pumpAndSettle();
      expect(likes, 1);
      await t.ensureVisible(mark);
      await t.tap(mark);
      await t.pumpAndSettle();
      expect(bookmarks, 1);
      await t.ensureVisible(overflow);
      await t.tap(overflow);
      await t.pumpAndSettle();
      expect(more, 1);
      await t.ensureVisible(author);
      await t.tap(author);
      await t.pumpAndSettle();
      expect(avatar, 1);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump();
    },
  );
}

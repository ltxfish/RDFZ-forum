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
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/search_profile/profile_page.dart';

const _channel = MethodChannel('device.like.actual');
const _id = 'device-like-real-post';
const _body = '午休的图书馆很安静，刚好读完一页很喜欢的书。';
const _replyId = 'device-like-real-reply';
final _before =
    Platform.environment['RDFZ_0312_FEED_IDENTITY_VARIANT'] == 'before';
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

Finder _row(String id) => find.descendant(
  of: find.byKey(ValueKey('post-$id')),
  matching: find.byType(PostTile),
);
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

Text _identityText(WidgetTester t, Finder row, String value) =>
    t.widget<Text>(find.descendant(of: row, matching: find.text(value)).first);
void _checkName(WidgetTester t, Finder row, Color expected) {
  final data = t.widget<PostTile>(row).data;
  final name = _identityText(t, row, data.authorName);
  if (_before) {
    expect(name.style!.color, isNot(expected));
  } else {
    expect(name.style!.color, expected);
  }
  final p = CampusPalette.of(t.element(row));
  final time = find.descendant(of: row, matching: find.text('刚刚'));
  if (time.evaluate().isNotEmpty) {
    expect(t.widget<Text>(time.first).style!.color, p.secondaryText);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'actual normal home and real profile post identity use pure black '
    'with timestamp and glyph unchanged',
    (t) async {
      final (_, p, _, _) = await _boot(t, _Disk());
      final row = _row(p.id);
      final data = t.widget<PostTile>(row).data;
      _checkName(t, row, Colors.black);
      await _shot(t, 'identity-home-light');
      final avatar = find
          .descendant(
            of: row,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Semantics &&
                  w.properties.label == '${data.authorName}的主页',
            ),
          )
          .hitTestable();
      expect(avatar, findsOneWidget);
      await t.tap(avatar);
      await t.pumpAndSettle();
      expect(find.byType(XProfilePage), findsOneWidget);
      final posts = find.descendant(
        of: find.byType(XProfilePage),
        matching: find.byType(PostTile),
      );
      if (posts.hitTestable().evaluate().isEmpty) {
        final scroll = find
            .descendant(
              of: find.byType(XProfilePage),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is Scrollable &&
                    axisDirectionToAxis(w.axisDirection) == Axis.vertical,
              ),
            )
            .first;
        await t.drag(scroll, const Offset(0, -420));
        await t.pumpAndSettle();
      }
      final visible = posts.hitTestable().first;
      expect(visible, findsOneWidget);
      _checkName(t, visible, Colors.black);
      await _shot(t, 'identity-actual-profile-posts-light');
      await _finish(t);
    },
  );
  testWidgets('actual dark narrow 200% nickname and visible handle pure white, '
      'the timestamp stays secondary', (t) async {
    final (_, p, _, _) = await _boot(t, _Disk(), dark: true, narrow: true);
    final row = _row(p.id);
    final data = t.widget<PostTile>(row).data;
    final handle = find.descendant(
      of: row,
      matching: find.text('@${data.handle}'),
    );
    expect(handle, findsOneWidget);
    await Scrollable.ensureVisible(t.element(handle), alignment: .5);
    await t.pumpAndSettle();
    _checkName(t, row, Colors.white);
    if (_before) {
      expect(t.widget<Text>(handle).style!.color, isNot(Colors.white));
    } else {
      expect(t.widget<Text>(handle).style!.color, Colors.white);
    }
    await _shot(t, 'identity-home-dark-320-200');
    await _finish(t);
  });
  testWidgets('shared quote and repost attribution preserve secondary state '
      'while making only identity spans neutral', (t) async {
    _viewport(t);
    await _fonts(t);
    final now = DateTime.now();
    final quote = PostTileData(
      id: 'quoted',
      authorName: '引用同学',
      handle: 'quoted',
      text: '引用内容',
      time: now,
    );
    final post = PostTileData(
      id: 'quote-main',
      authorName: '同学本人',
      handle: 'owner',
      text: '实际引用内容',
      time: now,
      quoted: quote,
      repostedBy: '转发同学',
    );
    await t.pumpWidget(
      RepaintBoundary(
        key: _root,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildXTheme(brightness: Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: PostTile(
                data: post,
                style: const PostTileStyle(),
                compactActions: false,
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    if (!_before) {
      final name = t.widget<Text>(find.text('引用同学'));
      expect(name.style!.color, Colors.black);
      final spans = t
          .widgetList<Text>(find.byType(Text))
          .where((t) => t.textSpan is TextSpan);
      final handle = spans.firstWhere(
        (t) => t.textSpan!.toPlainText().startsWith('@quoted ·'),
      );
      final hs = (handle.textSpan! as TextSpan).children!.cast<TextSpan>();
      expect(hs.first.style!.color, Colors.black);
      expect(hs.last.style!.color, isNot(Colors.black));
      final repost = spans.firstWhere(
        (t) => t.textSpan!.toPlainText() == '转发同学 已转发',
      );
      final rs = (repost.textSpan! as TextSpan).children!.cast<TextSpan>();
      expect(rs.first.style!.color, Colors.black);
      expect(rs.last.style!.color, isNot(Colors.black));
    }
    await _shot(t, 'identity-shared-quote-repost-widget');
    await _finish(t);
  });
}

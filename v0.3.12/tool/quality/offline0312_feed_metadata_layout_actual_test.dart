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

const _channel = MethodChannel('device.like.actual');
const _id = 'device-like-real-post';
const _body = '午休的图书馆很安静，刚好读完一页很喜欢的书。';
const _replyId = 'device-like-real-reply';
final _before = Platform.environment['RDFZ_0312_IDENTITY_LAYOUT'] == 'before';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'actual 320/200 metadata paints a complete timestamp, with real pure-white handle',
    (t) async {
      final (_, p, _, _) = await _boot(t, _Disk(), dark: true, narrow: true);
      final row = _row(p.id);
      final handle = find.descendant(of: row, matching: find.text('@read'));
      final time = find.descendant(of: row, matching: find.text('刚刚'));
      expect(handle, findsOneWidget);
      expect(time, findsOneWidget);
      expect(t.widget<Text>(handle).style!.color, Colors.white);
      expect(
        t.widget<Text>(time).style!.color,
        CampusPalette.of(t.element(row)).secondaryText,
      );
      await Scrollable.ensureVisible(t.element(handle), alignment: .5);
      await t.pumpAndSettle();
      final rp = t.renderObject<RenderParagraph>(time);
      final h = t.renderObject<RenderParagraph>(handle);
      final naturalTime = TextPainter(
        text: TextSpan(text: '刚刚', style: t.widget<Text>(time).style),
        textDirection: Directionality.of(t.element(time)),
        textScaler: MediaQuery.textScalerOf(t.element(time)),
        maxLines: 1,
      )..layout();
      try {
        debugPrint(
          'ACTUAL_ID_LAYOUT handle=${h.size} time=${rp.size} natural=${naturalTime.width} exceeded=${rp.didExceedMaxLines}',
        );
        if (!_before) {
          expect(rp.didExceedMaxLines, isFalse);
          expect(rp.size.width, greaterThanOrEqualTo(naturalTime.width - .01));
        } else {
          expect(
            rp.didExceedMaxLines || rp.size.width < naturalTime.width - .01,
            isTrue,
            reason: 'old tiny flex slot clips the visible timestamp',
          );
        }
      } finally {
        naturalTime.dispose();
      }
      await _shot(t, 'dark-narrow-time');
      await _finish(t);
    },
  );
  testWidgets(
    'narrow long identity plus old date wraps actual metadata without lone dot',
    (t) async {
      _viewport(t, narrow: true);
      await _fonts(t);
      final old = DateTime(2022, 12, 28);
      final post = PostTileData(
        id: 'old',
        authorName: '真实同学',
        handle: 'really_long_campus_user_name_2022',
        text: '实际时间与作者身份各自可读',
        time: old,
      );
      await t.pumpWidget(
        RepaintBoundary(
          key: _root,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildXTheme(brightness: Brightness.dark),
            home: Scaffold(
              body: SingleChildScrollView(
                child: PostTile(
                  data: post,
                  now: DateTime(2026, 12, 28),
                  compactActions: true,
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final time = find.text('2022年12月28日'),
          handle = find.text('@really_long_campus_user_name_2022');
      expect(time, findsOneWidget);
      expect(handle, findsOneWidget);
      expect(t.widget<Text>(handle).style!.color, Colors.white);
      if (!_before) {
        expect(find.text('  ·  '), findsNothing);
        expect(t.getTopLeft(time).dy, greaterThan(t.getTopLeft(handle).dy));
        expect(
          t.renderObject<RenderParagraph>(time).didExceedMaxLines,
          isFalse,
        );
      }
      await _shot(t, 'dark-narrow-historical-date');
      await _finish(t);
    },
  );
}

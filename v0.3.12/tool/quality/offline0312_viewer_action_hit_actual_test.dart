// Actual Flutter widget-engine pixels and local store interaction.
// Virtual sampling intervals are not physical-device FPS.
import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
import 'package:tweaxy/media/media_hero.dart';
import 'advanced_test_support.dart'
    show advancedCaptureTimestamp, advancedWriteCaptureTimestamp;

const _channel = MethodChannel('device.like.actual');
const _id = 'device-like-real-post';
const _body = '午休的图书馆很安静，刚好读完一页很喜欢的书。';
const _replyId = 'device-like-real-reply';
final _candidate =
    Platform.environment['RDFZ_0312_VIEWER_HIT_VARIANT'] == 'candidate';
final _out = Platform.environment['RDFZ_0312_VIEWER_HIT_CAPTURE'];
final _root = GlobalKey();
bool _loadedFonts = false;

class _Disk {
  String raw = '{}';
  String? clipboard;
  bool fail = false, copyFail = false;
  int writes = 0, copies = 0, shares = 0;
  String? sharedText;
  void install() {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'read') return raw;
      if (call.method == 'share') {
        shares++;
        sharedText = call.arguments as String?;
        return null;
      }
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
  bool school = false,
}) async {
  _viewport(t, narrow: narrow);
  await _fonts(t);
  d.install();
  final now = DateTime.now().add(const Duration(days: 3));
  final s = ForumStore(channel: _channel, clock: () => now);
  await s.load();
  final localPost = Post(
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
    postId: localPost.id,
    authorId: 'court',
    body: '带书一起看。',
    at: now.millisecondsSinceEpoch - 100,
    likes: 2,
  );
  s.posts.add(localPost);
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
  final post = school ? s.postById('s1')! : localPost;
  expect(s.inSchool(post), school);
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
  final classTab = find.text(school ? '全校' : '本班').hitTestable();
  if (classTab.evaluate().isNotEmpty) {
    await t.tap(classTab.first);
    await t.pumpAndSettle();
  }
  expect(_row(post.id), findsOneWidget);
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

Finder _action(Finder viewer, String label) => _inside(
  viewer,
  find.bySemanticsLabel(
    RegExp(
      '^${RegExp.escape(label)}'
      r'(?:，|$)',
    ),
  ),
);

void main() {
  for (final school in [true, false]) {
    for (final narrow in [false, true]) {
      testWidgets(
        'actual viewer authorized action width ${school ? 'public' : 'class only'} ${narrow ? '320/200' : '396'}',
        (t) async {
          final d = _Disk();
          final (store, p, _, _) = await _boot(
            t,
            d,
            photo: true,
            school: school,
            narrow: narrow,
            dark: narrow,
          );
          final tag =
              '${school ? 'public' : 'class'}-${narrow ? 'narrow' : 'ordinary'}';
          final source = _inside(_row(p.id), find.byType(MediaPhotoAnchor));
          await Scrollable.ensureVisible(t.element(source), alignment: .5);
          await t.pumpAndSettle();
          expect(source.hitTestable(), findsOneWidget);
          await t.tap(source.hitTestable());
          await t.pumpAndSettle();
          final viewer = find.byType(XImageViewer);
          expect(viewer, findsOneWidget);
          final initialError = t.takeException();
          if (_candidate) {
            expect(initialError, isNull);
          } else if (initialError != null) {
            expect(
              initialError.toString(),
              contains('A RenderFlex overflowed'),
            );
          }
          if (school && narrow) {
            // Real local fixture stress updates while the actual authorized
            // viewer is already mounted, instead of opening a fake route.
            p.likes = 123456;
            p.reposts = 98765;
            p.views = 98765432;
            p.replyCount = 76543;
            store.toggleLike(p); // real store projection notification.
            await t.pumpAndSettle();
          }
          final actualBaselineError = t.takeException();
          if (_candidate) {
            expect(actualBaselineError, isNull);
          } else if (actualBaselineError != null) {
            expect(
              actualBaselineError.toString(),
              contains('A RenderFlex overflowed'),
            );
          }
          const names = ['回复', '转发', '喜欢', '浏览', '收藏', '分享'];
          final rects = <String, Rect>{};
          final actionState = <String, bool>{};
          for (final label in names) {
            final f = _action(viewer, label);
            expect(f, findsOneWidget);
            final rect = t.getRect(f);
            rects[label] = rect;
            final semantics = t.widget<Semantics>(f);
            actionState[label] = semantics.properties.onTap != null;
            if (_candidate) {
              expect(rect.width, greaterThanOrEqualTo(48 - 1e-6));
              expect(rect.height, greaterThanOrEqualTo(48 - 1e-6));
              expect(rect.left, greaterThanOrEqualTo(0));
              expect(rect.right, lessThanOrEqualTo(narrow ? 320 : 396));
              expect(rect.bottom, lessThanOrEqualTo(narrow ? 720 : 880));
            }
          }
          // Actual rights, not a fake clickable disabled share.
          expect(actionState['分享'], school);
          expect(actionState['转发'], school);
          expect(actionState['收藏'], isTrue);
          expect(actionState['喜欢'], isTrue);
          expect(actionState['浏览'], isFalse);
          if (!_candidate) {
            expect(rects['分享']!.width, lessThan(44));
            expect(rects['收藏']!.width, lessThan(44));
          } else {
            for (var i = 0; i < names.length; i++) {
              for (var j = i + 1; j < names.length; j++) {
                expect(
                  rects[names[i]]!.overlaps(rects[names[j]]!),
                  isFalse,
                  reason: 'actual distinct actions cannot overlap',
                );
              }
            }
          }
          final result = {
            'tag': tag,
            'candidate': _candidate,
            'baselineInitialOverflow': initialError?.toString(),
            'baselineLargeCountOverflow': actualBaselineError?.toString(),
            'actions': {
              for (final n in names)
                n: {
                  'left': rects[n]!.left,
                  'top': rects[n]!.top,
                  'right': rects[n]!.right,
                  'bottom': rects[n]!.bottom,
                  'width': rects[n]!.width,
                  'height': rects[n]!.height,
                  'actualEnabled': actionState[n],
                },
            },
          };
          debugPrint('R5_VIEWER_HIT_REAL ${jsonEncode(result)}');
          if (_out != null)
            File('$_out/$tag-hit-trace.json').writeAsStringSync(
              const JsonEncoder.withIndent(' ').convert(result),
            );
          await _shot(t, '$tag-before-edge');
          // Actual real touches. Old overflowing input can be genuinely
          // inaccessible: record that as a baseline result, never fabricate
          // a tap on an out-of-viewport hit. Candidate must be reachable.
          bool onScreen(Offset pt) =>
              (Offset.zero & Size(narrow ? 320 : 396, narrow ? 720 : 880))
                  .contains(pt);
          final taps = <String, Object?>{};
          final book = _action(viewer, '收藏');
          final bookRect = t.getRect(book);
          final bookPoint = Offset(bookRect.left + 2, bookRect.center.dy);
          final old = p.bookmarked;
          final bookCanHit =
              book.hitTestable().evaluate().isNotEmpty && onScreen(bookPoint);
          if (_candidate) expect(bookCanHit, isTrue);
          if (bookCanHit) {
            await t.tapAt(bookPoint);
            await t.pump();
            if (_candidate ||
                actualBaselineError == null && initialError == null) {
              expect(p.bookmarked, !old);
            }
            await t.pumpAndSettle();
          }
          taps['bookmarkEdge'] = bookCanHit;
          taps['bookmarkChanged'] = p.bookmarked != old;
          await _shot(t, '$tag-bookmark-real');
          final like = _action(viewer, '喜欢');
          final oldLikes = p.likes;
          final wasLiked = p.liked;
          final likeCanHit = like.hitTestable().evaluate().isNotEmpty;
          if (_candidate) expect(likeCanHit, isTrue);
          if (likeCanHit) {
            await t.tap(like.hitTestable());
            await t.pump();
            if (_candidate ||
                actualBaselineError == null && initialError == null) {
              expect(p.liked, !wasLiked);
              expect(p.likes, oldLikes + (wasLiked ? -1 : 1));
            }
            await _shot(t, '$tag-like-first');
            await t.pumpAndSettle();
          }
          taps['likeHit'] = likeCanHit;
          taps['likeActualChanged'] = p.liked != wasLiked;
          final share = _action(viewer, '分享');
          final shareRect = t.getRect(share);
          final sharePoint = Offset(shareRect.right - 2, shareRect.center.dy);
          final n = d.shares;
          final shareCanHit =
              share.hitTestable().evaluate().isNotEmpty && onScreen(sharePoint);
          if (_candidate && school) expect(shareCanHit, isTrue);
          if (shareCanHit) {
            await t.tapAt(sharePoint);
            await t.pumpAndSettle();
          }
          if (!school) {
            expect(d.shares, n);
          } else if (_candidate ||
              actualBaselineError == null && initialError == null) {
            expect(d.shares, n + 1);
            expect(d.sharedText, contains(p.body));
          }
          taps['shareEdge'] = shareCanHit;
          taps['shareCalls'] = d.shares - n;
          result['actualTaps'] = taps;
          final lateError = t.takeException();
          if (_candidate) {
            expect(lateError, isNull);
          } else if (lateError != null) {
            expect(lateError.toString(), contains('A RenderFlex overflowed'));
          }
          result['baselineLateOverflow'] = lateError?.toString();
          debugPrint('R5_VIEWER_EDGE_REAL ${jsonEncode(result)}');
          if (_out != null)
            File('$_out/$tag-hit-trace.json').writeAsStringSync(
              const JsonEncoder.withIndent(' ').convert(result),
            );
          await _shot(t, '$tag-share-action');
          await _finish(t);
        },
      );
    }
  }
}

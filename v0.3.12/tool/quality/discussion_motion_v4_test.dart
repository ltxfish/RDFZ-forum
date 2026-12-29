// Actual Flutter widgets and local store. Fictional test material only.
// Frame output samples virtual application time, not device frame rate.
// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/adapters.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/compose_detail/review_feedback.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

const channel = MethodChannel('campus.local');

class FakeDisk {
  bool refuse = false;
  void install() {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'read') return '{}';
      if (refuse && call.method == 'save')
        throw PlatformException(code: 'disk-full');
      return null;
    });
    addTearDown(() => m.setMockMethodCallHandler(channel, null));
  }
}

const id = 'motion-thread';
Future<(ForumStore, GlobalKey)> mount(
  WidgetTester t,
  FakeDisk disk, {
  bool narrow = false,
  bool dark = false,
  bool reduced = false,
  int replies = 2,
}) async {
  advancedViewport(t, narrow: narrow, reduced: reduced);
  await advancedCjk(t);
  disk.install();
  final s = ForumStore(channel: channel);
  await s.load();
  final now = DateTime.now().millisecondsSinceEpoch;
  final p = Post(
    id: id,
    authorId: 'read',
    board: '本班级',
    body: '周五放学后，读书会见。',
    at: now,
    likes: 9,
  );
  s.posts.add(p);
  for (var i = 0; i < replies; i++)
    s.replies.add(
      Reply(
        id: 'motion-r$i',
        postId: id,
        authorId: 'court',
        body: i == 0
            ? '我带一本诗集。'
            : i == 1
            ? '我先占桌。'
            : '讨论记录 $i',
        at: now - 100 + i,
      ),
    );
  final key = GlobalKey();
  await t.pumpWidget(
    RepaintBoundary(
      key: key,
      child: ForumScope(
        store: s,
        child: MaterialApp(
          theme: buildXTheme(
            brightness: dark ? Brightness.dark : Brightness.light,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              appBar: AppBar(
                title: const Text('附中论坛'),
                actions: [
                  IconButton(
                    tooltip: '发帖',
                    onPressed: () => ComposeScreen.open(context),
                    icon: const Icon(Icons.edit),
                  ),
                ],
              ),
              body: ListView(children: [postTileFor(context, s, p)]),
            ),
          ),
        ),
      ),
    ),
  );
  await qaSettle(t);
  return (s, key);
}

Future<void> finish(WidgetTester t, ForumStore s) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump();
  s.dispose();
}

Finder get surface => find.byKey(const ValueKey('discussion-surface'));
Finder get grab => find.byKey(const ValueKey('discussion-grab'));
Finder get field => find.byKey(const ValueKey('discussion-input'));
Finder get textField => find
    .descendant(of: field, matching: find.byType(TextField), matchRoot: true)
    .first;
Future<void> open(WidgetTester t, int n) async {
  final action = find.bySemanticsLabel(n == 0 ? '回复' : '回复，$n').hitTestable();
  expect(action, findsOneWidget);
  await t.tap(action);
  await qaSettle(t);
  expect(surface, findsOneWidget);
  expect(find.byType(PostDetailScreen), findsNothing);
}

Future<void> paint(
  WidgetTester t,
  GlobalKey key,
  String file,
  double scale,
) async {
  final rb = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final im = await rb.toImage(pixelRatio: scale);
    final bytes = (await im.toByteData(format: ui.ImageByteFormat.png))!;
    File(file)
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    im.dispose();
  });
}

Future<void> shot(WidgetTester t, GlobalKey key, String name) async {
  final dir = Platform.environment['DISCUSSION_SHOTS'];
  if (dir != null) await paint(t, key, '$dir/$name.png', 2);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'actual row enters half sheet; real reversible grip, detents and cancel',
    (t) async {
      final (s, key) = await mount(t, FakeDisk());
      final semantics = t.ensureSemantics();
      try {
        final source = t.getRect(
          find.byKey(const ValueKey('post-motion-thread')),
        );
        await open(t, 2);
        final mid = t.getTopLeft(surface).dy;
        await shot(t, key, 'middle');
        final g = await t.startGesture(t.getCenter(grab));
        await g.moveBy(const Offset(0, -95));
        await t.pump();
        expect(t.getTopLeft(surface).dy, lessThan(mid - 45));
        await g.moveBy(const Offset(0, 95));
        await t.pump();
        await g.cancel();
        await qaSettle(t);
        expect(t.getTopLeft(surface).dy, closeTo(mid, 2));
        Future<void> drag(double dy) async {
          final g = await t.startGesture(t.getCenter(grab));
          for (var i = 0; i < 18; i++) {
            await g.moveBy(Offset(0, dy / 18));
            await t.pump(const Duration(milliseconds: 30));
          }
          await g.up();
          await qaSettle(t);
        }

        await drag(-310);
        expect(t.getTopLeft(surface).dy, lessThan(mid - 140));
        await shot(t, key, 'full');
        await drag(310);
        expect(t.getTopLeft(surface).dy, closeTo(mid, 35));
        await drag(185);
        expect(t.getTopLeft(surface).dy, greaterThan(mid + 90));
        await shot(t, key, 'peek');
        await t.tap(find.byTooltip('关闭讨论'));
        await qaSettle(t);
        expect(surface, findsNothing);
        expect(
          t.getRect(find.byKey(const ValueKey('post-motion-thread'))),
          source,
        );
      } finally {
        semantics.dispose();
        await finish(t, s);
      }
    },
  );
  testWidgets(
    'narrow 200 percent: durable failure preserves draft and fixed footer; revocation drops discussion',
    (t) async {
      final disk = FakeDisk();
      final (s, key) = await mount(t, disk, narrow: true);
      final semantics = t.ensureSemantics();
      try {
        await open(t, 2);
        await t.tap(field);
        await qaSettle(t);
        t.view.viewInsets = const FakeViewPadding(bottom: 400);
        await qaSettle(t);
        await t.enterText(textField, '我带一本诗。');
        await qaSettle(t);
        final input = t.getRect(field).bottom;
        disk.refuse = true;
        await t.tap(find.byTooltip('保存回复'));
        await qaSettle(t);
        expect(s.replies.where((r) => r.body == '我带一本诗。'), isEmpty);
        expect(find.text('回复保存失败，草稿已保留'), findsOneWidget);
        expect(t.widget<TextField>(textField).controller!.text, '我带一本诗。');
        expect(t.getRect(field).bottom, closeTo(input, 2));
        await shot(t, key, 'narrow-failure');
        t.view.viewInsets = FakeViewPadding.zero;
        t.testTextInput.hide();
        await qaSettle(t);
        await t.tap(find.byTooltip('关闭讨论'));
        await qaSettle(t);
        await open(t, 2);
        expect(t.widget<TextField>(textField).controller!.text, '我带一本诗。');
        disk.refuse = false;
        final y = t.getRect(field).bottom;
        await t.tap(find.byTooltip('保存回复'));
        await qaSettle(t);
        expect(s.replies.where((r) => r.body == '我带一本诗。'), hasLength(1));
        expect(t.widget<TextField>(textField).controller!.text, isEmpty);
        expect(t.getRect(field).bottom, closeTo(y, 2));
        await shot(t, key, 'narrow-saved');
        s.posts.removeWhere((p) => p.id == id);
        s.notifyListeners();
        await qaSettle(t);
        expect(find.text('讨论不可见'), findsOneWidget);
        expect(field, findsNothing);
        expect(find.text('我带一本诗。'), findsNothing);
      } finally {
        semantics.dispose();
        await finish(t, s);
      }
    },
  );
  testWidgets(
    'review receipt is exact, local, reversible without restoring approval',
    (t) async {
      FakeDisk().install();
      final s = ForumStore(channel: channel),
          other = ForumStore(
            channel: channel,
            campusSession: const CampusSession(
              memberId: 'foreign',
              classId: 'other',
            ),
          );
      await s.load();
      await other.load();
      final p = s.postById('s2')!;
      expect(s.inSchool(p), isTrue);
      final r = await s.recordLocalReview(p);
      expect(r, isNotNull);
      expect(s.inSchool(p), isFalse);
      expect(await other.undoLocalReview(r!), isFalse);
      expect(await s.undoLocalReview(r), isTrue);
      expect(s.inSchool(p), isFalse);
      expect(p.publication.approvedRevision, isNull);
      expect(await s.undoLocalReview(r), isFalse);
      final n = await s.recordLocalReview(p);
      expect(n, isNotNull);
      p.publication.changed();
      expect(await s.undoLocalReview(n!), isFalse);
      s.dispose();
      other.dispose();
    },
  );
  testWidgets(
    'real report undo remains available after the public row is removed',
    (t) async {
      FakeDisk().install();
      final s = ForumStore(channel: channel);
      await s.load();
      final p = s.postById('s2')!;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: s,
              builder: (context, _) => s.inSchool(p)
                  ? TextButton(
                      onPressed: () =>
                          presentLocalReviewFeedback(context, s, p.id),
                      child: const Text('标记这条公开帖子'),
                    )
                  : const Text('已从公开列表移除'),
            ),
          ),
        ),
      );
      await qaSettle(t);
      await t.tap(find.text('标记这条公开帖子'));
      await qaSettle(t);
      expect(find.text('标记这条公开帖子'), findsNothing);
      expect(find.text('已从公开列表移除'), findsOneWidget);
      expect(find.text('撤销').hitTestable(), findsOneWidget);
      await t.tap(find.text('撤销'));
      await qaSettle(t);
      expect(p.publication.holdReason, isNull);
      expect(s.inSchool(p), isFalse);
      expect(find.text('已撤销本机标记；公开仍需审核'), findsOneWidget);
      await finish(t, s);
    },
  );
  testWidgets(
    'scope application only saves locally; failure preserves composer draft',
    (t) async {
      final d = FakeDisk();
      final (s, key) = await mount(t, d, dark: true);
      final semantics = t.ensureSemantics();
      try {
        await t.tap(find.byTooltip('发帖'));
        await qaSettle(t);
        final form = find.byType(ComposeScreen),
            input = find
                .descendant(of: form, matching: find.byType(TextField))
                .first;
        await t.enterText(input, '申请全校分享读书记录。');
        await qaSettle(t);
        await t.tap(
          find.descendant(of: form, matching: find.text('本班')).hitTestable(),
        );
        await qaSettle(t);
        await shot(t, key, 'scope');
        await t.tap(find.text('申请全校').hitTestable().first);
        await qaSettle(t);
        expect(find.text('保存申请'), findsOneWidget);
        await shot(t, key, 'application');
        d.refuse = true;
        await t.tap(find.text('保存申请'));
        await qaSettle(t);
        expect(t.widget<TextField>(input).controller!.text, '申请全校分享读书记录。');
        expect(s.posts.where((p) => p.body == '申请全校分享读书记录。'), isEmpty);
        d.refuse = false;
        await t.tap(find.text('保存申请'));
        await qaSettle(t);
        final p = s.posts.singleWhere((p) => p.body == '申请全校分享读书记录。');
        expect(s.inSchool(p), isFalse);
        expect(s.feedFor('本班级'), contains(p));
      } finally {
        semantics.dispose();
        await finish(t, s);
      }
    },
  );
  testWidgets(
    'reduced motion and empty discussion send without retained animation',
    (t) async {
      final (s, key) = await mount(t, FakeDisk(), reduced: true, replies: 0);
      final semantics = t.ensureSemantics();
      try {
        await open(t, 0);
        expect(find.text('还没有回复'), findsOneWidget);
        await t.tap(field);
        await qaSettle(t);
        await t.enterText(textField, '第一条真实回复');
        await qaSettle(t);
        await t.tap(find.byTooltip('保存回复'));
        await qaSettle(t);
        expect(s.replies.where((r) => r.body == '第一条真实回复'), hasLength(1));
        expect(find.text('第一条真实回复').hitTestable(), findsOneWidget);
        expect(find.text('还没有回复'), findsNothing);
        await shot(t, key, 'reduced-saved');
      } finally {
        semantics.dispose();
        await finish(t, s);
      }
    },
  );
  testWidgets(
    'actual interactive frames: drag reversal, keyboard focus, insert receipt and close',
    (t) async {
      final (s, key) = await mount(t, FakeDisk());
      final semantics = t.ensureSemantics();
      final out = Platform.environment['DISCUSSION_FRAMES'];
      var n = 0;
      Future<void> frame() async {
        await t.pump(const Duration(microseconds: 33333));
        expect(t.takeException(), isNull);
        if (out != null)
          await paint(
            t,
            key,
            '$out/f${(n++).toString().padLeft(4, "0")}.png',
            1.5,
          );
      }

      Future<void> hold(int n) async {
        for (var i = 0; i < n; i++) await frame();
      }

      try {
        await hold(12);
        await t.tap(find.bySemanticsLabel('回复，2').hitTestable());
        await hold(19);
        final mid = t.getTopLeft(surface).dy;
        final g = await t.startGesture(t.getCenter(grab));
        for (var i = 0; i < 6; i++) {
          await g.moveBy(const Offset(0, -18));
          await frame();
        }
        for (var i = 0; i < 6; i++) {
          await g.moveBy(const Offset(0, 18));
          await frame();
        }
        await g.cancel();
        await hold(12);
        expect(t.getTopLeft(surface).dy, closeTo(mid, 2));
        await t.tap(field);
        await hold(14);
        await t.enterText(textField, '那我带一本短篇集。');
        await hold(8);
        await t.tap(find.byTooltip('保存回复'));
        await hold(22);
        expect(s.replies.where((r) => r.body == '那我带一本短篇集。'), hasLength(1));
        await shot(t, key, 'saved');
        await t.tap(find.byTooltip('关闭讨论'));
        await hold(16);
        expect(surface, findsNothing);
      } finally {
        semantics.dispose();
        await finish(t, s);
      }
    },
  );
}

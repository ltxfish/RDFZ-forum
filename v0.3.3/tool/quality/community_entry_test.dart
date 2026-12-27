import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/pages/groups_bookmarks.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'advanced_test_support.dart';

Finder editor(String key) =>
    find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField));
Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await qaSettle(t);
  expect(f.hitTestable(), findsOneWidget);
  await t.tap(f);
  await qaSettle(t);
}

Future<void> shot(WidgetTester t, GlobalKey boundary, String name) async {
  final dir = Platform.environment['COMMUNITY_CAPTURE_DIR'];
  if (dir == null) return;
  Directory(dir).createSync(recursive: true);
  final rb =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final image = await rb.toImage(pixelRatio: 2);
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      File('$dir/$name.png').writeAsBytesSync(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

class _LocalDisk {
  String stored = '{}';
  bool fail = false;
  Future<Object?> call(MethodCall c) async {
    if (c.method == 'read') return stored;
    if (c.method == 'save') {
      if (fail) throw PlatformException(code: 'save_failed');
      stored = c.arguments as String;
    }
    return null;
  }
}

void main() {
  for (final tag in ['light', 'dark', 'narrow']) {
    testWidgets(
      'actual $tag community entry: create, join, read, leave and local rollback',
      (t) async {
        final narrow = tag == 'narrow';
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        final disk = _LocalDisk();
        const channel = MethodChannel('campus.local');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, disk.call);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final store = ForumStore();
        final appearance = AppearanceController.memory(
          initialDark: tag == 'dark',
          welcomePending: false,
        );
        await t.runAsync(store.load);
        final boundary = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: ForumApp(store: store, appearance: appearance),
          ),
        );
        await qaSettle(t);
        await tap(t, find.byTooltip('打开个人菜单').hitTestable().first);
        await tap(t, find.text('本机社群').hitTestable().first);
        expect(find.byType(GroupsPage), findsOneWidget);
        expect(store.groups, isEmpty);
        await shot(t, boundary, '$tag-01-groups');
        await tap(t, find.text('创建社群').hitTestable().first);
        expect(find.byType(GroupEditor), findsOneWidget);
        final name = editor('community-editor-name');
        await t.ensureVisible(name);
        await t.enterText(name, '演示学习社群');
        await t.pump();
        final intro = editor('community-editor-intro');
        await t.ensureVisible(intro);
        await t.enterText(intro, '仅本机演示讨论。');
        await t.pump();
        expect(
          t.widget<TextField>(intro).decoration!.floatingLabelBehavior,
          FloatingLabelBehavior.always,
        );
        // The fixed floating label must be above the actual editor text
        // immediately, not only once a Material label animation settles.
        final introLabel = find.text('社群简介（选填）');
        final introText = find.descendant(
          of: intro,
          matching: find.byType(EditableText),
        );
        expect(
          t.getRect(introLabel).bottom,
          lessThanOrEqualTo(t.getRect(introText).top),
        );
        await qaSettle(t);
        final create = find.text('创建').hitTestable().first;
        expect(t.getSize(create).height, greaterThan(0));
        await shot(t, boundary, '$tag-02-create-draft');
        if (tag == 'light') {
          disk.fail = true;
          await tap(t, create);
          expect(find.byType(GroupEditor), findsOneWidget);
          expect(store.groups, isEmpty);
          expect(t.widget<TextField>(name).controller!.text, '演示学习社群');
          disk.fail = false;
        }
        await tap(t, find.text('创建').hitTestable().first);
        expect(find.byType(GroupPage), findsOneWidget);
        final own = store.groups.single;
        expect(own.members, [ForumStore.meId]);
        expect(store.ownsCommunity(own), isTrue);
        expect(own.listed, isFalse);
        await t.ensureVisible(find.text('管理'));
        await qaSettle(t);
        expect(find.text('管理').hitTestable(), findsOneWidget);
        await shot(t, boundary, '$tag-03-created');
        await tap(t, find.text('社群成员 · 1').hitTestable().first);
        expect(find.text('群主'), findsOneWidget);
        expect(find.text('光影社'), findsNothing);
        await Navigator.of(t.element(find.byType(GroupPage))).maybePop();
        await qaSettle(t);
        expect(find.byType(GroupsPage), findsOneWidget);

        await tap(t, find.text('加入社群').hitTestable().first);
        expect(find.byType(GroupDiscoveryPage), findsOneWidget);
        final query = editor('community-search');
        await t.enterText(query, '校园摄影');
        await t.pump();
        await qaSettle(t);
        final result = find
            .byWidgetPredicate((w) => w is Text && w.data == '校园摄影')
            .hitTestable();
        expect(result, findsOneWidget);
        await shot(t, boundary, '$tag-04-discovery');
        await tap(t, result);
        expect(find.byType(GroupPage), findsOneWidget);
        const demo = 'local-demo-photo-community';
        expect(store.canReadGroupId(demo), isFalse);
        expect(find.byTooltip('发帖'), findsNothing);
        expect(find.text('帖子'), findsNothing);
        await shot(t, boundary, '$tag-05-before-join');
        final join = find.text('加入社群').hitTestable().first;
        if (tag == 'light') {
          disk.fail = true;
          await tap(t, join);
          expect(store.canReadGroupId(demo), isFalse);
          expect(find.byTooltip('发帖'), findsNothing);
          disk.fail = false;
        }
        await tap(t, find.text('加入社群').hitTestable().first);
        expect(store.canReadGroupId(demo), isTrue);
        expect(store.groups.firstWhere((g) => g.id == demo).members, [
          ForumStore.meId,
        ]);
        expect(find.byTooltip('发帖').hitTestable(), findsOneWidget);
        await tap(t, find.byTooltip('发帖').hitTestable().first);
        expect(find.byType(ComposeScreen), findsOneWidget);
        final composeEditor = find
            .descendant(
              of: find.byType(ComposeScreen),
              matching: find.byType(TextField),
            )
            .first;
        await t.enterText(composeEditor, '本机演示群内正文');
        await qaSettle(t);
        // Exercise the actual ComposeScreen publish button (same fake-async
        // scheduler as native mocked save), not a direct runAsync model call.
        await tap(t, find.text('发布').hitTestable().first);
        expect(find.byType(GroupPage), findsOneWidget);
        expect(find.byType(ComposeScreen), findsNothing);
        expect(
          store
              .inGroup(store.groups.firstWhere((g) => g.id == demo))
              .any((p) => p.body == '本机演示群内正文'),
          isTrue,
        );
        expect(disk.stored, contains('本机演示群内正文'));
        await qaSettle(t);
        await t.ensureVisible(find.text('本机演示群内正文'));
        await qaSettle(t);
        expect(find.text('本机演示群内正文').hitTestable(), findsOneWidget);
        await shot(t, boundary, '$tag-06-member-post');
        await tap(t, find.text('退出社群').hitTestable().first);
        await tap(t, find.text('退出').hitTestable().last);
        // Confirm the actual platform-channel write before testing the final
        // action state; leaving revokes membership before persistence settles.
        bool? committed;
        store.lastSave.then((saved) => committed = saved);
        for (var i = 0; i < 12 && committed == null; i++) {
          await t.pump(const Duration(milliseconds: 16));
        }
        expect(committed, isTrue);
        await qaSettle(t);
        expect(store.canReadGroupId(demo), isFalse);
        expect(find.text('本机演示群内正文'), findsNothing);
        expect(find.byTooltip('发帖'), findsNothing);
        await shot(t, boundary, '$tag-07-left');
        final rejoin = find.text('加入社群');
        // The last post may have scrolled the view. Test the actual reachable
        // control rather than assuming the changed sliver's old scroll offset.
        debugPrint(
          'COMMUNITY_LEAVE $tag: rejoin=${rejoin.evaluate().length} '
          'busy=${find.text('正在保存…').evaluate().length} '
          'groupUnavailable=${find.text('社群不可用').evaluate().length}',
        );
        expect(rejoin, findsOneWidget);
        await t.ensureVisible(rejoin);
        await qaSettle(t);
        expect(rejoin.hitTestable(), findsOneWidget);
        expect(store.joinedCommunities.map((g) => g.id), [own.id]);
        if (tag == 'light') {
          // Ordinary discovery/search routes name the actual stable group id.
          Navigator.of(
            t.element(find.byType(GroupPage)),
          ).popUntil((r) => r.isFirst);
          await qaSettle(t);
          await tap(t, qaSemanticButton('搜索').last);
          final search = find
              .byKey(const Key('search-live-field'))
              .hitTestable()
              .first;
          await tap(t, search);
          final native = editor('search-editor');
          await t.enterText(native, '校园摄影');
          await qaSettle(t);
          await tap(
            t,
            find
                .byWidgetPredicate((w) => w is Text && w.data == '校园摄影')
                .hitTestable()
                .last,
          );
          expect(find.byType(GroupPage), findsOneWidget);
          expect(find.text('加入社群').hitTestable(), findsOneWidget);
          expect(store.canReadGroupId(demo), isFalse);
        }
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        appearance.dispose();
        store.dispose();
      },
    );
  }
}

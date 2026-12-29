import 'dart:async';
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

class _Disk {
  String stored = '{}';
  int writes = 0;
  bool failNext = false;
  Completer<void>? block;
  Future<Object?> call(MethodCall c) async {
    if (c.method == 'read') return stored;
    if (c.method == 'save') {
      writes++;
      final b = block;
      block = null;
      final fail = failNext;
      failNext = false;
      if (b != null) await b.future;
      if (fail) throw PlatformException(code: 'test-native-save-failed');
      stored = c.arguments as String;
    }
    return null;
  }
}

Finder field(String key) => find.descendant(
  of: find.byKey(Key('community-editor-$key')),
  matching: find.byType(TextField),
);
Finder working() => find.byKey(const Key('community-working-glyph'));
Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await qaSettle(t);
  expect(f.hitTestable(), findsOneWidget);
  await t.tap(f);
  await qaSettle(t);
}

Future<void> pendingTap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  expect(f.hitTestable(), findsOneWidget);
  await t.tap(f);
  await t.pump();
  for (var i = 0; i < 12 && working().evaluate().isEmpty; i++) {
    await t.pump(const Duration(milliseconds: 16));
  }
  expect(working(), findsOneWidget);
}

Future<void> image(WidgetTester t, GlobalKey root, String name) async {
  final dir = Platform.environment['DEVICE_COMMUNITY_DETAIL_CAPTURE'];
  if (dir == null) return;
  Directory(dir).createSync(recursive: true);
  final box = root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final im = await box.toImage(pixelRatio: 2);
    try {
      final bytes = (await im.toByteData(format: ui.ImageByteFormat.png))!;
      File('$dir/$name.png').writeAsBytesSync(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } finally {
      im.dispose();
    }
  });
}

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'actual direct group create/feedback, compact identity, join/leave durable recovery (${narrow ? '320dp/200%' : '396dp'})',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        final disk = _Disk();
        const channel = MethodChannel('campus.local');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, disk.call);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final store = ForumStore(),
            appearance = AppearanceController.memory(
              initialDark: narrow,
              welcomePending: false,
            );
        await store.load();
        final root = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(store: store, appearance: appearance),
          ),
        );
        await qaSettle(t);
        final tag = narrow ? 'narrow' : 'ordinary';
        await tap(t, find.byTooltip('打开个人菜单').hitTestable().first);
        await tap(t, find.text('创建社群').hitTestable().first);
        expect(find.byType(GroupEditor), findsOneWidget);
        await t.enterText(field('name'), '天文观测社');
        await t.ensureVisible(field('intro'));
        await t.enterText(field('intro'), '分享校园星空。');
        await qaSettle(t);
        final gate = Completer<void>();
        disk.block = gate;
        disk.failNext = true;
        final start = disk.writes;
        await pendingTap(t, find.text('创建').hitTestable().first);
        expect(disk.writes, start + 1);
        expect(store.joinedCommunities, isEmpty);
        if (narrow) {
          expect(
            find.descendant(
              of: working(),
              matching: find.byIcon(Icons.hourglass_top_rounded),
            ),
            findsOneWidget,
          );
        } else {
          expect(
            find.descendant(
              of: working(),
              matching: find.byType(CircularProgressIndicator),
            ),
            findsOneWidget,
          );
        }
        await t.binding.handlePopRoute();
        await t.pump();
        expect(find.byType(GroupEditor), findsOneWidget);
        expect(disk.writes, start + 1);
        await image(t, root, '$tag-01-create-real-pending');
        gate.complete();
        await qaSettle(t);
        expect(find.byType(GroupEditor), findsOneWidget);
        expect(t.widget<TextField>(field('name')).controller!.text, '天文观测社');
        expect(store.joinedCommunities, isEmpty);
        expect(find.text('未保存，请重试'), findsOneWidget);
        await image(t, root, '$tag-02-create-failed-draft');
        await tap(t, find.text('创建').hitTestable().first);
        expect(find.byType(GroupPage), findsOneWidget);
        final g = store.joinedCommunities.single;
        expect(g.name, '天文观测社');
        expect(find.text('天文观测社').hitTestable(), findsOneWidget);
        expect(find.text('已创建本机社群'), findsOneWidget);
        final appbar = t.widget<SliverAppBar>(find.byType(SliverAppBar));
        expect(
          appbar.expandedHeight,
          isNull,
          reason: 'there is no actual cover, do not reserve fake banner space',
        );
        final info = t.getRect(find.byKey(const Key('community-detail-info')));
        expect(
          info.top,
          lessThan(105),
          reason: 'actual identity begins beneath compact toolbar',
        );
        await image(t, root, '$tag-03-created-compact');
        // The actual floating compose action is not a shared-element Hero.
        // Return into a retained home route without a duplicate default tag.
        await tap(t, find.byTooltip('发帖').hitTestable().first);
        expect(find.byType(ComposeScreen), findsOneWidget);
        await t.binding.handlePopRoute();
        await qaSettle(t);
        expect(find.byType(GroupPage), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.binding.handlePopRoute();
        await qaSettle(t);
        expect(find.byType(HomeShell), findsOneWidget);
        final menu = find.byKey(const Key('all-home-channels')).hitTestable();
        await tap(t, menu);
        expect(find.text('天文观测社').hitTestable(), findsOneWidget);
        await image(t, root, '$tag-03b-created-top-index');
        await t.binding.handlePopRoute();
        await qaSettle(t);
        await tap(t, find.byTooltip('打开个人菜单').hitTestable().first);
        await tap(t, find.text('加入社群').hitTestable().first);
        expect(find.byType(GroupDiscoveryPage), findsOneWidget);
        await tap(t, find.text('校园摄影').hitTestable().first);
        const demo = 'local-demo-photo-community';
        expect(find.text('本机示例社群'), findsOneWidget);
        expect(find.text('分享校园影像。'), findsOneWidget);
        expect(find.text('本机示例社群：分享校园影像。'), findsNothing);
        expect(store.canReadGroupId(demo), isFalse);
        final joining = Completer<void>();
        disk.block = joining;
        await pendingTap(t, find.text('加入社群').hitTestable().first);
        expect(store.canReadGroupId(demo), isFalse);
        expect(find.byTooltip('发帖'), findsNothing);
        await image(t, root, '$tag-04-joining-pending');
        joining.complete();
        await qaSettle(t);
        expect(store.canReadGroupId(demo), isTrue);
        expect(find.text('已加入本机社群'), findsOneWidget);
        expect(find.byTooltip('发帖').hitTestable(), findsOneWidget);
        store.addPost('社群内可见正文', groupId: demo);
        await store.lastSave;
        await qaSettle(t);
        expect(find.text('社群内可见正文').hitTestable(), findsOneWidget);
        await tap(t, find.text('退出社群').hitTestable().first);
        final leaving = Completer<void>();
        disk.block = leaving;
        disk.failNext = true;
        await pendingTap(t, find.text('退出').hitTestable().last);
        expect(store.canReadGroupId(demo), isFalse);
        expect(find.text('社群内可见正文'), findsNothing);
        expect(find.text('退出中'), findsOneWidget);
        leaving.complete();
        await qaSettle(t);
        expect(store.canReadGroupId(demo), isTrue);
        expect(find.text('社群内可见正文').hitTestable(), findsOneWidget);
        expect(find.text('退出未保存，请重试'), findsOneWidget);
        await tap(t, find.text('退出社群').hitTestable().first);
        await tap(t, find.text('退出').hitTestable().last);
        expect(store.canReadGroupId(demo), isFalse);
        expect(find.text('社群内可见正文'), findsNothing);
        expect(find.byTooltip('发帖'), findsNothing);
        expect(find.text('已退出本机社群'), findsOneWidget);
        await image(t, root, '$tag-05-left-compact');
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        store.dispose();
        appearance.dispose();
      },
    );
  }
}

import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/pages/groups_bookmarks.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'advanced_test_support.dart';

Finder tab(String id) => find.byKey(ValueKey('home-channel-$id'));
Finder menu() => find.byKey(const Key('all-home-channels')).hitTestable();

Future<void> capture(WidgetTester t, GlobalKey root, String name) async {
  final dir = Platform.environment['DEVICE_GROUP_TOP_CAPTURE'];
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

Future<void> choose(WidgetTester t, String label) async {
  await t.tap(menu());
  await qaSettle(t);
  final result = find.text(label).hitTestable();
  // PopupMenu is a real scrollable list. At large text, bring the menu item
  // itself into view rather than pretending a controller selection was a tap.
  if (result.evaluate().isEmpty) {
    await t.ensureVisible(find.text(label).last);
    await qaSettle(t);
  }
  expect(result, findsOneWidget);
  await t.tap(result);
  await qaSettle(t);
}

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'actual top channels, community ID and logo feedback (${narrow ? '320/200' : '396'})',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        const channel = MethodChannel('campus.local');
        final ms =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var disk = '{}';
        ms.setMockMethodCallHandler(channel, (c) async {
          if (c.method == 'read') return disk;
          if (c.method == 'save') disk = c.arguments as String;
          return null;
        });
        addTearDown(() => ms.setMockMethodCallHandler(channel, null));
        final store = ForumStore();
        final appearance = AppearanceController.memory(
          initialDark: narrow,
          welcomePending: false,
        );
        await store.load();
        final own = await store.createCommunity('天文观测社');
        expect(own, isNotNull);
        final demo = 'local-demo-photo-community';
        expect(await store.joinCommunity(demo), isTrue);
        expect(store.canReadGroupId(demo), isTrue);
        store.addPost('只有天文社成员可以看到', groupId: own!.id);
        await store.lastSave;
        store.addPost('只有摄影社成员可以看到', groupId: demo);
        await store.lastSave;
        final collision = narrow ? null : await store.createCommunity('全校');
        if (collision != null) {
          store.addPost('同名社群的成员动态，不是全校帖子', groupId: collision.id);
          await store.lastSave;
        }
        // A hidden/nonmember fixture must not appear by having an ID or label.
        store.groups.add(
          Group(
            id: 'nonmember-private-test',
            name: '无权访问的社群',
            ownerId: 'other-test',
          ),
        );
        final boundary = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: ForumApp(store: store, appearance: appearance),
          ),
        );
        await qaSettle(t);
        final tag = narrow ? 'narrow' : 'normal';
        XHomeTabBar top() =>
            t.widget<XHomeTabBar>(find.byType(XHomeTabBar).hitTestable().first);
        expect(top().allChannels, isTrue);
        expect(top().tabs.take(6), ForumStore.tabs);
        expect(top().tabIds, contains('community:${own.id}'));
        expect(top().tabIds, contains('community:$demo'));
        expect(top().tabs, isNot(contains('无权访问的社群')));
        expect(find.text('只有天文社成员可以看到'), findsNothing);
        expect(find.text('只有摄影社成员可以看到'), findsNothing);
        if (!narrow) {
          for (final id in ForumStore.tabs) {
            expect(
              tab(id).hitTestable(),
              findsOneWidget,
              reason: 'all six compact board labels visible: $id',
            );
            expect(t.getSize(tab(id)).width, greaterThanOrEqualTo(48 - 1e-6));
            expect(t.getSize(tab(id)).height, greaterThanOrEqualTo(48 - 1e-6));
          }
        }
        expect(t.getSize(menu()).height, greaterThanOrEqualTo(48 - 1e-6));
        await capture(t, boundary, '$tag-01-all-board-tabs');
        // A tap at the top still has useful feedback, without a fake refresh.
        final mark = find.byKey(const Key('home-mark-tap')).hitTestable();
        await t.tap(mark);
        await t.pump();
        await t.pump(const Duration(milliseconds: 60));
        final logo = t.widget<HeaderMark>(
          find.byKey(const Key('home-animated-mark')),
        );
        expect(logo.pulse!.value, narrow ? 0 : greaterThan(.2));
        expect(
          t.state<HomeShellState>(find.byType(HomeShell)).index,
          HomeShell.home,
        );
        await capture(t, boundary, '$tag-02-mark-feedback');
        await qaSettle(t);
        expect(logo.pulse!.value, 0);

        if (collision != null) {
          expect(find.text('同名社群的成员动态，不是全校帖子'), findsNothing);
          await t.tap(menu());
          await qaSettle(t);
          final groupEntry = find
              .byWidgetPredicate(
                (w) => w is Semantics && w.properties.label == '全校，已加入社群，仅成员可见',
              )
              .hitTestable();
          expect(groupEntry, findsOneWidget);
          await t.tap(groupEntry);
          await qaSettle(t);
          expect(
            top().tabIds![top().controller!.index],
            'community:${collision.id}',
          );
          expect(find.text('同名社群的成员动态，不是全校帖子').hitTestable(), findsOneWidget);
        }
        await choose(t, '天文观测社');
        expect(top().tabIds![top().controller!.index], 'community:${own.id}');
        expect(tab('community:${own.id}').hitTestable(), findsOneWidget);
        expect(find.text('只有天文社成员可以看到').hitTestable(), findsOneWidget);
        expect(find.text('只有摄影社成员可以看到'), findsNothing);
        await capture(t, boundary, '$tag-03-community-feed');
        await t.tap(find.byKey(const Key('nav-compose')).hitTestable());
        await qaSettle(t);
        expect(
          t.widget<ComposeScreen>(find.byType(ComposeScreen)).groupId,
          own.id,
        );
        await t.binding.handlePopRoute();
        await qaSettle(t);

        final old = top().controller;
        expect(
          await store.updateCommunity(
            own.id,
            name: '天文与星空社',
            intro: '',
            listed: false,
          ),
          isTrue,
        );
        await qaSettle(t);
        expect(top().controller, same(old));
        expect(top().tabs, contains('天文与星空社'));
        expect(find.text('只有天文社成员可以看到').hitTestable(), findsOneWidget);

        await choose(t, '校园摄影');
        expect(top().tabIds![top().controller!.index], 'community:$demo');
        expect(find.text('只有摄影社成员可以看到').hitTestable(), findsOneWidget);
        // Membership may disappear while that channel is selected. Exercise
        // real durable model revocation and the top projection in one frame.
        // Keep the real picker open across a membership change. A stale
        // menu entry may remain painted until dismiss, but tapping it must
        // resolve current membership rather than a retired controller/index.
        await t.tap(menu());
        await qaSettle(t);
        expect(await store.leaveCommunity(demo), isTrue);
        await qaSettle(t);
        final oldMenu = find.text('校园摄影').hitTestable();
        if (oldMenu.evaluate().isNotEmpty) {
          await t.tap(oldMenu.last);
          await qaSettle(t);
        } else {
          await t.binding.handlePopRoute();
          await qaSettle(t);
        }
        expect(top().tabIds, isNot(contains('community:$demo')));
        expect(top().tabIds![top().controller!.index], '本班级');
        expect(find.text('只有摄影社成员可以看到'), findsNothing);
        expect(store.canReadGroupId(demo), isFalse);
        await capture(t, boundary, '$tag-04-after-revoke');
        await choose(t, '管理分区');
        expect(find.byType(GroupsPage), findsOneWidget);
        await t.binding.handlePopRoute();
        await qaSettle(t);
        expect(find.byType(HomeShell), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        appearance.dispose();
        store.dispose();
      },
    );
  }
}

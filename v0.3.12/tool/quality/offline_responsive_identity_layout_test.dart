// Actual 0.3.12 UI: follow via Search, readable real ID/action, group create
// and member tab. Baseline is final identity ink (not old coloured IDs).
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/follow/follow_lists.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/pages/groups_bookmarks.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

final before = Platform.environment['OFFLINE_RESPONSIVE_BEFORE'] == '1';
Future<void> actualBack(WidgetTester t) async {
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  await t.binding.handlePopRoute();
}

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'actual readable follow ID/action and aligned group member tab ${narrow ? '320/200' : '396'} ${before ? 'before' : 'after'}',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        const c = MethodChannel('campus.local');
        final m =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        m.setMockMethodCallHandler(
          c,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => m.setMockMethodCallHandler(c, null));
        final store = ForumStore(channel: c);
        final a = AppearanceController.memory(
          initialDark: narrow,
          welcomePending: false,
        );
        final root = GlobalKey();
        final sem = t.ensureSemantics();
        final prefix = narrow ? 'narrow-dark' : 'light';
        Future<void> shot(String n) async {
          await advancedShot(t, root, name: '$prefix-$n');
        }

        await t.runAsync(store.load);
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: a),
            ),
          );
          await qaSettle(t);
          final home = t.state<HomeShellState>(find.byType(HomeShell));
          await t.tap(qaSemanticButton('搜索').last);
          await qaSettle(t);
          final search = find.byType(XSearchPage).hitTestable();
          await t.tap(
            find.byKey(const Key('search-live-field')).hitTestable().first,
          );
          await qaSettle(t);
          await t.enterText(
            find
                .descendant(
                  of: find.byKey(const Key('search-editor')),
                  matching: find.byType(EditableText),
                )
                .hitTestable(),
            '光影社',
          );
          await t.testTextInput.receiveAction(TextInputAction.search);
          await qaSettle(t);
          await t.tap(find.text('用户').hitTestable().first);
          await qaSettle(t);
          await t.tap(
            find
                .descendant(of: search, matching: find.text('关注'))
                .hitTestable(),
          );
          await qaSettle(t);
          expect(store.isFollowing('focus'), isTrue);
          await t.tap(qaSemanticButton('我的').last);
          await qaSettle(t);
          expect(home.index, HomeShell.profile);
          final mine = find.byType(XProfilePage).hitTestable();
          await t.tap(
            find
                .descendant(of: mine, matching: find.text('1 正在关注'))
                .hitTestable(),
          );
          await qaSettle(t);
          final list = find.byType(FollowListsPage).hitTestable();
          final card = find
              .descendant(of: list, matching: find.byType(UserCard))
              .hitTestable();
          expect(card, findsOneWidget);
          final handle = find
              .descendant(of: card, matching: find.text('@focus'))
              .hitTestable();
          final action = find
              .descendant(of: card, matching: find.byType(FollowButton))
              .hitTestable();
          final actualParagraph = t.renderObject<RenderParagraph>(handle);
          final id = t.getRect(handle);
          final press = t.getRect(action);
          print(
            'FOLLOW_LAYOUT $prefix cropped=${actualParagraph.didExceedMaxLines} handle=$id action=$press',
          );
          expect(press.height, greaterThanOrEqualTo(48 - 1e-6));
          if (!before) {
            expect(actualParagraph.didExceedMaxLines, isFalse);
            if (narrow)
              expect(press.top, greaterThanOrEqualTo(id.bottom - .5));
            else
              expect(press.top, lessThan(id.bottom));
          }
          await shot('following');
          // Actual button opens the real confirm, no fake delayed state.
          await t.tap(action);
          await t.pump();
          await qaSettle(t);
          final dialog = find.text('取消关注 @focus？');
          expect(dialog, findsOneWidget);
          if (!before) {
            final spans =
                (t.widget<Text>(dialog).textSpan as TextSpan).children!;
            expect(
              (spans[1] as TextSpan).style!.color,
              narrow ? Colors.white : Colors.black,
            );
          }
          expect(store.isFollowing('focus'), isTrue);
          await t.tap(find.text('取消').hitTestable());
          await qaSettle(t);
          expect(store.isFollowing('focus'), isTrue);
          await actualBack(t);
          await qaSettle(t);
          await t.tap(qaSemanticButton('首页').last);
          await qaSettle(t);
          await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
          await qaSettle(t);
          final drawer = find.byType(XHomeDrawer).hitTestable();
          final create = find.descendant(
            of: drawer,
            matching: find.text('创建社群'),
          );
          await t.ensureVisible(create);
          await qaSettle(t);
          await t.tap(create.hitTestable());
          await qaSettle(t);
          final groupEditor = find.byType(GroupEditor).hitTestable();
          final groupName = find
              .descendant(
                of: find.byKey(const Key('community-editor-name')),
                matching: find.byType(EditableText),
              )
              .hitTestable();
          await t.enterText(groupName, '响应式验收社群');
          await qaSettle(t);
          await t.tap(
            find
                .descendant(of: groupEditor, matching: find.text('创建'))
                .hitTestable(),
          );
          await qaSettle(t);
          final group = find.byType(GroupPage).hitTestable();
          expect(group, findsOneWidget);
          final members = before
              ? find.descendant(of: group, matching: find.text('社群成员 · 1'))
              : find.descendant(
                  of: group,
                  matching: qaSemanticButton('社群成员 · 1'),
                );
          await t.ensureVisible(members);
          await qaSettle(t);
          final visibleText = find
              .descendant(
                of: group,
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Text && (w.data == '社群成员 · 1' || w.data == '成员 · 1'),
                ),
              )
              .hitTestable();
          final posts = find
              .descendant(of: group, matching: find.text('帖子'))
              .hitTestable();
          expect(visibleText, findsOneWidget);
          expect(posts, findsOneWidget);
          final memberBox = t.getRect(visibleText), postBox = t.getRect(posts);
          print(
            'GROUP_LAYOUT $prefix visible=${t.widget<Text>(visibleText).data} heights=${memberBox.height}/${postBox.height} centers=${memberBox.center.dy}/${postBox.center.dy}',
          );
          if (!before) {
            expect(
              t.getRect(members.hitTestable()).height,
              greaterThanOrEqualTo(48 - 1e-6),
            );
            expect(memberBox.height, closeTo(postBox.height, 1));
            expect(memberBox.center.dy, closeTo(postBox.center.dy, 1));
            expect(
              t.widget<Text>(visibleText).data,
              narrow ? '成员 · 1' : '社群成员 · 1',
            );
          }
          await shot('group-tabs');
          await t.tap(members.hitTestable());
          await qaSettle(t);
          final g = store.groups.single;
          expect(store.canReadGroupId(g.id), isTrue);
          expect(g.members, [ForumStore.meId]);
          final member = find
              .descendant(of: group, matching: find.text(store.me.name))
              .hitTestable();
          if (member.evaluate().isEmpty) {
            await t.ensureVisible(
              find.descendant(of: group, matching: find.text(store.me.name)),
            );
            await qaSettle(t);
          }
          expect(member, findsOneWidget);
          final palette = CampusPalette.of(t.element(member));
          expect(
            t.widget<Text>(member).style!.color,
            narrow ? Colors.white : Colors.black,
          );
          expect(
            t
                .widget<Text>(
                  find
                      .descendant(of: group, matching: find.text('群主'))
                      .hitTestable(),
                )
                .style!
                .color,
            palette.blue,
          );
          await shot('group-members');
          // Real authorized local fixture posts only make a long enough
          // scrollable viewport to pin the actual group tab. No remote or
          // hidden-member data, and no direct animation-state calls.
          for (var i = 0; i < 14; i++) {
            store.addPost('主题切换授权本机样例 $i：真实社群列表内容，仅用于布局验收。', groupId: g.id);
          }
          await qaSettle(t);
          await t.tap(posts.hitTestable());
          await qaSettle(t);
          final scroll = find.byKey(const Key('community-detail-scroll'));
          final scrolling = find
              .descendant(of: scroll, matching: find.byType(Scrollable))
              .first;
          final position = t.state<ScrollableState>(scrolling).position;
          await t.drag(scroll, const Offset(0, -380));
          await qaSettle(t);
          final pinnedY = t.getRect(posts).top;
          final firstOffset = position.pixels;
          await t.drag(scroll, const Offset(0, -100));
          await qaSettle(t);
          expect(position.pixels, greaterThan(firstOffset + 10));
          expect(t.getRect(posts).top, closeTo(pinnedY, 1));
          final fromBrightness = narrow ? Brightness.dark : Brightness.light;
          final toBrightness = narrow ? Brightness.light : Brightness.dark;
          t.platformDispatcher.platformBrightnessTestValue = fromBrightness;
          addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
          a.setMode(CampusAppearanceMode.system);
          await qaSettle(t);
          final sample = Offset(4, t.getRect(posts).center.dy);
          final oldPixel = (await advancedShot(
            t,
            root,
            name: '$prefix-group-theme-before',
          )).at(sample);
          final oldPalette = CampusPalette.of(t.element(posts)).background;
          t.platformDispatcher.platformBrightnessTestValue = toBrightness;
          for (
            var i = 0;
            i < 35 && Theme.of(t.element(posts)).brightness != toBrightness;
            i++
          ) {
            await t.pump(const Duration(milliseconds: 16));
          }
          await qaSettle(t);
          expect(Theme.of(t.element(posts)).brightness, toBrightness);
          final newPixel = (await advancedShot(
            t,
            root,
            name: '$prefix-group-theme-after',
          )).at(Offset(4, t.getRect(posts).center.dy));
          final newPalette = CampusPalette.of(t.element(posts)).background;
          print(
            'GROUP_THEME $prefix pinnedY=$pinnedY from=$oldPixel/$oldPalette to=$newPixel/$newPalette',
          );
          // The exact predecessor reproduced both stale black/white fills.
          // Only the candidate must correct the actual rendered pixels.
          expect(oldPixel, oldPalette);
          if (!before) expect(newPixel, newPalette);
          expect(t.takeException(), isNull);
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          sem.dispose();
          store.dispose();
          a.dispose();
        }
      },
    );
  }
}

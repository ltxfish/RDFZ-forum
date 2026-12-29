// Actual 0.3.12 app identity surfaces. Explicit human names/@IDs only;
// avatars, badge semantics, counters, bio and group labels stay independent.
import 'dart:io';
import 'package:flutter/material.dart';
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
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

final baseline = Platform.environment['OFFLINE_IDENTITY_BEFORE'] == '1';

Finder scopeText(
  Finder scope,
  String label, {
  double? size,
  FontWeight? weight,
}) => find
    .descendant(
      of: scope,
      matching: find.byWidgetPredicate(
        (w) =>
            w is Text &&
            w.data == label &&
            (size == null || w.style?.fontSize == size) &&
            (weight == null || w.style?.fontWeight == weight),
      ),
    )
    .hitTestable();

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'actual shell identity monochrome ${dark ? '320/200 dark' : '396 light'} ${baseline ? 'before' : 'after'}',
      (t) async {
        advancedViewport(t, narrow: dark, reduced: dark);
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
          initialDark: dark,
          welcomePending: false,
        );
        final sem = t.ensureSemantics();
        final root = GlobalKey();
        final prefix = dark ? 'narrow-dark' : 'light';
        final expected = dark ? Colors.white : Colors.black;
        Future<void> shot(String type) async {
          await advancedShot(t, root, name: '$prefix-$type');
        }

        void color(Finder f, String label) {
          expect(f, findsWidgets);
          final values = f
              .evaluate()
              .map((e) => (e.widget as Text).style?.color)
              .toSet();
          print('SHELL_IDENTITY $prefix $label $values');
          if (!baseline) expect(values, {expected});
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
          expect(search, findsOneWidget);
          final previewMeta = find
              .descendant(
                of: search,
                matching: find.byWidgetPredicate((w) {
                  if (w is! Text) return false;
                  final text = w.data ?? w.textSpan?.toPlainText() ?? '';
                  return text.contains('  ·  ') && text.endsWith(' 赞');
                }),
              )
              .hitTestable()
              .first;
          final meta = t.widget<Text>(previewMeta);
          if (!baseline) {
            final spans = (meta.textSpan as TextSpan).children!;
            expect((spans.first as TextSpan).style!.color, expected);
            expect(
              meta.style!.color,
              CampusPalette.of(t.element(previewMeta)).secondaryText,
            );
          }
          await t.tap(
            find.byKey(const Key('search-live-field')).hitTestable().first,
          );
          await qaSettle(t);
          final editor = find
              .descendant(
                of: find.byKey(const Key('search-editor')),
                matching: find.byType(EditableText),
              )
              .hitTestable();
          await t.enterText(editor, '光影社');
          await t.testTextInput.receiveAction(TextInputAction.search);
          await qaSettle(t);
          await t.tap(find.text('用户').hitTestable().first);
          await qaSettle(t);
          final userHandle = scopeText(search, '@focus');
          color(
            scopeText(search, '光影社', size: 15, weight: FontWeight.w700),
            'search name',
          );
          color(userHandle, 'search @handle');
          await shot('search-person');
          // Actual local follow action, not direct state mutation.
          final follow = find
              .descendant(of: search, matching: find.text('关注'))
              .hitTestable();
          expect(follow, findsOneWidget);
          await t.tap(follow);
          await qaSettle(t);
          expect(store.isFollowing('focus'), isTrue);
          await t.tap(userHandle.first);
          await qaSettle(t);
          final other = find.byType(XProfilePage).hitTestable();
          expect(other, findsOneWidget);
          color(scopeText(other, '光影社', size: 22), 'profile name');
          color(scopeText(other, '@focus', size: 15), 'profile @handle');
          await shot('profile-user');
          // The real authorized seeded reply in this profile uses the
          // app adapter's ListTile; only the actual @handle gets identity ink.
          final authorizedReplies = t.widget<XProfilePage>(other).replies;
          expect(authorizedReplies, isNotEmpty);
          await t.tap(
            find
                .descendant(of: other, matching: qaSemanticButton('回复'))
                .hitTestable()
                .first,
          );
          await qaSettle(t);
          final replyId = find
              .descendant(
                of: other,
                matching: find.byWidgetPredicate((w) {
                  if (w is! Text) return false;
                  final full = w.data ?? w.textSpan?.toPlainText() ?? '';
                  return full.startsWith('@focus · ') &&
                      full.endsWith(' · 回复帖子');
                }),
              )
              .hitTestable();
          expect(replyId, findsWidgets);
          if (!baseline) {
            for (final element in replyId.evaluate()) {
              final textWidget = element.widget as Text;
              final children = (textWidget.textSpan as TextSpan).children!;
              expect((children.first as TextSpan).style!.color, expected);
              expect((children.last as TextSpan).style, isNull);
            }
          }
          await shot('profile-replies');
          final actualProfileBack = find
              .descendant(of: other, matching: qaSemanticButton('返回'))
              .hitTestable();
          expect(actualProfileBack, findsOneWidget);
          await t.tap(actualProfileBack);
          await qaSettle(t);
          // Root profile and real following list. User ID/user label colours
          // must agree across distinct routes, while entries remain callable.
          await t.tap(qaSemanticButton('我的').last);
          await qaSettle(t);
          expect(home.index, HomeShell.profile);
          final mine = find.byType(XProfilePage).hitTestable();
          color(scopeText(mine, store.me.name, size: 22), 'own name');
          color(scopeText(mine, '@${store.me.id}', size: 15), 'own @handle');
          final following = find
              .descendant(of: mine, matching: find.text('1 正在关注'))
              .hitTestable();
          expect(following, findsOneWidget);
          await t.tap(following);
          await qaSettle(t);
          final list = find.byType(FollowListsPage).hitTestable();
          expect(list, findsOneWidget);
          color(scopeText(list, store.me.name, size: 17), 'following owner');
          color(
            scopeText(list, '@${store.me.id}', size: 13),
            'following owner @handle',
          );
          color(scopeText(list, '光影社', size: 15), 'following name');
          color(scopeText(list, '@focus', size: 15), 'following @handle');
          await shot('following');
          // Real platform back; some pages have custom rather than SDK
          // Material/Cupertino BackButton. Do not invoke private route state.
          // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
          await t.binding.handlePopRoute();
          await qaSettle(t);
          await t.tap(
            find
                .descendant(of: mine, matching: qaSemanticButton('更多'))
                .hitTestable()
                .first,
          );
          await qaSettle(t);
          final settings = find.byType(SettingsPrivacyPage).hitTestable();
          expect(settings, findsOneWidget);
          color(scopeText(settings, store.me.name, size: 21), 'settings name');
          color(
            scopeText(settings, '@${store.me.id}', size: 14),
            'settings @handle',
          );
          await shot('settings');
          // Real platform back; some pages have custom rather than SDK
          // Material/Cupertino BackButton. Do not invoke private route state.
          // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
          await t.binding.handlePopRoute();
          await qaSettle(t);
          await t.tap(qaSemanticButton('首页').last);
          await qaSettle(t);
          expect(home.index, HomeShell.home);
          await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
          await qaSettle(t);
          final drawer = find.byType(XHomeDrawer).hitTestable();
          expect(drawer, findsOneWidget);
          color(scopeText(drawer, store.me.name, size: 18), 'drawer name');
          color(scopeText(drawer, store.me.handle, size: 14), 'drawer @handle');
          await shot('drawer');
          // Real private local group creation (synthetic fixture name). Human
          // member name is monochrome; the group name and owner badge are not IDs.
          final create = find.descendant(
            of: drawer,
            matching: find.text('创建社群'),
          );
          await t.ensureVisible(create);
          await qaSettle(t);
          await t.tap(create.hitTestable());
          await qaSettle(t);
          final groupEditor = find.byType(GroupEditor).hitTestable();
          expect(groupEditor, findsOneWidget);
          final groupName = find
              .descendant(
                of: find.byKey(const Key('community-editor-name')),
                matching: find.byType(EditableText),
              )
              .hitTestable();
          await t.enterText(groupName, '身份色实测');
          await qaSettle(t);
          await t.tap(
            find
                .descendant(of: groupEditor, matching: find.text('创建'))
                .hitTestable(),
          );
          await qaSettle(t);
          final group = find.byType(GroupPage).hitTestable();
          expect(group, findsOneWidget);
          final heading = scopeText(group, '身份色实测', size: 21);
          expect(heading, findsOneWidget);
          expect(
            t.widget<Text>(heading).style!.color,
            CampusPalette.of(t.element(heading)).primaryText,
          );
          final members = find.descendant(
            of: group,
            matching: qaSemanticButton('社群成员 · 1'),
          );
          await t.ensureVisible(members);
          await qaSettle(t);
          await t.tap(members.hitTestable());
          await qaSettle(t);
          final member = scopeText(group, store.me.name, size: 15);
          if (member.evaluate().isEmpty) {
            final raw = find.descendant(
              of: group,
              matching: find.text(store.me.name),
            );
            await t.ensureVisible(raw);
            await qaSettle(t);
          }
          color(member, 'group member name');
          final owner = scopeText(group, '群主', size: 12);
          expect(owner, findsOneWidget);
          expect(
            t.widget<Text>(owner).style!.color,
            CampusPalette.of(t.element(owner)).blue,
          );
          await shot('group-members');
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

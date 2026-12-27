// Actual ForumApp routes with synthetic verified directory; no network or PII.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/data/campus_identity.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/onboarding/campus_sign_in.dart';
import 'package:tweaxy/onboarding/campus_welcome.dart';
import 'package:tweaxy/widgets/motion/theme_reveal.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';
import 'advanced_test_support.dart';

Finder _mark(String id, CampusVerifiedRole role) =>
    find.byKey(ValueKey('campus-identity-$id-${role.name}')).hitTestable();

Finder _profileMark(String id, CampusVerifiedRole role) => find
    .descendant(
      of: find.byWidgetPredicate(
        (widget) =>
            widget is CampusIdentityBadge &&
            widget.authorId == id &&
            widget.showLabel,
      ),
      matching: find.byKey(ValueKey('campus-identity-$id-${role.name}')),
    )
    .hitTestable();

void main() {
  test(
    'server display snapshot is copied and strictly matches viewer + stable ID',
    () {
      final roles = {'stable-1': CampusVerifiedRole.teacher};
      final directory = CampusIdentityDirectory();
      expect(
        directory.value.roleFor(
          currentViewerId: 'viewer',
          authorId: 'stable-1',
        ),
        isNull,
      );
      directory.updateFromVerifiedServer(viewerId: 'viewer', roles: roles);
      roles['stable-1'] = CampusVerifiedRole.schoolLeader;
      expect(
        directory.value.roleFor(
          currentViewerId: 'viewer',
          authorId: 'stable-1',
        ),
        CampusVerifiedRole.teacher,
      );
      expect(
        directory.value.roleFor(currentViewerId: 'other', authorId: 'stable-1'),
        isNull,
      );
      expect(
        directory.value.roleFor(
          currentViewerId: 'viewer',
          authorId: 'same-name',
        ),
        isNull,
      );
      directory.clear();
      expect(
        directory.value.roleFor(
          currentViewerId: 'viewer',
          authorId: 'stable-1',
        ),
        isNull,
      );
      directory.dispose();
    },
  );

  testWidgets(
    'first-run stage back and theme do not complete authentication or retain form values',
    (t) async {
      advancedViewport(t);
      final channel = const MethodChannel('campus.local');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      int writes = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'read') return '{}';
        if (call.method == 'save') writes++;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final s = ForumStore(),
          a = AppearanceController.memory(
            initialDark: false,
            welcomePending: true,
          );
      await t.runAsync(s.load);
      final before = s.me;
      await t.pumpWidget(ForumApp(store: s, appearance: a));
      await qaSettle(t);
      await t.tap(find.byKey(const Key('welcome-skip')).hitTestable());
      await qaSettle(t);
      expect(find.byType(CampusSignInPage), findsOneWidget);
      final editor = find.descendant(
        of: find.byKey(const Key('campus-sign-in-name')),
        matching: find.byType(TextField),
      );
      await t.enterText(editor, '演示甲');
      await t.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await qaSettle(t);
      final toggle = find
          .byKey(const Key('campus-sign-in-theme'))
          .hitTestable();
      await t.tap(toggle);
      await qaSettle(t);
      expect(a.isDark, isTrue);
      final reveal = t.state<ThemeRevealHostState>(
        find.byType(ThemeRevealHost),
      );
      expect(reveal.hasReveal, isFalse);
      expect(t.widget<TextField>(editor).controller?.text, '演示甲');
      await t.binding.handlePopRoute();
      await qaSettle(t);
      expect(find.byType(CampusWelcome), findsOneWidget);
      expect(find.byType(CampusSignInPage), findsNothing);
      expect(a.welcomePending, isTrue);
      await t.tap(find.byKey(const Key('welcome-skip')).hitTestable());
      await qaSettle(t);
      expect(t.widget<TextField>(editor).controller?.text, isEmpty);
      expect(a.welcomePending, isTrue);
      final local = find.byKey(const Key('campus-sign-in-local'));
      await t.ensureVisible(local);
      expect(local.hitTestable(), findsOneWidget);
      await t.tap(local);
      await qaSettle(t);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(a.welcomePending, isFalse);
      expect(identical(s.me, before), isTrue);
      expect(writes, 0);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      a.dispose();
      s.dispose();
    },
  );

  for (final dark in [false, true]) {
    testWidgets(
      'actual synthetic role profile, search and revocation: ${dark ? 'dark / 320dp / 200%' : 'light'}',
      (t) async {
        advancedViewport(t, narrow: dark, reduced: dark);
        await advancedCjk(t);
        final semantics = t.ensureSemantics();
        try {
          final channel = const MethodChannel('campus.local');
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'read') return '{}';
            return null;
          });
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
          final s = ForumStore();
          final appearance = AppearanceController.memory(initialDark: dark);
          final directory = CampusIdentityDirectory();
          final screen = GlobalKey();
          await t.runAsync(s.load);
          await t.pumpWidget(
            RepaintBoundary(
              key: screen,
              child: ForumApp(
                store: s,
                appearance: appearance,
                campusIdentities: directory,
              ),
            ),
          );
          await qaSettle(t);
          final root = Navigator.of(t.element(find.byType(HomeShell)));
          unawaitedPush(String id) => root.pushNamed(
            AppRoutes.profile,
            arguments: ProfileArgs(handle: id),
          );
          unawaitedPush('focus');
          await qaSettle(t);
          expect(find.byType(XProfilePage), findsOneWidget);
          expect(_mark('focus', CampusVerifiedRole.teacher), findsNothing);
          final oldProfile = t.element(find.byType(XProfilePage));
          directory.updateFromVerifiedServer(
            viewerId: ForumStore.meId,
            roles: {
              'focus': CampusVerifiedRole.teacher,
              'orbit': CampusVerifiedRole.schoolLeader,
              'read': CampusVerifiedRole.student,
            },
          );
          await qaSettle(t);
          final teacher = _profileMark('focus', CampusVerifiedRole.teacher);
          expect(teacher, findsOneWidget);
          expect(t.getSemantics(teacher).label, '已核验教师');
          expect(find.text('教师'), findsOneWidget);
          expect(
            identical(oldProfile, t.element(find.byType(XProfilePage))),
            isTrue,
          );
          final label = dark ? 'dark-narrow' : 'light';
          await advancedShot(
            t,
            screen,
            name: '$label-identity-teacher-profile',
          );
          root.pop();
          await qaSettle(t);
          unawaitedPush('orbit');
          await qaSettle(t);
          final leader = _profileMark('orbit', CampusVerifiedRole.schoolLeader);
          expect(leader, findsOneWidget);
          expect(t.getSemantics(leader).label, '已核验校领导');
          expect(find.text('校领导'), findsOneWidget);
          await advancedShot(t, screen, name: '$label-identity-leader-profile');
          directory.updateFromVerifiedServer(
            viewerId: 'different-account',
            roles: {'orbit': CampusVerifiedRole.schoolLeader},
          );
          await qaSettle(t);
          expect(leader, findsNothing);
          expect(_mark('orbit', CampusVerifiedRole.schoolLeader), findsNothing);
          directory.updateFromVerifiedServer(
            viewerId: ForumStore.meId,
            roles: {'orbit': CampusVerifiedRole.schoolLeader},
          );
          await qaSettle(t);
          expect(leader, findsOneWidget);
          directory.clear();
          await qaSettle(t);
          expect(leader, findsNothing);
          expect(_mark('orbit', CampusVerifiedRole.schoolLeader), findsNothing);
          expect(find.byType(XProfilePage), findsOneWidget);
          expect(s.campusSession.memberId, ForumStore.meId);
          root.pop();
          await qaSettle(t);
          if (!dark) {
            directory.updateFromVerifiedServer(
              viewerId: ForumStore.meId,
              roles: {'focus': CampusVerifiedRole.teacher},
            );
            root.pushNamed(AppRoutes.search);
            await qaSettle(t);
            final field = find
                .byKey(const Key('search-live-field'))
                .hitTestable()
                .first;
            await t.tap(field);
            await qaSettle(t);
            final editor = find
                .descendant(
                  of: find.byKey(const Key('search-editor')),
                  matching: find.byType(TextField),
                )
                .hitTestable();
            await t.enterText(editor, '光影社');
            await t.testTextInput.receiveAction(TextInputAction.search);
            await qaSettle(t);
            await t.tap(find.text('用户').hitTestable().first);
            await qaSettle(t);
            expect(_mark('focus', CampusVerifiedRole.teacher), findsOneWidget);
            await advancedShot(t, screen, name: 'light-identity-search');
            directory.clear();
            await qaSettle(t);
            expect(_mark('focus', CampusVerifiedRole.teacher), findsNothing);
          }
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          directory.dispose();
          appearance.dispose();
          s.dispose();
        } finally {
          semantics.dispose();
        }
      },
    );
  }
}

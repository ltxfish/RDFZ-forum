// Final integrated routes, real gestures and synthetic local test data only.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/usage/usage_health.dart';
import 'package:tweaxy/usage/usage_health_page.dart';
import 'advanced_test_support.dart';

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'combined real Drawer and profile private routes, exterior settings and usage ${narrow ? '320/200%' : 'ordinary'}',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        final semantics = t.ensureSemantics();
        try {
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          const forum = MethodChannel('campus.local');
          const private = MethodChannel('campus.direct_messages');
          final records = <String, String>{};
          messenger.setMockMethodCallHandler(
            forum,
            (call) async => call.method == 'read' ? '{}' : null,
          );
          messenger.setMockMethodCallHandler(private, (call) async {
            final args = Map<Object?, Object?>.from(call.arguments as Map);
            final id = args['account'] as String;
            expect(id, ForumStore.meId);
            if (call.method == 'read') return records[id];
            expect(call.method, 'write');
            records[id] = args['json'] as String;
            return null;
          });
          addTearDown(() {
            messenger.setMockMethodCallHandler(forum, null);
            messenger.setMockMethodCallHandler(private, null);
          });
          final store = ForumStore();
          final appearance = AppearanceController.memory(initialDark: narrow);
          final usage = UsageHealthController(
            persistence: MemoryUsageHealthPersistence(),
          );
          final screen = GlobalKey();
          await t.runAsync(store.load);
          await t.pumpWidget(
            RepaintBoundary(
              key: screen,
              child: ForumApp(
                store: store,
                appearance: appearance,
                usageHealth: usage,
              ),
            ),
          );
          await qaSettle(t);
          final root = t.element(find.byType(HomeShell));
          final nav = Navigator.of(root);
          final menu = find.byTooltip('打开个人菜单').hitTestable().first;
          expect(menu, findsOneWidget);
          await t.tap(menu);
          await qaSettle(t);
          final drawer = find.byType(Drawer);
          expect(drawer, findsOneWidget);
          final msgRow = find.descendant(of: drawer, matching: find.text('私聊'));
          if (msgRow.hitTestable().evaluate().isEmpty) {
            final scroll = find
                .descendant(of: drawer, matching: find.byType(Scrollable))
                .first;
            await t.dragUntilVisible(
              msgRow,
              scroll,
              const Offset(0, -100),
              maxIteration: 8,
            );
            await qaSettle(t);
          }
          expect(msgRow.hitTestable(), findsOneWidget);
          await t.tap(msgRow.hitTestable());
          await qaSettle(t);
          expect(find.byType(DirectMessagesPage), findsOneWidget);
          expect(drawer.hitTestable(), findsNothing);
          await advancedShot(
            t,
            screen,
            name: '${narrow ? 'narrow' : 'ordinary'}-drawer-actual-private',
          );
          await t.tap(find.byType(BackButton).hitTestable().first);
          await qaSettle(t);
          expect(find.byType(HomeShell), findsOneWidget);
          expect(
            ModalRoute.of(t.element(find.byType(HomeShell)))?.isCurrent,
            isTrue,
          );

          nav.pushNamed(
            AppRoutes.profile,
            arguments: const ProfileArgs(handle: 'orbit'),
          );
          await qaSettle(t);
          final profile = find.byType(XProfilePage);
          expect(profile, findsOneWidget);
          final previous = t.element(profile);
          final message = find
              .byKey(const ValueKey('profile-private-message'))
              .hitTestable();
          expect(message, findsOneWidget);
          expect(t.getSize(message).width, greaterThanOrEqualTo(48));
          expect(t.getSize(message).height, greaterThanOrEqualTo(48));
          final follow = find
              .descendant(
                of: profile,
                matching: find.widgetWithText(TextButton, '关注'),
              )
              .hitTestable();
          if (follow.evaluate().isNotEmpty)
            expect(
              t.getRect(message).overlaps(t.getRect(follow.first)),
              isFalse,
            );
          await advancedShot(
            t,
            screen,
            name: '${narrow ? 'narrow' : 'ordinary'}-profile-private-hit',
          );
          await t.tap(message);
          await qaSettle(t);
          final thread = find.byType(DirectThreadPage);
          expect(thread, findsOneWidget);
          expect(t.widget<DirectThreadPage>(thread).peerId, 'orbit');
          expect(find.textContaining('尚未记录联系请求').hitTestable(), findsOneWidget);
          await advancedShot(
            t,
            screen,
            name: '${narrow ? 'narrow' : 'ordinary'}-profile-actual-private',
          );
          await t.tap(find.byType(BackButton).hitTestable().first);
          await qaSettle(t);
          expect(identical(previous, t.element(profile)), isTrue);
          nav.pop();
          await qaSettle(t);

          nav.pushNamed(AppRoutes.settings);
          await qaSettle(t);
          final custom = find.byKey(const Key('appearance-custom-entry'));
          await t.ensureVisible(custom);
          await qaSettle(t);
          expect(custom.hitTestable(), findsOneWidget);
          await t.tap(custom.hitTestable());
          await qaSettle(t);
          final appearancePage = find.byType(AppearanceSettingsPage);
          expect(appearancePage, findsOneWidget);
          final appearanceRoute = t.element(appearancePage);
          final slate = find.byKey(const ValueKey('appearance-accent-slate'));
          await t.ensureVisible(slate);
          await qaSettle(t);
          expect(slate.hitTestable(), findsOneWidget);
          await t.tap(slate.hitTestable());
          await qaSettle(t);
          final largest = find.byKey(
            const ValueKey('appearance-reading-extraLarge'),
          );
          await t.ensureVisible(largest);
          await qaSettle(t);
          expect(largest.hitTestable(), findsOneWidget);
          await t.tap(largest.hitTestable());
          await qaSettle(t);
          expect(appearance.accent, CampusAccent.slate);
          expect(CampusPalette.of(appearanceRoute).accent, CampusAccent.slate);
          expect(appearance.readingSize, CampusReadingSize.extraLarge);
          if (narrow)
            expect(MediaQuery.textScalerOf(appearanceRoute).scale(16), 32);
          expect(identical(t.element(appearancePage), appearanceRoute), isTrue);
          await advancedShot(
            t,
            screen,
            name: '${narrow ? 'narrow' : 'ordinary'}-actual-custom-appearance',
          );
          final reset = find.byKey(const ValueKey('appearance-reset'));
          await t.ensureVisible(reset);
          await qaSettle(t);
          expect(reset.hitTestable(), findsOneWidget);
          await t.tap(reset.hitTestable());
          await qaSettle(t);
          expect(appearance.accent, CampusAccent.blue);
          expect(appearance.readingSize, CampusReadingSize.standard);
          await t.tap(find.byType(BackButton).hitTestable().first);
          await qaSettle(t);
          final usageEntry = find.text('本机使用提醒');
          await t.ensureVisible(usageEntry);
          await qaSettle(t);
          expect(usageEntry.hitTestable(), findsOneWidget);
          await t.tap(usageEntry.hitTestable());
          await qaSettle(t);
          expect(find.byType(UsageHealthPage), findsOneWidget);
          final budget = find.byKey(const ValueKey('usage-budget-30'));
          await t.ensureVisible(budget);
          await qaSettle(t);
          expect(budget.hitTestable(), findsOneWidget);
          await t.tap(budget.hitTestable());
          await qaSettle(t);
          expect(usage.budgetMinutes, 30);
          await advancedShot(
            t,
            screen,
            name: '${narrow ? 'narrow' : 'ordinary'}-actual-usage',
          );
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          usage.dispose();
          appearance.dispose();
          store.dispose();
        } finally {
          semantics.dispose();
        }
      },
    );
  }
}

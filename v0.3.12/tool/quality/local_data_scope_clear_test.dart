// The real settings route must disclose the scope of destructive local clear.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/usage/usage_health.dart';
import 'advanced_test_support.dart';

void main() {
  testWidgets(
    '320/200 clear explains independent private records, cancel preserves and confirm clears only forum/usage',
    (t) async {
      advancedViewport(t, narrow: true, reduced: true);
      await advancedCjk(t);
      final bus =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const forum = MethodChannel('campus.local');
      const private = MethodChannel('campus.direct_messages');
      int privateCalls = 0;
      bus.setMockMethodCallHandler(
        forum,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      bus.setMockMethodCallHandler(private, (call) async {
        privateCalls++;
        return null;
      });
      addTearDown(() {
        bus.setMockMethodCallHandler(forum, null);
        bus.setMockMethodCallHandler(private, null);
      });
      final s = ForumStore();
      final a = AppearanceController.memory();
      final health = UsageHealthController(
        persistence: MemoryUsageHealthPersistence(),
      );
      await t.runAsync(s.load);
      s.toggleFollow('focus');
      await t.pump();
      await t.pumpWidget(
        ForumApp(store: s, appearance: a, usageHealth: health),
      );
      await qaSettle(t);
      await health.setBudget(30);
      await qaSettle(t);
      expect(health.budgetMinutes, 30);
      expect(s.following.contains('focus'), isTrue);
      final nav = Navigator.of(t.element(find.byType(HomeShell)));
      nav.pushNamed(AppRoutes.settings);
      await qaSettle(t);
      Future<void> openConfirmation() async {
        final item = find.text('清除本机数据');
        if (item.evaluate().isEmpty) {
          // The real destructive command lives in its separate bottom
          // group. Scroll the actual Settings rather than assuming all
          // rows fit or are eagerly built at 320/200.
          await t.scrollUntilVisible(
            item,
            160,
            scrollable: find
                .descendant(
                  of: find.byType(SettingsPrivacyPage),
                  matching: find.byType(Scrollable),
                )
                .first,
            maxScrolls: 30,
          );
        }
        await t.ensureVisible(item);
        await qaSettle(t);
        expect(item.hitTestable(), findsOneWidget);
        await t.tap(item.hitTestable());
        await qaSettle(t);
        final text = find.text(
          '将清除本机个人资料（含头像和名片封面）、帖子、回复、社群、关注及使用记录，无法恢复。私聊记录不在此次范围，请在私聊页单独清除。',
        );
        expect(text, findsOneWidget);
        expect(t.getRect(text).width, greaterThan(0));
        expect(t.getRect(text).height, greaterThan(0));
        expect(t.takeException(), isNull);
      }

      final dialog = find.byType(Dialog);
      Future<void> pressDialog(String label) async {
        final command = find.descendant(of: dialog, matching: find.text(label));
        expect(command, findsOneWidget);
        final scroll = find
            .descendant(of: dialog, matching: find.byType(Scrollable))
            .first;
        // Its long, real safety explanation can place either button below
        // the viewport at 200%. Reach the actual button through the actual
        // dialog's scroll rather than tapping a hidden control.
        for (
          int i = 0;
          i < 12 && command.hitTestable().evaluate().isEmpty;
          i++
        ) {
          await t.drag(scroll, const Offset(0, -120));
          await qaSettle(t);
        }
        await t.ensureVisible(command);
        await qaSettle(t);
        expect(command.hitTestable(), findsOneWidget);
        await t.tap(command.hitTestable());
        await qaSettle(t);
      }

      await openConfirmation();
      await pressDialog('取消');
      expect(health.budgetMinutes, 30);
      expect(s.following.contains('focus'), isTrue);
      expect(privateCalls, 0);
      await openConfirmation();
      await pressDialog('清除');
      expect(health.budgetMinutes, 0);
      expect(health.hasPendingTimer, isFalse);
      expect(s.following.contains('focus'), isFalse);
      expect(privateCalls, 0);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(find.text('本机论坛及使用记录已清除'), findsOneWidget);
      expect(
        find.byKey(const Key('nav-compose')).hitTestable().first,
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      health.dispose();
      a.dispose();
      s.dispose();
    },
  );
}

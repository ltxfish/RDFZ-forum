// ignore_for_file: invalid_use_of_visible_for_testing_member
// Actual ForumApp route integration, no real identity or backend. Controlled
// elapsed clock and in-memory storage keep timing deterministic; real widgets,
// Pointer/tap, editor element, lifecycle, and application navigation asserted.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/usage/usage_health.dart';
import 'package:tweaxy/usage/usage_health_page.dart';
import 'advanced_test_support.dart';
import 'qa_navigation.dart';

Finder button(String name) => find
    .byWidgetPredicate(
      (w) =>
          w is Semantics &&
          w.properties.button == true &&
          w.properties.label == name,
    )
    .hitTestable();

void main() {
  testWidgets(
    'actual existing Forum More→Settings→usage opt-in→composer; foreground threshold leaves native editor and posting controls reachable',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final channel = const MethodChannel('usage.integration.forum');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel);
      await t.runAsync(store.load);
      final appearance = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      );
      DateTime wall = DateTime(2030, 1, 2, 10);
      Duration elapsed = Duration.zero;
      void advance(Duration value) {
        wall = wall.add(value);
        elapsed += value;
      }

      final persistence = MemoryUsageHealthPersistence();
      final usage = UsageHealthController(
        persistence: persistence,
        wallNow: () => wall,
        elapsed: () => elapsed,
      );
      final root = GlobalKey();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: ForumApp(
            store: store,
            appearance: appearance,
            usageHealth: usage,
          ),
        ),
      );
      await qaSettle(t);
      try {
        expect(usage.ready, true);
        expect(usage.enabled, false);
        await t.tap(button('我的'));
        await qaSettle(t);
        await t.tap(button('更多').first);
        await qaSettle(t);
        expect(find.byType(SettingsPrivacyPage), findsOneWidget);
        final usageLink = find.text('本机使用提醒').hitTestable();
        expect(usageLink, findsOneWidget);
        await t.tap(usageLink);
        await qaSettle(t);
        expect(find.byType(UsageHealthPage), findsOneWidget);
        expect(
          t.widget<Text>(find.byKey(const Key('usage-today'))).data,
          '未开启',
        );
        await advancedShot(t, root, name: 'usage-settings-off');
        await t.tap(
          find.byKey(const ValueKey('usage-budget-30')).hitTestable(),
        );
        await qaSettle(t);
        expect(usage.enabled, true);
        expect(usage.budgetMinutes, 30);
        await advancedShot(t, root, name: 'usage-settings-30min');
        await t.pageBack();
        await qaSettle(t);
        await t.pageBack();
        await qaSettle(t);
        await t.tap(button('首页'));
        await qaSettle(t);
        await qaChooseChannel(t, '本班级');
        await t.tap(qaComposeControl());
        await qaSettle(t);
        final compose = find.byType(ComposeScreen);
        expect(compose, findsOneWidget);
        final field = find
            .descendant(of: compose, matching: find.byType(TextField))
            .last;
        await t.enterText(field, '本机提醒期间保留的发布草稿');
        await t.pump();
        final editable = find
            .descendant(of: compose, matching: find.byType(EditableText))
            .last;
        final previousEditor = t.element(editable);
        final previousController = t.widget<EditableText>(editable).controller;
        final nav = Navigator.of(t.element(compose));
        advance(const Duration(minutes: 30));
        await t.pump(const Duration(minutes: 1));
        expect(find.byKey(const Key('usage-reminder')), findsOneWidget);
        expect(t.element(editable), same(previousEditor));
        expect(
          t.widget<EditableText>(editable).controller,
          same(previousController),
        );
        expect(previousController.text, '本机提醒期间保留的发布草稿');
        expect(Navigator.of(t.element(compose)), same(nav));
        final dismiss = find
            .byKey(const Key('usage-reminder-dismiss'))
            .hitTestable();
        expect(dismiss, findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                w.properties.label == '关闭休息提醒' &&
                w.properties.button == true &&
                w.properties.onTap != null,
          ),
          findsOneWidget,
        );
        expect(t.getSize(dismiss).height, greaterThanOrEqualTo(48));
        await advancedShot(t, root, name: 'usage-real-draft-reminder');
        await t.tap(dismiss);
        await t.pump();
        expect(find.byKey(const Key('usage-reminder')), findsNothing);
        expect(t.element(editable), same(previousEditor));
        expect(previousController.text, '本机提醒期间保留的发布草稿');
        // OS lifecycle, not a synthetic timer pretending to represent foreground.
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump();
        expect(usage.hasPendingTimer, false);
        final accounted = usage.today;
        advance(const Duration(minutes: 12));
        await t.pump(const Duration(minutes: 12));
        expect(usage.today, accounted);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pump();
        expect(usage.hasPendingTimer, true);
        expect(t.takeException(), isNull);
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        usage.dispose();
        appearance.dispose();
        store.dispose();
      }
    },
  );
}

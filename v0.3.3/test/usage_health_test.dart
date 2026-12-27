import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/usage/usage_health.dart';
import 'package:tweaxy/usage/usage_health_page.dart';

class _Clock {
  _Clock(this.wall);
  DateTime wall;
  Duration elapsed = Duration.zero;
  void advance(Duration real, {Duration? wallChange}) {
    elapsed += real;
    wall = wall.add(wallChange ?? real);
  }

  UsageHealthController controller(UsageHealthPersistence storage) =>
      UsageHealthController(
        persistence: storage,
        wallNow: () => wall,
        elapsed: () => elapsed,
      );
}

class _Storage implements UsageHealthPersistence {
  String? saved;
  bool failRead = false, failWrite = false;
  final writes = <String>[];
  @override
  Future<String?> read() async {
    if (failRead) throw StateError('actual fixture read refusal');
    return saved;
  }

  @override
  Future<void> write(String value) async {
    writes.add(value);
    if (failWrite) throw StateError('actual fixture write refusal');
    saved = value;
  }
}

void main() {
  testWidgets(
    'opt-in monotonic elapsed, precise midnight, background nothing',
    (t) async {
      final clock = _Clock(DateTime(2030, 1, 2, 23, 59));
      final storage = _Storage();
      final c = clock.controller(storage);
      c.setForeground(true);
      await c.load();
      expect(c.enabled, false);
      expect(c.hasPendingTimer, false);
      clock.advance(const Duration(minutes: 1));
      await t.pump(const Duration(minutes: 1));
      expect(c.today, Duration.zero);
      expect(storage.writes, isEmpty);
      clock.wall = DateTime(2030, 1, 2, 23, 59);
      expect(await c.setBudget(30), true);
      expect(c.hasPendingTimer, true);
      clock.advance(const Duration(seconds: 90));
      await t.pump(const Duration(minutes: 1));
      expect(c.today, const Duration(seconds: 30));
      c.setForeground(false);
      expect(c.hasPendingTimer, false);
      await c.checkpointForTest();
      final writes = storage.writes.length;
      clock.advance(const Duration(minutes: 10));
      await t.pump(const Duration(minutes: 10));
      expect(c.today, const Duration(seconds: 30));
      expect(storage.writes.length, writes);
      c.setForeground(true);
      clock.advance(const Duration(seconds: 25));
      expect(await c.checkpointForTest(), true);
      expect(c.today, const Duration(seconds: 55));
      c.setForeground(false);
      expect(await c.clear(), true);
      expect(c.enabled, false);
      expect(c.today, Duration.zero);
      expect(jsonDecode(storage.saved!)['day'], '');
      expect(c.hasPendingTimer, false);
      c.dispose();
    },
  );

  testWidgets(
    'one real reminder per target/day; dismiss, background and restart no replay',
    (t) async {
      final clock = _Clock(DateTime(2030, 1, 2, 10));
      final storage = _Storage()
        ..saved = const UsageHealthRecord(
          day: '2030-01-02',
          foregroundMs: 1799000,
          budgetMinutes: 30,
        ).toJson();
      final c = clock.controller(storage);
      c.setForeground(true);
      await c.load();
      expect(c.reminderVisible, false);
      clock.advance(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(c.reminderVisible, true);
      expect(c.today, const Duration(minutes: 30));
      c.dismissReminder();
      expect(c.reminderVisible, false);
      c.setForeground(false);
      await c.checkpointForTest();
      clock.advance(const Duration(hours: 3));
      await t.pump(const Duration(hours: 3));
      expect(c.hasPendingTimer, false);
      expect(c.today, const Duration(minutes: 30));
      c.dispose();
      final second = clock.controller(storage);
      second.setForeground(true);
      await second.load();
      expect(second.reminderVisible, false);
      await second.setBudget(60);
      expect(second.reminderVisible, false);
      clock.advance(const Duration(minutes: 30));
      await t.pump(const Duration(minutes: 1));
      expect(second.reminderVisible, true);
      second.dispose();
    },
  );

  testWidgets('manual wall clock changes never inflate stopwatch time', (
    t,
  ) async {
    final clock = _Clock(DateTime(2030, 1, 2, 10));
    final c = clock.controller(_Storage());
    c.setForeground(true);
    await c.load();
    await c.setBudget(30);
    clock.advance(
      const Duration(seconds: 20),
      wallChange: const Duration(hours: 5),
    );
    await c.checkpointForTest();
    expect(c.today, const Duration(seconds: 20));
    clock.advance(
      const Duration(seconds: 25),
      wallChange: const Duration(days: 3),
    );
    await c.checkpointForTest();
    expect(c.today, const Duration(seconds: 25));
    expect(c.reminderVisible, false);
    c.dispose();
  });

  testWidgets(
    'real failed read/write visible, explicit reset and retry recover',
    (t) async {
      final clock = _Clock(DateTime(2030, 1, 2, 10));
      final storage = _Storage()..failRead = true;
      final c = clock.controller(storage);
      c.setForeground(true);
      await c.load();
      expect(c.ready, false);
      expect(c.readError, true);
      expect(c.hasPendingTimer, false);
      expect(storage.writes, isEmpty);
      storage.failRead = false;
      await c.load();
      expect(c.ready, true);
      storage.failWrite = true;
      expect(await c.setBudget(30), false);
      expect(c.writeError, true);
      expect(c.enabled, true);
      storage.failWrite = false;
      expect(await c.retrySave(), true);
      expect(c.writeError, false);
      final fields = (jsonDecode(storage.saved!) as Map).keys.toSet();
      expect(fields, {
        'schema',
        'day',
        'foregroundMs',
        'budgetMinutes',
        'notified',
      });
      c.dispose();
      final broken = _Storage()..saved = '{bad';
      final repair = clock.controller(broken);
      await repair.load();
      expect(repair.readError, true);
      expect(await repair.clear(), true);
      expect(repair.ready, true);
      expect(repair.enabled, false);
      repair.dispose();
    },
  );

  testWidgets(
    'native channel encodes only bounded aggregate and honest failures',
    (t) async {
      const channel = MethodChannel('campus.usage.health');
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'read') return null;
        if (call.method == 'write') {
          expect((jsonDecode(call.arguments as String) as Map).keys.toSet(), {
            'schema',
            'day',
            'foregroundMs',
            'budgetMinutes',
            'notified',
          });
          throw PlatformException(code: 'usage_save_failed');
        }
        throw MissingPluginException();
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final c = _Clock(
        DateTime(2030, 1, 2),
      ).controller(const NativeUsageHealthPersistence());
      await c.load();
      expect(await c.setBudget(30), false);
      expect(c.writeError, true);
      expect(calls.map((m) => m.method), ['read', 'write']);
      c.dispose();
    },
  );

  testWidgets(
    '320dp 200% actual settings and reminder preserve editor and lifecycle',
    (t) async {
      t.view.physicalSize = const Size(320, 620);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final clock = _Clock(DateTime(2030, 1, 2, 10));
      final storage = _Storage();
      final c = clock.controller(storage);
      final editor = TextEditingController(text: '原生输入草稿');
      final focus = FocusNode();
      const editorKey = Key('usage-draft');
      final Widget app = UsageHealthLifecycle(
        controller: c,
        child: MaterialApp(
          theme: buildXTheme(brightness: Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: UsageHealthReminderHost(controller: c, child: child!),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  TextButton(
                    key: const Key('usage-settings'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => UsageHealthPage(controller: c),
                      ),
                    ),
                    child: const Text('打开本机使用提醒'),
                  ),
                  TextField(
                    key: editorKey,
                    controller: editor,
                    focusNode: focus,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(app);
      await t.pump();
      expect(c.ready, true);
      expect(c.hasPendingTimer, false);
      await t.tap(find.byKey(const Key('usage-settings')));
      await t.pumpAndSettle();
      expect(t.widget<Text>(find.byKey(const Key('usage-today'))).data, '未开启');
      final option = find.byKey(const ValueKey('usage-budget-30'));
      await t.ensureVisible(option);
      await t.pump();
      expect(t.getSize(option).height, greaterThanOrEqualTo(48));
      await t.tap(option);
      await t.pump();
      expect(c.budgetMinutes, 30);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.byKey(editorKey));
      await t.pump();
      expect(focus.hasFocus, true);
      final existingEditable = t.element(find.byType(EditableText));
      clock.advance(const Duration(minutes: 30));
      await t.pump(const Duration(minutes: 1));
      expect(find.byKey(const Key('usage-reminder')), findsOneWidget);
      final dismiss = find.byKey(const Key('usage-reminder-dismiss'));
      expect(t.getSize(dismiss).height, greaterThanOrEqualTo(48));
      expect(t.element(find.byType(EditableText)), same(existingEditable));
      expect(editor.text, '原生输入草稿');
      expect(focus.hasFocus, true);
      await t.tap(dismiss);
      await t.pump();
      expect(find.byKey(const Key('usage-reminder')), findsNothing);
      expect(t.element(find.byType(EditableText)), same(existingEditable));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(c.hasPendingTimer, false);
      final accounted = c.today;
      clock.advance(const Duration(minutes: 15));
      await t.pump(const Duration(minutes: 15));
      expect(c.today, accounted);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(c.hasPendingTimer, true);
      // Actual settings clear control; cancel is reversible, then confirmed
      // disable removes the aggregate and all future tracking.
      await t.tap(find.byKey(const Key('usage-settings')));
      await t.pumpAndSettle();
      final off = find.byKey(const ValueKey('usage-budget-0'));
      await t.ensureVisible(off);
      await t.pump();
      await t.tap(off.hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text('取消').hitTestable());
      await t.pumpAndSettle();
      expect(c.enabled, true);
      await t.tap(off.hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text('清除').hitTestable());
      await t.pumpAndSettle();
      expect(c.enabled, false);
      expect(c.today, Duration.zero);
      expect(c.hasPendingTimer, false);
      expect(jsonDecode(storage.saved!)['foregroundMs'], 0);
      // The option click had scrolled the 320/200 ListView; return to its
      // actual heading by a normal user drag, not a fabricated route or label.
      final scroll = find
          .descendant(
            of: find.byType(UsageHealthPage),
            matching: find.byType(Scrollable),
          )
          .hitTestable();
      expect(scroll, findsOneWidget);
      for (
        var i = 0;
        i < 4 &&
            find
                .byKey(const Key('usage-today'))
                .hitTestable()
                .evaluate()
                .isEmpty;
        i++
      ) {
        await t.drag(scroll, const Offset(0, 300));
        await t.pumpAndSettle();
      }
      final actualToday = find.byKey(const Key('usage-today')).hitTestable();
      expect(actualToday, findsOneWidget);
      expect(t.widget<Text>(actualToday).data, '未开启');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      c.dispose();
      editor.dispose();
      focus.dispose();
    },
  );
}

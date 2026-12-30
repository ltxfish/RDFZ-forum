import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/theme/x_theme.dart';

void main() {
  testWidgets('record paintChild calls during six tab switches at 120 Hz', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(396, 880);
    t.view.display.refreshRate = 120;
    addTearDown(t.view.reset);
    addTearDown(t.view.display.resetRefreshRate);
    const channel = MethodChannel('plus24.tabProbe');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? '{}' : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final store = ForumStore(channel: channel);
    await store.load();
    await t.pumpWidget(
      ForumScope(
        store: store,
        child: MaterialApp(theme: buildXTheme(), home: const HomeShell()),
      ),
    );
    await t.pumpAndSettle();
    final state = t.state<HomeShellState>(find.byType(HomeShell));
    for (final index in [1, 2, 3, 0, 3, 1]) {
      var calls = 0;
      var direct = 0;
      final saved = debugOnProfilePaint;
      debugOnProfilePaint = (child) {
        calls++;
        if (!child.isRepaintBoundary) direct++;
        saved?.call(child);
      };
      try {
        state.select(index);
        await t.pump();
        final first = (calls, direct);
        calls = direct = 0;
        for (int i = 0; i < 29; i++) {
          await t.pump(const Duration(microseconds: 8333));
        }
        expect(state.index, index);
        debugPrint('TAB $index firstFrame=$first next29=($calls, $direct)');
      } finally {
        debugOnProfilePaint = saved;
      }
      await t.pumpAndSettle();
    }
    await t.pumpWidget(const SizedBox.shrink());
    expect(t.takeException(), isNull);
  });
}

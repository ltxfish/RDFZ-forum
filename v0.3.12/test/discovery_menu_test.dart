import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/search_profile/sp_common.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/discovery_menu.dart';
import '../tool/quality/advanced_test_support.dart';

final _button = find.byTooltip('更多选项 · 校园摄影').hitTestable();
final _clip = find.byKey(const ValueKey('discovery-menu-clip'));

Rect _bounds(WidgetTester t) {
  final widget = t.widget<ClipRRect>(_clip);
  return widget.clipper!
      .getClip(t.getSize(_clip))
      .outerRect
      .shift(t.getTopLeft(_clip));
}

Future<GlobalKey> _load(
  WidgetTester t, {
  bool bottom = false,
  bool narrow = false,
  bool reduced = false,
  MotionStyle mode = MotionStyle.vivid,
  Brightness brightness = Brightness.dark,
  ValueChanged<DiscoveryAction>? selected,
}) async {
  advancedViewport(t, narrow: narrow, reduced: reduced);
  final key = GlobalKey();
  final prefs = AppearanceController.memory()..setMotion(mode);
  addTearDown(prefs.dispose);
  await t.pumpWidget(
    RepaintBoundary(
      key: key,
      child: AppearanceScope(
        controller: prefs,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildXTheme(brightness: brightness),
          home: Scaffold(
            backgroundColor: brightness == Brightness.light
                ? Colors.white
                : Colors.black,
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Align(
                  alignment: bottom
                      ? Alignment.bottomRight
                      : Alignment.topRight,
                  child: DiscoveryMenuButton(
                    title: '校园摄影',
                    onSelected: selected ?? (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return key;
}

void main() {
  testWidgets(
    'reveal starts at the exact dots and folds back on a partial Android Back',
    (t) async {
      await _load(t);
      final center = t.getCenter(_button);
      await t.tap(_button);
      await t.pump();
      expect((_bounds(t).center - center).distance, lessThan(.1));
      final layout = t.getSize(_clip);
      var width = 20.0;
      for (int i = 0; i < 11; i++) {
        await t.pump(const Duration(microseconds: 8333));
        expect(t.getSize(_clip), layout);
        expect(_bounds(t).width, greaterThan(width));
        width = _bounds(t).width;
      }
      final before = _bounds(t);
      await t.binding.handlePopRoute();
      await t.pump();
      expect(_bounds(t), before);
      await t.pump(const Duration(milliseconds: 30));
      expect(_bounds(t).width, lessThan(width));
      expect(
        (_bounds(t).center - center).distance,
        lessThan((before.center - center).distance),
      );
      await t.pumpAndSettle();
      expect(_clip, findsNothing);
      expect(_button, findsOneWidget);
    },
  );

  testWidgets(
    'shadow darkens the pixels just outside the panel and clears on dismissal',
    (t) async {
      final key = await _load(t, brightness: Brightness.light);
      await t.tap(_button);
      await t.pumpAndSettle();
      final rect = _bounds(t);
      final shot = await advancedShot(t, key);
      final near = rect.bottomCenter + const Offset(0, 5);
      final far = rect.bottomCenter + const Offset(0, 70);
      expect(shot.lumaOf(near), lessThan(shot.lumaOf(far) - .02));
      await t.tapAt(far);
      await t.pumpAndSettle();
      expect(_clip, findsNothing);
      final clear = await advancedShot(t, key);
      expect(clear.lumaOf(near), closeTo(clear.lumaOf(far), .003));
    },
  );

  testWidgets(
    'bottom edge opens upward on 320dp with double-size type, selection fires once immediately while close continues',
    (t) async {
      final log = <DiscoveryAction>[];
      await _load(t, bottom: true, narrow: true, selected: log.add);
      final dot = t.getCenter(_button);
      await t.tap(_button);
      await t.pumpAndSettle();
      final rect = _bounds(t);
      expect(rect.bottom, lessThan(dot.dy));
      expect(rect.left, greaterThanOrEqualTo(11));
      expect(rect.right, lessThanOrEqualTo(309));
      expect(rect.top, greaterThan(24));
      expect(find.text('搜索相关帖子').hitTestable(), findsOneWidget);
      await t.tap(find.text('复制名称'));
      await t.pump();
      expect(log, [
        DiscoveryAction.copy,
      ], reason: 'visible action is not delayed by the exit animation');
      await t.pump(const Duration(milliseconds: 75));
      expect(log, [DiscoveryAction.copy]);
      expect(_bounds(t).height, lessThan(rect.height));
      await t.pumpAndSettle();
      expect(log, [DiscoveryAction.copy]);
      expect(_clip, findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'real community menu copies its own name, row tap stays independent',
    (t) async {
      advancedViewport(t);
      final copied = <String>[];
      final m =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData')
          copied.add(call.arguments['text'] as String);
        return null;
      });
      addTearDown(
        () => m.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      var opens = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(),
          home: XSearchPage(
            posts: const [],
            groups: const [SpGroup(name: '校园摄影')],
            onGroupTap: (_) => opens++,
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(_button.first);
      await t.pumpAndSettle();
      await t.tap(find.text('复制名称'));
      await t.pumpAndSettle();
      expect(copied, ['校园摄影']);
      expect(opens, 0);
      await t.tap(find.text('校园摄影').hitTestable().first);
      await t.pumpAndSettle();
      expect(opens, 1);
    },
  );

  for (final mode in MotionStyle.values) {
    testWidgets('motion settings and repeated outside dismissals $mode', (
      t,
    ) async {
      final log = <DiscoveryAction>[];
      final reduce = mode == MotionStyle.vivid;
      await _load(t, mode: mode, reduced: reduce, selected: log.add);
      for (int i = 0; i < 3; i++) {
        await t.tap(_button);
        await t.pump();
        if (mode == MotionStyle.quick) {
          await t.pump(const Duration(milliseconds: 32));
          expect(_bounds(t).width, lessThan(185));
        } else {
          expect(_bounds(t).width, closeTo(186, .1));
        }
        await t.pumpAndSettle();
        await t.tapAt(const Offset(40, 410));
        await t.pumpAndSettle();
        expect(_clip, findsNothing);
      }
      expect(log, isEmpty);
    });
  }
}

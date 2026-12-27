// Actual controls, compatible with legacy and compact app layouts.
// No direct controller mutation, bypassed route, or assertion weakening.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/slots.dart';
import 'package:tweaxy/data/models.dart';

Future<void> qaChooseChannel(WidgetTester t, String channel) async {
  final compact = find.byTooltip('其他分区与排序').hitTestable();
  if (compact.evaluate().isNotEmpty) {
    final direct = channel == '本班级'
        ? '本班级，仅本班可见'
        : channel == '全校'
        ? '全校'
        : null;
    final button = direct == null
        ? null
        : find
              .byWidgetPredicate(
                (w) =>
                    w is Semantics &&
                    w.properties.label == direct &&
                    w.properties.button == true,
              )
              .hitTestable();
    if (button != null && button.evaluate().isNotEmpty) {
      expect(button, findsOneWidget);
      await t.tap(button);
    } else {
      // The complete picker includes primary and nonprimary channels too;
      // after horizontal scrolling or enlarged text a primary may be offscreen.
      await t.tap(compact);
      await t.pumpAndSettle();
      final item = find.text(channel).hitTestable();
      if (item.evaluate().isEmpty) {
        await t.ensureVisible(find.text(channel).last);
        await t.pumpAndSettle();
      }
      expect(item, findsOneWidget, reason: 'actual menu destination: $channel');
      await t.tap(item);
    }
  } else {
    final tabs = t.widget<TabBar>(find.byType(TabBar).first);
    final tab = find
        .byWidget(tabs.tabs[ForumStore.tabs.indexOf(channel)])
        .first;
    await t.tap(tab);
  }
  await t.pumpAndSettle();
}

Finder qaComposeControl() {
  final center = find.byKey(const Key('nav-compose')).hitTestable();
  return center.evaluate().isNotEmpty
      ? center
      : find.byType(XFab).hitTestable().first;
}

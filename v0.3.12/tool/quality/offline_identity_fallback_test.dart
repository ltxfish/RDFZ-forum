// Actual compatibility widget renders for supported paths not normally used
// by ForumApp (it supplies avatar + shared PostTile). Synthetic IDs only.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/search_profile/sp_common.dart';
import 'package:tweaxy/search_profile/sp_post_tile.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

void main() {
  testWidgets(
    'standalone avatar-less account and fallback post use monochrome human ID only',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final root = GlobalKey();
      for (final dark in [false, true]) {
        final theme = buildXTheme(
          brightness: dark ? Brightness.dark : Brightness.light,
        );
        final expected = dark ? Colors.white : Colors.black;
        final prefix = dark ? 'dark' : 'light';
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: MaterialApp(
              key: ValueKey('settings-$prefix'),
              theme: theme,
              home: SettingsPrivacyPage(
                handle: 'fixture_id',
                onClearLocalData: () async => true,
              ),
            ),
          ),
        );
        await qaSettle(t);
        final account = find.text('@fixture_id').hitTestable();
        expect(account, findsOneWidget);
        expect(t.widget<Text>(account).style!.color, expected);
        await advancedShot(t, root, name: 'fallback-$prefix-account');
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: MaterialApp(
              key: ValueKey('post-$prefix'),
              theme: theme,
              home: const Scaffold(
                body: SpPostTile(
                  post: SpPost(
                    id: 'fixture',
                    author: '演示身份',
                    handle: 'fixture_id',
                    text: '真实兼容组件演示。',
                    timeLabel: '12分钟',
                  ),
                ),
              ),
            ),
          ),
        );
        await qaSettle(t);
        expect(t.widget<Text>(find.text('演示身份')).style!.color, expected);
        final meta = find.byWidgetPredicate(
          (w) =>
              w is Text && w.textSpan?.toPlainText() == ' @fixture_id · 12分钟',
        );
        expect(meta, findsOneWidget);
        final text = t.widget<Text>(meta);
        final spans = (text.textSpan as TextSpan).children!;
        expect((spans.first as TextSpan).style!.color, expected);
        expect((spans.last as TextSpan).style, isNull);
        expect(
          text.style!.color,
          CampusPalette.of(t.element(meta)).secondaryText,
        );
        await advancedShot(t, root, name: 'fallback-$prefix-post');
      }
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      expect(t.takeException(), isNull);
    },
  );
}

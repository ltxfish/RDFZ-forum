import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/x_bottom_nav.dart';

void main() {
  testWidgets('primary campus channels retain every real destination', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    addTearDown(t.view.reset);
    TabController? current;
    int manage = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: buildXTheme(brightness: Brightness.light),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: DefaultTabController(
              length: 6,
              initialIndex: 2,
              child: Builder(
                builder: (context) {
                  current = DefaultTabController.of(context);
                  return Scaffold(
                    appBar: XHomeTabBar(
                      compactChannels: true,
                      onAddTap: () => manage++,
                    ),
                    body: const SizedBox(),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('本班'), findsOneWidget);
    expect(current!.index, 2);
    await t.tap(find.text('全校'));
    await t.pumpAndSettle();
    expect(current!.index, 3);
    await t.tap(find.byTooltip('其他分区与排序'));
    await t.pumpAndSettle();
    expect(find.text('为你推荐'), findsOneWidget);
    expect(find.text('正在关注'), findsOneWidget);
    expect(find.text('校园'), findsOneWidget);
    expect(find.text('社团'), findsOneWidget);
    await t.tap(find.text('校园'));
    await t.pumpAndSettle();
    expect(current!.index, 4);
    await t.tap(find.byTooltip('其他分区与排序'));
    await t.pumpAndSettle();
    await t.tap(find.text('管理分区'));
    await t.pumpAndSettle();
    expect(manage, 1);
    expect(t.takeException(), isNull);
  });

  testWidgets('compose is an action, not a new nav destination', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    addTearDown(t.view.reset);
    var opened = 0, index = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: buildXTheme(),
        home: Scaffold(
          bottomNavigationBar: XBottomNav(
            currentIndex: 0,
            onTap: (i) => index = i,
            onCompose: () => opened++,
          ),
        ),
      ),
    );
    final compose = find.bySemanticsLabel('发帖');
    expect(compose, findsOneWidget);
    expect(t.getSize(compose).width, greaterThanOrEqualTo(48));
    expect(t.getSize(compose).height, greaterThanOrEqualTo(48));
    await t.tap(compose);
    await t.pumpAndSettle();
    expect(opened, 1);
    expect(index, 0);
    await t.tap(find.bySemanticsLabel('收藏'));
    await t.pumpAndSettle();
    expect(index, 2);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'compact card keeps real allowed primary actions and author status',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 720);
      addTearDown(t.view.reset);
      var more = 0, liked = false;
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(brightness: Brightness.light),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: PostTile(
                    compactActions: true,
                    data: PostTileData(
                      id: 'p',
                      authorName: '很长的校园昵称应该正确处理',
                      handle: 'local',
                      text: '班级交流示例',
                      time: DateTime(2026, 12, 25),
                      likes: 123456,
                      reviewStatus: '待送审 · 仅本机',
                    ),
                    onMore: () => more++,
                    onLike: (v) => liked = v,
                    onBookmark: (_) {},
                    // No reply callback: a restricted discussion must not acquire a tap.
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('待送审 · 仅本机'), findsOneWidget);
      expect(find.bySemanticsLabel('回复'), findsNothing);
      expect(find.bySemanticsLabel('分享'), findsNothing);
      expect(find.bySemanticsLabel('转发'), findsNothing);
      await t.tap(find.bySemanticsLabel('喜欢，123456'));
      await t.pumpAndSettle();
      expect(liked, true);
      await t.tap(find.bySemanticsLabel('更多'));
      expect(more, 1);
      expect(t.takeException(), isNull);
    },
  );
}

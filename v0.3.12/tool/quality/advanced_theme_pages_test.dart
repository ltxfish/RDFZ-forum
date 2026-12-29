// Real app visual and state checks. Screenshots are rasterized by the test
// engine, not mock screens, Android system UI, or measurements of device FPS.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/pages/groups_bookmarks.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'advanced_test_support.dart';

double brightnessAtEdges(AdvancedShot s) {
  var bright = 0, total = 0;
  for (int y = 80; y < s.height - 100; y += 15) {
    for (final x in [4.0, s.width - 5.0]) {
      if (s.lumaOf(Offset(x, y.toDouble())) > .5) bright++;
      total++;
    }
  }
  return bright / total;
}

void main() {
  for (final narrow in [false, true])
    for (final dark in [false, true]) {
      testWidgets(
        'actual six pages: ${dark ? 'dark' : 'light'}, ${narrow ? '320dp/200%' : '396dp/100%'}',
        (t) async {
          advancedViewport(t, narrow: narrow);
          await advancedCjk(t);
          const c = MethodChannel('campus.local');
          final m =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          m.setMockMethodCallHandler(
            c,
            (call) async => call.method == 'read'
                ? '{"schema":1,"saved":["s1"],"replies":[]}'
                : null,
          );
          addTearDown(() => m.setMockMethodCallHandler(c, null));
          final a = AppearanceController.memory(initialDark: dark);
          final s = ForumStore();
          await t.runAsync(s.load);
          expect(s.loadError, isNull);
          final boundary = GlobalKey();
          await t.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: ForumApp(store: s, appearance: a),
            ),
          );
          await qaSettle(t);
          final tag = '${dark ? 'dark' : 'light'}-${narrow ? '320' : '396'}';
          Future<void> shot(String name, Finder root) async {
            expect(root, findsOneWidget);
            final palette = CampusPalette.of(t.element(root));
            expect(palette.isDark, dark);
            for (final surface in [
              palette.background,
              palette.raisedSurface,
              palette.field,
            ]) {
              expect(
                contrastOf(palette.primaryText, surface),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                contrastOf(palette.secondaryText, surface),
                greaterThanOrEqualTo(4.5),
              );
            }
            expect(
              contrastOf(palette.onAccent, palette.accentFill),
              greaterThanOrEqualTo(4.5),
            );
            await t.runAsync(() async {
              for (final e in find.byType(Image).evaluate())
                await precacheImage((e.widget as Image).image, e);
            });
            await t.pump();
            await t.pump();
            final image = await advancedShot(t, boundary, name: '$tag-$name');
            expect(
              brightnessAtEdges(image),
              dark ? lessThan(.25) : greaterThan(.75),
              reason: 'actual page background matches the selected palette',
            );
            expect(t.takeException(), isNull);
          }

          Future<void> tab(String label) async {
            // Restrict to the persistent nav at bottom; a search action elsewhere
            // on the page is not an equivalent navigation path.
            final candidates = qaSemanticButton(label).evaluate().toList();
            expect(candidates, isNotEmpty, reason: 'user can reach $label');
            final f = find
                .byElementPredicate(
                  (e) => identical(
                    e,
                    candidates.reduce((a, b) {
                      final ar = a.renderObject as RenderBox,
                          br = b.renderObject as RenderBox;
                      return ar.localToGlobal(Offset.zero).dy >
                              br.localToGlobal(Offset.zero).dy
                          ? a
                          : b;
                    }),
                  ),
                )
                .hitTestable();
            expect(t.getSize(f).height, greaterThanOrEqualTo(44));
            await t.tap(f);
            await qaSettle(t);
          }

          final home = find.byType(HomeShell);
          expect(find.byType(PostTile).hitTestable(), findsWidgets);
          await shot('01-home', home);
          await tab('搜索');
          await shot('02-search', find.byType(XSearchPage));
          await tab('收藏');
          await shot('03-bookmarks', find.byType(BookmarksView));
          await tab('我的');
          await shot('04-profile', find.byType(XProfilePage));
          await tab('首页');
          final tile = find.byType(PostTile).hitTestable().first;
          final id = t.widget<PostTile>(tile).data.id;
          final nav = Navigator.of(t.element(home));
          unawaited(nav.pushNamed(AppRoutes.post, arguments: PostArgs(id)));
          await qaSettle(t);
          await shot('05-detail', find.byType(PostDetailScreen));
          await nav.maybePop();
          await qaSettle(t);
          expect(find.byType(PostDetailScreen), findsNothing);
          final composeButton = find
              .byKey(const Key('nav-compose'))
              .hitTestable();
          expect(composeButton, findsOneWidget);
          expect(t.getSize(composeButton).height, greaterThanOrEqualTo(44));
          await t.tap(composeButton);
          await qaSettle(t);
          final compose = find.byType(ComposeScreen);
          expect(compose, findsOneWidget);
          await t.enterText(
            find.byType(TextField).last,
            '周五社团分享：一起记录校园里有趣的瞬间。',
          );
          await t.pump();
          t.view.viewInsets = const FakeViewPadding(bottom: 536);
          await qaSettle(t);
          await shot('06-compose-ime', compose);
          final field = find.byType(TextField).last;
          final controller = t.widget<TextField>(field).controller!;
          final previous = controller.value,
              previousElement = t.element(compose);
          // Exercise a real app-wide palette update while editing. The settings
          // button uses a separate anchored reveal test; here state identity matters.
          a.setDark(!dark);
          await qaSettle(t);
          expect(identical(t.element(compose), previousElement), isTrue);
          expect(
            identical(t.widget<TextField>(field).controller, controller),
            isTrue,
          );
          expect(controller.value, previous);
          expect(
            Theme.of(t.element(compose)).brightness,
            dark ? Brightness.light : Brightness.dark,
          );
          t.view.resetViewInsets();
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          a.dispose();
          s.dispose();
        },
      );
    }
}

// Traverses actual controls. Writes optional screenshots, never passes missing pages.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/pages/groups_bookmarks.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'qa_navigation.dart';

Future<void> _fonts(WidgetTester t) async {
  final dir = Platform.environment['CJK_FONT_DIR'];
  if (dir == null) {
    if (Platform.environment.containsKey('RDFZ_SCREEN_DIR'))
      fail('Rendering requires CJK_FONT_DIR');
    return;
  }
  await t.runAsync(() async {
    final reg = File('$dir/NotoSansSC-Regular.otf').readAsBytesSync();
    final bold = File('$dir/NotoSansSC-Bold.otf').readAsBytesSync();
    for (final f in [
      'Roboto',
      'MiSans',
      'Noto Sans CJK SC',
      'NotoSansSC',
      'sans-serif',
      'FlutterTest',
    ]) {
      await (FontLoader(f)
            ..addFont(Future.value(ByteData.sublistView(reg)))
            ..addFont(Future.value(ByteData.sublistView(bold))))
          .load();
    }
    final material = File(
      "${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf",
    );
    if (material.existsSync())
      await (FontLoader('MaterialIcons')..addFont(
            Future.value(ByteData.sublistView(material.readAsBytesSync())),
          ))
          .load();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('navigate six real screens and exercise keyboard/back', (
    t,
  ) async {
    final boundary = GlobalKey();
    const c = MethodChannel('campus.local');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
      c,
      (call) async =>
          call.method == 'read' ? '{"saved":["s1"],"replies":[]}' : null,
    );
    addTearDown(() => m.setMockMethodCallHandler(c, null));
    await _fonts(t);
    t.view.devicePixelRatio = 2;
    final narrow = Platform.environment['RDFZ_STRESS_LAYOUT'] == '1';
    t.view.physicalSize = narrow
        ? const Size(640, 1440)
        : const Size(792, 1760);
    if (narrow) {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    }
    t.view.padding = const FakeViewPadding(top: 48, bottom: 32);
    t.view.viewPadding = const FakeViewPadding(top: 48, bottom: 32);
    addTearDown(t.view.reset);
    final s = ForumStore();
    await s.load();
    await t.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: ForumApp(store: s),
      ),
    );
    Future<void> settled() async {
      await t.pump();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    await settled();
    Future<void> shot(String file) async {
      final dir = Platform.environment['RDFZ_SCREEN_DIR'];
      if (dir == null) return;
      await t.runAsync(() async {
        for (final e in find.byType(Image).evaluate()) {
          await precacheImage((e.widget as Image).image, e);
        }
      });
      await t.pump();
      await t.pump();
      final rb =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await t.runAsync(() async {
        final image = await rb.toImage(pixelRatio: 1.5);
        try {
          final b = await image.toByteData(format: ui.ImageByteFormat.png);
          final out = Directory(dir)..createSync(recursive: true);
          File('${out.path}/$file.png').writeAsBytesSync(
            b!.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes),
          );
        } finally {
          image.dispose();
        }
      });
    }

    Future<void> nav(String label) async {
      final semantic = find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.label == label &&
            w.properties.button == true,
      );
      final control = find
          .descendant(of: semantic, matching: find.byType(InkResponse))
          .hitTestable();
      expect(control, findsOneWidget, reason: 'available nav ' + label);
      await t.tap(control);
      await settled();
    }

    expect(find.byType(PostTile).hitTestable(), findsWidgets);
    await shot('01-home');
    await nav('搜索');
    expect(find.byType(XSearchPage), findsOneWidget);
    await shot('02-search');
    await nav('收藏');
    expect(find.byType(BookmarksView), findsOneWidget);
    await shot('03-bookmarks');
    await nav('我的');
    expect(find.byType(XProfilePage), findsOneWidget);
    await shot('04-profile');
    await nav('首页');
    expect(find.byType(PostTile).hitTestable(), findsWidgets);
    final tile = find.byType(PostTile).hitTestable().first;
    final post = t.widget<PostTile>(tile);
    final body = find
        .descendant(
          of: tile,
          matching: find.text(post.data.text, findRichText: true),
        )
        .first;
    await t.tap(body);
    await settled();
    expect(find.byType(PostDetailScreen), findsOneWidget);
    await shot('05-detail');
    await Navigator.of(t.element(find.byType(PostDetailScreen))).maybePop();
    await settled();
    expect(find.byType(PostDetailScreen), findsNothing);
    await t.tap(qaComposeControl());
    await settled();
    expect(find.byType(ComposeScreen), findsOneWidget);
    await t.enterText(find.byType(TextField).last, '周五社团分享：一起记录校园里有趣的瞬间。');
    t.view.viewInsets = const FakeViewPadding(bottom: 536);
    await settled();
    await shot('06-compose-ime-inset');
    t.view.resetViewInsets();
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });
}

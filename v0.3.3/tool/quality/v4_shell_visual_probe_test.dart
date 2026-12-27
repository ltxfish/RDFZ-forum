// Before/after visual capture from the same real Flutter entry and view.
// No screenshots are retouched to create UI; OS keyboard pixels/FPS are not
// part of this widget-test-engine evidence.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

bool _loadedFont = false;
Future<void> _load(WidgetTester t) async {
  if (_loadedFont || Platform.environment['SHELL_VISUAL_DIR'] == null) return;
  final fonts = Platform.environment['CJK_FONT_DIR'],
      sdk = Platform.environment['FLUTTER_ROOT'];
  if (fonts == null || sdk == null)
    fail('Actual visual output needs the known CJK test fonts.');
  await t.runAsync(() async {
    final regular = ByteData.sublistView(
      File('$fonts/NotoSansSC-Regular.otf').readAsBytesSync(),
    );
    final bold = ByteData.sublistView(
      File('$fonts/NotoSansSC-Bold.otf').readAsBytesSync(),
    );
    for (final f in ['Roboto', 'FlutterTest']) {
      await (FontLoader(f)
            ..addFont(Future.value(regular))
            ..addFont(Future.value(bold)))
          .load();
    }
    final mi = File(
      '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (mi.existsSync())
      await (FontLoader('MaterialIcons')
            ..addFont(Future.value(ByteData.sublistView(mi.readAsBytesSync()))))
          .load();
  });
  _loadedFont = true;
}

Future<void> _shot(WidgetTester t, GlobalKey boundary, String name) async {
  final path = Platform.environment['SHELL_VISUAL_DIR'];
  if (path == null) return;
  final dir = Directory(path)..createSync(recursive: true);
  for (final e in find.byType(Image).evaluate()) {
    await t.runAsync(() => precacheImage((e.widget as Image).image, e));
  }
  await t.pump();
  await t.pump();
  final rb =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final im = await rb.toImage(pixelRatio: 2);
    try {
      final data = (await im.toByteData(format: ui.ImageByteFormat.png))!;
      File('${dir.path}/$name.png').writeAsBytesSync(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      im.dispose();
    }
  });
}

Map<String, double> _box(WidgetTester t, Finder f) {
  final r = t.getRect(f);
  return {'x': r.left, 'y': r.top, 'w': r.width, 'h': r.height};
}

Finder _nav(String label) => qaSemanticButton(label).last;
Finder _compose() => find.byKey(const Key('nav-compose')).hitTestable().first;
Finder _field() =>
    find.byKey(const Key('search-live-field')).hitTestable().first;
Finder _editor() => find
    .descendant(
      of: find.byKey(const Key('search-editor')),
      matching: find.byType(TextField),
    )
    .hitTestable();
void main() {
  for (final dark in [false, true]) {
    final tag = dark ? 'dark' : 'light';
    testWidgets('real $tag shell surfaces retain all actual controls', (
      t,
    ) async {
      advancedViewport(t);
      await _load(t);
      const c = MethodChannel('campus.local');
      final m =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(
        c,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => m.setMockMethodCallHandler(c, null));
      final store = ForumStore(),
          a = AppearanceController.memory(
            initialDark: dark,
            welcomePending: false,
          );
      await t.runAsync(store.load);
      final k = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: k,
          child: ForumApp(store: store, appearance: a),
        ),
      );
      await qaSettle(t);
      final geometry = <String, Map<String, double>>{};
      geometry['home-compose'] = _box(t, _compose());
      expect(geometry['home-compose']!['h'], greaterThanOrEqualTo(44));
      await _shot(t, k, '$tag-01-home');
      await t.tap(_compose());
      await qaSettle(t);
      expect(find.byType(ComposeScreen), findsOneWidget);
      await Navigator.of(t.element(find.byType(ComposeScreen))).maybePop();
      await qaSettle(t);
      expect(find.byType(HomeShell), findsOneWidget);
      await t.tap(_nav('搜索'));
      await qaSettle(t);
      expect(find.byType(XSearchPage), findsOneWidget);
      geometry['search-closed'] = _box(t, _field());
      await _shot(t, k, '$tag-02-search');
      await t.tap(_field());
      await qaSettle(t);
      expect(_editor(), findsOneWidget);
      geometry['search-open'] = _box(t, _field());
      expect(
        geometry['search-open']!['w'],
        closeTo(geometry['search-closed']!['w']! + 36, 1),
      );
      expect(geometry['search-open']!['h'], 44);
      expect(t.widget<TextField>(_editor()).focusNode!.hasFocus, isTrue);
      await t.enterText(_editor(), '月亮');
      await qaSettle(t);
      await _shot(t, k, '$tag-03-search-focus');
      await Navigator.of(t.element(find.byType(HomeShell))).maybePop();
      await qaSettle(t);
      expect(_editor(), findsNothing);
      await t.tap(_nav('我的'));
      await qaSettle(t);
      expect(find.byType(XProfilePage), findsOneWidget);
      geometry['profile-more'] = _box(t, qaSemanticButton('更多').first);
      await _shot(t, k, '$tag-04-profile');
      await t.tap(qaSemanticButton('更多').first);
      await qaSettle(t);
      expect(find.byType(SettingsPrivacyPage), findsOneWidget);
      final saver = find.byKey(const Key('settings-data-saver')).hitTestable();
      expect(saver, findsOneWidget);
      geometry['settings-saver'] = _box(t, saver);
      expect(geometry['settings-saver']!['h'], greaterThanOrEqualTo(44));
      final clear = find.text('清除本机数据');
      expect(clear, findsOneWidget);
      await t.ensureVisible(clear);
      await qaSettle(t);
      expect(clear.hitTestable(), findsOneWidget);
      geometry['settings-clear-text'] = _box(t, clear.hitTestable());
      await _shot(t, k, '$tag-05-settings');
      final before = MediaPlaybackPreferences.dataSaver.value;
      await t.tap(saver);
      await qaSettle(t);
      expect(MediaPlaybackPreferences.dataSaver.value, !before);
      MediaPlaybackPreferences.dataSaver.value = before;
      await t.pump();
      expect(t.takeException(), isNull);
      final path = Platform.environment['SHELL_VISUAL_DIR'];
      if (path != null)
        File('$path/$tag-geometry.json').writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(geometry),
        );
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      a.dispose();
      store.dispose();
    });
  }
  testWidgets(
    'real supplied banner asset remains on the actual BoundedPhoto path',
    (t) async {
      advancedViewport(t);
      await _load(t);
      final k = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(brightness: Brightness.light),
          home: RepaintBoundary(
            key: k,
            child: const XProfilePage(
              name: '封面路径验收',
              handle: 'fixture',
              bannerAsset: 'assets/campus.jpg',
            ),
          ),
        ),
      );
      await qaSettle(t);
      expect(find.byType(BoundedPhoto), findsOneWidget);
      await _shot(t, k, 'supplied-banner-asset-reference');
      expect(t.takeException(), isNull);
    },
  );
}

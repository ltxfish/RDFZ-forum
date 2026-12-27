// A controlled, explicitly trusted in-memory directory is a test fixture,
// not a login bypass or a real connected campus identity service.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/campus_identity.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';

const _channel = MethodChannel('feed.identity.test');
final _out = Platform.environment['RDFZ_IDENTITY_STILLS'];
final _root = GlobalKey();
bool _fontsLoaded = false;

Future<void> _fonts(WidgetTester t) async {
  if (_out == null || _fontsLoaded) return;
  final folder = Platform.environment['CJK_FONT_DIR'] ?? '';
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '';
  await t.runAsync(() async {
    for (final family in const [
      'Roboto',
      'MiSans',
      'Noto Sans CJK SC',
      'NotoSansSC',
      'sans-serif',
      'FlutterTest',
      'MaterialIcons',
    ]) {
      final paths = family == 'MaterialIcons'
          ? ['$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']
          : [
              '$folder/NotoSansCJKsc-Regular.otf',
              '$folder/NotoSansCJKsc-Bold.otf',
            ];
      final loader = FontLoader(family);
      var loaded = false;
      for (final path in paths) {
        final file = File(path);
        if (!file.existsSync()) continue;
        loader.addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())),
        );
        loaded = true;
      }
      if (loaded) await loader.load();
    }
  });
  _fontsLoaded = true;
}

Future<void> _settle(WidgetTester t) async {
  await t.pumpAndSettle();
  if (_out != null) {
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        try {
          await precacheImage((e.widget as Image).image, e);
        } catch (_) {}
      }
    });
    await t.pumpAndSettle();
  }
}

Future<void> _shot(WidgetTester t, String name) async {
  if (_out == null) return;
  await t.runAsync(() async {
    final b =
        _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await b.toImage(pixelRatio: 2);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final f = File('$_out/$name.png');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(
        data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

Finder _role(String id, CampusVerifiedRole role) =>
    find.byKey(ValueKey('campus-identity-$id-${role.name}'));
Finder _post(String id) => find.byKey(ValueKey('post-$id'));
Finder _tile(String id) =>
    find.descendant(of: _post(id), matching: find.byType(PostTile));
Finder _visibleBadge() => find.byWidgetPredicate(
  (w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith('campus-identity-'),
);

void main() {
  testWidgets(
    'real feed binds badges to true author ID; offline, student, mismatch and revocation have no mark',
    (t) async {
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = const Size(792, 1760);
      t.view.padding = const FakeViewPadding(top: 48, bottom: 36);
      t.view.viewPadding = const FakeViewPadding(top: 48, bottom: 36);
      addTearDown(t.view.reset);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        _channel,
        (m) async => m.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
      final store = ForumStore(channel: _channel);
      await store.load();
      final directory = CampusIdentityDirectory();
      final appearance = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      );
      addTearDown(() {
        store.dispose();
        directory.dispose();
        appearance.dispose();
      });
      await _fonts(t);
      await t.pumpWidget(
        RepaintBoundary(
          key: _root,
          child: ForumApp(
            store: store,
            appearance: appearance,
            campusIdentities: directory,
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      await _settle(t);
      await t.tap(find.text('全校').hitTestable().first);
      await _settle(t);
      final photo = _tile('s1'), star = _tile('s2'), radio = _tile('s3');
      expect(photo, findsOneWidget);
      expect(star, findsOneWidget);
      expect(radio, findsOneWidget);
      final originalPhoto = t.widget<PostTile>(photo);
      expect(originalPhoto.data.authorId, 'focus');
      expect(t.widget<PostTile>(star).data.authorId, 'orbit');
      expect(t.widget<PostTile>(radio).data.authorId, 'radio');
      expect(_visibleBadge(), findsNothing);
      expect(find.byType(TileVerifiedBadge), findsNothing);
      await _shot(t, '01-offline-no-badges');

      // Only this controlled verified-directory fixture grants role marks.
      directory.updateFromVerifiedServer(
        viewerId: ForumStore.meId,
        roles: const {
          'focus': CampusVerifiedRole.teacher,
          'orbit': CampusVerifiedRole.schoolLeader,
          'radio': CampusVerifiedRole.student,
        },
      );
      await _settle(t);
      final teacher = _role('focus', CampusVerifiedRole.teacher);
      final leader = _role('orbit', CampusVerifiedRole.schoolLeader);
      expect(teacher, findsOneWidget);
      expect(leader, findsOneWidget);
      expect(_role('radio', CampusVerifiedRole.student), findsNothing);
      expect(find.bySemanticsLabel('已核验教师'), findsOneWidget);
      expect(find.bySemanticsLabel('已核验校领导'), findsOneWidget);
      // Directory changes update only the badge; the retained actual feed
      // projection is the same tile and its real author identity is unchanged.
      expect(t.widget<PostTile>(photo), same(originalPhoto));
      expect(
        t.getRect(teacher).left,
        greaterThan(t.getRect(find.text('光影社').first).left),
      );
      expect(find.byType(TileVerifiedBadge), findsNothing);
      await _shot(t, '02-verified-directory-fixture-light');
      appearance.setDark(true);
      await _settle(t);
      await _shot(t, '03-verified-directory-fixture-dark');

      directory.updateFromVerifiedServer(
        viewerId: 'different-authenticated-viewer',
        roles: const {
          'focus': CampusVerifiedRole.teacher,
          'orbit': CampusVerifiedRole.schoolLeader,
        },
      );
      await _settle(t);
      expect(_visibleBadge(), findsNothing);
      expect(find.bySemanticsLabel('已核验教师'), findsNothing);
      expect(find.bySemanticsLabel('已核验校领导'), findsNothing);
      directory.updateFromVerifiedServer(
        viewerId: ForumStore.meId,
        roles: const {'focus': CampusVerifiedRole.schoolLeader},
      );
      await _settle(t);
      expect(_role('focus', CampusVerifiedRole.schoolLeader), findsOneWidget);
      expect(teacher, findsNothing);
      expect(leader, findsNothing);
      directory.clear();
      await _settle(t);
      expect(_visibleBadge(), findsNothing);
      expect(t.widget<PostTile>(photo), same(originalPhoto));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump();
    },
  );

  testWidgets(
    '320dp 200% role marks and quoted author use stable IDs; spoofed legacy flags fail closed',
    (t) async {
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = const Size(640, 1440);
      addTearDown(t.view.reset);
      await _fonts(t);
      final directory = CampusIdentityDirectory()
        ..updateFromVerifiedServer(
          viewerId: 'viewer-real',
          roles: const {
            'real-teacher': CampusVerifiedRole.teacher,
            'real-leader': CampusVerifiedRole.schoolLeader,
            'real-student': CampusVerifiedRole.student,
          },
        );
      addTearDown(directory.dispose);
      final now = DateTime(2026, 12, 25);
      var like = 0, more = 0, avatar = 0;
      PostTileData row(
        String id,
        String? authorId,
        String author,
        String handle, {
        PostTileData? quoted,
      }) => PostTileData(
        id: id,
        authorId: authorId,
        authorName: author,
        handle: handle,
        text: '欢迎参与校园阅读活动。',
        time: now,
        verified: true,
        likes: 10,
        quoted: quoted,
      );
      final genuine = row(
        'genuine',
        'real-teacher',
        '特别长的校园教师姓名测试',
        'reader',
        quoted: row('quoted', 'real-leader', '引用的校内负责人', 'leader'),
      );
      final unknown = row('fake', 'unknown-id', '隶属校领导的普通名字', 'real-teacher');
      final noId = row('no-id', null, '无ID的教师称谓', 'real-leader');
      final student = row(
        'student',
        'real-student',
        '有旧verified标志的学生',
        'student',
      );
      await t.pumpWidget(
        RepaintBoundary(
          key: _root,
          child: CampusIdentityScope(
            directory: directory,
            viewerId: 'viewer-real',
            child: MaterialApp(
              theme: buildXTheme(),
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(2)),
                  child: Scaffold(
                    body: SingleChildScrollView(
                      child: Column(
                        children: [
                          PostTile(
                            key: const ValueKey('genuine'),
                            data: genuine,
                            compactActions: true,
                            onMore: () => more++,
                            onAvatarTap: () => avatar++,
                            onLike: (_) => like++,
                          ),
                          PostTile(
                            key: const ValueKey('fake'),
                            data: unknown,
                            compactActions: true,
                            onMore: () {},
                          ),
                          PostTile(
                            key: const ValueKey('no-id'),
                            data: noId,
                            compactActions: true,
                            onMore: () {},
                          ),
                          PostTile(
                            key: const ValueKey('student'),
                            data: student,
                            compactActions: true,
                            onMore: () {},
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(t);
      final teacher = _role('real-teacher', CampusVerifiedRole.teacher);
      final leader = _role('real-leader', CampusVerifiedRole.schoolLeader);
      expect(teacher, findsOneWidget);
      expect(leader, findsOneWidget);
      for (final key in ['fake', 'no-id', 'student']) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey(key)),
            matching: _visibleBadge(),
          ),
          findsNothing,
        );
      }
      expect(find.byType(TileVerifiedBadge), findsNothing);
      expect(find.bySemanticsLabel('已核验教师'), findsOneWidget);
      expect(find.bySemanticsLabel('已核验校领导'), findsOneWidget);
      final real = find.byKey(const ValueKey('genuine'));
      Finder within(String label) =>
          find.descendant(of: real, matching: find.bySemanticsLabel(label));
      for (final f in [
        within('更多'),
        within('喜欢，10'),
        within('特别长的校园教师姓名测试的主页'),
      ]) {
        expect(f, findsOneWidget);
        expect(t.getSize(f).width, greaterThanOrEqualTo(48 - .0001));
        expect(t.getSize(f).height, greaterThanOrEqualTo(48 - .0001));
      }
      await _shot(t, '04-narrow-large-type-role-fixture');
      await t.ensureVisible(within('喜欢，10'));
      await t.tap(within('喜欢，10'));
      await t.pumpAndSettle();
      expect(like, 1);
      await t.ensureVisible(within('更多'));
      await t.tap(within('更多'));
      await t.pumpAndSettle();
      expect(more, 1);
      await t.ensureVisible(within('特别长的校园教师姓名测试的主页'));
      await t.tap(within('特别长的校园教师姓名测试的主页'));
      await t.pumpAndSettle();
      expect(avatar, 1);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump();
    },
  );
}

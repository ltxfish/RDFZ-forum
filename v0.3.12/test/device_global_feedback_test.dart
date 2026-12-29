import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/data/campus_identity.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/onboarding/campus_sign_in.dart';
import 'package:tweaxy/profile/local_profile_editor.dart';
import 'package:tweaxy/profile/profile_image.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/x_theme.dart';
import '../tool/quality/advanced_test_support.dart';

double ratio(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

Future<void> showTarget(WidgetTester t, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      finder,
      180,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
}

Future<void> verifyProfilePixels(
  WidgetTester t,
  GlobalKey boundary,
  List<String> paths,
  String name,
) async {
  Finder photo(String path) =>
      find.byWidgetPredicate((w) => w is ProfilePhoto && w.path == path);
  bool decoded(String path) => t
      .widgetList<RawImage>(
        find.descendant(of: photo(path), matching: find.byType(RawImage)),
      )
      .any((w) => w.image != null);
  for (var retry = 0; retry < 24 && !paths.every(decoded); retry++) {
    await t.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 45)),
    );
    await t.pump(const Duration(milliseconds: 45));
  }
  for (final path in paths) {
    expect(
      decoded(path),
      isTrue,
      reason: 'actual first decoded image, not the path or placeholder',
    );
  }
  await t.pump(const Duration(milliseconds: 180));
  await t.pump();
  final shot = await advancedShot(t, boundary, name: name);
  for (final path in paths) {
    final box = t.getRect(photo(path).first);
    final colors = <int>{};
    for (final x in [.30, .42, .50, .58, .70]) {
      for (final y in [.30, .50, .70]) {
        final point = Offset(
          box.left + box.width * x,
          box.top + box.height * y,
        );
        if (point.dy > 0 &&
            point.dy < shot.height &&
            point.dx > 0 &&
            point.dx < shot.width) {
          colors.add(shot.at(point).toARGB32());
        }
      }
    }
    expect(
      colors.length,
      greaterThan(3),
      reason: 'actual visible media has spatial pixel detail',
    );
  }
}

Future<void> captureGlobal(
  WidgetTester t,
  GlobalKey boundary,
  String name,
) async {
  if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] == null) return;
  await t.runAsync(
    () async => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await t.pump(const Duration(milliseconds: 160));
  await t.pump();
  await advancedShot(t, boundary, name: name);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('campus.local');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'arbitrary hue keeps text, badge, like, warning and repost independent',
    () {
      for (var r = 0; r < 256; r += 51) {
        for (var g = 0; g < 256; g += 51) {
          for (var b = 0; b < 256; b += 51) {
            final hue = Color.fromARGB(255, r, g, b);
            for (final mode in Brightness.values) {
              final p = CampusPalette.forBrightness(mode, customAccent: hue);
              final base = CampusPalette.forBrightness(mode);
              expect(p.customAccent, hue);
              expect(
                ratio(p.selectionAccent, p.field),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                ratio(p.accentFill, Colors.white),
                greaterThanOrEqualTo(4.5),
              );
              expect(p.background, base.background);
              expect(p.primaryText, base.primaryText);
              expect(p.verified, base.verified);
              expect(p.badge, base.badge);
              expect(p.link, base.link);
              expect(p.like, base.like);
              expect(p.repost, base.repost);
              expect(p.danger, base.danger);
            }
          }
        }
      }
    },
  );

  test(
    'actual serialized custom colour and leave/re-enter survive restarts, reset does not log in',
    () async {
      Map<Object?, Object?> state = {'dark': false, 'welcomeDone': true};
      var fail = false;
      messenger.setMockMethodCallHandler(channel, (c) async {
        if (c.method == 'readAppearance') return state;
        if (c.method == 'writeAppearance') {
          if (fail) throw PlatformException(code: 'disk');
          state = Map.of(c.arguments as Map);
        }
        return null;
      });
      final a = AppearanceController(channel: channel);
      await a.load();
      a.setCustomAccent(const Color(0xFFFFD300));
      a.leaveLocalExperience();
      await a.settled;
      expect(state['customAccent'], 0xFFFFD300);
      expect(state['localExperienceActive'], isFalse);
      final restored = AppearanceController(channel: channel);
      await restored.load();
      expect(restored.customAccent, const Color(0xFFFFD300));
      expect(restored.localExperienceActive, isFalse);
      restored.resetAppearance();
      await restored.settled;
      expect(state['customAccent'], isNull);
      expect(state['localExperienceActive'], isFalse);
      fail = true;
      restored.setCustomAccent(const Color(0xFF121212));
      await restored.settled;
      expect(restored.saveError, isNotNull);
      fail = false;
      restored.retrySave();
      restored.enterLocalExperience();
      await restored.settled;
      expect(state['customAccent'], 0xFF121212);
      expect(state['localExperienceActive'], isNull);
      expect(restored.saveError, isNull);
      a.dispose();
      restored.dispose();
    },
  );

  testWidgets(
    'real Settings logout cancel/confirm returns to sign-in, retains old data and revokes role',
    (t) async {
      t.view.physicalSize = const Size(396, 880);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final boundary = GlobalKey();
      if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null)
        await advancedCjk(t);
      var snapshot = '{}', saves = 0;
      messenger.setMockMethodCallHandler(channel, (c) async {
        if (c.method == 'read') return snapshot;
        if (c.method == 'save') {
          snapshot = c.arguments as String;
          saves++;
        }
        return null;
      });
      final store = ForumStore(channel: channel);
      await store.load();
      expect(await store.updateLocalProfile('实际本机资料', '保留个人简介'), isTrue);
      final post = store.addPost('保留本机帖子', board: '本班级');
      await store.lastSave;
      final before = snapshot, beforeSaves = saves;
      final controller = AppearanceController.memory(initialDark: false);
      final directory = CampusIdentityDirectory();
      directory.updateFromVerifiedServer(
        viewerId: ForumStore.meId,
        roles: {'focus': CampusVerifiedRole.teacher},
      );
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ForumApp(
            store: store,
            appearance: controller,
            campusIdentities: directory,
          ),
        ),
      );
      await t.pumpAndSettle();
      final beforeNavigator = Navigator.of(t.element(find.byType(HomeShell)));
      beforeNavigator.pushNamed(AppRoutes.settings);
      await t.pumpAndSettle();
      final exit = find.byKey(const Key('settings-logout'));
      await showTarget(t, exit);
      await t.tap(exit.hitTestable());
      await t.pumpAndSettle();
      await captureGlobal(t, boundary, '01-logout-confirmation');
      await t.tap(find.text('取消').hitTestable());
      await t.pumpAndSettle();
      expect(controller.localExperienceActive, isTrue);
      expect(directory.value.viewerId, ForumStore.meId);
      await t.tap(exit.hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text('退出').hitTestable());
      await t.pumpAndSettle();
      expect(find.byType(CampusSignInPage), findsOneWidget);
      expect(find.byType(HomeShell), findsNothing);
      expect(beforeNavigator.mounted, isFalse);
      expect(
        Navigator.of(t.element(find.byType(CampusSignInPage))),
        isNot(same(beforeNavigator)),
      );
      await captureGlobal(t, boundary, '02-local-logout-sign-in');
      expect(controller.localExperienceActive, isFalse);
      expect(directory.value.viewerId, isNull);
      expect(snapshot, before);
      expect(saves, beforeSaves);
      final local = find.byKey(const Key('campus-sign-in-local'));
      await t.ensureVisible(local);
      await t.pumpAndSettle();
      await t.tap(local.hitTestable());
      await t.pumpAndSettle();
      expect(find.byType(HomeShell), findsOneWidget);
      expect(store.me.name, '实际本机资料');
      expect(store.postById(post.id), same(post));
      expect(snapshot, before);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      controller.dispose();
      directory.dispose();
      store.dispose();
    },
  );

  testWidgets(
    'real profile chooses avatar and cover, failed save keeps draft, durable retry and reload preserve both files',
    (t) async {
      t.view.physicalSize = const Size(396, 880);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final boundary = GlobalKey();
      if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null)
        await advancedCjk(t);
      final scratch = Directory.systemTemp.createTempSync('profile-fixture-');
      addTearDown(() => scratch.deleteSync(recursive: true));
      final media = Directory('${scratch.path}/forum_media')..createSync();
      final a = File('${media.path}/photo-100.img');
      final b = File('${media.path}/photo-101.img');
      final fixture = File('assets/campus.jpg').readAsBytesSync();
      a.writeAsBytesSync(fixture);
      b.writeAsBytesSync(fixture);
      final choices = [a.path, b.path];
      var snapshot = '{}', fail = false;
      final kept = <String>[];
      final discarded = <String>[];
      messenger.setMockMethodCallHandler(channel, (c) async {
        switch (c.method) {
          case 'read':
            return snapshot;
          case 'save':
            if (fail) throw PlatformException(code: 'disk');
            snapshot = c.arguments as String;
            return null;
          case 'photo':
            return choices.removeAt(0);
          case 'prunePhotos':
            kept
              ..clear()
              ..addAll((c.arguments as List).cast<String>());
            return null;
          case 'discardPhoto':
            discarded.add(c.arguments as String);
            return null;
          default:
            return null;
        }
      });
      final store = ForumStore(channel: channel);
      await store.load();
      final appearance = AppearanceController.memory(initialDark: false);
      await t.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: ForumApp(store: store, appearance: appearance),
        ),
      );
      await t.pumpAndSettle();
      Navigator.of(
        t.element(find.byType(HomeShell)),
      ).pushNamed(AppRoutes.profile);
      await t.pumpAndSettle();
      await t.tap(find.text('编辑资料').hitTestable().first);
      await t.pumpAndSettle();
      expect(find.byType(LocalProfileEditor), findsOneWidget);
      for (final which in ['avatar', 'banner']) {
        final button = find.byKey(ValueKey('profile-pick-$which'));
        await showTarget(t, button);
        await t.tap(button.hitTestable());
        await t.pumpAndSettle();
      }
      expect(choices, isEmpty);
      await showTarget(t, find.byKey(const ValueKey('profile-pick-banner')));
      await verifyProfilePixels(t, boundary, [
        a.path,
        b.path,
      ], '03-profile-media-selected');
      final name = find.byKey(const ValueKey('profile-name'));
      await t.ensureVisible(name);
      await t.pumpAndSettle();
      await t.enterText(
        find.descendant(of: name, matching: find.byType(TextField)),
        '本机新名片',
      );
      fail = true;
      await t.tap(find.byKey(const ValueKey('profile-save')).hitTestable());
      await t.pumpAndSettle();
      expect(find.text('资料保存失败，已保留编辑内容，请重试。'), findsOneWidget);
      expect(store.me.avatarPath, isNull);
      expect(store.me.bannerPath, isNull);
      expect(discarded, isEmpty);
      fail = false;
      await t.tap(find.byKey(const ValueKey('profile-save')).hitTestable());
      await t.pumpAndSettle();
      expect(find.byType(LocalProfileEditor), findsNothing);
      final profile = t.widget<XProfilePage>(find.byType(XProfilePage).last);
      expect(profile.avatarFile, a.path);
      expect(profile.bannerFile, b.path);
      expect(profile.name, '本机新名片');
      await verifyProfilePixels(t, boundary, [
        a.path,
        b.path,
      ], '04-profile-persisted');
      // Retain the real feedback frame above and record the settled profile
      // without an overlay obscuring the user-selected cover.
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      await verifyProfilePixels(t, boundary, [
        a.path,
        b.path,
      ], '04-profile-persisted-settled');
      final data = jsonDecode(snapshot);
      expect(data['profile']['avatar'], a.path);
      expect(data['profile']['banner'], b.path);
      expect(data['profile']['name'], '本机新名片');
      expect(data['profile'].containsKey('verified'), isFalse);
      final fresh = ForumStore(channel: channel);
      await fresh.load();
      expect(fresh.me.avatarPath, a.path);
      expect(fresh.me.bannerPath, b.path);
      expect(kept, containsAll([a.path, b.path]));
      expect(discarded, isEmpty);
      expect(find.byType(BoundedPhoto), findsWidgets);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      appearance.dispose();
      fresh.dispose();
      store.dispose();
    },
  );
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/follow/follow_lists.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/settings/settings_privacy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('campus.local');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test(
    'appearance writes are independent and serialized across rapid reversal',
    () async {
      final writes = <Map<Object?, Object?>>[];
      final blocker = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'readAppearance') {
          return <String, bool>{'dark': false, 'welcomeDone': false};
        }
        expect(
          call.method,
          'writeAppearance',
          reason: 'no forum snapshot or media mutation',
        );
        writes.add(Map.of(call.arguments as Map));
        if (writes.length == 1) await blocker.future;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final ctrl = AppearanceController(channel: channel);
      addTearDown(ctrl.dispose);
      await ctrl.load();
      expect(ctrl.isDark, isFalse);
      expect(ctrl.welcomePending, isTrue);
      ctrl.setDark(true);
      ctrl.completeWelcome();
      ctrl.setDark(false);
      await Future<void>.delayed(Duration.zero);
      expect(writes, hasLength(1));
      expect(ctrl.isDark, isFalse);
      expect(ctrl.welcomePending, isFalse);
      blocker.complete();
      await ctrl.settled;
      expect(writes.map((w) => w['dark']), [true, true, false]);
      expect(writes.last, {'dark': false, 'welcomeDone': true});
      expect(ctrl.saveError, isNull);
    },
  );

  test(
    'appearance save errors do not roll back visible choices; retry saves latest',
    () async {
      var failing = true;
      Map<Object?, Object?>? saved;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'writeAppearance');
        if (failing) throw PlatformException(code: 'appearance');
        saved = Map.of(call.arguments as Map);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final c = AppearanceController(channel: channel);
      addTearDown(c.dispose);
      c.completeWelcome();
      c.setDark(false);
      await c.settled;
      expect(c.isDark, isFalse);
      expect(c.welcomePending, isFalse);
      expect(c.saveError, isNotNull);
      failing = false;
      c.retrySave();
      await c.settled;
      expect(saved, {'dark': false, 'welcomeDone': true});
      expect(c.saveError, isNull);
    },
  );

  testWidgets(
    'secondary routes use real light and dark surfaces at large text',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 800);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel);
      addTearDown(store.dispose);
      await store.load();
      final g = store.createGroup('读书小组', intro: '一起讨论喜欢的书');
      await store.lastSave;
      final c = AppearanceController.memory();
      addTearDown(c.dispose);
      await t.pumpWidget(ForumApp(store: store, appearance: c));
      await t.pumpAndSettle();
      final home = find.byType(HomeShell);
      final nav = Navigator.of(t.element(home));
      Future<void> checkModes(Finder marker) async {
        for (final dark in [true, false]) {
          c.setDark(dark);
          await t.pumpAndSettle();
          expect(marker, findsWidgets);
          final context = t.element(marker.first);
          expect(
            Theme.of(context).brightness,
            dark ? Brightness.dark : Brightness.light,
          );
          expect(
            CampusPalette.of(context).background,
            dark
                ? CampusPalette.dark.background
                : CampusPalette.light.background,
          );
          expect(t.takeException(), isNull);
        }
      }

      nav.pushNamed<void>(AppRoutes.settings);
      await t.pumpAndSettle();
      await checkModes(find.byType(SettingsPrivacyPage));
      nav.push<void>(MaterialPageRoute(builder: (_) => const AboutForumPage()));
      await t.pumpAndSettle();
      await checkModes(find.byType(AboutForumPage));
      nav.pop();
      nav.pop();
      await t.pumpAndSettle();

      nav.pushNamed<void>(AppRoutes.groups);
      await t.pumpAndSettle();
      await checkModes(find.text('本机社群').hitTestable());
      nav.pushNamed<void>(AppRoutes.group, arguments: GroupArgs(g.id));
      await t.pumpAndSettle();
      await checkModes(find.text('读书小组').hitTestable());
      nav.pop();
      nav.pop();
      await t.pumpAndSettle();

      nav.push<void>(
        MaterialPageRoute(
          builder: (_) => FollowListsPage(
            ownerName: '附中同学',
            ownerHandle: 'rdfzer',
            followers: const [],
            following: const [
              FollowUser(
                id: 'friend',
                name: '翻页的人',
                handle: 'read',
                bio: '一起读书',
                isFollowing: true,
              ),
            ],
            onToggleFollow: (_) {},
          ),
        ),
      );
      await t.pumpAndSettle();
      await checkModes(find.byType(FollowListsPage));
      nav.pop();
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
    },
  );
}

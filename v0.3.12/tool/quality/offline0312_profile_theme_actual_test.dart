import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/profile/profile_image.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/visual/forum_color.dart';
import 'advanced_test_support.dart';

void main() {
  for (final (narrow, reduced) in [
    (false, false),
    (true, false),
    (true, true),
  ]) {
    testWidgets(
      'actual own profile light return retains literal theme tab surface and uncropped top $narrow reduced=$reduced',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: reduced);
        await advancedCjk(t);
        final channel = MethodChannel('offline0312.profile.theme.$narrow');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        String? draftPhoto;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'read') return '{}';
          if (call.method == 'photo') return draftPhoto;
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final store = ForumStore(channel: channel);
        await store.load();
        addTearDown(store.dispose);
        for (int i = 0; i < 8; i++) store.addPost('附中校园动态 $i：图书馆与课堂交流。');
        await store.lastSave;
        final a = AppearanceController.memory(initialDark: true);
        addTearDown(a.dispose);
        final root = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(store: store, appearance: a),
          ),
        );
        await qaSettle(t);
        final shell = t.state<HomeShellState>(find.byType(HomeShell));
        shell.select(HomeShell.profile);
        await qaSettle(t);
        final profile = find.byType(XProfilePage);
        final profileState = t.state(profile);
        final scrollFinder = find
            .descendant(of: profile, matching: find.byType(Scrollable))
            .first;
        final scroll = t.state<ScrollableState>(scrollFinder);
        final candidate =
            Platform.environment['RDFZ_PROFILE_THEME_CANDIDATE'] == '1';
        final prefix = reduced
            ? 'narrow-reduced'
            : narrow
            ? 'narrow'
            : 'ordinary';
        final scope = find.descendant(
          of: profile,
          matching: find.byWidgetPredicate(
            (w) => w is ForumAvatar && w.identity == ForumStore.meId,
          ),
        );
        final tabs = find
            .descendant(of: profile, matching: find.text('帖子'))
            .first;
        final edit = find.descendant(
          of: profile,
          matching: find.widgetWithText(OutlinedButton, '编辑资料'),
        );
        Future<void> shot(String n, {required bool fullTop}) async {
          final image = await advancedShot(t, root, name: '$prefix-$n');
          final tab = t.getRect(tabs);
          final editRect = edit.evaluate().isEmpty ? null : t.getRect(edit);
          final liveAvatar = find.byKey(const Key('profile-live-avatar'));
          final liveToolbar = find.byKey(const Key('profile-toolbar-paper'));
          final targetAvatars = liveAvatar.evaluate().isNotEmpty
              ? find.descendant(
                  of: liveAvatar,
                  matching: find.byType(ForumAvatar),
                )
              : scope;
          final ink = image.at(Offset(2, tab.center.dy));
          final expected = CampusPalette.of(t.element(tabs)).background;
          Rect? largest;
          for (int i = 0; i < targetAvatars.evaluate().length; i++) {
            final r = t.getRect(targetAvatars.at(i));
            if (largest == null ||
                r.width * r.height > largest.width * largest.height)
              largest = r;
          }
          var blue = 0, area = 0;
          if (largest != null) {
            final b = largest.intersect(
              Rect.fromLTWH(
                0,
                0,
                image.width.toDouble(),
                image.height.toDouble(),
              ),
            );
            for (int y = b.top.ceil(); y < b.bottom.floor(); y++) {
              for (int x = b.left.ceil(); x < b.right.floor(); x++) {
                final c = image.at(Offset(x.toDouble(), y.toDouble()));
                if (c.b > c.r + .12 && c.b > c.g - .04) blue++;
                area++;
              }
            }
          }
          debugPrint(
            'PROFILE THEME $prefix $n offset=${scroll.position.pixels} tabs=$tab pixel=${ink.toARGB32().toRadixString(16)} expected=${expected.toARGB32().toRadixString(16)} avatar=$largest blue=$blue/$area edit=$editRect count=${scope.evaluate().length}',
          );
          if (candidate) {
            expect(
              ink.toARGB32(),
              expected.toARGB32(),
              reason:
                  'pinned tabs resolve current exact canvas, not preceding theme',
            );
            if (fullTop) {
              expect(scroll.position.pixels, closeTo(0, .0001));
              expect(
                liveAvatar,
                findsOneWidget,
                reason:
                    'at the initial or restored top, reduced motion never removes the real full avatar',
              );
              expect(blue, greaterThan(2000));
              expect(edit.hitTestable(), findsOneWidget);
              expect(editRect, isNotNull);
              expect(liveAvatar, findsOneWidget);
              expect(largest!.width, closeTo(80, .5));
            }
            expect(liveToolbar, findsOneWidget);
            final toolbarRect = t.getRect(liveToolbar);
            if (liveAvatar.evaluate().isNotEmpty) {
              expect(largest, isNotNull);
              expect(
                largest!.top,
                greaterThanOrEqualTo(toolbarRect.bottom - .5),
                reason:
                    'one actual avatar must remain entirely below the pinned toolbar',
              );
            }
            if (editRect != null) {
              expect(
                editRect.top,
                greaterThanOrEqualTo(toolbarRect.bottom - .5),
                reason:
                    'the actual edit action must never be partially covered',
              );
              expect(editRect.height, greaterThanOrEqualTo(48));
              expect(edit.hitTestable(), findsOneWidget);
              expect(
                t
                    .widget<Opacity>(
                      find.byKey(const Key('profile-live-actions')),
                    )
                    .opacity,
                1,
                reason: 'no visible ghost action or delayed touch state',
              );
            }
          }
        }

        await shot('dark-top', fullTop: true);
        a.setDark(false);
        await qaSettle(t);
        expect(t.state(profile), same(profileState));
        await shot('light-direct', fullTop: true);
        // Actual retained parent destination under another tab; old sliver
        // delegate must not retain a dark paper or black strip on return.
        shell.select(HomeShell.home);
        await qaSettle(t);
        a.setDark(true);
        await qaSettle(t);
        a.setDark(false);
        await qaSettle(t);
        shell.select(HomeShell.profile);
        await qaSettle(t);
        expect(t.state(profile), same(profileState));
        expect(t.state<ScrollableState>(scrollFinder), same(scroll));
        await shot('light-return', fullTop: true);
        for (final offset in [12.0, 30.0, 58.0]) {
          scroll.position.jumpTo(
            offset.clamp(0, scroll.position.maxScrollExtent),
          );
          await t.pump();
          await shot('light-scroll-${offset.toInt()}', fullTop: false);
        }
        scroll.position.jumpTo(0);
        await t.pump();
        await shot('light-restored', fullTop: true);
        // Actual local media transaction with an app-owned copy of its
        // existing campus image: no private account photo or fake server.
        final folder = await t.runAsync(() async {
          final dir = await Directory.systemTemp.createTemp(
            'rdfz-profile-banner-',
          );
          await Directory('${dir.path}/forum_media').create();
          await File(
            'assets/campus.jpg',
          ).copy('${dir.path}/forum_media/photo-1.jpg');
          return dir;
        });
        expect(folder, isNotNull);
        addTearDown(() async {
          await folder!.delete(recursive: true);
        });
        draftPhoto = '${folder!.path}/forum_media/photo-1.jpg';
        final selected = await store.pickPhoto();
        expect(selected, draftPhoto);
        expect(
          await store.updateLocalProfile(
            store.me.name,
            store.me.bio,
            replaceImages: true,
            avatarPath: store.me.avatarPath,
            bannerPath: selected,
          ),
          isTrue,
        );
        await qaSettle(t);
        final banner = find
            .byWidgetPredicate((w) => w is ProfilePhoto && w.path == selected)
            .first;
        expect(banner, findsOneWidget);
        final raw = find.descendant(
          of: banner,
          matching: find.byWidgetPredicate(
            (w) => w is RawImage && w.image != null,
          ),
        );
        // Wait only for the real bounded decoder, not a fixed animation
        // sleep or fabricated image. Preserve evidence of genuine pixels.
        for (int i = 0; i < 50 && raw.evaluate().isEmpty; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump();
        }
        expect(raw, findsWidgets);
        await qaSettle(t);
        scroll.position.jumpTo(0);
        await t.pump();
        await shot('light-banner-top', fullTop: true);
        scroll.position.jumpTo(
          58.clamp(0, scroll.position.maxScrollExtent).toDouble(),
        );
        await t.pump();
        await shot('light-banner-fold', fullTop: false);
        await t.pumpWidget(const SizedBox());
        await qaSettle(t);
      },
    );
  }
}

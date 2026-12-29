// Real one-app journey using the first actual usable controls, without
// deliberately waiting for a visual transition or holding a save gate.
// Virtual UI test-clock and test platform storage, not device FPS or a server.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/cd_common.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/compose_portal.dart';
import 'advanced_test_support.dart';

void main() {
  testWidgets(
    'actual immediate one-app navigation input local ACK and profile',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final semantics = t.ensureSemantics();
      final boundary = GlobalKey();
      const channel = MethodChannel('campus.local');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var writes = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'read') return '{}';
        if (call.method == 'save') writes++;
        return null;
      });
      final store = ForumStore(channel: channel);
      final appearance = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      );
      final directory = advancedCaptureDirectory(t);
      final events = <Map<String, Object?>>[];
      final order = <String, int>{};
      final strictPortal =
          Platform.environment['OFFLINE_COMPOSE_NEXT_PORTAL'] != '0';
      final acknowledgedTitleInk = <int>[];
      final subsequentTitleInk = <int>[];
      bool routeRemoved = false;
      Element? acknowledgedPortal;
      // The actual composer title sits in this patch of the top-left; the
      // actual profile has no ink there (its avatar begins below it). Read
      // the real root raster, not a widget's theoretical opacity.
      Future<int> oldTitlePixels() async {
        return (await t.runAsync(() async {
          final paint =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await paint.toImage(pixelRatio: 1);
          try {
            final data = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            int pixels = 0;
            for (var y = 34; y < 64; y++) {
              for (var x = 50; x < 128; x++) {
                final i = (y * image.width + x) * 4;
                final r = data.getUint8(i),
                    g = data.getUint8(i + 1),
                    b = data.getUint8(i + 2);
                if (r < 240 || g < 240 || b < 240) pixels++;
              }
            }
            return pixels;
          } finally {
            image.dispose();
          }
        }))!;
      }

      const step = Duration(microseconds: 16667);
      int now() => t.binding.clock.now().microsecondsSinceEpoch;
      Finder nav(String label) => qaSemanticButton(label).last;
      bool hit(Finder f) => f.hitTestable().evaluate().isNotEmpty;
      Future<void> shot(String scene, {bool advance = true}) async {
        if (advance) await t.pump(step);
        expect(t.takeException(), isNull);
        final i = order[scene] ?? 0;
        if (directory != null) {
          await advancedShot(
            t,
            boundary,
            name: 'quick-$scene-${i.toString().padLeft(3, '0')}',
          );
        }
        if (scene == 'publish-ack-return') {
          acknowledgedTitleInk.add(await oldTitlePixels());
        } else if (scene == 'profile-actual') {
          final ink = await oldTitlePixels();
          subsequentTitleInk.add(ink);
          if (strictPortal) {
            expect(
              ink,
              0,
              reason:
                  'the acknowledged composer must not paint over the actual next tab',
            );
            if (i == 0) {
              expect(
                acknowledgedPortal?.mounted,
                isTrue,
                reason: 'withhold paint, not the old SDK/native route lifetime',
              );
              expect(routeRemoved, isFalse);
            }
          }
        }
        order[scene] = i + 1;
      }

      Future<void> next(
        String scene,
        int accepted,
        bool Function() usable, {
        int maxFrames = 30,
      }) async {
        for (int i = 0; i < maxFrames; i++) {
          await shot(scene);
          if (usable()) {
            events.add({
              'action': scene,
              'accepted_virtual_us': accepted,
              'usable_virtual_us': now(),
              'elapsed_virtual_us': now() - accepted,
              'actual_frames': i + 1,
            });
            return;
          }
        }
        fail('$scene actual next target did not become hit-testable');
      }

      Future<void> frames(String scene, int count) async {
        for (var i = 0; i < count; i++) await shot(scene);
      }

      try {
        await t.runAsync(store.load);
        await t.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: ForumApp(
              store: store,
              appearance: appearance,
              nativeLaunch: false,
            ),
          ),
        );
        await qaSettle(
          t,
        ); // setup only; no measured interaction waits for settle.
        final home = t.state<HomeShellState>(find.byType(HomeShell));
        await shot('initial-home', advance: false);
        await t.tap(nav('搜索').hitTestable());
        final searchStart = now();
        expect(home.index, HomeShell.search);
        final field = find.byKey(const Key('search-live-field'));
        await next('tab-search', searchStart, () => hit(field));
        expect(find.byType(XSearchPage).hitTestable(), findsWidgets);
        await t.tap(field.hitTestable().first);
        final editStart = now();
        final searchEditor = find.descendant(
          of: find.byKey(const Key('search-editor')),
          matching: find.byType(EditableText),
        );
        await next(
          'search-open',
          editStart,
          () => hit(searchEditor) && t.testTextInput.isVisible,
        );
        final searchNative = t.state<EditableTextState>(
          searchEditor.hitTestable().first,
        );
        for (final text in ['附', '附中', '附中论', '附中论坛', '附中论', '附中论坛']) {
          t.testTextInput.updateEditingValue(
            TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(offset: text.length),
            ),
          );
          await frames('native-search-input', 2);
          expect(
            t.state<EditableTextState>(searchEditor.hitTestable().first),
            same(searchNative),
          );
          expect(searchNative.widget.controller.text, text);
        }
        await t.tap(nav('首页').hitTestable());
        final homeStart = now();
        expect(home.index, HomeShell.home);
        final compose = find.byKey(const Key('nav-compose'));
        await next('search-home', homeStart, () => hit(compose));
        final navigator = Navigator.of(t.element(compose.hitTestable()));
        await t.tap(compose.hitTestable());
        final composeStart = now();
        expect(navigator.canPop(), isTrue);
        final page = find.byType(ComposeScreen);
        final motion = find.descendant(
          of: page,
          matching: find.byType(MotionTextField),
        );
        final motionEditor = find.descendant(
          of: motion,
          matching: find.byType(EditableText),
        );
        await next('compose-open', composeStart, () => hit(motionEditor));
        final editor = motionEditor.hitTestable().last;
        final route = ModalRoute.of(t.element(editor))!;
        route.completed.then((_) => routeRemoved = true);
        expect(route.isCurrent, isTrue);
        final textField = find
            .ancestor(of: editor, matching: find.byType(TextField))
            .first;
        await t.showKeyboard(textField);
        await t.pump();
        final native = t.state<EditableTextState>(editor);
        const payload = '课间的校园很美。';
        for (final text in [
          '课',
          '课间',
          '课间的',
          '课间的校',
          '课间的校园',
          '课间的校',
          '课间的校园',
          '课间的校园很',
          payload,
        ]) {
          t.testTextInput.updateEditingValue(
            TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(offset: text.length),
            ),
          );
          await frames('native-compose-input', 2);
          expect(t.state<EditableTextState>(editor), same(native));
          expect(native.widget.controller.text, text);
        }
        final pill = find
            .descendant(of: page, matching: find.byType(CdPill))
            .hitTestable();
        expect(pill, findsOneWidget);
        expect(t.widget<CdPill>(pill).onTap, isNotNull);
        final writesBefore = writes;
        final saveBefore = store.lastSave;
        await t.tap(pill);
        final accepted = now();
        expect(
          store.lastSave,
          isNot(same(saveBefore)),
          reason: 'real local write starts at tap, not after animation',
        );
        // No artificial storage gate. Real test-platform asynchronous
        // persistence is allowed to finish; no visually faked successful data.
        for (var i = 0; i < 80 && route.isCurrent; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 8)),
          );
          await t.pump();
        }
        expect(route.isCurrent, isFalse);
        final ack = now();
        expect(writes, writesBefore + 1);
        expect(store.posts.where((x) => x.body == payload), hasLength(1));
        events.add({
          'action': 'publish-ack',
          'accepted_virtual_us': accepted,
          'ack_virtual_us': ack,
          'elapsed_virtual_us': ack - accepted,
          'true_writes': 1,
          'records': 1,
        });
        await next(
          'publish-ack-return',
          ack,
          () => hit(qaSemanticButton('我的')),
        );
        expect(
          acknowledgedTitleInk.any((count) => count > 35),
          isTrue,
          reason:
              'without a subsequent navigation the original real ACK reverse artwork is retained',
        );
        expect(route.animation!.status, AnimationStatus.reverse);
        expect(routeRemoved, isFalse);
        acknowledgedPortal = t.element(
          find.byType(ComposePortal, skipOffstage: false),
        );
        await t.tap(nav('我的').hitTestable());
        final profileStart = now();
        expect(home.index, HomeShell.profile);
        final avatar = find.byKey(const Key('profile-live-avatar'));
        await next(
          'profile-actual',
          profileStart,
          () =>
              avatar.evaluate().isNotEmpty &&
              t.getRect(avatar).width >= 80 &&
              hit(find.text('编辑资料')) &&
              hit(find.text('@rdfzer')),
        );
        expect(find.byType(XProfilePage).hitTestable(), findsOneWidget);
        expect(t.getRect(avatar).width, greaterThanOrEqualTo(80));
        expect(find.text('@rdfzer').hitTestable(), findsWidgets);
        // Record the remainder of the genuine, already-actionable destination
        // while the existing shell finishes its transition. No extra hold.
        for (var i = 0; i < 18 && t.binding.transientCallbackCount > 0; i++) {
          await shot('profile-actual');
        }
        expect(find.text(payload).hitTestable(), findsWidgets);
        expect(subsequentTitleInk, isNotEmpty);
        if (!strictPortal) {
          expect(
            subsequentTitleInk.first,
            greaterThan(35),
            reason: 'the old real raster demonstrates the portal ghost',
          );
        }
        debugPrint(
          'ACK_PORTAL_NEXT strict=$strictPortal ordinary=$acknowledgedTitleInk next=$subsequentTitleInk',
        );
        // Static avatar pixels are not a button. Open the actual interactive
        // edit action and verify its real route without modifying the record.
        final editProfile = find.text('编辑资料').hitTestable();
        expect(editProfile, findsOneWidget);
        final profileNavigator = Navigator.of(t.element(editProfile));
        await t.tap(editProfile);
        expect(profileNavigator.canPop(), isTrue);
        await t.pump();
        profileNavigator.pop();
        await t.pump();
        expect(t.takeException(), isNull);
        final scenes = order.entries
            .map(
              (e) => {
                'chapter': e.key,
                'virtual_step_us': step.inMicroseconds,
                'frames': e.value,
                'pattern': 'quick-${e.key}-%03d.png',
              },
            )
            .toList();
        if (directory != null) {
          await t.runAsync(() async {
            directory.createSync(recursive: true);
            await File(
              '${directory.path}/overall-immediate-manifest.json',
            ).writeAsString(
              jsonEncode({
                'source':
                    'actual single ForumApp; first real usable control; immediate test-platform write, no artificial hold; virtual time only',
                'scenes': scenes,
                'events': events,
                'true_writes': 1,
                'records': 1,
              }),
            );
          });
        }
        debugPrint(
          'OVERALL_IMMEDIATE scenes=${jsonEncode(scenes)} events=${jsonEncode(events)} writes=1 records=1 nativeEditorSame=true',
        );
      } finally {
        semantics.dispose();
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        appearance.dispose();
        store.dispose();
        messenger.setMockMethodCallHandler(channel, null);
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

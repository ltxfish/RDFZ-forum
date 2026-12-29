// One real ForumApp instance, real UI taps and native test-platform input.
// Frames are captured at virtual 16.667 ms intervals, not physical FPS.
// Local fixture persistence is intentional; never represent server delivery.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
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
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'advanced_test_support.dart';

void main() {
  testWidgets(
    'actual one-app continuous navigation, native typing, local ACK and profile demo',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final semantics = t.ensureSemantics();
      final root = GlobalKey();
      const channel = MethodChannel('campus.local');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var holdWrite = false;
      Completer<void>? pending;
      var writes = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'read') return '{}';
        if (call.method == 'save') {
          writes++;
          if (holdWrite) {
            pending = Completer<void>();
            await pending!.future;
          }
        }
        return null;
      });
      final s = ForumStore(channel: channel);
      final appearance = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      );
      final scenes = <Map<String, Object?>>[];
      final rootDir = advancedCaptureDirectory(t);
      final order = <String, int>{};
      const step = Duration(microseconds: 16667);
      Future<void> capture(String chapter, int count) async {
        final start = order[chapter] ?? 0;
        for (int i = start; i < start + count; i++) {
          await t.pump(step);
          expect(t.takeException(), isNull, reason: '$chapter actual frame $i');
          if (rootDir != null) {
            await advancedShot(
              t,
              root,
              name: 'overall-$chapter-${i.toString().padLeft(3, '0')}',
            );
          }
        }
        order[chapter] = start + count;
      }

      Future<void> waitIo(bool Function() done, String description) async {
        for (var i = 0; i < 80 && !done(); i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 8)),
          );
          await t.pump();
        }
        expect(done(), isTrue, reason: description);
      }

      Finder nav(String label) => qaSemanticButton(label).last;
      try {
        await t.runAsync(s.load);
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(
              store: s,
              appearance: appearance,
              nativeLaunch: false,
            ),
          ),
        );
        await qaSettle(t);
        final home = t.state<HomeShellState>(find.byType(HomeShell));
        await capture('initial-home', 4);
        await t.tap(nav('搜索'));
        expect(home.index, HomeShell.search);
        await capture('tab-search', 18);
        await qaSettle(t);
        final search = find.byType(XSearchPage).hitTestable().first;
        final field = find
            .descendant(
              of: search,
              matching: find.byKey(const Key('search-live-field')),
            )
            .hitTestable()
            .first;
        await t.tap(field);
        await capture('search-open', 14);
        await qaSettle(t);
        final editor = find
            .descendant(
              of: find.byKey(const Key('search-editor')),
              matching: find.byType(EditableText),
            )
            .hitTestable();
        expect(editor, findsOneWidget);
        final native = t.state<EditableTextState>(editor);
        await capture('native-search-input', 2);
        for (final text in ['附', '附中', '附中论', '附中论坛', '附中论', '附中论坛']) {
          t.testTextInput.updateEditingValue(
            TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(offset: text.length),
            ),
          );
          await capture('native-search-input', 4);
          expect(t.state<EditableTextState>(editor), same(native));
          expect(native.widget.controller.text, text);
        }
        await capture('native-search-input', 6);
        await t.tap(nav('首页'));
        expect(home.index, HomeShell.home);
        await capture('search-home', 16);
        await qaSettle(t);
        final compose = find.byKey(const Key('nav-compose')).hitTestable();
        expect(compose, findsOneWidget);
        final navState = Navigator.of(t.element(compose));
        await t.tap(compose);
        expect(navState.canPop(), isTrue);
        await t.pump();
        await t.pump();
        await capture('compose-open', 24);
        await qaSettle(t);
        final page = find.byType(ComposeScreen);
        expect(page, findsOneWidget);
        final motion = find
            .descendant(of: page, matching: find.byType(MotionTextField))
            .hitTestable()
            .last;
        final textField = find.descendant(
          of: motion,
          matching: find.byType(TextField),
        );
        final editable = find.descendant(
          of: motion,
          matching: find.byType(EditableText),
        );
        final route = ModalRoute.of(t.element(editable))!;
        await t.showKeyboard(textField);
        await t.pump();
        await t.pump();
        final editorState = t.state<EditableTextState>(editable);
        const payload = '课间的校园很美。';
        await capture('native-compose-input', 2);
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
          await capture('native-compose-input', 4);
          expect(t.state<EditableTextState>(editable), same(editorState));
          expect(editorState.widget.controller.text, text);
        }
        await capture('native-compose-input', 8);
        final pill = find
            .descendant(of: page, matching: find.byType(CdPill))
            .hitTestable();
        expect(pill, findsOneWidget);
        expect(t.widget<CdPill>(pill).onTap, isNotNull);
        final countBefore = writes;
        holdWrite = true;
        final saveBefore = s.lastSave;
        await t.tap(pill);
        expect(s.lastSave, isNot(same(saveBefore)));
        await t.pump();
        expect(t.widget<CdPill>(pill).phase, SendFeedbackPhase.saving);
        await waitIo(() => pending != null, 'true platform local-write gate');
        await capture('publish-pending', 15);
        expect(find.byType(SendOutcomeFeedback), findsOneWidget);
        expect(
          t.widget<SendOutcomeFeedback>(find.byType(SendOutcomeFeedback)).phase,
          SendOutcomePhase.loading,
        );
        expect(find.text('发布成功'), findsNothing);
        pending!.complete();
        holdWrite = false;
        await waitIo(
          () => !route.isCurrent,
          'actual acknowledged local publish returns without waiting animation',
        );
        await capture('publish-ack-return', 32);
        expect(s.posts.where((p) => p.body == payload).length, 1);
        expect(writes, countBefore + 1);
        await qaSettle(t);
        expect(page, findsNothing);
        await t.tap(nav('我的'));
        expect(home.index, HomeShell.profile);
        await capture('profile-actual', 20);
        await qaSettle(t);
        expect(find.byType(XProfilePage).hitTestable(), findsOneWidget);
        final avatar = find.byKey(const Key('profile-live-avatar'));
        expect(avatar, findsOneWidget);
        expect(
          t.getRect(avatar).width,
          greaterThanOrEqualTo(80),
          reason: 'real expanded top avatar, not an unrelated post avatar',
        );
        expect(find.text('@rdfzer').hitTestable(), findsWidgets);
        await capture('profile-actual', 8);
        for (final entry in order.entries) {
          scenes.add({
            'chapter': entry.key,
            'virtual_step_us': step.inMicroseconds,
            'frames': entry.value,
            'pattern': 'overall-${entry.key}-%03d.png',
          });
        }
        if (rootDir != null) {
          await t.runAsync(() async {
            rootDir.createSync(recursive: true);
            final file = File(
              '${rootDir.path}/overall-continuous-manifest.json',
            );
            await file.writeAsString(
              jsonEncode({
                'source':
                    'actual ForumApp local UI, same route tree; no real Android FPS or network',
                'scenes': scenes,
                'true_writes': writes - countBefore,
                'records': 1,
              }),
            );
          });
        }
        expect(t.takeException(), isNull);
        print(
          'OVERALL_ACTUAL_JOURNEY scenes=${jsonEncode(scenes)} writes=1 record=1 nativeEditorSame=true',
        );
      } finally {
        if (pending != null && !pending!.isCompleted) pending!.complete();
        semantics.dispose();
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        appearance.dispose();
        s.dispose();
        messenger.setMockMethodCallHandler(channel, null);
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

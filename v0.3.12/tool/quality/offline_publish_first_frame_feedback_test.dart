// Actual local publish feedback must not wait for any animation. Injected
// disk replies are intentional; no real data or hardware FPS claim.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/compose_detail/cd_common.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'advanced_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final narrow in [false, true]) {
    testWidgets(
      'actual publish starts at pointer release and true ACK owns result ${narrow ? '320/200' : '396'}',
      (t) async {
        advancedViewport(t, narrow: narrow);
        await advancedCjk(t);
        final root = GlobalKey();
        const channel = MethodChannel('campus.local');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final attempts = <Completer<void>>[];
        var hold = false;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'read') return '{}';
          if (call.method == 'save' && hold) {
            final gate = Completer<void>();
            attempts.add(gate);
            await gate.future;
          }
          return null;
        });
        final s = ForumStore(channel: channel);
        await s.load();
        final appearance = AppearanceController.memory(initialDark: !narrow);
        final report = <Map<String, Object?>>[];
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: s, appearance: appearance),
            ),
          );
          await t.pump();
          await t.pumpAndSettle();
          final compose = find.byKey(const Key('nav-compose')).hitTestable();
          expect(compose, findsOneWidget);
          final navigator = Navigator.of(t.element(compose));
          expect(navigator.canPop(), isFalse);
          await t.tap(compose);
          expect(
            navigator.canPop(),
            isTrue,
            reason: 'real route push is dispatched synchronously on actual tap',
          );
          await t.pump();
          final firstMounted = find
              .byType(ComposeScreen, skipOffstage: false)
              .evaluate()
              .length;
          // The SDK Overlay can build a new entry in the next scheduled
          // frame. Do not advance any virtual animation time to reach it.
          await t.pump();
          expect(
            find.byType(ComposeScreen, skipOffstage: false),
            findsOneWidget,
          );
          final aperture = find.byKey(
            const Key('compose-aperture'),
            skipOffstage: false,
          );
          expect(aperture, findsOneWidget);
          final clip = t.widget<ClipRRect>(aperture);
          expect(
            clip.clipper!.getClip(t.getSize(aperture)).height,
            lessThan(50),
            reason:
                'the route is mounted at the initial aperture, before the entry animation',
          );
          print(
            'RDFZ_COMPOSE_DISPATCH synchronous=true first_mount=$firstMounted second_zero_mount=1',
          );
          await t.pumpAndSettle();
          final editor = find.byType(EditableText).hitTestable().last;
          final route = ModalRoute.of(t.element(editor))!;
          const text = '合成真实保存延迟反馈';
          await t.enterText(editor, text);
          await t.pump();
          final pill = find.byType(CdPill).hitTestable();
          expect(pill, findsOneWidget);
          CdPill phase() => t.widget<CdPill>(pill);
          int records() => s.posts.where((p) => p.body == text).length;
          Future<void> shot(String name) async {
            if (Platform.environment['RDFZ_ADVANCED_QA_DIR'] != null)
              await advancedShot(
                t,
                root,
                name: '${narrow ? 'narrow' : 'ordinary'}-feedback-$name',
              );
          }

          Future<void> flushUntil(bool Function() yes, String reason) async {
            for (var i = 0; i < 80 && !yes(); i++) {
              // Only real isolate/IO time proceeds; the Flutter animation
              // clock stays at zero. A UI transition cannot unblock this loop.
              await t.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 8)),
              );
              await t.pump();
            }
            expect(yes(), isTrue, reason: reason);
          }

          Future<void> begin(int n) async {
            expect(phase().onTap, isNotNull);
            final previous = s.lastSave;
            await t.tap(
              pill,
            ); // actual press/release, no synthetic state mutation
            expect(
              s.lastSave,
              isNot(same(previous)),
              reason:
                  'saving is dispatched synchronously, before any animated frame',
            );
            expect(
              records(),
              1,
              reason:
                  'genuine provisional local transaction exists at pointer release',
            );
            await t.pump(); // zero-duration first render
            expect(phase().busy, isTrue);
            expect(phase().phase, SendFeedbackPhase.saving);
            expect(phase().onTap, isNull);
            expect(find.text('发布成功'), findsNothing);
            expect(route.isCurrent, isTrue);
            await flushUntil(
              () => attempts.length == n,
              'actual platform write requested without elapsed animation time',
            );
            await shot('pending-first-$n');
            await t.pump(const Duration(milliseconds: 170));
            expect(find.byType(SendOutcomeFeedback), findsOneWidget);
            expect(
              t
                  .widget<SendOutcomeFeedback>(find.byType(SendOutcomeFeedback))
                  .phase,
              SendOutcomePhase.loading,
            );
            expect(find.text('发布成功'), findsNothing);
            await shot('real-slow-loading-$n');
          }

          hold = true;
          await begin(1);
          // A new tap during a genuine pending operation cannot duplicate it.
          await t.tap(pill, warnIfMissed: false);
          await t.pump();
          expect(attempts.length, 1);
          expect(records(), 1);
          attempts[0].completeError(
            PlatformException(code: 'forced-test-disk-failure'),
          );
          await flushUntil(
            () => phase().phase == SendFeedbackPhase.failed,
            'actual failed write restores retry without waiting for an animation',
          );
          expect(records(), 0);
          expect(t.widget<EditableText>(editor).controller.text, text);
          expect(route.isCurrent, isTrue);
          await shot('failure-first');
          report.add({
            'action': 'failure',
            'writes': attempts.length,
            'draft_retained': true,
            'zero_animation_wait': true,
          });
          await begin(2);
          attempts[1].complete();
          await flushUntil(
            () => !route.isCurrent,
            'true acknowledged publish returns immediately, not after outcome animation',
          );
          expect(records(), 1);
          expect(attempts.length, 2);
          await t.pump();
          await shot('ack-first');
          report.add({
            'action': 'success',
            'writes': attempts.length,
            'records': records(),
            'zero_animation_wait': true,
          });
          await t.pumpAndSettle();
          expect(find.byType(ComposeScreen), findsNothing);
          expect(t.takeException(), isNull);
          print('RDFZ_PUBLISH_FIRST_FEEDBACK ${jsonEncode(report)}');
        } finally {
          for (final gate in attempts) {
            if (!gate.isCompleted) gate.complete();
          }
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          s.dispose();
          appearance.dispose();
          messenger.setMockMethodCallHandler(channel, null);
        }
      },
    );
  }
}

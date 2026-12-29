// Actual offline DirectMessages route under real Flutter viewInsets and
// local durable gate. We assert that the existing top outcome never hides
// identity/offline/header text or intercepts the following native action.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'advanced_test_support.dart';

bool get strict => Platform.environment['OFFLINE_DM_SAFE_HUD'] != '0';

class _Disk implements DirectMessageStorage {
  String? raw;
  Completer<void>? next;
  int writes = 0;
  @override
  Future<String?> read(String account) async => raw;
  @override
  Future<void> write(String account, String json) async {
    writes++;
    final gate = next;
    next = null;
    if (gate != null) await gate.future;
    raw = json;
  }
}

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      '0312 ${narrow ? "320/200 reduced high IME" : "ordinary"} actual private outcome placement, failure and retry',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        final pre = narrow ? 'narrow' : 'ordinary';
        final root = GlobalKey();
        final disk = _Disk();
        final channel = const MethodChannel('dm-safe-hud-0312.fixture');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        final forum = ForumStore(channel: channel);
        await forum.load();
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumScope(
              store: forum,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: buildXTheme(
                  brightness: narrow ? Brightness.dark : Brightness.light,
                ),
                navigatorObservers: [LocalReceiptNavigatorObserver()],
                home: Scaffold(
                  body: Builder(
                    builder: (context) => Center(
                      child: TextButton(
                        onPressed: () => DirectMessages.open(
                          context,
                          peerId: 'orbit',
                          storage: disk,
                        ),
                        child: const Text('真实私聊入口'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await qaSettle(t);
        final semantics = t.ensureSemantics();
        try {
          await t.tap(find.text('真实私聊入口'));
          await qaSettle(t);
          await t.tap(find.text('记录请求').hitTestable());
          await qaSettle(t);
          final dm = find.byType(DirectThreadPage);
          final store = t.widget<DirectThreadPage>(dm).store;
          final input = find.descendant(
            of: find.byKey(const ValueKey('direct-message-draft')),
            matching: find.byType(EditableText),
          );
          final send = find.descendant(
            of: find.byKey(const ValueKey('direct-message-save-local')),
            matching: find.byType(IconButton),
          );
          final card = find.byKey(const ValueKey('send-outcome-card'));
          final feedback = find.byType(SendOutcomeFeedback);
          final title = find.descendant(of: dm, matching: find.text('晚风与星轨'));
          // All factual header text is real. The compact strip actually
          // changes wording/height when the view's IME leaves less room.
          int headerOverlaps = 0;
          Future<Rect> check(String name, SendOutcomePhase phase) async {
            expect(feedback, findsOneWidget);
            expect(t.widget<SendOutcomeFeedback>(feedback).phase, phase);
            expect(title, findsOneWidget);
            final strips = [
              find.descendant(of: dm, matching: find.text('本机离线 · 未发送')),
              find.descendant(of: dm, matching: find.text('仅本机 · 未发送')),
              find.descendant(of: dm, matching: find.text('本机请求 · 未发送')),
            ];
            final strip = strips.singleWhere((x) => x.evaluate().isNotEmpty);
            final contact = [
              find.descendant(of: dm, matching: find.text('联系请求未发送')),
              find.descendant(of: dm, matching: find.textContaining('对方未收到')),
            ];
            final parts = [
              t.getRect(title),
              t.getRect(strip),
              for (final x in contact)
                if (x.evaluate().isNotEmpty) t.getRect(x.first),
            ];
            final headerBottom = parts.fold<double>(
              0,
              (a, b) => math.max(a, b.bottom),
            );
            final editor = t.getRect(input);
            final r = t.getRect(card);
            final intersects = parts.where((p) => p.overlaps(r)).length;
            headerOverlaps += intersects;
            print(
              'R9_HUD $pre $name phase=$phase card=$r headerBottom=$headerBottom editorTop=${editor.top} intersects=$intersects',
            );
            expect(r.height, greaterThanOrEqualTo(30));
            // Always retain the actual raw frame, even if an assertion
            // fails. Do not pass a transparent fallback as a visible HUD.
            final raster = await advancedShot(t, root, name: '$pre-$name');
            // Reduced motion exposes its true stage directly; actual raw
            // glyph ink proves the restored card is painted, not merely
            // geometrically positioned/semantically present.
            if (narrow) {
              final glyph = t.getRect(
                find.byKey(const ValueKey('send-outcome-glyph')),
              );
              var chroma = 0;
              for (var y = glyph.top.ceil(); y < glyph.bottom.floor(); y++) {
                for (var x = glyph.left.ceil(); x < glyph.right.floor(); x++) {
                  final c = raster.at(Offset(x + .5, y + .5));
                  if (math.max(c.r, math.max(c.g, c.b)) -
                          math.min(c.r, math.min(c.g, c.b)) >
                      .10)
                    chroma++;
                }
              }
              print('R94_PAINT $pre $name coloredGlyphInk=$chroma');
              if (strict) expect(chroma, greaterThanOrEqualTo(15));
            }
            final fullError = find.descendant(
              of: dm,
              matching: find.textContaining('草稿未被覆盖'),
            );
            final shortError = find.descendant(
              of: dm,
              matching: find.text('未保存，草稿仍在'),
            );
            if (strict) {
              expect(intersects, 0);
              expect(r.top - headerBottom, inInclusiveRange(2, 24));
              expect(r.bottom, lessThanOrEqualTo(editor.top - 2));
              final hidden = find.ancestor(
                of: card,
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Opacity &&
                      w.alwaysIncludeSemantics &&
                      w.opacity == 0,
                ),
              );
              expect(
                hidden,
                findsNothing,
                reason:
                    'the tested real 360dp IME must fit a complete visible HUD',
              );
              for (final e in [fullError, shortError]) {
                if (e.evaluate().isNotEmpty) {
                  expect(
                    r.bottom,
                    lessThanOrEqualTo(t.getRect(e.first).top - 1),
                  );
                }
              }
              if (narrow && phase == SendOutcomePhase.failure) {
                expect(shortError, findsOneWidget);
                final fullSemantics = find.ancestor(
                  of: shortError,
                  matching: find.byWidgetPredicate(
                    (w) =>
                        w is Semantics &&
                        (w.properties.label?.contains('草稿未被覆盖') ?? false),
                  ),
                );
                expect(fullSemantics, findsOneWidget);
                final tooltip = t.widget<IconButton>(send).tooltip;
                expect(tooltip, contains('草稿未被覆盖'));
                expect(t.getSize(send).shortestSide, greaterThanOrEqualTo(48));
              }
              if (phase == SendOutcomePhase.loading && name.contains('retry')) {
                expect(fullError, findsNothing);
                expect(shortError, findsNothing);
              }
            }
            // The compact contact status now keeps the original offline /
            // never-sent semantics and adds the real request's not-received /
            // not-accepted facts, instead of silently hiding those at high IME.
            final view = MediaQuery.of(t.element(dm));
            final remaining = view.size.height - view.viewInsets.bottom;
            final short =
                remaining < 400 ||
                remaining < 460 && view.textScaler.scale(16) > 24;
            final contactRecorded =
                store.thread('orbit')!.contact == DirectContact.localRequest;
            final compactContact = t.widget<Text>(strip).data == '本机请求 · 未发送';
            if (strict) expect(compactContact, short && contactRecorded);
            expect(
              find.bySemanticsLabel(
                compactContact
                    ? '本机体验，未连接服务，联系请求已记录，对方未收到、未同意，任何消息均未发送。'
                    : '本机体验，未连接服务，任何消息均未发送。',
              ),
              findsOneWidget,
            );
            return r;
          }

          const payload = '真实本机内容保留并可重试';
          await t.enterText(input, payload);
          await t.pump(const Duration(milliseconds: 260));
          await t.pump();
          await store.flush();
          await qaSettle(t);
          final native = t.element(input);
          expect(store.thread('orbit')!.draft, payload);
          final gate = disk.next = Completer<void>();
          final writes = disk.writes;
          await t.tap(send.hitTestable());
          await t.pump();
          expect(disk.next, isNull);
          expect(disk.writes, writes + 1);
          expect(store.thread('orbit')!.messages, isEmpty);
          expect(t.widget<IconButton>(send).onPressed, isNull);
          await t.pump(const Duration(milliseconds: 160));
          await t.pump(const Duration(milliseconds: 144));
          final first = await check(
            '01-real-pending',
            SendOutcomePhase.loading,
          );
          final firstEntry = t.element(feedback);
          // Real Flutter viewInsets, not a painted fake keyboard. The narrow
          // fixture's 360dp inset triggers actual compact header reflow.
          t.view.viewInsets = FakeViewPadding(bottom: narrow ? 720 : 560);
          await t.pump(const Duration(milliseconds: 16));
          await check('02a-pending-high-ime-first', SendOutcomePhase.loading);
          await t.pump();
          final ime = await check(
            '02-pending-high-ime',
            SendOutcomePhase.loading,
          );
          expect(t.element(feedback), same(firstEntry));
          expect(t.element(input), same(native));
          expect(store.thread('orbit')!.messages, isEmpty);
          print('R9_HUD_METRIC $pre firstY=${first.top} realImeY=${ime.top}');
          gate.completeError(StateError('actual disk failure fixture'));
          await t.pump();
          await t.pump();
          expect(store.thread('orbit')!.messages, isEmpty);
          expect(t.widget<EditableText>(input).controller.text, payload);
          expect(t.widget<IconButton>(send).onPressed, isNotNull);
          expect(t.element(feedback), same(firstEntry));
          await check('03-real-failure', SendOutcomePhase.failure);
          await t.pump(const Duration(milliseconds: 384));
          await check('04-failure-settled', SendOutcomePhase.failure);
          if (narrow) {
            // At a physically extreme 440dp keyboard inset the remaining
            // 280dp viewport cannot fit a whole overlay plus all real input
            // and error text. The old source may actually overflow here;
            // record its real exception, never accept it in the candidate.
            t.view.viewInsets = const FakeViewPadding(bottom: 880);
            await t.pump(const Duration(milliseconds: 16));
            await t.pump();
            // Collapse precisely the remaining actual history region, not
            // a guessed pixel height. At this metric the actual header,
            // error and editor can remain but the content has zero height.
            final explicit = find.byKey(
              const ValueKey('direct-feedback-content'),
            );
            final viewport = explicit.evaluate().isNotEmpty
                ? explicit
                : find
                      .ancestor(
                        of: find.text('暂无本机消息'),
                        matching: find.byType(Expanded),
                      )
                      .first;
            expect(viewport, findsOneWidget);
            if (strict) expect(explicit, findsOneWidget);
            final extra = t.getSize(viewport).height * t.view.devicePixelRatio;
            final inset = 880 + extra;
            t.view.viewInsets = FakeViewPadding(bottom: inset);
            await t.pump(const Duration(milliseconds: 16));
            await t.pump();
            final contentHeight = t.getSize(viewport).height;
            final visibleBottom =
                t.view.physicalSize.height / t.view.devicePixelRatio -
                inset / t.view.devicePixelRatio;
            final oldOverflow = t.takeException();
            final hidden = find.ancestor(
              of: card,
              matching: find.byWidgetPredicate(
                (w) =>
                    w is Opacity && w.alwaysIncludeSemantics && w.opacity == 0,
              ),
            );
            final tickerOff = find.ancestor(
              of: card,
              matching: find.byWidgetPredicate(
                (w) => w is TickerMode && !w.enabled,
              ),
            );
            final actualSave = t.widget<IconButton>(send);
            print(
              'R93_EXTREME contentHeight=$contentHeight visibleBottom=$visibleBottom '
              'oldOverflow=$oldOverflow hidden=${hidden.evaluate().length} '
              'tickerOff=${tickerOff.evaluate().length} editor=${t.getRect(input)} '
              'retry=${t.getRect(send)}',
            );
            await advancedShot(t, root, name: '$pre-04b-extreme-real-inline');
            if (strict) {
              expect(oldOverflow, isNull);
              expect(contentHeight, lessThanOrEqualTo(.5));
              expect(hidden, findsOneWidget);
              expect(tickerOff, findsWidgets);
              expect(actualSave.onPressed, isNotNull);
              expect(actualSave.tooltip, contains('草稿未被覆盖'));
              expect(send.hitTestable(), findsOneWidget);
              expect(
                t.getRect(input).bottom,
                lessThanOrEqualTo(visibleBottom + .5),
              );
              expect(
                t.getRect(send).bottom,
                lessThanOrEqualTo(visibleBottom + .5),
              );
              expect(t.widget<EditableText>(input).controller.text, payload);
            }
            t.view.viewInsets = const FakeViewPadding(bottom: 720);
            await t.pump(const Duration(milliseconds: 16));
            // On the very first new actual layout, restore the same truthful
            // card. Neither a stale previous-frame key nor a second response
            // may be required to redisplay it.
            expect(t.element(feedback), same(firstEntry));
            await check('04c-extreme-restored-first', SendOutcomePhase.failure);
            await t.pump();
            expect(t.element(feedback), same(firstEntry));
            await check('04d-extreme-restored', SendOutcomePhase.failure);
          }
          expect(send.hitTestable(), findsOneWidget);
          expect(t.getSize(send).shortestSide, greaterThanOrEqualTo(48));
          final retry = disk.next = Completer<void>();
          await t.tap(send.hitTestable());
          await t.pump();
          expect(disk.next, isNull);
          expect(store.thread('orbit')!.messages, isEmpty);
          await t.pump(const Duration(milliseconds: 160));
          await t.pump(const Duration(milliseconds: 144));
          await check('05-real-retry-high-ime', SendOutcomePhase.loading);
          final retryEntry = t.element(feedback);
          expect(identical(retryEntry, firstEntry), isFalse);
          t.view.viewInsets = const FakeViewPadding();
          await t.pump(const Duration(milliseconds: 16));
          await check(
            '06a-retry-keyboard-closed-first',
            SendOutcomePhase.loading,
          );
          await t.pump();
          await check('06-retry-keyboard-closed', SendOutcomePhase.loading);
          expect(t.element(feedback), same(retryEntry));
          retry.complete();
          await t.pump();
          await t.pump();
          expect(
            store.thread('orbit')!.messages.single.state,
            DirectMessageState.localPending,
          );
          expect(t.element(feedback), same(retryEntry));
          await check('07-real-ack-first', SendOutcomePhase.success);
          await t.pump(const Duration(milliseconds: 384));
          await check('08-real-ack-settled', SendOutcomePhase.success);
          expect(find.text('已发送'), findsNothing);
          final latest = find.byKey(
            ValueKey(store.thread('orbit')!.messages.single.id),
          );
          final cancel = find
              .descendant(
                of: latest,
                matching: find.widgetWithText(TextButton, '取消'),
              )
              .hitTestable();
          expect(cancel, findsOneWidget);
          expect(t.getSize(cancel).shortestSide, greaterThanOrEqualTo(48));
          // A still-visible success must never intercept the next real input.
          await t.tap(input.hitTestable());
          expect(t.element(input), same(native));
          await t.tap(cancel);
          await qaSettle(t);
          expect(
            store.thread('orbit')!.messages.single.state,
            DirectMessageState.cancelledLocally,
          );
          await advancedShot(t, root, name: '$pre-09-actual-cancel');
          // A genuinely fast local write skips the anti-flash pending loop.
          // It must still show the truthful result at the same safe content
          // placement and not wait for the previous HUD's exit.
          await t.enterText(input, '很快保存也不盖标题');
          await t.pump(const Duration(milliseconds: 260));
          await t.pump();
          await store.flush();
          await t.tap(send.hitTestable());
          await t.pump();
          await t.pump();
          expect(store.thread('orbit')!.messages, hasLength(2));
          expect(
            store.thread('orbit')!.messages.last.state,
            DirectMessageState.localPending,
          );
          expect(
            t.widget<SendOutcomeFeedback>(feedback).phase,
            SendOutcomePhase.success,
          );
          await check('10-fast-actual-success', SendOutcomePhase.success);
          await t.tap(find.byType(BackButton).hitTestable().first);
          await qaSettle(t);
          expect(feedback, findsNothing);
          expect(dm, findsNothing);
          if (!strict)
            expect(
              headerOverlaps,
              greaterThan(0),
              reason: 'unmodified R4 really covers factual header text',
            );
        } finally {
          semantics.dispose();
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          await t.pump(const Duration(milliseconds: 550));
          forum.dispose();
          messenger.setMockMethodCallHandler(channel, null);
        }
      },
    );
  }
}

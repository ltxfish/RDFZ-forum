// Actual root ForumApp route interaction and per-paint latency. Virtual
// widget-test clock is explicitly not device frame time. No direct Nav
// push/pop is used for the measured actions. Actual pointer, route, ink,
// target hit and completion are measured independently.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/widgets/x_home_scaffold.dart';
import 'package:tweaxy/widgets/motion/page_return.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'advanced_test_support.dart';

final _fast = Platform.environment['RDFZ_ROUTE_DURATION_FAST'] == '1';

void main() {
  for (final spec in [
    (
      name: 'ordinary-light-vivid',
      narrow: false,
      dark: false,
      mode: MotionStyle.vivid,
    ),
    (
      name: 'ordinary-dark-quick',
      narrow: false,
      dark: true,
      mode: MotionStyle.quick,
    ),
    (
      name: 'narrow-dark-vivid',
      narrow: true,
      dark: true,
      mode: MotionStyle.vivid,
    ),
    (
      name: 'narrow-light-reduced',
      narrow: true,
      dark: false,
      mode: MotionStyle.off,
    ),
  ]) {
    testWidgets(
      'actual short reading turn pointer, live hit and original anchor ${spec.name}',
      (t) async {
        advancedViewport(
          t,
          narrow: spec.narrow,
          reduced: spec.mode == MotionStyle.off,
        );
        await advancedCjk(t);
        final channel = MethodChannel('offline.latency.${spec.name}');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final now = DateTime.utc(2026, 12, 28, 4);
        final store = ForumStore(channel: channel, clock: () => now);
        await store.load();
        final seeds = store.posts.toList();
        store.posts
          ..clear()
          ..addAll([
            for (final (i, p) in seeds.indexed)
              Post(
                id: p.id,
                authorId: p.authorId,
                body: p.body,
                board: p.board,
                classId: p.classId,
                publication: p.publication,
                groupId: p.groupId,
                photos: p.images,
                videoFile: p.videoFile,
                files: p.files,
                timeLabel: p.timeLabel,
                at: now.subtract(Duration(minutes: i)).millisecondsSinceEpoch,
                replyCount: p.replyCount,
                reposts: p.reposts,
                likes: p.likes,
                views: p.views,
                liked: p.liked,
                reposted: p.reposted,
                bookmarked: p.bookmarked,
                mine: p.mine,
              ),
          ]);
        final appearance = AppearanceController.memory(initialDark: spec.dark)
          ..setMotion(spec.mode);
        final boundary = GlobalKey();
        final semantics = t.ensureSemantics();
        final trace = <Map<String, Object?>>[];
        const id = 's1';
        const step = Duration(microseconds: 16667);
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          final home = find.byType(HomeShell);
          final scroll = find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .hitTestable()
              .first;
          final originalScroll = t.state<ScrollableState>(scroll);
          originalScroll.position.jumpTo(64);
          await t.pump();
          // Finish setup-only chrome motion before measuring a user's real tap.
          await qaSettle(t);
          final tile = find.byWidgetPredicate(
            (w) => w is PostTile && w.data.id == id,
          );
          if (tile.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              tile,
              140,
              scrollable: scroll,
              maxScrolls: 20,
            );
            await qaSettle(t);
          }
          if (tile.hitTestable().evaluate().isEmpty) {
            await Scrollable.ensureVisible(
              t.element(tile.first),
              alignment: .45,
              duration: Duration.zero,
            );
            await t.pump();
          }
          // The same actual image has decoded in both versions before the
          // measured interaction, not an unrecorded blank during source setup.
          final pixels = find.descendant(
            of: tile,
            matching: find.byWidgetPredicate(
              (w) => w is RawImage && w.image != null,
            ),
          );
          for (var i = 0; i < 24 && pixels.evaluate().isEmpty; i++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await t.pump();
          }
          expect(
            pixels,
            findsWidgets,
            reason:
                'Actual authorized source photo must have rendered before measured body tap',
          );
          await qaSettle(t);
          expect(tile.hitTestable(), findsOneWidget);
          final source = t.element(tile.hitTestable().first);
          final chrome = t.state<XHomeScaffoldState>(
            find.byType(XHomeScaffold).hitTestable().first,
          );
          final originalChrome = chrome.progress.value;
          final scrollBefore = originalScroll.position.pixels;
          final sourceRect = t.getRect(tile.hitTestable().first);
          final tileData = t.widget<PostTile>(tile.hitTestable().first).data;
          final body = find
              .descendant(
                of: tile,
                matching: find.text(tileData.text, findRichText: true),
              )
              .hitTestable();
          if (body.evaluate().isEmpty) {
            // The actual tile tap is measured rather than inventing a hidden
            // locator; avoid media/action area: use visible card near its header.
            fail('No actual visible post body target for measured pointer');
          }
          final bodyTarget = body.first;
          final sourceBodyRect = t.getRect(bodyTarget);
          final rootShot = await advancedShot(
            t,
            boundary,
            name: 'source-before',
          );
          final homeState = t.state<HomeShellState>(home);
          final contact = await t.startGesture(t.getCenter(bodyTarget));
          await t.pump(const Duration(milliseconds: 16));
          final pressed = await advancedShot(
            t,
            boundary,
            name: 'source-pressed',
          );
          final sourceInkChanged = pressed.changedIn(
            rootShot,
            t.getRect(bodyTarget),
          );
          await contact.up();
          final detail = find.byType(PostDetailScreen);
          ModalRoute<dynamic>? route;
          final screen =
              Offset.zero &
              Size(rootShot.width.toDouble(), rootShot.height.toDouble());
          final titleRect = Rect.fromLTWH(0, 24, screen.width, 48);
          final pushShots =
              <
                ({
                  int us,
                  AdvancedShot shot,
                  Rect? title,
                  Rect? textRect,
                  int bodyInk,
                  int titleInk,
                  bool hit,
                  bool replyHit,
                  bool current,
                  bool painted,
                  bool settled,
                })
              >[];
          int ink(AdvancedShot image, Rect? box) {
            if (box == null) return 0;
            final rect = box.intersect(screen);
            if (rect.isEmpty) return 0;
            int n = 0;
            for (var y = rect.top.ceil(); y < rect.bottom.floor(); y++) {
              for (var x = rect.left.ceil(); x < rect.right.floor(); x++) {
                final l = image.lumaOf(Offset(x + .5, y + .5));
                final contrast = spec.dark ? (l + .05) / .05 : 1.05 / (l + .05);
                if (contrast >= 4.5) n++;
              }
            }
            return n;
          }

          bool paintOwned(Finder target, {bool returnStyle = false}) {
            if (target.evaluate().isEmpty) return false;
            final turns = find
                .ancestor(
                  of: target.first,
                  matching: find.byType(ForumPageTurn),
                )
                .evaluate();
            return turns.isNotEmpty &&
                turns.every((e) {
                  final w = e.widget as ForumPageTurn;
                  final strength = ForumPageTurn.paintedShadeStrength(
                    e.findRenderObject()!,
                  );
                  final pose = PageReturnMotion.pose(
                    w.page,
                    w.cover,
                    shadeStrength: strength,
                  );
                  if (pose.visible && pose.shade > 1e-6) {
                    expect(
                      strength,
                      returnStyle ? .94 : .24,
                      reason:
                          'Actual completed return restores original ink, forward remains readable',
                    );
                  }
                  return pose.visible;
                });
          }

          Future<bool> pumpActual(Duration d) async {
            bool actual = false;
            t.binding.addPostFrameCallback((_) => actual = true);
            await t.pump(d);
            return actual;
          }

          for (var i = 0; i <= 34; i++) {
            if (!await pumpActual(i == 0 ? Duration.zero : step)) continue;
            final ms = i * step.inMicroseconds;
            final shot = await advancedShot(
              t,
              boundary,
              name: 'push-${i.toString().padLeft(3, '0')}',
            );
            if (detail.evaluate().isNotEmpty)
              route = ModalRoute.of(t.element(detail.first));
            final title = find.descendant(
              of: detail,
              matching: find.text('帖子'),
            );
            final actualBody = find.descendant(
              of: detail,
              matching: find.text(tileData.text, findRichText: true),
            );
            final back = find
                .descendant(of: detail, matching: find.byType(BackButton))
                .hitTestable();
            final reply = find
                .descendant(of: detail, matching: find.byTooltip('回复'))
                .hitTestable();
            final tr = title.evaluate().isEmpty ? null : t.getRect(title.first);
            final br = actualBody.evaluate().isEmpty
                ? null
                : t.getRect(actualBody.first);
            pushShots.add((
              us: ms,
              shot: shot,
              title: tr,
              textRect: br,
              bodyInk: ink(shot, br),
              titleInk: ink(shot, tr),
              hit: back.evaluate().isNotEmpty,
              replyHit: reply.evaluate().isNotEmpty,
              current: route?.isCurrent ?? false,
              painted: paintOwned(detail),
              settled: route?.animation?.status == AnimationStatus.completed,
            ));
          }
          expect(route, isNotNull);
          expect(route!.isCurrent, isTrue);
          expect(route, isA<ForumMaterialPageRoute<dynamic>>());
          final expectedEnter = switch (spec.mode) {
            MotionStyle.vivid => _fast ? 210 : 260,
            MotionStyle.quick => 190,
            MotionStyle.off => 0,
          };
          final expectedExit = switch (spec.mode) {
            MotionStyle.vivid => 220, // Restored original completed return.
            MotionStyle.quick => 160,
            MotionStyle.off => 0,
          };
          expect(route.transitionDuration.inMilliseconds, expectedEnter);
          expect(route.reverseTransitionDuration.inMilliseconds, expectedExit);
          expect(route.animation!.status, AnimationStatus.completed);
          expect(pushShots, isNotEmpty);
          final settled = pushShots.last;
          expect(settled.titleInk, greaterThan(0));
          expect(settled.bodyInk, greaterThan(0));
          expect(settled.hit, isTrue);
          int? first(
            List<
              ({
                int us,
                AdvancedShot shot,
                Rect? title,
                Rect? textRect,
                int bodyInk,
                int titleInk,
                bool hit,
                bool replyHit,
                bool current,
                bool painted,
                bool settled,
              })
            >
            xs,
            bool Function(
              ({
                int us,
                AdvancedShot shot,
                Rect? title,
                Rect? textRect,
                int bodyInk,
                int titleInk,
                bool hit,
                bool replyHit,
                bool current,
                bool painted,
                bool settled,
              })
              q,
            )
            pred,
          ) {
            for (final q in xs) {
              if (pred(q)) return q.us;
            }
            return null;
          }

          final metrics = <String, Object?>{
            'mode': spec.mode.name,
            'size': spec.narrow ? '320/200' : '396',
            'dark': spec.dark,
            'capture_step_us': step.inMicroseconds,
            'ink_contrast_threshold': 4.5,
            'first_actual_destination_paint_owner_us': first(
              pushShots,
              (q) => q.current && q.painted,
            ),
            'visual_pointer_down_body_changed_pixels': sourceInkChanged,
            'first_actual_current_route_us': first(pushShots, (q) => q.current),
            'first_actual_pixel_feedback_us': first(
              pushShots,
              (q) => q.shot.changedIn(rootShot, titleRect) > 20,
            ),
            'first_actual_readable_title_and_body_us': first(
              pushShots,
              (q) =>
                  q.current &&
                  q.painted &&
                  q.titleInk >= settled.titleInk * .65 &&
                  q.bodyInk >= settled.bodyInk * .65,
            ),
            'first_actual_back_hit_us': first(
              pushShots,
              (q) => q.current && q.hit,
            ),
            'first_actual_reply_hit_us': first(
              pushShots,
              (q) => q.current && q.replyHit,
            ),
            'first_actual_route_completed_paint_us': first(
              pushShots,
              (q) => q.settled,
            ),
            'virtual_not_device_fps': true,
          };
          for (final q in pushShots)
            trace.add({
              'phase': 'push',
              'us': q.us,
              'titleInk': q.titleInk,
              'bodyInk': q.bodyInk,
              'backHit': q.hit,
              'replyHit': q.replyHit,
              'current': q.current,
              'actual_paint_owner': q.painted,
              'completed': q.settled,
            });
          final backFinder = find
              .descendant(of: detail, matching: find.byType(BackButton))
              .hitTestable();
          expect(backFinder, findsOneWidget);
          final startPop = await advancedShot(
            t,
            boundary,
            name: 'detail-before-back',
          );
          await t.tap(backFinder);
          int? popFirst, homeHit, homeReadable, fullyRemoved, homeOwner;
          final originalStill = ink(rootShot, sourceBodyRect);
          expect(originalStill, greaterThan(0));
          for (var i = 0; i <= 34; i++) {
            if (!await pumpActual(i == 0 ? Duration.zero : step)) continue;
            final us = i * step.inMicroseconds;
            final shot = await advancedShot(
              t,
              boundary,
              name: 'pop-${i.toString().padLeft(3, '0')}',
            );
            if (popFirst == null && shot.changedIn(startPop, titleRect) > 20)
              popFirst = us;
            final hit = tile.hitTestable().evaluate().length == 1;
            final isSame =
                tile.evaluate().length == 1 &&
                identical(t.element(tile.first), source);
            if (hit && isSame && homeHit == null) homeHit = us;
            final owner = isSame && paintOwned(tile, returnStyle: true);
            if (owner && homeOwner == null) homeOwner = us;
            final actualSourceBody = find.descendant(
              of: tile,
              matching: find.text(tileData.text, findRichText: true),
            );
            final actualSourceBodyRect = actualSourceBody.evaluate().isEmpty
                ? null
                : t.getRect(actualSourceBody.first);
            final actualSourceBodyInk = ink(shot, actualSourceBodyRect);
            if (owner &&
                homeReadable == null &&
                actualSourceBody.evaluate().isNotEmpty &&
                ink(shot, t.getRect(actualSourceBody.first)) >=
                    originalStill * .65)
              homeReadable = us;
            final removed = detail.evaluate().isEmpty;
            if (removed && fullyRemoved == null) fullyRemoved = us;
            trace.add({
              'phase': 'pop',
              'us': us,
              'sameSourceElement': isSame,
              'actual_paint_owner': owner,
              'original_chrome_progress': originalChrome,
              'live_chrome_progress': chrome.progress.value,
              'source_body_rect': actualSourceBodyRect?.toString(),
              'original_body_rect': sourceBodyRect.toString(),
              'source_body_ink': actualSourceBodyInk,
              'original_body_ink': originalStill,
              'sourceHit': hit,
              'routeRemoved': removed,
            });
          }
          expect(detail, findsNothing);
          expect(t.state<HomeShellState>(home), same(homeState));
          expect(t.state<ScrollableState>(scroll), same(originalScroll));
          expect(originalScroll.position.pixels, closeTo(scrollBefore, .001));
          expect(
            chrome.progress.value,
            closeTo(originalChrome, .001),
            reason:
                'Original stable reading chrome state returns, not just list coordinates',
          );
          expect(tile.hitTestable(), findsOneWidget);
          expect(t.element(tile.hitTestable().first), same(source));
          expect(
            t.getRect(tile.hitTestable().first).top,
            closeTo(sourceRect.top, .1),
          );
          metrics.addAll({
            'route_enter_duration_ms': expectedEnter,
            'route_exit_duration_ms': expectedExit,
            'return_first_actual_feedback_us': popFirst,
            'return_first_source_hit_us': homeHit,
            'return_first_source_paint_owner_us': homeOwner,
            'return_first_source_readable_us': homeReadable,
            'return_route_removed_us': fullyRemoved,
            'original_read_anchor_unchanged': true,
          });
          debugPrint('RDFZ_ROUTE_LATENCY ' + jsonEncode(metrics));
          debugPrint('RDFZ_ROUTE_LATENCY_TRACE ' + jsonEncode(trace));
          expect(metrics['first_actual_current_route_us'], isNotNull);
          expect(metrics['first_actual_readable_title_and_body_us'], isNotNull);
          expect(homeHit, isNotNull);
          expect(fullyRemoved, isNotNull);
          expect(homeOwner, isNotNull);
          expect(homeReadable, isNotNull);
          if (_fast && spec.mode == MotionStyle.vivid) {
            expect(
              metrics['first_actual_readable_title_and_body_us'] as int,
              lessThanOrEqualTo(140000),
              reason:
                  'Real readable body must arrive earlier, not merely a shorter route number',
            );
            expect(
              homeHit!,
              lessThanOrEqualTo(expectedExit * 1000 + step.inMicroseconds),
              reason:
                  'Original 220ms return must be genuinely hit-testable with the same reading anchor',
            );
          }
          if (Platform.environment['RDFZ_ROUTE_SHADE_NEW'] == '1') {
            // The forward low-shade readability assertion is unchanged.
            // Preserve and report (not pass off as a success) the old R6
            // return first-owner hypothesis after restoring original ink.
            debugPrint(
              'ORIGINAL_TG_RETURN priorR6FirstOwnerReadabilityMet=' +
                  (homeReadable! <= homeOwner! + step.inMicroseconds)
                      .toString(),
            );
            final firstRead =
                metrics['first_actual_readable_title_and_body_us'] as int;
            final firstHit = metrics['first_actual_back_hit_us'] as int;
            expect(
              firstRead,
              lessThanOrEqualTo(firstHit + step.inMicroseconds),
              reason:
                  'Actual already-clickable destination must have readable contrast, not visible pale empty controls',
            );
            expect(
              homeReadable,
              lessThanOrEqualTo(fullyRemoved!),
              reason:
                  'Original stronger return paper must settle to real readable body, with the same anchor',
            );
          }
        } finally {
          semantics.dispose();
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          appearance.dispose();
          store.dispose();
        }
      },
    );
  }
  testWidgets('actual fullscreen compose keeps its vertical route clock', (
    t,
  ) async {
    advancedViewport(t);
    await advancedCjk(t);
    final oldPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel('offline.route.fullscreen.guard');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? '{}' : null,
    );
    final store = ForumStore(channel: channel);
    await store.load();
    final appearance = AppearanceController.memory(
      initialDark: false,
      welcomePending: false,
    )..setMotion(MotionStyle.vivid);
    final root = GlobalKey();
    try {
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: ForumApp(store: store, appearance: appearance),
        ),
      );
      await qaSettle(t);
      final home = find.byType(HomeShell);
      final homeState = t.state<HomeShellState>(home);
      final compose = find.byType(ComposeScreen);
      final trigger = find.byKey(const Key('nav-compose')).hitTestable();
      expect(trigger, findsOneWidget);
      await t.tap(trigger);
      await t.pump();
      for (int i = 0; i < 3 && compose.evaluate().isEmpty; i++) {
        await t.pump();
      }
      expect(compose, findsOneWidget);
      final route = ModalRoute.of(t.element(compose))!;
      expect(route, isA<ForumMaterialPageRoute<dynamic>>());
      expect((route as PageRoute<dynamic>).fullscreenDialog, isTrue);
      expect(route.transitionDuration.inMilliseconds, 260);
      expect(route.reverseTransitionDuration.inMilliseconds, 220);
      await t.pump(const Duration(milliseconds: 80));
      expect(route.animation!.value, inExclusiveRange(0, 1));
      await advancedShot(t, root, name: 'compose-clock-incoming');
      await qaSettle(t);
      expect(route.animation!.status, AnimationStatus.completed);
      expect(compose, findsOneWidget);
      expect(
        find
            .descendant(of: compose, matching: find.byType(EditableText))
            .hitTestable(),
        findsWidgets,
        reason:
            'Actual native editor is usable after its unchanged modal journey',
      );
      final cancel = find
          .descendant(of: compose, matching: find.byTooltip('取消'))
          .hitTestable();
      expect(cancel, findsOneWidget);
      await t.tap(cancel);
      await t.pump();
      expect(route.isCurrent, isFalse);
      expect(route.animation!.status, AnimationStatus.reverse);
      await qaSettle(t);
      expect(compose, findsNothing);
      expect(t.state<HomeShellState>(home), same(homeState));
      expect(trigger, findsOneWidget);
      debugPrint(
        'R5 MODAL CLOCK actual route=260/220 original native full editor preserved',
      );
    } finally {
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      appearance.dispose();
      store.dispose();
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = oldPlatform;
    }
  });
}

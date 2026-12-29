// Reference-motivated Android predictive Back: actual Settings → Appearance.
// The channel is the SDK's real callback, driven here by deterministic test
// values; the phone's gesture arrow, physical FPS and touch timing are not simulated.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/pages/saved_posts.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'advanced_test_support.dart';

const dt = Duration(microseconds: 16667);
final candidate = Platform.environment['RDFZ_NATIVE_CARD_STAGE'] != 'before';
final redesigned =
    candidate &&
    Platform.environment['RDFZ_NATIVE_CARD_REDO_STAGE'] != 'before';
Finder settings({bool offstage = false}) =>
    find.byType(SettingsPrivacyPage, skipOffstage: !offstage);
Finder appearance({bool offstage = false}) =>
    find.byType(AppearanceSettingsPage, skipOffstage: !offstage);
Finder row({bool offstage = false}) =>
    find.byKey(const Key('appearance-custom-entry'), skipOffstage: !offstage);
List<double> values(Rect r) => [r.left, r.top, r.width, r.height];

Future<Object?> nativeBack(
  WidgetTester t,
  String method, {
  double? progress,
  int edge = 1,
  bool button = false,
  double y = .625,
}) async {
  const codec = StandardMethodCodec();
  ByteData? reply;
  final viewport = t.view.physicalSize;
  final width = viewport.width;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        'flutter/backgesture',
        codec.encodeMethodCall(
          MethodCall(
            method,
            button
                ? {'progress': 0.0, 'touchOffset': null, 'swipeEdge': 0}
                : progress == null
                ? null
                : {
                    'progress': progress,
                    'touchOffset': <double>[
                      edge == 1
                          ? width - 11 - (width - 22) * progress
                          : 11 + (width - 22) * progress,
                      viewport.height * y,
                    ],
                    'swipeEdge': edge,
                  },
          ),
        ),
        (b) => reply = b,
      );
  return reply == null ? null : codec.decodeEnvelope(reply!);
}

void rectNear(Rect a, Rect b, {double tolerance = .025}) {
  for (var i = 0; i < 4; i++) {
    expect(values(a)[i], closeTo(values(b)[i], tolerance));
  }
}

int changedPixels(AdvancedShot a, AdvancedShot b, Rect rect) =>
    a.changedIn(b, rect, threshold: 8);

void main() {
  for (final spec in [
    (name: '396-dark', narrow: false, reduced: false, edge: 1),
    (name: '320-200-light', narrow: true, reduced: false, edge: 0),
    (name: '320-200-reduced', narrow: true, reduced: true, edge: 1),
  ]) {
    testWidgets(
      'actual Android predictive card settings appearance ${spec.name}',
      (t) async {
        advancedViewport(t, narrow: spec.narrow, reduced: spec.reduced);
        t.view.systemGestureInsets = const FakeViewPadding(left: 44, right: 44);
        await advancedCjk(t);
        final sem = t.ensureSemantics();
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const local = MethodChannel('campus.local');
        messenger.setMockMethodCallHandler(
          local,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(local, null));
        final store = ForumStore();
        await store.load();
        final ac = AppearanceController.memory(
          initialDark: !spec.narrow,
          welcomePending: false,
        )..setMotion(spec.reduced ? MotionStyle.off : MotionStyle.vivid);
        final root = GlobalKey();
        final records = <Map<String, Object?>>[];
        Future<AdvancedShot> shot(String n) =>
            advancedShot(t, root, name: '${spec.name}-$n');
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: ac),
            ),
          );
          await qaSettle(t);
          final realRoot = t.element(find.byType(HomeShell));
          await t.tap(find.byTooltip('打开个人菜单').hitTestable().first);
          await qaSettle(t);
          final drawer = find.byType(Drawer, skipOffstage: false);
          final entry = find.descendant(of: drawer, matching: find.text('设置'));
          if (entry.evaluate().isEmpty) {
            await t.scrollUntilVisible(
              entry,
              160,
              scrollable: find
                  .descendant(of: drawer, matching: find.byType(Scrollable))
                  .first,
            );
          }
          await t.ensureVisible(entry);
          await qaSettle(t);
          expect(entry.hitTestable(), findsOneWidget);
          await t.tap(entry.hitTestable());
          await qaSettle(t);
          final source = t.element(settings());
          final parentRoute = ModalRoute.of(source)!;
          final pv = find
              .descendant(of: settings(), matching: find.byType(Scrollable))
              .first;
          final parentScroll = t.state<ScrollableState>(pv).position;
          if (row().evaluate().isEmpty)
            await t.scrollUntilVisible(row(), 90, scrollable: pv);
          await t.ensureVisible(row());
          await qaSettle(t);
          expect(row().hitTestable(), findsOneWidget);
          final anchor = parentScroll.pixels;
          final sourceRect = t.getRect(settings());
          final parentShot = await shot('parent-original');
          expect(
            t.semantics.simulatedAccessibilityTraversal().where(
              (n) => n.label.contains('你的账号'),
            ),
            isNotEmpty,
          );
          final parentRow = t.getRect(row());
          Future<ModalRoute<dynamic>> open() async {
            expect(row().hitTestable(), findsOneWidget);
            await t.tap(row().hitTestable());
            await qaSettle(t);
            expect(appearance(), findsOneWidget);
            final route = ModalRoute.of(t.element(appearance()))!;
            expect(route.animation!.value, 1);
            expect(route.isCurrent, isTrue);
            return route;
          }

          var route = await open();
          final top = t.element(appearance());
          final initial = t.getRect(appearance());
          final baselineShot = await shot('child-initial');
          final width = initial.width, height = initial.height;
          Future<Rect?> sample(String name, int ordinal) async {
            final current = appearance(offstage: true).evaluate().isNotEmpty;
            final r = current ? t.getRect(appearance(offstage: true)) : null;
            final bg = settings(offstage: true).evaluate().isNotEmpty
                ? t.getRect(settings(offstage: true))
                : null;
            final pixels = await shot(
              '$name-${ordinal.toString().padLeft(3, '0')}',
            );
            // Read the genuine stationary parent's exposed color at the
            // same coordinates, excluding the moving front and dark pixels.
            double luminance = 0;
            int exposedSamples = 0;
            if (r != null && candidate) {
              final covered = r.inflate(2);
              for (var y = 2; y < height - 2; y += 3) {
                for (var x = 2; x < width - 2; x += 3) {
                  final point = Offset(x.toDouble(), y.toDouble());
                  if (covered.contains(point)) continue;
                  final source = parentShot.at(point);
                  final current = pixels.at(point);
                  final ink = source.r + source.g + source.b;
                  if (ink < .35) continue;
                  luminance += (current.r + current.g + current.b) / ink;
                  exposedSamples++;
                }
              }
            }
            records.add({
              'sequence': name,
              'parentExposedBrightness': exposedSamples == 0
                  ? null
                  : luminance / exposedSamples,
              'parentExposedSamples': exposedSamples,
              'parentHit': row(
                offstage: true,
              ).hitTestable().evaluate().isNotEmpty,
              'step': ordinal,
              'virtual_us': t.binding.clock.now().microsecondsSinceEpoch,
              'route': current ? route.animation?.value : null,
              'foreground': r == null ? null : values(r),
              'background': bg == null ? null : values(bg),
              'parentCurrent': parentRoute.isCurrent,
              'parentPixelDelta': changedPixels(
                parentShot,
                pixels,
                Rect.fromLTWH(
                  width * .94,
                  height * .20,
                  width * .05,
                  height * .60,
                ),
              ),
            });
            return r;
          }

          if (spec.reduced) {
            // The reduced-motion owner may decline predictive preview and still
            // handle the actual system commit through the standard back path.
            final start = await nativeBack(
              t,
              'startBackGesture',
              progress: 0,
              edge: spec.edge,
            );
            if (start == true) {
              await nativeBack(
                t,
                'updateBackGestureProgress',
                progress: 1,
                edge: spec.edge,
              );
              await t.pump(dt);
              rectNear(t.getRect(appearance()), initial);
              await nativeBack(t, 'cancelBackGesture');
              await qaSettle(t);
            }
            expect(appearance(), findsOneWidget);
            expect(
              await nativeBack(t, 'startBackGesture', button: true),
              false,
            );
            await nativeBack(t, 'commitBackGesture');
            await qaSettle(t);
            expect(t.element(settings()), same(source));
            expect(parentScroll.pixels, anchor);
            rectNear(t.getRect(row()), parentRow);
            await shot('reduced-return');
          } else {
            // Two actual SDK gestures; first reverses before cancellation,
            // second commits from the exact pose that it had rendered.
            expect(
              await nativeBack(
                t,
                'startBackGesture',
                progress: 0,
                edge: spec.edge,
              ),
              true,
            );
            var i = 0;
            for (final progress in [0.0, .18, .4, .72, 1.0, 1.0]) {
              await nativeBack(
                t,
                'updateBackGestureProgress',
                progress: progress,
                edge: spec.edge,
              );
              await t.pump(dt);
              await sample('hold-cancel', i++);
            }
            final held = t.getRect(appearance(offstage: true));
            expect(route.isCurrent, isTrue);
            expect(parentRoute.isCurrent, isFalse);
            expect(row(offstage: true).hitTestable(), findsNothing);
            expect(
              t.semantics.simulatedAccessibilityTraversal().where(
                (n) => n.label.contains('你的账号'),
              ),
              isEmpty,
            );
            expect(
              t
                  .widgetList<RetainedForumScope>(
                    find.byType(RetainedForumScope, skipOffstage: false),
                  )
                  .where((s) => s.observeCovered || s.active),
              isEmpty,
              reason: 'third route is not the exposed parent',
            );

            if (candidate) {
              expect(held.width / width, closeTo(.90, .002));
              expect(held.height / height, closeTo(.90, .002));
              expect(
                (held.left - initial.left) / width,
                closeTo(spec.edge == 1 ? .022 : .078, .003),
              );
              expect((held.top - initial.top) / height, closeTo(.064, .003));
              rectNear(t.getRect(settings(offstage: true)), sourceRect);
              final heldShot = await shot('held-actual');
              // Compare actual visible backdrop raster outside the live card:
              // the previous page remains fixed beneath a single dark shade.
              // Real dark-mode settings may have a fully black side
              // margin. Use every actually exposed edge, including the
              // genuine parent toolbar above the card; not only one strip.
              final covered = held.inflate(2);
              var n = 0, matched = 0;
              for (var y = 2; y < height - 2; y += 2) {
                for (var x = 2; x < width - 2; x += 2) {
                  if (covered.contains(Offset(x.toDouble(), y.toDouble())))
                    continue;
                  final src = parentShot.at(Offset(x.toDouble(), y.toDouble())),
                      now = heldShot.at(Offset(x.toDouble(), y.toDouble()));
                  if (src.r + src.g + src.b < .06) continue;
                  n++;
                  if ((now.r - src.r * .62).abs() < .045 &&
                      (now.g - src.g * .62).abs() < .045 &&
                      (now.b - src.b * .62).abs() < .045)
                    matched++;
                }
              }
              expect(n, greaterThan(80));
              expect(
                matched / n,
                greaterThan(.88),
                reason: 'live previous page raster, not foreground-only shade',
              );
            } else {
              expect(held.width, width);
              expect(held.height, height);
              expect(held.left - initial.left, greaterThan(0));
              // +19 only paints a foreground-sized translated/dimmed route:
              // no scale and no live underlay at this held position.
              final heldShot = await shot('held-actual');
              expect(
                changedPixels(
                  baselineShot,
                  heldShot,
                  Rect.fromLTWH(0, 0, width, height),
                ),
                greaterThan(100),
              );
            }
            if (candidate) {
              // At fixed SDK horizontal progress, a physical vertical touch
              // delta must move only the real card, not the stationary parent.
              await nativeBack(
                t,
                'updateBackGestureProgress',
                progress: 1,
                edge: spec.edge,
                y: .725,
              );
              await t.pump(dt);
              final down = (await sample('finger', 0))!;
              // Multiple input events within one frame: only the latest one
              // may reach the route owner.
              await nativeBack(
                t,
                'updateBackGestureProgress',
                progress: 1,
                edge: spec.edge,
                y: .665,
              );
              await nativeBack(
                t,
                'updateBackGestureProgress',
                progress: 1,
                edge: spec.edge,
                y: .525,
              );
              await t.pump(dt);
              final up = (await sample('finger', 1))!;
              for (final r in [down, up]) {
                expect(r.width, closeTo(held.width, .035));
                expect(r.left, closeTo(held.left, .035));
              }
              if (redesigned) {
                expect((down.top - held.top) / height, closeTo(.024, .002));
                expect((held.top - up.top) / height, closeTo(.024, .002));
              } else {
                rectNear(down, held);
                rectNear(up, held);
              }
              rectNear(t.getRect(settings(offstage: true)), sourceRect);
              expect(row(offstage: true).hitTestable(), findsNothing);
              await nativeBack(
                t,
                'updateBackGestureProgress',
                progress: 1,
                edge: spec.edge,
              );
              await t.pump(dt);
              rectNear(t.getRect(appearance(offstage: true)), held);
            }
            // Real native gesture remains open while returning all the way
            // to its origin, then pulls again. It must not fall back to the
            // old single-layer paint on the same pointer sequence.
            await nativeBack(
              t,
              'updateBackGestureProgress',
              progress: 0,
              edge: spec.edge,
            );
            await t.pump(dt);
            final fullAgain = await sample('hold-cancel', i++);
            rectNear(fullAgain!, initial);
            expect(route.isCurrent, isTrue);
            expect(route.navigator!.userGestureInProgress, isTrue);
            await nativeBack(
              t,
              'updateBackGestureProgress',
              progress: 1,
              edge: spec.edge,
            );
            await t.pump(dt);
            final pulledAgain = await sample('hold-cancel', i++);
            rectNear(pulledAgain!, held);
            await nativeBack(
              t,
              'updateBackGestureProgress',
              progress: .45,
              edge: spec.edge,
            );
            await t.pump(dt);
            final reversing = await sample('hold-cancel', i++);
            if (candidate) expect(reversing!.width, greaterThan(held.width));
            await nativeBack(t, 'cancelBackGesture');
            await t.pump();
            rectNear(t.getRect(appearance(offstage: true)), reversing!);
            for (var f = 0; f <= 13; f++) {
              if (f > 0) await t.pump(dt);
              await sample('cancel', f);
            }
            await qaSettle(t);
            expect(t.element(appearance()), same(top));
            rectNear(t.getRect(appearance()), initial);
            expect(route.isCurrent, isTrue);
            expect(row(offstage: true).hitTestable(), findsNothing);
            expect(route.navigator!.userGestureInProgress, isFalse);
            if (spec.edge == 1) {
              expect(
                await nativeBack(t, 'startBackGesture', progress: 0),
                true,
              );
              await nativeBack(t, 'updateBackGestureProgress', progress: .8);
              await t.pump(dt);
              expect(
                t.getRect(appearance(offstage: true)).width,
                candidate ? lessThan(width) : width,
              );
              t.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.paused,
              );
              t.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.resumed,
              );
              // A late native cancel after the lifecycle callback is harmless.
              await nativeBack(t, 'cancelBackGesture');
              await qaSettle(t);
              expect(t.element(appearance()), same(top));
              rectNear(t.getRect(appearance()), initial);
              expect(route.navigator!.userGestureInProgress, isFalse);
              expect(row(offstage: true).hitTestable(), findsNothing);
              await shot('lifecycle-cancel-returned');
            }
            expect(
              await nativeBack(
                t,
                'startBackGesture',
                progress: 0,
                edge: spec.edge,
              ),
              true,
            );
            i = 0;
            for (final progress in [0.0, .18, .4, .72, 1.0, 1.0]) {
              await nativeBack(
                t,
                'updateBackGestureProgress',
                progress: progress,
                edge: spec.edge,
              );
              await t.pump(dt);
              final r = (await sample('hold-commit', i++))!;
              if (candidate && progress == .4) {
                expect(
                  r.width / width,
                  closeTo(redesigned ? .936 : .94517647, .002),
                );
              }
            }
            // Preserve a literal 200ms of the user's observed held phase in
            // this same live gesture. These are real virtual time samples,
            // not an edited cut to a separate gesture.
            if (candidate) {
              final stableHeld = t.getRect(appearance(offstage: true));
              for (var f = 0; f < 12; f++) {
                await t.pump(dt);
                rectNear(t.getRect(appearance(offstage: true)), stableHeld);
                await sample('hold-commit', i++);
              }
            }
            final commitStart = t.getRect(appearance(offstage: true));
            final commitImage = await shot('commit-last-held');
            await nativeBack(t, 'commitBackGesture');
            await t.pump();
            rectNear(t.getRect(appearance(offstage: true)), commitStart);
            final releaseUs = t.binding.clock.now().microsecondsSinceEpoch;
            int? departedUs, parentHitUs;
            double lastLeft = commitStart.left;
            var moving = 0;
            for (var f = 0; f <= 15; f++) {
              if (f > 0) await t.pump(dt);
              final r = await sample('commit', f);
              if (r == null) {
                departedUs ??=
                    t.binding.clock.now().microsecondsSinceEpoch - releaseUs;
              }
              if (row(offstage: true).hitTestable().evaluate().isNotEmpty) {
                parentHitUs ??=
                    t.binding.clock.now().microsecondsSinceEpoch - releaseUs;
              }
              if (candidate && r != null) {
                if (f == 1) {
                  final travel = (r.left - commitStart.left).abs() / width;
                  expect(
                    travel,
                    redesigned ? greaterThan(.15) : closeTo(.12, .02),
                  );
                }
                if ((r.left - lastLeft) * (spec.edge == 1 ? 1 : -1) > .2)
                  moving++;
                expect(
                  (r.left - lastLeft) * (spec.edge == 1 ? 1 : -1),
                  greaterThanOrEqualTo(-.025),
                );
                expect(r.width, closeTo(commitStart.width, .1));
                expect(r.top, closeTo(commitStart.top, .12));
                lastLeft = r.left;
              }
            }
            if (candidate) {
              expect(departedUs, isNotNull);
              expect(parentHitUs, isNotNull);
              expect(parentHitUs!, lessThanOrEqualTo(250005));
              expect(
                departedUs!,
                inInclusiveRange(
                  redesigned ? 200000 : 150000,
                  redesigned ? 240000 : 190000,
                ),
              );
              expect(moving, greaterThan(4));
              expect(
                lastLeft * (spec.edge == 1 ? 1 : -1),
                greaterThan(width * .75),
              );
            }
            await qaSettle(t);
            expect(appearance(), findsNothing);
            expect(t.element(settings()), same(source));
            expect(parentRoute.isCurrent, isTrue);
            expect(parentScroll.pixels, anchor);
            rectNear(t.getRect(row()), parentRow);
            final end = await shot('parent-returned');
            expect(
              changedPixels(
                parentShot,
                end,
                Rect.fromLTWH(0, 0, width, height),
              ),
              lessThan(20),
              reason: 'same live settings position and pixels',
            );
            // Native system button is not the observed edge gesture.
            route = await open();
            expect(
              await nativeBack(t, 'startBackGesture', button: true),
              false,
            );
            await nativeBack(t, 'commitBackGesture');
            await t.pump();
            await t.pump(const Duration(milliseconds: 48));
            final btnRect = t.getRect(appearance(offstage: true));
            expect(btnRect.width, width);
            expect(btnRect.left, greaterThan(0));
            await shot('button-048');
            await qaSettle(t);
            expect(t.element(settings()), same(source));
            expect(commitImage.width, parentShot.width);
          }
          expect(t.takeException(), isNull);
          final out = advancedCaptureDirectory(t);
          if (out != null) {
            out.createSync(recursive: true);
            File(
              '${out.path}/${spec.name}-native-card-trace.json',
            ).writeAsStringSync(
              jsonEncode({
                'stage': !candidate
                    ? 'before'
                    : redesigned
                    ? 'redesigned'
                    : 'delivered-plus21',
                'spec': spec.name,
                'initial': values(sourceRect),
                'frames': records,
              }),
            );
          }
          expect(
            t.element(find.byType(HomeShell, skipOffstage: false)),
            same(realRoot),
          );
        } finally {
          sem.dispose();
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          ac.dispose();
          store.dispose();
        }
      },
    );
  }

  testWidgets(
    'actual Android predictive underlay observes true community revocation without acquiring input',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final sem = t.ensureSemantics();
      const channel = MethodChannel('campus.local');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = ForumStore();
      final ac = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      );
      await store.load();
      final group = store.discoverableCommunities.firstWhere(
        (g) => g.listed && !store.canReadGroupId(g.id),
      );
      expect(await store.joinCommunity(group.id), isTrue);
      for (final old in store.bookmarks.toList()) {
        store.toggleBookmark(old);
      }
      final secret = store.addPost(
        '权限撤销测试，这是一个只在真实社群授权期间可读的独特帖子。第二行和第三行仅用于检测原位读取，退出社群后不可在下面页面继续看见。',
        groupId: group.id,
      );
      expect(store.toggleBookmark(secret), isTrue);
      await store.lastSave;
      final key = GlobalKey();
      final item = find.byKey(
        ValueKey('post-${secret.id}'),
        skipOffstage: false,
      );
      Iterable<RetainedForumScope> scopes() => t.widgetList<RetainedForumScope>(
        find.byType(RetainedForumScope, skipOffstage: false),
      );
      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: ForumApp(store: store, appearance: ac),
          ),
        );
        await qaSettle(t);
        final shell = t.state<HomeShellState>(find.byType(HomeShell));
        await t.tap(qaSemanticButton('收藏').last);
        await qaSettle(t);
        expect(shell.index, HomeShell.bookmarks);
        expect(item.hitTestable(), findsOneWidget);
        final oldItem = t.element(item.hitTestable());
        final oldRect = t.getRect(item.hitTestable());
        final rootRoute = ModalRoute.of(oldItem)!;
        // The saved page has no drawer affordance. Use its real post to
        // enter the ordinary text detail route (no media flight).
        final body = find
            .descendant(
              of: item,
              matching: find.text(secret.body, findRichText: true),
            )
            .hitTestable();
        expect(body, findsOneWidget);
        await t.tap(body);
        await qaSettle(t);
        final details = find.byType(PostDetailScreen, skipOffstage: false);
        expect(details, findsOneWidget);
        final source = t.element(details);
        final route = ModalRoute.of(source)!;
        expect(await nativeBack(t, 'startBackGesture', progress: 0), true);
        await nativeBack(t, 'updateBackGestureProgress', progress: 1);
        await t.pump(dt);
        final held = t.getRect(details);
        expect(rootRoute.isCurrent, isFalse);
        if (candidate)
          expect(
            t.semantics.simulatedAccessibilityTraversal().where(
              (n) => n.label.contains('权限撤销测试'),
            ),
            isEmpty,
          );
        expect(route.isCurrent, isTrue);
        expect(
          find.byType(SavedPostsPage, skipOffstage: false).hitTestable(),
          findsNothing,
        );
        expect(scopes().where((s) => s.active), isEmpty);
        expect(
          scopes().where((s) => s.observeCovered),
          hasLength(candidate ? 1 : 0),
        );
        expect(item.hitTestable(), findsNothing);
        final origin = await advancedShot(
          t,
          key,
          name: 'authority-authorized-held',
        );
        if (candidate) {
          rectNear(t.getRect(item), oldRect);
          expect(held.width, closeTo(396 * .90, .01));
        }
        expect(await store.leaveCommunity(group.id), isTrue);
        expect(store.canReadGroupId(group.id), isFalse);
        expect(store.postById(secret.id), isNull);
        await t.pump(); // no elapsed virtual time at the actual revoked frame
        rectNear(t.getRect(details), held);
        expect(find.text('这条帖子已不存在'), findsOneWidget);
        if (candidate) {
          expect(oldItem.mounted, isFalse);
          expect(item, findsNothing);
          expect(scopes().where((s) => s.observeCovered), hasLength(1));
        }
        final cleared = await advancedShot(
          t,
          key,
          name: 'authority-revoked-first-frame',
        );
        if (candidate) {
          final exposed = oldRect.intersect(
            Rect.fromLTRB(
              held.right + 1,
              0,
              origin.width.toDouble(),
              origin.height.toDouble(),
            ),
          );
          expect(exposed.width, greaterThan(5));
          expect(exposed.height, greaterThan(25));
          expect(
            changedPixels(origin, cleared, exposed),
            greaterThan(10),
            reason: 'visible live strip clears on the actual revoked frame',
          );
        }
        expect(scopes().where((s) => s.active), isEmpty);
        await nativeBack(t, 'cancelBackGesture');
        await qaSettle(t);
        expect(t.element(details), same(source));
        expect(route.isCurrent, isTrue);
        expect(scopes().where((s) => s.observeCovered), isEmpty);
        expect(await nativeBack(t, 'startBackGesture', button: true), false);
        await nativeBack(t, 'commitBackGesture');
        await qaSettle(t);
        expect(t.state<HomeShellState>(find.byType(HomeShell)), same(shell));
        expect(shell.index, HomeShell.bookmarks);
        expect(item, findsNothing);
        expect(scopes().where((s) => s.active), hasLength(1));
        expect(scopes().where((s) => s.observeCovered), isEmpty);
        await advancedShot(t, key, name: 'authority-returned');
        expect(t.takeException(), isNull);
      } finally {
        sem.dispose();
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        ac.dispose();
        store.dispose();
      }
    },
  );
}

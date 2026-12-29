// Same actual offline login, storage adapter, Navigator reset and home on
// both sides. Virtual 120Hz engine samples, not physical Android fps.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/brand/rdfz_mark.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'advanced_test_support.dart';

const _flight = Key('offline-brand-flight');
const _nickname = Key('local-nickname');
const _login = Key('local-login');
const _homeMark = Key('home-animated-mark');
final candidate = Platform.environment['RDFZ_LOGIN_HANDOFF_CANDIDATE'] == '1';
void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'actual offline login brand geometry, storage and new route $dark',
      (t) async {
        advancedViewport(t);
        await advancedCjk(t);
        final channel = MethodChannel('offline0312.login.$dark');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final store = ForumStore(channel: channel);
        addTearDown(store.dispose);
        await store.load();
        final appearance = AppearanceController.memory(initialDark: dark);
        appearance.prepareOfflineLogin();
        addTearDown(appearance.dispose);
        final boundary = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: ForumApp(store: store, appearance: appearance),
          ),
        );
        await qaSettle(t);
        final theme = dark ? 'dark' : 'light';
        final loginLogo = find
            .byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is RdfzMarkPainter,
            )
            .hitTestable()
            .first;
        final start = t.getRect(loginLogo);
        expect(start.width, closeTo(40, .1));
        final id = store.me.name;
        expect(find.byKey(_nickname), findsOneWidget);
        await advancedShot(t, boundary, name: '$theme-000');
        await t.tap(find.byKey(_login));
        await t.pump();
        expect(appearance.localExperienceActive, isTrue);
        expect(find.byKey(_nickname), findsNothing);
        expect(find.byType(HomeShell), findsOneWidget);
        expect(store.me.name, id);
        final destination = find.byKey(_homeMark);
        final entry = find.byKey(_flight);
        expect(entry, candidate ? findsOneWidget : findsNothing);
        final firstElement = t.element(destination);
        Rect? previous;
        Rect? target;
        var samples = 0;
        var moved = 0;
        for (int i = 1; i <= 38; i++) {
          // One virtual 120Hz vsync, real raster from the running tree.
          await t.pump(const Duration(microseconds: 8333));
          expect(t.takeException(), isNull);
          if (candidate && entry.evaluate().isNotEmpty) {
            final painter = t.widget<CustomPaint>(entry).painter!;
            final dynamic flight = painter;
            final Rect painted = flight.paintedRect as Rect;
            target = flight.target as Rect?;
            if (samples == 0) {
              expect(target, isNotNull);
              expect((painted.center - start.center).distance, lessThan(1.2));
              expect(painted.width, closeTo(start.width, .5));
            }
            final title = find.byKey(const Key('offline-brand-title'));
            expect(title, findsOneWidget);
            if (painted.right > t.getRect(title).left - 2) {
              expect(
                t.widget<Opacity>(title).opacity,
                0,
                reason: 'traveling real logo must not overlap readable title',
              );
            }
            if (previous != null) {
              expect(painted.width, lessThanOrEqualTo(previous.width + .001));
              if ((painted.center - previous.center).distance > .01) moved++;
            }
            final opacity = find.ancestor(
              of: destination,
              matching: find.byType(Opacity),
            );
            expect(
              opacity.evaluate().any((e) => (e.widget as Opacity).opacity == 0),
              isTrue,
            );
            samples++;
            previous = painted;
          }
          if (i % 2 == 0 || i == 1 || i == 37) {
            await advancedShot(
              t,
              boundary,
              name: '$theme-${i.toString().padLeft(3, '0')}',
            );
          }
        }
        expect(entry, findsNothing);
        expect(t.element(destination), same(firstElement));
        final end = t.getRect(destination);
        if (candidate) {
          expect(samples, greaterThan(24));
          expect(moved, greaterThan(12));
          expectSameRect(
            target!,
            end,
            tolerance: .25,
            reason: 'actual untransformed header landing',
          );
          expect((previous!.center - end.center).distance, lessThan(.1));
          expect(previous.width, closeTo(end.width, .15));
        }
        debugPrint(
          'OFFLINE ENTRY theme=$theme source=$start end=$end last=$previous samples=$samples moves=$moved',
        );
        await qaSettle(t);
        // Re-entry cannot replay an old mark or the old session.
        appearance.leaveLocalExperience();
        await qaSettle(t);
        expect(find.byType(HomeShell), findsNothing);
        expect(entry, findsNothing);
        expect(find.byKey(_nickname), findsOneWidget);
        await t.pumpWidget(const SizedBox());
        await qaSettle(t);
      },
    );
  }
  testWidgets(
    'actual failed local save stays on login; 320/200 reduced retries immediately',
    (t) async {
      advancedViewport(t, narrow: true, reduced: true);
      await advancedCjk(t);
      const channel = MethodChannel('offline0312.login.fail');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var refuse = true;
      var writes = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'read') return '{}';
        if (call.method == 'save') {
          writes++;
          if (refuse) throw PlatformException(code: 'disk-full');
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel);
      await store.load();
      addTearDown(store.dispose);
      final a = AppearanceController.memory(initialDark: true)
        ..prepareOfflineLogin();
      addTearDown(a.dispose);
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ForumApp(store: store, appearance: a),
        ),
      );
      await qaSettle(t);
      await t.ensureVisible(find.byKey(_nickname));
      await t.enterText(find.byKey(_nickname), '校园测试');
      await t.ensureVisible(find.byKey(_login));
      await t.tap(find.byKey(_login));
      await qaSettle(t);
      expect(writes, greaterThan(0));
      expect(a.localExperienceActive, isFalse);
      expect(find.byType(HomeShell), findsNothing);
      expect(find.byKey(_flight), findsNothing);
      expect(find.text('保存失败，请重试'), findsOneWidget);
      await advancedShot(t, key, name: 'narrow-rejected');
      refuse = false;
      await t.ensureVisible(find.byKey(_login));
      await t.tap(find.byKey(_login));
      await qaSettle(t);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(a.localExperienceActive, isTrue);
      expect(store.me.name, '校园测试');
      expect(find.byKey(_flight), findsNothing);
      await advancedShot(t, key, name: 'narrow-saved');
      await t.pumpWidget(const SizedBox());
      await qaSettle(t);
    },
  );
}

// Exact same local login/storage and actual live home on both sides.
// The test uses the binding's virtual clock; no physical-phone FPS claim.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'advanced_test_support.dart';

const _nickname = Key('local-nickname');
const _login = Key('local-login');
const _flight = Key('offline-brand-flight');
const _dock = Key('forum-dock');
final candidate = Platform.environment['RDFZ_LOGIN_DIRECT_CANDIDATE'] == '1';
int _now(WidgetTester t) => t.binding.clock.now().microsecondsSinceEpoch;

void main() {
  for (final (tag, narrow, dark) in [
    ('light', false, false),
    ('dark', false, true),
    ('narrow-dark', true, true),
  ]) {
    testWidgets(
      'real offline login direct live content and original source $tag',
      (t) async {
        advancedViewport(t, narrow: narrow);
        await advancedCjk(t);
        final channel = MethodChannel('offline0312.login.direct.$tag');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var writes = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'read') return '{}';
          if (call.method == 'save') writes++;
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final store = ForumStore(channel: channel);
        await store.load();
        addTearDown(store.dispose);
        final appearance = AppearanceController.memory(initialDark: dark)
          ..prepareOfflineLogin();
        addTearDown(appearance.dispose);
        final boundary = GlobalKey();
        final home = find.byType(HomeShell);
        final receipt = find.text('登录成功');
        final flight = find.byKey(_flight);
        await t.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: ForumApp(store: store, appearance: appearance),
          ),
        );
        await qaSettle(t);
        await t.ensureVisible(find.byKey(_nickname));
        if (narrow) await t.enterText(find.byKey(_nickname), '校园测试');
        await t.ensureVisible(find.byKey(_login));
        await advancedShot(t, boundary, name: '$tag-00-before-pointer');
        final actualNickname = (t.widget<EditableText>(
          find.byType(EditableText).first,
        )).controller.text;
        await t.tap(find.byKey(_login));
        final accepted = _now(t);
        await t.pump();
        for (int i = 0; i < 12 && home.evaluate().isEmpty; ++i) {
          await t.pump(const Duration(microseconds: 8333));
        }
        expect(appearance.localExperienceActive, isTrue);
        expect(home, findsOneWidget);
        expect(find.byKey(_nickname), findsNothing);
        expect(store.me.name, actualNickname);
        final homeElement = t.element(home);
        final firstTime = _now(t) - accepted;
        final first = await advancedShot(
          t,
          boundary,
          name: '$tag-01-first-live-home',
        );
        final firstDy = t.getTopLeft(home).dy;
        // Compare the actual painted expandable text, not the asynchronous
        // photograph's initial placeholder (real image decode is separate).
        final firstText = find.byType(XExpandableText).hitTestable().first;
        expect(firstText, findsOneWidget);
        final textRect = t.getRect(firstText);
        int textInk(AdvancedShot raster) {
          var count = 0;
          for (var y = textRect.top.ceil(); y < textRect.bottom.floor(); y++) {
            for (
              var x = textRect.left.ceil();
              x < textRect.right.floor();
              x++
            ) {
              final luma = raster.lumaOf(Offset(x.toDouble(), y.toDouble()));
              if (dark ? luma > .55 : luma < .35) count++;
            }
          }
          return count;
        }

        var lastFlight = flight.evaluate().isNotEmpty ? firstTime : -1;
        var lastReceipt = receipt.evaluate().isNotEmpty ? firstTime : -1;
        AdvancedShot? settled;
        for (var frame = 1; frame <= 88; frame++) {
          await t.pump(const Duration(microseconds: 16667));
          final elapsed = _now(t) - accepted;
          if (flight.evaluate().isNotEmpty) lastFlight = elapsed;
          if (receipt.evaluate().isNotEmpty) lastReceipt = elapsed;
          expect(t.element(home), same(homeElement));
          expect(t.takeException(), isNull);
          if (frame <= 23 || frame == 48 || frame == 88) {
            final shot = await advancedShot(
              t,
              boundary,
              name: '$tag-home-${frame.toString().padLeft(3, '0')}',
            );
            if (frame == 23) settled = shot;
          }
        }
        expect(settled, isNotNull);
        final body = Rect.fromLTWH(12, 190, first.width - 24.0, 270);
        final changed = first.changedIn(settled!, body, threshold: 8);
        final textChanged = first.changedIn(settled, textRect, threshold: 8);
        final firstInk = textInk(first), settledInk = textInk(settled);
        debugPrint(
          'LOGIN_DIRECT $tag firstUs=$firstTime firstDy=$firstDy bodyChanged=$changed textChanged=$textChanged firstInk=$firstInk settledInk=$settledInk lastFlightUs=$lastFlight lastReceiptUs=$lastReceipt writes=$writes',
        );
        expect(firstTime, lessThanOrEqualTo(16667));
        if (candidate) {
          expect(
            firstDy,
            closeTo(0, .01),
            reason: 'new content does not move below its actual viewport',
          );
          expect(
            textChanged,
            lessThan(20),
            reason: 'actual rendered text is immediately at its final ink',
          );
          expect(firstInk, greaterThan(100));
          expect(firstInk, greaterThanOrEqualTo(settledInk * .98));
          expect(
            lastReceipt,
            -1,
            reason: 'no redundant success overlay covers genuine home',
          );
          expect(lastFlight, lessThan(240000));
        } else {
          expect(
            firstDy,
            greaterThan(0),
            reason: 'old fade/translate physically delays home ink',
          );
          expect(changed, greaterThan(500));
          expect(lastReceipt, greaterThan(500000));
        }
        expect(flight, findsNothing);
        expect(receipt, findsNothing);
        // Real next input: logout and re-login then select search immediately
        // during the optional mark handoff, without waiting for its completion.
        appearance.leaveLocalExperience();
        await qaSettle(t);
        expect(home, findsNothing);
        await t.ensureVisible(find.byKey(_login));
        await t.tap(find.byKey(_login));
        await t.pump();
        expect(home, findsOneWidget);
        final dock = t.getRect(find.byKey(_dock));
        await t.tapAt(Offset(dock.left + dock.width * .3, dock.center.dy));
        await t.pump();
        expect(find.byType(XSearchPage), findsOneWidget);
        expect((t.state(home) as dynamic).index, 1);
        await advancedShot(t, boundary, name: '$tag-02-immediate-search');
        await t.pumpWidget(const SizedBox());
        await qaSettle(t);
      },
    );
  }
}

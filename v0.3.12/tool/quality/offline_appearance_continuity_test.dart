// Actual offline home → appearance → background/editor, identical fixture
// before and after. Virtual Flutter frames, never physical Android FPS.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

final baseline = Platform.environment['OFFLINE_APPEARANCE_BEFORE'] == '1';
Finder key(String name) => find.byKey(Key(name)).hitTestable();

Future<void> reveal(WidgetTester t, Finder target) async {
  // At 200%, the genuine ListView has not constructed the lower colour
  // fields yet. Scroll the actual current page, not a direct state callback
  // or an exception-swallowing finder.
  if (target.evaluate().isEmpty) {
    final list = find.byType(ListView).hitTestable().last;
    final scroll = find
        .descendant(of: list, matching: find.byType(Scrollable))
        .first;
    await t.scrollUntilVisible(target, 120, scrollable: scroll, maxScrolls: 25);
  }
  expect(target, findsOneWidget);
  await t.ensureVisible(target);
  await qaSettle(t);
}

Future<void> tap(WidgetTester t, String label, {bool settle = true}) async {
  final f = key(label);
  if (f.evaluate().isEmpty) {
    await reveal(t, find.byKey(Key(label)));
  }
  expect(f, findsOneWidget);
  await t.tap(f);
  await t.pump();
  if (settle) await qaSettle(t);
}

void main() {
  for (final narrow in baseline ? [false] : [false, true]) {
    testWidgets(
      'actual backdrop interruption and immediate confirmed RGB return ${narrow ? '320 200% reduced' : '396'} ${baseline ? 'before' : 'after'}',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        const c = MethodChannel('campus.local');
        final m =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final prefs = <String, Object?>{};
        String? picked;
        m.setMockMethodCallHandler(c, (call) async {
          if (call.method == 'read') return '{}';
          if (call.method == 'readAppearance') return prefs;
          if (call.method == 'pickBackdrop') return picked;
          if (call.method == 'writeAppearance') {
            prefs
              ..clear()
              ..addAll(Map<String, Object?>.from(call.arguments as Map));
          }
          return null;
        });
        addTearDown(() => m.setMockMethodCallHandler(c, null));
        final store = ForumStore(channel: c);
        final appearance = AppearanceController(
          channel: c,
          initialDark: narrow,
          welcomePending: false,
        );
        final sem = t.ensureSemantics();
        final root = GlobalKey();
        final prefix = narrow ? 'narrow-dark' : 'light';
        Future<AdvancedShot> shot(String n) =>
            advancedShot(t, root, name: '$prefix-$n');
        await t.runAsync(store.load);
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: appearance),
            ),
          );
          await qaSettle(t);
          final home = t.element(find.byType(HomeShell));
          if (narrow) {
            expect(key('home-customize'), findsNothing);
            final drawerButton = find.byTooltip('打开个人菜单').hitTestable();
            expect(drawerButton, findsOneWidget);
            await t.tap(drawerButton);
            await qaSettle(t);
            final drawer = find.byType(Drawer).hitTestable();
            final entry = find
                .descendant(
                  of: drawer,
                  matching: find.byKey(const Key('drawer-customize')),
                )
                .hitTestable();
            expect(entry, findsOneWidget);
            // A fractional Drawer width may introduce only floating-point
            // rounding; keep the actual 48dp touch requirement unchanged.
            expect(t.getRect(entry).width, greaterThanOrEqualTo(48 - 1e-6));
            expect(t.getRect(entry).height, greaterThanOrEqualTo(48 - 1e-6));
            await t.tap(entry);
            await qaSettle(t);
          } else {
            await tap(t, 'home-customize');
          }
          await tap(t, 'appearance-background');
          final live = find.byKey(const Key('background-live-preview'));
          expect(live, findsOneWidget);
          final native = t.element(live);
          final rect = t.getRect(live);
          // Actual unoccluded wallpaper strip inside the preview, well clear
          // of text, rounded corner, and the separate selection thumbnails.
          final sample = Rect.fromLTWH(
            rect.right - 15,
            rect.top + 24,
            10,
            rect.height - 48,
          );
          final pure = await shot('background-plain');
          await tap(t, 'background-mist', settle: false);
          expect(appearance.background, ForumBackground.mist);
          final firstMist = await shot('mist-000');
          if (!baseline && !narrow) {
            expect(
              firstMist.changedIn(pure, sample, threshold: 3),
              lessThanOrEqualTo(3),
            );
          }
          for (var i = 1; i <= 4; i++) {
            await t.pump(const Duration(milliseconds: 16));
            if (!narrow) await shot('mist-${i.toString().padLeft(3, '0')}');
          }
          final partialMist = await shot('mist-held');
          await tap(t, 'background-campus', settle: false);
          expect(appearance.background, ForumBackground.campus);
          final firstCampus = await shot('campus-000');
          final jump1 = firstCampus.changedIn(
            partialMist,
            sample,
            threshold: 3,
          );
          if (!baseline && !narrow) expect(jump1, lessThanOrEqualTo(3));
          for (var i = 1; i <= 3; i++) {
            await t.pump(const Duration(milliseconds: 16));
            if (!narrow) await shot('campus-${i.toString().padLeft(3, '0')}');
          }
          final partialCampus = await shot('campus-held');
          await tap(t, 'background-plain', settle: false);
          expect(appearance.background, ForumBackground.plain);
          final firstPlain = await shot('reverse-000');
          final jump2 = firstPlain.changedIn(
            partialCampus,
            sample,
            threshold: 3,
          );
          if (!baseline && !narrow) expect(jump2, lessThanOrEqualTo(3));
          for (var i = 1; i <= 15; i++) {
            await t.pump(const Duration(milliseconds: 16));
            if (!narrow) await shot('reverse-${i.toString().padLeft(3, '0')}');
          }
          await qaSettle(t);
          final finalPlain = await shot('background-plain-final');
          if (!narrow) {
            expect(
              finalPlain.changedIn(pure, sample, threshold: 3),
              lessThanOrEqualTo(3),
            );
          }
          // In the normal full preview this must be the same live element.
          // Large-type ListView can legitimately virtualize an offscreen
          // preview when the user scrolls to its controls.
          if (!narrow) expect(t.element(live), same(native));
          print(
            'BACKDROP_RETARGET $prefix jumpMistToCampus=$jump1 jumpCampusToPlain=$jump2 sampledArea=${sample.width * sample.height}',
          );
          // The final chosen preview truly changes, and its real strength
          // slider can persist the user's value without resetting the preview.
          await tap(t, 'background-mist');
          final settledMist = await shot('background-mist-final');
          if (!narrow) {
            expect(
              settledMist.changedIn(pure, sample, threshold: 3),
              greaterThan(10),
            );
          } else if (live.evaluate().isNotEmpty && t.getRect(live) == rect) {
            // A reduced-motion tap already showed the exact final wallpaper.
            expect(
              firstMist.changedIn(settledMist, sample, threshold: 3),
              lessThanOrEqualTo(3),
            );
          }
          final slider = find.byKey(const Key('background-strength'));
          await t.ensureVisible(slider);
          await qaSettle(t);
          expect(slider.hitTestable(), findsOneWidget);
          await t.tapAt(t.getCenter(slider) + const Offset(60, 0));
          await qaSettle(t);
          expect(appearance.strength, greaterThan(55));
          await appearance.settled;
          expect(prefs['backdropStrength'], appearance.strength);
          // Genuine picker cancellation and private-copy removal. The app's
          // bundled campus asset is only a non-sensitive synthetic picker result.
          await tap(t, 'background-photo');
          expect(appearance.background, ForumBackground.mist);
          picked = File('assets/campus.jpg').absolute.path;
          await tap(t, 'background-photo');
          expect(appearance.background, ForumBackground.photo);
          if (!narrow) {
            expect(live, findsOneWidget);
            expect(
              find.descendant(
                of: live,
                matching: find.byWidgetPredicate(
                  (w) => w is Image && w.image is FileImage,
                ),
              ),
              findsOneWidget,
            );
          }
          final remove = find.text('移除背景照片');
          await t.ensureVisible(remove);
          await qaSettle(t);
          await t.tap(remove.hitTestable());
          await t.pump();
          expect(appearance.photo, isNull);
          expect(appearance.background, ForumBackground.plain);
          final removed = find.descendant(
            of: live,
            matching: find.byWidgetPredicate(
              (w) => w is Image && w.image is FileImage,
            ),
          );
          if (!narrow) expect(live, findsOneWidget);
          if (!baseline) expect(removed, findsNothing);
          print(
            'BACKDROP_REMOVE $prefix visibleOldFileNode=${removed.evaluate().length}',
          );
          await qaSettle(t);
          await appearance.settled;
          expect(prefs['backdropPath'], isNull);
          await t.pageBack();
          await qaSettle(t);
          await tap(t, 'appearance-accent-custom');
          final hex = find.byKey(const Key('appearance-color-hex'));
          await reveal(t, hex);
          final editable = find.descendant(
            of: hex,
            matching: find.byType(EditableText),
          );
          await t.enterText(editable, '#AD6543');
          await qaSettle(t);
          expect(appearance.customAccent, isNull);
          await shot('accent-before');
          final apply = key('appearance-color-apply');
          final outgoing = t.element(apply);
          final route = ModalRoute.of(outgoing)!;
          final previous = CampusPalette.of(outgoing).customAccent;
          await t.tap(apply);
          await t.pump();
          // Absolutely no artificial wait for real confirmed value; only
          // outgoing editor paint should remain unaffected during return.
          expect(appearance.customAccent, const Color(0xFFAD6543));
          Color? outgoingPaint;
          if (!narrow) {
            expect(outgoing.mounted, isTrue);
            expect(route.animation!.status, AnimationStatus.reverse);
          }
          if (outgoing.mounted &&
              route.animation?.status == AnimationStatus.reverse) {
            outgoingPaint = CampusPalette.of(outgoing).customAccent;
            if (!baseline && !narrow) expect(outgoingPaint, previous);
          }
          await shot('accent-return-000');
          for (var i = 1; i <= 12; i++) {
            await t.pump(const Duration(milliseconds: 16));
            if (!narrow)
              await shot('accent-return-${i.toString().padLeft(3, '0')}');
          }
          await qaSettle(t);
          expect(appearance.customAccent, const Color(0xFFAD6543));
          await appearance.settled;
          expect(prefs['customAccent'], const Color(0xFFAD6543).toARGB32());
          await shot('accent-final');
          print(
            'ACCENT_RETURN $prefix immediate=${appearance.customAccent} outgoingPaint=$outgoingPaint original=$previous',
          );
          // Native keyboard cancellation cannot apply an unconfirmed draft.
          await tap(t, 'appearance-accent-custom');
          await reveal(t, hex);
          await t.enterText(editable, '#326655');
          await qaSettle(t);
          await t.pageBack();
          await qaSettle(t);
          expect(appearance.customAccent, const Color(0xFFAD6543));
          await t.pageBack();
          await qaSettle(t);
          expect(t.element(find.byType(HomeShell)), same(home));
          expect(t.takeException(), isNull);
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          sem.dispose();
          store.dispose();
          appearance.dispose();
        }
      },
    );
  }
}

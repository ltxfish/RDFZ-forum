// Actual public profile edit -> persisted name -> Settings. No widget-only
// long-name injection. Baseline diagnostic uses the same pointer/fixture.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/profile/local_profile_editor.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'advanced_test_support.dart';

const nick = '本机新名片';

Future<void> reach(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await qaSettle(t);
  expect(target.hitTestable(), findsOneWidget);
}

Future<void> moveTo(
  WidgetTester t,
  Finder scroll,
  double target, {
  GlobalKey? root,
  String? capture,
}) async {
  final state = t.state<ScrollableState>(scroll);
  final origin = t.getRect(scroll).center + const Offset(50, 110);
  final gesture = await t.startGesture(origin);
  await gesture.moveBy(const Offset(0, -20));
  await t.pump(const Duration(milliseconds: 32));
  var i = 0;
  while ((target - state.position.pixels).abs() > .75 && i < 24) {
    final rem = (target - state.position.pixels).clamp(-12.0, 12.0).toDouble();
    await gesture.moveBy(Offset(0, -rem));
    await t.pump(const Duration(microseconds: 16667));
    if (capture != null) {
      await advancedShot(
        t,
        root!,
        name: '$capture-${i.toString().padLeft(3, "0")}',
      );
    }
    i++;
  }
  if (capture == null) {
    await t.pump(const Duration(milliseconds: 320));
  } else {
    // Record the real pointer-held rest interval, not a fabricated still.
    for (var j = 0; j < 20; j++) {
      await advancedShot(
        t,
        root!,
        name: '$capture-settle-${j.toString().padLeft(3, "0")}',
      );
      await t.pump(const Duration(microseconds: 16667));
    }
  }
  await gesture.up();
  await qaSettle(t);
  expect(state.position.pixels, closeTo(target, 1.5));
  expect(state.position.isScrollingNotifier.value, isFalse);
}

String readSemantics(WidgetTester t, Finder anchor) {
  final root = t.renderObject(anchor).owner!.semanticsOwner!.rootSemanticsNode!;
  final labels = <String>[];
  void visit(SemanticsNode n) {
    final data = n.getSemanticsData();
    if (data.hasFlag(ui.SemanticsFlag.isHidden)) return;
    labels.add(data.label);
    n.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(root);
  return labels.join('\n');
}

void main() {
  final before = Platform.environment['RDFZ_FOLD_BEFORE'] == '1';
  for (final spec in [
    (narrow: true, reduced: false, tag: '320-200-vivid'),
    (narrow: true, reduced: true, tag: '320-200-reduced'),
    (narrow: false, reduced: false, tag: '396-vivid'),
  ]) {
    testWidgets('actual edited account identity fold ${spec.tag}', (t) async {
      advancedViewport(t, narrow: spec.narrow, reduced: spec.reduced);
      // A normal-width handset with a shorter viewport can actually scroll
      // Settings; no fake long content or injected profile is needed.
      if (!spec.narrow) t.view.physicalSize = const Size(792, 1280);
      await advancedCjk(t);
      const channel = MethodChannel('campus.local');
      final ms =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var snapshot = '{}';
      int writes = 0;
      ms.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'read') return snapshot;
        if (call.method == 'save') {
          writes++;
          snapshot = call.arguments as String;
        }
        return null;
      });
      addTearDown(() => ms.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel);
      await store.load();
      final appearance = AppearanceController.memory(
        initialDark: true,
        welcomePending: false,
      )..setMotion(spec.reduced ? MotionStyle.off : MotionStyle.vivid);
      final root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: ForumApp(store: store, appearance: appearance),
        ),
      );
      await qaSettle(t);
      await t.tap(qaSemanticButton('我的').last);
      await qaSettle(t);
      await t.tap(find.text('编辑资料').hitTestable().first);
      await qaSettle(t);
      expect(find.byType(LocalProfileEditor), findsOneWidget);
      final editorField = find.descendant(
        of: find.byKey(const ValueKey('profile-name')),
        matching: find.byType(TextField),
      );
      await reach(t, editorField);
      final beforeWrites = writes;
      await t.enterText(editorField, nick);
      await t.tap(find.byKey(const ValueKey('profile-save')).hitTestable());
      await qaSettle(t);
      expect(find.byType(LocalProfileEditor), findsNothing);
      expect(writes, greaterThan(beforeWrites));
      expect(store.me.name, nick);
      expect((jsonDecode(snapshot)['profile'] as Map)['name'], nick);
      // The same public profile > More navigation constructs a fresh settings.
      await t.tap(qaSemanticButton('更多').first);
      await qaSettle(t);
      final page = find.byType(SettingsPrivacyPage);
      expect(page, findsOneWidget);
      Finder within(Finder f) => find.descendant(of: page, matching: f);
      final name = within(find.text(nick));
      final handle = within(find.text(store.me.handle));
      final account = within(find.text('你的账号'));
      final header = find
          .ancestor(of: name, matching: find.byType(ShellContact))
          .first;
      final row = find
          .ancestor(of: account, matching: find.byType(InkWell))
          .first;
      final scroll = within(find.byType(Scrollable)).first;
      final position = t.state<ScrollableState>(scroll).position;
      expect(name, findsOneWidget);
      expect(handle, findsOneWidget);
      expect(t.getRect(header).contains(t.getCenter(name)), isTrue);
      final name0 = t.getRect(name),
          handle0 = t.getRect(handle),
          header0 = t.getRect(header);
      final ordinary = !spec.narrow;
      expect(
        ordinary ? header0.height < 104 : header0.height > 150,
        isTrue,
        reason:
            'actual nickname must choose intended horizontal or vertical layout',
      );
      expect(readSemantics(t, page), contains(nick));
      await advancedShot(t, root, name: '${spec.tag}-initial');
      final metrics = <String, Object?>{
        'validName': store.me.name,
        'savedWrites': writes - beforeWrites,
        'initialHeader': header0.toString(),
        'initialName': name0.toString(),
        'initialHandle': handle0.toString(),
      };
      // Hit the real visible identity before testing the scrolled case.
      await t.tap(name.hitTestable());
      await qaSettle(t);
      expect(find.byType(XProfilePage).hitTestable(), findsOneWidget);
      // ignore: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member
      await t.binding.handlePopRoute();
      await qaSettle(t);
      expect(page, findsOneWidget);
      expect(position.pixels, closeTo(0, .01));
      final normalSample = ordinary ? 54.0 : 106.0;
      await moveTo(
        t,
        scroll,
        normalSample,
        root: root,
        capture: spec.reduced ? null : '${spec.tag}-drag',
      );
      final actual = position.pixels, viewport = t.getRect(scroll);
      final headerRect = t.getRect(header), rowRect = t.getRect(row);
      final region = viewport
          .intersect(headerRect)
          .intersect(
            Rect.fromLTRB(
              viewport.left,
              viewport.top,
              viewport.right,
              rowRect.top - 2,
            ),
          )
          .deflate(2);
      expect(region.width, greaterThan(50));
      expect(region.height, greaterThan(ordinary ? 8 : 45));
      final identityTarget = t.renderObject(header);
      final accountTarget = t.renderObject(row);
      final point = region.center;
      final path = t.hitTestOnBinding(point).path.map((e) => e.target).toList();
      expect(path, contains(identityTarget));
      expect(path, isNot(contains(accountTarget)));
      final semantics = readSemantics(t, page);
      expect(semantics, contains('你的账号'));
      // Actual screenshot; not handcrafted image or simulated opacity value.
      final rendered = await advancedShot(t, root, name: '${spec.tag}-stopped');
      final paper = rendered.at(Offset(1, viewport.top + 2));
      var ink = 0;
      for (int y = region.top.ceil(); y < region.bottom.floor(); y++) {
        for (int x = region.left.ceil(); x < region.right.floor(); x++) {
          final c = rendered.at(Offset(x.toDouble(), y.toDouble()));
          if (c != paper) ink++;
        }
      }
      final hidden = !ordinary && !spec.reduced && before;
      if (hidden) {
        expect(ink, 0, reason: 'all pixel region is blank before first group');
        expect(semantics, isNot(contains(nick)));
        expect(semantics, isNot(contains(store.me.handle)));
      } else {
        expect(
          ink,
          greaterThan(100),
          reason: 'identity must remain visible within genuine hit area',
        );
        expect(semantics, contains(nick));
        expect(semantics, contains(store.me.handle));
      }
      metrics.addAll({
        'offset': actual,
        'viewport': viewport.toString(),
        'header': headerRect.toString(),
        'firstAccountRow': rowRect.toString(),
        'intersectionExcludesAccount': region.toString(),
        'testedPoint': point.toString(),
        'targetHit': path.contains(identityTarget),
        'accountRowHit': path.contains(accountTarget),
        'inkPixels': ink,
        'nameSpoken': semantics.contains(nick),
        'handleSpoken': semantics.contains(store.me.handle),
      });
      await t.tapAt(point);
      await qaSettle(t);
      expect(find.byType(XProfilePage).hitTestable(), findsOneWidget);
      metrics['actualPointOpenedProfile'] = true;
      await advancedShot(t, root, name: '${spec.tag}-point-opened-profile');
      // ignore: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member
      await t.binding.handlePopRoute();
      await qaSettle(t);
      expect(page, findsOneWidget);
      expect(position.pixels, closeTo(actual, .01));
      // Begin the reverse drag inside exactly the same header hit region.
      // A genuine drag wins over the tap gesture and must never open a page.
      final reverse = await t.startGesture(point);
      await reverse.moveBy(const Offset(0, 20));
      await t.pump(const Duration(milliseconds: 32));
      await reverse.moveBy(Offset(0, actual + 30));
      await t.pump(const Duration(milliseconds: 350));
      await reverse.up();
      await qaSettle(t);
      expect(page, findsOneWidget);
      expect(position.pixels, closeTo(0, .1));
      expectSameRect(header0, t.getRect(header));
      await advancedShot(t, root, name: '${spec.tag}-restored');
      metrics['reverseRestored'] = true;

      // Pass the actual complete identity footprint. The formerly visible
      // header must no longer own pointer or spoken geometry.
      await moveTo(t, scroll, header0.height + 14);
      final departedPoint = Offset(
        t.getRect(scroll).center.dx,
        t.getRect(scroll).top + 6,
      );
      final departedPath = t
          .hitTestOnBinding(departedPoint)
          .path
          .map((e) => e.target);
      expect(departedPath, isNot(contains(identityTarget)));
      final departedSemantics = readSemantics(t, page);
      expect(departedSemantics, isNot(contains(nick)));
      expect(departedSemantics, isNot(contains(store.me.handle)));
      metrics['departedHit'] = false;
      metrics['departedSpoken'] = false;
      await advancedShot(t, root, name: '${spec.tag}-fully-scrolled');
      // Confirm the ordinary separate account command still opens profile.
      await reach(t, account);
      await t.tap(account.hitTestable());
      await qaSettle(t);
      expect(find.byType(XProfilePage).hitTestable(), findsOneWidget);
      metrics['accountRowStillOpensProfile'] = true;
      // ignore: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member
      await t.binding.handlePopRoute();
      await qaSettle(t);
      expect(page, findsOneWidget);
      final dir = advancedCaptureDirectory(t);
      if (dir != null)
        File(
          '${dir.path}/${spec.tag}-metrics.json',
        ).writeAsStringSync(jsonEncode(metrics));
      await t.pumpWidget(const SizedBox.shrink());
      await qaSettle(t);
      expect(t.takeException(), isNull);
    });
  }
}

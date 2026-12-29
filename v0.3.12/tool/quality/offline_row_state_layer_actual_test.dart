// Actual original ForumApp controls. This is visual feedback geometry and
// real pointer/route ownership, not device FPS or synthetic hit testing.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/pages/groups_bookmarks.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/settings/appearance_settings_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';
import 'advanced_test_support.dart';

const _step = Duration(microseconds: 16667);
final _candidate =
    Platform.environment['RDFZ_ROW_STATE_LAYER_CANDIDATE'] == '1';

Finder _contactFor(WidgetTester t, Finder label, {bool small = false}) {
  final candidates = find.ancestor(
    of: label,
    matching: find.byWidgetPredicate(
      (w) =>
          w is ElasticPress &&
          w.enabled &&
          (small
              ? w.feedbackSize != null
              : w.feedbackSize == null && w.feedbackInsets.horizontal > 0),
    ),
  );
  final es = candidates.evaluate().where((e) {
    final render = e.findRenderObject();
    return render is RenderElasticPress && render.attached && render.hasSize;
  }).toList();
  // The nearest actual enclosing contact, not a random ancestor or sibling.
  expect(es, isNotEmpty);
  double area(Element e) {
    final x = e.findRenderObject()! as RenderElasticPress;
    return x.size.width * x.size.height;
  }

  es.sort((a, b) => area(a).compareTo(area(b)));
  final contact = es.first;
  final actual = find.byElementPredicate((e) => identical(e, contact));
  expect(actual, findsOneWidget);
  return actual;
}

Future<Finder> _visibleRow(WidgetTester t, Finder scope, String title) async {
  final label = find.descendant(of: scope, matching: find.text(title));
  if (label.evaluate().isEmpty) {
    final scroll = find
        .descendant(
          of: scope,
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        )
        .hitTestable()
        .first;
    await t.scrollUntilVisible(label, 135, scrollable: scroll, maxScrolls: 18);
    await qaSettle(t);
  }
  if (label.hitTestable().evaluate().isEmpty) {
    await Scrollable.ensureVisible(
      t.element(label.first),
      alignment: .42,
      duration: Duration.zero,
    );
    await qaSettle(t);
  }
  final actual = label.hitTestable();
  expect(actual, findsOneWidget);
  return actual;
}

Rect _globalFeedback(RenderElasticPress box) => Rect.fromPoints(
  box.localToGlobal(box.feedbackRect.topLeft),
  box.localToGlobal(box.feedbackRect.bottomRight),
);

Future<void> _pressRow({
  required WidgetTester t,
  required GlobalKey root,
  required Finder label,
  required String tag,
  Finder? separateMenu,
  required bool reduced,
}) async {
  final contact = _contactFor(t, label);
  final el = t.element(contact);
  final render = t.renderObject<RenderElasticPress>(contact);
  final bounds = t.getRect(contact);
  final footprint = _globalFeedback(render);
  expect(bounds.height, greaterThanOrEqualTo(48 - .01));
  expect(bounds.width, greaterThan(120));
  expect(bounds.contains(t.getRect(label).center), isTrue);
  // Sample actual unobstructed paper at both inner edges of the row's
  // feedback footprint, not opaque icon/label content. The 7 x 26 bands
  // retain the old 180-pixel sample area (182 here) and the same strict
  // >10 changed-pixel threshold. Center vertically to avoid rounded caps.
  final halfBandHeight = 13.0;
  final leftBand = Rect.fromLTRB(
    footprint.left + 3,
    footprint.center.dy - halfBandHeight,
    footprint.left + 10,
    footprint.center.dy + halfBandHeight,
  );
  final rightBand = Rect.fromLTRB(
    footprint.right - 10,
    footprint.center.dy - halfBandHeight,
    footprint.right - 3,
    footprint.center.dy + halfBandHeight,
  );
  expect(footprint.contains(leftBand.topLeft), isTrue);
  expect(footprint.contains(rightBand.bottomRight), isTrue);
  final rest = await advancedShot(t, root, name: tag + '-row-rest');
  expect(render.contactColor.a, 0);
  final menuRect = separateMenu == null ? null : t.getRect(separateMenu);
  if (_candidate && menuRect != null) {
    expect(
      footprint.right,
      lessThanOrEqualTo(menuRect.left + .5),
      reason: 'The separate dots command is not part of broad row ink.',
    );
  }
  final press = await t.startGesture(bounds.center);
  await t.pump(_step);
  final first = await advancedShot(t, root, name: tag + '-row-held-016');
  final alpha = render.contactColor.a;
  expect(alpha, greaterThan(0), reason: 'First genuine contact responds');
  expect(alpha, lessThan(.16), reason: 'No dense grey slab or shadow added');
  final left = first.changedIn(rest, leftBand, threshold: 2);
  final right = first.changedIn(rest, rightBand, threshold: 2);
  final menuInk = menuRect == null
      ? null
      : first.changedIn(rest, menuRect.deflate(2), threshold: 3);
  if (_candidate) {
    expect(
      left,
      greaterThan(10),
      reason: 'Real leading row state at first frame',
    );
    expect(
      right,
      greaterThan(10),
      reason: 'Real trailing row state at first frame',
    );
    if (menuInk != null) expect(menuInk, 0);
  }
  await t.pump(_step);
  await advancedShot(t, root, name: tag + '-row-held-033');
  await t.pump(const Duration(microseconds: 33334));
  await advancedShot(t, root, name: tag + '-row-held-067');
  await t.pump(const Duration(microseconds: 66668));
  final held = await advancedShot(t, root, name: tag + '-row-held-133');
  final heldMenuInk = menuRect == null
      ? null
      : held.changedIn(rest, menuRect.deflate(2), threshold: 3);
  if (_candidate && heldMenuInk != null) expect(heldMenuInk, 0);
  expect(t.element(contact), same(el));
  expectSameRect(bounds, t.getRect(contact));
  // The actual pointer cancellation cannot activate a navigation or command.
  await press.cancel();
  await t.pump();
  await advancedShot(t, root, name: tag + '-row-cancel-first');
  await qaSettle(t);
  expect(render.contactColor.a, closeTo(0, .001));
  expect(t.element(contact), same(el));
  expectSameRect(bounds, t.getRect(contact));
  expect(label.hitTestable(), findsOneWidget);
  await advancedShot(t, root, name: tag + '-row-cancel-settled');
  debugPrint(
    'R6_ROW_LAYER ' +
        jsonEncode({
          'tag': tag,
          'candidate': _candidate,
          'reduced': reduced,
          'actualWidth': bounds.width,
          'actualHeight': bounds.height,
          'actualFootprint': footprint.toString(),
          'firstContactAlpha': alpha,
          'leadingSampleRect': leftBand.toString(),
          'trailingSampleRect': rightBand.toString(),
          'realFirstLeadingBandInk': left,
          'realFirstTrailingBandInk': right,
          'menuFirstInk': menuInk,
          'menuHeldInk': heldMenuInk,
          'sameElementAfterCancel': true,
        }),
  );
}

void main() {
  for (final mode in [
    (tag: 'light-396-vivid', narrow: false, dark: false, reduced: false),
    (tag: 'dark-320-vivid', narrow: true, dark: true, reduced: false),
    (tag: 'light-320-reduced', narrow: true, dark: false, reduced: true),
  ]) {
    testWidgets('actual cross-surface row state feedback ' + mode.tag, (
      t,
    ) async {
      advancedViewport(t, narrow: mode.narrow, reduced: mode.reduced);
      await advancedCjk(t);
      final semantics = t.ensureSemantics();
      final method = MethodChannel('offline.row.layer.' + mode.tag);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        method,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      final store = ForumStore(
        channel: method,
        clock: () => DateTime.utc(2026, 12, 28, 7),
      );
      await store.load();
      final appearance = AppearanceController.memory(
        initialDark: mode.dark,
        welcomePending: false,
      )..setMotion(mode.reduced ? MotionStyle.off : MotionStyle.vivid);
      final root = GlobalKey();
      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(store: store, appearance: appearance),
          ),
        );
        await qaSettle(t);
        final shell = t.state<HomeShellState>(find.byType(HomeShell));
        final drawerButton = find.byTooltip('打开个人菜单').hitTestable();
        expect(drawerButton, findsOneWidget);
        await t.tap(drawerButton);
        await qaSettle(t);
        final drawer = find.byType(Drawer);
        final settingRow = await _visibleRow(t, drawer, '设置');
        await _pressRow(
          t: t,
          root: root,
          label: settingRow,
          tag: 'drawer',
          reduced: mode.reduced,
        );
        expect(drawer, findsOneWidget);
        expect(shell.index, HomeShell.home);
        await t.tap(settingRow);
        await qaSettle(t);
        final settings = find.byType(SettingsPrivacyPage).hitTestable();
        expect(settings, findsOneWidget);
        expect(drawer, findsNothing);

        final appearanceRow = await _visibleRow(t, settings, '外观');
        await _pressRow(
          t: t,
          root: root,
          label: appearanceRow,
          tag: 'settings',
          reduced: mode.reduced,
        );
        expect(settings, findsOneWidget);
        await t.tap(appearanceRow);
        await qaSettle(t);
        final page = find.byType(AppearanceSettingsPage);
        expect(page, findsOneWidget);
        final appearanceBack = find
            .descendant(of: page, matching: find.byType(BackButton))
            .hitTestable();
        expect(appearanceBack, findsOneWidget);
        await t.tap(appearanceBack);
        await qaSettle(t);
        expect(settings, findsOneWidget);
        final settingsBack = find
            .descendant(of: settings, matching: find.byType(BackButton))
            .hitTestable();
        expect(settingsBack, findsOneWidget);
        await t.tap(settingsBack);
        await qaSettle(t);
        expect(settings, findsNothing);
        expect(t.state<HomeShellState>(find.byType(HomeShell)), same(shell));

        final searchButton = find
            .descendant(
              of: find.byType(XHomeHeader),
              matching: find.byTooltip('搜索'),
            )
            .hitTestable();
        expect(searchButton, findsOneWidget);
        await t.tap(searchButton);
        await qaSettle(t);
        expect(shell.index, HomeShell.search);
        final search = find.byType(XSearchPage);
        final row = await _visibleRow(t, search, '校园摄影');
        final more = find.byTooltip('更多选项 · 校园摄影').hitTestable();
        expect(more, findsOneWidget);
        final category = store.discoverableCommunities.singleWhere(
          (g) => g.name == '校园摄影',
        );
        final authorized = store.canReadGroupId(category.id);
        await _pressRow(
          t: t,
          root: root,
          label: row,
          tag: 'discovery',
          separateMenu: more,
          reduced: mode.reduced,
        );
        expect(shell.index, HomeShell.search);
        expect(find.byType(GroupPage), findsNothing);
        expect(store.canReadGroupId(category.id), authorized);

        // Compact adjacent dots retain their original independent round ink.
        final rowContact = _contactFor(t, row);
        final moreContact = _contactFor(t, more, small: true);
        final rowRender = t.renderObject<RenderElasticPress>(rowContact);
        final menuRender = t.renderObject<RenderElasticPress>(moreContact);
        final menuFootprint = _globalFeedback(menuRender);
        expect(menuFootprint.width, closeTo(menuFootprint.height, 1));
        expect(t.getSize(more).shortestSide, greaterThanOrEqualTo(48 - .01));
        final morePress = await t.startGesture(t.getCenter(more));
        await t.pump(_step);
        expect(menuRender.contactColor.a, greaterThan(0));
        expect(rowRender.contactColor.a, 0);
        await advancedShot(t, root, name: 'discovery-menu-icon-held-016');
        await morePress.cancel();
        await qaSettle(t);
        expect(find.byKey(const ValueKey('discovery-menu-clip')), findsNothing);
        expect(row.hitTestable(), findsOneWidget);
        await t.tap(row);
        await qaSettle(t);
        expect(find.byType(GroupPage), findsOneWidget);
        expect(store.canReadGroupId(category.id), authorized);
        expect(t.takeException(), isNull);
      } finally {
        semantics.dispose();
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        appearance.dispose();
        store.dispose();
        messenger.setMockMethodCallHandler(method, null);
      }
    });
  }
}

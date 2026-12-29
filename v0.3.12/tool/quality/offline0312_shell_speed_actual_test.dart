// Same actual offline ForumApp, genuine taps at t0 and 16ms virtual Flutter
// engine samples. These are interaction/visible geometry timings, not Android
// device FPS or wall-clock profiling. No fake animation or server authority.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/settings/settings_privacy.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'advanced_test_support.dart';

const _step = Duration(milliseconds: 16);
const _steps = 42;
final _dir = Platform.environment['RDFZ_ADVANCED_QA_DIR'];
final _styleFilter = Platform.environment['RDFZ_SHELL_TIMING_STYLE'];
Finder _drawer() => find.byType(Drawer, skipOffstage: false);
Finder _drawerItem(String text) => find
    .descendant(of: find.byType(Drawer), matching: find.text(text))
    .hitTestable();
Finder _key(String key) => find.byKey(Key(key));
Finder _profile() => find.byType(XProfilePage).hitTestable();
Finder _search() => find.byType(XSearchPage).hitTestable();
Finder _settings() => find.byType(SettingsPrivacyPage).hitTestable();
Finder _targetFeed() => find.byKey(const PageStorageKey('feed-全校'));
Finder _homeSearch() => find.descendant(
  of: find.byType(XHomeHeader),
  matching: find.byTooltip('搜索'),
);

Finder _postRows(Finder scope) => find.descendant(
  of: scope,
  matching: find.byWidgetPredicate((w) {
    final k = w.key;
    return k is ValueKey<String> &&
        (k.value.startsWith('post-') || k.value.startsWith('preview-'));
  }),
);

bool _hit(Finder f) => f.hitTestable().evaluate().isNotEmpty;
Rect? _rect(WidgetTester t, Finder f) {
  if (f.evaluate().isEmpty) return null;
  final render = t.element(f.first).findRenderObject();
  if (render is! RenderBox || !render.attached || !render.hasSize) return null;
  return t.getRect(f.first);
}

double _visibleWidth(Rect? rect, Rect viewport) {
  if (rect == null || !rect.overlaps(viewport)) return 0;
  return rect.intersect(viewport).width;
}

Map<String, Object?> _motion(WidgetTester t) {
  final f = find.byType(ShellNavMotion);
  if (f.evaluate().isEmpty) return {};
  final m = t.widget<ShellNavMotion>(f.first);
  return {
    'selected': m.selected,
    'dock': m.progress.value,
    'arrivalX': m.arrival.value.dx,
  };
}

Map<String, Object?> _route(WidgetTester t, Finder f) {
  if (f.evaluate().isEmpty) return {'routeCurrent': false, 'routeValue': null};
  final r = ModalRoute.of(t.element(f.first));
  return {
    'routeCurrent': r?.isCurrent ?? false,
    'routeValue': r?.animation?.value,
  };
}

Future<void> _back(WidgetTester t) async {
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  await t.binding.handlePopRoute();
}

class _Trace {
  _Trace(this.t, this.boundary, this.style);
  final WidgetTester t;
  final GlobalKey boundary;
  final String style;
  final Map<String, Object?> results = {};
  Rect get viewport =>
      Offset.zero & (t.view.physicalSize / t.view.devicePixelRatio);

  Future<void> action(
    String name, {
    Finder? tap,
    Future<void> Function()? command,
    required Map<String, Object?> Function() sample,
  }) async {
    final frames = <Map<String, Object?>>[];
    int? pressInk;
    if (tap != null) {
      expect(tap.hitTestable(), findsOneWidget);
      final target = t.getRect(tap);
      if (_dir != null) {
        final resting = await advancedShot(
          t,
          boundary,
          name: '$style-$name-before',
        );
        final gesture = await t.startGesture(t.getCenter(tap));
        await t.pump(_step);
        final pressed = await advancedShot(
          t,
          boundary,
          name: '$style-$name-held-16',
        );
        pressInk = resting.changedIn(pressed, target, threshold: 4);
        await gesture.up();
      } else {
        final gesture = await t.startGesture(t.getCenter(tap));
        await t.pump(_step);
        await gesture.up();
      }
    } else {
      await command!();
    }
    await t.pump();
    final zero = t.binding.clock.now();
    for (var i = 0; i <= _steps; i++) {
      if (i > 0) await t.pump(_step);
      final ms = t.binding.clock.now().difference(zero).inMilliseconds;
      frames.add({'ms': ms, ...sample()});
      if (_dir != null &&
          const [0, 1, 3, 6, 12, 16, 20, 28, 32, 42].contains(i)) {
        await advancedShot(
          t,
          boundary,
          name: '$style-$name-t${ms.toString().padLeft(3, '0')}',
        );
      }
    }
    int? firstBool(String key) {
      for (final f in frames) {
        if (f[key] == true) return f['ms'] as int;
      }
      return null;
    }

    int? firstMatch(String field, Object? expected) {
      for (final f in frames) {
        if (f[field] == expected) return f['ms'] as int;
      }
      return null;
    }

    int? lastStable(List<String> fields) {
      final end = frames.last;
      bool same(Map<String, Object?> f) => fields.every((k) {
        final x = f[k], y = end[k];
        if (x is num && y is num) return (x - y).abs() < .001;
        return x == y;
      });
      // Reaching the observation cap alone does not establish settling.
      for (var i = 0; i <= frames.length - 3; i++) {
        if (frames.skip(i).every(same)) return frames[i]['ms'] as int;
      }
      return null;
    }

    final summary = {
      'pointerDownInkDiffAt16ms': pressInk,
      'firstTargetPresentMs': firstBool('targetPresent'),
      'firstTargetHitMs': firstBool('targetHit'),
      'firstActualRouteCurrentMs': firstBool('routeCurrent'),
      'firstActualKeyboardRequestMs': firstBool('keyboardRequested'),
      'firstOldDrawerGoneMs': firstMatch('drawerPresent', false),
      'firstTargetSelectedMs': firstBool('selectedTarget'),
      'firstGeometricTargetVisibleMs': firstBool('visibleTarget'),
      'lastVisualStableMs': lastStable([
        'drawerWidth',
        'dock',
        'arrivalX',
        'routeValue',
        'fieldWidth',
        'fieldHeight',
        'page',
        'targetWidth',
      ]),
      'last': frames.last,
    };
    results[name] = {'summary': summary, 'frames': frames};
    debugPrint('SHELL_TIMING $style $name ${jsonEncode(summary)}');
  }

  void save() {
    if (_dir == null) return;
    final f = File('$_dir/$style-timing.json');
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        'unit': 'virtual Flutter ms from PointerUp/action; not device FPS',
        'actions': results,
      }),
    );
  }
}

void main() {
  for (final style in MotionStyle.values) {
    if (_styleFilter != null && style.name != _styleFilter) continue;
    testWidgets(
      'real shell timings ${style.name}: drawer, route, search field, result, channel',
      (t) async {
        advancedViewport(t, reduced: style == MotionStyle.off);
        await advancedCjk(t);
        final sem = t.ensureSemantics();
        const channel = MethodChannel('campus.local');
        final m =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        m.setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => m.setMockMethodCallHandler(channel, null));
        final store = ForumStore();
        await t.runAsync(store.load);
        final a = AppearanceController.memory(
          initialDark: false,
          welcomePending: false,
        )..setMotion(style);
        final root = GlobalKey();
        final trace = _Trace(t, root, style.name);
        try {
          await t.pumpWidget(
            RepaintBoundary(
              key: root,
              child: ForumApp(store: store, appearance: a),
            ),
          );
          await qaSettle(t);
          final home = t.state<HomeShellState>(find.byType(HomeShell));
          final active = () => home.index;
          Map<String, Object?> drawerSample() => {
            'drawerPresent': _drawer().evaluate().isNotEmpty,
            'drawerWidth': _visibleWidth(_rect(t, _drawer()), trace.viewport),
            ..._motion(t),
          };
          Future<void> openDrawer(String name) async {
            await trace.action(
              name,
              tap: find.byTooltip('打开个人菜单').hitTestable(),
              sample: () => {
                ...drawerSample(),
                'targetPresent': _drawer().evaluate().isNotEmpty,
                'targetHit': _hit(_drawerItem('个人主页')),
                'visibleTarget':
                    _visibleWidth(_rect(t, _drawer()), trace.viewport) > 1,
              },
            );
            expect(_drawerItem('个人主页'), findsOneWidget);
          }

          await openDrawer('drawer-open');
          await trace.action(
            'drawer-profile',
            tap: _drawerItem('个人主页'),
            sample: () => {
              ...drawerSample(),
              'selectedTarget': active() == HomeShell.profile,
              'targetPresent': find.byType(XProfilePage).evaluate().isNotEmpty,
              'targetHit': _hit(_profile()),
              'visibleTarget':
                  active() == HomeShell.profile &&
                  _visibleWidth(_rect(t, _profile()), trace.viewport) > 1,
            },
          );
          expect(active(), HomeShell.profile);
          expect(_profile(), findsOneWidget);
          expect(_drawer(), findsNothing);
          await trace.action(
            'profile-home',
            tap: qaSemanticButton('首页').first,
            sample: () => {
              ..._motion(t),
              'selectedTarget': active() == HomeShell.home,
              'targetPresent': _homeSearch().evaluate().isNotEmpty,
              'targetHit': _hit(_homeSearch()),
              'visibleTarget': active() == HomeShell.home,
            },
          );
          expect(active(), HomeShell.home);
          await openDrawer('drawer-open-for-settings');
          await trace.action(
            'drawer-settings',
            tap: _drawerItem('设置'),
            sample: () => {
              ...drawerSample(),
              ..._route(t, find.byType(SettingsPrivacyPage)),
              'targetPresent': find
                  .byType(SettingsPrivacyPage)
                  .evaluate()
                  .isNotEmpty,
              'targetHit': _hit(_settings()),
              'visibleTarget':
                  _visibleWidth(_rect(t, _settings()), trace.viewport) > 1,
            },
          );
          expect(_settings(), findsOneWidget);
          expect(_drawer(), findsNothing);
          await trace.action(
            'settings-back',
            command: () => _back(t),
            sample: () => {
              ..._motion(t),
              ..._route(t, find.byType(SettingsPrivacyPage)),
              'targetPresent': find.byType(HomeShell).evaluate().isNotEmpty,
              'targetHit': _hit(_homeSearch()),
              'visibleTarget': _hit(_homeSearch()),
            },
          );
          expect(_settings(), findsNothing);
          if (Platform.environment['RDFZ_SHELL_TIMING_DRAWER_ONLY'] == '1')
            return;
          await trace.action(
            'home-search',
            tap: _homeSearch().hitTestable(),
            sample: () => {
              ..._motion(t),
              'selectedTarget': active() == HomeShell.search,
              'targetPresent': find.byType(XSearchPage).evaluate().isNotEmpty,
              'targetHit': _hit(_key('search-live-field')),
              'visibleTarget':
                  active() == HomeShell.search &&
                  _visibleWidth(_rect(t, _search()), trace.viewport) > 1,
            },
          );
          expect(active(), HomeShell.search);
          final field = _key('search-live-field');
          Map<String, Object?> searchSample() {
            final editor = find.byType(EditableText).hitTestable();
            final fieldRect = _rect(t, field);
            return {
              'targetPresent': _key('search-editor').evaluate().isNotEmpty,
              'targetHit': _hit(editor),
              'keyboardRequested': t.testTextInput.isVisible,
              'focus':
                  editor.evaluate().isNotEmpty &&
                  t.widget<EditableText>(editor.first).focusNode.hasFocus,
              'fieldWidth': fieldRect?.width,
              'fieldHeight': fieldRect?.height,
            };
          }

          await trace.action(
            'search-focus',
            tap: field.hitTestable(),
            sample: searchSample,
          );
          expect(_key('search-editor'), findsOneWidget);
          expect(t.testTextInput.isVisible, isTrue);
          await t.enterText(
            find.byType(EditableText).hitTestable().first,
            '明信片',
          );
          await t.pump();
          final result = find.byKey(const PageStorageKey('search-results'));
          final resultRows = _postRows(result);
          await trace.action(
            'search-submit',
            command: () =>
                t.testTextInput.receiveAction(TextInputAction.search),
            sample: () => {
              ...searchSample(),
              'targetPresent': resultRows.evaluate().isNotEmpty,
              'targetHit': _hit(resultRows),
              'resultViewportPresent': result.evaluate().isNotEmpty,
              'visibleTarget':
                  _visibleWidth(_rect(t, result), trace.viewport) > 1,
            },
          );
          expect(result, findsOneWidget);
          expect(resultRows.hitTestable().evaluate(), isNotEmpty);
          await trace.action(
            'search-result-back',
            command: () => _back(t),
            sample: () => {
              ...searchSample(),
              'targetPresent': find
                  .byKey(const PageStorageKey('search-discover'))
                  .evaluate()
                  .isNotEmpty,
              'targetHit': _hit(
                find.byKey(const PageStorageKey('search-discover')),
              ),
            },
          );
          expect(result, findsNothing);
          await trace.action(
            'search-home-back',
            command: () => _back(t),
            sample: () => {
              ..._motion(t),
              'selectedTarget': active() == HomeShell.home,
              'targetPresent': _homeSearch().evaluate().isNotEmpty,
              'targetHit': _hit(_homeSearch()),
              'visibleTarget': active() == HomeShell.home,
            },
          );
          expect(active(), HomeShell.home);
          final strip = find.byKey(const Key('channel-scroll-strip'));
          final school = find
              .descendant(of: strip, matching: find.text('全校'))
              .hitTestable();
          final index = ForumStore.tabs.indexOf('全校');
          await trace.action(
            'channel-school',
            tap: school,
            sample: () {
              final c = t.widget<TabBar>(strip).controller!;
              final rect = _rect(t, _targetFeed());
              return {
                'selectedTarget': c.index == index,
                'targetPresent': _postRows(_targetFeed()).evaluate().isNotEmpty,
                'targetHit': _hit(_postRows(_targetFeed())),
                'feedViewportPresent': _targetFeed().evaluate().isNotEmpty,
                'visibleTarget': _visibleWidth(rect, trace.viewport) > 1,
                'targetWidth': _visibleWidth(rect, trace.viewport),
                'page': c.animation?.value,
              };
            },
          );
          expect(t.widget<TabBar>(strip).controller!.index, index);
          expect(t.takeException(), isNull);
        } finally {
          trace.save();
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          sem.dispose();
          a.dispose();
          store.dispose();
        }
      },
    );
  }
}

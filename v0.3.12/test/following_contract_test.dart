import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/components/home/tabs_header.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/follow/follow_lists.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/feed_arrival.dart';
import 'package:tweaxy/widgets/post_tile.dart';

const _channel = MethodChannel('tg.follow.contract');
final _now = DateTime.utc(2026, 12, 28);
final _out = Platform.environment['RDFZ_FOLLOW_STILLS'];
final _root = GlobalKey();
bool _loadedFonts = false;

class _Disk {
  String raw = '{}';
  bool failWrite = false, failRead = false;
  int writes = 0;
  Future<Object?> call(MethodCall call) async {
    if (call.method == 'read') {
      if (failRead) throw PlatformException(code: 'read-failure');
      return raw;
    }
    if (call.method == 'save') {
      ++writes;
      if (failWrite) throw PlatformException(code: 'write-failure');
      raw = call.arguments as String;
    }
    return null;
  }

  Map<String, dynamic> get data => jsonDecode(raw) as Map<String, dynamic>;
}

void _install(_Disk disk) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_channel, disk.call);
  addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
}

Future<ForumStore> _store() async {
  final result = ForumStore(channel: _channel, clock: () => _now);
  await result.load();
  addTearDown(result.dispose);
  return result;
}

Post _record(
  String id,
  String author,
  int minutesAgo, {
  bool approved = true,
  String board = '全校',
  String? group,
  int likes = 0,
  bool mine = false,
  String clazz = 'other-class',
}) => Post(
  id: id,
  authorId: author,
  body: '校园讨论 $id',
  classId: clazz,
  board: board,
  groupId: group,
  publication: PublicationState()..approvedRevision = approved ? 0 : null,
  at: _now.subtract(Duration(minutes: minutesAgo)).millisecondsSinceEpoch,
  timeLabel: '昨天',
  likes: likes,
  mine: mine,
);

List<String> _followIds(ForumStore s) =>
    s.feedFor('正在关注').map((p) => p.id).toList();
Finder _row(String id) => find.byKey(ValueKey('post-$id'));
Finder _cues() => find.byWidgetPredicate(
  (w) => w.runtimeType.toString() == 'FeedArrivalAvatar',
);

Future<void> _fonts(WidgetTester t) async {
  if (_out == null || _loadedFonts) return;
  final dir = Platform.environment['CJK_FONT_DIR'] ?? '';
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '';
  await t.runAsync(() async {
    for (final family in [
      'Roboto',
      'MiSans',
      'Noto Sans CJK SC',
      'NotoSansSC',
      'sans-serif',
      'FlutterTest',
      'MaterialIcons',
    ]) {
      final files = family == 'MaterialIcons'
          ? ['$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']
          : ['$dir/NotoSansCJKsc-Regular.otf', '$dir/NotoSansCJKsc-Bold.otf'];
      final loader = FontLoader(family);
      var available = false;
      for (final file in files.map(File.new)) {
        if (!file.existsSync()) continue;
        available = true;
        loader.addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())),
        );
      }
      if (available) await loader.load();
    }
  });
  _loadedFonts = true;
}

Future<void> _shot(WidgetTester t, String name) async {
  if (_out == null) return;
  await t.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      try {
        await precacheImage((e.widget as Image).image, e);
      } catch (_) {}
    }
  });
  await t.pumpAndSettle();
  await t.runAsync(() async {
    final boundary =
        _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$_out/$name.png');
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(
        data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

Future<void> _boot(WidgetTester t, ForumStore s) async {
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = const Size(792, 1760);
  t.view.padding = const FakeViewPadding(top: 48, bottom: 36);
  t.view.viewPadding = const FakeViewPadding(top: 48, bottom: 36);
  addTearDown(t.view.reset);
  final appearance = AppearanceController.memory(
    initialDark: false,
    welcomePending: false,
  );
  addTearDown(appearance.dispose);
  await _fonts(t);
  await t.pumpWidget(
    RepaintBoundary(
      key: _root,
      child: ForumApp(store: s, appearance: appearance),
    ),
  );
  await t.pump();
  await t.pump(const Duration(seconds: 2));
  await t.pumpAndSettle();
  await t.tap(find.byTooltip('其他分区与排序').hitTestable());
  await t.pumpAndSettle();
  await t.tap(find.text('正在关注').hitTestable().first);
  await t.pumpAndSettle();
}

Future<void> _back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'following chronology never grants authorization; revoke and hide immediately',
    () async {
      final disk = _Disk();
      _install(disk);
      final s = await _store();
      final recent = _record('recent', 'focus', 1500);
      final oldHot = _record('old-hot', 'orbit', 1510, likes: 9000);
      final own = _record(
        'my-public',
        ForumStore.meId,
        1505,
        mine: true,
        clazz: ForumStore.demoClass,
      );
      final hidden = _record('hidden', 'focus', 1490);
      s.posts
        ..clear()
        ..addAll([
          oldHot,
          recent,
          own,
          hidden,
          _record('pending-other', 'orbit', 1450, approved: false),
          _record('class-private', 'focus', 1450, board: '本班级'),
          _record(
            'own-class-only',
            ForumStore.meId,
            1460,
            board: '本班级',
            mine: true,
            clazz: ForumStore.demoClass,
          ),
          _record('group-private', 'orbit', 1400, group: 'private-room'),
          _record('not-followed', 'court', 1460),
        ]);
      s.hidden.add(hidden.id);
      s.replies.add(
        Reply(
          id: 'private-reply',
          postId: recent.id,
          authorId: 'orbit',
          body: '外班评论不应公开',
          classId: 'other-class',
        ),
      );
      expect(s.setFollowing('focus', true), isTrue);
      expect(s.setFollowing('orbit', true), isTrue);
      expect(s.setFollowing(ForumStore.meId, true), isFalse);
      expect(s.setFollowing('fictional-unknown-id', true), isFalse);
      expect(s.following, {'focus', 'orbit'});
      expect(_followIds(s), ['recent', 'my-public', 'old-hot']);
      expect(s.visibleReplyCount(recent), 0);
      expect(s.repliesTo(recent), isEmpty);
      s.toggleLike(oldHot);
      expect(_followIds(s), ['recent', 'my-public', 'old-hot']);
      recent.publication.changed();
      expect(_followIds(s), ['my-public', 'old-hot']);
      expect(s.setFollowing('orbit', false), isFalse);
      expect(_followIds(s), ['my-public']);
      expect(await s.lastSave, isTrue);
      final loaded = await _store();
      expect(loaded.following, {'focus'});
    },
  );

  test(
    'legacy invalid ids discarded; latest reversal survives durable retry only',
    () async {
      final disk = _Disk()
        ..raw = jsonEncode({
          'following': ['光影社', ForumStore.meId, 'ghost'],
        });
      _install(disk);
      final s = await _store();
      expect(s.following, {'focus'});
      final unchanged = disk.raw;
      disk.failWrite = true;
      expect(s.toggleFollow('focus'), isFalse);
      expect(s.toggleFollow('orbit'), isTrue);
      expect(s.toggleFollow('orbit'), isFalse);
      expect(s.setFollowing('radio', true), isTrue);
      expect(await s.lastSave, isFalse);
      expect(s.following, {'radio'});
      expect(s.saveError, isNotNull);
      expect(disk.raw, unchanged);
      disk.failWrite = false;
      expect(await s.save(), isTrue);
      expect(s.saveError, isNull);
      expect(disk.data['following'], ['radio']);
      final restored = await _store();
      expect(restored.following, {'radio'});
      final writes = disk.writes;
      expect(restored.setFollowing('radio', true), isTrue);
      expect(disk.writes, writes);
      disk.failRead = true;
      final failed = await _store();
      expect(failed.loadError, isNotNull);
      expect(failed.setFollowing('focus', true), isFalse);
      expect(failed.following, isEmpty);
    },
  );

  testWidgets(
    'actual empty Following → search → follow → retry → list → confirmed unfollow',
    (t) async {
      final disk = _Disk();
      _install(disk);
      final s = await _store();
      // Controlled collision: a different known account claims the target's
      // display handle and precedes it in lookup order. Only actual IDs bind.
      final original = Map.of(s.users);
      s.users
        ..clear()
        ..['lookalike'] = const UserProfile(
          id: 'lookalike',
          name: '测试中的另一位同学',
          handle: '@focus',
          glyph: AvatarGlyph.person,
        )
        ..addAll(original);
      await _boot(t, s);
      expect(find.text('关注同学后，就能在这里看到他们的公开动态。'), findsOneWidget);
      final discover = find.byType(FollowDiscoverButton).hitTestable();
      expect(discover, findsOneWidget);
      expect(
        t.getSize(discover).shortestSide,
        greaterThanOrEqualTo(48 - .0001),
      );
      await _shot(t, '01-empty-following');
      await t.tap(discover);
      await t.pumpAndSettle();
      expect(find.byType(XSearchPage), findsOneWidget);
      await t.tap(find.bySemanticsLabel('搜索帖子、昵称或群组').hitTestable());
      await t.pumpAndSettle();
      await t.enterText(find.byType(EditableText), '光影社');
      await t.pumpAndSettle();
      await t.tap(find.text('搜索「光影社」').hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(Tab, '用户').hitTestable());
      await t.pumpAndSettle();
      final searchFollow = find
          .descendant(of: find.byType(XSearchPage), matching: find.text('关注'))
          .hitTestable();
      expect(searchFollow, findsOneWidget);
      await t.tap(searchFollow);
      await t.pumpAndSettle();
      expect(s.following, {'focus'});
      expect(s.isFollowing('lookalike'), isFalse);
      await t.tap(find.text('已关注').hitTestable());
      await t.pumpAndSettle();
      expect(s.following, isEmpty);
      // The search header also contains the current query '光影社'. Tap
      // the actual unique result row's handle, never that header label.
      final resultHandle = find.text('@focus').hitTestable();
      expect(resultHandle, findsOneWidget);
      expect(
        find.ancestor(of: resultHandle, matching: find.byType(InkWell)),
        findsWidgets,
      );
      expect(find.byType(XSearchPage), findsOneWidget);
      await t.tap(resultHandle);
      await t.pumpAndSettle();
      final profile = find.byType(XProfilePage);
      if (profile.evaluate().isEmpty) {
        await _shot(t, '02-navigation-failure');
      }
      expect(profile, findsOneWidget);
      expect(find.byType(XSearchPage), findsNothing);
      final other = t.widget<XProfilePage>(profile);
      expect(other.userId, 'focus');
      expect(other.followingAvailable, isFalse);
      expect(other.followersAvailable, isFalse);
      expect(other.onFollowingTap, isNull);
      expect(other.onFollowersTap, isNull);
      final followText = find.descendant(
        of: profile,
        matching: find.text('关注'),
      );
      final followButton = find.ancestor(
        of: followText,
        matching: find.byType(TextButton),
      );
      expect(followButton, findsOneWidget);
      expect(
        t.getSize(followButton).shortestSide,
        greaterThanOrEqualTo(48 - .0001),
      );
      await _shot(t, '02-peer-profile-no-fake-counts');

      disk.failWrite = true;
      await t.tap(followButton);
      await t.pumpAndSettle();
      expect(s.isFollowing('focus'), isTrue);
      expect(s.saveError, isNotNull);
      final retry = find
          .byKey(const ValueKey('save-error-retry'))
          .hitTestable();
      expect(retry, findsOneWidget);
      expect(t.getSize(retry).shortestSide, greaterThanOrEqualTo(48 - .0001));
      expect(find.text('已关注').hitTestable(), findsOneWidget);
      await _shot(t, '03-genuine-save-failure');
      disk.failWrite = false;
      await t.tap(retry);
      await t.pumpAndSettle();
      expect(s.saveError, isNull);
      expect(disk.data['following'], ['focus']);
      await _back(t);
      // Search may first dismiss the editor before the route itself closes.
      for (
        var i = 0;
        i < 3 && find.byType(XSearchPage).evaluate().isNotEmpty;
        i++
      ) {
        await _back(t);
      }
      expect(find.byType(XSearchPage), findsNothing);
      expect(_row('s1'), findsOneWidget);
      expect(_row('s2'), findsNothing);
      await _shot(t, '04-real-following-feed');

      await t.tap(find.byTooltip('打开个人菜单').hitTestable());
      await t.pumpAndSettle();
      final menu = find.byType(XHomeDrawer);
      expect(t.widget<XHomeDrawer>(menu).followingCount, 1);
      expect(t.widget<XHomeDrawer>(menu).followersCount, isNull);
      final unknownFollowers = find
          .descendant(of: menu, matching: find.text('关注者', findRichText: true))
          .hitTestable();
      expect(unknownFollowers, findsOneWidget);
      expect(find.text('0 关注者', findRichText: true), findsNothing);
      await t.tap(unknownFollowers);
      await t.pumpAndSettle();
      final list = find.byType(FollowListsPage);
      expect(list, findsOneWidget);
      expect(t.widget<FollowListsPage>(list).following.single.id, 'focus');
      expect(t.widget<FollowListsPage>(list).followersAvailable, isFalse);
      expect(find.text('关注者尚未同步'), findsOneWidget);
      expect(find.text('还没有关注者'), findsNothing);
      await t.tap(find.text('正在关注').hitTestable().first);
      await t.pumpAndSettle();
      final action = find.byType(FollowButton).hitTestable();
      expect(t.getSize(action).shortestSide, greaterThanOrEqualTo(48 - .0001));
      await _shot(t, '05-own-following-list');
      await t.tap(action);
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      await t.tap(find.text('取消').hitTestable());
      await t.pumpAndSettle();
      expect(s.following, {'focus'});
      await t.tap(find.text('关注者').hitTestable().first);
      await t.pumpAndSettle();
      expect(find.text('关注者尚未同步'), findsOneWidget);
      expect(find.text('还没有关注者'), findsNothing);
      await t.tap(find.text('正在关注').hitTestable().first);
      await t.pumpAndSettle();
      await t.tap(action);
      await t.pumpAndSettle();
      await _shot(t, '06-confirm-unfollow');
      await t.tap(find.text('取消关注').hitTestable());
      await t.pumpAndSettle();
      expect(s.following, isEmpty);
      expect(find.byType(FollowDiscoverButton).hitTestable(), findsOneWidget);
      expect(disk.data['following'], isEmpty);
      await _back(t);
      expect(_row('s1'), findsNothing);
      expect(find.byType(FollowDiscoverButton).hitTestable(), findsOneWidget);
      final restored = await _store();
      expect(restored.following, isEmpty);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump();
    },
  );

  testWidgets(
    'old history added by following stays silent through staged merge; actual new post animates',
    (t) async {
      final disk = _Disk();
      _install(disk);
      final s = await _store();
      s.posts.clear();
      for (var i = 0; i < 25; i++) {
        s.posts.add(_record('old-read-$i', 'focus', 1800 + i));
      }
      s.posts.add(_record('old-new-subscription', 'orbit', 1700));
      s.setFollowing('focus', true);
      await s.lastSave;
      await _boot(t, s);
      expect(_row('old-read-0'), findsOneWidget);
      // The literal 'feed' key belongs only to the class channel. Locate
      // the actual visible Following row's vertical scroll owner instead.
      final scroll = find.ancestor(
        of: _row('old-read-0'),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Scrollable &&
              axisDirectionToAxis(w.axisDirection) == Axis.vertical,
        ),
      );
      expect(scroll, findsOneWidget);
      await t.drag(scroll, const Offset(0, -1100));
      await t.pumpAndSettle();
      expect(_row('old-read-0').hitTestable(), findsNothing);
      final visible = find.byType(PostTile).hitTestable().first;
      final anchorId = t.widget<PostTile>(visible).data.id;
      final anchor = t.getRect(_row(anchorId));
      s.setFollowing('orbit', true);
      await t.pump();
      expect(_cues(), findsNothing);
      await t.pumpAndSettle();
      expect(t.getRect(_row(anchorId)), anchor);
      debugPrint('FOLLOWING_READING_ANCHOR $anchorId $anchor preserved');
      final pill = find.text('1 条新动态').hitTestable();
      expect(pill, findsOneWidget);
      expect(_cues(), findsNothing);
      await t.tap(pill);
      for (var i = 0; i < 50; i++) {
        await t.pump(const Duration(milliseconds: 16));
        expect(_cues(), findsNothing);
      }
      await t.pumpAndSettle();
      expect(_row('old-new-subscription').hitTestable(), findsOneWidget);
      s.posts.add(_record('truly-new', 'focus', 1600));
      await s.save();
      await t.pump();
      expect(_row('truly-new').hitTestable(), findsOneWidget);
      final cue = find.descendant(of: _row('truly-new'), matching: _cues());
      expect(cue, findsOneWidget);
      await t.pumpAndSettle();
      if (cue.evaluate().isNotEmpty) {
        final paint = t.renderObject<RenderFeedArrivalAvatar>(cue);
        expect(paint.progress, 1);
        expect(paint.visualShift, 0);
        expect(paint.inkAlpha, lessThan(.001));
      }
      expect(t.binding.transientCallbackCount, 0);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump();
    },
  );

  testWidgets(
    '320dp 200% real follow target; cancel, stale confirmation and reduced feedback',
    (t) async {
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = const Size(640, 1440);
      addTearDown(t.view.reset);
      await _fonts(t);
      var on = false, reduced = false, callbacks = 0;
      late StateSetter assign;
      await t.pumpWidget(
        RepaintBoundary(
          key: _root,
          child: MaterialApp(
            theme: buildXTheme(brightness: Brightness.light),
            home: StatefulBuilder(
              builder: (context, setState) {
                assign = setState;
                return MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(2),
                    disableAnimations: reduced,
                  ),
                  child: Scaffold(
                    body: UserCard(
                      user: FollowUser(
                        id: 'follow-fixture',
                        name: '校园里非常长的名字示例',
                        handle: 'long_fixture',
                        isFollowing: on,
                      ),
                      onToggleFollow: () => setState(() {
                        on = !on;
                        callbacks++;
                      }),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      final button = find.byType(FollowButton);
      expect(t.getSize(button).shortestSide, greaterThanOrEqualTo(48 - .0001));
      final bounds = t.getRect(button);
      final gesture = await t.startGesture(t.getCenter(button));
      await t.pump(const Duration(milliseconds: 50));
      await gesture.cancel();
      await t.pumpAndSettle();
      expect(callbacks, 0);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(on, isTrue);
      expect(callbacks, 1);
      final after = t.getRect(button);
      final deltas = [
        (after.left - bounds.left).abs(),
        (after.top - bounds.top).abs(),
        (after.right - bounds.right).abs(),
        (after.bottom - bounds.bottom).abs(),
      ];
      debugPrint('FOLLOWING_TARGET_RECT $bounds → $after, deltas=$deltas');
      for (final delta in deltas) {
        expect(delta, lessThanOrEqualTo(1e-6));
      }
      await _shot(t, '07-320dp-200percent-following');
      await t.tap(button);
      await t.pumpAndSettle();
      final cancel = find.text('取消');
      expect(
        t
            .getRect(
              find.ancestor(of: cancel, matching: find.byType(InkWell)).first,
            )
            .height,
        greaterThanOrEqualTo(48 - .0001),
      );
      await t.tap(cancel);
      await t.pumpAndSettle();
      expect(on, isTrue);
      await t.tap(button);
      await t.pumpAndSettle();
      // Actual monitored relation changes while the confirmation is open.
      assign(() => on = false);
      await t.pumpAndSettle();
      await t.tap(find.text('取消关注').hitTestable());
      await t.pumpAndSettle();
      expect(on, isFalse);
      expect(callbacks, 1);
      assign(() => reduced = true);
      await t.pumpAndSettle();
      FocusScope.of(t.element(button)).unfocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(on, isTrue);
      expect(callbacks, 2);
      expect(find.text('关注'), findsNothing);
      expect(find.text('正在关注'), findsOneWidget);
      await t.pumpAndSettle();
      expect(t.binding.transientCallbackCount, 0);
      expect(t.takeException(), isNull);

      // The actual compact Drawer exposes an unknown follower relation as a
      // text-only 48dp entry even at 200% scale, not as a fabricated zero.
      int remoteEntry = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: buildXTheme(brightness: Brightness.light),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: Scaffold(
                body: XHomeDrawer(
                  followingCount: 3,
                  followersCount: null,
                  onFollowersTap: () => remoteEntry++,
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final unknown = find.text('关注者', findRichText: true).hitTestable();
      expect(unknown, findsOneWidget);
      expect(find.text('0 关注者', findRichText: true), findsNothing);
      final target = find
          .ancestor(of: unknown, matching: find.byType(InkWell))
          .first;
      expect(t.getSize(target).shortestSide, greaterThanOrEqualTo(48 - .0001));
      await t.tap(unknown);
      await t.pumpAndSettle();
      expect(remoteEntry, 1);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump();
    },
  );
}

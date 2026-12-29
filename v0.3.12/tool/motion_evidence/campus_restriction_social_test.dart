// Actual application routes. Mock authoritative state and local disk only.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/campus_identity.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import '../quality/advanced_test_support.dart';
import 'campus_restriction_test.dart' as fixture;
import 'local_receipt_integration_test.dart' as evidence;

class _LocalDisk extends MethodChannel {
  _LocalDisk() : super('restriction.social.fixture.local');
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    if (method == 'read') return '{}' as T?;
    return null;
  }
}

Future<ForumStore> localFixtureStore(
  WidgetTester t,
  CampusRestrictionDirectory restrictions,
) async {
  final store = ForumStore(
    channel: _LocalDisk(),
    campusRestrictions: restrictions,
  );
  await store.load();
  return store;
}

Finder followControl(Finder page, {required bool following}) => find.ancestor(
  of: find.descendant(of: page, matching: find.text(following ? '已关注' : '关注')),
  matching: find.byType(TextButton),
);

// Measure the rasterized label, not only a Text widget or its style. The
// non-glyph surface sample must contrast with actual rendered glyph pixels.
Future<void> assertDisabledInk(
  WidgetTester t,
  GlobalKey key,
  Finder button,
  String scene,
) async {
  expect(t.widget<TextButton>(button).onPressed, isNull);
  final control = t.getRect(button);
  expect(control.shortestSide, greaterThanOrEqualTo(47.9));
  final text = find.descendant(of: button, matching: find.text('关注'));
  expect(text, findsOneWidget);
  final label = t.getRect(text);
  expect(label.width, greaterThan(20));
  final shot = await advancedShot(t, key);
  final back = shot.lumaOf(Offset(control.left + 10, control.center.dy));
  var count = 0;
  var strongest = 1.0;
  for (var y = label.top.ceil(); y < label.bottom.floor(); y++) {
    for (var x = label.left.ceil(); x < label.right.floor(); x++) {
      final ink = shot.lumaOf(Offset(x.toDouble(), y.toDouble()));
      final bright = ink > back ? ink : back;
      final dark = ink < back ? ink : back;
      final ratio = (bright + .05) / (dark + .05);
      if (ratio >= 4.5) count++;
      if (ratio > strongest) strongest = ratio;
    }
  }
  // At least twelve actual high-contrast glyph pixels (not the outline);
  // both light/dark. A black pill with a black label produces zero.
  print(
    'RESTRICTION_LABEL_RASTER $scene control=$control '
    'label=$label qualifyingPixels=$count maxContrast=$strongest',
  );
  expect(count, greaterThanOrEqualTo(12));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'restriction reaches search, profile, detail and real cancellation',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final directory = CampusRestrictionDirectory();
      // The real local store's usual method channel is mocked only at disk.
      final disk = await localFixtureStore(t, directory);
      final ids = CampusIdentityDirectory();
      final theme = AppearanceController.memory(
        initialDark: false,
        welcomePending: false,
      );
      final key = GlobalKey(), semantics = t.ensureSemantics();
      void restrict({bool blocked = true}) =>
          directory.updateFromVerifiedServer(
            viewerId: disk.campusSession.memberId,
            restriction: blocked
                ? fixture.denied({
                    CampusAction.follow,
                    CampusAction.publishPost,
                  })
                : null,
          );
      try {
        await fixture.mountApp(t, key, disk, theme, ids);
        unawaited(
          Navigator.of(
            t.element(evidence.fab.first),
          ).pushNamed(AppRoutes.search),
        );
        await evidence.settle(t);
        final search = find.byType(XSearchPage);
        expect(search, findsOneWidget);
        await t.tap(find.bySemanticsLabel('搜索帖子、昵称或群组').hitTestable());
        await evidence.settle(t);
        await t.enterText(find.byType(EditableText), '光影社');
        await evidence.settle(t);
        await t.tap(find.text('搜索「光影社」').hitTestable());
        await evidence.settle(t);
        await t.tap(find.widgetWithText(Tab, '用户').hitTestable());
        await evidence.settle(t);
        expect(find.text('@focus').hitTestable(), findsOneWidget);
        final follow = followControl(search, following: false);
        expect(t.widget<TextButton>(follow).onPressed, isNotNull);
        await t.tap(follow.hitTestable());
        await evidence.settle(t);
        expect(disk.isFollowing('focus'), isTrue);
        restrict();
        await evidence.settle(t);
        final existing = followControl(search, following: true);
        expect(t.widget<TextButton>(existing).onPressed, isNotNull);
        await t.tap(existing.hitTestable());
        await evidence.settle(t);
        expect(disk.isFollowing('focus'), isFalse);
        expect(t.widget<TextButton>(follow).onPressed, isNull);
        expect(t.getSize(follow).shortestSide, greaterThanOrEqualTo(47.9));
        await t.tap(follow.hitTestable(), warnIfMissed: false);
        await evidence.settle(t);
        expect(disk.isFollowing('focus'), isFalse);
        expect(search, findsOneWidget); // parent row must not activate
        expect(find.byType(XProfilePage), findsNothing);
        await assertDisabledInk(t, key, follow, 'search-light');
        await evidence.shot(t, key, 'restriction-search-follow');
        theme.setDark(true);
        await evidence.settle(t);
        await assertDisabledInk(t, key, follow, 'search-dark');
        await evidence.shot(t, key, 'restriction-search-follow-dark');
        theme.setDark(false);
        await evidence.settle(t);
        await t.tap(find.text('@focus').hitTestable());
        await evidence.settle(t);
        final profile = find.byType(XProfilePage);
        expect(profile, findsOneWidget);
        expect(t.widget<XProfilePage>(profile).userId, 'focus');
        final profileFollow = followControl(profile, following: false);
        expect(t.widget<TextButton>(profileFollow).onPressed, isNull);
        expect(
          t.getSize(profileFollow).shortestSide,
          greaterThanOrEqualTo(47.9),
        );
        await assertDisabledInk(t, key, profileFollow, 'profile-light');
        await evidence.shot(t, key, 'restriction-profile-follow');
        theme.setDark(true);
        await evidence.settle(t);
        await assertDisabledInk(t, key, profileFollow, 'profile-dark');
        await evidence.shot(t, key, 'restriction-profile-follow-dark');
        theme.setDark(false);
        await evidence.settle(t);
        restrict(blocked: false);
        await evidence.settle(t);
        expect(t.widget<TextButton>(profileFollow).onPressed, isNotNull);
        await t.tap(profileFollow.hitTestable());
        await evidence.settle(t);
        expect(disk.isFollowing('focus'), isTrue);
        restrict();
        await evidence.settle(t);
        final profileExisting = followControl(profile, following: true);
        expect(t.widget<TextButton>(profileExisting).onPressed, isNotNull);
        await t.tap(profileExisting.hitTestable());
        await evidence.settle(t);
        expect(disk.isFollowing('focus'), isFalse);
        final p = disk.postById('s2')!;
        // Current real school post; a publish restriction is not a read ban.
        expect(disk.inSchool(p), isTrue);
        final before = p.reposted, count = p.reposts;
        expect(disk.toggleRepost(p), before);
        expect(p.reposts, count);
        unawaited(PostDetailScreen.open(t.element(profile), p.id));
        await evidence.settle(t);
        final detail = find.byType(PostDetailScreen);
        expect(detail, findsOneWidget);
        final detailFollow = followControl(detail, following: false);
        expect(t.widget<TextButton>(detailFollow).onPressed, isNull);
        expect(
          t.getSize(detailFollow).shortestSide,
          greaterThanOrEqualTo(47.9),
        );
        restrict(blocked: false);
        await evidence.settle(t);
        expect(t.widget<TextButton>(detailFollow).onPressed, isNotNull);
        await t.tap(detailFollow.hitTestable());
        await evidence.settle(t);
        expect(disk.isFollowing('orbit'), isTrue);
        restrict();
        await evidence.settle(t);
        final detailExisting = followControl(detail, following: true);
        expect(t.widget<TextButton>(detailExisting).onPressed, isNotNull);
        await t.tap(detailExisting.hitTestable());
        await evidence.settle(t);
        expect(disk.isFollowing('orbit'), isFalse);
        expect(disk.canReadCampusPost(p), isTrue);
        await evidence.shot(t, key, 'restriction-detail-follow');
      } finally {
        semantics.dispose();
        await evidence.finish(t, disk, theme);
        directory.dispose();
        ids.dispose();
      }
    },
  );
}

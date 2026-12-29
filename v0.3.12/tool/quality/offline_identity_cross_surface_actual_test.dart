// Real offline routes, not reconstructed visual widgets. Exact identities on
// screen and after live retained theme changes. No physical-phone FPS claim.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/widgets/visual/forum_color.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/usage/usage_health.dart';
import 'package:tweaxy/widgets/post_tile.dart';

import 'advanced_test_support.dart';

final _strict = Platform.environment['RDFZ_IDENTITY_NEW'] == '1';

Finder _scroll(Finder scope) => find
    .descendant(
      of: scope,
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ),
    )
    .hitTestable()
    .first;

Future<void> _back(WidgetTester t) async {
  // Actual platform Back; custom semantic back controls need not be BackButton.
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  await t.binding.handlePopRoute();
  await qaSettle(t);
}

List<Color?> _runColors(InlineSpan span, int lo, int hi) {
  int offset = 0;
  final result = <Color?>[];
  void visit(InlineSpan s, TextStyle inherited) {
    final style = inherited.merge(s.style);
    if (s is TextSpan) {
      final length = s.text?.length ?? 0;
      if (offset < hi && offset + length > lo) result.add(style.color);
      offset += length;
      for (final child in s.children ?? const <InlineSpan>[]) {
        visit(child, style);
      }
    } else if (s is PlaceholderSpan) {
      offset++;
    }
  }

  visit(span, const TextStyle());
  return result;
}

bool _painted(RenderObject r) {
  for (RenderObject? p = r; p != null; p = p.parent) {
    if (p is RenderOffstage && p.offstage) return false;
    if (p is RenderOpacity && p.opacity < .99) return false;
    if (p is RenderAnimatedOpacity && p.opacity.value < .99) {
      return false;
    }
  }
  return true;
}

int _nearInk(AdvancedShot shot, Rect box, bool dark) {
  final l = box.left.floor().clamp(0, shot.width).toInt();
  final r = box.right.ceil().clamp(0, shot.width).toInt();
  final top = box.top.floor().clamp(0, shot.height).toInt();
  final bottom = box.bottom.ceil().clamp(0, shot.height).toInt();
  var n = 0;
  for (var y = top; y < bottom; y++) {
    for (var x = l; x < r; x++) {
      final i = (y * shot.width + x) * 4;
      final a = shot.rgba[i];
      final b = shot.rgba[i + 1];
      final c = shot.rgba[i + 2];
      final min = math.min(a, math.min(b, c));
      final max = math.max(a, math.max(b, c));
      if (max - min < 20 && (dark ? min >= 210 : max <= 45)) n++;
    }
  }
  return n;
}

Future<void> _ink(
  WidgetTester t,
  GlobalKey boundary,
  Finder scope,
  String tag,
  bool dark, {
  required List<String> ids,
  List<String> optionalIds = const [],
  List<String> secondary = const [],
}) async {
  final shot = await advancedShot(t, boundary, name: tag);
  final glyphs = find.descendant(of: scope, matching: find.byType(RichText));
  final viewport =
      Offset.zero & Size(shot.width.toDouble(), shot.height.toDouble());
  final target = dark ? Colors.white.toARGB32() : Colors.black.toARGB32();
  void check(String token, {required bool necessary, required bool identity}) {
    final isTab = const ['帖子', '回复', '媒体', '喜欢'].contains(token);
    var seen = 0;
    for (final e in glyphs.evaluate()) {
      final render = e.renderObject;
      if (render is! RenderParagraph || !render.attached || !_painted(render)) {
        continue;
      }
      final plain = render.text.toPlainText(includeSemanticsLabels: false);
      // A tab label is not the "还没有帖子" empty-state message.
      if (isTab && plain.trim() != token) continue;
      final off = plain.indexOf(token);
      if (off < 0) continue;
      // Exact actual text or a precisely measured run within a paragraph.
      // Never treat the editable search query as a person's visible identity.
      final boxes = render.getBoxesForSelection(
        TextSelection(baseOffset: off, extentOffset: off + token.length),
      );
      final colors = _runColors(render.text, off, off + token.length);
      var sampledArea = 0;
      final near = boxes.fold<int>(0, (sum, b) {
        final real = Rect.fromPoints(
          render.localToGlobal(b.toRect().topLeft),
          render.localToGlobal(b.toRect().bottomRight),
        ).intersect(viewport);
        // A hitTest on the actual paragraph midpoint distinguishes offscreen
        // and clip-hidden retained nodes, not just mounted widgets.
        if (real.isEmpty ||
            !find
                .byElementPredicate((n) => n == e)
                .hitTestable(at: const Alignment(0, 0))
                .evaluate()
                .contains(e)) {
          return sum;
        }
        sampledArea += (real.width.ceil() * real.height.ceil());
        return sum + _nearInk(shot, real, dark);
      });
      if (boxes.isEmpty ||
          !find
              .byElementPredicate((n) => n == e)
              .hitTestable()
              .evaluate()
              .contains(e)) {
        continue;
      }
      seen++;
      print(
        'IDENTITY_ACTUAL $tag token=$token ink=${colors.map((c) => c?.toARGB32().toRadixString(16)).toList()} target=${target.toRadixString(16)} neutralPixels=$near',
      );
      if (_strict && identity) {
        expect(colors, isNotEmpty, reason: '$tag $token rendered text runs');
        if (isTab) {
          // User's black/white applies to identities; navigation retains
          // the selected/unselected hierarchy. Its PAPER must change.
          final paper = dark ? Colors.black : Colors.white;
          expect(
            colors.every((c) => c != null && contrastOf(c, paper) >= 4.5),
            isTrue,
            reason: '$tag $token remains legible versus actual theme paper',
          );
        } else {
          expect(
            colors.every((c) => c?.toARGB32() == target),
            isTrue,
            reason: '$tag $token exact identity color',
          );
          expect(
            near,
            greaterThan(0),
            reason: '$tag $token actual on-screen ink',
          );
          expect(
            near,
            lessThan(sampledArea),
            reason:
                '$tag $token actual glyph box is not uniform hidden surface',
          );
        }
      }
      if (_strict && !identity) {
        expect(
          colors.any((c) => c?.toARGB32() != target),
          isTrue,
          reason: '$tag $token remains secondary, not recolored with identity',
        );
      }
    }
    if (necessary)
      expect(seen, greaterThan(0), reason: '$tag actual $token visible');
    if (isTab && necessary) {
      final button = find
          .descendant(of: scope, matching: qaSemanticButton(token))
          .hitTestable();
      expect(button, findsOneWidget);
      final r = t.getRect(button);
      final px = shot.at(r.topLeft + const Offset(3, 3));
      final paper = dark ? Colors.black : Colors.white;
      print(
        'IDENTITY_TAB_PAPER $tag $token pixel=${px.toARGB32().toRadixString(16)} expected=${paper.toARGB32().toRadixString(16)} $r',
      );
      if (_strict)
        expect(
          px.toARGB32(),
          paper.toARGB32(),
          reason:
              '$tag $token real tab paper has current palette, not stale pinned header',
        );
    }
  }

  for (final id in ids) {
    check(id, necessary: true, identity: true);
  }
  for (final id in optionalIds.where((id) => !ids.contains(id))) {
    check(id, necessary: false, identity: true);
  }
  for (final text in secondary) {
    check(text, necessary: false, identity: false);
  }
}

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'actual identity across retained feed, detail, search, profile, private route ${narrow ? '320/200%' : '396'}',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const forum = MethodChannel('campus.local');
        const private = MethodChannel('campus.direct_messages');
        final records = <String, String>{};
        messenger.setMockMethodCallHandler(
          forum,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        messenger.setMockMethodCallHandler(private, (call) async {
          final args = Map<Object?, Object?>.from(call.arguments as Map);
          final id = args['account'] as String;
          expect(id, ForumStore.meId);
          if (call.method == 'read') return records[id];
          expect(call.method, 'write');
          records[id] = args['json'] as String;
          return null;
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(forum, null);
          messenger.setMockMethodCallHandler(private, null);
        });
        final semantics = t.ensureSemantics();
        final store = ForumStore();
        final appearance = AppearanceController.memory(
          initialDark: narrow,
          welcomePending: false,
        );
        final usage = UsageHealthController(
          persistence: MemoryUsageHealthPersistence(),
        );
        final screen = GlobalKey();
        final dims = narrow ? 'small' : 'wide';
        bool dark = narrow;
        Future<void> changeAppearance() async {
          dark = !dark;
          appearance.setDark(dark);
          await qaSettle(t);
        }

        Future<void> measure(
          Finder scope,
          String label,
          List<String> ids, {
          List<String> optionalIds = const [],
          List<String> secondary = const [],
        }) => _ink(
          t,
          screen,
          scope,
          '$dims-$label-${dark ? 'dark' : 'light'}',
          dark,
          ids: ids,
          optionalIds: optionalIds,
          secondary: secondary,
        );
        Future<void> expectAvatarAtTop(Finder scope, String label) async {
          final scroll = t.state<ScrollableState>(_scroll(scope));
          final avatar = find.descendant(
            of: scope,
            matching: find.byKey(const Key('profile-live-avatar')),
          );
          final toolbar = find.descendant(
            of: scope,
            matching: find.byKey(const Key('profile-toolbar-paper')),
          );
          final actualAvatar = find.descendant(
            of: avatar,
            matching: find.byWidgetPredicate((w) => w is ForumAvatar),
          );
          final shot = await advancedShot(
            t,
            screen,
            name: '$dims-$label-avatar',
          );
          final header = t.getRect(toolbar);
          debugPrint(
            'ACTUAL TOP AVATAR $dims $label offset=${scroll.position.pixels} reduced=$narrow avatar=${avatar.evaluate().length} toolbar=$header',
          );
          expect(scroll.position.pixels, closeTo(0, .001));
          expect(avatar, findsOneWidget);
          expect(actualAvatar, findsOneWidget);
          final bounds = t.getRect(actualAvatar);
          expect(bounds.width, closeTo(80, .5));
          expect(bounds.height, closeTo(80, .5));
          expect(bounds.top, greaterThanOrEqualTo(header.bottom - .5));
          var painted = 0;
          final background = CampusPalette.of(
            t.element(scope),
          ).background.toARGB32();
          for (var y = bounds.top.ceil(); y < bounds.bottom.floor(); y++) {
            for (var x = bounds.left.ceil(); x < bounds.right.floor(); x++) {
              if (shot.at(Offset(x.toDouble(), y.toDouble())).toARGB32() !=
                  background)
                painted++;
            }
          }
          expect(
            painted,
            greaterThan(2000),
            reason:
                'full actual avatar pixels, not a hidden layout placeholder',
          );
        }

        var revealSequence = 0;
        Future<void> reveal(Finder target, Finder scope) async {
          if (target.hitTestable().evaluate().isEmpty) {
            final n = revealSequence++;
            await advancedShot(t, screen, name: '$dims-reveal-$n-before');
            // Lazy list materialization must happen through the real visible
            // Scrollable. The SDK's subsequent ensureVisible defaults to
            // alignment zero, which can align text under a floating header
            // or below a dock even though the element was actually built.
            if (target.evaluate().isEmpty) {
              await t.scrollUntilVisible(
                target,
                140,
                scrollable: _scroll(scope),
                maxScrolls: 25,
              );
              await qaSettle(t);
            }
            expect(
              target,
              findsWidgets,
              reason: 'target truly exists in the active route',
            );
            if (target.hitTestable().evaluate().isEmpty) {
              debugPrint(
                'IDENTITY_VISIBLE_DIAGNOSTIC $dims reveal=$n beforeRect=${t.getRect(target.first)} pixels=${t.state<ScrollableState>(_scroll(scope)).position.pixels}',
              );
              await Scrollable.ensureVisible(
                t.element(target.first),
                alignment: .35,
                duration: Duration.zero,
              );
              await qaSettle(t);
            }
            await advancedShot(t, screen, name: '$dims-reveal-$n-after');
            debugPrint(
              'IDENTITY_VISIBLE_DIAGNOSTIC $dims reveal=$n afterRect=${t.getRect(target.first)} actualHit=${target.hitTestable().evaluate().length}',
            );
          }
          expect(target.hitTestable(), findsWidgets);
        }

        try {
          await t.runAsync(store.load);
          await t.pumpWidget(
            RepaintBoundary(
              key: screen,
              child: ForumApp(
                store: store,
                appearance: appearance,
                usageHealth: usage,
              ),
            ),
          );
          await qaSettle(t);
          final home = find.byType(HomeShell);
          final bar = find.byKey(const Key('channel-scroll-strip'));
          final tabBar =
              find
                  .descendant(of: bar, matching: find.byType(TabBar))
                  .evaluate()
                  .isNotEmpty
              ? find.descendant(of: bar, matching: find.byType(TabBar)).first
              : find.byType(TabBar).first;
          final classIndex = ForumStore.tabs.indexOf('本班级');
          if (t.widget<TabBar>(tabBar).controller!.index != classIndex) {
            await t.tap(find.text('本班').hitTestable().first);
            await qaSettle(t);
          }
          expect(t.widget<TabBar>(tabBar).controller!.index, classIndex);
          final classFeed = find.descendant(
            of: home,
            matching: find.byKey(const Key('feed')),
          );
          expect(classFeed, findsOneWidget);
          final tile = find.descendant(
            of: classFeed,
            matching: find.byWidgetPredicate(
              (w) => w is PostTile && w.data.id == 's2',
            ),
          );
          final author = find.descendant(
            of: tile,
            matching: find.text('晚风与星轨'),
          );
          await reveal(author, classFeed);
          if (narrow) {
            // A name initially peeks above the real dock while its handle is
            // below it. Scroll the actual row into view before requiring its
            // visible handle; retain the original frame from first attempt.
            await Scrollable.ensureVisible(
              t.element(author.hitTestable().first),
              alignment: .25,
              duration: Duration.zero,
            );
            await qaSettle(t);
          }
          final tileElement = t.element(tile);
          await measure(
            tile,
            'feed',
            ['晚风与星轨', if (narrow) '@orbit'],
            optionalIds: ['@orbit'],
            secondary: ['28分钟'],
          );
          await changeAppearance();
          expect(t.element(tile), same(tileElement));
          await measure(
            tile,
            'feed-retained',
            ['晚风与星轨', if (narrow) '@orbit'],
            optionalIds: ['@orbit'],
            secondary: ['28分钟'],
          );
          final body = find.descendant(
            of: tile,
            matching: find.textContaining('晚自习前的十分钟'),
          );
          await reveal(body, classFeed);
          await t.tap(body.hitTestable().first);
          await qaSettle(t);
          final detail = find.byType(PostDetailScreen);
          expect(detail, findsOneWidget);
          expect(t.widget<PostDetailScreen>(detail).postId, 's2');
          await measure(
            detail,
            'detail',
            ['晚风与星轨'],
            optionalIds: ['@orbit'],
            secondary: ['28分钟'],
          );
          final reply = find.descendant(
            of: detail,
            matching: find.text('算我一个，我带三脚架。'),
          );
          await reveal(reply, detail);
          await measure(
            detail,
            'reply',
            ['光影社'],
            optionalIds: ['@focus'],
            secondary: ['15分钟'],
          );
          final detailElement = t.element(detail);
          await changeAppearance();
          expect(t.element(detail), same(detailElement));
          await measure(
            detail,
            'reply-retained',
            ['光影社'],
            optionalIds: ['@focus'],
            secondary: ['15分钟'],
          );
          await _back(t);
          await t.tap(qaSemanticButton('搜索').last);
          await qaSettle(t);
          final search = find.byType(XSearchPage).hitTestable().first;
          final field = find
              .descendant(
                of: search,
                matching: find.byKey(const Key('search-live-field')),
              )
              .hitTestable()
              .first;
          await t.tap(field);
          await qaSettle(t);
          final editor = find
              .descendant(
                of: find.byKey(const Key('search-editor')),
                matching: find.byType(EditableText),
              )
              .hitTestable();
          await t.enterText(editor, '晚风与星轨');
          await t.testTextInput.receiveAction(TextInputAction.search);
          await qaSettle(t);
          await t.tap(
            find
                .descendant(of: search, matching: find.text('用户'))
                .hitTestable()
                .first,
          );
          await qaSettle(t);
          final handle = find
              .descendant(of: search, matching: find.text('@orbit'))
              .hitTestable();
          expect(handle, findsOneWidget);
          final personRow = find
              .ancestor(of: handle, matching: find.byType(InkWell))
              .first;
          final person = find
              .descendant(of: personRow, matching: find.text('晚风与星轨'))
              .hitTestable();
          expect(person, findsOneWidget);
          await measure(personRow, 'search-person', ['晚风与星轨', '@orbit']);
          final searchElement = t.element(search);
          await changeAppearance();
          expect(t.element(search), same(searchElement));
          await measure(personRow, 'search-person-retained', [
            '晚风与星轨',
            '@orbit',
          ]);
          await t.tap(person);
          await qaSettle(t);
          final profile = find.byType(XProfilePage);
          expect(profile, findsOneWidget);
          final profileElement = t.element(profile);
          await expectAvatarAtTop(profile, 'other-profile');
          await measure(profile, 'other-profile', ['晚风与星轨', '@orbit']);
          await changeAppearance();
          expect(t.element(profile), same(profileElement));
          await expectAvatarAtTop(profile, 'other-profile-retained');
          await measure(profile, 'other-profile-retained', ['晚风与星轨', '@orbit']);
          final message = find.byKey(const ValueKey('profile-private-message'));
          await reveal(message, profile);
          await t.tap(message.hitTestable());
          await qaSettle(t);
          final thread = find.byType(DirectThreadPage);
          expect(thread, findsOneWidget);
          expect(t.widget<DirectThreadPage>(thread).peerId, 'orbit');
          await measure(
            thread,
            'private-title',
            ['晚风与星轨'],
            optionalIds: ['@orbit'],
          );
          await changeAppearance();
          await measure(
            thread,
            'private-title-retained',
            ['晚风与星轨'],
            optionalIds: ['@orbit'],
          );
          await _back(t);
          expect(t.element(profile), same(profileElement));
          await _back(t);
          // Select the real self-profile destination, not a mock profile widget.
          await t.tap(qaSemanticButton('我的').last);
          await qaSettle(t);
          final self = find.byType(XProfilePage).hitTestable().first;
          await expectAvatarAtTop(self, 'self-profile');
          await measure(self, 'self-profile', ['附中同学', '@rdfzer']);
          final tabs = find.descendant(of: self, matching: find.text('帖子'));
          await reveal(tabs, self);
          final selfElement = t.element(self);
          await measure(self, 'self-tabs', ['帖子', '回复', '媒体', '喜欢']);
          await changeAppearance();
          expect(t.element(self), same(selfElement));
          await measure(self, 'self-tabs-retained', ['帖子', '回复', '媒体', '喜欢']);
          expect(t.takeException(), isNull);
        } finally {
          semantics.dispose();
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          usage.dispose();
          appearance.dispose();
          store.dispose();
        }
      },
    );
  }
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/backend/campus_backend.dart';
import 'package:tweaxy/backend/campus_community_repository.dart';
import 'package:tweaxy/backend/campus_online_home.dart';
import 'package:tweaxy/pages/campus_community_page.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

Map<String, Object?> _group(
  String id,
  String membership, {
  String name = '校园',
  String intro = '',
}) => {
  'id': id,
  'name': name,
  'intro': intro,
  'listed': true,
  'membership': membership,
  'revision': 'r1',
  'permissions': {
    'canReadMembers': true,
    'canReadPosts': true,
    'canLeave': true,
    'canJoin': true,
  },
};

class _Backend implements CampusBackend {
  @override
  bool get configured => true;
  @override
  Uri? get origin => Uri.parse('https://fixture.invalid');
  List<Map<String, Object?>> groups = [
    _group('group-A', 'member', intro: '摄影社团'),
    _group('group-B', 'member', intro: '舞蹈社团'),
    _group('group-short', 'member', name: '天文社'),
    _group('group-pending', 'pending', name: '待审核社群'),
  ];
  Completer<Map<String, Object?>>? delayedList;
  final calls = <(CampusOperation, String?)>[];
  Map<String, String>? lastSearch;
  @override
  Future<Map<String, Object?>> request(
    CampusOperation op, {
    String? resourceId,
    Map<String, Object?> body = const {},
    Map<String, String> query = const {},
    String? accessToken,
    String? mutationId,
    CampusCancellation? cancellation,
  }) async {
    calls.add((op, resourceId));
    cancellation?.check();
    if (op == CampusOperation.verifyOtp)
      return {
        'accessToken': 'fixture-token',
        'expiresAt': DateTime.now()
            .add(const Duration(days: 1))
            .toIso8601String(),
        'member': {'id': 'fixture-user', 'name': '测试成员', 'handle': 'fixture'},
        'capabilities': [],
      };
    if (op == CampusOperation.myCommunities) {
      final pending = delayedList;
      if (pending != null) {
        delayedList = null;
        return pending.future;
      }
      return {'items': groups};
    }
    if (op == CampusOperation.communityDetail)
      return {
        'community':
            groups.where((g) => g['id'] == resourceId).firstOrNull ??
            _group(resourceId!, 'none'),
      };
    if (op == CampusOperation.communityPosts)
      return {
        'items': [
          {
            'id': 'post-$resourceId',
            'communityId': resourceId,
            'body': '真实服务回执 $resourceId',
          },
        ],
      };
    if (op == CampusOperation.search) {
      lastSearch = Map.of(query);
      return {
        'items': [
          {'kind': 'user', 'id': 'fixture-result', 'title': '服务检索结果'},
        ],
      };
    }
    throw const CampusApiFailure(CampusFailureKind.unsupported);
  }

  @override
  void close() {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Finder menuItem(String value) => find.byWidgetPredicate(
  (w) => w is PopupMenuItem<String> && w.value == value,
);
Future<void> choose(WidgetTester t, String value) async {
  final f = menuItem(value);
  await t.ensureVisible(f);
  await t.pump();
  expect(f.hitTestable(), findsOneWidget);
  await t.tap(f);
  await qaSettle(t);
}

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'real online shell complete channels and stable authoritative group IDs ${narrow ? '320/200%' : '396'}',
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        final b = _Backend(), c = CampusSessionController(backend: b);
        await c.verifyOtp(
          name: '测试',
          phone: '00000000000',
          code: '000000',
          challengeId: 'not-sms',
        );
        final ids = <String>[];
        final repo = CampusCommunityRepository(c);
        final root = GlobalKey();
        await t.pumpWidget(
          CampusBackendScope(
            controller: c,
            child: RepaintBoundary(
              key: root,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: buildXTheme(
                  brightness: narrow ? Brightness.dark : Brightness.light,
                ),
                home: CampusOnlineHome(
                  session: c,
                  feedBuilder: (context, channel, scroll, active) => ListView(
                    controller: scroll,
                    children: [Text('频道 $channel')],
                  ),
                  openPost: (_, __) {},
                  openProfile: (_, __) {},
                  openCommunity: (context, id) async {
                    ids.add(id);
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CampusCommunityDetailPage(
                          repository: repo,
                          communityId: id,
                        ),
                      ),
                    );
                  },
                  onCompose: (_) {},
                  communityBuilder: (_) =>
                      const Scaffold(body: Center(child: Text('社群目录'))),
                  messagesBuilder: (_) => const SizedBox(),
                  profileBuilder: (_) => const SizedBox(),
                  serviceBuilder: (_) => const SizedBox(),
                ),
              ),
            ),
          ),
        );
        await qaSettle(t);
        final menu = find.byKey(const Key('online-all-home-channels'));
        final rect = t.getRect(menu);
        expect(rect.width, greaterThanOrEqualTo(48 - 1e-6));
        expect(rect.height, greaterThanOrEqualTo(48 - 1e-6));
        expect(rect.right, t.view.physicalSize.width / t.view.devicePixelRatio);
        final rec = find.byKey(
          const ValueKey('online-channel-channel:recommended'),
        );
        expect(rec, findsOneWidget);
        if (!narrow)
          expect(
            find.byKey(const ValueKey('online-channel-group:group-short')),
            findsOneWidget,
          );
        for (final widget
            in find
                .byWidgetPredicate(
                  (w) =>
                      w.key is ValueKey<String> &&
                      (w.key as ValueKey<String>).value.startsWith(
                        'online-channel-',
                      ),
                )
                .evaluate()) {
          final box = widget.renderObject as RenderBox;
          final x = box.localToGlobal(Offset.zero).dx;
          expect(x + box.size.width, lessThanOrEqualTo(rect.left + 1e-6));
          expect(box.size.height, greaterThanOrEqualTo(48 - 1e-6));
        }
        final tag = narrow ? 'narrow-dark' : 'light';
        await advancedShot(t, root, name: '$tag-01-complete-tabs');
        // Same two names as the static campus board. Keep the menu open while the
        // authoritative response reorders them; selecting stored stable ID must
        // still open the exact requested group, not a position in the new list.
        final reorder = Completer<Map<String, Object?>>();
        b.delayedList = reorder;
        await t.tap(menu);
        await qaSettle(t);
        expect(menuItem('group:group-pending'), findsNothing);
        expect(menuItem('channel:campus'), findsOneWidget);
        expect(menuItem('group:group-A'), findsOneWidget);
        expect(menuItem('group:group-B'), findsOneWidget);
        expect(find.text('摄影社团'), findsOneWidget);
        expect(find.text('舞蹈社团'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('online-channel-group:group-A')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('online-channel-group:group-B')),
          findsNothing,
        );
        await advancedShot(t, root, name: '$tag-02-overflow');
        b.groups = [b.groups[1], b.groups[0], ...b.groups.skip(2)];
        reorder.complete({'items': b.groups});
        await qaSettle(t);
        await choose(t, 'group:group-B');
        expect(ids, ['group-B']);
        expect(find.text('真实服务回执 group-B'), findsOneWidget);
        expect(find.text('真实服务回执 group-A'), findsNothing);
        await advancedShot(t, root, name: '$tag-03-exact-detail');
        await t.tap(find.byType(BackButton).hitTestable().first);
        await qaSettle(t);
        // Revocation while the older popup is open: the stale ID is no longer
        // present in the current confirmed server ledger, so no detail navigation.
        final revoke = Completer<Map<String, Object?>>();
        b.delayedList = revoke;
        await t.tap(menu);
        await qaSettle(t);
        expect(menuItem('group:group-B'), findsOneWidget);
        b.groups = b.groups.where((g) => g['id'] != 'group-B').toList();
        revoke.complete({'items': b.groups});
        await qaSettle(t);
        await choose(t, 'group:group-B');
        expect(ids, ['group-B']);
        expect(find.byType(CampusCommunityDetailPage), findsNothing);
        expect(find.text('社群状态已更新'), findsOneWidget);
        await t.tap(menu);
        await qaSettle(t);
        expect(menuItem('group:group-B'), findsNothing);
        await choose(t, 'channel:campus');
        expect(find.text('频道 campus'), findsOneWidget);
        expect(find.text('社群状态已更新'), findsNothing);
        expect(ids, ['group-B']);
        expect(
          find.byKey(const ValueKey('online-channel-channel:campus')),
          findsOneWidget,
        );
        await advancedShot(t, root, name: '$tag-04-overflow-selected');
        await t.tap(qaSemanticButton('搜索').last);
        await qaSettle(t);
        final target = find.byKey(const Key('online-search-fit-target'));
        final field = find.descendant(
          of: find.byKey(const Key('online-search-native')),
          matching: find.byType(TextField),
        );
        final editable = find.descendant(
          of: find.byKey(const Key('online-search-native')),
          matching: find.byType(EditableText),
        );
        expect(t.getSize(target).height, greaterThanOrEqualTo(48 - 1e-6));
        final realLine = t
            .state<EditableTextState>(editable)
            .renderEditable
            .preferredLineHeight;
        final visualHeight = t.getSize(field).height;
        print(
          'ONLINE_INPUT_FIT $tag line=$realLine visual=$visualHeight hit=${t.getSize(target).height}',
        );
        expect(visualHeight - realLine, inInclusiveRange(5, 20));
        expect(t.widget<TextField>(field).decoration!.filled, isFalse);
        final hit = t.getRect(target);
        await t.tapAt(Offset(hit.center.dx, hit.top + 1));
        await t.pump();
        expect(t.widget<EditableText>(editable).focusNode.hasFocus, isTrue);
        t.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'ni',
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange(start: 0, end: 2),
          ),
        );
        await t.pump();
        expect(
          t.widget<EditableText>(editable).controller.value.composing,
          const TextRange(start: 0, end: 2),
        );
        t.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '校园😀',
            selection: TextSelection.collapsed(offset: 4),
          ),
        );
        await t.pump();
        expect(t.widget<EditableText>(editable).controller.text, '校园😀');
        await advancedShot(t, root, name: '$tag-05-input-fit');
        await t.testTextInput.receiveAction(TextInputAction.search);
        await qaSettle(t);
        expect(b.lastSearch, {'q': '校园😀'});
        expect(find.text('服务检索结果'), findsOneWidget);

        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        c.dispose();
      },
    );
  }
}

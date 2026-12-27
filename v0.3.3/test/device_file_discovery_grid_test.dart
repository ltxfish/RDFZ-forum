import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/search_profile/profile_page.dart';

ForumFileAttachment attachment(String name, int id) =>
    ForumFileAttachment.fromJson({
      'name': name,
      'path': '/synthetic/forum_media/file-$id.bin',
      'mime': 'application/pdf',
      'bytes': 1800,
    });

void main() {
  testWidgets(
    'actual profile and approved school search show file-only grid entries without exposing unpublished attachments',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(396, 880);
      addTearDown(t.view.reset);
      const channel = MethodChannel('campus.local');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (c) async => c.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = ForumStore(channel: channel, classDwell: Duration.zero);
      await store.load();
      final own = store.addPost(
        '',
        board: '本班级',
        files: [attachment('本班讲义.pdf', 901)],
      );
      await store.lastSave;
      final published = Post(
        id: 'published-file-fixture',
        authorId: 'focus',
        classId: 'other-class',
        board: '全校',
        body: '',
        files: [attachment('物理讲义公开.pdf', 902)],
        publication: PublicationState()..approvedRevision = 0,
        at: DateTime.now()
            .subtract(const Duration(days: 1))
            .millisecondsSinceEpoch,
      );
      final private = Post(
        id: 'private-file-fixture',
        authorId: 'focus',
        classId: 'other-class',
        board: '全校',
        body: '',
        files: [attachment('物理讲义私密.pdf', 903)],
        at: DateTime.now()
            .subtract(const Duration(days: 1))
            .millisecondsSinceEpoch,
      );
      store.posts.addAll([published, private]);
      expect(store.search('物理讲义').map((p) => p.id), contains(published.id));
      expect(
        store.search('物理讲义').map((p) => p.id),
        isNot(contains(private.id)),
      );
      await t.pumpWidget(ForumApp(store: store));
      await t.pumpAndSettle();
      final nav = Navigator.of(t.element(find.byType(HomeShell)));
      nav.pushNamed(AppRoutes.profile);
      await t.pumpAndSettle();
      expect(find.byType(XProfilePage), findsOneWidget);
      await t.tap(find.text('媒体').hitTestable().first);
      await t.pumpAndSettle();
      final ownCell = find.byKey(ValueKey('media-file-${own.id}'));
      expect(ownCell.hitTestable(), findsOneWidget);
      await t.tap(ownCell.hitTestable());
      await t.pumpAndSettle();
      expect(find.byType(PostDetailScreen), findsOneWidget);
      expect(find.text('本班讲义.pdf'), findsWidgets);
      nav.pop();
      await t.pumpAndSettle();
      nav.pop();
      await t.pumpAndSettle();
      nav.pushNamed(AppRoutes.search);
      await t.pumpAndSettle();
      final semantics = t.ensureSemantics();
      await t.tap(find.bySemanticsLabel('搜索帖子、昵称或群组').hitTestable());
      await t.pumpAndSettle();
      final editor = find.descendant(
        of: find.byKey(const Key('search-editor')),
        matching: find.byType(TextField),
      );
      await t.enterText(editor, '物理讲义');
      await t.pumpAndSettle();
      await t.tap(find.text('搜索「物理讲义」').hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text('媒体').hitTestable().first);
      await t.pumpAndSettle();
      final publicCell = find.byKey(ValueKey('media-file-${published.id}'));
      expect(publicCell.hitTestable(), findsOneWidget);
      expect(find.byKey(ValueKey('media-file-${private.id}')), findsNothing);
      expect(find.text('物理讲义私密.pdf'), findsNothing);
      await t.tap(publicCell.hitTestable());
      await t.pumpAndSettle();
      expect(find.byType(PostDetailScreen), findsOneWidget);
      expect(find.text('物理讲义公开.pdf'), findsWidgets);
      expect(t.takeException(), isNull);
      semantics.dispose();
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      store.dispose();
    },
  );
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/home_shell.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/profile_page.dart';

class _CountingStore extends ForumStore {
  int reads = 0, profileBuilds = 0;
  @override
  List<Post> postsBy(String userId) {
    if (userId == ForumStore.meId) profileBuilds++;
    return super.postsBy(userId);
  }

  @override
  List<Reply> repliesTo(Post p) {
    if (p.id == 's4') reads++;
    return super.repliesTo(p);
  }
}

void main() {
  testWidgets(
    'real profile entry queries each authorized thread once and never includes a wrong-class reply',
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
      final store = _CountingStore();
      await store.load();
      final parent = store.postById('s4')!;
      expect(store.canDiscuss(parent), isTrue);
      for (var i = 0; i < 64; i++) {
        store.replies.add(
          Reply(
            id: 'profile-fixture-$i',
            postId: parent.id,
            authorId: ForumStore.meId,
            body: '本机同班回复 $i',
            classId: parent.classId,
            mine: true,
            at: 1000 + i,
          ),
        );
      }
      store.replies.add(
        Reply(
          id: 'wrong-class-reply',
          postId: parent.id,
          authorId: ForumStore.meId,
          body: '不可在同班资料显示的外班回复',
          classId: 'not-the-parent-class',
          mine: true,
        ),
      );
      await t.pumpWidget(ForumApp(store: store));
      await t.pumpAndSettle();
      store.reads = 0;
      store.profileBuilds = 0;
      Navigator.of(
        t.element(find.byType(HomeShell)),
      ).pushNamed(AppRoutes.profile);
      await t.pumpAndSettle();
      final page = t.widget<XProfilePage>(find.byType(XProfilePage));
      expect(
        page.replies.where((r) => r.id.startsWith('profile-fixture-')).length,
        64,
      );
      expect(page.replies.any((r) => r.id == 'wrong-class-reply'), isFalse);
      debugPrint(
        'ACTUAL_PROFILE_REPLY_BUCKET_READS ${store.reads} for ${store.profileBuilds} projections',
      );
      expect(store.profileBuilds, greaterThanOrEqualTo(1));
      if (const bool.fromEnvironment('RDFZ_PROFILE_BEFORE')) {
        expect(store.reads, store.profileBuilds * 65);
      } else {
        expect(store.reads, store.profileBuilds);
      }
      await t.tap(find.text('回复').hitTestable().first);
      await t.pumpAndSettle();
      expect(find.textContaining('本机同班回复'), findsWidgets);
      expect(find.textContaining('不可在同班资料显示'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      store.dispose();
    },
  );
}

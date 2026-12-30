import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/app/routes.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/settings/frame_sampling.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/motion_frame_audit.dart';

class _MeteredStore extends ForumStore {
  _MeteredStore() : super(channel: const MethodChannel('plus25.fixture'));
  int people = 0, threads = 0;
  @override
  UserProfile user(String id) {
    people++;
    return super.user(id);
  }

  @override
  List<Reply> repliesTo(Post p) {
    threads++;
    return super.repliesTo(p);
  }
}

Future<_MeteredStore> fixture() async {
  const channel = MethodChannel('plus25.fixture');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    channel,
    (c) async => c.method == 'read' ? '{}' : null,
  );
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  final store = _MeteredStore();
  await store.load();
  final p = store.postById('s2')!;
  for (var i = 0; i < 500; i++) {
    store.posts.add(
      Post(
        id: 'post-$i',
        authorId: p.authorId,
        body: '同学的帖子 $i',
        at: p.at - 100 - i,
      ),
    );
    store.replies.add(
      Reply(
        id: 'row-$i',
        postId: p.id,
        authorId: p.authorId,
        body: '讨论 $i',
        at: p.at + i,
      ),
    );
  }
  return store;
}

void main() {
  testWidgets(
    'one opened thread resolves visible rows and keeps its live view count and subsequent edits',
    (t) async {
      final store = await fixture();
      final post = store.postById('s2')!;
      final old = post.views;
      store.people = store.threads = 0;
      await t.pumpWidget(
        ForumScope(
          store: store,
          child: MaterialApp(
            theme: buildXTheme(),
            home: const PostDetailScreen(postId: 's2'),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(post.views, old + 1);
      expect(store.threads, 1);
      expect(store.people, lessThan(60));
      await t.tap(find.byTooltip('更多').first);
      await t.pumpAndSettle();
      expect(find.text('${post.views} 浏览'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      store.posts.remove(post);
      store.notifyListeners();
      await t.pumpAndSettle();
      expect(find.text('这条帖子已不存在'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      store.dispose();
    },
  );
  testWidgets('a nested removal during markViewed is never suppressed', (
    t,
  ) async {
    final store = await fixture();
    final post = store.postById('s2')!;
    final before = post.views;
    void revoke() {
      if (post.views > before && store.posts.remove(post))
        store.notifyListeners();
    }

    store.addListener(revoke);
    await t.pumpWidget(
      ForumScope(
        store: store,
        child: MaterialApp(
          theme: buildXTheme(),
          home: const PostDetailScreen(postId: 's2'),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('这条帖子已不存在'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });
  testWidgets('profile opens without projecting hidden reply and like tabs', (
    t,
  ) async {
    final store = await fixture();
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      ForumScope(
        store: store,
        child: MaterialApp(
          theme: buildXTheme(),
          navigatorKey: nav,
          home: const Scaffold(),
          onGenerateRoute: AppRoutes.onGenerateRoute,
        ),
      ),
    );
    store.people = store.threads = 0;
    nav.currentState!.pushNamed(
      AppRoutes.profile,
      arguments: ProfileArgs(handle: 'orbit'),
    );
    await t.pumpAndSettle();
    final profile = t.widget<XProfilePage>(find.byType(XProfilePage));
    expect(profile.posts.length, greaterThan(500));
    expect(store.people, lessThan(100));
    expect(store.threads, 0);
    await t.tap(find.text('回复').hitTestable().first);
    await t.pumpAndSettle();
    expect(find.text('讨论 499'), findsOneWidget);
    expect(store.threads, 1);
    store.posts.removeWhere((p) => p.id == 's2');
    store.notifyListeners();
    await t.pumpAndSettle();
    expect(find.text('讨论 499'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });
  testWidgets(
    'first frame stats use matching engine numbers, ignore unmatched frames, and use 120 Hz target',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: FrameSampling())),
      );
      await t.tap(find.text('采样 12 秒'));
      await t.pump();
      final origin = t.binding.currentSystemFrameTimeStamp.inMicroseconds;
      ui.FrameTiming frame(int i, int build, int raster) {
        final start = origin + 100000 * i;
        return ui.FrameTiming(
          frameNumber: i,
          vsyncStart: start,
          buildStart: start,
          buildFinish: start + build,
          rasterStart: start + build,
          rasterFinish: start + build + raster,
          rasterFinishWallTime: start + build + raster,
        );
      }

      MotionFrameAudit.mark(NavigationFrame.thread, frameNumber: 1);
      MotionFrameAudit.mark(NavigationFrame.profile, frameNumber: 2);
      MotionFrameAudit.mark(NavigationFrame.back, frameNumber: 4);
      MotionFrameAudit.mark(NavigationFrame.tab, frameNumber: 5);
      MotionFrameAudit.mark(NavigationFrame.thread, frameNumber: 6);
      MotionFrameAudit.mark(NavigationFrame.results, frameNumber: 7);
      MotionFrameAudit.mark(NavigationFrame.release, frameNumber: 8);
      t.platformDispatcher.onReportTimings!([
        frame(1, 8333, 8000),
        frame(2, 2000, 9300),
        frame(3, 30000, 5000),
      ]);
      t.platformDispatcher.onReportTimings!([
        frame(4, 5100, 8200),
        frame(6, 10500, 2000),
        frame(7, 4600, 7200),
        frame(8, 8400, 2500),
      ]);
      await t.pump(const Duration(seconds: 14));
      expect(find.textContaining('帖子  1/2 帧超过预算，最长 10.50'), findsOneWidget);
      expect(find.textContaining('个人页  1/1 帧超过预算，最长 9.30'), findsOneWidget);
      expect(find.textContaining('侧滑起手  0/1 帧超过预算，最长 8.20'), findsOneWidget);
      expect(find.textContaining('底栏  '), findsNothing);
      expect(find.textContaining('分区和搜索结果  0/1 帧超过预算，最长 7.20'), findsOneWidget);
      expect(find.textContaining('侧滑松手  1/1 帧超过预算，最长 8.40'), findsOneWidget);
    },
  );
}

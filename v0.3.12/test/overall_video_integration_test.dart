import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/search_profile/profile_page.dart';
import 'package:tweaxy/search_profile/search_page.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';

class _ProbeDriver implements ForumPlaybackDriver {
  _ProbeDriver(this.path, this.trace);
  final String path;
  final List<String> trace;
  @override
  Future<void> initialize() async => trace.add('init:$path');
  @override
  Future<void> setMuted(bool muted) async => trace.add('mute:$muted');
  @override
  Future<void> play() async => trace.add('play:$path');
  @override
  Future<void> pause() async => trace.add('pause:$path');
  @override
  Future<void> dispose() async => trace.add('dispose:$path');
  @override
  double get aspectRatio => 16 / 9;
  @override
  Widget surface() => const ColoredBox(color: Colors.blue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('overall.integration');
  const video = '/data/user/0/campus.rdfz.forum/files/forum_media/video451.mp4';

  testWidgets('retained inactive tab does no store-driven builds and refreshes '
      'immediately on return', (tester) async {
    final s = ForumStore(channel: channel);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'read' ? '{}' : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await s.load();
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    final p = s.postById('s1')!;
    var builds = 0;
    final child = Builder(
      builder: (context) {
        builds++;
        final watched = ForumScope.of(context);
        return Text('likes ${watched.postById(p.id)!.likes}');
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ForumScope(
          store: s,
          child: ValueListenableBuilder<bool>(
            valueListenable: active,
            builder: (_, value, __) =>
                RetainedForumScope(store: s, active: value, child: child),
          ),
        ),
      ),
    );
    final original = p.likes;
    expect(find.text('likes $original'), findsOneWidget);
    active.value = false;
    await tester.pump();
    final idle = builds;
    s.toggleLike(p);
    await s.lastSave;
    await tester.pump();
    expect(builds, idle);
    expect(find.text('likes $original'), findsOneWidget);
    active.value = true;
    await tester.pump();
    expect(find.text('likes ${p.likes}'), findsOneWidget);
    expect(builds, idle + 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('actual compose selects video, publishes into class, autoplays '
      'when visible and releases on scrolling or tab switch', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(396, 880);
    addTearDown(tester.view.reset);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final trace = <String>[];
    final discarded = <String>[];
    var saved = '{}';
    var picks = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'read':
          return saved;
        case 'video':
          picks++;
          return video;
        case 'save':
          saved = call.arguments as String;
          return null;
        case 'discardPhoto':
          discarded.add(call.arguments as String);
          return null;
        default:
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final store = ForumStore(channel: channel);
    await store.load();
    for (var i = 0; i < 12; i++) {
      store.addPost('班内的长列表测试 $i，滚动检验离屏视频释放。', board: '本班级');
    }
    await store.lastSave;
    final coordinator = ForumVideoCoordinator(
      createPlayer: (path) => _ProbeDriver(path, trace),
    );
    await tester.pumpWidget(
      ForumVideoScope(
        coordinator: coordinator,
        child: ForumApp(store: store),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(XSearchPage, skipOffstage: false), findsNothing);
    expect(find.byType(XProfilePage, skipOffstage: false), findsNothing);
    await tester.tap(find.text('本班').hitTestable().first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nav-compose')).hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.byType(ComposeScreen), findsOneWidget);
    await tester.tap(find.byTooltip('添加视频'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));
    expect(picks, 1);
    expect(find.byType(InlineForumVideo), findsOneWidget);
    expect(
      tester.widget<InlineForumVideo>(find.byType(InlineForumVideo)).autoplay,
      isFalse,
    );
    expect(
      trace,
      isEmpty,
      reason: 'composer must not start video automatically',
    );
    const caption = '课间短视频，班内测试';
    await tester.enterText(find.byType(TextField).last, caption);
    await tester.pump();
    await tester.tap(find.text('发布').hitTestable().first);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pump();
    expect(find.byType(ComposeScreen), findsNothing);
    final p = store.posts.singleWhere((post) => post.body == caption);
    expect(p.videoFile, video);
    expect(p.image, isNull);
    expect(discarded, isNot(contains(video)));
    expect(saved, contains(video));
    expect(store.feedFor('本班级'), contains(p));
    expect(store.feedFor('全校'), isNot(contains(p)));
    expect(store.feedFor('为你推荐'), isNot(contains(p)));
    expect(find.text(caption), findsWidgets);
    expect(
      trace,
      containsAllInOrder(['init:$video', 'mute:true', 'play:$video']),
    );

    const classKey = Key('feed');
    final scrollable = find
        .descendant(of: find.byKey(classKey), matching: find.byType(Scrollable))
        .first;
    await tester.drag(scrollable, const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));
    expect(trace, contains('dispose:$video'));
    await tester.drag(scrollable, const Offset(0, 1100));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pump();
    expect(
      trace.where((e) => e == 'play:$video').length,
      greaterThanOrEqualTo(2),
    );

    await tester.tap(find.byTooltip('搜索').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.byType(XSearchPage), findsOneWidget);
    expect(trace.last, 'dispose:$video');
    await tester.tap(find.byTooltip('首页').hitTestable().first);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pump();
    expect(find.text(caption).hitTestable(), findsWidgets);

    await tester.tap(find.text('全校').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.text(caption).hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    coordinator.dispose();
  });
}

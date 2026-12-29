import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';

class _Fake implements ForumPlaybackDriver {
  _Fake(this.path, this.trace, [this.init]);
  final String path;
  final List<String> trace;
  final Completer<void>? init;
  @override
  Future<void> initialize() async {
    trace.add('init:$path');
    await init?.future;
  }

  @override
  Future<void> setMuted(bool muted) async {
    trace.add('mute:$path:$muted');
  }

  @override
  Future<void> play() async {
    trace.add('play:$path');
  }

  @override
  Future<void> pause() async {
    trace.add('pause:$path');
  }

  @override
  Future<void> dispose() async {
    trace.add('dispose:$path');
  }

  @override
  double get aspectRatio => 16 / 9;
  @override
  Widget surface() => const ColoredBox(color: Colors.blue);
}

void main() {
  testWidgets(
    'inline scroll leases one decoder, muted first, releases previous before switch',
    (tester) async {
      final trace = <String>[];
      final group = ForumVideoCoordinator(createPlayer: (p) => _Fake(p, trace));
      final scroll = ScrollController();
      await tester.pumpWidget(
        ForumVideoScope(
          coordinator: group,
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  height: 220,
                  child: ListView(
                    controller: scroll,
                    cacheExtent: 700,
                    children: const [
                      InlineForumVideo(filePath: '/one', postId: 'one'),
                      SizedBox(height: 240),
                      InlineForumVideo(filePath: '/two', postId: 'two'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        trace,
        isEmpty,
        reason: 'mounting/prefetching alone must not allocate decoders',
      );
      await tester.pump(const Duration(milliseconds: 170));
      await tester.pump();
      expect(trace, ['init:/one', 'mute:/one:true', 'play:/one']);
      await tester.tap(find.byTooltip('开启声音'));
      await tester.pump();
      expect(trace, contains('mute:/one:false'));
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 170));
      await tester.pump();
      expect(trace.indexOf('dispose:/one'), greaterThan(-1));
      expect(
        trace.indexOf('init:/two'),
        greaterThan(trace.indexOf('dispose:/one')),
      );
      expect(trace.last, 'play:/two');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(trace.last, 'dispose:/two');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      group.dispose();
      scroll.dispose();
    },
  );

  testWidgets(
    'manual preview is opt-in and does not resume beneath another route',
    (tester) async {
      final trace = <String>[];
      final g = ForumVideoCoordinator(createPlayer: (p) => _Fake(p, trace));
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ForumVideoScope(
          coordinator: g,
          child: MaterialApp(
            navigatorKey: nav,
            home: const Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  child: InlineForumVideo(
                    filePath: '/one',
                    postId: 'one',
                    autoplay: false,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(trace, isEmpty);
      await tester.tap(find.byTooltip('播放视频'));
      await tester.pump();
      await tester.pump();
      expect(trace.last, 'play:/one');
      nav.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      );
      await tester.pumpAndSettle();
      expect(trace.last, 'dispose:/one');
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 200));
      expect(trace.where((s) => s == 'play:/one').length, 1);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      g.dispose();
    },
  );

  testWidgets('late completion after deactivation never leaks playback', (
    tester,
  ) async {
    final trace = <String>[];
    final init = Completer<void>();
    final group = ForumVideoCoordinator(
      createPlayer: (p) => _Fake(p, trace, init),
    );
    Widget app(bool enabled) => ForumVideoScope(
      coordinator: group,
      child: MaterialApp(
        home: Scaffold(
          body: TickerMode(
            enabled: enabled,
            child: const Center(
              child: SizedBox(
                width: 260,
                child: InlineForumVideo(filePath: '/a', postId: 'a'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app(true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect(trace, ['init:/a']);
    await tester.pumpWidget(app(false));
    await tester.pump();
    expect(trace, contains('dispose:/a'));
    init.complete();
    await tester.pump();
    expect(trace.where((s) => s.startsWith('play:')), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    group.dispose();
  });
}

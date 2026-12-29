import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'package:tweaxy/widgets/motion/pull_motion_scope.dart';

class _TrackedPull extends ValueNotifier<double> {
  _TrackedPull() : super(0);
  bool get listened => hasListeners;
}

class _Probe implements ForumPlaybackDriver {
  _Probe(this.path, this.pool);
  final String path;
  final _Pool pool;
  bool running = false, closed = false, muted = true;

  @override
  Future<void> initialize() async {}
  @override
  Future<void> play() async {
    if (closed || !muted) pool.invalid = true;
    running = true;
    if (pool.playing > pool.peakPlaying) pool.peakPlaying = pool.playing;
  }

  @override
  Future<void> pause() async => running = false;
  @override
  Future<void> dispose() async {
    if (closed) pool.invalid = true;
    closed = true;
    running = false;
  }

  @override
  Future<void> setMuted(bool value) async => muted = value;
  @override
  double get aspectRatio => 16 / 9;
  @override
  Widget surface() => ColoredBox(color: Colors.blue, key: ValueKey(path));
}

class _Pool {
  final players = <_Probe>[];
  bool invalid = false;
  int peakOpen = 0, peakPlaying = 0;
  int get open => players.where((p) => !p.closed).length;
  int get playing => players.where((p) => p.running && !p.closed).length;
  ForumPlaybackDriver create(String path) {
    final p = _Probe(path, this);
    players.add(p);
    if (open > peakOpen) peakOpen = open;
    return p;
  }
}

void main() {
  testWidgets(
    'paint-only pull recomputes viewport without moving ScrollPosition or multiplying decoders',
    (t) async {
      final pull = _TrackedPull();
      final replacement = _TrackedPull();
      final scroll = ScrollController();
      final pool = _Pool();
      final group = ForumVideoCoordinator(createPlayer: pool.create);
      Widget app(ValueNotifier<double> shift) => ForumVideoScope(
        coordinator: group,
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                height: 240,
                child: ClipRect(
                  child: PullMotionScope(
                    translation: shift,
                    child: ValueListenableBuilder<double>(
                      valueListenable: shift,
                      // Actual layout stays mounted; only its screen transform
                      // moves, exactly as the feed pull pocket is painted.
                      child: ListView(
                        controller: scroll,
                        physics: const ClampingScrollPhysics(),
                        cacheExtent: 700,
                        children: const [
                          SizedBox(height: 60),
                          InlineForumVideo(
                            filePath: '/visible.mp4',
                            postId: 'visible',
                          ),
                          SizedBox(height: 480),
                          InlineForumVideo(
                            filePath: '/outside.mp4',
                            postId: 'outside',
                          ),
                        ],
                      ),
                      builder: (_, dy, child) => Transform.translate(
                        offset: Offset(0, dy),
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        await t.pump();
        await t.pump(const Duration(milliseconds: 170));
        await t.pumpAndSettle();
      }

      await t.pumpWidget(app(pull));
      await settle();
      expect(pool.open, 1);
      expect(pool.playing, 1);
      expect(pool.players.single.path, '/visible.mp4');
      // Clamped list remains at exactly the same scroll offset. Pulling the
      // leading edge moves most of the first video beyond the fixed clip.
      pull.value = 120;
      await settle();
      expect(scroll.offset, 0);
      expect(
        pool.open,
        0,
        reason: 'painted visibility, not ScrollPosition, decides the lease',
      );
      expect(pool.playing, 0);
      // Passing the visibility threshold briefly cannot allocate repeatedly.
      for (final dy in [0.0, 120.0, 0.0, 120.0]) {
        pull.value = dy;
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(pool.players.length, 1);
      pull.value = 0;
      await settle();
      expect(pool.open, 1);
      expect(pool.playing, 1);
      expect(pool.peakOpen, 1);
      expect(pool.peakPlaying, 1);
      expect(pool.players.every((p) => p.path == '/visible.mp4'), isTrue);
      // Replacing the scope must detach its previous notifier. Merely changing
      // a theme ancestor or scope identity does not restart the same driver.
      final before = pool.players.length;
      await t.pumpWidget(app(replacement));
      await settle();
      expect(pull.listened, isFalse);
      expect(pool.players.length, before);
      replacement.value = 120;
      await settle();
      expect(pool.open, 0);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      expect(replacement.listened, isFalse);
      expect(pool.invalid, isFalse);
      group.dispose();
      scroll.dispose();
      pull.dispose();
      replacement.dispose();
      expect(t.takeException(), isNull);
    },
  );
}

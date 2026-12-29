import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/data/models.dart';

class _Approve implements CampusReviewGateway {
  CampusReviewInput? input;
  @override
  Future<CampusVerdict> review(CampusReviewInput input) async {
    this.input = input;
    return CampusVerdict.approved;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('video.test');
  const video = '/data/user/0/forum/files/forum_media/video123.mp4';
  const oldImage = '/data/user/0/forum/files/photo123.img';
  String stored = '{}';
  bool failWrite = false;
  late Set<String> files;
  late List<String> discarded;
  late DateTime now;
  setUp(() {
    stored = '{}';
    failWrite = false;
    files = {};
    discarded = [];
    now = DateTime.utc(2026, 12, 25);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'read':
              return stored;
            case 'save':
              if (failWrite) throw PlatformException(code: 'save_failed');
              stored = call.arguments as String;
              return null;
            case 'video':
              files.add(video);
              return video;
            case 'discardPhoto':
              discarded.add(call.arguments as String);
              files.remove(call.arguments);
              return null;
            case 'prunePhotos':
              files.removeWhere((f) => !(call.arguments as List).contains(f));
              return null;
            default:
              return null;
          }
        });
  });
  Future<ForumStore> load({CampusReviewGateway? reviewer}) async {
    final s = ForumStore(
      channel: channel,
      clock: () => now,
      campusReviewer: reviewer,
    );
    await s.load();
    return s;
  }

  test(
    'old photo-only schema preserved; video round-trip and startup prune',
    () async {
      stored = jsonEncode({
        'mine': [
          {'id': 'old', 'board': '本班级', 'body': '旧图', 'image': oldImage},
        ],
      });
      files = {oldImage};
      final a = await load();
      expect(a.postById('old')!.videoFile, isNull);
      expect(a.postById('old')!.hasMedia, isTrue);
      expect(await a.pickVideo(), video);
      expect(await a.publishPost('', board: '本班级', videoFile: video), isTrue);
      final mine = a.posts.singleWhere((p) => p.hasVideo);
      expect(mine.image, isNull);
      expect(mine.videoFile, video);
      final b = await load();
      expect(b.postById(mine.id)!.videoFile, video);
      expect(files, {oldImage, video});
      expect(b.feed.contains(b.postById(mine.id)), isFalse);
    },
  );
  test(
    'draft and published video cleanup only after durable save; rollback preserves media',
    () async {
      final a = await load();
      await a.pickVideo();
      failWrite = true;
      expect(await a.publishPost('', videoFile: video), isFalse);
      expect(files, contains(video));
      expect(a.posts.where((p) => p.hasVideo), isEmpty);
      failWrite = false;
      expect(await a.publishPost('', board: '本班级', videoFile: video), isTrue);
      final p = a.posts.singleWhere((p) => p.hasVideo);
      failWrite = true;
      expect(await a.deletePost(p), isFalse);
      expect(files, contains(video));
      expect(a.postById(p.id), same(p));
      expect(discarded, isEmpty);
      failWrite = false;
      expect(await a.deletePost(p), isTrue);
      expect(files, isNot(contains(video)));
      expect(discarded, [video]);
      await a.pickVideo();
      await a.discardPhoto(video);
      expect(files, isNot(contains(video)));
    },
  );
  test(
    'video-only school submission remains held after text-only AI verdict',
    () async {
      final g = _Approve();
      final s = await load(reviewer: g);
      await s.pickVideo();
      expect(await s.publishPost('', videoFile: video), isTrue);
      final p = s.posts.singleWhere((p) => p.hasVideo);
      expect(s.feedFor('本班级'), contains(p));
      expect(s.feedFor('全校'), isNot(contains(p)));
      now = now.add(const Duration(hours: 24));
      await s.reviewIfDue(p);
      expect(g.input!.hasAttachment, isTrue);
      expect(s.phaseOf(p), CampusPhase.needsHuman);
      final outsider = ForumStore(
        campusSession: const CampusSession(
          memberId: 'other',
          classId: 'other-class',
        ),
        clock: () => now,
      );
      outsider.posts.add(p);
      expect(outsider.postById(p.id), isNull);
      expect(outsider.feedFor('全校'), isNot(contains(p)));
    },
  );
  test('video plus photo and unowned video URL rejected', () async {
    final s = await load();
    expect(
      await s.publishPost('x', image: oldImage, videoFile: video),
      isFalse,
    );
    expect(
      await s.publishPost('x', videoFile: 'https://example.com/video.mp4'),
      isFalse,
    );
    expect(await s.publishPost('x', videoFile: '/tmp/video123.mp4'), isFalse);
    expect(s.posts.where((p) => p.hasVideo), isEmpty);
  });
}

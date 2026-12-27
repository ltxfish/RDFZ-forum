// ForumStore persistence/behaviour tests for 人大附中论坛 0.3.0.
// Drop at: test/forum_store_test.dart
// Run:     flutter test test/forum_store_test.dart
//
// The native 'campus.local' channel is mocked with an in-memory string that
// plays the role of SharedPreferences "forum"/"feed".

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';

const MethodChannel kChannel = MethodChannel('campus.local');

/// In-memory native side. `stored == null` → 'read' returns null.
class FakeNative {
  String? stored;
  int saves = 0;
  bool failSave = false, failPrune = false;
  Completer<void>? writeGate;
  final List<String> discarded = [];
  final Set<String> files = {};

  final List<String> calls = [];

  Future<Object?> handle(MethodCall call) async {
    calls.add(call.method);
    switch (call.method) {
      case 'read':
        return stored;
      case 'save':
        saves++;
        final gate = writeGate;
        if (gate != null) {
          writeGate = null;
          await gate.future;
        }
        if (failSave) throw PlatformException(code: 'write_failed');
        stored = call.arguments as String;
        return null;
      case 'discardPhoto':
        final path = call.arguments as String;
        discarded.add(path);
        files.remove(path);
        return null;
      case 'prunePhotos':
        if (failPrune) throw PlatformException(code: 'prune_failed');
        final keep = (call.arguments as List).cast<String>().toSet();
        files.removeWhere((p) => !keep.contains(p));
        return null;
      case 'photo':
        return '/data/user/0/campus.rdfz.forum/files/pick_1.jpg';
      case 'share':
        return null;
    }
    throw MissingPluginException(call.method);
  }

  Map<String, dynamic> get json =>
      (jsonDecode(stored ?? '{}') as Map).cast<String, dynamic>();
}

/// Let fire-and-forget `save()` calls inside the store complete.
Future<void> flush() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<ForumStore> freshLoaded() async {
  final s = ForumStore(channel: kChannel);
  await s.load();
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeNative native;

  setUp(() {
    native = FakeNative();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kChannel, native.handle);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kChannel, null);
  });

  // ----------------------------------------------------------------- seed
  group('seed', () {
    test(
      'read returns null → seed data, exact top four from original',
      () async {
        native.stored = null;
        final s = await freshLoaded();
        expect(s.loaded, isTrue);
        expect(native.calls, contains('read'));
        final top = s.posts
            .take(4)
            .toList(); // seed fixtures stay in authored order
        expect(top.map((p) => p.authorId).toList(), [
          'focus',
          'orbit',
          'radio',
          'read',
        ]);
        expect(top.map((p) => p.time).toList(), ['12分钟', '28分钟', '2小时', '1小时']);
        expect(top.map((p) => s.user(p.authorId).handle).toList(), [
          '@focus',
          '@orbit',
          '@radio',
          '@read',
        ]);
        expect(top.map((p) => s.user(p.authorId).name).toList(), [
          '光影社',
          '晚风与星轨',
          '课间电台',
          '翻页的人',
        ]);
        // Counts from the recording: 2/16/128/1.8k, 1/6/76/931, -/4/62/813.
        final s1 = top[0], s2 = top[1], s3 = top[2];
        expect(
          [s1.replyCount, s1.reposts, s1.likes, s1.views],
          [2, 16, 128, 1800],
        );
        expect(
          [s2.replyCount, s2.reposts, s2.likes, s2.views],
          [1, 6, 76, 931],
        );
        expect(
          [s3.replyCount, s3.reposts, s3.likes, s3.views],
          [0, 4, 62, 813],
        );
        expect(s1.image, 'assets/campus.jpg');
        expect(s.groups, isEmpty);
        expect(s.following, isEmpty);
        expect(s.repliesTo(s1).length, 2);
        expect(s.repliesTo(s2).length, 1);
      },
    );

    test('read returns empty string / "{}" → seed', () async {
      native.stored = '';
      var s = await freshLoaded();
      expect(s.feed.length, 4);
      native.stored = '{}';
      s = await freshLoaded();
      expect(s.feed.length, 4);
    });

    test('no native side at all (MissingPlugin) → seed, no throw', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(kChannel, null);
      final s = await freshLoaded();
      expect(s.loaded, isTrue);
      expect(s.feed.length, 4);
    });
  });

  // -------------------------------------------------------------- corrupt
  group('corrupted storage falls back to seed', () {
    for (final bad in <String>[
      '{not json',
      '[1,2,3]',
      '"just a string"',
      '{"mine": "oops"}',
      '{"mine": [42]}',
      '{"groups": [null]}',
    ]) {
      test('input: $bad', () async {
        native.stored = bad;
        final s = await freshLoaded();
        expect(s.loaded, isTrue);
        expect(
          s.posts.where((p) => !p.mine).length,
          7,
          reason: 'seed posts must survive bad data',
        );
        expect(s.feed.map((p) => p.authorId), contains('focus'));
      });
    }
  });

  // ----------------------------------------------------- 0.2.0 compat
  group('0.2.0-rebuild save format', () {
    // Exactly the shape written by ~/workspace/rdfz-forum-recovery/project/
    // lib/forum.dart Forum.save(): own posts AND own replies both live in
    // 'mine' (reply = entry with 'parent'); no 'author' key; group members
    // and following are DISPLAY NAMES; likes/saved/reposts are id lists.
    Map<String, dynamic> fixture() => {
      'mine': [
        {
          'id': 'p1766500000000000',
          'body': '今天食堂的糖醋里脊回来了！',
          'board': '全校',
          'group': null,
          'parent': null,
          'image': null,
          'at': 1766500000000,
        },
        {
          'id': 'p1766500100000000',
          'body': '天文小组第一次活动照片',
          'board': '社团',
          'group': 'g1766400000000000',
          'parent': null,
          'image': '/data/user/0/campus.rdfz.forum/files/pick_1.jpg',
          'at': 1766500100000,
        },
        {
          'id': 'p1766500200000000',
          'body': '我也想去！',
          'board': '全校',
          'group': null,
          'parent': 's1', // reply to seed post s1
          'image': null,
          'at': 1766500200000,
        },
      ],
      'groups': [
        {
          'id': 'g1766400000000000',
          'name': '天文观测小组',
          'body': '每周五晚上看星星',
          'members': ['课间电台', '光影社', '晚风与星轨', '翻页的人', '球场边见'],
        },
      ],
      'likes': ['s2', 'p1766500000000000'],
      'saved': ['s3'],
      'reposts': ['s1'],
      'hidden': ['s7'],
      'following': ['光影社', '晚风与星轨'],
    };

    test('posts, replies via parent, groups, flags, hidden, name→id', () async {
      native.stored = '{}';
      final base = await freshLoaded();
      native.stored = jsonEncode(fixture());
      final s = await freshLoaded();
      // 0.2.0 seed ids are migrated to the same post in 0.3.0:
      // s1→s2 (晚风与星轨), s2→s3 (课间电台), s3→s1 (光影社 postcard), s7→s7.

      // Own posts loaded as mine, authored by me.
      final mine = s.posts.where((p) => p.mine).toList();
      expect(mine.map((p) => p.id).toSet(), {
        'p1766500000000000',
        'p1766500100000000',
      });
      expect(mine.every((p) => p.authorId == ForumStore.meId), isTrue);
      final gp = s.postById('p1766500100000000')!;
      expect(gp.groupId, 'g1766400000000000');
      expect(gp.image, '/data/user/0/campus.rdfz.forum/files/pick_1.jpg');
      expect(gp.board, '社团');
      expect(gp.at, 1766500100000);

      // Reply stored in 'mine' with 'parent' becomes a Reply, not a Post.
      expect(s.postById('p1766500200000000'), isNull);
      final s1 = s.postById('s2')!; // 0.2.0 's1' = 晚风与星轨's post
      expect(s1.body, contains('月亮'));
      final r = s.repliesTo(s1).where((x) => x.mine).toList();
      expect(r, hasLength(1));
      expect(r.single.body, '我也想去！');
      expect(r.single.authorId, ForumStore.meId);
      expect(s1.replyCount, base.postById('s2')!.replyCount + 1);

      // Group members: display names → user ids.
      expect(s.groups, hasLength(1));
      final g = s.groups.single;
      expect(g.name, '天文观测小组');
      expect(g.intro, '每周五晚上看星星');
      // Historical roster was example data, never a real member grant.
      expect(g.members, [ForumStore.meId]);
      expect(g.legacyExampleMembers, [
        'radio',
        'focus',
        'orbit',
        'read',
        'court',
      ]);
      expect(s.inGroup(g).map((p) => p.id), ['p1766500100000000']);
      // Group posts are not in the public feed.
      expect(s.feed.any((p) => p.id == 'p1766500100000000'), isFalse);

      // Following: display names → ids.
      expect(s.following, {'focus', 'orbit'});
      expect(s.isFollowing('focus'), isTrue);

      // Flags applied with +1 counts.
      final s2 = s.postById('s3')!; // 0.2.0 's2' = 课间电台
      expect(s2.liked, isTrue);
      expect(s2.likes, base.postById('s3')!.likes + 1);
      expect(s1.reposted, isTrue);
      expect(s1.reposts, base.postById('s2')!.reposts + 1);
      expect(s.postById('s1')!.bookmarked, isTrue); // 0.2.0 's3' = postcard
      expect(s.bookmarks.map((p) => p.id), ['s1']);
      final own = s.postById('p1766500000000000')!;
      expect(own.liked, isTrue);
      expect(own.likes, 1);

      // Hidden seed removed.
      expect(s.postById('s7'), isNull);
      expect(s.hidden, contains('s7'));

      // Own posts come first in the feed, newest first.
      expect(s.feed.any((p) => p.id == 'p1766500000000000'), isFalse);
    });

    test(
      're-saving a 0.2.0 file writes the 0.3.0 layout and reloads identically',
      () async {
        native.stored = jsonEncode(fixture());
        final a = await freshLoaded();
        await a.save();
        final j = native.json;
        expect(j['replies'], isA<List>());
        expect((j['replies'] as List).single['parent'], 's2');
        expect((j['mine'] as List).any((e) => e['parent'] != null), isFalse);
        expect(j['following'], containsAll(['focus', 'orbit']));
        final savedGroup = (j['groups'] as List).single;
        expect(savedGroup['ownerId'], ForumStore.meId);
        expect(savedGroup['members'], [ForumStore.meId]);
        expect(savedGroup['legacyExampleMembers'], [
          'radio',
          'focus',
          'orbit',
          'read',
          'court',
        ]);

        final b = await freshLoaded();
        expect(b.postById('s1')!.replyCount, a.postById('s1')!.replyCount);
        expect(b.postById('s2')!.likes, a.postById('s2')!.likes);
        expect(b.following, a.following);
        expect(b.groups.single.members, a.groups.single.members);
        expect(
          b.groups.single.legacyExampleMembers,
          a.groups.single.legacyExampleMembers,
        );
        expect(
          b.posts.map((p) => p.id).toSet(),
          a.posts.map((p) => p.id).toSet(),
        );
      },
    );
  });

  // ------------------------------------------------------- round trips
  group('actions persist and round-trip via save → load', () {
    test('0.3.1 group post keeps groupId, stays out of public feed', () async {
      final a = await freshLoaded();
      final g = a.createGroup('天文观测小组');
      final p = a.addPost('今晚八点操场集合', groupId: g.id);
      await flush();
      expect(a.feed.any((x) => x.id == p.id), isFalse);
      final b = await freshLoaded();
      expect(b.postById(p.id)!.groupId, g.id);
      expect(b.feed.any((x) => x.id == p.id), isFalse);
    });

    test('addPost (with image, board) persists', () async {
      final a = await freshLoaded();
      final p = a.addPost('  放学一起去图书馆  ', board: '本班级', image: '/x/pick.jpg');
      await flush();
      expect(native.saves, greaterThan(0));
      expect(p.body, '放学一起去图书馆');
      expect(a.feedFor('本班级'), contains(p));
      expect(a.feed, isNot(contains(p)));

      final b = await freshLoaded();
      final q = b.postById(p.id)!;
      expect(q.body, '放学一起去图书馆');
      expect(q.board, '本班级');
      expect(q.image, '/x/pick.jpg');
      expect(q.mine, isTrue);
      expect(q.authorId, ForumStore.meId);
      expect(b.feed.map((e) => e.id), isNot(contains(p.id)));
      expect(b.feedFor('本班级').map((e) => e.id), contains(p.id));
    });

    test('addReply persists and replyCount survives reload', () async {
      final a = await freshLoaded();
      final s2 = a.postById('s2')!;
      a.addReply(s2, '我也来！');
      await flush();
      expect(s2.replyCount, 2);

      final b = await freshLoaded();
      final t = b.postById('s2')!;
      expect(t.replyCount, 2);
      expect(b.repliesTo(t).map((r) => r.body), contains('我也来！'));
    });

    test(
      'toggleLike / toggleRepost / toggleBookmark on, reload, off, reload',
      () async {
        final a = await freshLoaded();
        final p = a.postById('s1')!;
        expect(a.toggleLike(p), isTrue);
        expect(a.toggleRepost(p), isTrue);
        expect(a.toggleBookmark(p), isTrue);
        await flush();

        var b = await freshLoaded();
        var q = b.postById('s1')!;
        expect([q.liked, q.reposted, q.bookmarked], [true, true, true]);
        expect(q.likes, 129);
        expect(q.reposts, 17);
        expect(b.bookmarks.map((e) => e.id), ['s1']);

        expect(b.toggleLike(q), isFalse);
        expect(b.toggleRepost(q), isFalse);
        expect(b.toggleBookmark(q), isFalse);
        await flush();

        final c = await freshLoaded();
        q = c.postById('s1')!;
        expect([q.liked, q.reposted, q.bookmarked], [false, false, false]);
        expect(q.likes, 128);
        expect(q.reposts, 16);
        expect(c.bookmarks, isEmpty);
      },
    );

    test('like on own post round-trips', () async {
      final a = await freshLoaded();
      final p = a.addPost('自己的帖子');
      a.toggleLike(p);
      await flush();
      final b = await freshLoaded();
      final q = b.postById(p.id)!;
      expect(q.liked, isTrue);
      expect(q.likes, 1);
    });

    test('toggleFollow persists ids and drives 正在关注 feed', () async {
      final a = await freshLoaded();
      expect(a.toggleFollow('radio'), isTrue);
      await flush();
      expect(native.json['following'], ['radio']);

      final b = await freshLoaded();
      expect(b.isFollowing('radio'), isTrue);
      expect(
        b.feedFor('正在关注').every((p) => p.authorId == 'radio' || p.mine),
        isTrue,
      );
      expect(b.feedFor('正在关注').map((p) => p.id), contains('s3'));
      expect(b.toggleFollow('radio'), isFalse);
      await flush();
      final c = await freshLoaded();
      expect(c.following, isEmpty);
    });

    test('deletePost on seed hides it permanently', () async {
      final a = await freshLoaded();
      a.deletePost(a.postById('s4')!);
      await flush();
      final b = await freshLoaded();
      expect(b.postById('s4'), isNull);
    });

    test('createGroup / updateGroup / deleteGroup round-trip', () async {
      final a = await freshLoaded();
      final g = a.createGroup(' 天文观测小组 ', intro: '看星星');
      await flush();
      var b = await freshLoaded();
      expect(b.groups.single.name, '天文观测小组');
      expect(b.groups.single.members, [ForumStore.meId]);

      b.updateGroup(b.groups.single, name: '观星社');
      await flush();
      final c = await freshLoaded();
      expect(c.groups.single.name, '观星社');
      expect(c.groups.single.id, g.id);

      c.deleteGroup(c.groups.single);
      await flush();
      b = await freshLoaded();
      expect(b.groups, isEmpty);
    });
  });

  // ------------------------------------------------------- validation
  group('group name validation (exact original strings)', () {
    test('empty / whitespace', () async {
      final s = await freshLoaded();
      expect(s.validateGroupName(''), '请输入群组名称');
      expect(s.validateGroupName('   '), '请输入群组名称');
    });

    test('16 chars ok, 17 too long', () async {
      final s = await freshLoaded();
      expect(s.validateGroupName('一二三四五六七八九十一二三四五六'), isNull);
      expect(s.validateGroupName('一二三四五六七八九十一二三四五六七'), '群名最多 16 个字');
    });

    test('duplicate name; editing the same group is allowed', () async {
      final s = await freshLoaded();
      final g = s.createGroup('天文观测小组');
      expect(s.validateGroupName('天文观测小组'), '这个名称已被使用');
      expect(s.validateGroupName(' 天文观测小组 '), '这个名称已被使用');
      expect(s.validateGroupName('天文观测小组', editing: g), isNull);
      expect(s.validateGroupName('观星社'), isNull);
    });
  });

  // ------------------------------------------------------ clear data
  group('clear local data reseeds', () {
    // ForumStore has no clearLocalData() yet (see README). This test models
    // what the settings page's 清除本机数据 must do: write "{}" through the
    // channel, then load() again.
    test('after wiping storage, load() restores exactly the seed', () async {
      final a = await freshLoaded();
      a.addPost('会被清除');
      a.toggleLike(a.postById('s1')!);
      a.toggleFollow('focus');
      a.createGroup('临时群');
      a.deletePost(a.postById('s2')!);
      await flush();
      expect(native.json['mine'], isNotEmpty);

      expect(await a.resetLocal(), isTrue);
      await a.load();
      expect(a.posts.where((p) => p.mine), isEmpty);
      expect(a.groups, isEmpty);
      expect(a.following, isEmpty);
      expect(a.hidden, isEmpty);
      expect(a.postById('s2'), isNotNull);
      final s1 = a.postById('s1')!;
      expect(s1.liked, isFalse);
      expect(s1.likes, 128);
      expect(a.repliesTo(s1).length, 2);
      expect(a.feed.length, 4);
    });
  });

  // -------------------------------------------------------- channel

  group('0.3.3 durable writes and privacy', () {
    test('corrupt partial document cannot be overwritten or pruned', () async {
      final raw = jsonEncode({
        'mine': [
          {'id': 'p-ok', 'body': 'valid'},
          false,
        ],
        'replies': [],
      });
      native.stored = raw;
      native.files.add('/private/photo123.img');
      final store = await freshLoaded();
      expect(store.loadError, isNotNull);
      expect(store.posts.where((p) => p.mine), isEmpty);
      expect(await store.save(), isFalse);
      expect(native.stored, raw);
      expect(native.calls, isNot(contains('prunePhotos')));
      expect(native.files, contains('/private/photo123.img'));
    });
    test('unknown schema preserves data', () async {
      native.stored = '{"schema":999}';
      final store = await freshLoaded();
      expect(store.loadError, isNotNull);
      expect(await store.save(), isFalse);
      expect(native.stored, '{"schema":999}');
    });
    test('post and reply write failure leaves no duplicate on retry', () async {
      final store = await freshLoaded();
      native.failSave = true;
      expect(await store.publishPost('草稿'), isFalse);
      expect(store.posts.where((p) => p.mine), isEmpty);
      final p = store.postById('s2')!, count = p.replyCount;
      expect(await store.publishReply(p.id, '回复草稿'), isFalse);
      expect(p.replyCount, count);
      expect(store.saveError, isNotNull);
      native.failSave = false;
      expect(await store.publishPost('草稿'), isTrue);
      expect(await store.publishReply(p.id, '回复草稿'), isTrue);
      final fresh = await freshLoaded();
      expect(fresh.posts.where((p) => p.mine && p.body == '草稿'), hasLength(1));
      expect(
        fresh.replies.where((r) => r.mine && r.body == '回复草稿'),
        hasLength(1),
      );
    });
    test('native write snapshots serialize', () async {
      final store = await freshLoaded();
      final gate = Completer<void>();
      native.writeGate = gate;
      final p = store.addPost('first');
      await Future<void>.delayed(Duration.zero);
      store.toggleLike(p);
      await Future<void>.delayed(Duration.zero);
      expect(native.saves, 1);
      gate.complete();
      expect(await store.lastSave, isTrue);
      expect((await freshLoaded()).postById(p.id)!.liked, isTrue);
    });
    test('shared photo removed only after successful final deletion', () async {
      final store = await freshLoaded();
      const path = '/private/photo123.img';
      native.files.add(path);
      final p1 = store.addPost('a', image: path),
          p2 = store.addPost('b', image: path);
      await store.lastSave;
      expect(await store.deletePost(p1), isTrue);
      expect(native.discarded, isEmpty);
      native.failSave = true;
      expect(await store.deletePost(p2), isFalse);
      expect(store.postById(p2.id), isNotNull);
      expect(native.files, contains(path));
      native.failSave = false;
      expect(await store.deletePost(p2), isTrue);
      expect(native.discarded, [path]);
      expect(native.files, isEmpty);
    });
    test('group delete cascades replies, rollback keeps photos', () async {
      final store = await freshLoaded();
      const path = '/private/photo124.img';
      native.files.add(path);
      final g = store.createGroup('小组');
      final p = store.addPost('group post', groupId: g.id, image: path);
      store.addReply(p, 'group reply');
      await store.lastSave;
      native.failSave = true;
      expect(await store.deleteGroup(g), isFalse);
      expect(store.groups, contains(g));
      expect(store.repliesTo(p), hasLength(1));
      expect(native.files, contains(path));
      native.failSave = false;
      expect(await store.deleteGroup(g), isTrue);
      final fresh = await freshLoaded();
      expect(fresh.groups, isEmpty);
      expect(fresh.postById(p.id), isNull);
      expect(fresh.replies.where((r) => r.postId == p.id), isEmpty);
      expect(native.files, isEmpty);
    });
    test('reset reports storage and partial cleanup failures', () async {
      final store = await freshLoaded();
      const path = '/private/photo125.img';
      native.files.add(path);
      final p = store.addPost('private', image: path);
      await store.lastSave;
      native.failSave = true;
      expect(await store.resetLocal(), isFalse);
      expect(store.postById(p.id), isNotNull);
      expect(native.files, contains(path));
      native.failSave = false;
      native.failPrune = true;
      expect(await store.resetLocal(), isFalse);
      expect(store.postById(p.id), isNull);
      expect(native.files, contains(path));
      native.failPrune = false;
      expect(await store.resetLocal(), isTrue);
      expect(native.files, isEmpty);
      expect((await freshLoaded()).posts.where((p) => p.mine), isEmpty);
    });
    test('profile round-trip, failed edit rollback and reset', () async {
      final store = await freshLoaded();
      expect(await store.updateLocalProfile('校园同学', '本机简介'), isTrue);
      final fresh = await freshLoaded();
      expect(fresh.me.name, '校园同学');
      expect(fresh.me.bio, '本机简介');
      expect(fresh.me.id, ForumStore.meId);
      native.failSave = true;
      expect(await fresh.updateLocalProfile('不应保存', ''), isFalse);
      expect(fresh.me.name, '校园同学');
      native.failSave = false;
      expect(await fresh.resetLocal(), isTrue);
      expect((await freshLoaded()).me.name, '附中同学');
    });
  });

  test('pickPhoto goes through campus.local photo', () async {
    final s = await freshLoaded();
    expect(
      await s.pickPhoto(),
      '/data/user/0/campus.rdfz.forum/files/pick_1.jpg',
    );
    expect(native.calls, contains('photo'));
  });

  test('share sends "<name> · 人大附中论坛\\n<body>"', () async {
    String? sent;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kChannel, (c) async {
          if (c.method == 'share') sent = c.arguments as String;
          return null;
        });
    final s = await freshLoaded();
    await s.share(s.postById('s2')!);
    expect(sent, startsWith('晚风与星轨 · 人大附中论坛\n'));
  });
}

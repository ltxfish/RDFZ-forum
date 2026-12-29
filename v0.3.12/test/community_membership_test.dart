import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/data/campus_restrictions.dart';
import 'package:tweaxy/data/models.dart';

class _Disk {
  String raw = '{}';
  bool fail = false;
  Completer<void>? gate;
  int writes = 0;
  Future<Object?> handle(MethodCall call) async {
    switch (call.method) {
      case 'read':
        return raw;
      case 'save':
        writes++;
        final wait = gate;
        if (wait != null) {
          gate = null;
          await wait.future;
        }
        if (fail) throw PlatformException(code: 'write_failed');
        raw = call.arguments as String;
        return null;
      case 'prunePhotos':
      case 'discardPhoto':
        return null;
      default:
        return null;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('campus.local.community-test');
  late _Disk disk;
  setUp(() {
    disk = _Disk();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, disk.handle);
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );
  Future<ForumStore> load({
    String id = ForumStore.meId,
    String classId = ForumStore.demoClass,
    CampusRestrictionDirectory? restrictions,
  }) async {
    final s = ForumStore(
      channel: channel,
      campusSession: CampusSession(memberId: id, classId: classId),
      campusRestrictions: restrictions,
    );
    await s.load();
    addTearDown(s.dispose);
    return s;
  }

  test(
    'new private community is owner-only; groupId and editable name grant no read or write',
    () async {
      final owner = await load();
      final g = (await owner.createCommunity('私人学习会', intro: '仅本机成员'))!;
      expect(g.members, [ForumStore.meId]);
      expect(g.ownerId, ForumStore.meId);
      expect(g.listed, isFalse);
      final p = owner.addPost('仅社群正文', groupId: g.id);
      final reply = owner.addReply(p, '仅社群回复');
      expect(await owner.lastSave, isTrue);
      final visitor = await load(id: 'visitor');
      final raw = visitor.groups.single;
      expect(visitor.ownsCommunity(raw), isFalse);
      expect(visitor.communityById(g.id), isNull);
      expect(visitor.searchGroups('私人'), isEmpty);
      expect(visitor.canReadGroupId(g.id), isFalse);
      expect(visitor.inGroup(raw), isEmpty);
      expect(visitor.postById(p.id), isNull);
      final hidden = visitor.posts.firstWhere((row) => row.id == p.id);
      expect(visitor.canReadCampusPost(hidden), isFalse);
      expect(visitor.canDiscuss(hidden), isFalse);
      expect(visitor.repliesTo(hidden), isEmpty);
      expect(await visitor.joinCommunity(g.id), isFalse);
      expect(
        await visitor.updateCommunity(
          g.id,
          name: '冒充群主',
          intro: '',
          listed: true,
        ),
        isFalse,
      );
      expect(await visitor.deleteGroup(raw), isFalse);
      expect(() => visitor.addPost('越权', groupId: g.id), throwsStateError);
      expect(await visitor.publishPost('越权', groupId: g.id), isFalse);
      expect(await visitor.publishPost('未知社群', groupId: 'missing'), isFalse);
      expect(await visitor.publishReply(p.id, '越权回复'), isFalse);
      expect(visitor.toggleLike(hidden), isFalse);
      expect(visitor.toggleRepost(hidden), isFalse);
      expect(visitor.toggleBookmark(hidden), isFalse);
      final hiddenReply = visitor.replies.firstWhere(
        (row) => row.id == reply.id,
      );
      expect(visitor.toggleReplyLike(hiddenReply), isFalse);
      expect(await visitor.deletePost(hidden), isFalse);
      expect(await visitor.deleteReply(hiddenReply), isFalse);
    },
  );

  test(
    'listed directory metadata is visible, local join/leave persists and rolls back on write failures',
    () async {
      final owner = await load();
      final g = (await owner.createCommunity('本机公开学习会', listed: true))!;
      final p = owner.addPost('群内正文', groupId: g.id);
      await owner.lastSave;
      final visitor = await load(id: 'visitor', classId: 'another-class');
      expect(visitor.communityById(g.id), isNotNull);
      expect(visitor.searchGroups('学习').map((x) => x.id), contains(g.id));
      expect(visitor.postById(p.id), isNull);
      disk.fail = true;
      expect(await visitor.joinCommunity(g.id), isFalse);
      expect(visitor.canReadGroupId(g.id), isFalse);
      expect(visitor.postById(p.id), isNull);
      disk.fail = false;
      expect(await visitor.joinCommunity(g.id), isTrue);
      expect(visitor.canReadGroupId(g.id), isTrue);
      expect(visitor.groups.single.members, [ForumStore.meId, 'visitor']);
      expect(visitor.postById(p.id), isNotNull);
      expect(await visitor.deletePost(visitor.postById(p.id)!), isFalse);
      expect(await visitor.publishReply(p.id, '真实本机群内回复'), isTrue);
      final reloaded = await load(id: 'visitor', classId: 'another-class');
      expect(reloaded.canReadGroupId(g.id), isTrue);
      final stale = reloaded.postById(p.id)!;
      disk.fail = true;
      expect(await reloaded.leaveCommunity(g.id), isFalse);
      expect(reloaded.postById(p.id), isNotNull);
      disk.fail = false;
      expect(await reloaded.leaveCommunity(g.id), isTrue);
      expect(reloaded.communityById(g.id), isNotNull);
      expect(reloaded.postById(p.id), isNull);
      expect(reloaded.toggleLike(stale), isFalse);
      expect(reloaded.toggleBookmark(stale), isFalse);
      final views = stale.views;
      reloaded.markViewed(stale);
      expect(stale.views, views);
      expect(await reloaded.publishPost('退出后越权', groupId: g.id), isFalse);
      final finalLoad = await load(id: 'visitor', classId: 'another-class');
      expect(finalLoad.canReadGroupId(g.id), isFalse);
      expect(finalLoad.groups.single.members, [ForumStore.meId]);
      expect(finalLoad.postById(p.id), isNull);
    },
  );

  test(
    'local examples have no fake roster; current member only, no fake owner rights',
    () async {
      final s = await load();
      expect(s.groups, isEmpty);
      expect(s.discoverableCommunities.where((g) => g.isDemo), hasLength(2));
      final template = s.discoverableCommunities.first;
      expect(template.members, isEmpty);
      expect(s.canReadGroupId(template.id), isFalse);
      expect(await s.joinCommunity(template.id), isTrue);
      final g = s.groups.single;
      expect(g.members, [ForumStore.meId]);
      expect(s.ownsCommunity(g), isFalse);
      expect(await s.deleteGroup(g), isFalse);
      expect(
        await s.updateCommunity(g.id, name: '篡改示例', intro: '', listed: true),
        isFalse,
      );
      expect(await s.leaveCommunity(g.id), isTrue);
      expect(s.groups.single.members, isEmpty);
      expect(
        s.discoverableCommunities.where((x) => x.id == g.id),
        hasLength(1),
      );
      expect(s.joinedCommunities, isEmpty);
      final b = await load();
      expect(b.joinedCommunities, isEmpty);
      expect(await b.joinCommunity(g.id), isTrue);
      expect(b.groups.single.members, [ForumStore.meId]);
    },
  );

  test(
    'actual creation and edit failure keep state, only owner can manage or delete',
    () async {
      final s = await load();
      disk.fail = true;
      expect(await s.createCommunity('失败社群'), isNull);
      expect(s.groups, isEmpty);
      disk.fail = false;
      final g = (await s.createCommunity('成功社群', intro: '旧简介'))!;
      expect(await s.leaveCommunity(g.id), isFalse);
      disk.fail = true;
      expect(
        await s.updateCommunity(g.id, name: '新名称', intro: '新简介', listed: true),
        isFalse,
      );
      expect(g.name, '成功社群');
      expect(g.intro, '旧简介');
      expect(g.listed, isFalse);
      disk.fail = false;
      expect(
        await s.updateCommunity(g.id, name: '新名称', intro: '新简介', listed: true),
        isTrue,
      );
      final r = await load();
      expect(r.groups.single.ownerId, ForumStore.meId);
      expect(r.groups.single.name, '新名称');
      expect(r.groups.single.listed, isTrue);
    },
  );

  test(
    'legacy example roster is retained as history, not actual member grant',
    () async {
      disk.raw = jsonEncode({
        'groups': [
          {
            'id': 'legacy',
            'name': '旧社群',
            'body': '原简介',
            'members': ['课间电台', '光影社'],
            'at': 10,
          },
        ],
      });
      final owner = await load();
      final legacy = owner.groups.single;
      expect(legacy.ownerId, ForumStore.meId);
      expect(legacy.members, [ForumStore.meId]);
      expect(legacy.legacyExampleMembers, ['radio', 'focus']);
      expect(owner.canReadGroupId('legacy'), isTrue);
      expect(await owner.save(), isTrue);
      final other = await load(id: 'radio');
      expect(other.groups.single.legacyExampleMembers, ['radio', 'focus']);
      expect(other.canReadGroupId('legacy'), isFalse);
      expect(other.communityById('legacy'), isNull);
      expect(await other.joinCommunity('legacy'), isFalse);
    },
  );

  test('modern member IDs remain exact on saved round-trip', () async {
    final s = await load(id: '光影社');
    final g = (await s.createCommunity('同名账户测试'))!;
    expect(g.ownerId, '光影社');
    final restored = await load(id: '光影社');
    expect(restored.groups.single.members, ['光影社']);
    expect(restored.canReadGroupId(g.id), isTrue);
    final other = await load(id: 'focus');
    expect(other.canReadGroupId(g.id), isFalse);
  });

  test(
    'pending join never grants read and trusted restriction blocks create/join including mid-write',
    () async {
      final dir = CampusRestrictionDirectory();
      addTearDown(dir.dispose);
      final s = await load(restrictions: dir);
      final example = s.discoverableCommunities.first;
      final wait = Completer<void>();
      disk.gate = wait;
      final pending = s.joinCommunity(example.id);
      expect(s.canReadGroupId(example.id), isFalse);
      // The snapshot is bound to the actual viewer. No self-selected role.
      dir.updateFromVerifiedServer(
        viewerId: ForumStore.meId,
        restriction: CampusRestriction(
          denied: {CampusAction.joinCommunity, CampusAction.createCommunity},
          reason: CampusRestrictionReason.communityRules,
        ),
      );
      wait.complete();
      expect(await pending, isFalse);
      expect(s.canReadGroupId(example.id), isFalse);
      expect(s.joinedCommunities, isEmpty);
      final saved = await load();
      expect(saved.joinedCommunities, isEmpty);
      expect(await s.createCommunity('限制时创建'), isNull);
      expect(await s.joinCommunity(example.id), isFalse);
      dir.clear();
      expect(await s.joinCommunity(example.id), isTrue);
      dir.updateFromVerifiedServer(
        viewerId: ForumStore.meId,
        restriction: CampusRestriction(
          denied: {CampusAction.joinCommunity},
          reason: CampusRestrictionReason.communityRules,
        ),
      );
      expect(s.canReadGroupId(example.id), isTrue);
      expect(await s.leaveCommunity(example.id), isTrue);
    },
  );
}

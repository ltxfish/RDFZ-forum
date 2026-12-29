// Native channel contract exercised through the real Dart stores on Linux.
// The Swift repository and Apple sandbox behavior require separate RunnerTests
// on an Apple SDK; this test never substitutes for that verification.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';
import 'package:tweaxy/media/attachment_import.dart';

bool get baseline =>
    Platform.environment['RDFZ_IOS_STORAGE_CONTRACT_BASELINE'] == '1';

const _local = MethodChannel('ios-storage-contract.local-fixture');
const _direct = MethodChannel('ios-storage-contract.direct-fixture');
const _privateMedia = MethodChannel(
  'ios-storage-contract.private-media-fixture',
);
const _forumRoot =
    '/var/mobile/Containers/Data/Application/12345678-1234-1234-1234-1234567890AB/Library/Application Support/ForumLocal';
const _draft = '$_forumRoot/forum_media/photo-100.jpg';
const _missingRoot = '$_forumRoot/forum_missing';

String missing(String name, String digestDigit) =>
    '$_missingRoot/${List.filled(64, digestDigit).join()}/forum_media/$name';

class _LocalDisk {
  String raw = '{}';
  int saves = 0, reads = 0;
  bool uncertainNext = false, applyUncertain = false;
  Completer<void>? nextGate, nextEntered;
  final discards = <String>[];
  final media = <String>{};
  List<String> lastKeep = [];

  Future<Object?> call(MethodCall invocation) async {
    switch (invocation.method) {
      case 'read':
        reads++;
        return raw;
      case 'save':
        saves++;
        final candidate = invocation.arguments as String;
        final uncertain = uncertainNext;
        uncertainNext = false;
        final gate = nextGate;
        nextGate = null;
        if (gate != null) {
          nextEntered!.complete();
          await gate.future;
        }
        if (!uncertain || applyUncertain) raw = candidate;
        if (uncertain) {
          throw PlatformException(
            code: 'save-uncertain',
            message: '本机保存结果无法确认，请重新读取',
          );
        }
        return null;
      case 'prunePhotos':
        lastKeep = (invocation.arguments as List).cast<String>();
        media.removeWhere((path) => !lastKeep.contains(path));
        return null;
      case 'photo':
        media.add(_draft);
        return _draft;
      case 'discardPhoto':
        final path = invocation.arguments as String;
        discards.add(path);
        media.remove(path);
        return null;
    }
    throw MissingPluginException(invocation.method);
  }

  Map<String, dynamic> get document => jsonDecode(raw) as Map<String, dynamic>;
  List<Map<String, dynamic>> get mine =>
      ((document['mine'] as List?) ?? const []).cast<Map<String, dynamic>>();
}

class _DirectDisk {
  final records = <String, String>{};
  bool uncertainNext = false, applyUncertain = false;
  int writes = 0, reads = 0;
  Completer<void>? writeGate, writeEntered;
  static const selectedId = '0123456789abcdef0123456789abcdef.bin';
  final discards = <String>[];
  final prunes = <String, List<String>>{};

  Future<Object?> call(MethodCall invocation) async {
    final args = invocation.arguments as Map;
    final account = args['account'] as String;
    if (invocation.method == 'read') {
      reads++;
      return records[account];
    }
    if (invocation.method != 'write') {
      throw MissingPluginException(invocation.method);
    }
    writes++;
    final raw = args['json'] as String;
    final decoded = jsonDecode(raw) as Map;
    expect(decoded['account'], account);
    final uncertain = uncertainNext;
    uncertainNext = false;
    final gate = writeGate;
    writeGate = null;
    if (gate != null) {
      writeEntered!.complete();
      await gate.future;
    }
    if (!uncertain || applyUncertain) records[account] = raw;
    if (uncertain) {
      throw PlatformException(
        code: 'private-storage-uncertain',
        message: '本机保存结果无法确认，请重新读取',
      );
    }
    return null;
  }

  Future<Object?> media(MethodCall invocation) async {
    final args = invocation.arguments as Map;
    if (invocation.method == 'privateAttachment') {
      expect(args['kind'], 'file');
      return <String, Object>{
        'id': selectedId,
        'kind': 'file',
        'name': '校刊.pdf',
        'mime': 'application/pdf',
        'bytes': 2048,
      };
    }
    if (invocation.method == 'discardPrivateAttachment') {
      discards.add('${args['account']}:${args['id']}');
      return null;
    }
    if (invocation.method != 'prunePrivateAttachments') {
      throw MissingPluginException(invocation.method);
    }
    prunes[args['account'] as String] = (args['keep'] as List).cast<String>();
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _LocalDisk disk;
  late _DirectDisk direct;
  setUp(() {
    disk = _LocalDisk();
    direct = _DirectDisk();
    messenger.setMockMethodCallHandler(_local, disk.call);
    messenger.setMockMethodCallHandler(_direct, direct.call);
    messenger.setMockMethodCallHandler(_privateMedia, direct.media);
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(_local, null);
    messenger.setMockMethodCallHandler(_direct, null);
    messenger.setMockMethodCallHandler(_privateMedia, null);
  });

  test(
    'iOS unavailable typed photo/video/file/profile metadata loads and really saves without recovering a same-name media file',
    () async {
      final avatar = missing('photo-1.jpg', '1');
      final banner = missing('photo-2.jpg', '2');
      final photo = missing('photo-3.gif', '3');
      final photo2 = missing('photo-4.png', '4');
      final video = missing('video-5--640-480.mp4', '5');
      final file = missing('file-6.bin', '6');
      final sameNameActual = '$_forumRoot/forum_media/photo-3.gif';
      // The native read result is the typed, normalized schema, not arbitrary
      // old-container paths injected into a current grant. A different real
      // existing local post happens to reference an identical basename.
      final metadata = {
        'path': file,
        'name': '校刊.pdf',
        'mime': 'application/pdf',
        'bytes': 2048,
      };
      Map<String, Object?> row(
        String id,
        String text,
        Map<String, Object?> media,
      ) => {
        'id': id,
        'author': ForumStore.meId,
        'classId': ForumStore.demoClass,
        'board': '本班级',
        'body': text,
        'at': 5,
        ...media,
      };
      disk.raw = jsonEncode({
        'schema': 1,
        'profile': {
          'name': '真实文本',
          'bio': '个人介绍仍在',
          'avatar': avatar,
          'banner': banner,
        },
        'mine': [
          row('stored-photos', '失效图片正文仍在', {
            'image': photo,
            'images': [photo, photo2],
          }),
          row('stored-video', '失效视频正文仍在', {'video': video}),
          row('stored-file', '失效文件正文仍在', {
            'files': [metadata],
          }),
          row('different-real-photo', '另一独立真实图片', {'image': sameNameActual}),
        ],
      });
      disk.media.add(sameNameActual);
      final store = ForumStore(channel: _local);
      addTearDown(store.dispose);
      final original = disk.raw;
      await store.load();
      expect(store.loaded, isTrue);
      expect(store.loadError, isNull);
      expect(store.me.name, '真实文本');
      expect(store.me.bio, '个人介绍仍在');
      expect(store.me.avatarPath, avatar);
      expect(store.me.bannerPath, banner);
      final rows = {for (final p in store.posts.where((p) => p.mine)) p.id: p};
      expect(rows['stored-photos']!.body, '失效图片正文仍在');
      expect(rows['stored-photos']!.images, [photo, photo2]);
      expect(rows['stored-video']!.body, '失效视频正文仍在');
      expect(rows['stored-video']!.videoFile, video);
      expect(rows['stored-file']!.body, '失效文件正文仍在');
      expect(rows['stored-file']!.files.single.toJson(), metadata);
      expect(rows['different-real-photo']!.image, sameNameActual);
      expect(
        disk.raw,
        original,
        reason: 'load must not write the normalized input',
      );
      expect(disk.saves, 0);
      expect(
        disk.lastKeep,
        containsAll([
          avatar,
          banner,
          photo,
          photo2,
          video,
          file,
          sameNameActual,
        ]),
      );
      expect(disk.media, {sameNameActual});
      // Metadata is not a native picker grant for a new outgoing attachment.
      expect(await store.publishPost('不可这样引用', photos: [photo]), isFalse);
      expect(await store.publishPost('不可这样引用', videoFile: video), isFalse);
      expect(
        await store.publishPost(
          '不可这样引用',
          files: [rows['stored-file']!.files.single],
        ),
        isFalse,
      );
      expect(disk.saves, 0);
      expect(await store.updateLocalProfile('文本仍可编辑', '原介绍'), isTrue);
      expect(disk.saves, 1);
      final persisted = {for (final p in disk.mine) p['id']: p};
      expect(persisted['stored-photos']!['images'], [photo, photo2]);
      expect(persisted['stored-video']!['video'], video);
      expect(persisted['stored-file']!['files'], [metadata]);
      expect(persisted['different-real-photo']!['image'], sameNameActual);
      expect(disk.document['profile']['avatar'], avatar);
      expect(disk.document['profile']['banner'], banner);
      await store.load();
      expect(store.loadError, isNull);
      expect(store.me.name, '文本仍可编辑');
      expect(disk.media, {sameNameActual});
    },
  );

  test(
    'forum unknown native commit after actual bytes must not discard the possibly published real attachment',
    () async {
      final store = ForumStore(channel: _local);
      addTearDown(store.dispose);
      await store.load();
      final photo = await store.pickPhoto();
      expect(photo, _draft);
      disk.uncertainNext = true;
      disk.applyUncertain = true;
      final issued = await store.publishPost(
        '待确认的真实内容',
        board: '本班级',
        photos: [photo!],
      );
      expect(issued, isFalse, reason: 'no successful native acknowledgement');
      expect(disk.mine.single['body'], '待确认的真实内容');
      expect(disk.mine.single['image'], _draft);
      final actualId = disk.mine.single['id'];
      await store.discardPhoto(
        photo,
      ); // ordinary editor teardown of a failed draft
      if (baseline) {
        expect(
          store.loadError,
          isNull,
          reason: 'old source mistakes uncertain as normal failure',
        );
        expect(
          disk.discards,
          contains(_draft),
          reason: 'old cleanup can remove a committed attachment',
        );
        expect(disk.media, isEmpty);
      } else {
        expect(store.loadError, contains('读取'));
        expect(store.saveError, contains('无法确认'));
        expect(disk.discards, isEmpty);
        expect(disk.media, {_draft});
        expect(await store.publishPost('不能盲目发第二次', board: '本班级'), isFalse);
        expect(disk.saves, 1);
        await store.load();
        expect(store.loadError, isNull);
        expect(
          store.posts.singleWhere((p) => p.id == actualId).body,
          '待确认的真实内容',
        );
        expect(disk.lastKeep, contains(_draft));
        expect(disk.media, {_draft});
        expect(await store.updateLocalProfile('后续确认写入', ''), isTrue);
        expect(disk.mine.where((x) => x['id'] == actualId), hasLength(1));
      }
    },
  );

  test(
    'forum unknown native outcome before commit blocks already queued snapshots until genuine read',
    () async {
      final store = ForumStore(channel: _local);
      addTearDown(store.dispose);
      await store.load();
      final gate = disk.nextGate = Completer<void>();
      disk.nextEntered = Completer<void>();
      disk.uncertainNext = true;
      disk.applyUncertain = false;
      final first = store.publishPost('第一次待确认', board: '本班级');
      await disk.nextEntered!.future;
      final queued = store.save();
      expect(disk.saves, 1);
      gate.complete();
      expect(await first, isFalse);
      final result = await queued;
      await store.lastSave;
      if (baseline) {
        expect(
          result,
          isTrue,
          reason:
              'old already queued snapshot runs after unknown native outcome',
        );
        expect(disk.saves, greaterThan(1));
        expect(store.loadError, isNull);
      } else {
        expect(result, isFalse);
        expect(disk.saves, 1);
        expect(
          disk.raw,
          '{}',
          reason: 'never blindly replace the uncertain native record',
        );
        expect(store.loadError, contains('读取'));
        await store.load();
        expect(store.loadError, isNull);
        expect(store.posts.where((p) => p.body == '第一次待确认'), isEmpty);
        expect(await store.publishPost('用户明确再提交', board: '本班级'), isTrue);
        expect(disk.mine.single['body'], '用户明确再提交');
      }
    },
  );

  for (final wasApplied in [true, false]) {
    test(
      'private unknown commit ($wasApplied) never blindly rewrites until account-scoped real read',
      () async {
        const account = 'synthetic-a', peer = 'synthetic-b';
        final store = DirectMessageStore(
          account: account,
          peers: const [DirectPeer(peer, '测试联系人')],
          storage: const NativeDirectMessageStorage(channel: _direct),
          attachments: const PrivateAttachmentStorage(channel: _privateMedia),
          allowsContact: () => true,
        );
        addTearDown(store.dispose);
        await store.ensureLoaded();
        expect((await store.requestContact(peer)).ok, isTrue);
        const text = '可恢复的本机草稿';
        expect((await store.saveDraft(peer, text)).ok, isTrue);
        direct.uncertainNext = true;
        direct.applyUncertain = wasApplied;
        final result = await store.queueLocal(peer, text);
        expect(
          result.ok,
          isFalse,
          reason: 'native error is not a successful send',
        );
        final oldWrites = direct.writes;
        expect(direct.records.keys, [account]);
        if (baseline) {
          expect(store.canContact, isTrue);
          expect(store.loadError, isNull);
          expect(result.error, contains('未被覆盖'));
          expect(store.thread(peer)?.draft, text);
        } else {
          expect(result.error, contains('无法确认'));
          expect(store.canContact, isFalse);
          expect(store.thread(peer), isNull);
          expect(store.loadError, contains('读取'));
          expect((await store.queueLocal(peer, text)).ok, isFalse);
          expect(direct.writes, oldWrites);
          await store.ensureLoaded(retry: true);
          expect(store.loadError, isNull);
          expect(store.canContact, isTrue);
          expect(store.thread(peer)?.draft, wasApplied ? '' : text);
          expect(store.thread(peer)?.messages.length, wasApplied ? 1 : 0);
          if (wasApplied) {
            final m = store.thread(peer)!.messages.single;
            expect(m.text, text);
            expect(m.state, DirectMessageState.localPending);
          } else {
            expect((await store.queueLocal(peer, text)).ok, isTrue);
            expect(
              store.thread(peer)!.messages.single.state,
              DirectMessageState.localPending,
            );
          }
          expect(direct.records.keys, [
            account,
          ], reason: 'no other local account touched');
        }
      },
    );
  }

  if (!baseline) {
    test(
      'reset queued before unknown native commit does not clear newer uncertain data; confirmed recovery reset still works',
      () async {
        final store = ForumStore(channel: _local);
        addTearDown(store.dispose);
        await store.load();
        final gate = disk.nextGate = Completer<void>();
        disk.nextEntered = Completer<void>();
        disk.uncertainNext = true;
        disk.applyUncertain = true;
        final pending = store.publishPost('真正可能已保存的记录', board: '本班级');
        await disk.nextEntered!.future;
        final reset = store.resetLocal();
        gate.complete();
        expect(await pending, isFalse);
        expect(await reset, isFalse);
        expect(disk.saves, 1);
        expect(disk.mine.single['body'], '真正可能已保存的记录');
        expect(store.loadError, contains('读取'));
        await store.load();
        expect(store.loadError, isNull);
        expect(store.posts.where((p) => p.body == '真正可能已保存的记录'), hasLength(1));
        // Represents a new explicit confirmation after the reader sees the
        // actual recovered data. The original destructive API remains intact.
        expect(await store.resetLocal(), isTrue);
        expect(disk.mine, isEmpty);
      },
    );

    test(
      'unknown private attachment write racing account invalidation retains actual owned bytes and no cross-account capability',
      () async {
        const old = 'synthetic-owner',
            other = 'synthetic-other',
            peer = 'synthetic-peer';
        DirectMessageStore make(String account) => DirectMessageStore(
          account: account,
          peers: const [DirectPeer(peer, '测试联系人')],
          storage: const NativeDirectMessageStorage(channel: _direct),
          attachments: const PrivateAttachmentStorage(channel: _privateMedia),
          allowsContact: () => true,
        );
        final first = make(old);
        addTearDown(first.dispose);
        await first.ensureLoaded();
        expect((await first.requestContact(peer)).ok, isTrue);
        final progress = AttachmentImportController();
        addTearDown(progress.dispose);
        final gate = direct.writeGate = Completer<void>();
        direct.writeEntered = Completer<void>();
        direct.uncertainNext = true;
        direct.applyUncertain = true;
        final pending = first.pickAttachment(
          peer,
          AttachmentKind.file,
          progress,
        );
        await direct.writeEntered!.future;
        first.invalidateSession();
        gate.complete();
        final result = await pending;
        expect(result!.ok, isFalse);
        expect(result.commitUncertain, isTrue);
        expect(first.thread(peer), isNull);
        expect(
          direct.discards,
          isEmpty,
          reason: 'the native record may already own this exact file',
        );
        final next = make(other);
        addTearDown(next.dispose);
        await next.ensureLoaded();
        expect(next.thread(peer)?.draftAttachment, isNull);
        expect(direct.records.keys, [old]);
        final recovered = make(old);
        addTearDown(recovered.dispose);
        await recovered.ensureLoaded();
        expect(recovered.loadError, isNull);
        expect(
          recovered.thread(peer)?.draftAttachment?.id,
          _DirectDisk.selectedId,
        );
        expect(direct.prunes[old], [_DirectDisk.selectedId]);
        expect(direct.prunes[other], isEmpty);
        expect(direct.discards, isEmpty);
      },
    );
  }
}

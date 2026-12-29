import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';

class _Disk implements DirectMessageStorage {
  final records = <String, String>{};
  Completer<void>? gate, started;
  @override
  Future<String?> read(String account) async => records[account];
  @override
  Future<void> write(String account, String json) async {
    if (gate != null) {
      final wait = gate!;
      gate = null;
      started?.complete();
      await wait.future;
    }
    records[account] = json;
  }
}

class _PrivateFiles extends PrivateAttachmentStorage {
  final pending = <Completer<PrivateAttachment?>>[];
  final discarded = <String>[];
  @override
  Future<PrivateAttachment?> pick(
    String account,
    AttachmentKind kind,
    AttachmentImportController progress,
  ) {
    final p = Completer<PrivateAttachment?>();
    pending.add(p);
    return p.future;
  }

  @override
  Future<void> prune(String account, Iterable<String> keep) async {}
  @override
  Future<void> discard(String account, String id) async {
    discarded.add('$account/$id');
  }
}

final document = PrivateAttachment.fromJson({
  'id': '11111111111111111111111111111111.bin',
  'kind': 'file',
  'name': '本机示例.txt',
  'mime': 'text/plain',
  'bytes': 25,
});
void main() {
  test(
    'native metadata types keep new exact photo extensions and legacy img, reject cross-scope paths and kind spoofing',
    () {
      for (final suffix in ['img', 'jpg', 'jpeg', 'png', 'gif', 'webp']) {
        expect(
          Post.validNewPhotoPath(
            '/data/user/0/app/files/forum_media/photo12.$suffix',
          ),
          isTrue,
        );
        final a = PrivateAttachment.fromJson({
          'id': '11111111111111111111111111111111.$suffix',
          'kind': 'photo',
          'name': '图',
          'mime': 'image/jpeg',
          'bytes': 25,
        });
        expect(a.kind, AttachmentKind.photo);
      }
      expect(
        Post.validNewPhotoPath(
          '/data/user/0/app/no_backup/direct_attachments/x/photo12.jpg',
        ),
        isFalse,
      );
      expect(
        () => ForumFileAttachment.fromJson({
          'path': '/data/user/0/app/no_backup/direct_attachments/x/file12.bin',
          'name': 'x',
          'mime': 'text/plain',
          'bytes': 25,
        }),
        throwsFormatException,
      );
      expect(
        () =>
            PrivateAttachment.fromJson({...document.toJson(), 'kind': 'photo'}),
        throwsFormatException,
      );
      expect(
        () => PrivateAttachment.fromJson({
          ...document.toJson(),
          'id': '../11111111111111111111111111111111.bin',
        }),
        throwsFormatException,
      );
      expect(
        () => PrivateAttachment.fromJson({
          ...document.toJson(),
          'name': 'bad/path',
        }),
        throwsFormatException,
      );
    },
  );
  test(
    'real private restriction arriving while reading selected file discards candidate, preserves old draft and never queues',
    () async {
      final disk = _Disk(),
          files = _PrivateFiles(),
          allowed = ValueNotifier(true),
          progress = AttachmentImportController();
      final s = DirectMessageStore(
        account: 'owner-a',
        peers: const [DirectPeer('peer-b', '示例')],
        storage: disk,
        attachments: files,
        allowsContact: () => allowed.value,
        restrictionChanges: allowed,
      );
      await s.ensureLoaded();
      await s.requestContact('peer-b');
      await s.saveDraft('peer-b', '原草稿');
      final picking = s.pickAttachment('peer-b', AttachmentKind.file, progress);
      allowed.value = false;
      files.pending.single.complete(document);
      final result = (await picking)!;
      expect(result.ok, isFalse);
      expect(s.thread('peer-b')!.draft, '原草稿');
      expect(s.thread('peer-b')!.draftAttachment, isNull);
      expect(s.thread('peer-b')!.messages, isEmpty);
      expect(files.discarded, ['owner-a/${document.id}']);
      s.dispose();
      allowed.dispose();
      progress.dispose();
    },
  );
  test(
    'private restriction arriving while actual attachment JSON commit is waiting rolls back previous draft and deletes only candidate',
    () async {
      final disk = _Disk(),
          files = _PrivateFiles(),
          allowed = ValueNotifier(true),
          progress = AttachmentImportController();
      final s = DirectMessageStore(
        account: 'owner-a',
        peers: const [DirectPeer('peer-b', '示例')],
        storage: disk,
        attachments: files,
        allowsContact: () => allowed.value,
        restrictionChanges: allowed,
      );
      await s.ensureLoaded();
      await s.requestContact('peer-b');
      await s.saveDraft('peer-b', '原草稿');
      disk.gate = Completer<void>();
      disk.started = Completer<void>();
      final gate = disk.gate!;
      final picking = s.pickAttachment('peer-b', AttachmentKind.file, progress);
      files.pending.single.complete(document);
      await disk.started!.future;
      allowed.value = false;
      gate.complete();
      final result = (await picking)!;
      expect(result.ok, isFalse);
      expect(s.thread('peer-b')!.draft, '原草稿');
      expect(s.thread('peer-b')!.draftAttachment, isNull);
      expect(disk.records['owner-a'], isNot(contains(document.id)));
      expect(files.discarded, ['owner-a/${document.id}']);
      s.dispose();
      allowed.dispose();
      progress.dispose();
    },
  );
}

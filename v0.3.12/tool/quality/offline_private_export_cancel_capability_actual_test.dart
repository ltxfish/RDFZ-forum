import 'dart:async';
// Tests the actual 0.3.12 offline route and real image bytes, not a screen mock.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/direct_messages/direct_message_pages.dart';
import 'package:tweaxy/direct_messages/direct_message_store.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

class _Disk implements DirectMessageStorage {
  _Disk(this.file);
  final File file;
  @override
  Future<String?> read(String account) async =>
      file.existsSync() ? file.readAsStringSync() : null;
  @override
  Future<void> write(String account, String json) async {
    final temp = File('${file.path}.next');
    temp.writeAsStringSync(json, flush: true);
    temp.renameSync(file.path);
  }
}

class _PrivateFiles extends PrivateAttachmentStorage {
  _PrivateFiles(this.pathValue, this.photo, this.owner);
  final String pathValue, owner;
  final PrivateAttachment photo;
  int resolutions = 0;
  Set<String> lastKeep = {};
  @override
  Future<PrivateAttachment?> pick(
    String account,
    AttachmentKind kind,
    AttachmentImportController progress,
  ) async {
    expect(account, owner);
    expect(kind, AttachmentKind.file);
    return photo;
  }

  @override
  Future<String?> path(String account, String id) async {
    resolutions++;
    return account == owner && id == photo.id ? pathValue : null;
  }

  @override
  Future<void> prune(String account, Iterable<String> keep) async {
    expect(account, owner);
    lastKeep = keep.toSet();
  }
}

void main() {
  const channel = MethodChannel('offline.export.cancel.capability');
  final baseline = Platform.environment['RDFZ_PRIVATE_CANCEL_BASELINE'] == '1';
  testWidgets(
    'actual saved offline private document export observes committed cancellation, no stale native copy',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final forum = ForumStore(channel: channel);
      await forum.load();
      final folder = Directory.systemTemp.createTempSync(
        'offline-private-document',
      );
      addTearDown(() => folder.deleteSync(recursive: true));
      const id = 'f0123456789abcdef0123456789abcde.bin';
      final dir = Directory('${folder.path}/direct_attachments/owner')
        ..createSync(recursive: true);
      final path = '${dir.path}/$id';
      final copied = File(path)
        ..writeAsStringSync(
          'Original isolated document fixture. No external file is written.',
        );
      final photo = PrivateAttachment.fromJson({
        'id': id,
        'kind': 'file',
        'name': '纯文本文件.txt',
        'mime': 'text/plain',
        'bytes': copied.lengthSync(),
      });
      final disk = _Disk(File('${folder.path}/record.json'));
      final files = _PrivateFiles(path, photo, forum.campusSession.memberId);
      final seed = DirectMessageStore(
        account: forum.campusSession.memberId,
        peers: const [DirectPeer('orbit', '示例')],
        storage: disk,
        attachments: files,
        allowsContact: () => true,
      );
      final progress = AttachmentImportController();
      await seed.ensureLoaded();
      expect((await seed.requestContact('orbit')).ok, true);
      expect(
        (await seed.pickAttachment('orbit', AttachmentKind.file, progress))!.ok,
        true,
      );
      expect((await seed.queueLocal('orbit', '文档附件')).ok, true);
      expect(
        seed.thread('orbit')!.messages.single.state,
        DirectMessageState.localPending,
      );
      seed.dispose();
      progress.dispose();
      final root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: ForumScope(
            store: forum,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildXTheme(brightness: Brightness.light),
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => DirectMessages.open(
                      context,
                      peerId: 'orbit',
                      storage: disk,
                      attachments: files,
                    ),
                    child: const Text('私聊入口'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('私聊入口'));
      await qaSettle(t);
      final page = find.byType(DirectThreadPage);
      expect(page, findsOneWidget);
      final store = t.widget<DirectThreadPage>(page).store;
      const native = MethodChannel('campus.local');
      final pending = Completer<Object?>();
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(native, (call) async {
        calls.add(call);
        if (call.method == 'exportAttachment') {
          // Isolated host: no external URI or real file copy. Wait like the
          // system picker until canceled; record the actual production call.
          return pending.future;
        }
        if (call.method == 'cancelAttachmentImport') {
          // The real native chooser cannot always be dismissed immediately.
          // Acknowledge the abort but retain the original simulated Future
          // until its late result. No external bytes are written by this host.
          return true;
        }
        return null;
      });
      addTearDown(() {
        if (!pending.isCompleted) pending.complete(null);
        messenger.setMockMethodCallHandler(native, null);
      });
      final message = store.thread('orbit')!.messages.single;
      expect(message.attachment!.id, photo.id);
      final original = copied.readAsStringSync();
      await t.tap(find.byTooltip('另存文件').hitTestable());
      await qaSettle(t);
      expect(find.text('另存文件副本'), findsOneWidget);
      final save = find.text('选择保存位置');
      expect(save.hitTestable(), findsOneWidget);
      await advancedShot(t, root, name: 'cancel-export-000-authorized-sheet');
      await t.tap(save.hitTestable());
      await t.pump(Duration.zero);
      expect(calls.where((c) => c.method == 'exportAttachment'), hasLength(1));
      final request =
          calls.firstWhere((c) => c.method == 'exportAttachment').arguments
              as Map;
      expect(request['account'], store.account);
      expect(request['id'], photo.id);
      expect(request['path'], isNull);
      expect(pending.isCompleted, false);
      await advancedShot(
        t,
        root,
        name: 'cancel-export-001-real-native-pending',
      );

      // Actual durable command from the same private store, while the
      // document's real export operation is waiting for user selection.
      expect((await store.cancelLocal('orbit', message.id)).ok, true);
      final current = store.thread('orbit')!.messages.single;
      expect(current.id, message.id);
      expect(current.state, DirectMessageState.cancelledLocally);
      expect(current.attachment!.id, photo.id);
      expect(store.hasAttachment(photo), true);
      expect(await store.resolveAttachment(photo), path);
      expect(copied.readAsStringSync(), original);
      expect(files.lastKeep, contains(photo.id));
      await t.idle();
      await t.pump(Duration.zero);
      final aborted = calls
          .where((c) => c.method == 'cancelAttachmentImport')
          .length;
      debugPrint(
        'PRIVATE EXPORT CANCEL actualAbort=$aborted pending=${!pending.isCompleted} '
        'oldSheet=${find.text('另存文件副本').evaluate().length} retained=${store.hasAttachment(photo)}',
      );
      await advancedShot(t, root, name: 'cancel-export-002-first-frame');
      if (baseline) {
        expect(aborted, 0);
        expect(pending.isCompleted, false);
        expect(find.text('另存文件副本'), findsOneWidget);
        pending.complete(
          null,
        ); // the isolated picker user cancels; no external bytes.
        await qaSettle(t);
        expect(
          save.hitTestable(),
          findsOneWidget,
          reason:
              'same already-canceled record still offers an invalid export command',
        );
        // A real second user tap executes the old command despite the
        // record being canceled. The isolated host returns null again:
        // no external URI is granted or written.
        await t.tap(save.hitTestable());
        await qaSettle(t);
        expect(
          calls.where((c) => c.method == 'exportAttachment'),
          hasLength(2),
        );
        debugPrint(
          'PRIVATE EXPORT CANCEL old stale second actual native call=2',
        );
      } else {
        expect(aborted, 1);
        expect(
          pending.isCompleted,
          false,
          reason: 'native chooser may still have a late result',
        );
        expect(find.text('当前已无法访问这个附件。'), findsOneWidget);
        expect(save, findsNothing);
        expect(find.text('副本已写入所选位置'), findsNothing);
        // Simulated platform completion arrives after the real abort. The
        // revoked UI must never revive an export command or claim success.
        pending.complete(true);
        await qaSettle(t);
        expect(find.text('当前已无法访问这个附件。'), findsOneWidget);
        expect(save, findsNothing);
        expect(find.text('副本已写入所选位置'), findsNothing);
      }
      expect(
        calls.where((c) => c.method == 'exportAttachment'),
        hasLength(baseline ? 2 : 1),
      );
      // Real modal barrier: this point stays above either actual bottom sheet.
      await t.tapAt(const Offset(16, 100));
      await qaSettle(t);
      expect(page, findsOneWidget);
      expect(find.text('纯文本文件.txt'), findsOneWidget);
      expect(find.textContaining('已取消'), findsOneWidget);
      expect(find.byTooltip('另存文件'), findsNothing);
      expect(store.hasAttachment(photo), true);
      expect(await store.resolveAttachment(photo), path);
      expect(copied.readAsStringSync(), original);
      expect(files.lastKeep, contains(photo.id));
      await advancedShot(t, root, name: 'cancel-export-003-history-preserved');
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      forum.dispose();
      expect(t.takeException(), isNull);
    },
  );
}

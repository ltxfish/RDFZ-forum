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
import 'package:tweaxy/media/media_hero.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/x_image_viewer.dart';
import 'advanced_test_support.dart';

final _viewer = find.byType(XImageViewer);
final _pixels = find.descendant(
  of: _viewer,
  matching: find.byWidgetPredicate((w) => w is RawImage && w.image != null),
);
Future<void> _photoReady(WidgetTester t) async {
  for (var i = 0; i < 16 && _pixels.evaluate().isEmpty; i++) {
    await t.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await t.pump(const Duration(milliseconds: 16));
  }
  expect(_pixels, findsWidgets);
  expect(t.takeException(), isNull);
}

class _Disk implements DirectMessageStorage {
  _Disk(this.file);
  final File file;
  bool failNext = false;
  @override
  Future<String?> read(String account) async =>
      file.existsSync() ? file.readAsStringSync() : null;
  @override
  Future<void> write(String account, String json) async {
    if (failNext) {
      failNext = false;
      throw const FileSystemException('isolated real write failure');
    }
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
    expect(kind, AttachmentKind.photo);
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
  const channel = MethodChannel('offline.photo.cancel.capability');
  final baseline = Platform.environment['RDFZ_PRIVATE_CANCEL_BASELINE'] == '1';
  testWidgets(
    'actual saved offline private photo current viewer observes real message cancel capability without deleting local history',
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
        'offline-private-photo',
      );
      addTearDown(() => folder.deleteSync(recursive: true));
      const id = 'f0123456789abcdef0123456789abcde.jpg';
      final dir = Directory('${folder.path}/direct_attachments/owner')
        ..createSync(recursive: true);
      final path = '${dir.path}/$id';
      final copied = File('assets/campus.jpg').copySync(path);
      final photo = PrivateAttachment.fromJson({
        'id': id,
        'kind': 'photo',
        'name': '校园照片.jpg',
        'mime': 'image/jpeg',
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
        (await seed.pickAttachment(
          'orbit',
          AttachmentKind.photo,
          progress,
        ))!.ok,
        true,
      );
      expect((await seed.queueLocal('orbit', '校园照片')).ok, true);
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
      final anchor = find
          .descendant(of: page, matching: find.byType(MediaPhotoAnchor))
          .hitTestable();
      expect(anchor, findsOneWidget);
      // A new private FileImage cache key can need multiple real I/O
      // turns. Waiting on precacheImage from a runAsync closure may deadlock
      // the fake test frame clock. Require actual decoded pixels with a
      // bounded series of real waits and Flutter frames instead.
      final previewPixels = find.descendant(
        of: anchor,
        matching: find.byWidgetPredicate(
          (w) => w is RawImage && w.image != null,
        ),
      );
      for (var i = 0; i < 24 && previewPixels.evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(previewPixels, findsOneWidget);
      await qaSettle(t);
      final original = t.getRect(anchor);
      final message = store.thread('orbit')!.messages.single;
      final originalBytes = copied.lengthSync();
      expect(message.attachment!.id, photo.id);
      await advancedShot(t, root, name: 'cancel-photo-000-message');
      await t.tap(anchor);
      await qaSettle(t);
      await _photoReady(t);
      final access = t.widget<XImageViewer>(_viewer).access!;
      final route = ModalRoute.of(t.element(_viewer))!;
      expect(access.value, true);
      expect(route.isCurrent, true);
      expect(t.widget<XImageViewer>(_viewer).actions, isNull);
      await advancedShot(t, root, name: 'cancel-photo-001-viewer-authorized');
      // A failed durable cancellation is not a committed new state. Keep the
      // existing truthful record/read capability, then retry the actual write.
      disk.failNext = true;
      final failedCancel = await store.cancelLocal('orbit', message.id);
      expect(failedCancel.ok, false);
      expect(
        store.thread('orbit')!.messages.single.state,
        DirectMessageState.localPending,
      );
      await t.idle();
      await t.pump(Duration.zero);
      expect(access.value, true);
      expect(route.isCurrent, true);
      expect(_pixels, findsWidgets);
      expect(
        (await disk.read(store.account))!,
        contains('"state":"localPending"'),
      );
      await advancedShot(t, root, name: 'cancel-photo-001b-real-write-failed');

      // Exact real store mutation normally called by the visible message's
      // cancel action. Invoke the actual durable operation while the genuine
      // viewer is current, modeling an account-local state change during
      // deep browsing; no boolean mock, record deletion or fake session end.
      final canceled = await store.cancelLocal('orbit', message.id);
      expect(canceled.ok, true);
      final recorded = store.thread('orbit')!.messages.single;
      expect(recorded.id, message.id);
      expect(recorded.state, DirectMessageState.cancelledLocally);
      expect(recorded.attachment!.id, photo.id);
      expect(
        store.hasAttachment(photo),
        true,
        reason: 'the account still owns its retained local history attachment',
      );
      expect(await store.resolveAttachment(photo), path);
      expect(copied.lengthSync(), originalBytes);
      expect(files.lastKeep, contains(photo.id));
      expect(
        (await disk.read(store.account))!,
        contains('"state":"cancelledLocally"'),
      );
      await t.idle();
      await t.pump(Duration.zero);
      final stillCurrent = route.isCurrent;
      final visible = _pixels.evaluate().length;
      debugPrint(
        'PRIVATE PHOTO CANCEL actualAccess=${access.value} '
        'routeCurrent=$stillCurrent livePixels=$visible historicalOwned=${store.hasAttachment(photo)} '
        'record=${recorded.state} originalAnchor=$original',
      );
      final first = await advancedShot(
        t,
        root,
        name: 'cancel-photo-002-first-frame',
      );
      if (baseline) {
        expect(
          access.value,
          true,
          reason: 'probe existing retained-file-only viewer gate',
        );
        expect(stillCurrent, true);
        expect(visible, greaterThan(0));
        expect(find.byKey(const Key('media-revoked-black')), findsNothing);
        await t.tap(find.byTooltip('关闭').hitTestable());
      } else {
        expect(
          access.value,
          false,
          reason:
              'committed cancellation removes this exact saved-message fullscreen capability',
        );
        expect(_pixels, findsNothing);
        expect(find.byKey(const Key('media-revoked-black')), findsOneWidget);
        expect(first.at(const Offset(198, 440)), Colors.black);
      }
      await qaSettle(t);
      expect(_viewer, findsNothing);
      expect(page, findsOneWidget);
      expect(find.textContaining('已取消'), findsOneWidget);
      expect(find.text('校园照片.jpg'), findsOneWidget);
      expect(
        find.byType(MediaPhotoAnchor),
        findsNothing,
        reason: 'canceled history itself cannot reopen a full viewer',
      );
      final historyBubble = find.byKey(
        ValueKey('direct-bubble-body-${message.id}'),
      );
      expect(historyBubble, findsOneWidget);
      final history = find.descendant(
        of: historyBubble,
        matching: find.byWidgetPredicate(
          (w) => w is RawImage && w.image != null,
        ),
      );
      for (var i = 0; i < 24 && history.evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(
        history,
        findsOneWidget,
        reason: 'the user retains their actual local history photo thumbnail',
      );
      expect(store.hasAttachment(photo), true);
      expect(await store.resolveAttachment(photo), path);
      expect(files.resolutions, greaterThanOrEqualTo(1));
      await advancedShot(t, root, name: 'cancel-photo-003-history-preserved');
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      forum.dispose();
      expect(t.takeException(), isNull);
    },
  );
}

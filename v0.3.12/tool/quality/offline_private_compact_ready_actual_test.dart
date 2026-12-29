// Actual compact private history/draft photo readiness from real 0.3.12
// DirectMessages.open, real isolated files and actual Flutter Image decoding.
// Path gates model a delayed authorized local resolution; no remote or native
// Android performance claim, no fake decoded pixels.
import 'dart:async';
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
import 'package:tweaxy/media/bounded_image.dart';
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
    final next = File('${file.path}.next');
    next.writeAsStringSync(json, flush: true);
    next.renameSync(file.path);
  }
}

class _Files extends PrivateAttachmentStorage {
  _Files(this.owner, this.items, this.paths);
  final String owner;
  final List<PrivateAttachment> items;
  final Map<String, String> paths;
  final Map<String, Completer<void>> gates = {};
  final List<String> discarded = [];
  final Set<String> requestedPaths = {};
  int picks = 0;
  @override
  Future<PrivateAttachment?> pick(
    String account,
    AttachmentKind kind,
    AttachmentImportController progress,
  ) async {
    expect(account, owner);
    expect(kind, AttachmentKind.photo);
    return items[picks++];
  }

  @override
  Future<String?> path(String account, String id) async {
    if (account != owner || !paths.containsKey(id)) return null;
    requestedPaths.add(id);
    await gates[id]?.future;
    return paths[id];
  }

  @override
  Future<void> prune(String account, Iterable<String> keep) async {
    expect(account, owner);
  }

  @override
  Future<void> discard(String account, String id) async {
    expect(account, owner);
    final path = paths[id];
    if (path == null) return;
    discarded.add(id);
    if (File(path).existsSync()) File(path).deleteSync();
  }
}

void main() {
  testWidgets(
    'actual compact canceled-history and selected private draft show first decoded photo without delaying real readiness',
    (t) async {
      final before = Platform.environment['RDFZ_COMPACT_READY_BEFORE'] == '1';
      advancedViewport(t, narrow: true);
      await advancedCjk(t);
      const channel = MethodChannel('offline.private.compact.ready');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final forum = ForumStore(channel: channel);
      await forum.load();
      final folder = Directory.systemTemp.createTempSync('compact-photo-ready');
      addTearDown(() => folder.deleteSync(recursive: true));
      final filesDir = Directory('${folder.path}/direct_attachments/owner')
        ..createSync(recursive: true);
      final photos = <PrivateAttachment>[];
      final paths = <String, String>{};
      for (final record in [
        (id: 'a0123456789abcdef0123456789abcde.jpg', name: '历史照片.jpg'),
        (id: 'b0123456789abcdef0123456789abcde.jpg', name: '待保存照片.jpg'),
      ]) {
        final path = '${filesDir.path}/${record.id}';
        final file = File('assets/campus.jpg').copySync(path);
        paths[record.id] = path;
        photos.add(
          PrivateAttachment.fromJson({
            'id': record.id,
            'kind': 'photo',
            'name': record.name,
            'mime': 'image/jpeg',
            'bytes': file.lengthSync(),
          }),
        );
      }
      final history = photos[0], draft = photos[1];
      final files = _Files(forum.campusSession.memberId, photos, paths);
      for (final photo in photos) {
        files.gates[photo.id] = Completer<void>();
      }
      final disk = _Disk(File('${folder.path}/record.json'));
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
      expect((await seed.queueLocal('orbit', '照片记录')).ok, true);
      final message = seed.thread('orbit')!.messages.single;
      expect((await seed.cancelLocal('orbit', message.id)).ok, true);
      seed.dispose();
      progress.dispose();
      final root = GlobalKey();
      try {
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumScope(
              store: forum,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: buildXTheme(brightness: Brightness.dark),
                home: Scaffold(
                  body: Builder(
                    builder: (context) => TextButton(
                      onPressed: () => DirectMessages.open(
                        context,
                        peerId: 'orbit',
                        storage: disk,
                        attachments: files,
                      ),
                      child: const Text('打开真实私聊'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('打开真实私聊'));
        await qaSettle(t);
        final page = find.byType(DirectThreadPage);
        expect(page, findsOneWidget);
        final store = t.widget<DirectThreadPage>(page).store;
        final historyBubble = find.byKey(
          ValueKey('direct-bubble-body-${message.id}'),
        );
        expect(historyBubble, findsOneWidget);
        expect(find.text('历史照片.jpg'), findsOneWidget);
        expect(find.textContaining('已取消'), findsOneWidget);
        expect(store.hasAttachment(history), true);
        expect(files.requestedPaths, contains(history.id));

        Finder boundedFor(String path) => find.descendant(
          of: page,
          matching: find.byWidgetPredicate(
            (w) =>
                w is BoundedPhoto &&
                w.image is FileImage &&
                (w.image as FileImage).file.path == path,
          ),
        );
        Finder rawFor(Finder bounded) => find.descendant(
          of: bounded,
          matching: find.byWidgetPredicate(
            (w) => w is RawImage && w.image != null,
          ),
        );
        double ownAlpha(Finder bounded, Finder raw) {
          // Image-owned fades only: do not confuse a genuine outer attachment
          // insert or the page route with the optional decoded-pixel fade.
          final local = find
              .descendant(of: bounded, matching: find.byType(FadeTransition))
              .evaluate()
              .toSet();
          return find
              .ancestor(of: raw, matching: find.byType(FadeTransition))
              .evaluate()
              .where(local.contains)
              .fold<double>(
                1,
                (v, e) => v * (e.widget as FadeTransition).opacity.value,
              );
        }

        int vivid(AdvancedShot shot, Rect rect) {
          var count = 0;
          for (var y = rect.top + 7; y < rect.bottom - 7; y += 3) {
            for (var x = rect.left + 7; x < rect.right - 7; x += 3) {
              final c = shot.at(Offset(x, y));
              final values = [c.r, c.g, c.b]..sort();
              if (values.last - values.first > .18) count++;
            }
          }
          return count;
        }

        Future<void> verifyReady(PrivateAttachment photo, String label) async {
          final path = paths[photo.id]!;
          final bounded = boundedFor(path);
          final raw = rawFor(bounded);
          expect(files.requestedPaths, contains(photo.id));
          // The real path resolution is pending; no decoded pixels are
          // presented or falsely claimed by the fixture.
          expect(raw, findsNothing);
          await advancedShot(t, root, name: '$label-000-real-path-pending');
          files.gates[photo.id]!.complete();
          await t.idle();
          await t.pump(Duration.zero);
          for (int i = 0; i < 35 && raw.evaluate().isEmpty; i++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)),
            );
            await t.pump(const Duration(microseconds: 16667));
          }
          expect(raw, findsOneWidget, reason: 'real decoded local image');
          expect(bounded, findsOneWidget);
          final actual = t.widget<RawImage>(raw).image!;
          final firstRect = t.getRect(raw);
          expect(firstRect.width, closeTo(54, 1));
          expect(firstRect.height, closeTo(54, 1));
          final firstAlpha = ownAlpha(bounded, raw);
          final firstShot = await advancedShot(
            t,
            root,
            name: '$label-001-first-decoded',
          );
          final firstVivid = vivid(firstShot, firstRect);
          for (int i = 0; i < 10; i++) {
            await t.pump(const Duration(microseconds: 16667));
          }
          expect(t.widget<RawImage>(raw).image, same(actual));
          expectSameRect(firstRect, t.getRect(raw));
          final finalAlpha = ownAlpha(bounded, raw);
          final settled = await advancedShot(
            t,
            root,
            name: '$label-002-settled',
          );
          final settledVivid = vivid(settled, firstRect);
          debugPrint(
            'COMPACT_READY_ACTUAL $label firstOwnAlpha=$firstAlpha settledOwnAlpha=$finalAlpha '
            'firstVivid=$firstVivid settledVivid=$settledVivid rect=$firstRect',
          );
          expect(finalAlpha, closeTo(1, .015));
          expect(
            settledVivid,
            greaterThan(15),
            reason: 'actual visible decoded photo, not a blank widget',
          );
          if (before) {
            expect(
              firstAlpha,
              lessThan(.15),
              reason: 'baseline optional image-ready fade',
            );
            expect(firstVivid, lessThan(settledVivid * .25));
          } else {
            expect(firstAlpha, closeTo(1, .015));
            expect(firstVivid, greaterThanOrEqualTo(settledVivid * .80));
          }
        }

        await verifyReady(history, 'compact-history');
        expect(
          store.thread('orbit')!.messages.single.state,
          DirectMessageState.cancelledLocally,
        );
        expect(find.byTooltip('另存文件'), findsNothing);
        // Actual draft selection, not a direct view of a mock screenshot.
        await t.tap(find.byTooltip('添加本机附件').hitTestable());
        await qaSettle(t);
        await t.tap(find.text('选择图片').hitTestable());
        await qaSettle(t);
        expect(files.picks, 2);
        expect(store.thread('orbit')!.draftAttachment!.id, draft.id);
        expect(find.text('待保存照片.jpg'), findsOneWidget);
        expect(files.requestedPaths, contains(draft.id));
        await verifyReady(draft, 'compact-draft');

        expect(find.byTooltip('移除附件').hitTestable(), findsOneWidget);
        await t.tap(find.byTooltip('移除附件').hitTestable());
        await qaSettle(t);
        expect(store.thread('orbit')!.draftAttachment, isNull);
        expect(files.discarded, [draft.id]);
        expect(File(paths[draft.id]!).existsSync(), false);
        expect(File(paths[history.id]!).existsSync(), true);
        expect(store.hasAttachment(history), true);
        expect(find.text('历史照片.jpg'), findsOneWidget);
        await advancedShot(
          t,
          root,
          name: 'compact-003-real-remove-preserves-history',
        );
      } finally {
        for (final g in files.gates.values) {
          if (!g.isCompleted) g.complete();
        }
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        forum.dispose();
      }
    },
  );
}

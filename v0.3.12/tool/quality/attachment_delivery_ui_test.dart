import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/app/adapters.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/cd_common.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/campus_flow/publication_policy.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/media/attachment_feedback.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'advanced_test_support.dart';

/// Android chooser is not available inside flutter_tester. This concrete
/// method-channel host writes real selected bytes in isolated directories,
/// emits the exact new channel payload and waits for a real UI tap. Android
/// Intent/ContentResolver integration is compiled separately, NOT claimed
/// verified by this fixture.
class _Native {
  _Native(this.root);
  final Directory root;
  final channel = const MethodChannel('campus.local');
  final events = const MethodChannel('campus.attachments.progress');
  final calls = <MethodCall>[];
  Completer<Object?>? pending;
  String? requestId;
  String? kind;
  String? owner, exportSource;
  bool failSave = false;
  final privatePaths = <String, String>{};
  File get feed => File('${root.path}/feed.json');
  String get image => '${root.path}/forum_media/photo123.jpg';
  String get video => '${root.path}/forum_media/video123.mp4';
  String get document => '${root.path}/forum_media/file123.bin';
  static const id = '0123456789abcdef0123456789abcdef.bin';
  static const photoId = 'abcdef0123456789abcdef0123456789.jpg';
  Future<void> initialize() async {
    Directory('${root.path}/forum_media').createSync();
    await File('assets/campus.jpg').copy(image);
    final fixture = File('test/fixtures/v4_media/orbit.mp4');
    // Video path lifecycle is checked, decoding uses the independent real
    // FFmpeg-host media E2E rather than pretending a MethodChannel can decode.
    if (fixture.existsSync()) await fixture.copy(video);
    await File(document).writeAsString(
      'RDFZ attachment fixture — local document only',
      flush: true,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, handle);
  }

  Future<Object?> handle(MethodCall call) async {
    calls.add(call);
    switch (call.method) {
      case 'read':
        return feed.existsSync() ? feed.readAsStringSync() : '{}';
      case 'save':
        if (failSave) throw PlatformException(code: 'disk');
        final temp = File('${feed.path}.next');
        temp.writeAsStringSync(call.arguments as String, flush: true);
        temp.renameSync(feed.path);
        return null;
      case 'photo':
      case 'video':
      case 'file':
      case 'privateAttachment':
      case 'exportAttachment':
        final args = call.arguments as Map;
        requestId = args['requestId'] as String;
        kind = call.method;
        owner = args['account'] as String?;
        if (kind == 'exportAttachment')
          exportSource = owner == null
              ? args['path'] as String
              : privatePaths['$owner/${args['id']}'];
        pending = Completer<Object?>();
        return pending!.future;
      case 'cancelAttachmentImport':
        expect((call.arguments as Map)['requestId'], requestId);
        pending?.complete(null);
        return true;
      case 'discardPhoto':
        final path = call.arguments as String;
        if (File(path).existsSync()) File(path).deleteSync();
        return null;
      case 'prunePhotos':
        // Startup host keeps existing files unless deliberately imported;
        // assert actual durable keep-list explicitly in the test.
        return null;
      case 'privateAttachmentPath':
        final args = call.arguments as Map;
        return privatePaths['${args['account']}/${args['id']}'];
      case 'discardPrivateAttachment':
        final args = call.arguments as Map;
        final path = privatePaths.remove('${args['account']}/${args['id']}');
        if (path != null && File(path).existsSync()) File(path).deleteSync();
        return null;
      case 'prunePrivateAttachments':
        final args = call.arguments as Map;
        final a = args['account'], keep = (args['keep'] as List).cast<String>();
        for (final key in privatePaths.keys.toList()) {
          if (key.startsWith('$a/') &&
              !keep.contains(key.substring('$a/'.length))) {
            final path = privatePaths.remove(key)!;
            File(path).deleteSync();
          }
        }
        return null;
    }
    return null;
  }

  File exportResult() {
    final out = File('${root.path}/selected-output.txt');
    out.writeAsBytesSync(File(exportSource!).readAsBytesSync(), flush: true);
    pending!.complete(true);
    return out;
  }

  void videoResult() => pending!.complete(video);
  void photoResult() {
    pending!.complete(image);
  }

  Map<String, Object> get documentRecord => {
    'path': document,
    'name': '社团报名表.txt',
    'mime': 'text/plain',
    'bytes': File(document).lengthSync(),
  };
  void documentResult() => pending!.complete(documentRecord);
  void privateResult() {
    final account = owner!;
    final dir = Directory('${root.path}/direct_attachments/account-$account')
      ..createSync(recursive: true);
    final f = File('${dir.path}/$id')
      ..writeAsStringSync('private selected document');
    privatePaths['$account/$id'] = f.path;
    pending!.complete({
      'id': id,
      'kind': 'file',
      'name': '本机私聊文件.txt',
      'mime': 'text/plain',
      'bytes': f.lengthSync(),
    });
  }

  void privatePhotoResult() {
    final account = owner!;
    final dir = Directory('${root.path}/direct_attachments/account-$account')
      ..createSync(recursive: true);
    final path = '${dir.path}/$photoId';
    File('assets/campus.jpg').copySync(path);
    privatePaths['$account/$photoId'] = path;
    pending!.complete({
      'id': photoId,
      'kind': 'photo',
      'name': '本机校园照片.jpg',
      'mime': 'image/jpeg',
      'bytes': File(path).lengthSync(),
    });
  }

  Future<void> progress(
    WidgetTester t, {
    required int bytes,
    int? total,
    String phase = 'copying',
  }) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          events.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('progress', {
              'requestId': requestId,
              'phase': phase,
              'bytes': bytes,
              if (total != null) 'total': total,
            }),
          ),
          (_) {},
        );
    for (var i = 0; i < 4; i++) await t.pump(const Duration(milliseconds: 50));
  }

  void close() => TestDefaultBinaryMessengerBinding
      .instance
      .defaultBinaryMessenger
      .setMockMethodCallHandler(channel, null);
}

class _PrivateDisk implements DirectMessageStorage {
  _PrivateDisk(this.dir);
  final Directory dir;
  Completer<void>? writeGate;
  bool failNext = false;
  File _file(String owner) => File('${dir.path}/private-$owner.json');
  @override
  Future<String?> read(String account) async =>
      _file(account).existsSync() ? _file(account).readAsStringSync() : null;
  @override
  Future<void> write(String account, String json) async {
    final gate = writeGate;
    writeGate = null;
    if (gate != null) await gate.future;
    if (failNext) {
      failNext = false;
      throw StateError('local disk failure fixture');
    }
    final temp = File('${_file(account).path}.next')
      ..writeAsStringSync(json, flush: true);
    temp.renameSync(_file(account).path);
  }
}

Future<void> waitForPhoto(WidgetTester t) async {
  bool decoded() => t
      .widgetList<RawImage>(
        find.descendant(
          of: find.byType(BoundedPhoto),
          matching: find.byType(RawImage),
        ),
      )
      .any((r) => r.image != null && r.image!.width >= 200);
  for (var i = 0; i < 40 && !decoded(); i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await t.pump(const Duration(milliseconds: 20));
  }
  expect(
    decoded(),
    isTrue,
    reason:
        'actual selected photo has a decoded frame, not a blank placeholder',
  );
  await qaSettle(t);
}

void main() {
  testWidgets(
    'actual composer selection cancellation plus photo/document copy-progress, failed save retains both, class post durability and detail card',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final dir = await t.runAsync(
        () => Directory.systemTemp.createTemp('attachment-actual-entry'),
      );
      final n = _Native(dir!);
      await t.runAsync(n.initialize);
      addTearDown(() {
        n.close();
        dir.deleteSync(recursive: true);
      });
      final store = ForumStore(channel: n.channel);
      await store.load();
      final root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: ForumScope(
            store: store,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildXTheme(),
              navigatorObservers: [LocalReceiptNavigatorObserver()],
              home: Scaffold(
                body: Builder(
                  builder: (context) => Center(
                    child: TextButton(
                      onPressed: () => ComposeScreen.open(context),
                      child: const Text('发帖入口'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await qaSettle(t);
      await t.tap(find.text('发帖入口'));
      await qaSettle(t);
      final attachPhoto = find.byTooltip('添加图片').hitTestable();
      expect(t.getSize(attachPhoto), const Size(48, 48));
      await advancedShot(t, root, name: '00a-compose-tool-idle');
      final holdPhoto = await t.startGesture(t.getCenter(attachPhoto));
      await t.pump();
      await t.pump(const Duration(milliseconds: 150));
      await advancedShot(t, root, name: '00b-compose-tool-real-press');
      await holdPhoto.cancel();
      await qaSettle(t);
      expect(n.kind, isNull, reason: 'cancelled real press cannot open picker');
      await t.tap(attachPhoto);
      await t.pump();
      expect(n.kind, 'photo');
      await n.progress(t, bytes: 400, total: 1000);
      expect(find.text('正在读取附件'), findsOneWidget);
      final ring = find.descendant(
        of: find.byType(AttachmentImportStatus),
        matching: find.byType(CircularProgressIndicator),
      );
      expect(t.widget<CircularProgressIndicator>(ring).value, .4);
      await advancedShot(t, root, name: '01-real-compose-copy-progress');
      await t.tap(find.byTooltip('取消读取附件').hitTestable());
      await qaSettle(t);
      expect(find.byType(ForumFileCard), findsNothing);
      expect(find.text('正在读取附件'), findsNothing);
      await t.tap(find.byTooltip('添加图片').hitTestable());
      await t.pump();
      await n.progress(t, bytes: 500, total: 1000);
      n.photoResult();
      await qaSettle(t);
      expect(find.text('正在读取附件'), findsNothing);
      await t.tap(find.byTooltip('添加视频').hitTestable());
      await t.pump();
      expect(n.kind, 'video');
      n.videoResult();
      await qaSettle(t);
      expect(find.text('改为视频？'), findsOneWidget);
      await t.tap(find.text('保留原附件').hitTestable());
      await qaSettle(t);
      expect(File(n.image).existsSync(), isTrue);
      expect(File(n.video).existsSync(), isFalse);
      await waitForPhoto(t);
      await t.tap(find.byTooltip('添加文件').hitTestable());
      await t.pump();
      expect(n.kind, 'file');
      await n.progress(
        t,
        bytes: 20,
      ); // unknown provider SIZE: true indeterminate
      expect(t.widget<CircularProgressIndicator>(ring).value, isNull);
      n.documentResult();
      await qaSettle(t);
      expect(find.text('社团报名表.txt'), findsOneWidget);
      await waitForPhoto(t);
      await advancedShot(t, root, name: '02-real-compose-image-and-document');
      n.failSave = true;
      await t.tap(find.text('发布').hitTestable());
      await qaSettle(t);
      expect(find.byType(ComposeScreen), findsOneWidget);
      expect(find.text('社团报名表.txt'), findsOneWidget);
      expect(File(n.document).existsSync(), isTrue);
      await advancedShot(
        t,
        root,
        name: '03-real-local-save-failure-preserves-draft',
      );
      n.failSave = false;
      final retry = find
          .descendant(of: find.byType(CdPill), matching: find.text('重试'))
          .hitTestable();
      expect(retry, findsOneWidget);
      await t.tap(retry);
      await qaSettle(t);
      expect(find.byType(ComposeScreen), findsNothing);
      final post = store.posts.singleWhere((p) => p.files.isNotEmpty);
      expect(post.images, [n.image]);
      expect(post.files.single.name, '社团报名表.txt');
      expect(post.hasMedia, isTrue);
      expect(store.inSchool(post), isFalse);
      final reloaded = ForumStore(channel: n.channel);
      await reloaded.load();
      final restored = reloaded.postById(post.id)!;
      expect(restored.files.single.path, n.document);
      final kept =
          n.calls.where((c) => c.method == 'prunePhotos').last.arguments
              as List;
      expect(kept, containsAll([n.image, n.document]));
      expect(
        File(restored.files.single.path).readAsStringSync(),
        contains('local document'),
      );
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: ForumScope(
            store: reloaded,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildXTheme(),
              home: PostDetailScreen(postId: restored.id),
            ),
          ),
        ),
      );
      await qaSettle(t);
      expect(find.text('社团报名表.txt'), findsOneWidget);
      await waitForPhoto(t);
      await advancedShot(t, root, name: '04-real-post-detail-after-restart');
      await t.tap(find.byTooltip('另存文件').hitTestable());
      await qaSettle(t);
      await t.tap(find.text('选择保存位置').hitTestable());
      await t.pump();
      expect(n.kind, 'exportAttachment');
      expect(n.exportSource, n.document);
      await n.progress(t, bytes: 15, total: File(n.document).lengthSync());
      expect(find.text('正在另存副本'), findsOneWidget);
      final copy = n.exportResult();
      await qaSettle(t);
      expect(find.text('副本已写入所选位置'), findsOneWidget);
      expect(copy.readAsBytesSync(), File(n.document).readAsBytesSync());
      await t.tap(find.text('关闭').hitTestable());
      await qaSettle(t);
      await t.pumpWidget(
        ForumScope(
          store: reloaded,
          child: MaterialApp(
            theme: buildXTheme(),
            home: Scaffold(body: PostTile(data: toTile(reloaded, restored))),
          ),
        ),
      );
      await qaSettle(t);
      expect(find.text('社团报名表.txt'), findsOneWidget);
      expect(await reloaded.deletePost(restored), isTrue);
      expect(File(n.document).existsSync(), isFalse);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      reloaded.dispose();
      store.dispose();
    },
  );

  testWidgets(
    'actual private attachment selection creates durable file-only local pending message, reopen and clear account-only bytes',
    (t) async {
      advancedViewport(t, narrow: true);
      await advancedCjk(t);
      final dir = await t.runAsync(
        () => Directory.systemTemp.createTemp('private-attachment-entry'),
      );
      final n = _Native(dir!);
      await t.runAsync(n.initialize);
      addTearDown(() {
        n.close();
        dir.deleteSync(recursive: true);
      });
      final forum = ForumStore(channel: n.channel);
      await forum.load();
      final disk = _PrivateDisk(dir);
      final root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: ForumScope(
            store: forum,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildXTheme(brightness: Brightness.light),
              navigatorObservers: [LocalReceiptNavigatorObserver()],
              home: Scaffold(
                body: Builder(
                  builder: (context) => Center(
                    child: TextButton(
                      onPressed: () => DirectMessages.open(
                        context,
                        peerId: 'orbit',
                        storage: disk,
                        attachments: PrivateAttachmentStorage(
                          channel: n.channel,
                        ),
                      ),
                      child: const Text('实际私聊入口'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await qaSettle(t);
      await t.tap(find.text('实际私聊入口'));
      await qaSettle(t);
      await t.tap(find.text('记录请求').hitTestable());
      await qaSettle(t);
      final attachPrivate = find.byTooltip('添加本机附件').hitTestable();
      expect(t.getSize(attachPrivate), const Size(48, 48));
      await advancedShot(t, root, name: '04a-private-tool-idle');
      final holdPrivate = await t.startGesture(t.getCenter(attachPrivate));
      await t.pump();
      await t.pump(const Duration(milliseconds: 150));
      await advancedShot(t, root, name: '04b-private-tool-real-press');
      await holdPrivate.cancel();
      await qaSettle(t);
      await t.tap(attachPrivate);
      await qaSettle(t);
      await advancedShot(t, root, name: '04c-private-choice-paper');
      await t.tap(find.text('选择文件').hitTestable());
      await qaSettle(t);
      expect(n.kind, 'privateAttachment');
      expect(n.owner, forum.campusSession.memberId);
      await n.progress(t, bytes: 60, total: 100);
      expect(find.text('正在读取附件'), findsOneWidget);
      await advancedShot(t, root, name: '05-real-private-copy-progress');
      n.privateResult();
      await qaSettle(t);
      expect(find.text('本机私聊文件.txt'), findsOneWidget);
      final raw = await disk.read(forum.campusSession.memberId);
      expect(raw, contains('draftAttachment'));
      expect(raw, isNot(contains('/forum_media/')));
      await advancedShot(t, root, name: '06-real-private-local-draft');
      final center = find.byKey(const ValueKey('send-outcome-feedback'));
      final glyph = find.byKey(const ValueKey('send-outcome-glyph'));
      final hudLabel = find.byKey(const ValueKey('send-outcome-label'));
      final card = find.byKey(const ValueKey('send-outcome-card'));
      final content = find.byKey(const ValueKey('direct-feedback-content'));
      final editor = find.byKey(const ValueKey('direct-message-draft'));
      void expectLocalHud(String visible, String semanticPart) {
        expect(hudLabel, findsOneWidget);
        expect(card, findsOneWidget);
        expect(content, findsOneWidget);
        expect(editor, findsOneWidget);
        // The current shared DM outcome is a real horizontal glyph + label
        // card, positioned inside the actual message viewport (R9.4).
        // Preserve the centered feedback contract for the entire card, not
        // its left-hand glyph from an obsolete vertical composition.
        final c = t.getRect(card);
        final v = t.getRect(content);
        final g = t.getRect(glyph);
        final l = t.getRect(hudLabel);
        final e = t.getRect(editor);
        debugPrint(
          'ATTACHMENT HUD $visible card=$c content=$v glyph=$g label=$l editor=$e',
        );
        expect(c.center.dx, closeTo(160, 1));
        expect(c.center.dx, closeTo(v.center.dx, 1));
        bool containsRect(Rect outer, Rect inner) =>
            outer.inflate(.75).contains(inner.topLeft) &&
            outer.inflate(.75).contains(inner.bottomRight);
        expect(c.height, greaterThanOrEqualTo(30));
        expect(
          containsRect(v, c),
          isTrue,
          reason: 'the complete feedback belongs in the real message viewport',
        );
        expect(containsRect(c, g), isTrue);
        expect(containsRect(c, l), isTrue);
        expect(g.overlaps(l), isFalse);
        expect(c.bottom, lessThanOrEqualTo(e.top));
        expect(t.getRect(find.byType(AppBar)).overlaps(c), isFalse);
        expect(
          find.ancestor(
            of: card,
            matching: find.byWidgetPredicate(
              (w) => w is Opacity && w.alwaysIncludeSemantics && w.opacity == 0,
            ),
          ),
          findsNothing,
          reason: 'the actual tested viewport must show the complete card',
        );
        expect(t.widget<Text>(hudLabel).data, visible);
        expect(
          t.widget<SendOutcomeFeedback>(center).semanticLabel,
          contains(semanticPart),
        );
      }

      // Hold the actual private disk write: pending feedback must be central
      // during real Future, then failure must leave the selected file draft.
      final failGate = Completer<void>();
      disk.writeGate = failGate;
      disk.failNext = true;
      await t.tap(find.byTooltip('保存本机待连接消息（不会发送）').hitTestable());
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(
        t.widget<SendOutcomeFeedback>(center).phase,
        SendOutcomePhase.loading,
      );
      expectLocalHud('正在加载', '本机');
      await advancedShot(t, root, name: '06a-real-private-center-actual-wait');
      failGate.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 240));
      expect(
        t.widget<SendOutcomeFeedback>(center).phase,
        SendOutcomePhase.failure,
      );
      expect(find.text('本机私聊文件.txt'), findsOneWidget);
      expect(
        (await disk.read(forum.campusSession.memberId)),
        contains('draftAttachment'),
      );
      // Phase already reflected the actual failure above; wait only for the
      // genuine continuous-ring terminal stroke and short visible word.
      await t.pump(const Duration(milliseconds: 130));
      expectLocalHud('保存失败', '本机保存失败');
      await advancedShot(
        t,
        root,
        name: '06b-real-private-center-actual-failed',
      );
      final successGate = Completer<void>();
      disk.writeGate = successGate;
      await t.tap(find.byTooltip('保存本机待连接消息（不会发送）').hitTestable());
      await t.pump();
      await t.pump(const Duration(milliseconds: 180));
      expect(
        t.widget<SendOutcomeFeedback>(center).phase,
        SendOutcomePhase.loading,
      );
      expectLocalHud('正在加载', '本机');
      successGate.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 240));
      expect(
        t.widget<SendOutcomeFeedback>(center).phase,
        SendOutcomePhase.success,
      );
      await t.pump(const Duration(milliseconds: 130));
      expectLocalHud('保存成功', '尚未发送');
      await advancedShot(
        t,
        root,
        name: '06c-real-private-center-actual-success',
      );
      await qaSettle(t);
      expect(find.textContaining('待连接 · 未发送'), findsOneWidget);
      final records =
          jsonDecode((await disk.read(forum.campusSession.memberId))!) as Map;
      expect((records['threads'] as List).single['messages'], hasLength(1));
      expect((records['threads'] as List).single['draftAttachment'], isNull);
      expect(n.privatePaths, hasLength(1));
      expect(
        find.textContaining('本机保存失败，原记录及草稿未被覆盖'),
        findsNothing,
        reason: 'actual successful retry cleared only the stale error',
      );
      final saveFile = find.byTooltip('另存文件');
      expect(saveFile, findsOneWidget);
      final originalRect = t.getRect(saveFile);
      if (saveFile.hitTestable().evaluate().isEmpty) {
        // Narrow + 200%: a real list scroll is allowed if the file row were
        // not within its viewport. No waiting for center HUD expiry or
        // coordinate taps on disabled controls.
        await t.ensureVisible(saveFile);
        await t.pump();
      }
      debugPrint(
        'PRIVATE FILE EXPORT HIT: firstRect=$originalRect finalRect=${t.getRect(saveFile)} hit=${saveFile.hitTestable().evaluate().length}',
      );
      expect(
        center,
        findsOneWidget,
        reason: 'actual success terminal still present',
      );
      expect(
        t.widget<SendOutcomeFeedback>(center).phase,
        SendOutcomePhase.success,
      );
      expect(
        saveFile.hitTestable(),
        findsOneWidget,
        reason: 'center feedback is non-blocking',
      );
      await advancedShot(t, root, name: '07-real-private-unsent-file');
      await t.tap(saveFile.hitTestable());
      await qaSettle(t);
      expect(find.textContaining('可能由其他应用访问'), findsOneWidget);
      await t.tap(find.text('选择保存位置').hitTestable());
      await t.pump();
      expect(n.kind, 'exportAttachment');
      final args =
          n.calls.lastWhere((c) => c.method == 'exportAttachment').arguments
              as Map;
      expect(args['account'], forum.campusSession.memberId);
      expect(args['path'], isNull);
      expect(args['id'], _Native.id);
      await n.progress(t, bytes: 10, total: File(n.exportSource!).lengthSync());
      n.exportResult();
      await qaSettle(t);
      expect(find.text('副本已写入所选位置'), findsOneWidget);
      await t.tap(find.text('关闭').hitTestable());
      await qaSettle(t);
      await t.tap(find.byTooltip('添加本机附件').hitTestable());
      await qaSettle(t);
      await t.tap(find.text('选择图片').hitTestable());
      await qaSettle(t);
      expect(
        (n.calls.lastWhere((c) => c.method == 'privateAttachment').arguments
            as Map)['kind'],
        'photo',
      );
      n.privatePhotoResult();
      await qaSettle(t);
      await t.tap(find.byTooltip('保存本机待连接消息（不会发送）').hitTestable());
      await qaSettle(t);
      expect(find.text('本机校园照片.jpg'), findsOneWidget);
      await waitForPhoto(t);
      await advancedShot(t, root, name: '08-real-private-decoded-photo');
      expect(n.privatePaths, hasLength(2));
      // Actual back and reopen; saved bytes are resolved only under owner ID.
      await t.pageBack();
      await qaSettle(t);
      await t.tap(find.text('实际私聊入口'));
      await qaSettle(t);
      // Reopening a conversation anchors its newest message. With a real
      // second photo the older file is lazy/offscreen at 320dp+200% text;
      // assert both durable records, then actually scroll to the first row.
      final reopened =
          jsonDecode((await disk.read(forum.campusSession.memberId))!) as Map;
      final messages = (reopened['threads'] as List).single['messages'] as List;
      expect(messages, hasLength(2));
      expect(
        messages.map((m) => m['attachment']['name']),
        containsAll(['本机私聊文件.txt', '本机校园照片.jpg']),
      );
      expect(
        messages.map((m) => m['attachment']['id']),
        unorderedEquals([_Native.id, _Native.photoId]),
      );
      expect(messages.every((m) => m['state'] == 'localPending'), isTrue);
      expect(
        n.privatePaths.keys.every(
          (k) => k.startsWith('${forum.campusSession.memberId}/'),
        ),
        isTrue,
      );
      expect(n.privatePaths, hasLength(2));
      final oldFile = find.text('本机私聊文件.txt');
      if (oldFile.evaluate().isEmpty ||
          oldFile.hitTestable().evaluate().isEmpty) {
        final history = find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first;
        await t.scrollUntilVisible(
          oldFile,
          -100,
          scrollable: history,
          maxScrolls: 12,
        );
        await qaSettle(t);
      }
      expect(oldFile, findsOneWidget);
      final oldCard = find.ancestor(
        of: oldFile,
        matching: find.byType(ForumFileCard),
      );
      final oldSave = find.descendant(
        of: oldCard,
        matching: find.byTooltip('另存文件'),
      );
      expect(oldSave.hitTestable(), findsOneWidget);
      await advancedShot(t, root, name: '08b-real-private-reopened-old-file');
      await t.tap(find.byTooltip('本机联系设置').hitTestable());
      await qaSettle(t);
      await t.tap(find.text('清除本机记录').hitTestable());
      await qaSettle(t);
      await t.tap(find.text('清除').hitTestable());
      await qaSettle(t);
      expect(n.privatePaths, isEmpty);
      expect(forum.posts.every((p) => p.files.isEmpty), isTrue);
      expect(find.text('本机私聊文件.txt'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      forum.dispose();
    },
  );
  testWidgets(
    'live Scope account switch hides old text and photo first frame and discards only old unsaved bytes',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final dir = (await t.runAsync(
        () => Directory.systemTemp.createTemp('attachment-switch'),
      ))!;
      final n = _Native(dir);
      await t.runAsync(n.initialize);
      addTearDown(() {
        n.close();
        dir.deleteSync(recursive: true);
      });
      final old = ForumStore(channel: n.channel);
      await old.load();
      const otherChannel = MethodChannel('second-account.attachment-test');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        otherChannel,
        (call) async => call.method == 'read' ? '{}' : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(otherChannel, null));
      final other = ForumStore(
        channel: otherChannel,
        campusSession: const CampusSession(
          memberId: 'second-account',
          classId: 'other-class',
        ),
      );
      await other.load();
      final session = ValueNotifier(old), root = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: root,
          child: ValueListenableBuilder<ForumStore>(
            valueListenable: session,
            builder: (_, store, __) => ForumScope(
              store: store,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: buildXTheme(),
                home: Scaffold(
                  body: Builder(
                    builder: (c) => Center(
                      child: TextButton(
                        onPressed: () => ComposeScreen.open(c),
                        child: const Text('旧账号发帖入口'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await qaSettle(t);
      await t.tap(find.text('旧账号发帖入口'));
      await qaSettle(t);
      await t.enterText(find.byType(TextField), '旧账户未发布私密草稿');
      await qaSettle(t);
      await t.tap(find.byTooltip('添加图片').hitTestable());
      await t.pump();
      n.photoResult();
      await qaSettle(t);
      await waitForPhoto(t);
      expect(File(n.image).existsSync(), isTrue);
      session.value = other;
      await t.pump();
      expect(find.text('本机账户已切换，旧草稿已关闭。'), findsOneWidget);
      expect(find.text('旧账户未发布私密草稿'), findsNothing);
      expect(find.byType(BoundedPhoto), findsNothing);
      expect(find.text('发布'), findsNothing);
      await qaSettle(t);
      expect(File(n.image).existsSync(), isFalse);
      expect(
        other.posts.every((p) => p.images.every((x) => x != n.image)),
        isTrue,
      );
      await advancedShot(t, root, name: '09-real-account-switch-no-old-draft');
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      old.dispose();
      other.dispose();
      session.dispose();
    },
  );
}

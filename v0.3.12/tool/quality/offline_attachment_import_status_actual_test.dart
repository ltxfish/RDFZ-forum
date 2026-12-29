import 'dart:async';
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
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/direct_messages/direct_messages.dart';
import 'package:tweaxy/media/attachment_feedback.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/local_receipt.dart';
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
    bool settle = true,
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
    if (settle) {
      for (var i = 0; i < 4; i++)
        await t.pump(const Duration(milliseconds: 50));
    }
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

/// Real native-method/byte event and chooser result; no fabricated progress.
Future<void> probeCopyNotice(WidgetTester t, GlobalKey root, _Native n) async {
  final status = find.byType(AttachmentImportStatus);
  final oldText = find.descendant(of: status, matching: find.text('正在读取附件'));
  final oldCancel = find.descendant(
    of: status,
    matching: find.byTooltip('取消读取附件'),
  );
  final ring = find.descendant(
    of: status,
    matching: find.byType(CircularProgressIndicator),
  );
  final semantics = t.ensureSemantics();
  try {
    final controller = t.widget<AttachmentImportStatus>(status).controller;
    final before = Platform.environment['RDFZ_IMPORT_STATUS_BEFORE'] == '1';
    await n.progress(t, bytes: 500, total: 1000, settle: false);
    await t.idle();
    await t.pump(Duration.zero);
    expect(controller.phase, AttachmentImportPhase.copying);
    expect(t.widget<CircularProgressIndicator>(ring).value, .5);
    expect(oldText, findsOneWidget);
    expect(oldCancel, findsOneWidget);
    var initialOpacity = 1.0;
    t.element(oldText).visitAncestorElements((e) {
      if (e.widget is AttachmentImportStatus) return false;
      if (e.widget is FadeTransition)
        initialOpacity *= (e.widget as FadeTransition).opacity.value;
      if (e.widget is Opacity) initialOpacity *= (e.widget as Opacity).opacity;
      return true;
    });
    final initialActiveHeight = t.getRect(status).height;
    final initialActiveCancelHit = oldCancel
        .hitTestable()
        .evaluate()
        .isNotEmpty;
    await advancedShot(t, root, name: 'import-real-copy-000');
    for (int i = 0; i < 12; i++)
      await t.pump(const Duration(microseconds: 16667));
    final activeRect = t.getRect(status);
    expect(activeRect.height, greaterThan(30));
    await advancedShot(t, root, name: 'import-real-copy-steady');
    n.photoResult();
    await t.idle();
    expect(controller.canCancel, false);
    expect([
      AttachmentImportPhase.selected,
      AttachmentImportPhase.idle,
    ], contains(controller.phase));
    await t.pump(Duration.zero);
    final oldVisible = oldText.evaluate().isNotEmpty;
    final oldHittable = oldCancel.hitTestable().evaluate().isNotEmpty;
    final oldAccessible = find.bySemanticsLabel('取消读取附件').evaluate().isNotEmpty;
    await advancedShot(t, root, name: 'import-real-ack-000');
    final cancelsBefore = n.calls
        .where((v) => v.method == 'cancelAttachmentImport')
        .length;
    if (oldHittable) {
      // An obsolete visual command may steal an actual touch, but the current
      // controller must never cancel the already selected file or another job.
      await t.tap(oldCancel.hitTestable());
      await t.pump(Duration.zero);
      expect(
        n.calls.where((v) => v.method == 'cancelAttachmentImport').length,
        cancelsBefore,
      );
      expect(File(n.image).existsSync(), true);
    }
    final heights = <double>[t.getRect(status).height];
    var oldGone = -1;
    if (!oldVisible) oldGone = 0;
    for (int i = 1; i <= 12; i++) {
      await t.pump(const Duration(microseconds: 16667));
      heights.add(t.getRect(status).height);
      if (oldGone < 0 && oldText.evaluate().isEmpty) oldGone = i;
      if ([1, 3, 6, 9, 12].contains(i))
        await advancedShot(
          t,
          root,
          name: 'import-real-ack-${i.toString().padLeft(3, '0')}',
        );
    }
    debugPrint(
      'IMPORT_NOTICE_ACTUAL firstActiveOpacity=$initialOpacity activeHeight=$initialActiveHeight activeCancelHit=$initialActiveCancelHit ackPhase=${controller.phase} oldText=$oldVisible oldCancelHit=$oldHittable oldSemantics=$oldAccessible oldGone=$oldGone heights=$heights actualNativeCancelCallsAdded=${n.calls.where((v) => v.method == 'cancelAttachmentImport').length - cancelsBefore}',
    );
    if (before) {
      expect(
        initialOpacity < .99 || oldVisible || oldHittable || oldAccessible,
        true,
        reason: 'real old pending notice delay or obsolete command reproduced',
      );
    } else {
      expect(initialOpacity, greaterThanOrEqualTo(.99));
      expect(initialActiveHeight, greaterThan(30));
      expect(
        initialActiveCancelHit,
        true,
        reason: 'actual first copy control already reachable',
      );
      expect(oldVisible, false);
      expect(oldHittable, false);
      expect(oldAccessible, false);
      expect(oldGone, 0);
      expect(
        heights.first,
        greaterThan(0),
        reason: 'real geometry begins to collapse, no stale content',
      );
      expect(heights.last, closeTo(0, 1));
      expect(
        heights.skip(1).any((v) => v > 0 && v < heights.first),
        true,
        reason: 'real meaningful size recovery without old paint',
      );
      for (int i = 1; i < heights.length; i++)
        expect(heights[i], lessThanOrEqualTo(heights[i - 1] + 1));
    }
    expect(File(n.image).existsSync(), true);
  } finally {
    semantics.dispose();
  }
}

void main() {
  testWidgets(
    'actual attachment copy notice paints immediately and acknowledged result retires old command, original local save journey',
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
      await probeCopyNotice(t, root, n);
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
}

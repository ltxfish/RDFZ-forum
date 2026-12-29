// Private media axis based on actual peer-reviewed screenshots. No cropped or
// substituted user content: same original JPG and a synthetic portrait test.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
  }
}

void main() {
  for (final portrait in [false, true]) {
    testWidgets(
      'actual private ${portrait ? 'portrait at 320/200%' : 'landscape'} shares real image alignment and fullscreen aspect',
      (t) async {
        advancedViewport(t, narrow: portrait);
        await advancedCjk(t);
        const ch = MethodChannel('offline.private.align.actual');
        final m =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        m.setMockMethodCallHandler(
          ch,
          (call) async => call.method == 'read' ? '{}' : null,
        );
        addTearDown(() => m.setMockMethodCallHandler(ch, null));
        final forum = ForumStore(channel: ch);
        await forum.load();
        final directory = Directory.systemTemp.createTempSync(
          'private-photo-axis',
        );
        addTearDown(() => directory.deleteSync(recursive: true));
        final folder = Directory('${directory.path}/direct_attachments/owner')
          ..createSync(recursive: true);
        final id = portrait
            ? 'e0123456789abcdef0123456789abcde.png'
            : 'f0123456789abcdef0123456789abcde.jpg';
        final path = '${folder.path}/$id';
        if (!portrait) {
          File('assets/campus.jpg').copySync(path);
        } else {
          // Original simple geometric portrait for correct media geometry, not
          // a real user photo, no copied/reference artwork.
          await t.runAsync(() async {
            final recorder = ui.PictureRecorder();
            final canvas = Canvas(recorder);
            canvas.drawRect(
              const Rect.fromLTWH(0, 0, 144, 256),
              Paint()..color = const Color(0xff1c4f57),
            );
            canvas.drawCircle(
              const Offset(72, 75),
              35,
              Paint()..color = const Color(0xfff3d7a5),
            );
            canvas.drawRect(
              const Rect.fromLTWH(15, 164, 114, 78),
              Paint()..color = const Color(0xffd26d51),
            );
            final picture = recorder.endRecording();
            final image = await picture.toImage(144, 256);
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            File(path).writeAsBytesSync(
              png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
            );
            image.dispose();
            picture.dispose();
          });
        }
        final a = PrivateAttachment.fromJson({
          'id': id,
          'kind': 'photo',
          'name': portrait ? '纵向图片.png' : '校园照片.jpg',
          'mime': portrait ? 'image/png' : 'image/jpeg',
          'bytes': File(path).lengthSync(),
        });
        final disk = _Disk(File('${directory.path}/record.json'));
        final files = _PrivateFiles(path, a, forum.campusSession.memberId);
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
                  theme: buildXTheme(
                    brightness: portrait ? Brightness.dark : Brightness.light,
                  ),
                  debugShowCheckedModeBanner: false,
                  home: Scaffold(
                    body: Builder(
                      builder: (context) => TextButton(
                        onPressed: () => DirectMessages.open(
                          context,
                          peerId: 'orbit',
                          storage: disk,
                          attachments: files,
                        ),
                        child: const Text('打开私聊'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await t.tap(find.text('打开私聊'));
          await qaSettle(t);
          final page = find.byType(DirectThreadPage);
          final anchor = find
              .descendant(of: page, matching: find.byType(MediaPhotoAnchor))
              .hitTestable();
          expect(anchor, findsOneWidget);
          final raw = find.descendant(
            of: anchor,
            matching: find.byWidgetPredicate(
              (w) => w is RawImage && w.image != null,
            ),
          );
          for (int i = 0; i < 24 && raw.evaluate().isEmpty; i++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 30)),
            );
            await t.pump(const Duration(milliseconds: 16));
          }
          expect(raw, findsOneWidget);
          final before = Platform.environment['RDFZ_ALIGN_BEFORE'] == '1';
          Rect actualDrawn() {
            final w = t.widget<RawImage>(raw);
            final img = w.image!;
            final source = Size(img.width.toDouble(), img.height.toDouble());
            final target = t.getRect(raw);
            return w.alignment
                .resolve(Directionality.of(t.element(raw)))
                .inscribe(
                  applyBoxFit(BoxFit.contain, source, target.size).destination,
                  target,
                );
          }

          final firstDrawn = actualDrawn();
          final firstAnchor = t.getRect(anchor);
          if (before || portrait) {
            expect(firstDrawn.center.dx, closeTo(firstAnchor.center.dx, .6));
          } else {
            expect(
              firstDrawn.left,
              closeTo(firstAnchor.left, .6),
              reason:
                  'first actual decoded RawImage already aligns; no center-to-left flicker',
            );
          }
          await advancedShot(
            t,
            root,
            name: 'axis-${portrait ? 'portrait' : 'landscape'}-first-decoded',
          );
          await qaSettle(t);
          final initial = t.getRect(anchor);
          final initialElement = t.element(anchor);
          final image = t.widget<RawImage>(raw);
          final natural = Size(
            image.image!.width.toDouble(),
            image.image!.height.toDouble(),
          );
          final rawRect = t.getRect(raw),
              direction = Directionality.of(t.element(raw));
          final drawn = image.alignment
              .resolve(direction)
              .inscribe(
                applyBoxFit(BoxFit.contain, natural, rawRect.size).destination,
                rawRect,
              );
          expect(drawn.size.aspectRatio, closeTo(natural.aspectRatio, .002));
          if (before || portrait) {
            expect(drawn.center.dx, closeTo(initial.center.dx, .6));
            expect(drawn.left - initial.left, greaterThan(12));
          } else {
            expect(drawn.left, closeTo(initial.left, .6));
          }
          expectSameRect(
            firstDrawn,
            drawn,
            tolerance: .6,
            reason:
                'real first decoded geometry remains stable after visual settle',
          );
          final endpoint =
              t
                      .widget<Hero>(
                        find.descendant(
                          of: anchor,
                          matching: find.byType(Hero),
                        ),
                      )
                      .child
                  as MediaPhotoEndpoint;
          expect(endpoint.fit, BoxFit.contain);
          if (!before) {
            final dynamic adaptiveEndpoint = endpoint;
            expect(
              adaptiveEndpoint.alignment,
              portrait ? Alignment.center : Alignment.centerLeft,
            );
            final actualProvider = t
                .widget<Image>(
                  find.descendant(of: anchor, matching: find.byType(Image)),
                )
                .image;
            expect(
              actualProvider,
              endpoint.provider,
              reason:
                  'actual preview and Hero share the exact bounded cache key',
            );
            expectSameRect(
              t.getRect(raw),
              drawn,
              tolerance: .6,
              reason:
                  'real photo clip fits the visible content, not a larger letterbox',
            );
          }
          // A scoped observational diagnostic for the separate metadata
          // typography issue; it does not change the current axis verdict.
          final meta = find.descendant(
            of: page,
            matching: find.byWidgetPredicate(
              (w) => w is Text && (w.data?.contains('本机文件') ?? false),
            ),
          );
          expect(meta, findsOneWidget);
          final text = t.widget<Text>(meta).data!;
          final paragraph = t.renderObject<RenderParagraph>(meta);
          final start = text.indexOf('本机文件');
          final glyphRows = <int>{};
          final glyphBoxes = <String>[];
          for (var i = start; i < start + '本机文件'.length; i++) {
            for (final box in paragraph.getBoxesForSelection(
              TextSelection(baseOffset: i, extentOffset: i + 1),
            )) {
              glyphRows.add((box.top * 10).round());
              glyphBoxes.add(
                '${box.left},${box.top},${box.right},${box.bottom}',
              );
            }
          }
          debugPrint(
            'PRIVATE_META_ACTUAL portrait=$portrait text=$text '
            'labelRows=${glyphRows.length} boxes=$glyphBoxes',
          );
          if (Platform.environment['RDFZ_META_GROUP_STRICT'] == '1') {
            expect(
              glyphBoxes.length,
              4,
              reason: 'actual all four label glyphs',
            );
            expect(
              glyphRows.length,
              1,
              reason: 'one complete local-file phrase',
            );
          }
          await advancedShot(
            t,
            root,
            name: portrait
                ? 'axis-portrait-00-message'
                : 'axis-landscape-00-message',
          );
          await t.tap(anchor);
          await t.pump();
          for (int i = 1; i <= 20; i++) {
            await t.pump(const Duration(microseconds: 16667));
            if (i % 3 == 0)
              await advancedShot(
                t,
                root,
                name:
                    'axis-${portrait ? 'portrait' : 'landscape'}-${i.toString().padLeft(2, '0')}',
              );
          }
          await qaSettle(t);
          await _photoReady(t);
          final open = t.widget<RawImage>(_pixels.first);
          expect(open.alignment, Alignment.center);
          expect(
            open.image!.width / open.image!.height,
            closeTo(natural.aspectRatio, .002),
          );
          await t.tap(find.byTooltip('关闭'));
          await qaSettle(t);
          expect(_viewer, findsNothing);
          expect(t.element(anchor), same(initialElement));
          expectSameRect(initial, t.getRect(anchor));
          debugPrint(
            'PRIVATE photo actual ${portrait ? 'portrait' : 'landscape'} drawn=$drawn anchor=$initial rawAspect=${natural.aspectRatio}',
          );
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          forum.dispose();
        }
      },
    );
  }
}

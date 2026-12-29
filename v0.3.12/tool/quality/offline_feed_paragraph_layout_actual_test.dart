// Actual app pointer, text, and scroll; not device frame timing.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/main.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/widgets/post_tile.dart';
import 'advanced_test_support.dart';
import 'qa_navigation.dart';

void main() {
  for (final narrow in [false, true]) {
    testWidgets(
      'actual feed text preflight geometry ' + (narrow ? '320-200' : '396'),
      (t) async {
        advancedViewport(t, narrow: narrow, reduced: narrow);
        await advancedCjk(t);
        const channel = MethodChannel('qa.paragraph.local');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        String raw = '{}';
        var writes = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'read') return raw;
          if (call.method == 'save') {
            raw = call.arguments as String;
            writes++;
          }
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final now = DateTime.utc(2030, 1, 2);
        final store = ForumStore(channel: channel, clock: () => now);
        await store.load();
        final longBody = List.filled(19, '真正的长文：校园午后，读书思考与同学讨论。').join('\n');
        final bodies = [
          '短帖一：校园',
          '午后读书，带一本好书去教室。校园生活的日常与学习心得。',
          '自然保留整段可读的中文 English 123 以及 emoji 🌿。中文、标点和混合文字全保。',
          '此处正文的宽度变化需要恰好跨行，不能为了减少测量牺牲文字或省略号。连续多字，正文必须自然换行。',
        ];
        for (var i = 0; i < 75; i++) {
          store.posts.add(
            Post(
              id: 'qa-text-$i',
              authorId: ForumStore.meId,
              body: i == 0
                  ? longBody
                  : i % 11 == 0
                  ? List.filled(7, '保留多行原文与段落内容。').join('\n')
                  : bodies[i % bodies.length] + ' $i',
              board: '本班级',
              at: now.millisecondsSinceEpoch - i * 8000,
              mine: true,
              likes: 4,
            ),
          );
        }
        final appearance = AppearanceController.memory(
          initialDark: narrow,
          welcomePending: false,
        );
        final root = GlobalKey();
        final tick = Duration(microseconds: narrow ? 8333 : 16667);
        final checkpoints = <Map<String, Object?>>[];
        Finder row(int i) => find.byWidgetPredicate(
          (w) => w is PostTile && w.data.id == 'qa-text-$i',
        );
        List<double> rect(Finder f) {
          final r = t.getRect(f);
          return [r.left, r.top, r.width, r.height];
        }

        Future<void> checkpoint(String name) async {
          final view = t.view.physicalSize / t.view.devicePixelRatio;
          final rows = <Map<String, Object?>>[];
          for (final e in find.byType(PostTile).evaluate()) {
            final w = e.widget as PostTile;
            if (!w.data.id.startsWith('qa-text-')) continue;
            final f = find.byWidget(w);
            final bounds = t.getRect(f);
            if (!bounds.overlaps(Offset.zero & view)) continue;
            final text = find.descendant(
              of: f,
              matching: find.byType(XExpandableText),
            );
            expect(text, findsOneWidget);
            rows.add({
              'id': w.data.id,
              'row': rect(f),
              'body': rect(text),
              'liked': w.data.liked,
            });
          }
          expect(rows, isNotEmpty);
          checkpoints.add({'name': name, 'visible': rows});
          await advancedShot(t, root, name: name);
        }

        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: ForumApp(store: store, appearance: appearance),
          ),
        );
        await t.pumpAndSettle();
        await qaChooseChannel(t, '本班级');
        await checkpoint('00-home');
        expect(row(0), findsOneWidget);
        final longText = find.descendant(
          of: row(0),
          matching: find.byType(XExpandableText),
        );
        expect(longText, findsOneWidget);
        final before = t.getSize(longText).height;
        final more = find
            .descendant(
              of: longText,
              matching: find.textContaining('显示更多', findRichText: true),
            )
            .hitTestable();
        expect(more, findsOneWidget);
        await t.tap(more);
        await t.pumpAndSettle();
        expect(t.getSize(longText).height, greaterThan(before));
        await checkpoint('01-expanded');
        final b = t.getRect(longText);
        final p = Offset(
          b.center.dx,
          (b.top + 40).clamp(140.0, 300.0).toDouble(),
        );
        expect(b.contains(p), isTrue);
        await t.tapAt(p);
        await t.pumpAndSettle();
        expect(t.getSize(longText).height, closeTo(before, .001));
        await checkpoint('02-folded');
        final seen = <String>{};
        final h = t.view.physicalSize.height / t.view.devicePixelRatio;
        final w = t.view.physicalSize.width / t.view.devicePixelRatio;
        for (var i = 0; i < 18; i++) {
          final g = await t.startGesture(Offset(w * .55, h * .78));
          for (var f = 0; f < 9; f++) {
            await g.moveBy(Offset(0, -h * .041));
            await t.pump(tick);
          }
          await t.pump(const Duration(milliseconds: 100));
          await g.up();
          await t.pumpAndSettle();
          for (final tile in t.widgetList<PostTile>(find.byType(PostTile))) {
            if (tile.data.id.startsWith('qa-text-')) seen.add(tile.data.id);
          }
          if (i == 3 || i == 7 || i == 17) await checkpoint('03-scroll-$i');
        }
        expect(seen.length, greaterThan(10));
        final realCard = find
            .byWidgetPredicate(
              (widget) =>
                  widget is PostTile && widget.data.id.startsWith('qa-text-'),
            )
            .hitTestable()
            .first;
        final id = t.widget<PostTile>(realCard).data.id;
        final origin = t.getRect(realCard);
        await t.tap(realCard);
        await t.pumpAndSettle();
        expect(
          find.byType(BackButton).hitTestable().evaluate().isNotEmpty,
          isTrue,
        );
        await t.tap(find.byType(BackButton).hitTestable());
        await t.pumpAndSettle();
        final restored = find.byWidgetPredicate(
          (widget) => widget is PostTile && widget.data.id == id,
        );
        expect(restored, findsOneWidget);
        expectSameRect(origin, t.getRect(restored), tolerance: .01);
        await checkpoint('04-return');
        final deleted = store.postById(id)!;
        final result = store.deletePost(deleted);
        await t.pumpAndSettle();
        expect(await result, isTrue);
        await t.pumpAndSettle();
        expect(store.postById(id), isNull);
        expect(restored, findsNothing);
        expect(writes, greaterThan(0));
        expect(
          (jsonDecode(raw)['mine'] as List).any((r) => r['id'] == id),
          isFalse,
        );
        await checkpoint('05-revoked');
        final out = advancedCaptureDirectory(t);
        out?.createSync(recursive: true);
        final report = <String, Object?>{
          'seen': seen.length,
          'writes': writes,
          'checkpoints': checkpoints,
        };

        if (out != null)
          File(out.path + '/actual.json').writeAsStringSync(jsonEncode(report));
        stdout.writeln('RDFZ_PARAGRAPH_PROOF ' + jsonEncode(report));
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
        appearance.dispose();
        store.dispose();
      },
    );
  }
}

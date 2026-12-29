// The media component owns physical reorder gestures (its separate suite).
// Here we verify real compose wiring, actual store ordering and owned cleanup.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/compose_detail/compose_screen.dart';
import 'package:tweaxy/compose_detail/post_detail_screen.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/media/photo_mosaic.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'advanced_test_support.dart';

void main() {
  testWidgets(
    'four-photo compose wiring persists ordered paths, removes only selected draft and opens real detail mosaic',
    (t) async {
      advancedViewport(t);
      await advancedCjk(t);
      final directory = await t.runAsync(() async {
        final d = await Directory.systemTemp.createTemp(
          'discussion-photo-fixture',
        );
        final media = await Directory('${d.path}/forum_media').create();
        for (var i = 0; i < 4; i++)
          await File('assets/campus.jpg').copy('${media.path}/photo$i.img');
        return d;
      });
      final dir = directory!;
      addTearDown(() async => dir.delete(recursive: true));
      final paths = [
        for (var i = 0; i < 4; i++) '${dir.path}/forum_media/photo$i.img',
      ];
      final picked = paths.toList(), discarded = <String>[];
      const channel = MethodChannel('campus.local');
      final m =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'read') return '{}';
        if (call.method == 'photo')
          return picked.isEmpty ? null : picked.removeAt(0);
        if (call.method == 'discardPhoto')
          discarded.add(call.arguments as String);
        return null;
      });
      addTearDown(() => m.setMockMethodCallHandler(channel, null));
      final s = ForumStore(channel: channel);
      await s.load();
      await t.pumpWidget(
        ForumScope(
          store: s,
          child: MaterialApp(
            theme: buildXTheme(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => ComposeScreen.open(context),
                    child: const Text('进入发布'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await qaSettle(t);
      await t.tap(find.text('进入发布'));
      await qaSettle(t);
      for (var i = 0; i < 4; i++) {
        await t.tap(find.byTooltip('添加图片').hitTestable());
        await qaSettle(t);
      }
      final grid = find.byType(ForumPhotoDraft);
      expect(grid, findsOneWidget);
      expect(t.widget<ForumPhotoDraft>(grid).sources, paths);
      // Invoke the same real callback the independently tested reorder gesture
      // uses. This assertion is parent wiring, not a simulated drag claim.
      t.widget<ForumPhotoDraft>(grid).onReorder(0, 3);
      await qaSettle(t);
      expect(t.widget<ForumPhotoDraft>(grid).sources, [
        paths[1],
        paths[2],
        paths[0],
        paths[3],
      ]);
      await t.tap(find.byTooltip('移除第 2 张图片').hitTestable());
      await qaSettle(t);
      expect(t.widget<ForumPhotoDraft>(grid).sources, [
        paths[1],
        paths[0],
        paths[3],
      ]);
      expect(discarded, contains(paths[2]));
      expect(discarded, isNot(contains(paths[0])));
      await t.enterText(find.byType(TextField), '多图发布顺序验证。');
      await qaSettle(t);
      await t.tap(find.text('发布'));
      await qaSettle(t);
      final p = s.posts.singleWhere((p) => p.body == '多图发布顺序验证。');
      expect(p.images, [paths[1], paths[0], paths[3]]);
      await t.pumpWidget(
        ForumScope(
          store: s,
          child: MaterialApp(
            theme: buildXTheme(),
            home: PostDetailScreen(postId: p.id),
          ),
        ),
      );
      await qaSettle(t);
      expect(find.byType(ForumPhotoMosaic), findsOneWidget);
      expect(
        t.widget<ForumPhotoMosaic>(find.byType(ForumPhotoMosaic)).sources,
        p.images,
      );
      expect(s.inSchool(p), isFalse);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      s.dispose();
    },
  );
}

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/media/controlled_gif.dart';
import 'package:tweaxy/media/media_preferences.dart';
import 'package:tweaxy/data/models.dart';

void main() {
  test(
    'four real local paths round-trip without changing legacy photo; invalid or mixed attachment rejected',
    () {
      const photos = [
        '/fixture/forum_media/photo-11.img',
        '/fixture/forum_media/photo-12.img',
        '/fixture/forum_media/photo-13.img',
        '/fixture/forum_media/photo-14.img',
      ];
      final p = Post(
        id: 'media',
        authorId: 'me',
        body: 'four photos',
        photos: photos,
      );
      expect(p.image, photos.first);
      expect(p.images, photos);
      expect(p.hasMedia, true);
      final restored = Post.fromJson(p.toJson());
      expect(restored.images, photos);
      expect(restored.image, photos.first);
      final old = Post(
        id: 'old',
        authorId: 'me',
        body: 'old',
        image: '/x/pick.jpg',
      );
      expect(Post.fromJson(old.toJson()).images, ['/x/pick.jpg']);
      expect(
        () => Post(
          id: 'bad',
          authorId: 'me',
          body: 'bad',
          photos: [...photos, photos.first],
        ),
        throwsArgumentError,
      );
      expect(
        () => Post(
          id: 'bad',
          authorId: 'me',
          body: 'bad',
          photos: [photos.first, 'https://unsafe.invalid/p.gif'],
        ),
        throwsArgumentError,
      );
      expect(
        () => Post(
          id: 'bad',
          authorId: 'me',
          body: 'bad',
          photos: photos,
          videoFile: '/fixture/forum_media/video-1.mp4',
        ),
        throwsArgumentError,
      );
    },
  );
  testWidgets(
    'owned .img GIF decodes actual successive frames, explicit pause + saver, releases offscreen',
    (t) async {
      await MediaPlaybackPreferences.setDataSaver(false);
      addTearDown(() => MediaPlaybackPreferences.setDataSaver(false));
      final ctl = ScrollController();
      addTearDown(ctl.dispose);
      final gif = File('test/fixtures/v4_media/photo-1.img').absolute.path;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                height: 200,
                child: ListView(
                  controller: ctl,
                  cacheExtent: 1000,
                  children: [
                    SizedBox(
                      height: 180,
                      child: BoundedPhoto(image: FileImage(File(gif))),
                    ),
                    const SizedBox(height: 650),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> advance([int n = 1]) async {
        for (var i = 0; i < n; i++) {
          await t.pump(const Duration(milliseconds: 100));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 24)),
          );
        }
        await t.pump();
      }

      final raw = find.descendant(
        of: find.byType(ControlledGifPhoto, skipOffstage: false),
        matching: find.byType(RawImage, skipOffstage: false),
      );
      await advance(16);
      expect(raw, findsOneWidget);
      final before = t.widget<RawImage>(raw).image;
      await advance(3);
      final after = t.widget<RawImage>(raw).image;
      expect(
        after,
        isNot(same(before)),
        reason: 'actual GIF codec advances differently decoded frames',
      );
      await MediaPlaybackPreferences.setDataSaver(true);
      await advance(3);
      final still = t.widget<RawImage>(raw).image;
      await advance(4);
      expect(t.widget<RawImage>(raw).image, same(still));
      await t.tap(find.byTooltip('播放 GIF'));
      await advance(8);
      expect(find.byTooltip('暂停 GIF'), findsOneWidget);
      await t.tap(find.byTooltip('暂停 GIF'));
      await advance(3);
      final held = t.widget<RawImage>(raw).image;
      await advance(4);
      expect(t.widget<RawImage>(raw).image, same(held));
      ctl.jumpTo(ctl.position.maxScrollExtent);
      await advance(4);
      expect(
        raw,
        findsNothing,
        reason: 'offscreen GIF releases decoded frame and codec',
      );
      await t.pumpWidget(const SizedBox());
      await t.pump();
      expect(t.takeException(), isNull);
    },
  );
}

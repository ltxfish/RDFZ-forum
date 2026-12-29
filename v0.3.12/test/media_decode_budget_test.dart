import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/widgets/post_tile.dart';

void main() {
  test(
    'budget respects aspect, cover quality, native dimensions and hard bounds',
    () {
      final b = photoBudget(128, 128, 2);
      final squareCrop = photoDecodeSize(b, 1920, 960);
      expect((squareCrop.width, squareCrop.height), (512, 256));
      final fit = photoDecodeSize(
        photoBudget(128, 128, 2, fit: BoxFit.contain),
        1920,
        960,
      );
      expect((fit.width, fit.height), (256, 128));
      for (final tier in PhotoTier.values) {
        for (final dims in [
          (4000, 3000),
          (10, 99999),
          (80000, 5),
          (160, 120),
        ]) {
          final s = photoDecodeSize(
            photoBudget(999, 999, 4, tier: tier),
            dims.$1,
            dims.$2,
          );
          expect(s.width!, inInclusiveRange(1, dims.$1));
          expect(s.height!, inInclusiveRange(1, dims.$2));
          expect(
            s.width! * s.height!,
            lessThanOrEqualTo([1500000, 4200000, 8000000][tier.index]),
          );
        }
      }
      expect(photoBudget(121, 124, 2), equals(photoBudget(125, 122, 2)));
    },
  );

  testWidgets(
    'actual campus JPEG decode and cache share buckets for adjacent tile sizes',
    (tester) async {
      await tester.runAsync(() async {
        final file = FileImage(File('assets/campus.jpg'));
        final b = photoBudget(128, 64, 2);
        Future<Size> decoded(ImageProvider provider) async {
          final stream = provider.resolve(ImageConfiguration.empty);
          final data = Completer<Size>();
          final listener = ImageStreamListener((info, _) {
            data.complete(
              Size(info.image.width.toDouble(), info.image.height.toDouble()),
            );
            info.dispose();
          }, onError: (Object e, StackTrace? s) => data.completeError(e, s));
          stream.addListener(listener);
          try {
            return await data.future;
          } finally {
            stream.removeListener(listener);
          }
        }

        final full = await decoded(file);
        final thumb = await decoded(BoundedPhotoProvider(file, b));
        expect(full, const Size(1920, 960));
        expect(thumb, const Size(256, 128));
        final key = await BoundedPhotoProvider(
          file,
          b,
        ).obtainKey(ImageConfiguration.empty);
        final nearby = await BoundedPhotoProvider(
          file,
          photoBudget(127, 63, 2),
        ).obtainKey(ImageConfiguration.empty);
        expect(key, equals(nearby));
        expect(
          PaintingBinding.instance.imageCache.statusForKey(key).keepAlive,
          isTrue,
        );
      });
    },
  );

  testWidgets(
    'actual feed image uses display budget without changing full-colour layout',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 160,
                child: XPostImage(
                  data: PostTileData(
                    id: 'p',
                    authorName: 'a',
                    handle: 'a',
                    text: '',
                    time: DateTime(2026),
                    imageAsset: 'assets/campus.jpg',
                    imageAspect: 2,
                  ),
                  style: const PostTileStyle(),
                ),
              ),
            ),
          ),
        ),
      );
      final image = tester.widget<Image>(
        find.descendant(
          of: find.byType(XPostImage),
          matching: find.byType(Image),
        ),
      );
      expect(image.image, isA<BoundedPhotoProvider>());
      expect(tester.getSize(find.byType(XPostImage)), const Size(160, 80));
    },
  );
}

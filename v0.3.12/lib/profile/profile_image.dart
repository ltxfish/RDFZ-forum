import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/theme/x_theme.dart';

typedef _ProfileImageKey = ({String path, PhotoBudget budget});

/// Avatars and card covers are still, even when a selected original is GIF.
/// Decode exactly one sized frame; Flutter's image cache shares that frame.
/// No per-row GIF probe, playback clock, route/scroll listener or full-sized
/// animated decoder survives in a feed of profile pictures.
class ProfileStillProvider extends ImageProvider<_ProfileImageKey> {
  const ProfileStillProvider(this.path);
  final String path;

  @override
  Future<_ProfileImageKey> obtainKey(ImageConfiguration configuration) {
    final size = configuration.size ?? const Size(96, 96);
    return SynchronousFuture((
      path: path,
      budget: photoBudget(
        size.width,
        size.height,
        configuration.devicePixelRatio ?? 1,
      ),
    ));
  }

  @override
  ImageStreamCompleter loadImage(
    _ProfileImageKey key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(_first(key, decode))
      ..addEphemeralErrorListener(
        (_, __) => PaintingBinding.instance.imageCache.evict(key),
      );
  }

  static Future<ImageInfo> _first(
    _ProfileImageKey key,
    ImageDecoderCallback decode,
  ) async {
    if (await File(key.path).length() == 0)
      throw StateError('Empty profile image');
    final buffer = await ui.ImmutableBuffer.fromFilePath(key.path);
    final codec = await decode(
      buffer,
      getTargetSize: (w, h) => photoDecodeSize(key.budget, w, h),
    );
    try {
      final frame = await codec.getNextFrame();
      return ImageInfo(image: frame.image);
    } finally {
      codec.dispose();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ProfileStillProvider && other.path == path;
  @override
  int get hashCode => path.hashCode;
}

/// Show a genuine neutral loading silhouette in the fixed geometry, then
/// reveal the first decoded image. No white flash or fake photo placeholder.
class ProfilePhoto extends StatelessWidget {
  const ProfilePhoto({
    super.key,
    required this.path,
    this.width,
    this.height,
    this.placeholder = Icons.person_outline,
  });
  final String path;
  final double? width, height;
  final IconData placeholder;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    Widget silhouette(IconData icon) => ColoredBox(
      color: p.field,
      child: Center(child: Icon(icon, size: 24, color: p.secondaryText)),
    );
    return BoundedPhoto(
      image: ProfileStillProvider(path),
      width: width,
      height: height,
      fit: BoxFit.cover,
      animateGif: false,
      showGifControls: false,
      errorBuilder: (_, _, _) => silhouette(Icons.broken_image_outlined),
      frameBuilder: (_, child, frame, synchronous) {
        if (synchronous || reduced)
          return frame == null ? silhouette(placeholder) : child;
        return Stack(
          fit: StackFit.expand,
          children: [
            silhouette(placeholder),
            AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 150),
              child: child,
            ),
          ],
        );
      },
    );
  }
}

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:tweaxy/media/controlled_gif.dart';
import 'package:tweaxy/media/gif_handoff.dart';

/// Used only on paths already accepted as local files or bundled assets.
ImageProvider localMediaProvider(String source) {
  if (source.startsWith('asset:')) return AssetImage(source.substring(6));
  if (source.startsWith('assets/')) return AssetImage(source);
  return FileImage(File(source));
}

enum PhotoTier { inline, viewer, zoom }

/// A decode budget, not a resampled file. Source bytes are never altered.
/// Bucket sizes make adjacent layouts share one Flutter image-cache key.
typedef PhotoBudget = ({int width, int height, bool cover, PhotoTier tier});

int _bucket(double physical) => physical.isFinite && physical > 0
    ? ((physical / 64).ceil().clamp(1, 64) * 64)
    : 0;

PhotoBudget photoBudget(
  double width,
  double height,
  double dpr, {
  BoxFit fit = BoxFit.cover,
  PhotoTier tier = PhotoTier.inline,
}) {
  final zoom = tier == PhotoTier.zoom ? 2.5 : 1.0;
  final w = _bucket(width * dpr * zoom), h = _bucket(height * dpr * zoom);
  return (
    width: w == 0 && h == 0 ? 512 : w,
    height: h,
    cover: fit == BoxFit.cover,
    tier: tier,
  );
}

/// Cover images cover their display area without distorting aspect. The two
/// caps also protect long panoramas and narrow screenshots at any source size.
ui.TargetImageSize photoDecodeSize(PhotoBudget b, int width, int height) {
  final sx = b.width / width, sy = b.height / height;
  var scale = b.width == 0
      ? sy
      : b.height == 0
      ? sx
      : (b.cover ? math.max(sx, sy) : math.min(sx, sy));
  final (longEdge, pixels) = switch (b.tier) {
    PhotoTier.inline => (1728, 1500000),
    PhotoTier.viewer => (3072, 4200000),
    PhotoTier.zoom => (4096, 8000000),
  };
  scale = math.min(
    1,
    math.min(
      scale,
      math.min(
        longEdge / math.max(width, height),
        math.sqrt(pixels / (width.toDouble() * height)),
      ),
    ),
  );
  return ui.TargetImageSize(
    width: math.max(1, (width * scale).floor()),
    height: math.max(1, (height * scale).floor()),
  );
}

typedef _PhotoKey = ({Object underlying, PhotoBudget budget});

class BoundedPhotoProvider extends ImageProvider<_PhotoKey> {
  const BoundedPhotoProvider(this.base, this.budget);
  final ImageProvider base;
  final PhotoBudget budget;
  @override
  Future<_PhotoKey> obtainKey(ImageConfiguration config) =>
      base.obtainKey(config).then((k) => (underlying: k, budget: budget));
  @override
  ImageStreamCompleter loadImage(_PhotoKey key, ImageDecoderCallback decode) {
    // Bundled, local, network and memory Flutter providers support this
    // official decoder callback. We only wrap them at a single boundary.
    final stream = base.loadImage(
      key.underlying,
      (buffer, {getTargetSize}) => decode(
        buffer,
        getTargetSize: (w, h) => photoDecodeSize(key.budget, w, h),
      ),
    );
    stream.addEphemeralErrorListener(
      (_, __) => scheduleMicrotask(
        () => PaintingBinding.instance.imageCache.evict(key),
      ),
    );
    return stream;
  }

  @override
  bool operator ==(Object other) =>
      other is BoundedPhotoProvider &&
      other.base == base &&
      other.budget == budget;
  @override
  int get hashCode => Object.hash(base, budget);
}

class BoundedPhoto extends StatelessWidget {
  const BoundedPhoto({
    super.key,
    required this.image,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.tier = PhotoTier.inline,
    this.errorBuilder,
    this.frameBuilder,
    this.loadingPlaceholder,
    this.openingGif,
    this.gaplessPlayback = false,
    this.animateGif = true,
    this.showGifControls = true,
    this.gifViewerBottomInset,
    this.gifTransition = false,
    this.retainAuthorizedGifFrameWhileCovered = false,
    this.gifAuthorization,
    this.gifAllowed,
  });
  final ImageProvider image;
  final double? width, height;
  final BoxFit fit;
  final PhotoTier tier;
  final ImageErrorWidgetBuilder? errorBuilder;
  final ImageFrameBuilder? frameBuilder;

  /// Opt-in for a user-selected attachment; fixed-size host reserves geometry.
  final Widget? loadingPlaceholder;
  final GifFrameHandoff? openingGif;
  final bool gaplessPlayback;
  final bool animateGif, showGifControls;

  /// Fullscreen's existing chrome owns this space. Inline GIF controls and
  /// their background remain unchanged when the inset is absent.
  final double? gifViewerBottomInset;
  final bool gifTransition;
  final bool retainAuthorizedGifFrameWhileCovered;
  final Listenable? gifAuthorization;
  final bool Function()? gifAllowed;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final w = width?.isFinite == true ? width! : c.maxWidth;
      final h = height?.isFinite == true ? height! : c.maxHeight;
      final budget = photoBudget(
        w,
        h,
        MediaQuery.devicePixelRatioOf(context),
        fit: fit,
        tier: tier,
      );
      final provider = image is ResizeImage || image is BoundedPhotoProvider
          ? image
          : BoundedPhotoProvider(image, budget);
      ImageProvider original = provider;
      while (original is ResizeImage || original is BoundedPhotoProvider) {
        original = original is ResizeImage
            ? original.imageProvider
            : (original as BoundedPhotoProvider).base;
      }
      final source = original is AssetImage
          ? original.assetName
          : original is FileImage
          ? original.file.path
          : null;
      final asset = original is AssetImage;
      final fallback = Image(
        image: provider,
        fit: fit,
        width: width,
        height: height,
        errorBuilder: errorBuilder,
        frameBuilder:
            frameBuilder ??
            (loadingPlaceholder != null
                ? (ctx, child, frame, sync) {
                    // The selected/saved attachment's geometry is already
                    // reserved. Once a real decoded frame has arrived, the
                    // old loading message is no longer true. Do not hold it
                    // over transparent ready pixels for another 125ms.
                    return frame == null ? loadingPlaceholder! : child;
                  }
                : gaplessPlayback
                ? null
                : (ctx, child, frame, sync) =>
                      sync || MediaQuery.disableAnimationsOf(ctx)
                      ? child
                      : AnimatedOpacity(
                          opacity: frame == null ? 0 : 1,
                          duration: const Duration(milliseconds: 125),
                          child: child,
                        )),
        gaplessPlayback: gaplessPlayback,
        filterQuality: FilterQuality.low,
      );
      if (source != null &&
          (source.toLowerCase().endsWith('.gif') ||
              !asset && source.endsWith('.img'))) {
        final w0 = width ?? (c.maxWidth.isFinite ? c.maxWidth : 320.0);
        final h0 =
            height ??
            (c.minHeight == c.maxHeight && c.maxHeight.isFinite
                ? c.maxHeight
                : math.min(c.maxHeight, w0 / (16 / 9)));
        return SizedBox(
          width: w0,
          height: h0,
          child: ControlledGifPhoto(
            source: source,
            asset: asset,
            fit: fit,
            decodeSize: (w, h) => photoDecodeSize(budget, w, h),
            fallback: fallback,
            errorBuilder: errorBuilder,
            loadingPlaceholder: loadingPlaceholder,
            openingGif: openingGif,
            animate: animateGif,
            showControls: showGifControls,
            viewerBottomInset: gifViewerBottomInset,
            viewerTransition: gifTransition,
            retainAuthorizedFrameWhileCovered:
                retainAuthorizedGifFrameWhileCovered,
            authorization: gifAuthorization,
            allowed: gifAllowed,
          ),
        );
      }
      return fallback;
    },
  );
}

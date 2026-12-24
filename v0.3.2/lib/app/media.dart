import 'dart:io';

import 'package:flutter/material.dart';

/// Resolve an image source used across the app.
///  - 'asset:assets/campus.jpg' → bundled asset
///  - '/data/user/0/campus.rdfz.forum/...' → file copied in by the
///    `campus.local` `photo` channel (MainActivity, ≤12MB)
/// Always full colour: no ColorFiltered / grayscale anywhere
/// (Ramirez: "主题是黑白，但是要有其他颜色啊，图片都给整成黑白了").
Widget appImage(String source, {BoxFit fit = BoxFit.cover, double? width, double? height}) {
  Widget broken(BuildContext c, Object e, StackTrace? s) => Container(
        width: width,
        height: height,
        color: const Color(0xFF16181C),
        alignment: Alignment.center,
        child: const Icon(Icons.broken_image_outlined, color: Color(0xFF71767B)),
      );
  if (source.startsWith('assets/')) source = 'asset:$source';
  if (source.startsWith('asset:')) {
    return Image.asset(source.substring(6),
        fit: fit, width: width, height: height, errorBuilder: broken, gaplessPlayback: true);
  }
  return Image.file(File(source), cacheWidth: 1080,
      fit: fit, width: width, height: height, errorBuilder: broken, gaplessPlayback: true);
}

ImageProvider appImageProvider(String source) => source.startsWith('asset:')
    ? AssetImage(source.substring(6)) as ImageProvider
    : source.startsWith('assets/')
        ? AssetImage(source)
        : ResizeImage.resizeIfNeeded(1080, null, FileImage(File(source)));

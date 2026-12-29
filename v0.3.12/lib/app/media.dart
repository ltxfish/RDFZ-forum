import 'package:tweaxy/media/bounded_image.dart';

import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart';

/// Resolve an image source used across the app.
///  - 'asset:assets/campus.jpg' → bundled asset
///  - '/data/user/0/campus.rdfz.forum/...' → file copied in by the
///    `campus.local` `photo` channel (MainActivity, ≤40 MiB input)
/// Always full colour: no ColorFiltered / grayscale anywhere
/// (Ramirez: "主题是黑白，但是要有其他颜色啊，图片都给整成黑白了").
Widget appImage(
  String source, {
  BoxFit fit = BoxFit.cover,
  double? width,
  double? height,
}) {
  Widget broken(BuildContext c, Object e, StackTrace? s) => Container(
    width: width,
    height: height,
    color: CampusPalette.of(c).field,
    alignment: Alignment.center,
    child: Icon(
      Icons.broken_image_outlined,
      color: CampusPalette.of(c).secondaryText,
    ),
  );
  return BoundedPhoto(
    image: localMediaProvider(source),
    fit: fit,
    width: width,
    height: height,
    errorBuilder: broken,
  );
}

ImageProvider appImageProvider(String source) => localMediaProvider(source);

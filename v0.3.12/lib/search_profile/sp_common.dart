import 'dart:collection';
import 'package:tweaxy/widgets/visual/forum_color.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/profile/profile_image.dart';
// Shared bits for the search + profile pages (part "search-profile").
// RDFZ Forum 0.3.0 – X (Twitter) Android look, dark "lights out" theme.
//
// Colours are kept local (SpColors) so this part compiles on its own. When the
// shared theme part lands, the integrator may alias these to XColors – the
// values below are the standard X dark-theme values.
import 'package:tweaxy/media/bounded_image.dart';

import 'package:flutter/material.dart';
import 'package:tweaxy/util/format.dart' as fmt;
import 'package:tweaxy/theme/x_theme.dart' show CampusPalette, XColors;

class SpColors {
  SpColors._();
  static const Color bg = XColors.background;
  static const Color text = XColors.primaryText;
  static const Color muted = XColors.secondaryText;
  static const Color divider = XColors.divider;
  static const Color blue = XColors.blue;
  static const Color field = XColors.field;
  static const Color like = XColors.like;
  static const Color repost = XColors.repost;
  static const Color chip = XColors.raisedSurface;
  static const Color buttonBorder = XColors.strongBorder;
}

/// Lightweight view models. The integrator maps the shared `Post`,
/// `UserProfile` and `Group` from `package:tweaxy/data/models.dart` onto these
/// (prefixed `Sp` so they never clash with the shared names).
class SpPost {
  const SpPost({
    required this.id,
    this.authorId,
    this.avatarFile,
    this.parentPostId,
    required this.author,
    required this.handle,
    required this.text,
    this.glyph = Icons.person,
    this.timeLabel = '',
    this.section = '',
    this.imageAsset,
    this.imageFile,
    this.videoFile,
    this.files = const [],
    this.replies = 0,
    this.reposts = 0,
    this.likes = 0,
    this.views = 0,
    this.liked = false,
    this.reposted = false,
    this.bookmarked = false,
    this.verified = false,
    this.createdAt,
  });

  final String id;
  final String? authorId, avatarFile;
  final String? parentPostId;
  final String author;
  final String handle; // without the leading '@'
  final String text;
  final IconData glyph;
  final String timeLabel; // e.g. '12分钟'
  final String section; // 全校 / 本班级 / 校园 / 社团
  final String? imageAsset; // e.g. 'assets/campus.jpg' – shown in FULL colour
  final String?
  imageFile; // absolute path of a user photo (copied by MainActivity)
  final String? videoFile; // app-owned short video
  final List<ForumFileAttachment> files;
  final int replies, reposts, likes, views;
  final bool liked, reposted, bookmarked, verified;
  final DateTime? createdAt;

  bool get hasVideo => videoFile != null;
  bool get hasMedia =>
      imageAsset != null || imageFile != null || hasVideo || files.isNotEmpty;
}

/// One profile projection per ForumScope update. Only materialize rows that
/// the sliver requests. In particular, indexing item keys needs no authors,
/// dates, engagement counts or media models. Never share across store updates.
class ProfileRows<T> extends ListBase<SpPost> {
  ProfileRows(this._load, this._id, this._project, {bool Function(T)? hasMedia})
    : _hasMedia = hasMedia;
  final bool Function(T)? _hasMedia;

  // Filter already authorized source records. Materialize SpPost only for
  // the visible media cells and reuse them on revisits to the same snapshot.
  late final List<SpPost> media = _selectMedia();
  List<SpPost> _selectMedia() {
    final predicate = _hasMedia;
    if (predicate == null)
      return where((p) => p.hasMedia).toList(growable: false);
    final indices = <int>[
      for (var i = 0; i < _source.length; i++)
        if (predicate(_source[i])) i,
    ];
    return ProfileRows<int>(() => indices, idAt, (i) => this[i]);
  }

  final List<T> Function() _load;
  final String Function(T) _id;
  final SpPost Function(T) _project;
  late final List<T> _source = _load();
  final _rows = <int, SpPost>{};

  String idAt(int index) => _id(_source[index]);
  @override
  int get length => _source.length;
  @override
  SpPost operator [](int index) =>
      _rows.putIfAbsent(index, () => _project(_source[index]));
  @override
  set length(int value) => throw UnsupportedError('Read-only profile');
  @override
  void operator []=(int index, SpPost value) =>
      throw UnsupportedError('Read-only profile');
}

class SpPerson {
  const SpPerson({
    required this.name,
    required this.handle,
    this.userId,
    this.avatarFile,
    this.bio = '',
    this.glyph = Icons.person,
    this.verified = false,
    this.following = false,
    this.canFollow = true,
  });
  final String name, handle, bio;
  final String? userId, avatarFile;
  final IconData glyph;
  final bool verified, following, canFollow;
}

class SpGroup {
  const SpGroup({
    required this.name,
    this.id = '',
    this.intro = '',
    this.members = 0,
    this.joined = true,
    this.isDemo = false,
    this.glyph = Icons.groups_outlined,
  });
  final String id, name, intro;
  final int members;
  final bool joined, isDemo;
  final IconData glyph;
}

/// One row of the X "trending" list.
class SpTopic {
  const SpTopic({
    required this.category, // small grey line, e.g. '全校 · 趋势'
    required this.title, // bold line, e.g. '观星小队'
    this.meta = '', // grey line, e.g. '36 帖子'
    this.query, // what to search when tapped (defaults to title)
    this.group,
  });
  final String category, title, meta;
  final String? query;
  final SpGroup? group;
}

/// Counts as the original app / X zh-CN show them: plain below 1000,
/// '1.8k' style for thousands (the original feed shows 1.8k), 万 from 10000.
String spCount(int n) {
  return fmt.xCount(n);
}

String _trim(double v) {
  final s = v.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// The same portrait and fallback as in the timeline.
class SpAvatar extends StatelessWidget {
  const SpAvatar({
    super.key,
    this.glyph = Icons.person,
    this.identity = 'rdfzer',
    this.size = 40,
    this.label,
    this.file,
  });
  final IconData glyph;
  final double size;
  final String? file;
  final String identity;
  final String? label; // optional single character instead of a glyph
  @override
  Widget build(BuildContext context) {
    if (file != null) {
      return ClipOval(
        child: ProfilePhoto(path: file!, width: size, height: size),
      );
    }
    return ForumAvatar(
      identity: identity,
      size: size,
      glyph: glyph,
      label: label,
    );
  }
}

/// Small blue verified badge used after names.
class SpVerified extends StatelessWidget {
  const SpVerified({super.key, this.size = 17});
  final double size;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2),
    child: Icon(
      Icons.verified,
      size: size,
      color: CampusPalette.of(context).blue,
    ),
  );
}

/// Generic full-colour image (asset or file) with X's 16px rounded corners and
/// 1px hairline border.
class SpImage extends StatelessWidget {
  const SpImage({
    super.key,
    this.asset,
    this.file,
    this.radius = 16,
    this.aspect = 16 / 9,
    this.fit = BoxFit.cover,
  });
  final String? asset, file;
  final double radius, aspect;
  final BoxFit fit;
  @override
  Widget build(BuildContext context) {
    final Widget img = BoundedPhoto(
      image: localMediaProvider(asset ?? file!),
      fit: fit,
      errorBuilder: _err,
    );
    return AspectRatio(
      aspectRatio: aspect,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: CampusPalette.of(context).divider,
            width: 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: img,
        ),
      ),
    );
  }

  static Widget _err(BuildContext c, Object e, StackTrace? s) =>
      ColoredBox(color: CampusPalette.of(c).raisedSurface);
}

/// A compact video entry in a media grid. It opens the real post, rather than
/// trying to initialize many simultaneous video players in square thumbnails.
class SpMediaCell extends StatelessWidget {
  const SpMediaCell({super.key, required this.post});
  final SpPost post;
  @override
  Widget build(BuildContext context) {
    if (!post.hasVideo &&
        post.imageAsset == null &&
        post.imageFile == null &&
        post.files.isNotEmpty) {
      final attachment = post.files.first;
      final p = CampusPalette.of(context);
      return Semantics(
        key: ValueKey('media-file-${post.id}'),
        label: '文件，${attachment.name}，${attachmentSize(attachment.bytes)}，打开帖子',
        excludeSemantics: true,
        button: true,
        child: AspectRatio(
          aspectRatio: 1,
          child: ColoredBox(
            color: p.field,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.description_outlined,
                    size: 25,
                    color: p.secondaryText,
                  ),
                  const SizedBox(height: 5),
                  Flexible(
                    child: Text(
                      attachment.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.primaryText, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (!post.hasVideo) {
      return SpImage(
        asset: post.imageAsset,
        file: post.imageFile,
        radius: 0,
        aspect: 1,
      );
    }
    return Semantics(
      label: '视频，打开帖子播放',
      child: AspectRatio(
        aspectRatio: 1,
        child: ColoredBox(
          color: CampusPalette.of(context).field,
          child: Center(
            child: Icon(
              Icons.play_circle_outline_rounded,
              color: CampusPalette.of(context).primaryText,
              size: 32,
            ),
          ),
        ),
      ),
    );
  }
}

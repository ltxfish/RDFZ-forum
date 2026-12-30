import 'package:tweaxy/widgets/visual/forum_color.dart';
import 'package:tweaxy/media/attachment_import.dart';
import 'package:tweaxy/media/attachment_feedback.dart';
import 'package:tweaxy/profile/profile_image.dart';
// RDFZ Forum 0.3.0 — X (Twitter) Android style timeline post tile.
// Drop at: lib/widgets/post_tile.dart
//
// Self-contained on purpose (only package:flutter): the shared theme/models
// parts had not landed when this was written, so the tile takes a plain
// [PostTileData] and an optional [PostTileStyle]. Map your `Post` model to
// [PostTileData] in one place (see README) and build [PostTileStyle] from
// `XColors` if you want a single source of truth.
//
// All dp numbers were measured on the user's X screen recording
// (1080 px wide ≈ 392.7 dp, i.e. 2.75 px/dp). See README for frames.

import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/media/gif_geometry.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:tweaxy/media/photo_mosaic.dart';
import 'package:tweaxy/media/media_hero.dart';
import 'package:tweaxy/widgets/inline_forum_video.dart';
import 'dart:math' as math;
import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';
import 'package:tweaxy/widgets/x_icons.dart';
import 'package:tweaxy/util/format.dart' as fmt;
import 'package:tweaxy/theme/x_theme.dart'
    show XColors, CampusPalette, kXFont, kXFontFallback;
import 'package:tweaxy/widgets/motion/elastic_press.dart';
import 'package:tweaxy/widgets/motion/reaction_motion.dart';
import 'package:tweaxy/widgets/motion/retargetable_reveal_size.dart';
import 'package:tweaxy/widgets/motion/feed_arrival.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';
import 'package:tweaxy/widgets/visual/campus_spacing.dart';
import 'package:tweaxy/widgets/visual/campus_identity_badge.dart';
import 'package:tweaxy/data/campus_identity.dart';

/// Only visual ink is inset from the generous row target. The post remains
/// a flat reading plane; pressing its content never floods rectangular edges.
class _PostContactBorder extends RoundedRectangleBorder {
  const _PostContactBorder({
    this.insets = const EdgeInsets.fromLTRB(5, 3, 5, 3),
    super.borderRadius = const BorderRadius.all(Radius.circular(14)),
  });
  final EdgeInsets insets;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      super.getOuterPath(
        rect.width > insets.horizontal && rect.height > insets.vertical
            ? insets.deflateRect(rect)
            : rect,
        textDirection: textDirection,
      );
}

class _AvatarContactBorder extends CircleBorder {
  const _AvatarContactBorder(this.inset);
  final double inset;
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      super.getOuterPath(rect.deflate(inset), textDirection: textDirection);
}

/// Visual constants. Defaults = X "lights out" dark theme, measured.
class PostTileStyle {
  const PostTileStyle({
    this.background = XColors.background,
    this.text = XColors.primaryText,
    this.secondary = XColors.secondaryText,
    this.divider = XColors.divider,
    this.link = XColors.link,
    this.verified = XColors.verified,
    this.like = XColors.like,
    this.repost = XColors.repost,
    this.bookmark = XColors.blue,
    this.pressHighlight = XColors.pressed,
    this.padLeft = 12,
    this.padRight = 12,
    this.padTop = 12,
    this.avatarSize = 42,
    this.avatarGap = 8,
    this.bodyFontSize = 16,
    this.bodyLineHeight = 1.40,
    this.metaFontSize = 13.5,
    this.actionIconSize = 18,
    this.actionFontSize = 13.5,
    this.actionRowHeight = 48,
    this.imageRadius = CampusShape.mediaRadius,
    this.imageTopGap = 9,
    this.maxImageHeight = 420,
    this.collapsedMaxLines = 8,
  });

  factory PostTileStyle.adaptive(BuildContext context, {bool compact = false}) {
    final p = CampusPalette.of(context);
    final dense =
        compact && MediaQuery.textScalerOf(context).scale(15.5) / 15.5 <= 1.35;
    return PostTileStyle(
      background: p.canvas,
      text: p.primaryText,
      secondary: p.secondaryText,
      divider: p.divider,
      link: p.link,
      verified: p.verified,
      like: p.like,
      repost: p.repost,
      bookmark: p.selectionAccent,
      pressHighlight: p.pressed,
      padLeft: compact ? 12 : 12,
      padRight: compact ? 16 : 12,
      padTop: dense ? CampusSpacing.tight : (compact ? 7 : 12),
      avatarSize: compact ? 34 : 42,
      avatarGap: compact ? 4 : 8,
      bodyFontSize: compact ? 15.5 : 16,
      bodyLineHeight: dense ? 1.40 : 1.42,
      metaFontSize: compact ? 12.5 : 13.5,
      actionIconSize: compact ? 20 : 18,
      actionFontSize: compact ? 12.5 : 13.5,
      imageRadius: p.minimal
          ? 8
          : p.soft
          ? 24
          : CampusShape.mediaRadius,
      imageTopGap: dense ? CampusSpacing.tight : (compact ? 8 : 9),
    );
  }

  final Color background, text, secondary, divider, link, verified;
  final Color like, repost, bookmark, pressHighlight;
  final double padLeft, padRight, padTop, avatarSize, avatarGap;
  final double bodyFontSize, bodyLineHeight, metaFontSize;
  final double actionIconSize, actionFontSize, actionRowHeight;
  final double imageRadius, imageTopGap, maxImageHeight;
  final int collapsedMaxLines;

  double get avatarTarget => math.max(48, avatarSize);
  double get textColumnStart => padLeft + avatarTarget + avatarGap;
}

/// Plain data the tile renders. Map from the shared `Post` model.
class PostTileData {
  const PostTileData({
    required this.id,
    this.authorId,
    required this.authorName,
    required this.handle,
    required this.text,
    required this.time,
    this.verified = false,
    this.verifiedRole,
    this.avatar,
    this.avatarGlyph,
    this.avatarColor,
    this.avatarFg,
    this.section,
    this.reviewStatus,
    this.imageAsset,
    this.imageFile,
    this.photos = const [],
    this.videoFile,
    this.files = const [],
    this.imageAspect,
    this.replies = 0,
    this.reposts = 0,
    this.likes = 0,
    this.views = 0,
    this.liked = false,
    this.reposted = false,
    this.bookmarked = false,
    this.repostedBy,
    this.quoted,
  });

  final String id;

  /// Stable authoritative author ID. Never infer staff status from the label,
  /// handle, current viewer's role or the legacy generic verified flag.
  final String? authorId;
  final String authorName;

  /// Without the leading '@'.
  final String handle;
  final String text;
  final DateTime time;

  /// Retained for source compatibility with old fixtures. Identity badges
  /// are resolved only by [CampusIdentityBadge] using the trusted directory.
  final bool verified;
  final CampusVerifiedRole? verifiedRole;

  /// Avatar image (asset/file/memory). If null, a glyph avatar is drawn.
  final ImageProvider? avatar;

  /// Monochrome glyph avatar (the original app uses icon avatars).
  final IconData? avatarGlyph;
  final Color? avatarColor;
  final Color? avatarFg;

  /// Board/section shown as "来自 校园" under the name (original app feature).
  final String? section;

  /// Already authorized by the store for the current author only.
  final String? reviewStatus;

  /// One post image: bundled asset path or local file path. Shown in FULL COLOR.
  final String? imageAsset;
  final String? imageFile;
  final List<String> photos;
  final String? videoFile; // a private local video attachment, never an image
  final List<ForumFileAttachment> files;

  /// width / height; null → 16:9 for assets, intrinsic-capped for files.
  final double? imageAspect;

  final int replies, reposts, likes, views;
  final bool liked, reposted, bookmarked;

  /// "某某 已转帖" header above the tile.
  final String? repostedBy;

  /// Quoted post rendered as a bordered card under the text.
  final PostTileData? quoted;

  String? get primaryPhoto =>
      imageFile ?? imageAsset ?? (photos.isEmpty ? null : photos.first);
  bool get hasImage => primaryPhoto != null;
  bool get hasVideo => videoFile != null;
  bool get hasMedia => hasImage || hasVideo || files.isNotEmpty;
}

/// X Chinese count formatting: 0 → '' (X hides zero), <1万 → plain digits,
/// 1万–1亿 → '8.6万' (one decimal, trailing .0 dropped), ≥1亿 → '1.2亿'.
String formatXCount(int n) {
  return fmt.xCount(n);
}

/// X Chinese relative time: 刚刚 / 12秒 / 12分钟 / 14小时 / 12月23日 / 2025年12月23日.
String formatXTime(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final d = n.difference(t);
  if (d.inSeconds < 5) return '刚刚';
  if (d.inMinutes < 1) return '${d.inSeconds}秒';
  if (d.inHours < 1) return '${d.inMinutes}分钟';
  if (d.inDays < 1) return '${d.inHours}小时';
  if (t.year == n.year) return '${t.month}月${t.day}日';
  return '${t.year}年${t.month}月${t.day}日';
}

class PostTile extends StatefulWidget {
  const PostTile({
    super.key,
    required this.data,
    this.style = const PostTileStyle(),
    this.onTap,
    this.onAvatarTap,
    this.onReply,
    this.onRepost,
    this.onLike,
    this.onBookmark,
    this.onShare,
    this.onMore,
    this.onImageTap,
    this.onAnchoredImageTap,
    this.onAnchoredPostTap,
    this.onVideoPostTap,
    this.showDivider = true,
    this.compactActions = false,
    this.now,
    this.arrivalSignal,
    this.controlledReactions = false,
    this.confirmedLikeReceipt,
    this.pendingLike,
    this.pendingBookmark,
    this.pendingRepost,
    this.uncertainLike = false,
    this.uncertainBookmark = false,
    this.uncertainRepost = false,
    this.remoteMedia,
  });

  final PostTileData data;
  final PostTileStyle style;
  final ValueListenable<double>? arrivalSignal;
  final VoidCallback? onTap, onAvatarTap, onReply, onShare, onMore, onImageTap;

  final ValueChanged<Object>? onAnchoredImageTap;
  final ValueChanged<PhotoHeroTag?>? onAnchoredPostTap;
  final ValueChanged<ForumVideoAnchor>? onVideoPostTap;

  /// Called with the NEW state after the local optimistic toggle.
  final ValueChanged<bool>? onRepost, onLike, onBookmark;
  final bool showDivider;

  /// Server mode renders actual acknowledged state only. Pending intent
  /// supplies the next desired state without pretending counts changed.
  final bool controlledReactions;
  final int? confirmedLikeReceipt;
  final bool? pendingLike, pendingBookmark, pendingRepost;
  final bool uncertainLike, uncertainBookmark, uncertainRepost;

  /// Authenticated media built by the online caller, never interpreted as a
  /// device path by this legacy-rendering component.
  final Widget? remoteMedia;

  /// Use three main actions when the authorized overflow menu is available.
  final bool compactActions;

  /// For deterministic goldens.
  final DateTime? now;

  @override
  State<PostTile> createState() => _PostTileState();
}

// A layout proof is owned only by the mounted row and its actual paragraph.
// No cache of other users' text or stale data survives row recycling.
typedef _ParagraphFit = (
  String,
  TextStyle,
  double,
  TextScaler,
  TextDirection,
  Locale?,
  int,
);

class _PostTileState extends State<PostTile> {
  late bool _liked, _reposted, _bookmarked;
  late int _likes, _reposts;
  bool _expanded = false;
  final _photoAnchorKey = GlobalKey();
  final _videoAnchor = ForumVideoAnchor();
  final _bodyCopyKey = GlobalKey();
  PhotoHeroTag? _photoTag;
  (String, String)? _photoIdentity;

  // A short paragraph can share the existing 48dp menu's vertical lane
  // only if it keeps exactly the same number of fully readable lines.
  // Remember this width-dependent decision per row; reactions and store
  // updates must not keep measuring unchanged paragraphs.
  (String, TextStyle, double, TextScaler, TextDirection, Locale?)? _packKey;
  bool _packed = false;
  _ParagraphFit? _packFit;

  bool get _dense =>
      widget.compactActions &&
      MediaQuery.textScalerOf(context).scale(15.5) / 15.5 <= 1.35;

  ({bool packed, _ParagraphFit? fit}) _canPackHeader(
    PostTileData d,
    TextStyle style,
    double width,
  ) {
    if (!_dense ||
        widget.onMore == null ||
        d.text.isEmpty ||
        d.text.length > 160 ||
        d.section?.isNotEmpty == true ||
        width < CampusSpacing.minTouch * 3) {
      return (packed: false, fit: null);
    }
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final key = (d.text, style, width, scaler, dir, locale);
    if (_packKey == key) return (packed: _packed, fit: _packFit);
    _packKey = key;
    _packed = false;
    _packFit = null;
    final painter = TextPainter(
      text: TextSpan(text: d.text, style: style),
      textDirection: dir,
      textScaler: scaler,
      locale: locale,
      maxLines: 3,
    );
    try {
      painter.layout(maxWidth: width);
      if (painter.didExceedMaxLines) return (packed: false, fit: null);
      final lines = painter.computeLineMetrics().length;
      _packFit = (d.text, style, width, scaler, dir, locale, lines);
      painter.layout(maxWidth: width - CampusSpacing.minTouch);
      _packed =
          !painter.didExceedMaxLines &&
          painter.computeLineMetrics().length == lines;
      if (_packed) {
        _packFit = (
          d.text,
          style,
          width - CampusSpacing.minTouch,
          scaler,
          dir,
          locale,
          lines,
        );
      }
      return (packed: _packed, fit: _packFit);
    } finally {
      painter.dispose();
    }
  }

  void _foldToReadingAnchor() {
    final render = _bodyCopyKey.currentContext?.findRenderObject();
    final scrollable = Scrollable.maybeOf(context, axis: Axis.vertical);
    final viewport = RenderAbstractViewport.maybeOf(render);
    if (render != null &&
        render.attached &&
        scrollable != null &&
        viewport != null &&
        scrollable.position.hasContentDimensions) {
      final position = scrollable.position;
      final start = viewport.getOffsetToReveal(render, 0).offset;
      // Expanding a paragraph leaves its top in place. A fold from the
      // bottom of a long paragraph must return toward that same top as the
      // content shrinks, or the lazy list can discard the reader's row.
      // Reserve a little revealed-header clearance, not a fixed item height.
      if (position.pixels > start + 16) {
        final margin = math.min(96.0, position.viewportDimension * .16);
        final target = (start - margin).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        );
        if (MediaQuery.disableAnimationsOf(context)) {
          position.jumpTo(target);
        } else {
          unawaited(
            position.animateTo(
              target,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
            ),
          );
        }
      }
    }
    setState(() => _expanded = false);
  }

  void _syncPhotoTag() {
    final d = widget.data;
    final path = d.videoFile == null ? d.primaryPhoto : null;
    final identity = path == null ? null : (d.id, path);
    if (identity == _photoIdentity) return;
    _photoIdentity = identity;
    _photoTag = path == null ? null : PhotoHeroTag(localMediaProvider(path));
  }

  void _openPost() {
    final videoTap = widget.onVideoPostTap;
    if (widget.data.videoFile != null && videoTap != null) {
      videoTap(_videoAnchor);
      return;
    }
    final anchored = widget.onAnchoredPostTap;
    if (anchored == null) {
      widget.onTap?.call();
      return;
    }
    final tag = _photoTag;
    final visible =
        tag?.naturalAspect != null &&
        photoAnchorVisible(_photoAnchorKey.currentContext);
    anchored(visible ? tag : null);
  }

  @override
  void initState() {
    super.initState();
    _sync();
    _syncPhotoTag();
  }

  @override
  void didUpdateWidget(PostTile old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data) {
      _sync();
      _syncPhotoTag();
    }
  }

  void _sync() {
    final d = widget.data;
    _liked = d.liked;
    _reposted = d.reposted;
    _bookmarked = d.bookmarked;
    _likes = d.likes;
    _reposts = d.reposts;
  }

  @override
  Widget build(BuildContext context) {
    final s = identical(widget.style, const PostTileStyle())
        ? PostTileStyle.adaptive(context, compact: widget.compactActions)
        : widget.style;
    final d = widget.data;
    return Material(
      color: s.background,
      child: InkWell(
        onTap:
            widget.onTap == null &&
                widget.onAnchoredPostTap == null &&
                widget.onVideoPostTap == null
            ? null
            : _openPost,
        onLongPress: widget.onMore == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                widget.onMore!();
              },
        enableFeedback: false,
        customBorder: const _PostContactBorder(),
        highlightColor: s.pressHighlight.withValues(
          alpha: s.pressHighlight.a * .68,
        ),
        splashFactory: NoSplash.splashFactory,
        splashColor: Colors.transparent,
        // Retain the readable content while the ink under it fades out.
        // The whole route may already be moving above the pressed row.
        child: RepaintBoundary(
          child: Container(
            decoration: widget.showDivider && !widget.compactActions
                ? BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: s.divider, width: 0.7),
                    ),
                  )
                : null,
            padding: EdgeInsets.fromLTRB(
              s.padLeft,
              d.repostedBy != null ? 8 : s.padTop,
              s.padRight,
              widget.compactActions ? (_dense ? 2 : 6) : 0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (d.repostedBy != null) _repostHeader(s, d.repostedBy!),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      container: true,
                      label: '${d.authorName}的主页',
                      button: widget.onAvatarTap != null,
                      onTap: widget.onAvatarTap,
                      excludeSemantics: true,
                      child: Tooltip(
                        message: '${d.authorName}的主页',
                        excludeFromSemantics: true,
                        child: InkWell(
                          onTap: widget.onAvatarTap,
                          excludeFromSemantics: true,
                          customBorder: _AvatarContactBorder(
                            (s.avatarTarget - s.avatarSize) / 2,
                          ),
                          highlightColor: Colors.transparent,
                          splashFactory: NoSplash.splashFactory,
                          child: widget.onAvatarTap == null
                              ? SizedBox.square(
                                  dimension: s.avatarTarget,
                                  child: _arrivalAvatar(s, d),
                                )
                              : ElasticPress(
                                  tint: s.pressHighlight,
                                  radius: s.avatarSize / 2,
                                  scale: .97,
                                  feedbackSize: Size.square(s.avatarSize),
                                  paintInkOverChild: true,
                                  child: SizedBox.square(
                                    dimension: s.avatarTarget,
                                    child: _arrivalAvatar(s, d),
                                  ),
                                ),
                        ),
                      ),
                    ),
                    SizedBox(width: s.avatarGap),
                    Expanded(child: _body(s, d)),
                  ],
                ),
                if (widget.compactActions && widget.showDivider)
                  Padding(
                    padding: EdgeInsets.only(
                      left: s.avatarTarget + s.avatarGap,
                      top: _dense ? 0 : 3,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      height: CampusShape.hairline,
                      child: ColoredBox(
                        color: s.divider.withValues(alpha: .62),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _arrivalAvatar(PostTileStyle s, PostTileData d) {
    final avatar = Center(
      child: TileAvatar(
        data: d,
        size: s.avatarSize,
        neutral: widget.compactActions,
      ),
    );
    final signal = widget.arrivalSignal;
    if (signal == null || MediaQuery.disableAnimationsOf(context))
      return avatar;
    return FeedArrivalAvatar(
      signal: signal,
      color: s.link,
      avatarSize: s.avatarSize,
      child: avatar,
    );
  }

  Widget _repostHeader(PostTileStyle s, String who) {
    final meta = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: s.secondary,
      fontSize: 13.5,
      fontWeight: FontWeight.w700,
      height: 1.2,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(
            width: s.avatarTarget,
            child: Align(
              alignment: Alignment.centerRight,
              child: XIcon(XIcons.repost, size: 15, color: s.secondary),
            ),
          ),
          SizedBox(width: s.avatarGap),
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: who,
                    style: meta.copyWith(
                      color: CampusPalette.of(context).identityText,
                    ),
                  ),
                  TextSpan(text: ' 已转发', style: meta),
                ],
              ),
              style: meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(PostTileStyle s, PostTileData d) {
    final bodyStyle = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: s.text,
      fontSize: s.bodyFontSize,
      height: s.bodyLineHeight,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final decision = _canPackHeader(d, bodyStyle, constraints.maxWidth);
        final packed = decision.packed;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (packed)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: _nameIdentity(s, d),
                        ),
                        _bodyText(s, d, bodyStyle, decision.fit),
                      ],
                    ),
                  ),
                  _moreMenu(s, alignWithName: true),
                ],
              )
            else ...[
              _nameRow(s, d),
              if (d.section != null && d.section!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(
                    '来自 ${d.section}',
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: s.secondary,
                      fontSize: s.metaFontSize,
                      height: 1.25,
                    ),
                  ),
                ),
              if (d.text.isNotEmpty) _bodyText(s, d, bodyStyle, decision.fit),
            ],
            if (d.videoFile != null)
              Padding(
                padding: EdgeInsets.only(top: s.imageTopGap),
                child: InlineForumVideo(
                  postId: d.id,
                  filePath: d.videoFile!,
                  anchor: _videoAnchor,
                ),
              )
            else if (d.hasImage)
              Padding(
                padding: EdgeInsets.only(top: s.imageTopGap),
                child: XPostImage(
                  key: _photoAnchorKey,
                  sharedTag: _photoTag,
                  data: d,
                  style: s,
                  onTap: widget.onImageTap,
                  onOpen: widget.onAnchoredImageTap,
                ),
              ),
            if (widget.remoteMedia != null)
              Padding(
                padding: EdgeInsets.only(top: s.imageTopGap),
                child: widget.remoteMedia!,
              ),
            for (final file in d.files)
              Padding(
                padding: EdgeInsets.only(top: s.imageTopGap),
                child: ForumFileCard(name: file.name, bytes: file.bytes),
              ),
            if (d.quoted != null)
              Padding(
                padding: EdgeInsets.only(top: s.imageTopGap),
                child: _QuotedCard(data: d.quoted!, style: s, now: widget.now),
              ),
            if (d.reviewStatus?.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        Icons.schedule,
                        size: 16,
                        color: ForumTone.orange.ink(CampusPalette.of(context)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        d.reviewStatus!,
                        style: TextStyle(
                          fontFamily: kXFont,
                          fontFamilyFallback: kXFontFallback,
                          fontSize: 13,
                          height: 1.3,
                          color: s.secondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            _actions(s, d),
          ],
        );
      },
    );
  }

  Widget _bodyText(
    PostTileStyle s,
    PostTileData d,
    TextStyle style,
    _ParagraphFit? fit,
  ) => Padding(
    padding: EdgeInsets.only(top: _dense ? 2 : CampusSpacing.micro),
    child: XExpandableText._withFit(
      fit: fit,
      key: _bodyCopyKey,
      text: d.text,
      style: style,
      moreColor: s.link,
      maxLines: s.collapsedMaxLines,
      expanded: _expanded,
      onShowMore: () => setState(() => _expanded = true),
      onShowLess: _foldToReadingAnchor,
    ),
  );

  Widget _nameIdentity(PostTileStyle s, PostTileData d) {
    final nameStyle = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: CampusPalette.of(context).identityText,
      fontSize: s.bodyFontSize,
      fontWeight: FontWeight.w700,
      height: 1.25,
    );
    final meta = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: s.secondary,
      fontSize: s.metaFontSize,
      height: 1.3,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final time = formatXTime(d.time, now: widget.now);
    // Two compact lines establish a readable identity hierarchy, and every
    // text flexes on narrower screens or large-text accessibility settings.
    final scaled =
        MediaQuery.textScalerOf(context).scale(s.bodyFontSize) / s.bodyFontSize;
    final compactIdentity = widget.compactActions && scaled <= 1.35;
    return compactIdentity
        ? Semantics(
            container: true,
            explicitChildNodes: true,
            label: '${d.authorName}，@${d.handle} · $time',
            child: Row(
              children: [
                Flexible(
                  flex: 3,
                  child: ExcludeSemantics(
                    child: Text(
                      d.authorName,
                      style: nameStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                // The badge owns its own trusted role semantics. Exclude only
                // the duplicated author/time text, not the badge's meaning.
                CampusIdentityBadge(
                  authorId: d.authorId,
                  verifiedRole: d.verifiedRole,
                  size: 16,
                ),
                ExcludeSemantics(child: Text(' · ', style: meta)),
                Flexible(
                  flex: 2,
                  child: ExcludeSemantics(
                    child: Text(
                      time,
                      style: meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      d.authorName,
                      style: nameStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  CampusIdentityBadge(
                    authorId: d.authorId,
                    verifiedRole: d.verifiedRole,
                    size: 16,
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Semantics(
                container: true,
                label: '@${d.handle} · $time',
                excludeSemantics: true,
                child: LayoutBuilder(
                  builder: (ctx, constraints) {
                    final handleStyle = meta.copyWith(
                      color: CampusPalette.of(ctx).identityText,
                    );
                    final handle = '@${d.handle}';
                    double natural(String value, TextStyle style) {
                      final painter = TextPainter(
                        text: TextSpan(
                          text: value,
                          style: DefaultTextStyle.of(ctx).style.merge(style),
                        ),
                        textDirection: Directionality.of(ctx),
                        textScaler: MediaQuery.textScalerOf(ctx),
                        locale: Localizations.maybeLocaleOf(ctx),
                        maxLines: 1,
                      )..layout();
                      try {
                        return painter.width;
                      } finally {
                        painter.dispose();
                      }
                    }

                    // No arbitrary 2:1 partition: the timestamp can be
                    // shorter than its old allocation or just wider than
                    // it at 200%. Render the real values at their natural
                    // widths if both fit, otherwise wrap the complete time
                    // to its own line without a dangling separator.
                    final fits =
                        natural(handle, handleStyle) +
                            natural('  ·  ', meta) +
                            natural(time, meta) <=
                        constraints.maxWidth + .01;
                    final handleText = Text(
                      handle,
                      style: handleStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    );
                    if (fits) {
                      return Row(
                        children: [
                          handleText,
                          Text('  ·  ', style: meta),
                          Text(time, style: meta, maxLines: 1),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        handleText,
                        Text(time, style: meta),
                      ],
                    );
                  },
                ),
              ),
            ],
          );
  }

  Widget _nameRow(PostTileStyle s, PostTileData d) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Expanded(child: _nameIdentity(s, d)),
      if (widget.onMore != null) _moreMenu(s),
    ],
  );

  Widget _moreMenu(PostTileStyle s, {bool alignWithName = false}) => Tooltip(
    message: '更多',
    excludeFromSemantics: true,
    child: Semantics(
      container: true,
      button: true,
      label: '更多',
      onTap: widget.onMore,
      excludeSemantics: true,
      child: InkWell(
        onTap: widget.onMore,
        excludeFromSemantics: true,
        borderRadius: CampusShape.radius(CampusShape.contactRadius),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: ElasticPress(
          tint: s.pressHighlight,
          radius: 12,
          feedbackSize: const Size.square(24),
          feedbackAlignment: alignWithName
              ? const Alignment(1, -.45)
              : Alignment.centerRight,
          child: SizedBox.square(
            dimension: CampusSpacing.minTouch,
            child: Align(
              // Only the 18dp glyph shifts up to the author line. The real
              // 48dp hit-box remains disjoint from the paragraph.
              alignment: alignWithName
                  ? const Alignment(1, -.45)
                  : Alignment.centerRight,
              child: XIcon(XIcons.more, size: 18, color: s.secondary),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _actions(PostTileStyle s, PostTileData d) {
    final compact = widget.compactActions && widget.onMore != null;
    final actions = <Widget>[
      if ((!compact && !widget.controlledReactions) || widget.onReply != null)
        _XAction(
          semantic: '回复',
          icon: XIcons.reply,
          count: d.replies,
          color: s.secondary,
          style: s,
          onTap: widget.onReply,
        )
      else if (_dense)
        // No reply permission or reply count is exposed. Consume a tap on
        // the deliberately empty cell; it is neither a focusable control nor
        // a shortcut into the restricted discussion.
        ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: () {},
            child: const SizedBox.expand(),
          ),
        ),
      if (!compact)
        _XAction(
          semantic: '转发',
          icon: XIcons.repost,
          count: _reposts,
          color: _reposted ? s.repost : s.secondary,
          style: s,
          pending: widget.pendingRepost != null,
          trackPending: widget.controlledReactions,
          uncertain: widget.uncertainRepost,
          onTap: widget.onRepost == null
              ? null
              : () {
                  if (widget.controlledReactions) {
                    widget.onRepost!(
                      widget.uncertainRepost
                          ? widget.pendingRepost ?? !_reposted
                          : !(widget.pendingRepost ?? _reposted),
                    );
                    return;
                  }
                  setState(() {
                    _reposted = !_reposted;
                    _reposts = math.max(0, _reposts + (_reposted ? 1 : -1));
                  });
                  widget.onRepost?.call(_reposted);
                },
        ),
      _XAction(
        semantic: '喜欢',
        icon: _liked ? XIcons.heartFilled : XIcons.heart,
        count: _likes,
        color: _liked ? s.like : s.secondary,
        style: s,
        pop: _liked,
        cueActive: d.liked,
        confirmedReceipt: widget.controlledReactions
            ? (widget.confirmedLikeReceipt ?? 0)
            : null,
        pending: widget.pendingLike != null,
        trackPending: widget.controlledReactions,
        uncertain: widget.uncertainLike,
        onTap: widget.onLike == null
            ? null
            : () {
                if (widget.controlledReactions) {
                  widget.onLike!(
                    widget.uncertainLike
                        ? widget.pendingLike ?? !_liked
                        : !(widget.pendingLike ?? _liked),
                  );
                  return;
                }
                setState(() {
                  _liked = !_liked;
                  _likes = math.max(0, _likes + (_liked ? 1 : -1));
                });
                HapticFeedback.selectionClick();
                widget.onLike?.call(_liked);
              },
      ),
      if (!compact)
        _XAction(
          semantic: '浏览',
          icon: XIcons.views,
          count: d.views,
          color: s.secondary,
          style: s,
          onTap: null,
        ),
      _XAction(
        semantic: '收藏',
        icon: _bookmarked ? XIcons.bookmarkFilled : XIcons.bookmark,
        count: 0,
        color: _bookmarked ? s.bookmark : s.secondary,
        style: s,
        pop: _bookmarked,
        pending: widget.pendingBookmark != null,
        trackPending: widget.controlledReactions,
        uncertain: widget.uncertainBookmark,
        onTap: widget.onBookmark == null
            ? null
            : () {
                if (widget.controlledReactions) {
                  widget.onBookmark!(
                    widget.uncertainBookmark
                        ? widget.pendingBookmark ?? !_bookmarked
                        : !(widget.pendingBookmark ?? _bookmarked),
                  );
                  return;
                }
                setState(() => _bookmarked = !_bookmarked);
                HapticFeedback.selectionClick();
                widget.onBookmark?.call(_bookmarked);
              },
      ),
      if (!compact)
        _XAction(
          semantic: '分享',
          icon: XIcons.share,
          count: 0,
          color: s.secondary,
          style: s,
          onTap: widget.onShare,
        ),
    ];
    return Padding(
      padding: _dense
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(vertical: 2),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Full-width 48dp tap cells. On small screens / larger fonts a
          // second row is preferable to shrinking touch targets or the digits.
          final scale =
              MediaQuery.textScalerOf(context).scale(s.actionFontSize) /
              s.actionFontSize;
          final columns = math.min(
            actions.length,
            math.max(
              1,
              math.min(
                scale > 1.3 ? 3 : actions.length,
                (constraints.maxWidth / CampusSpacing.minTouch).floor(),
              ),
            ),
          );
          return Column(
            children: [
              for (var start = 0; start < actions.length; start += columns)
                SizedBox(
                  height: math.max(CampusSpacing.minTouch, s.actionRowHeight),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var j = start; j < start + columns; j++)
                        Expanded(
                          child: j < actions.length
                              ? actions[j]
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// An interaction cell with immediate touch feedback and a short, paint-only
/// accent pulse. Idle rows do not allocate animation controllers.
class _XAction extends StatefulWidget {
  const _XAction({
    required this.semantic,
    required this.icon,
    required this.count,
    required this.color,
    required this.style,
    required this.onTap,
    this.pop = false,
    this.cueActive,
    this.confirmedReceipt,
    this.pending = false,
    this.trackPending = false,
    this.uncertain = false,
  });

  final String semantic;
  final XIcons icon;
  final int count;
  final Color color;
  final PostTileStyle style;
  final VoidCallback? onTap;
  final bool pop;
  final bool? cueActive;
  final int? confirmedReceipt;
  final bool pending, uncertain, trackPending;

  @override
  State<_XAction> createState() => _XActionState();
}

class _XActionState extends State<_XAction> {
  bool _pressed = false;
  bool _focused = false;

  void _setPressed(bool value) {
    if (!mounted || _pressed == value) return;
    setState(() => _pressed = value);
  }

  void _setFocus(bool value) {
    if (!mounted || _focused == value) return;
    setState(() {
      _focused = value;
      if (!value) _pressed = false;
    });
  }

  KeyEventResult _keyboard(FocusNode node, KeyEvent event) {
    if (!node.hasPrimaryFocus || widget.onTap == null) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final activation =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space;
    if (!activation) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      _setPressed(true);
      widget.onTap?.call();
    } else if (event is KeyUpEvent) {
      _setPressed(false);
    }
    // A held Space/Enter key must not repeatedly toggle a reaction.
    return KeyEventResult.handled;
  }

  @override
  void didUpdateWidget(_XAction old) {
    super.didUpdateWidget(old);
    if (widget.onTap == null) {
      _pressed = false;
      _focused = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.style;
    final label = formatXCount(widget.count);
    final status = widget.uncertain
        ? '，待确认，点击重试'
        : widget.pending
        ? '，正在加载'
        : '';
    final description =
        (label.isEmpty
            ? widget.semantic
            : '${widget.semantic}，${widget.count}') +
        status;
    final reaction = widget.semantic == '喜欢' || widget.semantic == '收藏';
    final icon = reaction
        ? ReactionGlyph(
            active: widget.pop,
            cueActive: widget.cueActive,
            confirmedReceipt: widget.confirmedReceipt,
            bookmark: widget.semantic == '收藏',
            size: s.actionIconSize,
            neutral: s.secondary,
            accent: widget.semantic == '收藏' ? s.bookmark : s.like,
            trailingCount: widget.semantic == '喜欢',
          )
        : XIcon(
            widget.icon,
            size: s.actionIconSize,
            color: widget.color,
            strokeWidth: CampusShape.iconStroke * s.actionIconSize / 20,
          );
    final countWidget = ReactionCount(
      count: widget.count,
      style: TextStyle(
        fontFamily: kXFont,
        fontFamilyFallback: kXFontFallback,
        color: widget.color,
        fontSize: s.actionFontSize,
        fontFeatures: const [FontFeature.tabularFigures()],
        height: 1.1,
      ),
    );
    final interactive = widget.onTap != null;
    final contents = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        mainAxisAlignment: widget.semantic == '收藏' || widget.semantic == '分享'
            ? MainAxisAlignment.center
            : MainAxisAlignment.start,
        children: [
          if (widget.trackPending)
            Stack(
              clipBehavior: Clip.none,
              children: [
                icon,
                if (widget.pending)
                  Positioned(
                    top: -3,
                    right: -4,
                    child: ExcludeSemantics(
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: widget.uncertain ? s.secondary : s.link,
                          border: Border.all(color: s.background, width: 1),
                        ),
                      ),
                    ),
                  ),
              ],
            )
          else
            icon,
          if (widget.semantic != '收藏' && widget.semantic != '分享')
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: countWidget,
              ),
            ),
        ],
      ),
    );
    // Avoid a nested Material ink/action/shortcut tree for every cell of
    // every newly mounted post. Keep independent focus and semantics for
    // actionable cells; a read-only view count needs no focus or ink subtree.
    return Semantics(
      container: true,
      button: interactive,
      focusable: interactive,
      focused: interactive && _focused,
      toggled: reaction ? widget.pop : null,
      onTap: widget.onTap,
      label: description,
      excludeSemantics: true,
      child: Tooltip(
        message: description,
        excludeFromSemantics: true,
        child: interactive
            ? Focus(
                debugLabel: 'post-action-${widget.semantic}',
                includeSemantics: false,
                onFocusChange: _setFocus,
                onKeyEvent: _keyboard,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: widget.onTap,
                  child: ElasticPress(
                    pressed: _pressed,
                    focused: _focused,
                    tint: s.pressHighlight,
                    scale: 1,
                    radius: (s.actionIconSize + 4) / 2,
                    feedbackSize: Size.square(s.actionIconSize + 4),
                    feedbackAlignment:
                        widget.semantic == '收藏' || widget.semantic == '分享'
                        ? Alignment.center
                        : Alignment.centerLeft,
                    child: contents,
                  ),
                ),
              )
            : contents,
      ),
    );
  }
}

/// Circle avatar: image if given, else monochrome glyph on dark disc
/// (the original app's icon avatars), else first character.
class TileAvatar extends StatelessWidget {
  const TileAvatar({
    super.key,
    required this.data,
    required this.size,
    this.neutral = false,
  });
  final PostTileData data;
  final double size;
  final bool neutral;

  @override
  Widget build(BuildContext context) {
    final Widget inner;
    if (data.avatar case ProfileStillProvider provider) {
      inner = ProfilePhoto(path: provider.path, width: size, height: size);
    } else if (data.avatar != null) {
      inner = BoundedPhoto(
        image: data.avatar!,
        animateGif: false,
        showGifControls: false,
        width: size,
        height: size,
        fit: BoxFit.cover,
      );
    } else {
      final useName =
          data.avatarGlyph == null || data.avatarGlyph == Icons.person;
      inner = ForumAvatar(
        identity: data.handle,
        size: size,
        glyph: data.avatarGlyph,
        label: useName
            ? (data.authorId == "rdfzer" ? "我" : data.authorName)
            : null,
      );
    }
    return ClipOval(
      child: SizedBox(width: size, height: size, child: inner),
    );
  }
}

/// X's verified rosette (12-lobe scalloped disc) with a white check.
class TileVerifiedBadge extends StatelessWidget {
  const TileVerifiedBadge({
    super.key,
    required this.size,
    this.color = const Color(0xFF1D9BF0),
  });
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _BadgePainter(color));
}

class _BadgePainter extends CustomPainter {
  _BadgePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    const lobes = 12;
    final path = Path();
    for (var i = 0; i <= 360; i += 3) {
      final a = i * math.pi / 180;
      final rr = r * (0.88 + 0.07 * math.cos(lobes * a));
      final p = c + Offset(math.cos(a) * rr, math.sin(a) * rr);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..isAntiAlias = true,
    );
    final check = Path()
      ..moveTo(c.dx - r * 0.38, c.dy + r * 0.02)
      ..lineTo(c.dx - r * 0.10, c.dy + r * 0.30)
      ..lineTo(c.dx + r * 0.40, c.dy - r * 0.26);
    canvas.drawPath(
      check,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_BadgePainter old) => old.color != color;
}

/// Full-colour post image with X's rounded corners + hairline border.
class XPostImage extends StatelessWidget {
  const XPostImage({
    super.key,
    required this.data,
    required this.style,
    this.onTap,
    this.onOpen,
    this.sharedTag,
  });
  final PostTileData data;
  final PostTileStyle style;
  final VoidCallback? onTap;
  final ValueChanged<Object>? onOpen;
  final PhotoHeroTag? sharedTag;

  @override
  Widget build(BuildContext context) {
    final s = style;
    if (data.photos.length > 1)
      return ForumPhotoMosaic(
        sources: data.photos,
        firstTag: sharedTag,
        authorityFor: (source) =>
            publicPostPhotoAuthority(context, data.id, source),
        radius: s.imageRadius,
        maxHeight: s.maxImageHeight,
        onOpen: (index, tag) {
          if (onOpen != null)
            onOpen!(tag);
          else
            onTap?.call();
        },
      );
    final source = data.primaryPhoto!;
    final image = localMediaProvider(source);
    return GifGeometryBuilder(
      source: source,
      builder: (context, wholeGif, naturalAspect) {
        if (wholeGif && naturalAspect != null && sharedTag?.source == image) {
          sharedTag!.naturalAspect = naturalAspect;
        }
        final fit = wholeGif ? BoxFit.contain : BoxFit.cover;
        final owner = wholeGif
            ? context.getInheritedWidgetOfExactType<ForumScope>()?.store
            : null;
        final session = owner?.campusSession;
        // A retained shell tab stops its ordinary UI subscriptions when a
        // discussion sheet covers it. Check the actual source's permission
        // directly, even under that sheet, before retaining any GIF pixels.
        bool allowed() {
          final actual = context
              .getInheritedWidgetOfExactType<ForumScope>()
              ?.store;
          return identical(actual, owner) &&
              owner != null &&
              identical(owner.campusSession, session) &&
              !owner.hidden.contains(data.id) &&
              (owner.postById(data.id)?.images.contains(source) ?? false);
        }

        final img = BoundedPhoto(
          image: image,
          fit: fit,
          retainAuthorizedGifFrameWhileCovered: wholeGif && owner != null,
          gifAuthorization: owner,
          gifAllowed: owner == null ? null : allowed,
          errorBuilder: _err,
        );
        final aspect = data.imageAspect ?? 16 / 9;
        return LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth;
            final size = wholeGif
                ? gifPreviewSize(w, s.maxImageHeight, naturalAspect)
                : Size(w, math.min(w / aspect, s.maxImageHeight));
            final card = Container(
              width: size.width,
              height: size.height,
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(s.imageRadius),
                border: Border.all(color: s.divider, width: 0.7),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(s.imageRadius),
                child: img,
              ),
            );
            final open = onOpen;
            final result = open == null
                ? GestureDetector(onTap: onTap, child: card)
                : SizedBox(
                    width: size.width,
                    height: size.height,
                    child: MediaPhotoAnchor(
                      image: image,
                      radius: s.imageRadius,
                      fit: fit,
                      sharedTag: sharedTag,
                      seedThumbnail: sharedTag != null,
                      captureNaturalAspect: !wholeGif,
                      authority: publicPostPhotoAuthority(
                        context,
                        data.id,
                        source,
                      ),
                      onOpen: open,
                      child: card,
                    ),
                  );
            // A height-capped portrait is narrower than the text column.
            // Keep its actual picture/card proportions, not stretched to 16:9.
            return wholeGif
                ? Align(alignment: Alignment.centerLeft, child: result)
                : result;
          },
        );
      },
    );
  }

  static Widget _err(BuildContext c, Object e, StackTrace? st) =>
      const ColoredBox(color: Color(0xFF16181C));
}

/// Text clamped to [maxLines]; when clipped, the last visible line ends with
/// a blue inline " 显示更多" exactly like X (no ellipsis).
class XExpandableText extends StatefulWidget {
  const XExpandableText({
    super.key,
    required this.text,
    required this.style,
    required this.moreColor,
    required this.maxLines,
    required this.expanded,
    required this.onShowMore,
    this.moreLabel = '显示更多',
    this.onShowLess,
  }) : _verifiedFit = null;

  const XExpandableText._withFit({
    super.key,
    required this.text,
    required this.style,
    required this.moreColor,
    required this.maxLines,
    required this.expanded,
    required this.onShowMore,
    this.onShowLess,
    required _ParagraphFit? fit,
  }) : moreLabel = '显示更多',
       _verifiedFit = fit;

  final _ParagraphFit? _verifiedFit;
  final String text;
  final TextStyle style;
  final Color moreColor;
  final int maxLines;
  final bool expanded;
  final VoidCallback onShowMore;
  final VoidCallback? onShowLess;
  final String moreLabel;

  @override
  State<XExpandableText> createState() => _XExpandableTextState();
}

class _XExpandableTextState extends State<XExpandableText>
    with TickerProviderStateMixin {
  // Only keep this tile's latest layout. Rebuilding because a count, reaction
  // or another row changed should not remeasure the same paragraph.
  (String, TextStyle, double, TextScaler, TextDirection, Locale?, int, String)?
  _layoutKey;
  String? _shown;
  bool _separate = false;

  void _measure(BuildContext context, double width) {
    final w = widget;
    final dir = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    final key = (
      w.text,
      w.style,
      width,
      scaler,
      dir,
      locale,
      w.maxLines,
      w.moreLabel,
    );
    if (_layoutKey == key) return;
    _layoutKey = key;
    _shown = null;
    _separate = false;
    final proof = w._verifiedFit;
    // The header's measured body is the exact same paragraph. Only reuse
    // its result when all actual layout inputs match and the real measured
    // line count fits this caller's collapse budget. Text still paints and
    // lays out normally, just without an extra preflight shaping pass.
    if (proof != null &&
        proof.$7 <= w.maxLines &&
        proof == (w.text, w.style, width, scaler, dir, locale, proof.$7)) {
      return;
    }
    final full = TextPainter(
      text: TextSpan(text: w.text, style: w.style),
      textDirection: dir,
      textScaler: scaler,
      locale: locale,
      maxLines: w.maxLines,
    );
    try {
      full.layout(maxWidth: width);
      if (!full.didExceedMaxLines) return;
      final more = TextPainter(
        text: TextSpan(text: ' ${w.moreLabel}', style: w.style),
        textDirection: dir,
        textScaler: scaler,
        locale: locale,
      );
      try {
        more.layout();
        if (more.width + 2 >= width) {
          _separate = true;
          _shown = w.text;
          return;
        }
        final lastLine = full.computeLineMetrics()[w.maxLines - 1];
        final probe = Offset(
          math.max(0, width - more.width - 2),
          lastLine.baseline - lastLine.ascent / 2,
        );
        var cut = full.getPositionForOffset(probe).offset;
        final nl = w.text.substring(0, cut).lastIndexOf('\n');
        final lineStart = full.getLineBoundary(TextPosition(offset: cut)).start;
        if (nl >= lineStart && nl > 0) cut = nl;
        _shown = w.text.substring(0, cut).trimRight();
      } finally {
        more.dispose();
      }
    } finally {
      full.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    return LayoutBuilder(
      builder: (context, constraints) {
        _measure(context, constraints.maxWidth);
        if (_shown == null) return Text(w.text, style: w.style);
        Widget wrapped(Widget body) => SizeChangedLayoutNotifier(
          child: RetargetableRevealSize(
            key: const ValueKey('post-expand-size'),
            expanded: w.expanded,
            reduced: MediaQuery.disableAnimationsOf(context),
            vsync: this,
            child: body,
          ),
        );
        if (w.expanded)
          return wrapped(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The visible portion remains a reversible control during
                // the reveal; the explicit fold button also stays available
                // once the full paragraph is reachable.
                InkWell(
                  onTap: w.onShowLess,
                  enableFeedback: false,
                  customBorder: const _PostContactBorder(
                    insets: EdgeInsets.symmetric(horizontal: 1.5, vertical: .5),
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                  ),
                  splashFactory: NoSplash.splashFactory,
                  child: Text(w.text, style: w.style),
                ),
                if (w.onShowLess != null)
                  TextButton(
                    onPressed: w.onShowLess,
                    child: Text(
                      '收起',
                      style: w.style.copyWith(color: w.moreColor),
                    ),
                  ),
              ],
            ),
          );
        if (_separate) {
          return wrapped(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  w.text,
                  style: w.style,
                  maxLines: w.maxLines,
                  overflow: TextOverflow.ellipsis,
                ),
                TextButton(
                  onPressed: w.onShowMore,
                  child: Text(
                    w.moreLabel,
                    style: w.style.copyWith(color: w.moreColor),
                  ),
                ),
              ],
            ),
          );
        }
        return wrapped(
          InkWell(
            onTap: w.onShowMore,
            customBorder: const _PostContactBorder(
              insets: EdgeInsets.symmetric(horizontal: 1.5, vertical: .5),
              borderRadius: BorderRadius.all(Radius.circular(8)),
            ),
            splashFactory: NoSplash.splashFactory,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: _shown, style: w.style),
                  TextSpan(
                    text: ' ${w.moreLabel}',
                    style: w.style.copyWith(color: w.moreColor),
                  ),
                ],
              ),
              maxLines: w.maxLines,
              overflow: TextOverflow.clip,
            ),
          ),
        );
      },
    );
  }
}

/// Quoted post card (X style: rounded bordered box, small avatar row).
class _QuotedCard extends StatelessWidget {
  const _QuotedCard({required this.data, required this.style, this.now});
  final PostTileData data;
  final PostTileStyle style;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final s = style;
    final meta = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: s.secondary,
      fontSize: s.metaFontSize - 1,
      height: 1.3,
    );
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(s.imageRadius),
        border: Border.all(color: s.divider, width: 0.7),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 0),
            child: Row(
              children: [
                TileAvatar(data: data, size: 20),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    data.authorName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: meta.copyWith(
                      color: CampusPalette.of(context).identityText,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                CampusIdentityBadge(authorId: data.authorId, size: 14),
                const SizedBox(width: 4),
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '@${data.handle}',
                          style: meta.copyWith(
                            color: CampusPalette.of(context).identityText,
                          ),
                        ),
                        TextSpan(
                          text: ' · ${formatXTime(data.time, now: now)}',
                          style: meta,
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: meta,
                  ),
                ),
              ],
            ),
          ),
          if (data.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 3, 10, 9),
              child: Text(
                data.text,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: s.text,
                  fontSize: s.bodyFontSize - 0.5,
                  height: s.bodyLineHeight,
                ),
              ),
            ),
          if (data.hasImage)
            AspectRatio(
              aspectRatio: data.imageAspect ?? 16 / 9,
              child: BoundedPhoto(
                image: localMediaProvider(data.primaryPhoto!),
                fit: BoxFit.cover,
                errorBuilder: XPostImage._err,
              ),
            ),
        ],
      ),
    );
  }
}

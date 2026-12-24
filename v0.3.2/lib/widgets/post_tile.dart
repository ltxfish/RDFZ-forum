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

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/widgets/x_icons.dart';
import 'package:tweaxy/util/format.dart' as fmt;
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

/// Visual constants. Defaults = X "lights out" dark theme, measured.
class PostTileStyle {
  const PostTileStyle({
    this.background = const Color(0xFF000000),
    this.text = const Color(0xFFE7E9EA),
    this.secondary = const Color(0xFF71767B),
    this.divider = const Color(0xFF2F3336),
    this.link = const Color(0xFF1D9BF0),
    this.verified = const Color(0xFF1D9BF0),
    this.like = const Color(0xFFF91880),
    this.repost = const Color(0xFF00BA7C),
    this.bookmark = const Color(0xFF1D9BF0),
    this.pressHighlight = const Color(0x14FFFFFF),
    this.padLeft = 9,
    this.padRight = 12.5,
    this.padTop = 13,
    this.avatarSize = 48,
    this.avatarGap = 9,
    this.bodyFontSize = 15.5,
    this.bodyLineHeight = 1.33,
    this.metaFontSize = 15.5,
    this.actionIconSize = 18,
    this.actionFontSize = 13.5,
    this.actionRowHeight = 40,
    this.imageRadius = 16,
    this.imageTopGap = 9,
    this.maxImageHeight = 420,
    this.collapsedMaxLines = 8,
  });

  final Color background, text, secondary, divider, link, verified;
  final Color like, repost, bookmark, pressHighlight;
  final double padLeft, padRight, padTop, avatarSize, avatarGap;
  final double bodyFontSize, bodyLineHeight, metaFontSize;
  final double actionIconSize, actionFontSize, actionRowHeight;
  final double imageRadius, imageTopGap, maxImageHeight;
  final int collapsedMaxLines;

  double get textColumnStart => padLeft + avatarSize + avatarGap;
}

/// Plain data the tile renders. Map from the shared `Post` model.
class PostTileData {
  const PostTileData({
    required this.id,
    required this.authorName,
    required this.handle,
    required this.text,
    required this.time,
    this.verified = false,
    this.avatar,
    this.avatarGlyph,
    this.avatarColor,
    this.avatarFg,
    this.section,
    this.imageAsset,
    this.imageFile,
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
  final String authorName;

  /// Without the leading '@'.
  final String handle;
  final String text;
  final DateTime time;
  final bool verified;

  /// Avatar image (asset/file/memory). If null, a glyph avatar is drawn.
  final ImageProvider? avatar;

  /// Monochrome glyph avatar (the original app uses icon avatars).
  final IconData? avatarGlyph;
  final Color? avatarColor;
  final Color? avatarFg;

  /// Board/section shown as "来自 校园" under the name (original app feature).
  final String? section;

  /// One post image: bundled asset path or local file path. Shown in FULL COLOR.
  final String? imageAsset;
  final String? imageFile;

  /// width / height; null → 16:9 for assets, intrinsic-capped for files.
  final double? imageAspect;

  final int replies, reposts, likes, views;
  final bool liked, reposted, bookmarked;

  /// "某某 已转帖" header above the tile.
  final String? repostedBy;

  /// Quoted post rendered as a bordered card under the text.
  final PostTileData? quoted;

  bool get hasImage => imageAsset != null || imageFile != null;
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
    this.showDivider = true,
    this.now,
  });

  final PostTileData data;
  final PostTileStyle style;
  final VoidCallback? onTap, onAvatarTap, onReply, onShare, onMore, onImageTap;

  /// Called with the NEW state after the local optimistic toggle.
  final ValueChanged<bool>? onRepost, onLike, onBookmark;
  final bool showDivider;

  /// For deterministic goldens.
  final DateTime? now;

  @override
  State<PostTile> createState() => _PostTileState();
}

class _PostTileState extends State<PostTile> {
  late bool _liked, _reposted, _bookmarked;
  late int _likes, _reposts;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(PostTile old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data) _sync();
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
    final s = widget.style;
    final d = widget.data;
    return Material(
      color: s.background,
      child: InkWell(
        onTap: widget.onTap,
        highlightColor: s.pressHighlight,
        splashColor: Colors.transparent,
        child: Container(
          decoration: widget.showDivider
              ? BoxDecoration(
                  border: Border(bottom: BorderSide(color: s.divider, width: 0.7)),
                )
              : null,
          padding: EdgeInsets.fromLTRB(
            s.padLeft,
            d.repostedBy != null ? 8 : s.padTop,
            s.padRight,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (d.repostedBy != null) _repostHeader(s, d.repostedBy!),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: widget.onAvatarTap,
                    child: TileAvatar(data: d, size: s.avatarSize),
                  ),
                  SizedBox(width: s.avatarGap),
                  Expanded(child: _body(s, d)),
                ],
              ),
            ],
          ),
        ),
      ),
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
            width: s.avatarSize,
            child: Align(
              alignment: Alignment.centerRight,
              child: XIcon(XIcons.repost, size: 15, color: s.secondary),
            ),
          ),
          SizedBox(width: s.avatarGap),
          Flexible(
            child: Text('$who 已转发', style: meta, maxLines: 1, overflow: TextOverflow.ellipsis),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
                fontSize: s.metaFontSize - 2,
                height: 1.25,
              ),
            ),
          ),
        if (d.text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: XExpandableText(
              text: d.text,
              style: bodyStyle,
              moreColor: s.link,
              maxLines: s.collapsedMaxLines,
              expanded: _expanded,
              onShowMore: () => setState(() => _expanded = true),
            ),
          ),
        if (d.hasImage)
          Padding(
            padding: EdgeInsets.only(top: s.imageTopGap),
            child: GestureDetector(
              onTap: widget.onImageTap,
              child: XPostImage(data: d, style: s),
            ),
          ),
        if (d.quoted != null)
          Padding(
            padding: EdgeInsets.only(top: s.imageTopGap),
            child: _QuotedCard(data: d.quoted!, style: s, now: widget.now),
          ),
        _actions(s, d),
      ],
    );
  }

  Widget _nameRow(PostTileStyle s, PostTileData d) {
    final nameStyle = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: s.text,
      fontSize: s.metaFontSize,
      fontWeight: FontWeight.w700,
      height: 1.3,
    );
    final meta = TextStyle(
      fontFamily: kXFont,
      fontFamilyFallback: kXFontFallback,
      color: s.secondary,
      fontSize: s.metaFontSize,
      height: 1.3,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Row(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: Text(
                  d.authorName,
                  style: nameStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (d.verified)
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: TileVerifiedBadge(size: s.metaFontSize + 2, color: s.verified),
                ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '@${d.handle}',
                  style: meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(' · ${formatXTime(d.time, now: widget.now)}', style: meta, maxLines: 1),
            ],
          ),
        ),
        // X Android uses a vertical ⋮ in grey.
        Semantics(
          button: true,
          label: '更多',
          child: InkResponse(
            onTap: widget.onMore,
            radius: 18,
            child: Padding(
              padding: const EdgeInsets.only(left: 6),
              child: XIcon(XIcons.more, size: 17, color: s.secondary),
            ),
          ),
        ),
      ],
    );
  }

  Widget _actions(PostTileStyle s, PostTileData d) {
    return SizedBox(
      height: s.actionRowHeight + 6,
      child: Row(
        children: [
          Expanded(
            child: _XAction(
              semantic: '回复',
              icon: XIcons.reply,
              count: d.replies,
              color: s.secondary,
              style: s,
              onTap: widget.onReply,
            ),
          ),
          Expanded(
            child: _XAction(
              semantic: '转发',
              icon: XIcons.repost,
              count: _reposts,
              color: _reposted ? s.repost : s.secondary,
              style: s,
              onTap: () {
                setState(() {
                  _reposted = !_reposted;
                  _reposts += _reposted ? 1 : -1;
                });
                widget.onRepost?.call(_reposted);
              },
            ),
          ),
          Expanded(
            child: _XAction(
              semantic: '喜欢',
              icon: _liked ? XIcons.heartFilled : XIcons.heart,
              count: _likes,
              color: _liked ? s.like : s.secondary,
              style: s,
              pop: _liked,
              onTap: () {
                setState(() {
                  _liked = !_liked;
                  _likes += _liked ? 1 : -1;
                });
                if (_liked) HapticFeedback.lightImpact();
                widget.onLike?.call(_liked);
              },
            ),
          ),
          Expanded(
            child: _XAction(
              semantic: '浏览',
              icon: XIcons.views,
              count: d.views,
              color: s.secondary,
              style: s,
              onTap: null,
            ),
          ),
          _XAction(
            semantic: '收藏',
            icon: _bookmarked ? XIcons.bookmarkFilled : XIcons.bookmark,
            count: 0,
            color: _bookmarked ? s.bookmark : s.secondary,
            style: s,
            pop: _bookmarked,
            onTap: () {
              setState(() => _bookmarked = !_bookmarked);
              widget.onBookmark?.call(_bookmarked);
            },
          ),
          const SizedBox(width: 14),
          _XAction(
            semantic: '分享',
            icon: XIcons.share,
            count: 0,
            color: s.secondary,
            style: s,
            onTap: widget.onShare,
          ),
        ],
      ),
    );
  }
}

/// One action: icon + optional count. [pop] plays X's like "pop" (scale
/// 1 → 1.3 → 1 in ~320 ms, easeOutBack) whenever it flips to true.
class _XAction extends StatefulWidget {
  const _XAction({
    required this.semantic,
    required this.icon,
    required this.count,
    required this.color,
    required this.style,
    required this.onTap,
    this.pop = false,
  });

  final String semantic; // 回复 / 转发 / 喜欢 / 浏览 / 收藏 / 分享 (screen readers)
  final XIcons icon;
  final int count;
  final Color color;
  final PostTileStyle style;
  final VoidCallback? onTap;
  final bool pop;

  @override
  State<_XAction> createState() => _XActionState();
}

class _XActionState extends State<_XAction> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(begin: 1.0, end: 1.3).chain(CurveTween(curve: Curves.easeOut)),
      weight: 40,
    ),
    TweenSequenceItem(
      tween: Tween(begin: 1.3, end: 1.0).chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 60,
    ),
  ]).animate(_c);

  @override
  void didUpdateWidget(_XAction old) {
    super.didUpdateWidget(old);
    if (widget.pop && !old.pop) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.style;
    final label = formatXCount(widget.count);
    return Semantics(
      button: widget.onTap != null,
      label: label.isEmpty ? widget.semantic : '${widget.semantic}，$label',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ScaleTransition(
              scale: _scale,
              child: XIcon(widget.icon, size: XIconSizes.action, color: widget.color),
            ),
            if (label.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  transitionBuilder: (c, a) => SlideTransition(
                    position: Tween(begin: const Offset(0, 0.5), end: Offset.zero).animate(a),
                    child: FadeTransition(opacity: a, child: c),
                  ),
                  child: Text(
                    label,
                    key: ValueKey(label),
                    style: TextStyle(
                      fontFamily: kXFont,
                      fontFamilyFallback: kXFontFallback,
                      color: widget.color,
                      fontSize: s.actionFontSize,
                      height: 1.0,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Circle avatar: image if given, else monochrome glyph on dark disc
/// (the original app's icon avatars), else first character.
class TileAvatar extends StatelessWidget {
  const TileAvatar({super.key, required this.data, required this.size});
  final PostTileData data;
  final double size;

  @override
  Widget build(BuildContext context) {
    final Widget inner;
    if (data.avatar != null) {
      inner = Image(image: data.avatar!, width: size, height: size, fit: BoxFit.cover);
    } else {
      final bg = data.avatarColor ?? const Color(0xFF202327);
      inner = Container(
        width: size,
        height: size,
        color: bg,
        alignment: Alignment.center,
        child: data.avatarGlyph != null
            ? Icon(data.avatarGlyph, size: size * 0.5, color: data.avatarFg ?? Colors.white)
            : Text(
                data.authorName.isEmpty ? '?' : data.authorName.characters.first,
                style: TextStyle(
                  fontFamily: kXFont,
                  fontFamilyFallback: kXFontFallback,
                  color: Colors.white,
                  fontSize: size * 0.42,
                  fontWeight: FontWeight.w700,
                ),
              ),
      );
    }
    return ClipOval(
      child: SizedBox(width: size, height: size, child: inner),
    );
  }
}

/// X's verified rosette (12-lobe scalloped disc) with a white check.
class TileVerifiedBadge extends StatelessWidget {
  const TileVerifiedBadge({super.key, required this.size, this.color = const Color(0xFF1D9BF0)});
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
  const XPostImage({super.key, required this.data, required this.style});
  final PostTileData data;
  final PostTileStyle style;

  @override
  Widget build(BuildContext context) {
    final s = style;
    final img = data.imageFile != null
        ? Image.file(File(data.imageFile!), fit: BoxFit.cover, cacheWidth: 1080, errorBuilder: _err)
        : Image.asset(data.imageAsset!, fit: BoxFit.cover, errorBuilder: _err);
    final aspect = data.imageAspect ?? 16 / 9;
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        final h = math.min(w / aspect, s.maxImageHeight);
        return Container(
          width: w,
          height: h,
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(s.imageRadius),
            border: Border.all(color: s.divider, width: 0.7),
          ),
          child: ClipRRect(borderRadius: BorderRadius.circular(s.imageRadius), child: img),
        );
      },
    );
  }

  static Widget _err(BuildContext c, Object e, StackTrace? st) =>
      const ColoredBox(color: Color(0xFF16181C));
}

/// Text clamped to [maxLines]; when clipped, the last visible line ends with
/// a blue inline " 显示更多" exactly like X (no ellipsis).
class XExpandableText extends StatelessWidget {
  const XExpandableText({
    super.key,
    required this.text,
    required this.style,
    required this.moreColor,
    required this.maxLines,
    required this.expanded,
    required this.onShowMore,
    this.moreLabel = '显示更多',
  });

  final String text;
  final TextStyle style;
  final Color moreColor;
  final int maxLines;
  final bool expanded;
  final VoidCallback onShowMore;
  final String moreLabel;

  @override
  Widget build(BuildContext context) {
    if (expanded) return Text(text, style: style);
    return LayoutBuilder(
      builder: (context, c) {
        final dir = Directionality.of(context);
        final scaler = MediaQuery.textScalerOf(context);
        final full = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: dir,
          textScaler: scaler,
          maxLines: maxLines,
        )..layout(maxWidth: c.maxWidth);
        if (!full.didExceedMaxLines) return Text(text, style: style);

        final more = TextSpan(
          text: ' $moreLabel',
          style: style.copyWith(color: moreColor),
        );
        final moreW = (TextPainter(
          text: more,
          textDirection: dir,
          textScaler: scaler,
        )..layout()).width;
        // Find the cut at the end of the last allowed line, minus room for the label.
        final lastLine = full.computeLineMetrics()[maxLines - 1];
        final probe = Offset(
          math.max(0, c.maxWidth - moreW - 2),
          lastLine.baseline - lastLine.ascent / 2,
        );
        var cut = full.getPositionForOffset(probe).offset;
        // Never cut across a manual newline that ends the visible block.
        final nl = text.substring(0, cut).lastIndexOf('\n');
        final lineStart = full.getLineBoundary(TextPosition(offset: cut)).start;
        if (nl >= lineStart && nl > 0) cut = nl;
        final shown = text.substring(0, cut).trimRight();
        return GestureDetector(
          onTap: onShowMore,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: shown, style: style),
                more,
              ],
            ),
            maxLines: maxLines,
            overflow: TextOverflow.clip,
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
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: Text(
                    data.authorName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: meta.copyWith(color: s.text, fontWeight: FontWeight.w700),
                  ),
                ),
                if (data.verified)
                  Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: TileVerifiedBadge(size: s.metaFontSize, color: s.verified),
                  ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    '@${data.handle} · ${formatXTime(data.time, now: now)}',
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
              child: data.imageFile != null
                  ? Image.file(File(data.imageFile!), fit: BoxFit.cover, cacheWidth: 1080)
                  : Image.asset(data.imageAsset!, fit: BoxFit.cover),
            ),
        ],
      ),
    );
  }
}

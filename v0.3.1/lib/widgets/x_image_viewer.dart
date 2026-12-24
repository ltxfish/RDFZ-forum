// X-style full-screen image viewer for 人大附中论坛 (campus.rdfz.forum).
//
// Features: Hero transition from the post image, black background, pinch /
// double-tap zoom, swipe up/down to dismiss with background fade, tap toggles
// chrome (top close/more bar + bottom action row), horizontal paging for
// multi-image posts, full colour (no grayscale filter anywhere).
//
// Self-contained: only depends on the Flutter SDK. Colours mirror X and are
// kept local so this file compiles before/without the shared theme part.
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:tweaxy/widgets/x_icons.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/util/format.dart' as fmt;
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

/// X accent colours (same values as X Android dark theme).
class _VColors {
  static const like = Color(0xFFF91880);
  static const repost = Color(0xFF00BA7C);
  static const bookmark = Color(0xFF1D9BF0);
  static const icon = Color(0xFFFFFFFF);
  static const scrimTop = Color(0x99000000);
  static const buttonBg = Color(0x66000000);
}

/// Resolves an image source string to an [ImageProvider].
/// `assets/...` → asset, `http(s)://` → network, anything else → local file
/// (paths returned by the `campus.local` `photo` channel method).

/// Hero tag convention shared between the post tile and the viewer.
String xImageHeroTag(String postId, int index) => 'xpostimg-$postId-$index';

/// Formats counts like X Chinese UI: 931, 1,234 → 1234, 1.2万, 8.6万, 1.1亿.
String xViewerCount(int n) { return fmt.xCount(n); }

String _trim(String s) => s.endsWith('.0') ? s.substring(0, s.length - 2) : s;

/// State + callbacks for the bottom action row. All optional; when [actions]
/// is null the viewer shows no action row (just the image).
class XViewerActions {
  const XViewerActions({
    this.replyCount = 0,
    this.repostCount = 0,
    this.likeCount = 0,
    this.viewCount = 0,
    this.liked = false,
    this.reposted = false,
    this.bookmarked = false,
    this.onReply,
    this.onRepost,
    this.onLike,
    this.onBookmark,
    this.onShare,
  });

  final int replyCount, repostCount, likeCount, viewCount;
  final bool liked, reposted, bookmarked;
  final VoidCallback? onReply, onRepost, onLike, onBookmark, onShare;
}

/// Opens the viewer. Call from the post tile's image onTap.
///
/// ```dart
/// XImageViewer.open(context,
///   images: post.images, initialIndex: i, postId: post.id,
///   actions: XViewerActions(likeCount: post.likes, liked: post.liked,
///     onLike: () => store.toggleLike(post.id)));
/// ```
class XImageViewer extends StatefulWidget {
  const XImageViewer({
    super.key,
    required this.images,
    this.initialIndex = 0,
    this.postId,
    this.actions,
    this.actionsListenable,
    this.onMore,
  });

  /// Image sources (asset path, file path or URL), see [xImageProvider].
  final List<String> images;
  final int initialIndex;

  /// When set, each page is wrapped in a Hero with [xImageHeroTag].
  final String? postId;

  /// Static action state. If like/repost/bookmark should update live while the
  /// viewer is open, pass [actionsListenable] instead (e.g. a ValueNotifier
  /// rebuilt from ForumStore), it takes precedence.
  final XViewerActions? actions;
  final ValueListenable<XViewerActions>? actionsListenable;

  /// Top-right ⋯ button (保存图片 / 分享 etc.). Hidden when null.
  final VoidCallback? onMore;

  static Future<void> open(
    BuildContext context, {
    required List<String> images,
    int initialIndex = 0,
    String? postId,
    XViewerActions? actions,
    ValueListenable<XViewerActions>? actionsListenable,
    VoidCallback? onMore,
  }) {
    return Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 250),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, __, ___) => XImageViewer(
        images: images,
        initialIndex: initialIndex,
        postId: postId,
        actions: actions,
        actionsListenable: actionsListenable,
        onMore: onMore,
      ),
      transitionsBuilder: (_, anim, __, child) =>
          FadeTransition(opacity: anim, child: child),
    ));
  }

  @override
  State<XImageViewer> createState() => _XImageViewerState();
}

class _XImageViewerState extends State<XImageViewer>
    with TickerProviderStateMixin {
  // Dismiss tuning (X: ~1/6 screen drag or a fling dismisses).
  static const double _dismissDistanceFraction = 0.16;
  static const double _dismissVelocity = 900; // px/s
  static const double _fadeDistance = 320; // px of drag to fade bg to ~0.25

  late final PageController _pages =
      PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;
  final Map<int, TransformationController> _tx = {};

  bool _chrome = true;
  bool _zoomed = false;
  double _dragDy = 0;
  bool _dragging = false;
  bool _dismissing = false;

  late final AnimationController _settle = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 180))
    ..addListener(() => setState(() => _dragDy = _settleTween.evaluate(_settle)));
  Tween<double> _settleTween = Tween(begin: 0, end: 0);

  late final AnimationController _zoomAnim = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 220));
  Animation<Matrix4>? _zoomTween;
  Offset _doubleTapPos = Offset.zero;

  TransformationController _ctl(int i) =>
      _tx.putIfAbsent(i, () => TransformationController());

  @override
  void initState() {
    super.initState();
    _zoomAnim.addListener(() {
      final t = _zoomTween;
      if (t != null) _ctl(_index).value = t.value;
    });
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _pages.dispose();
    for (final c in _tx.values) {
      c.dispose();
    }
    _settle.dispose();
    _zoomAnim.dispose();
    super.dispose();
  }

  void _toggleChrome() {
    setState(() => _chrome = !_chrome);
    SystemChrome.setEnabledSystemUIMode(
        _chrome ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky);
  }

  double _scaleOf(int i) => _ctl(i).value.getMaxScaleOnAxis();

  void _updateZoomed() {
    final z = _scaleOf(_index) > 1.01;
    if (z != _zoomed) setState(() => _zoomed = z);
  }

  // --- swipe-to-dismiss, driven by InteractiveViewer interaction callbacks
  // so it never fights the pinch recognizer. Active only at scale 1 with one
  // finger.
  void _onStart(ScaleStartDetails d) {
    _settle.stop();
    _dragging = !_zoomed && d.pointerCount == 1;
  }

  void _onUpdate(ScaleUpdateDetails d) {
    if (d.pointerCount > 1) {
      if (_dragging) {
        _dragging = false;
        _animateDragBack();
      }
      _updateZoomed();
      return;
    }
    if (_dragging) {
      setState(() => _dragDy += d.focalPointDelta.dy);
    } else {
      _updateZoomed();
    }
  }

  void _onEnd(ScaleEndDetails d) {
    _updateZoomed();
    if (!_dragging) return;
    _dragging = false;
    final h = MediaQuery.sizeOf(context).height;
    final vy = d.velocity.pixelsPerSecond.dy;
    final far = _dragDy.abs() > h * _dismissDistanceFraction;
    final fling = vy.abs() > _dismissVelocity && vy.sign == _dragDy.sign;
    if (far || fling) {
      _dismiss();
    } else {
      _animateDragBack();
    }
  }

  void _animateDragBack() {
    _settleTween = Tween(begin: _dragDy, end: 0);
    _settle.forward(from: 0);
  }

  void _dismiss() {
    if (_dismissing) return;
    _dismissing = true;
    // Hide chrome so the Hero flight back looks clean (as X does).
    setState(() => _chrome = false);
    Navigator.of(context).maybePop();
  }

  void _onDoubleTap() {
    final ctl = _ctl(_index);
    final Matrix4 end;
    if (_scaleOf(_index) > 1.01) {
      end = Matrix4.identity();
    } else {
      const s = 2.5;
      final p = _doubleTapPos;
      end = Matrix4.identity()
        ..translate(-p.dx * (s - 1), -p.dy * (s - 1))
        ..scale(s);
    }
    _zoomTween = Matrix4Tween(begin: ctl.value, end: end).animate(
        CurvedAnimation(parent: _zoomAnim, curve: Curves.easeOutCubic));
    _zoomAnim.forward(from: 0).whenComplete(_updateZoomed);
  }

  @override
  Widget build(BuildContext context) {
    final bgOpacity =
        (1 - (_dragDy.abs() / _fadeDistance) * 0.75).clamp(0.0, 1.0);
    final chromeVisible = _chrome && _dragDy.abs() < 8;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _dismissing = true;
      },
      child: Material(
        color: Colors.black.withValues(alpha: bgOpacity),
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              controller: _pages,
              physics: _zoomed || _dragging
                  ? const NeverScrollableScrollPhysics()
                  : const PageScrollPhysics(),
              itemCount: widget.images.length,
              onPageChanged: (i) {
                // reset zoom of the page we left
                _ctl(_index).value = Matrix4.identity();
                setState(() {
                  _index = i;
                  _zoomed = false;
                });
              },
              itemBuilder: (context, i) => _page(i),
            ),
            // top bar
            _fade(
              visible: chromeVisible,
              child: Align(
                alignment: Alignment.topCenter,
                child: _TopBar(
                  index: _index,
                  total: widget.images.length,
                  onClose: _dismiss,
                  onMore: widget.onMore,
                ),
              ),
            ),
            // bottom action row
            if (widget.actions != null || widget.actionsListenable != null)
              _fade(
                visible: chromeVisible,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: widget.actionsListenable != null
                      ? ValueListenableBuilder<XViewerActions>(
                          valueListenable: widget.actionsListenable!,
                          builder: (_, a, __) => _ActionBar(actions: a),
                        )
                      : _ActionBar(actions: widget.actions!),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _fade({required bool visible, required Widget child}) =>
      IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 160),
          child: child,
        ),
      );

  Widget _page(int i) {
    final img = Image(
      image: ResizeImage.resizeIfNeeded(2560, null, xImageProvider(widget.images[i])),
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined,
          color: Colors.white38, size: 48),
    );
    Widget content = Center(
      child: widget.postId == null
          ? img
          : Hero(tag: xImageHeroTag(widget.postId!, i), child: img),
    );
    // Drag offset applies only to the current page.
    if (i == _index && _dragDy != 0) {
      content = Transform.translate(offset: Offset(0, _dragDy), child: content);
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggleChrome,
      onDoubleTapDown: (d) => _doubleTapPos = d.localPosition,
      onDoubleTap: _onDoubleTap,
      child: InteractiveViewer(
        transformationController: _ctl(i),
        minScale: 1,
        maxScale: 5,
        panEnabled: i == _index && _zoomed,
        clipBehavior: Clip.none,
        onInteractionStart: _onStart,
        onInteractionUpdate: _onUpdate,
        onInteractionEnd: _onEnd,
        child: SizedBox.expand(child: content),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar(
      {required this.index,
      required this.total,
      required this.onClose,
      this.onMore});
  final int index, total;
  final VoidCallback onClose;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      padding: EdgeInsets.fromLTRB(8, top + 4, 8, 12),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_VColors.scrimTop, Colors.transparent],
        ),
      ),
      child: Row(
        children: [
          _RoundButton(icon: Icons.close, onTap: onClose, tooltip: '关闭'),
          const Spacer(),
          if (total > 1)
            Text('${index + 1}/$total',
                style: const TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600)),
          const Spacer(),
          if (onMore != null)
            _RoundButton(
                icon: Icons.more_horiz, onTap: onMore!, tooltip: '更多')
          else
            const SizedBox(width: 40),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton(
      {required this.icon, required this.onTap, required this.tooltip});
  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: _VColors.buttonBg,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
                width: 40,
                height: 40,
                child: Icon(icon, color: Colors.white, size: 22)),
          ),
        ),
      );
}

class _ActionBar extends StatelessWidget {
  const _ActionBar({required this.actions});
  final XViewerActions actions;

  @override
  Widget build(BuildContext context) {
    final a = actions;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(12, 16, 12, bottom + 8),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [_VColors.scrimTop, Colors.transparent],
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _Act(
              icon: Icons.chat_bubble_outline,
              count: a.replyCount,
              onTap: a.onReply,
              label: '回复'),
          _Act(
              icon: Icons.repeat,
              count: a.repostCount,
              active: a.reposted,
              activeColor: _VColors.repost,
              onTap: a.onRepost,
              label: '转发'),
          _Act(
              icon: a.liked ? Icons.favorite : Icons.favorite_border,
              count: a.likeCount,
              active: a.liked,
              activeColor: _VColors.like,
              onTap: a.onLike,
              label: '喜欢',
              pop: true),
          _Act(
              icon: Icons.bar_chart,
              count: a.viewCount,
              onTap: null,
              label: '浏览'),
          _Act(
              icon: a.bookmarked ? Icons.bookmark : Icons.bookmark_border,
              count: 0,
              active: a.bookmarked,
              activeColor: _VColors.bookmark,
              onTap: a.onBookmark,
              label: '收藏'),
          _Act(
              icon: Icons.ios_share,
              count: 0,
              onTap: a.onShare,
              label: '分享'),
        ],
      ),
    );
  }
}

class _Act extends StatelessWidget {
  const _Act({
    required this.icon,
    required this.count,
    required this.onTap,
    required this.label,
    this.active = false,
    this.activeColor = _VColors.icon,
    this.pop = false,
  });
  final IconData icon;
  final int count;
  final VoidCallback? onTap;
  final String label;
  final bool active, pop;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    final c = active ? activeColor : _VColors.icon;
    Widget ic = Icon(icon, size: 20, color: c);
    if (pop) {
      // small X-style "pop" when the heart turns on
      ic = TweenAnimationBuilder<double>(
        key: ValueKey(active),
        tween: Tween(begin: active ? 0.6 : 1, end: 1),
        duration: const Duration(milliseconds: 260),
        curve: Curves.elasticOut,
        builder: (_, s, child) =>
            Transform.scale(scale: math.max(0.0, s), child: child),
        child: ic,
      );
    }
    final txt = xViewerCount(count);
    return Semantics(
      button: onTap != null,
      label: label,
      child: InkResponse(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        radius: 22,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            ic,
            if (txt.isNotEmpty) ...[
              const SizedBox(width: 4),
              Text(txt,
                  style: TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
                      color: c, fontSize: 13, fontWeight: FontWeight.w400)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Convenience for the post tile: a full-colour image wrapped in the matching
/// Hero that opens the viewer on tap.
class XHeroPostImage extends StatelessWidget {
  const XHeroPostImage({
    super.key,
    required this.images,
    required this.index,
    required this.postId,
    this.fit = BoxFit.cover,
    this.actions,
    this.actionsListenable,
    this.onMore,
  });

  final List<String> images;
  final int index;
  final String postId;
  final BoxFit fit;
  final XViewerActions? actions;
  final ValueListenable<XViewerActions>? actionsListenable;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => XImageViewer.open(context,
            images: images,
            initialIndex: index,
            postId: postId,
            actions: actions,
            actionsListenable: actionsListenable,
            onMore: onMore),
        child: Hero(
          tag: xImageHeroTag(postId, index),
          child: Image(
            image: ResizeImage.resizeIfNeeded(1080, null, xImageProvider(images[index])),
            fit: fit,
            gaplessPlayback: true,
          ),
        ),
      );
}

import 'package:tweaxy/widgets/motion/reaction_motion.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/media/media_contact.dart';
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
import 'package:tweaxy/media/bounded_image.dart';
import 'package:tweaxy/media/media_hero.dart';
import 'package:tweaxy/media/photo_mosaic.dart';
import 'package:tweaxy/app/forum_scope.dart';
import 'package:flutter/physics.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:tweaxy/widgets/x_icons.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/util/format.dart' as fmt;
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

/// X accent colours (same values as X Android dark theme).
class _VColors {
  static const like = Color(0xFFF18FA9);
  static const repost = Color(0xFF7CC9AF);
  static const bookmark = Color(0xFF77B5E3);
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
String xViewerCount(int n) {
  return fmt.xCount(n);
}

ImageProvider _viewerImage(String source) => source.startsWith('asset:')
    ? localMediaProvider(source)
    : xImageProvider(source);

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
    this.heroTag,
    this.photoTags,
    this.access,
    this.initialPreview,
    this.actions,
    this.actionsListenable,
    this.onMore,
  });

  /// Image sources (asset path, file path or URL), see [xImageProvider].
  final List<String> images;
  final int initialIndex;

  /// When set, each page is wrapped in a Hero with [xImageHeroTag].
  final String? postId;
  final Object? heroTag;
  final List<PhotoHeroTag>? photoTags;
  final ValueListenable<bool>? access;
  final ImageProvider? initialPreview;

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
    Object? heroTag,
    XViewerActions? actions,
    ValueListenable<XViewerActions>? actionsListenable,
    VoidCallback? onMore,
  }) async {
    if (images.isEmpty) return;
    final store = postId == null
        ? null
        : context.getInheritedWidgetOfExactType<ForumScope>()?.store;
    if (store != null && store.postById(postId!) == null) return;
    final access = store == null ? null : ValueNotifier<bool>(true);
    void verify() {
      if (access != null && access.value && store!.postById(postId!) == null)
        access.value = false;
    }

    if (access != null) store!.addListener(verify);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final indexed = heroTag is IndexedPhotoTag ? heroTag : null;
    final actual = indexed?.tag ?? heroTag;
    final preview = actual is PhotoHeroTag ? actual.thumbnail : null;
    final route = PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: reduced
          ? Duration.zero
          : const Duration(milliseconds: 310),
      reverseTransitionDuration: reduced
          ? Duration.zero
          : const Duration(milliseconds: 250),
      pageBuilder: (_, __, ___) => XImageViewer(
        images: images,
        initialIndex: (indexed?.index ?? initialIndex).clamp(
          0,
          images.length - 1,
        ),
        postId: postId,
        heroTag: actual,
        photoTags: indexed?.tags,
        access: access,
        initialPreview: preview,
        actions: actions,
        actionsListenable: actionsListenable,
        onMore: onMore,
      ),
      transitionsBuilder: (_, anim, __, child) =>
          FadeTransition(opacity: anim, child: child),
    );
    try {
      await Navigator.of(context).push(route);
      await route.completed;
    } finally {
      if (access != null) {
        store!.removeListener(verify);
        access.dispose();
      }
    }
  }

  @override
  State<XImageViewer> createState() => _XImageViewerState();
}

class _XImageViewerState extends State<XImageViewer>
    with TickerProviderStateMixin {
  // Dismiss tuning (X: ~1/6 screen drag or a fling dismisses).
  static const double _dismissDistanceFraction = 0.16;
  static const double _dismissVelocity = 900; // px/s
  static const _dragSpring = SpringDescription(
    mass: 1,
    stiffness: 360,
    damping: 36,
  );

  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;
  final Map<int, TransformationController> _tx = {};

  bool _chrome = true;
  bool _zoomed = false, _zoomDetail = false, _routeReady = false;
  Animation<double>? _routeAnimation;
  bool _reduced = false;
  Offset _gestureDelta = Offset.zero;
  bool _horizontal = false, _pinching = false;
  final _offset = ValueNotifier<double>(0);
  double get _dragDy => _offset.value;

  void _moveBy(double value) {
    // Only the transform and scrim change while the pointer is moving. Rebuild
    // the page/chrome once when their interaction mode crosses its threshold.
    final wasHidden = _dragDy.abs() >= 8;
    _offset.value = value;
    if (wasHidden != (value.abs() >= 8) && mounted) setState(() {});
  }

  bool _dragging = false;
  bool _dismissing = false, _closeAfterZoom = false, _revoked = false;

  late final AnimationController _settle;

  late final AnimationController _zoomAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  Animation<Matrix4>? _zoomTween;
  Offset _doubleTapPos = Offset.zero;

  TransformationController _ctl(int i) =>
      _tx.putIfAbsent(i, () => TransformationController());

  @override
  void initState() {
    super.initState();
    // Create while mounted; a viewer can be removed at any time, even if no
    // drag ever initialized its spring before the ticker's dispose callback.
    _settle = AnimationController.unbounded(vsync: this)
      ..addListener(() => _moveBy(_settle.value))
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _moveBy(0);
      });
    _zoomAnim.addListener(() {
      final t = _zoomTween;
      if (t != null) _ctl(_index).value = t.value;
    });
    _zoomAnim.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _updateZoomed(detail: true);
        _finishZoomClose();
      }
    });
    widget.access?.addListener(_checkAccess);
    if (widget.access?.value == false) {
      _revoked = true;
      _closeRevoked();
    }
  }

  void _checkAccess() {
    if (!mounted || _revoked || widget.access?.value != false) return;
    _settle.stop();
    _zoomAnim.stop();
    setState(() {
      _revoked = true;
      _dismissing = true;
    });
    _closeRevoked();
  }

  void _closeRevoked() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _revoked && (ModalRoute.isCurrentOf(context) ?? false))
        Navigator.of(context).pop();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_revoked) _closeRevoked();
    final next = ModalRoute.of(context)?.animation;
    if (next != _routeAnimation) {
      _routeAnimation?.removeStatusListener(_routeChanged);
      _routeAnimation = next;
      next?.addStatusListener(_routeChanged);
    }
    _routeReady =
        _routeReady ||
        next == null ||
        next.status == AnimationStatus.completed ||
        _reduced;
  }

  void _routeChanged(AnimationStatus status) {
    // Keep the small thumbnail until the Hero flight has actually arrived.
    // During pop keep the existing decoder; do not swap providers mid-flight.
    if (status == AnimationStatus.completed && !_routeReady && mounted) {
      setState(() => _routeReady = true);
    }
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_routeChanged);
    widget.access?.removeListener(_checkAccess);
    _pages.dispose();
    _offset.dispose();
    for (final c in _tx.values) {
      c.dispose();
    }
    _settle.dispose();
    _zoomAnim.dispose();
    super.dispose();
  }

  void _toggleChrome() {
    setState(() => _chrome = !_chrome);
  }

  double _scaleOf(int i) => _ctl(i).value.getMaxScaleOnAxis();

  void _updateZoomed({bool detail = false}) {
    final z = _scaleOf(_index) > 1.01;
    final high = z && (detail || _zoomDetail);
    if (z != _zoomed || high != _zoomDetail) {
      setState(() {
        _zoomed = z;
        _zoomDetail = high;
      });
    }
  }

  // One-finger vertical movement follows the finger. Lock only after slop;
  // horizontal PageView paging and multi-touch scaling retain their gestures.
  void _onStart(ScaleStartDetails d) {
    _settle.stop();
    _zoomAnim.stop();
    _closeAfterZoom = false;
    _updateZoomed();
    _gestureDelta = Offset.zero;
    _horizontal = false;
    _pinching = d.pointerCount > 1;
    _dragging = !_zoomed && !_pinching && _dragDy.abs() > 4;
  }

  void _onUpdate(ScaleUpdateDetails d) {
    if (d.pointerCount > 1) {
      _pinching = true;
      if (_dragging || _dragDy != 0) {
        _dragging = false;
        _animateDragBack(0);
      }
      _updateZoomed();
      return;
    }
    if (_pinching || _zoomed) {
      _updateZoomed();
      return;
    }
    _gestureDelta += d.focalPointDelta;
    if (!_dragging && !_horizontal && _gestureDelta.distance > 6) {
      if (_gestureDelta.dy.abs() > _gestureDelta.dx.abs() * 1.18) {
        setState(() => _dragging = true);
        _moveBy(_dragDy + _gestureDelta.dy);
        return;
      } else if (_gestureDelta.dx.abs() > _gestureDelta.dy.abs()) {
        _horizontal = true;
      }
    }
    if (_dragging) _moveBy(_dragDy + d.focalPointDelta.dy);
  }

  void _onEnd(ScaleEndDetails d) {
    _updateZoomed(detail: true);
    final h = MediaQuery.sizeOf(context).height;
    final vy = d.velocity.pixelsPerSecond.dy;
    final far = _dragDy.abs() > h * _dismissDistanceFraction;
    final fling =
        _dragDy.abs() > 16 &&
        vy.abs() > _dismissVelocity &&
        vy.sign == _dragDy.sign;
    final dragging = _dragging;
    if (_dragging) setState(() => _dragging = false);
    if (dragging && !_pinching && (far || fling)) {
      _dismiss();
    } else if (_dragDy != 0) {
      _animateDragBack(vy);
    }
  }

  void _animateDragBack(double velocity) {
    if (_reduced) {
      _settle.stop();
      _moveBy(0);
      return;
    }
    _settle.animateWith(
      SpringSimulation(
        _dragSpring,
        _dragDy,
        0,
        velocity.clamp(-2400.0, 2400.0),
        tolerance: const Tolerance(distance: .2, velocity: 4),
      ),
    );
  }

  void _finishZoomClose() {
    if (!_closeAfterZoom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _closeAfterZoom && !_zoomed) {
        _closeAfterZoom = false;
        _dismiss();
      }
    });
  }

  void _dismiss() {
    if (_dismissing) return;
    if (_zoomed) {
      _closeAfterZoom = true;
      _resetZoom();
      return;
    }
    _dismissing = true;
    _settle.stop();
    setState(() => _chrome = false);
    Navigator.of(context).maybePop().then((popped) {
      if (!popped && mounted) {
        setState(() {
          _dismissing = false;
          _chrome = true;
        });
        _animateDragBack(0);
      }
    });
  }

  void _resetZoom() => _animateZoom(Matrix4.identity());

  void _animateZoom(Matrix4 end) {
    final ctl = _ctl(_index);
    if (_reduced) {
      ctl.value = end;
      _updateZoomed(detail: true);
      _finishZoomClose();
      return;
    }
    // The low-res image remains until this short paint transform completes.
    _zoomAnim.stop();
    _zoomTween = Matrix4Tween(
      begin: ctl.value.clone(),
      end: end,
    ).animate(_zoomAnim.drive(CurveTween(curve: Curves.easeOutCubic)));
    _zoomAnim.forward(from: 0);
    if (!_zoomed) setState(() => _zoomed = true);
  }

  void _onDoubleTap() {
    if (_scaleOf(_index) > 1.01) {
      _resetZoom();
    } else {
      const s = 2.5;
      final p = _doubleTapPos;
      final size = MediaQuery.sizeOf(context);
      final x = (-p.dx * (s - 1)).clamp(-size.width * (s - 1), 0.0);
      final y = (-p.dy * (s - 1)).clamp(-size.height * (s - 1), 0.0);
      _animateZoom(
        Matrix4.identity()
          ..translate(x, y)
          ..scale(s),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_revoked)
      return const ColoredBox(
        key: Key('media-revoked-black'),
        color: Colors.black,
      );
    final chromeVisible = _chrome && _dragDy.abs() < 8;

    return PopScope(
      canPop: !_zoomed,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _dismissing = true;
          _settle.stop();
        } else if (_zoomed && !_dismissing) {
          _resetZoom();
        }
      },
      child: ValueListenableBuilder<double>(
        valueListenable: _offset,
        builder: (_, dy, child) => Material(
          color: Colors.black.withValues(
            alpha: (1 - dy.abs() / (MediaQuery.sizeOf(context).height * .66))
                .clamp(0.08, 1.0),
          ),
          child: child,
        ),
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
                _zoomAnim.stop();
                _ctl(_index).value = Matrix4.identity();
                setState(() {
                  _index = i;
                  _zoomed = false;
                  _zoomDetail = false;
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
            if (widget.images.length > 1)
              Positioned(
                left: 0,
                right: 0,
                bottom:
                    MediaQuery.paddingOf(context).bottom +
                    ((widget.actions != null ||
                            widget.actionsListenable != null)
                        ? 68.0
                        : 12.0),
                child: _fade(visible: chromeVisible, child: _filmstrip()),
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

  Widget _filmstrip() {
    final count = widget.images.length;
    if (count > 8) return const SizedBox.shrink();
    return Center(
      child: LayoutBuilder(
        builder: (ctx, c) {
          final step = math.min(52.0, (c.maxWidth - 16) / count),
              width = math.min(52.0, (c.maxWidth - 16) / count) - 6;
          return SizedBox(
            width: step * count,
            height: 56,
            child: Stack(
              children: [
                Row(
                  children: [
                    for (var i = 0; i < count; i++)
                      Semantics(
                        button: true,
                        selected: i == _index,
                        label: '跳到第 ${i + 1} 张照片',
                        child: Tooltip(
                          message: '第 ${i + 1} 张',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(7),
                            splashColor: Colors.transparent,
                            highlightColor: Colors.transparent,
                            onTap: () {
                              if (_zoomed)
                                _ctl(_index).value = Matrix4.identity();
                              if (_reduced)
                                _pages.jumpToPage(i);
                              else
                                _pages.animateToPage(
                                  i,
                                  duration: const Duration(milliseconds: 230),
                                  curve: Curves.easeOutCubic,
                                );
                            },
                            child: ShellContact(
                              radius: 6,
                              feedbackInsets: const EdgeInsets.symmetric(
                                horizontal: 3,
                                vertical: 7,
                              ),
                              paintInkOverChild: true,
                              tint: Colors.white.withValues(alpha: .14),
                              child: SizedBox(
                                width: step,
                                height: 52,
                                child: Center(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(5),
                                    child: SizedBox(
                                      width: width,
                                      height: 38,
                                      child: BoundedPhoto(
                                        image: _viewerImage(widget.images[i]),
                                        fit: BoxFit.cover,
                                        animateGif: false,
                                        showGifControls: false,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                Positioned(
                  left: 3,
                  top: 50,
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _pages,
                      child: Container(
                        width: width,
                        height: 2,
                        color: Colors.white,
                      ),
                      builder: (_, child) {
                        final page =
                            _reduced ||
                                !_pages.hasClients ||
                                !_pages.position.haveDimensions
                            ? _index.toDouble()
                            : (_pages.page ?? _index.toDouble()).clamp(
                                0.0,
                                count - 1.0,
                              );
                        return Transform.translate(
                          key: const Key('viewer-live-index'),
                          offset: Offset(step * page, 0),
                          child: child,
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _fade({required bool visible, required Widget child}) {
    final chrome = AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: _reduced ? Duration.zero : const Duration(milliseconds: 150),
      child: child,
    );
    final route = _routeAnimation;
    // Navigation bars arrive only near the end of the photograph's expansion.
    // Avoid two sets of translucent icons fighting over the underlying feed.
    return IgnorePointer(
      ignoring: !visible || !_routeReady,
      child: _reduced || route == null
          ? chrome
          : FadeTransition(
              opacity: route.drive(
                CurveTween(
                  curve: const Interval(.55, 1, curve: Curves.easeOut),
                ),
              ),
              child: chrome,
            ),
    );
  }

  Widget _page(int i) {
    final tags = widget.photoTags;
    final tagged = tags != null && i < tags.length
        ? tags[i]
        : (i == widget.initialIndex ? widget.heroTag : null);
    final tag =
        tagged ??
        (widget.heroTag == null && widget.postId != null
            ? xImageHeroTag(widget.postId!, i)
            : null);
    final source = !_routeReady && tagged is PhotoHeroTag
        ? (widget.initialPreview ?? tagged.thumbnail)
        : _viewerImage(widget.images[i]);
    final img = BoundedPhoto(
      key: ValueKey(widget.images[i]),
      image: source,
      fit: BoxFit.contain,
      tier: i == _index && _zoomDetail ? PhotoTier.zoom : PhotoTier.viewer,
      gaplessPlayback: true,
      animateGif: i == _index,
      errorBuilder: (_, __, ___) => const Icon(
        Icons.broken_image_outlined,
        color: Colors.white38,
        size: 48,
      ),
    );
    // A stable viewer-sized endpoint; the shuttle's crop converges onto the
    // contained image without having to wait for a full-resolution decode.
    Widget content = SizedBox.expand(child: img);
    if (tag != null && !_reduced && i == _index) {
      content = Hero(
        tag: tag,
        transitionOnUserGestures: true,
        createRectTween: (begin, end) => RectTween(begin: begin, end: end),
        flightShuttleBuilder: mediaPhotoShuttle,
        child: MediaPhotoEndpoint(
          provider: source,
          fit: BoxFit.contain,
          radius: 0,
          access: widget.access,
          child: content,
        ),
      );
    }
    // Drag offset applies only to the current page.
    if (i == _index) {
      content = ValueListenableBuilder<double>(
        valueListenable: _offset,
        child: content,
        builder: (_, dy, child) => Transform.translate(
          key: const ValueKey('photo-drag-transform'),
          offset: Offset(0, dy),
          child: Transform.scale(
            scale: _reduced
                ? 1
                : (1 - dy.abs() / MediaQuery.sizeOf(context).height * .22)
                      .clamp(.82, 1.0),
            child: child,
          ),
        ),
      );
    }
    return Listener(
      onPointerCancel: (_) {
        _pinching = true;
        if (_dragging) setState(() => _dragging = false);
        if (_dragDy != 0) _animateDragBack(0);
      },
      child: GestureDetector(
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
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.index,
    required this.total,
    required this.onClose,
    this.onMore,
  });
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
            Text(
              '${index + 1}/$total',
              style: const TextStyle(
                fontFamily: kXFont,
                fontFamilyFallback: kXFontFallback,
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          const Spacer(),
          if (onMore != null)
            _RoundButton(icon: Icons.more_horiz, onTap: onMore!, tooltip: '更多')
          else
            const SizedBox(width: 48),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
  });
  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) => MediaIconContact(
    tooltip: tooltip,
    onPressed: onTap,
    onMedia: true,
    disc: _VColors.buttonBg,
    icon: Icon(icon, size: 22),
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
            label: '回复',
          ),
          _Act(
            icon: Icons.repeat,
            count: a.repostCount,
            active: a.reposted,
            activeColor: _VColors.repost,
            onTap: a.onRepost,
            label: '转发',
          ),
          _Act(
            icon: a.liked ? Icons.favorite : Icons.favorite_border,
            count: a.likeCount,
            active: a.liked,
            activeColor: _VColors.like,
            onTap: a.onLike,
            label: '喜欢',
            pop: true,
          ),
          _Act(
            icon: Icons.bar_chart,
            count: a.viewCount,
            onTap: null,
            label: '浏览',
          ),
          _Act(
            icon: a.bookmarked ? Icons.bookmark : Icons.bookmark_border,
            count: 0,
            active: a.bookmarked,
            activeColor: _VColors.bookmark,
            onTap: a.onBookmark,
            label: '收藏',
          ),
          _Act(icon: Icons.ios_share, count: 0, onTap: a.onShare, label: '分享'),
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
    final Widget ic = pop || label == '收藏'
        ? SizedBox.square(
            dimension: 22,
            child: ReactionGlyph(
              active: active,
              bookmark: label == '收藏',
              size: 20,
              neutral: _VColors.icon,
              accent: activeColor,
            ),
          )
        : Icon(icon, size: 20, color: c);
    final txt = xViewerCount(count);
    return Semantics(
      button: onTap != null,
      label: txt.isEmpty ? label : '$label，$txt',
      onTap: onTap,
      toggled: const ['喜欢', '转发', '收藏'].contains(label) ? active : null,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        radius: 22,
        customBorder: const StadiumBorder(),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: ShellContact(
          enabled: onTap != null,
          tint: Colors.white.withValues(alpha: .16),
          radius: 18,
          feedbackInsets: const EdgeInsets.symmetric(vertical: 6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ic,
                  if (txt.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    Text(
                      txt,
                      style: TextStyle(
                        fontFamily: kXFont,
                        fontFamilyFallback: kXFontFallback,
                        color: c,
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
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
  Widget build(BuildContext context) => MediaPhotoAnchor(
    image: _viewerImage(images[index]),
    radius: 0,
    onOpen: (tag) => XImageViewer.open(
      context,
      images: images,
      initialIndex: index,
      postId: postId,
      heroTag: tag,
      actions: actions,
      actionsListenable: actionsListenable,
      onMore: onMore,
    ),
    child: BoundedPhoto(image: _viewerImage(images[index]), fit: fit),
  );
}

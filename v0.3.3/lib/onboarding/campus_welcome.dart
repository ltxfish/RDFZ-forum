import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:tweaxy/brand/rdfz_mark.dart';
import 'package:tweaxy/splash/splash_reveal.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';
import 'package:tweaxy/theme/x_theme.dart';

/// A brand-led editorial introduction: actual school mark, real privacy
/// copy and one open entry action. The same two genuine contours articulate
/// with the real pager; no mock content cards or decorative artwork.
class CampusWelcome extends StatefulWidget {
  const CampusWelcome({
    super.key,
    required this.onComplete,
    required this.onSkip,
    this.onThemeToggle,
    this.production = false,
  });

  final VoidCallback onComplete;
  final VoidCallback onSkip;
  final ValueChanged<Offset>? onThemeToggle;
  final bool production;

  @override
  State<CampusWelcome> createState() => _CampusWelcomeState();
}

class _WelcomePage {
  const _WelcomePage(this.title, this.body, this.note);
  final String title, body, note;
}

const _pages = <_WelcomePage>[
  _WelcomePage('人大附中论坛', '从本班出发，向整个校园交流。', '非校方运营的校园社区\n当前为本机体验版'),
  _WelcomePage('本班交流', '班内分享、讨论和收藏，无需预审。', '同班讨论不会自动公开到全校。'),
  _WelcomePage('全校投稿', '先留在本班，审核通过后仅公开正文。', '当前未连接审核服务。'),
];

const _productionPages = <_WelcomePage>[
  _WelcomePage('人大附中论坛', '从本班出发，向整个校园交流。', '非校方运营的校园社区'),
  _WelcomePage('本班交流', '分享、讨论与收藏。', '同班讨论按实际权限展示。'),
  _WelcomePage('全校投稿', '让更多同学看到你的分享。', '全校投稿须经审核。'),
];

class _CampusWelcomeState extends State<CampusWelcome> {
  List<_WelcomePage> get _visiblePages =>
      widget.production ? _productionPages : _pages;
  final _pagesController = PageController();
  final _themeAnchor = GlobalKey();
  int _index = 0;

  void _select(int index) {
    if (!_pagesController.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pagesController.jumpToPage(index);
    } else {
      final travel = (index - _pagePosition).abs();
      _pagesController.animateToPage(
        index,
        duration: Duration(
          milliseconds: (145 + 95 * travel).round().clamp(145, 320),
        ),
        curve: SceneMotion.routeTravel,
      );
    }
  }

  double get _pagePosition =>
      _pagesController.hasClients && _pagesController.position.haveDimensions
      ? (_pagesController.page ?? _index.toDouble())
      : _index.toDouble();
  void _toggleTheme() {
    final box = _themeAnchor.currentContext?.findRenderObject();
    if (box is RenderBox) {
      widget.onThemeToggle?.call(
        box.localToGlobal(box.size.center(Offset.zero)),
      );
    }
  }

  @override
  void dispose() {
    _pagesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = CampusPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 21;
    return Scaffold(
      key: const Key('campus-welcome'),
      backgroundColor: palette.background,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  if (widget.onThemeToggle != null)
                    Tooltip(
                      message: '切换显示主题',
                      child: _EditorialControl(
                        actionKey: const Key('welcome-theme'),
                        onPressed: _toggleTheme,
                        radius: 20,
                        feedbackSize: const Size.square(40),
                        minSize: const Size.square(48),
                        child: SizedBox.square(
                          key: _themeAnchor,
                          dimension: 24,
                          child: CustomPaint(
                            painter: _ThemeHalfPainter(
                              ink: palette.primaryText,
                              dark: palette.isDark,
                            ),
                          ),
                        ),
                      ),
                    ),
                  const Spacer(),
                  _EditorialControl(
                    actionKey: const Key('welcome-skip'),
                    onPressed: widget.onSkip,
                    radius: 24,
                    feedbackInsets: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 6,
                    ),
                    minSize: const Size.square(48),
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    child: Text(
                      '跳过',
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = largeText || constraints.maxHeight < 550;
                  // A measured reading group, and one aligned entry lower
                  // on the actual page. Keep the progress rail with the copy.
                  final groupHeight = compact
                      ? constraints.maxHeight
                      : math.min(constraints.maxHeight, 570.0);
                  final intro = LayoutBuilder(
                    builder: (context, field) {
                      const inset = 28.0;
                      final artSlot = math.min(
                        field.maxHeight * (compact ? .19 : .38),
                        compact ? 74.0 : 112.0,
                      );
                      final markWidth = math.min(
                        compact ? 84.0 : 116.0,
                        artSlot * .86 * RdfzMark.markW / RdfzMark.markH,
                      );
                      final markHeight =
                          markWidth * RdfzMark.markH / RdfzMark.markW;
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          Positioned(
                            left: inset,
                            top: math.max(0.0, (artSlot - markHeight) * .2),
                            width: markWidth,
                            height: markHeight,
                            child: ExcludeSemantics(
                              key: const Key('welcome-hero'),
                              child: IgnorePointer(
                                child: SplashBrandAnchor(
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      key: const Key('welcome-glyph'),
                                      painter: CampusWelcomeGlyphPainter(
                                        pager: _pagesController,
                                        page: _index,
                                        reduced: reduced,
                                        foreground: palette.primaryText,
                                        accent: palette.schoolAccent,
                                        fitted: true,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          PageView.builder(
                            key: const Key('welcome-page'),
                            controller: _pagesController,
                            physics: const PageScrollPhysics(),
                            onPageChanged: (index) =>
                                setState(() => _index = index),
                            itemCount: _visiblePages.length,
                            itemBuilder: (context, index) {
                              final page = _visiblePages[index];
                              final titleSize = compact ? 32.0 : 34.0;
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: inset,
                                ),
                                child: Column(
                                  children: [
                                    SizedBox(height: artSlot),
                                    Expanded(
                                      child: SingleChildScrollView(
                                        padding: const EdgeInsets.only(
                                          bottom: 7,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            Align(
                                              alignment: Alignment.centerLeft,
                                              child: ConstrainedBox(
                                                // Natural CJK line wrapping and true
                                                // responsive headline roles. The system
                                                // multiplier is never capped.
                                                constraints: BoxConstraints(
                                                  maxWidth:
                                                      field.maxWidth -
                                                      inset * 2,
                                                ),
                                                child: Text(
                                                  page.title,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .headlineMedium
                                                      ?.copyWith(
                                                        fontSize: titleSize,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        height: 1.12,
                                                        letterSpacing: -.7,
                                                        color:
                                                            palette.primaryText,
                                                      ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 14),
                                            Text(
                                              page.body,
                                              style: TextStyle(
                                                fontSize: 17,
                                                color: palette.primaryText,
                                                height: 1.38,
                                              ),
                                            ),
                                            const SizedBox(height: 18),
                                            Text(
                                              page.note,
                                              style: TextStyle(
                                                fontSize: 14,
                                                color: palette.secondaryText,
                                                height: 1.42,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      );
                    },
                  );
                  return Align(
                    alignment: const Alignment(0, .04),
                    child: SizedBox(
                      width: double.infinity,
                      height: groupHeight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (compact)
                            Expanded(child: intro)
                          else
                            SizedBox(height: 280, child: intro),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: SizedBox(
                                width: 144,
                                height: 48,
                                child: CustomPaint(
                                  key: const Key('welcome-flow'),
                                  painter: CampusWelcomeFlowPainter(
                                    pager: _pagesController,
                                    page: _index,
                                    reduced: reduced,
                                    palette: palette,
                                  ),
                                  // Actual controls share the painter's three
                                  // 48dp cells. Only the small ink marks paint.
                                  child: Row(
                                    children: [
                                      for (
                                        int i = 0;
                                        i < _visiblePages.length;
                                        i++
                                      )
                                        Semantics(
                                          label:
                                              '第 ${i + 1} 页，${_visiblePages[i].title}',
                                          selected: i == _index,
                                          button: true,
                                          excludeSemantics: true,
                                          onTap: () => _select(i),
                                          child: SizedBox.square(
                                            dimension: 48,
                                            child: _EditorialControl(
                                              actionKey: ValueKey(
                                                'welcome-dot-$i',
                                              ),
                                              onPressed: () => _select(i),
                                              radius: 17,
                                              minSize: const Size.square(48),
                                              feedbackSize: const Size.square(
                                                34,
                                              ),
                                              feedbackAlignment: Alignment(
                                                i == 0
                                                    ? .85
                                                    : (i == 2 ? -.85 : 0),
                                                0,
                                              ),
                                              child: AnimatedBuilder(
                                                animation: _pagesController,
                                                builder: (context, _) =>
                                                    SizedBox(
                                                      key: ValueKey(
                                                        'welcome-indicator-$i',
                                                      ),
                                                      width: _indicatorWidth(
                                                        reduced
                                                            ? _index.toDouble()
                                                            : _pagePosition,
                                                        i,
                                                      ),
                                                      height: 6,
                                                    ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (compact)
                            const SizedBox(height: 8)
                          else
                            const Spacer(),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 28),
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: _EditorialControl(
                                actionKey: const Key('welcome-complete'),
                                onPressed: widget.onComplete,
                                radius: 24,
                                minSize: const Size(0, 60),
                                feedbackSize: const Size.square(48),
                                feedbackAlignment: Alignment.centerRight,
                                tint: palette.background.withValues(alpha: .19),
                                paintInkOverChild: true,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        '进入论坛',
                                        style: TextStyle(
                                          color: palette.primaryText,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w500,
                                          height: 1.16,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Container(
                                      width: 48,
                                      height: 48,
                                      decoration: BoxDecoration(
                                        color: palette.primaryText,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Center(
                                        child: SizedBox.square(
                                          dimension: 24,
                                          child: CustomPaint(
                                            painter: _EntryArrowPainter(
                                              ink: palette.background,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

double _indicatorWidth(double position, int index) =>
    6 + 12 * (1 - (position - index).abs()).clamp(0.0, 1.0);

/// Paint the real pager selection, not illustrations of counterfeit content.
/// The actual motion coordinate is the same one as the genuine mark and the
/// selectable cells above it. No additional animation controller or rebuild.
class CampusWelcomeFlowPainter extends CustomPainter {
  CampusWelcomeFlowPainter({
    required this.pager,
    required this.page,
    required this.reduced,
    required this.palette,
  }) : super(repaint: reduced ? null : pager);

  final PageController pager;
  final int page;
  final bool reduced;
  final CampusPalette palette;

  double get position =>
      reduced || !pager.hasClients || !pager.position.haveDimensions
      ? page.toDouble()
      : (pager.page ?? page.toDouble()).clamp(0.0, 2.0);

  @override
  void paint(Canvas canvas, Size size) {
    final p = position;
    final railY = size.height / 2;
    // Three real hit cells, one visual rail. End marks sit slightly inward
    // within their own cells, never shifting the 48dp interaction boundaries.
    Offset centerFor(int i) => Offset(
      (i + .5) * size.width / 3 + (i == 0 ? 6 : (i == 2 ? -6 : 0)),
      railY,
    );
    canvas.drawLine(
      centerFor(0),
      centerFor(2),
      Paint()
        ..color = palette.strongBorder.withValues(alpha: .55)
        ..strokeWidth = .8
        ..strokeCap = StrokeCap.round,
    );
    for (var i = 0; i < 3; i++) {
      final focus = (1 - (p - i).abs()).clamp(0.0, 1.0);
      final width = _indicatorWidth(p, i);
      final height = 3.0 + focus * .1;
      final center = centerFor(i);
      final bounds = RRect.fromRectAndRadius(
        Rect.fromCenter(center: center, width: width, height: height),
        Radius.circular(height / 2),
      );
      canvas.drawRRect(
        bounds,
        Paint()
          ..color = Color.lerp(
            palette.secondaryText.withValues(alpha: .65),
            palette.primaryText,
            focus,
          )!,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CampusWelcomeFlowPainter old) =>
      old.pager != pager ||
      old.page != page ||
      old.reduced != reduced ||
      old.palette != palette;
}

/// Retain platform button semantics, focus, keyboard activation and hit
/// bounds. Only the actual visual contact shape receives the existing spring.
/// No Material Ink instance paints a second rectangular sheet.
class _EditorialControl extends StatefulWidget {
  const _EditorialControl({
    required this.actionKey,
    required this.onPressed,
    required this.child,
    required this.radius,
    required this.minSize,
    this.feedbackSize,
    this.feedbackInsets = EdgeInsets.zero,
    this.feedbackAlignment = Alignment.center,
    this.padding = EdgeInsets.zero,
    this.tint,
    this.paintInkOverChild = false,
  });
  final Key actionKey;
  final VoidCallback onPressed;
  final Widget child;
  final double radius;
  final Size minSize;
  final Size? feedbackSize;
  final EdgeInsets feedbackInsets, padding;
  final Alignment feedbackAlignment;
  final Color? tint;
  final bool paintInkOverChild;

  @override
  State<_EditorialControl> createState() => _EditorialControlState();
}

class _EditorialControlState extends State<_EditorialControl> {
  bool _focused = false;

  void _highlightChanged(FocusHighlightMode mode) {
    if (_focused && mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_highlightChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_highlightChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ElasticPress(
    tint: widget.tint ?? CampusPalette.of(context).pressed,
    focused:
        _focused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional,
    radius: widget.radius,
    scale: 1,
    feedbackSize: widget.feedbackSize,
    feedbackInsets: widget.feedbackInsets,
    feedbackAlignment: widget.feedbackAlignment,
    paintInkOverChild: widget.paintInkOverChild,
    child: TextButton(
      key: widget.actionKey,
      onPressed: widget.onPressed,
      onFocusChange: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(widget.minSize),
        padding: WidgetStatePropertyAll(widget.padding),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        foregroundColor: WidgetStatePropertyAll(
          CampusPalette.of(context).primaryText,
        ),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
      ),
      child: widget.child,
    ),
  );
}

class _ThemeHalfPainter extends CustomPainter {
  const _ThemeHalfPainter({required this.ink, required this.dark});
  final Color ink;
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * .39;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    final start = dark ? math.pi / 2 : -math.pi / 2;
    canvas.drawPath(
      Path()
        ..moveTo(center.dx, center.dy)
        ..arcTo(rect, start, math.pi, false)
        ..close(),
      Paint()..color = ink,
    );
  }

  @override
  bool shouldRepaint(covariant _ThemeHalfPainter old) =>
      old.ink != ink || old.dark != dark;
}

class _EntryArrowPainter extends CustomPainter {
  const _EntryArrowPainter({required this.ink});
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final unit = size.shortestSide / 24;
    canvas.drawPath(
      Path()
        ..moveTo(c.dx - 7 * unit, c.dy)
        ..lineTo(c.dx + 7 * unit, c.dy)
        ..moveTo(c.dx + 1 * unit, c.dy - 6 * unit)
        ..lineTo(c.dx + 7 * unit, c.dy)
        ..lineTo(c.dx + 1 * unit, c.dy + 6 * unit),
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.65 * unit
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _EntryArrowPainter old) => old.ink != ink;
}

/// Paints actual contour interpolation driven by the real PageController.
/// All geometry stays in a stable local box; only this small surface repaints.
class CampusWelcomeGlyphPainter extends CustomPainter {
  CampusWelcomeGlyphPainter({
    required this.pager,
    required this.page,
    required this.reduced,
    required this.foreground,
    required this.accent,
    this.fitted = false,
  }) : super(repaint: reduced ? null : pager);

  final PageController pager;
  final int page;
  final bool reduced;
  final bool fitted;
  final Color foreground, accent;
  static const int _sampleCount = 64;
  static const double _w = RdfzMark.markW, _h = RdfzMark.markH;

  static List<List<Offset>> _sample(Path path) => [
    for (final measure in path.computeMetrics(forceClosed: true))
      [
        for (int i = 0; i < _sampleCount; i++)
          measure
              .getTangentForOffset(measure.length * i / _sampleCount)!
              .position,
      ],
  ];

  // Only the real brand contours are used on all three pages. They move
  // inward/outward in the same small field as the reader swipes; no generic
  // speech/document glyph and no fabricated diagram of another interface.
  static final List<List<Offset>> _original = _sample(RdfzMark.markPath());

  static List<Offset> _articulate(
    List<Offset> contour,
    Offset center,
    double scale,
    Offset shift,
  ) => [for (final point in contour) center + (point - center) * scale + shift];

  static final List<List<List<Offset>>> _scenes = [
    _original,
    [
      _articulate(_original[0], const Offset(69, 81), .93, const Offset(-3, 3)),
      _articulate(
        _original[1],
        const Offset(158.5, 102),
        .93,
        const Offset(3, -3),
      ),
    ],
    [
      _articulate(_original[0], const Offset(69, 81), .90, const Offset(-5, 5)),
      _articulate(
        _original[1],
        const Offset(158.5, 102),
        .86,
        const Offset(8, -6),
      ),
    ],
  ];

  double get position {
    if (reduced || !pager.hasClients || !pager.position.haveDimensions) {
      return page.toDouble();
    }
    return (pager.page ?? page.toDouble()).clamp(0.0, 2.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final p = position;
    final lo = p.floor().clamp(0, 2);
    final hi = math.min(lo + 1, 2);
    final t = p - lo;
    // Normalised design coordinates keep every contour in the same visual
    // frame. Linear finger position is not double-eased; a swipe reverses cleanly.
    final scale =
        math.min(size.width / _w, size.height / _h) * (fitted ? 1 : .92);
    canvas.save();
    canvas.translate(
      (size.width - _w * scale) / 2,
      (size.height - _h * scale) / 2,
    );
    canvas.scale(scale);
    if (p == 0) {
      canvas.drawPath(RdfzMark.markPath(), Paint()..color = foreground);
    } else {
      for (int contour = 0; contour < 2; contour++) {
        final from = _scenes[lo][contour];
        final to = _scenes[hi][contour];
        final first = Offset.lerp(from[0], to[0], t)!;
        final path = Path()..moveTo(first.dx, first.dy);
        for (int n = 1; n < _sampleCount; n++) {
          final point = Offset.lerp(from[n], to[n], t)!;
          path.lineTo(point.dx, point.dy);
        }
        path.close();
        final color = contour == 0
            ? foreground
            : ui.Color.lerp(
                foreground,
                accent,
                ((p - 1).clamp(0.0, 1.0)) * .82,
              )!;
        canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..isAntiAlias = true,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(CampusWelcomeGlyphPainter oldDelegate) =>
      oldDelegate.pager != pager ||
      oldDelegate.page != page ||
      oldDelegate.reduced != reduced ||
      oldDelegate.fitted != fitted ||
      oldDelegate.foreground != foreground ||
      oldDelegate.accent != accent;
}

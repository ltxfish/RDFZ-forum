import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';

enum DiscoveryAction { search, copy }

/// A single menu for both the board and community lists. The real button is
/// also the origin of the reverse animation, including a mid-open reversal.
class DiscoveryMenuButton extends StatelessWidget {
  const DiscoveryMenuButton({
    super.key,
    required this.title,
    required this.onSelected,
  });

  final String title;
  final ValueChanged<DiscoveryAction> onSelected;

  Future<void> _open(BuildContext context) async {
    if (ModalRoute.isCurrentOf(context) == false) return;
    final nav = Navigator.of(context);
    final mode = MediaQuery.disableAnimationsOf(context)
        ? MotionStyle.off
        : AppearanceScope.maybeOf(context)?.motion ?? MotionStyle.vivid;
    final route = _MenuRoute(
      button: context,
      title: title,
      mode: mode,
      dismissLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    );
    final action = await nav.push(route);
    if (action == null) return;
    // The pop result is the real selection. Start its action now; the
    // anchored panel can finish closing independently without delaying use.
    if (context.mounted && ModalRoute.isCurrentOf(context) != false) {
      onSelected(action);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    style: IconButton.styleFrom(overlayColor: Colors.transparent),
    tooltip: '更多选项 · $title',
    icon: Icon(
      Icons.more_vert,
      size: 20,
      color: CampusPalette.of(context).secondaryText,
    ),
    onPressed: () => _open(context),
  );
}

class _MenuRoute extends PopupRoute<DiscoveryAction> {
  _MenuRoute({
    required this.button,
    required this.title,
    required this.mode,
    required this.dismissLabel,
  }) : super(settings: const RouteSettings(name: 'discovery-menu'));

  final BuildContext button;
  final String title, dismissLabel;
  final MotionStyle mode;

  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => dismissLabel;
  @override
  Color get barrierColor => const Color(0x1C000000);
  @override
  Duration get transitionDuration => switch (mode) {
    MotionStyle.vivid => const Duration(milliseconds: 282),
    MotionStyle.quick => const Duration(milliseconds: 180),
    MotionStyle.off => Duration.zero,
  };
  @override
  Duration get reverseTransitionDuration => switch (mode) {
    MotionStyle.vivid => const Duration(milliseconds: 198),
    MotionStyle.quick => const Duration(milliseconds: 146),
    MotionStyle.off => Duration.zero,
  };

  Offset? _lastAnchor;
  Offset _buttonCenter(Size size) {
    if (_lastAnchor != null && animation?.status == AnimationStatus.reverse) {
      return _lastAnchor!;
    }
    final target = button.mounted ? button.findRenderObject() : null;
    final overlay = navigator?.overlay?.context.findRenderObject();
    if (target is RenderBox &&
        target.attached &&
        target.hasSize &&
        overlay is RenderBox &&
        overlay.attached) {
      final point = target.localToGlobal(
        target.size.center(Offset.zero),
        ancestor: overlay,
      );
      if (point.isFinite) _lastAnchor = point;
    }
    return _lastAnchor ?? size.center(Offset.zero);
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final media = MediaQuery.of(context);
    final edge = EdgeInsets.fromLTRB(
      12 + math.max(media.padding.left, media.viewInsets.left),
      10 + math.max(media.padding.top, media.viewInsets.top),
      12 + math.max(media.padding.right, media.viewInsets.right),
      10 + math.max(media.padding.bottom, media.viewInsets.bottom),
    );
    final font = media.textScaler.scale(15);
    return LayoutBuilder(
      builder: (context, bounds) {
        final size = bounds.biggest;
        final dot = _buttonCenter(size);
        final width = math.min(
          math.max(1.0, size.width - edge.horizontal),
          (186.0 + 7 * (font - 15)).clamp(186.0, 340.0),
        );
        final left = (dot.dx - width + 24)
            .clamp(
              edge.left,
              math.max(edge.left, size.width - edge.right - width),
            )
            .toDouble();
        final anchorY = dot.dy
            .clamp(edge.top, math.max(edge.top, size.height - edge.bottom))
            .toDouble();
        final below = size.height - edge.bottom - anchorY;
        final above = anchorY - edge.top;
        final upward =
            below < 40 + 2 * math.max(50.0, font * 1.4 + 22) && above > below;
        final available = math.max(1.0, upward ? above : below);
        final gap = math.min(23.0, available * .16);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: left,
              width: width,
              top: upward ? null : anchorY,
              bottom: upward ? size.height - anchorY : null,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: available),
                child: _MenuSurface(
                  route: this,
                  anchorX: dot.dx - left,
                  upward: upward,
                  gap: gap,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Paint and clip share the exact same silhouette. Only the little menu
/// changes size on screen. Its actions have fixed layout throughout the turn.
class _Shape {
  const _Shape(this.progress, this.x, this.up, this.gap);
  final Animation<double> progress;
  final double x, gap;
  final bool up;
  RRect bounds(Size size) {
    final t = progress.value;
    final dot = Offset(x, up ? size.height : 0);
    final full = Rect.fromLTRB(
      0,
      up ? 0 : gap,
      size.width,
      up ? size.height - gap : size.height,
    );
    final rect = Rect.lerp(Rect.fromCircle(center: dot, radius: 10), full, t)!;
    return RRect.fromRectAndRadius(rect, Radius.circular(10 + 10 * t));
  }
}

class _PanelClip extends CustomClipper<RRect> {
  _PanelClip(this.shape) : super(reclip: shape.progress);
  final _Shape shape;
  @override
  RRect getClip(Size size) => shape.bounds(size);
  @override
  bool shouldReclip(_PanelClip old) => shape != old.shape;
}

class _PanelPaint extends CustomPainter {
  _PanelPaint(this.shape, this.colors) : super(repaint: shape.progress);
  final _Shape shape;
  final CampusPalette colors;
  @override
  void paint(Canvas canvas, Size size) {
    final t = shape.progress.value.clamp(0.0, 1.0);
    if (t == 0) return;
    final boundary = shape.bounds(size);
    final strength = t * t * (3 - 2 * t);
    // One local physical shadow. No full-screen backdrop blur or screenshot.
    final dark = colors.isDark;
    canvas.drawShadow(
      Path()..addRRect(boundary),
      Colors.black.withValues(alpha: (dark ? .98 : .55) * strength),
      (dark ? 14 : 11) * strength,
      false,
    );
    final fill = dark
        ? Color.lerp(colors.raisedSurface, colors.primaryText, .052)!
        : colors.background;
    final alpha = (t * 2.8).clamp(0.0, 1.0);
    canvas.drawRRect(boundary, Paint()..color = fill.withValues(alpha: alpha));
    canvas.drawRRect(
      boundary.deflate(.4),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8
        ..color = colors.primaryText.withValues(
          alpha: (dark ? .145 : .085) * alpha,
        ),
    );
  }

  @override
  bool shouldRepaint(_PanelPaint old) =>
      shape != old.shape || colors != old.colors;
}

/// The panel can expand fast enough to expose the layout of a later action
/// before that action has any visible ink. A FadeTransition by itself still
/// hit-tests a fully transparent InkWell. Match pointer and accessibility
/// availability to the *actual* item reveal; do not delay using a timer or
/// change the expanding silhouette, physical shadow, or stagger.
class _RevealedMenuAction extends StatefulWidget {
  const _RevealedMenuAction({required this.reveal, required this.child});
  final Animation<double> reveal;
  final Widget child;

  @override
  State<_RevealedMenuAction> createState() => _RevealedMenuActionState();
}

class _RevealedMenuActionState extends State<_RevealedMenuAction> {
  // A visible control is actionable as soon as any actual ink appears.
  // No invented timing/opacity threshold can slow a real action.
  late bool _ready = widget.reveal.value > 0;

  void _changed() {
    final ready = widget.reveal.value > 0;
    // Only rebuild this gate at the crossing, not on each animation tick.
    if (ready != _ready && mounted) setState(() => _ready = ready);
  }

  @override
  void initState() {
    super.initState();
    widget.reveal.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant _RevealedMenuAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reveal != widget.reveal) {
      oldWidget.reveal.removeListener(_changed);
      _ready = widget.reveal.value > 0;
      widget.reveal.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.reveal.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    excluding: !_ready,
    child: AbsorbPointer(absorbing: !_ready, child: widget.child),
  );
}

class _MenuSurface extends StatefulWidget {
  const _MenuSurface({
    required this.route,
    required this.anchorX,
    required this.upward,
    required this.gap,
  });
  final _MenuRoute route;
  final double anchorX, gap;
  final bool upward;
  @override
  State<_MenuSurface> createState() => _MenuSurfaceState();
}

class _MenuSurfaceState extends State<_MenuSurface> {
  late final CurvedAnimation _growth;
  late final List<CurvedAnimation> _items;
  @override
  void initState() {
    super.initState();
    final clock = widget.route.animation!;
    _growth = CurvedAnimation(
      parent: clock,
      curve: widget.route.mode == MotionStyle.vivid
          ? const Cubic(.24, .76, .31, 1.085)
          : Curves.easeOutCubic,
      reverseCurve: const Cubic(.34, .10, .24, 1),
    );
    _items = [
      for (final i in [0, 1])
        CurvedAnimation(
          parent: clock,
          curve: Interval(
            .14 + i * .12,
            .78 + i * .13,
            curve: Curves.easeOutCubic,
          ),
          reverseCurve: Interval(
            .35 + i * .10,
            .92 + i * .08,
            curve: Curves.easeOut,
          ),
        ),
    ];
  }

  @override
  void dispose() {
    for (final item in _items) {
      item.dispose();
    }
    _growth.dispose();
    super.dispose();
  }

  Widget _action(
    DiscoveryAction action,
    IconData icon,
    String label,
    CampusPalette p,
  ) {
    final index = widget.upward ? 1 - action.index : action.index;
    final show = _items[index];
    return FadeTransition(
      opacity: show,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset(.05, widget.upward ? .16 : -.16),
          end: Offset.zero,
        ).animate(show),
        child: _RevealedMenuAction(
          reveal: show,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              if (widget.route.isCurrent) Navigator.of(context).pop(action);
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 50),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(icon, size: 21, color: p.primaryText),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: p.primaryText,
                          fontFamily: kXFont,
                          fontFamilyFallback: kXFontFallback,
                          fontSize: 15,
                          height: 1.36,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final shape = _Shape(_growth, widget.anchorX, widget.upward, widget.gap);
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: '更多选项 · ${widget.route.title}',
      child: RepaintBoundary(
        child: CustomPaint(
          key: const ValueKey('discovery-menu-surface'),
          painter: _PanelPaint(shape, p),
          child: ClipRRect(
            key: const ValueKey('discovery-menu-clip'),
            clipper: _PanelClip(shape),
            // Anchor the contents too. During a reversal the leading icons
            // and the ink response stay inside the rounded reveal.
            child: AnimatedBuilder(
              animation: _growth,
              builder: (_, child) => Transform.scale(
                origin: Offset(widget.anchorX, 0),
                alignment: widget.upward
                    ? Alignment.bottomLeft
                    : Alignment.topLeft,
                scale: _growth.value,
                child: child,
              ),
              child: Padding(
                padding: EdgeInsets.only(
                  top: widget.upward ? 0 : widget.gap,
                  bottom: widget.upward ? widget.gap : 0,
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: SingleChildScrollView(
                    primary: false,
                    padding: const EdgeInsets.all(5),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _action(
                          DiscoveryAction.search,
                          Icons.search_rounded,
                          '搜索相关帖子',
                          p,
                        ),
                        FadeTransition(
                          opacity: _items[1],
                          child: Divider(
                            height: 1,
                            thickness: .6,
                            indent: 46,
                            endIndent: 11,
                            color: p.divider,
                          ),
                        ),
                        _action(
                          DiscoveryAction.copy,
                          Icons.content_copy_rounded,
                          '复制名称',
                          p,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// X-style compose FAB with speed-dial menu for 人大附中论坛 (RDFZ Forum 0.3.0).
// Drop at: lib/widgets/x_compose_fab.dart
//
// Measured from X Android scroll recording ref/v2full (1080x2400, DPR ≈ 2.75):
//   diameter 156px → 56dp, right margin 45px → 16dp,
//   bottom 48px (17.5dp) above the nav bar top when the bar is shown (f001),
//   bottom 46px (16.7dp) above the screen bottom when the bar is hidden (f008),
//   colour (29,155,240) = #1D9BF0, white "+" ≈ 22dp, stroke ≈ 2.2dp.
// The FAB itself never hides; it rides down with the bar (f005→f008).
//
// Self-contained (flutter SDK only). Integrator may swap local colours for
// XColors from package:tweaxy/theme/x_theme.dart.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'x_bottom_nav.dart' show XNavDims;
import 'package:tweaxy/theme/x_theme.dart' show kXFont, kXFontFallback;

class XFabDims {
  XFabDims._();
  static const double diameter = 56;
  static const double margin = 16;
  static const double miniDiameter = 40;
  static const double miniGap = 18; // vertical gap between mini buttons
  static const double plusSize = 22;
}

class _FabColors {
  static const Color blue = Color(0xFF1D9BF0);
  static const Color onBlue = Colors.white;
  static const Color scrim = Color(0xE6000000); // X dark: near-black dim
  static const Color miniBg = Color(0xFF000000);
  static const Color miniBorder = Color(0xFF536471);
  static const Color miniIcon = Color(0xFF1D9BF0);
  static const Color label = Color(0xFFE7E9EA);
}

/// One secondary action in the speed dial (shown above the main button).
class XFabAction {
  const XFabAction({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
}

/// Positions the FAB according to the nav-bar visibility. Put it in a Stack
/// that covers the whole screen (above the feed, above the bottom nav).
///
/// ```dart
/// Stack(children: [
///   feed,
///   Align(alignment: Alignment.bottomCenter,
///         child: XBottomNav(currentIndex: i, onTap: go, visibility: v)),
///   XComposeFab(navVisibility: v, onCompose: openComposer, actions: [...]),
/// ])
/// ```
class XComposeFab extends StatefulWidget {
  const XComposeFab({
    super.key,
    required this.onCompose,
    this.actions = const <XFabAction>[],
    this.navVisibility = 1.0,
    this.mainLabel = '发帖',
    this.expandOnTap = true,
  });

  /// Opens the composer (main action, "发帖").
  final VoidCallback onCompose;

  /// Secondary actions, listed bottom→top above the main button.
  /// Suggested for the forum: [照片] (compose with image picker) and
  /// [创建群组]. X shows 直播 / 空间 / 照片 here.
  final List<XFabAction> actions;

  /// Same value as passed to XBottomNav.visibility (1 shown … 0 hidden).
  final double navVisibility;
  final String mainLabel;

  /// true (X behaviour): first tap opens the speed dial, tapping the main
  /// button again composes. Long-press always composes directly.
  /// false or no actions: tap composes immediately.
  final bool expandOnTap;

  @override
  State<XComposeFab> createState() => _XComposeFabState();
}

class _XComposeFabState extends State<XComposeFab>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 160),
  );
  OverlayEntry? _entry;

  bool get _hasMenu => widget.expandOnTap && widget.actions.isNotEmpty;

  @override
  void dispose() {
    _entry?.remove();
    _c.dispose();
    super.dispose();
  }

  void _open() {
    if (_entry != null) return;
    _entry = OverlayEntry(builder: _buildMenu);
    Overlay.of(context).insert(_entry!);
    _c.forward();
  }

  Future<void> _close() async {
    await _c.reverse();
    _entry?.remove();
    _entry = null;
  }

  void _onMainTap() {
    if (!_hasMenu) {
      widget.onCompose();
    } else if (_entry == null) {
      _open();
    } else {
      _close();
      widget.onCompose();
    }
  }

  double _bottomOffset(BuildContext context) {
    final double inset = MediaQuery.paddingOf(context).bottom;
    final double v = widget.navVisibility.clamp(0.0, 1.0);
    // shown: above the bar; hidden: above the system inset.
    return inset + XFabDims.margin + XNavDims.barHeight * v;
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: XFabDims.margin,
      bottom: _bottomOffset(context),
      child: _MainButton(
        animation: _c,
        onTap: _onMainTap,
        onLongPress: widget.onCompose,
        semanticsLabel: widget.mainLabel,
      ),
    );
  }

  Widget _buildMenu(BuildContext overlayContext) {
    final double bottom = _bottomOffset(context);
    final List<XFabAction> acts = widget.actions;
    return AnimatedBuilder(
      animation: _c,
      builder: (BuildContext ctx, _) {
        final double t = Curves.easeOutCubic.transform(_c.value);
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _close,
                child: ColoredBox(
                  color: _FabColors.scrim.withValues(
                    alpha: _FabColors.scrim.a * t,
                  ),
                ),
              ),
            ),
            for (int i = 0; i < acts.length; i++)
              Positioned(
                right:
                    XFabDims.margin +
                    (XFabDims.diameter - XFabDims.miniDiameter) / 2,
                bottom:
                    bottom +
                    XFabDims.diameter +
                    XFabDims.miniGap +
                    i * (XFabDims.miniDiameter + XFabDims.miniGap),
                child: Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, 24 * (1 - t) * (i + 1)),
                    child: _MiniAction(
                      action: acts[i],
                      onTap: () {
                        _close();
                        acts[i].onTap();
                      },
                    ),
                  ),
                ),
              ),
            // Label next to the main button + a copy of it above the scrim.
            Positioned(
              right: XFabDims.margin,
              bottom: bottom,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Opacity(
                    opacity: t,
                    child: Text(widget.mainLabel, style: _labelStyle),
                  ),
                  const SizedBox(width: 16),
                  _MainButton(
                    animation: _c,
                    onTap: _onMainTap,
                    onLongPress: widget.onCompose,
                    semanticsLabel: widget.mainLabel,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

const TextStyle _labelStyle = TextStyle(fontFamily: kXFont, fontFamilyFallback: kXFontFallback, 
  color: _FabColors.label,
  fontSize: 17,
  fontWeight: FontWeight.w700,
  decoration: TextDecoration.none,
);

class _MainButton extends StatelessWidget {
  const _MainButton({
    required this.animation,
    required this.onTap,
    required this.onLongPress,
    required this.semanticsLabel,
  });

  final Animation<double> animation;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticsLabel,
      child: Material(
        color: _FabColors.blue,
        shape: const CircleBorder(),
        elevation: 4,
        shadowColor: Colors.black,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          onLongPress: onLongPress,
          child: SizedBox.square(
            dimension: XFabDims.diameter,
            child: AnimatedBuilder(
              animation: animation,
              builder: (BuildContext context, _) {
                final double t = animation.value;
                // "+" turns and cross-fades into the compose (feather) glyph.
                return Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    Opacity(
                      opacity: 1 - t,
                      child: Transform.rotate(
                        angle: t * math.pi / 2,
                        child: const CustomPaint(
                          size: Size.square(XFabDims.plusSize),
                          painter: _PlusPainter(),
                        ),
                      ),
                    ),
                    Opacity(
                      opacity: t,
                      child: Transform.rotate(
                        angle: (t - 1) * math.pi / 2,
                        child: const CustomPaint(
                          size: Size.square(24),
                          painter: _FeatherPainter(),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniAction extends StatelessWidget {
  const _MiniAction({required this.action, required this.onTap});
  final XFabAction action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(action.label, style: _labelStyle),
          const SizedBox(width: 16),
          Container(
            width: XFabDims.miniDiameter,
            height: XFabDims.miniDiameter,
            decoration: BoxDecoration(
              color: _FabColors.miniBg,
              shape: BoxShape.circle,
              border: Border.all(color: _FabColors.miniBorder, width: 1),
            ),
            child: Icon(action.icon, size: 20, color: _FabColors.miniIcon),
          ),
        ],
      ),
    );
  }
}

class _PlusPainter extends CustomPainter {
  const _PlusPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final Paint p = Paint()
      ..color = _FabColors.onBlue
      ..strokeWidth = size.width * 0.1
      ..strokeCap = StrokeCap.round;
    final double w = size.width, h = size.height;
    canvas.drawLine(Offset(w / 2, h * 0.06), Offset(w / 2, h * 0.94), p);
    canvas.drawLine(Offset(w * 0.06, h / 2), Offset(w * 0.94, h / 2), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// X's compose glyph: a feather/quill with a small "+" at top-left.
class _FeatherPainter extends CustomPainter {
  const _FeatherPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final Paint f = Paint()..color = _FabColors.onBlue;
    final Path feather = Path()
      ..moveTo(21, 3)
      ..cubicTo(14, 3.6, 9.4, 8.6, 8, 15.2)
      ..lineTo(5.2, 20.6)
      ..lineTo(6.6, 21.2)
      ..lineTo(9.2, 16.6)
      ..cubicTo(15.6, 15.6, 19.8, 10.4, 21, 3)
      ..close();
    canvas.drawPath(feather, f);
    final Paint s = Paint()
      ..color = _FabColors.onBlue
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(5, 2.8), const Offset(5, 9.2), s);
    canvas.drawLine(const Offset(1.8, 6), const Offset(8.2, 6), s);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

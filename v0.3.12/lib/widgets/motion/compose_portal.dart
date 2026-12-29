import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart';

/// Use the actual route clock for the button, editor and reverse flight.
/// The editor stays full sized, so the caret, keyboard and IME never have
/// to redo text layout inside a changing-width container.
class ComposePortal extends StatefulWidget {
  const ComposePortal({super.key, required this.progress, required this.child});
  static const routeName = '/compose/from-dock';
  final Animation<double> progress;
  final Widget child;

  // The real write has already succeeded before a portal enters this
  // registry. A new accepted root navigation may supersede only its
  // decorative reverse flight. The SDK still owns the route and editor.
  static final _returning = Expando<Set<_ComposePortalState>>();
  static void yieldAcknowledgedReturn(BuildContext context) {
    if (ModalRoute.isCurrentOf(context) != true) return;
    final navigator = Navigator.maybeOf(context);
    if (navigator == null) return;
    final portals = _returning[navigator];
    if (portals == null) return;
    for (final portal in portals.toList(growable: false)) {
      portal.yieldToNextNavigation(navigator);
    }
  }

  static void acknowledge(BuildContext context) =>
      context.findAncestorStateOfType<_ComposePortalState>()?.acknowledge();
  @override
  State<ComposePortal> createState() => _ComposePortalState();
}

class _ComposePortalState extends State<ComposePortal> {
  bool _submitted = false, _superseded = false;
  ModalRoute<dynamic>? _ackRoute;
  NavigatorState? _ackNavigator;

  void acknowledge() {
    if (_submitted || !mounted) return;
    setState(() => _submitted = true);
    final route = ModalRoute.of(context);
    final navigator = route?.navigator;
    if (route == null || navigator == null || !route.isCurrent) return;
    _ackRoute = route;
    _ackNavigator = navigator;
    (ComposePortal._returning[navigator] ??= {}).add(this);
  }

  void yieldToNextNavigation(NavigatorState owner) {
    final route = _ackRoute;
    if (!mounted ||
        !_submitted ||
        _superseded ||
        route == null ||
        !identical(route.navigator, owner) ||
        !identical(_ackNavigator, owner) ||
        route.isCurrent ||
        route.animation?.status != AnimationStatus.reverse) {
      return;
    }
    // No early pop or native editor replacement: simply stop painting its
    // already committed departure above the user's real next destination.
    setState(() => _superseded = true);
    _unregister();
  }

  void _unregister() {
    final owner = _ackNavigator;
    if (owner == null) return;
    final portals = ComposePortal._returning[owner];
    portals?.remove(this);
    if (portals?.isEmpty ?? false) ComposePortal._returning[owner] = null;
    _ackNavigator = null;
    _ackRoute = null;
  }

  @override
  void dispose() {
    _unregister();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Offstage(
    offstage: _superseded,
    // Keep the native subtree and route lifecycle intact while withholding
    // only the obsolete, durably acknowledged paint.
    child: _surface(context),
  );

  Widget _surface(BuildContext context) {
    final p = CampusPalette.of(context);
    final progress = widget.progress;
    final child = widget.child;
    // Only a committed publication closes toward the result. The aperture
    // clips the one real editor, with no screenshot or duplicate IME.
    final exit = _submitted ? ModalRoute.of(context)?.animation : null;
    if (exit != null) {
      return ClipRRect(
        key: const Key('compose-aperture'),
        clipper: _SentClip(exit, MediaQuery.viewPaddingOf(context).top + 40),
        child: ColoredBox(
          color: p.background,
          child: FadeTransition(
            opacity: exit.drive(
              CurveTween(
                curve: const Interval(.53, 1, curve: Curves.easeInCubic),
              ),
            ),
            child: ScaleTransition(
              scale: exit.drive(Tween(begin: .72, end: 1.0)),
              alignment: Alignment.topCenter,
              child: RepaintBoundary(child: child),
            ),
          ),
        ),
      );
    }
    final anchor =
        MediaQuery.viewPaddingOf(context).bottom + XDims.navBarHeight / 2;
    final reveal = ComposeAperture(progress, anchor);
    return ClipRRect(
      key: const Key('compose-aperture'),
      clipper: reveal,
      child: CustomPaint(
        foregroundPainter: _ButtonInk(reveal, p.accentFill, p.onAccent),
        child: ColoredBox(
          color: p.background,
          child: SlideTransition(
            position: progress.drive(
              Tween(begin: const Offset(0, .22), end: Offset.zero),
            ),
            child: RepaintBoundary(child: child),
          ),
        ),
      ),
    );
  }
}

class ComposeAperture extends CustomClipper<RRect> {
  ComposeAperture(this.progress, this.anchor) : super(reclip: progress);
  final Animation<double> progress;
  final double anchor;

  @override
  RRect getClip(Size size) {
    final t = progress.value.clamp(0.0, 1.0);
    if (t == 1) return RRect.fromRectAndRadius(Offset.zero & size, Radius.zero);
    final start = Offset(size.width / 2, size.height - anchor);
    // The leading edge expands faster than the trailing edge. The corners
    // open from a circle and flatten only in the last part of the journey.
    final width = 32 + (size.width - 32) * (1 - (1 - t) * (1 - t));
    final top = (start.dy - 16) * (1 - t);
    final bottom = start.dy + 16 + (anchor - 16) * t;
    final curve =
        (16 + 19 * math.sin(math.pi * t)) * ((1 - t) * 4).clamp(0.0, 1.0);
    return RRect.fromRectAndRadius(
      Rect.fromLTRB(
        (size.width - width) / 2,
        top,
        (size.width + width) / 2,
        bottom,
      ),
      Radius.circular(curve),
    );
  }

  @override
  bool shouldReclip(ComposeAperture old) =>
      old.progress != progress || old.anchor != anchor;
}

class _ButtonInk extends CustomPainter {
  _ButtonInk(this.reveal, this.ink, this.surface)
    : super(repaint: reveal.progress);
  final ComposeAperture reveal;
  final Color ink, surface;
  @override
  void paint(Canvas canvas, Size size) {
    final t = reveal.progress.value;
    if (t >= 1) return;
    final shape = reveal.getClip(size);
    final fade = (1 - t / .42).clamp(0.0, 1.0);
    if (fade > 0) {
      canvas.drawRRect(
        shape,
        Paint()..color = ink.withValues(alpha: fade * fade),
      );
      final center = shape.outerRect.center;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(math.pi * .25 * (1 - fade));
      final brush = Paint()
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = surface.withValues(alpha: fade);
      canvas.drawLine(const Offset(-7, 0), const Offset(7, 0), brush);
      canvas.drawLine(const Offset(0, -7), const Offset(0, 7), brush);
      canvas.restore();
    }
    canvas.drawRRect(
      shape.deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = ink.withValues(alpha: .25 * math.sin(math.pi * t)),
    );
  }

  @override
  bool shouldRepaint(_ButtonInk old) =>
      old.reveal.shouldReclip(reveal) ||
      old.ink != ink ||
      old.surface != surface;
}

class _SentClip extends CustomClipper<RRect> {
  _SentClip(this.clock, this.y) : super(reclip: clock);
  final Animation<double> clock;
  final double y;
  @override
  RRect getClip(Size size) {
    final t = 1 - clock.value;
    final height = const Cubic(.23, .58, .18, 1).transform(t);
    final width = const Cubic(.42, .04, .22, 1).transform(t);
    final half = (size.width - (size.width - 144) * width) * .5;
    final center = size.width * .5;
    return RRect.fromRectAndRadius(
      Rect.fromLTRB(
        center - half,
        (y - 27) * height,
        center + half,
        size.height + (y + 27 - size.height) * height,
      ),
      Radius.circular(27 * height),
    );
  }

  @override
  bool shouldReclip(_SentClip old) => old.clock != clock || old.y != y;
}

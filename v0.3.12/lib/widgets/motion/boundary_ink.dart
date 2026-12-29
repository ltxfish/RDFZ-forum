import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../../theme/x_theme.dart';

/// An edge indication only. Inherit the platform's original physics, scroll
/// bars, drag devices and keyboard behavior. No content displacement, gradient
/// or viewport screenshot, so anchors and the refresh pocket remain unchanged.
class CampusScrollBehavior extends MaterialScrollBehavior {
  const CampusScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    switch (getPlatform(context)) {
      case TargetPlatform.android:
      case TargetPlatform.fuchsia:
        return CampusBoundaryInk(direction: details.direction, child: child);
      default:
        return super.buildOverscrollIndicator(context, child, details);
    }
  }
}

class CampusBoundaryInk extends StatefulWidget {
  const CampusBoundaryInk({
    super.key,
    required this.direction,
    required this.child,
  });

  final AxisDirection direction;
  final Widget child;

  @override
  State<CampusBoundaryInk> createState() => _CampusBoundaryInkState();
}

class _BoundaryPose {
  const _BoundaryPose({
    required this.edge,
    required this.amount,
    required this.offset,
  });

  final AxisDirection edge;
  final double amount;
  final double offset;

  _BoundaryPose withAmount(double value) =>
      _BoundaryPose(edge: edge, amount: value, offset: offset);
}

class _CampusBoundaryInkState extends State<CampusBoundaryInk>
    with SingleTickerProviderStateMixin {
  final _pose = ValueNotifier<_BoundaryPose?>(null);
  AnimationController? _releaseClock;
  bool _reduce = false;
  bool _enabled = true;
  bool? _edgeAccepted;
  bool? _leading;
  double _paintOffset = 0;
  double _raw = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
    _enabled = TickerMode.of(context);
    if (!_enabled || _reduce && (_releaseClock?.isAnimating ?? false)) {
      _clear();
    }
  }

  void _clear() {
    _releaseClock?.stop();
    _pose.value = null;
    _raw = 0;
    _leading = null;
    _edgeAccepted = null;
  }

  AxisDirection _edge(bool leading) {
    // Leading is relative to the ScrollPosition, not to the screen. Reverse
    // horizontal RTL and reverse vertical lists paint at the correct edge.
    if (!leading) return widget.direction;
    return flipAxisDirection(widget.direction);
  }

  void _release() {
    _raw = 0;
    _leading = null;
    _edgeAccepted = null;
    final pose = _pose.value;
    if (pose == null) return;
    if (_reduce || !_enabled) {
      _clear();
      return;
    }
    if (_releaseClock?.isAnimating ?? false) return;
    final c = _releaseClock ??=
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 180),
        )..addListener(() {
          final p = _pose.value;
          if (p != null) {
            _pose.value = _releaseClock!.value <= 0
                ? null
                : p.withAmount(_releaseClock!.value);
          }
        });
    c.value = pose.amount;
    c.animateTo(0, curve: Curves.easeOutCubic);
  }

  bool _onScroll(ScrollNotification n) {
    if (!_enabled || n.depth != 0) return false;
    if (n is OverscrollNotification && n.overscroll.abs() > 0) {
      final leading = n.overscroll < 0;
      if (leading != _leading) {
        _releaseClock?.stop();
        _raw = 0;
        _leading = leading;
        _edgeAccepted = null;
        // Use the SDK's overscroll notification protocol: components that
        // already provide their own real boundary response (the forum's
        // leading refresh pocket, for example) may disallow this indicator.
        final permission = OverscrollIndicatorNotification(leading: leading);
        permission.dispatch(context);
        // This is the same acceptance flag consumed by SDK indicators.
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        _edgeAccepted = permission.accepted;
        _paintOffset = permission.paintOffset;
      }
      if (_edgeAccepted != true) {
        _pose.value = null;
        return false;
      }
      _releaseClock?.stop();
      final velocity = n.velocity.abs();
      // Pressure is driven by genuine rejected scroll deltas; a ballistic
      // impact gives one finite impulse. Never creates fictitious distance.
      _raw = math.min(
        160.0,
        _raw + n.overscroll.abs() + math.min(40.0, velocity / 110),
      );
      final amount = _reduce
          ? 0.55
          : (1 - math.exp(-_raw / 32)).clamp(0.12, 1.0);
      _pose.value = _BoundaryPose(
        edge: _edge(leading),
        amount: amount,
        offset: _paintOffset,
      );
      if (velocity > 0) _release();
    } else if (n is ScrollUpdateNotification ||
        n is ScrollEndNotification ||
        n is UserScrollNotification && n.direction == ScrollDirection.idle) {
      _release();
    }
    return false; // never consume an input or scroll notification
  }

  @override
  void dispose() {
    _releaseClock?.dispose();
    _pose.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: CustomPaint(
        foregroundPainter: _CampusBoundaryInkPainter(_pose, p.secondaryText),
        child: widget.child,
      ),
    );
  }
}

/// A small neutral line that flexes its length, not the viewport, when real
/// scroll pressure reaches the boundary. Paint radius and extent are bounded.
class _CampusBoundaryInkPainter extends CustomPainter {
  _CampusBoundaryInkPainter(this.pose, this.color) : super(repaint: pose);
  final ValueNotifier<_BoundaryPose?> pose;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final value = pose.value;
    if (value == null || size.isEmpty) return;
    final t = value.amount.clamp(0.0, 1.0);
    if (t <= 0) return;
    final vertical =
        value.edge == AxisDirection.up || value.edge == AxisDirection.down;
    final cross = vertical ? size.width : size.height;
    final extent = vertical ? size.height : size.width;
    final length = math.min(cross * .30, 28 + 40 * t);
    final thickness = math.min(extent, 1.6 + .8 * t);
    final margin = (4 + value.offset).clamp(
      0.0,
      math.max(0.0, extent - thickness),
    );
    final starts =
        value.edge == AxisDirection.up || value.edge == AxisDirection.left;
    final main = (starts ? margin : extent - margin - thickness).toDouble();
    final rect = vertical
        ? Rect.fromLTWH((cross - length) / 2, main, length, thickness)
        : Rect.fromLTWH(main, (cross - length) / 2, thickness, length);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(thickness / 2)),
      Paint()..color = color.withValues(alpha: .45 * t),
    );
  }

  @override
  bool shouldRepaint(_CampusBoundaryInkPainter oldDelegate) =>
      oldDelegate.pose != pose || oldDelegate.color != color;
}

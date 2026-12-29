import 'package:flutter/material.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';

/// The controller and the outer MaterialApp always own the committed theme.
/// Only its accent ink is briefly eased inside the existing live Navigator.
/// Never capture, duplicate, obscure or intercept the current route. A
/// brightness reveal, access boundary or reduced-motion change snaps to
/// the actual final theme rather than running a second theme animation.
class AccentInkTheme extends StatefulWidget {
  const AccentInkTheme({
    super.key,
    required this.brightnessReveal,
    required this.child,
  });

  final bool brightnessReveal;
  final Widget child;

  @override
  State<AccentInkTheme> createState() => _AccentInkThemeState();
}

class _AccentInkThemeState extends State<AccentInkTheme>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    value: 1,
  );
  ThemeData? _target;
  CampusPalette? _from;
  MotionStyle? _motion;
  CampusReadingSize? _reading;
  bool? _sessionActive;
  AppearanceController? _owner;
  bool _reduced = false;

  CampusPalette? _visible() {
    final goal = _target?.extension<CampusPalette>();
    final from = _from;
    if (goal == null || from == null || _clock.value >= 1) return goal;
    return goal.accentInkFrom(from, Curves.easeOutQuad.transform(_clock.value));
  }

  void _snap(ThemeData target) {
    _target = target;
    _from = null;
    if (_clock.value != 1) _clock.value = 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = Theme.of(context);
    final owner = AppearanceScope.maybeOf(context);
    final motion = owner?.motion ?? MotionStyle.vivid;
    final reading = owner?.readingSize;
    final active = owner?.localExperienceActive;
    final reduced =
        MediaQuery.disableAnimationsOf(context) || motion == MotionStyle.off;
    final previous = _target?.extension<CampusPalette>();
    final target = next.extension<CampusPalette>();
    final visible = _visible();
    final sameOwner =
        identical(_owner, owner) &&
        _sessionActive == active &&
        _reading == reading;
    final sameLayout =
        previous != null &&
        target != null &&
        previous.isDark == target.isDark &&
        previous.style == target.style &&
        previous.hasBackdrop == target.hasBackdrop;
    final changed =
        previous != null &&
        target != null &&
        (previous.accent != target.accent ||
            previous.customAccent != target.customAccent);
    final canAnimate =
        owner != null &&
        sameOwner &&
        sameLayout &&
        !reduced &&
        !widget.brightnessReveal &&
        _motion == motion;

    _owner = owner;
    _sessionActive = active;
    _motion = motion;
    _reading = reading;
    _reduced = reduced;

    if (!canAnimate || visible == null) {
      _snap(next);
      return;
    }
    if (changed) {
      // Sample the last actually displayed colour, not the previous target.
      // A rapid A→B→A therefore neither flashes B nor jumps to an endpoint.
      _from = visible;
      _target = next;
      if (visible.selectionAccent == target.selectionAccent &&
          visible.accentFill == target.accentFill &&
          visible.accentSample == target.accentSample) {
        _snap(next);
        return;
      }
      // The established glide is short but carries ink into the last part
      // of the real editor return, not just underneath the covered page.
      _clock.duration = motion.glide;
      _clock.forward(from: 0);
    } else {
      // Native preference write ACKs do not retarget or restart the clock.
      _target = next;
    }
  }

  @override
  void didUpdateWidget(covariant AccentInkTheme oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.brightnessReveal && !oldWidget.brightnessReveal) {
      final target = _target;
      if (target != null) _snap(target);
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _clock,
    child: widget.child,
    builder: (context, child) {
      final target = _target ?? Theme.of(context);
      final goal = target.extension<CampusPalette>();
      final painted = _visible();
      if (painted == null ||
          goal == null ||
          _reduced ||
          widget.brightnessReveal ||
          _clock.value >= 1) {
        return Theme(data: target, child: child!);
      }
      // Use the same actual theme factory, including descendants' Material
      // controls, so cursor, selection, preview and button ink agree. The
      // target route-motion builder remains exact (no global route timing).
      final routeBuilder =
          target.pageTransitionsTheme.builders[TargetPlatform.android];
      final routeMotion = routeBuilder is ForumPageTransitionsBuilder
          ? routeBuilder.motion
          : MotionStyle.vivid;
      final data =
          buildXTheme(
            brightness: target.brightness,
            accent: painted.accent,
            customAccent: painted.customAccent,
            style: painted.style,
            hasBackdrop: painted.hasBackdrop,
            motion: routeMotion,
            accentPaint: painted,
          ).copyWith(
            platform: target.platform,
            pageTransitionsTheme: target.pageTransitionsTheme,
          );
      return Theme(data: data, child: child!);
    },
  );
}

import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'elastic_press.dart';
import 'scene_motion.dart';

/// The root destinations are retained separately, including their existing
/// scroll-aware bars. One visual selection signal connects those bars without
/// moving their tap targets, changing route ownership, or animating offscreen pages.
enum ShellNavPart { input, dock, arrival }

typedef ShellNavAspect = (ShellNavPart, int);

class ShellNavMotion extends InheritedModel<ShellNavAspect> {
  const ShellNavMotion({
    super.key,
    required this.progress,
    required this.from,
    required this.selected,
    required this.keyboardInset,
    required this.back,
    this.returning = false,
    this.retainedDestinations = false,
    this.onDrop,
    this.arrival = const AlwaysStoppedAnimation(Offset.zero),
    required super.child,
  });

  final Animation<double> progress;
  final List<double> from;
  final int selected;
  final ShellBackRegistry back;
  final bool returning;

  /// Only the actual retained HomeShell can gate an inactive destination.
  /// Standalone/visible appearance previews continue receiving every change.
  final bool retainedDestinations;

  /// Drag weights are interpolated between real destinations, never compose.
  final void Function(int, List<double>)? onDrop;

  /// Body-only arrival. Root chrome must never change its horizontal anchor.
  final Animation<Offset> arrival;

  /// Actual root window IME inset (not the Scaffold's consumed inset).
  final double keyboardInset;

  static ShellNavMotion? maybeOf(BuildContext context) =>
      InheritedModel.inheritFrom<ShellNavMotion>(context);

  static ShellNavMotion? inputOf(BuildContext context) =>
      InheritedModel.inheritFrom<ShellNavMotion>(
        context,
        aspect: (ShellNavPart.input, -1),
      );

  static ShellNavMotion? dockOf(BuildContext context, int index) =>
      InheritedModel.inheritFrom<ShellNavMotion>(
        context,
        aspect: (ShellNavPart.dock, index),
      );

  static ShellNavMotion? arrivalOf(BuildContext context, int index) =>
      InheritedModel.inheritFrom<ShellNavMotion>(
        context,
        aspect: (ShellNavPart.arrival, index),
      );

  double weight(int index) {
    final p = SceneMotion.glide.transform(progress.value.clamp(0.0, 1.0));
    final start = from[index];
    return start + ((index == selected ? 1.0 : 0.0) - start) * p;
  }

  bool _inputChanged(ShellNavMotion old) =>
      keyboardInset != old.keyboardInset || back != old.back;

  bool _arrivalChanged(ShellNavMotion old) =>
      selected != old.selected ||
      returning != old.returning ||
      arrival != old.arrival;

  bool _dockChanged(ShellNavMotion old) =>
      selected != old.selected ||
      !identical(from, old.from) ||
      progress != old.progress ||
      onDrop != old.onDrop ||
      keyboardInset != old.keyboardInset;

  @override
  bool updateShouldNotify(ShellNavMotion old) =>
      retainedDestinations != old.retainedDestinations ||
      _inputChanged(old) ||
      _arrivalChanged(old) ||
      _dockChanged(old);

  @override
  bool updateShouldNotifyDependent(
    ShellNavMotion old,
    Set<ShellNavAspect> dependencies,
  ) {
    if (retainedDestinations != old.retainedDestinations ||
        !retainedDestinations) {
      return updateShouldNotify(old);
    }
    return dependencies.any((aspect) {
      final (part, index) = aspect;
      if (part == ShellNavPart.input) return _inputChanged(old);
      // Both real endpoints must update, including disconnecting the old
      // ticker. Other retained destinations have neither paint nor input.
      if (index != old.selected && index != selected) return false;
      return switch (part) {
        ShellNavPart.dock => _dockChanged(old),
        ShellNavPart.arrival => _arrivalChanged(old),
        ShellNavPart.input => _inputChanged(old),
      };
    });
  }
}

/// Retained tab content can arrive without moving its header or bottom bar.
/// Inactive content gets a stopped animation; the selected page owns the
/// existing short arrival clock, never a second ticker.
class ShellContentArrival extends StatelessWidget {
  const ShellContentArrival({
    super.key,
    required this.index,
    required this.child,
  });
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = ShellNavMotion.arrivalOf(context, index);
    final position =
        motion == null ||
            motion.selected != index ||
            MediaQuery.disableAnimationsOf(context) ||
            !TickerMode.of(context)
        ? const AlwaysStoppedAnimation(Offset.zero)
        : motion.arrival;
    // The translation and optional tint change on every tick. Keep them
    // between stable boundaries so neither the surrounding chrome nor the
    // stationary content has to record a new display list just to move.
    return RepaintBoundary(
      child: CustomPaint(
        foregroundPainter:
            motion?.returning == true && motion?.selected == index
            ? _ReturningTabTint(position, CampusPalette.of(context).background)
            : null,
        child: SlideTransition(
          key: ValueKey('tab-arrival-$index'),
          position: position,
          transformHitTests: false,
          child: RepaintBoundary(child: child),
        ),
      ),
    );
  }
}

/// A return to the first tab moves the list only. The dock and its live
/// tap targets stay anchored, even when the user interrupts this animation.
class _ReturningTabTint extends CustomPainter {
  _ReturningTabTint(this.position, this.color) : super(repaint: position);
  final Animation<Offset> position;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final amount = (position.value.dx.abs() * 6.2).clamp(0.0, .87);
    if (amount <= 0) return;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = color.withValues(alpha: amount),
    );
  }

  @override
  bool shouldRepaint(_ReturningTabTint old) =>
      old.position != position || old.color != color;
}

/// Root tab back is a single authoritative dispatch. An inner mode (search
/// input/results) gets first refusal, but never competes with a PageRoute.
class ShellBackRegistry {
  Object? _owner;
  bool Function()? _handler;

  void register(Object owner, bool Function() handler) {
    _owner = owner;
    _handler = handler;
  }

  void unregister(Object owner) {
    if (identical(owner, _owner)) {
      _owner = null;
      _handler = null;
    }
  }

  bool handleSearchBack() => _handler?.call() ?? false;
}

/// Consistent subtle physical response; the caller owns the tap, accessibility,
/// focus, and disabled state. No new gesture arena or persistent animation.
class ShellContact extends StatelessWidget {
  const ShellContact({
    super.key,
    required this.child,
    this.enabled = true,
    this.radius = 8,
    this.scale = .985,
    this.tint,
    this.feedbackSize,
    this.feedbackInsets = EdgeInsets.zero,
    this.feedbackAlignment = Alignment.center,
    this.paintInkOverChild = false,
    this.wholeStateLayer = false,
  });

  final Widget child;
  final bool enabled;
  final double radius, scale;
  final Color? tint;
  final Size? feedbackSize;
  final EdgeInsets feedbackInsets;
  final Alignment feedbackAlignment;
  final bool paintInkOverChild, wholeStateLayer;

  @override
  Widget build(BuildContext context) => ElasticPress(
    enabled: enabled,
    tint: tint ?? CampusPalette.of(context).pressed,
    radius: radius,
    scale: scale,
    feedbackSize: feedbackSize,
    feedbackInsets: feedbackInsets,
    feedbackAlignment: feedbackAlignment,
    paintInkOverChild: paintInkOverChild,
    wholeStateLayer: wholeStateLayer,
    child: child,
  );
}

/// Actual state transitions (empty → content or changed text), not a decorative
/// loop. No delayed semantics/hit targets, and the old label is never spoken.
class ShellStateLabel extends StatelessWidget {
  const ShellStateLabel({super.key, required this.value, required this.style});
  final String value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : SceneMotion.feedback,
    switchInCurve: Curves.easeOut,
    switchOutCurve: Curves.easeIn,
    layoutBuilder: (current, previous) => Stack(
      alignment: Alignment.center,
      children: [
        if (previous.isNotEmpty)
          ExcludeSemantics(child: IgnorePointer(child: previous.last)),
        if (current != null) current,
      ],
    ),
    child: Text(value, key: ValueKey(value), style: style),
  );
}

/// A small, finite entrance for an actually inserted state (e.g. list goes
/// empty after a deletion). Content is present instantly; animation is purely
/// visual and never fabricates a loading state.
class ShellContentReveal extends StatelessWidget {
  const ShellContentReveal({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: SceneMotion.count,
      curve: SceneMotion.snap,
      child: child,
      builder: (_, value, content) => Opacity(
        opacity: .82 + .18 * value,
        child: Transform.translate(
          offset: Offset(0, 5 * (1 - value)),
          child: content,
        ),
      ),
    );
  }
}

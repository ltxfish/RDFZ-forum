import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'elastic_press.dart';
import 'scene_motion.dart';

/// The root destinations are retained separately, including their existing
/// scroll-aware bars. One visual selection signal connects those bars without
/// moving their tap targets, changing route ownership, or animating offscreen pages.
class ShellNavMotion extends InheritedWidget {
  const ShellNavMotion({
    super.key,
    required this.progress,
    required this.from,
    required this.selected,
    required this.keyboardInset,
    required this.back,
    this.arrival = const AlwaysStoppedAnimation(Offset.zero),
    required super.child,
  });

  final Animation<double> progress;
  final List<double> from;
  final int selected;
  final ShellBackRegistry back;

  /// Body-only arrival. Root chrome must never change its horizontal anchor.
  final Animation<Offset> arrival;

  /// Actual root window IME inset (not the Scaffold's consumed inset).
  final double keyboardInset;

  static ShellNavMotion? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellNavMotion>();

  double weight(int index) {
    final p = SceneMotion.snap.transform(progress.value.clamp(0.0, 1.0));
    final start = from[index];
    return start + ((index == selected ? 1.0 : 0.0) - start) * p;
  }

  @override
  bool updateShouldNotify(ShellNavMotion oldWidget) =>
      selected != oldWidget.selected ||
      !identical(from, oldWidget.from) ||
      keyboardInset != oldWidget.keyboardInset ||
      progress != oldWidget.progress ||
      arrival != oldWidget.arrival ||
      back != oldWidget.back;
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
    final motion = ShellNavMotion.maybeOf(context);
    final position =
        motion == null ||
            motion.selected != index ||
            MediaQuery.disableAnimationsOf(context) ||
            !TickerMode.of(context)
        ? const AlwaysStoppedAnimation(Offset.zero)
        : motion.arrival;
    return SlideTransition(
      key: ValueKey('tab-arrival-$index'),
      position: position,
      transformHitTests: false,
      child: child,
    );
  }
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
  });

  final Widget child;
  final bool enabled;
  final double radius, scale;
  final Color? tint;
  final Size? feedbackSize;
  final EdgeInsets feedbackInsets;
  final Alignment feedbackAlignment;
  final bool paintInkOverChild;

  @override
  Widget build(BuildContext context) => !enabled
      ? child
      : ElasticPress(
          tint: tint ?? CampusPalette.of(context).pressed,
          radius: radius,
          scale: scale,
          feedbackSize: feedbackSize,
          feedbackInsets: feedbackInsets,
          feedbackAlignment: feedbackAlignment,
          paintInkOverChild: paintInkOverChild,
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

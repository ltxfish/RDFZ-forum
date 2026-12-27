import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Paint-only pull displacement changes screen-space visibility without
/// changing ScrollPosition.pixels (e.g. ClampingScrollPhysics at the top).
/// The subtree is stable: only consumers that explicitly observe this
/// listenable need to reconsider their own paint-space geometry.
class PullMotionScope extends InheritedWidget {
  const PullMotionScope({
    super.key,
    required this.translation,
    this.consumeReverse,
    required super.child,
  });

  final ValueListenable<double> translation;

  /// The leading pocket consumes a reverse finger delta before content
  /// scrolls. Returns the unused signed delta for normal scrolling.
  final double Function(double)? consumeReverse;

  static PullMotionScope? scopeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PullMotionScope>();

  static ValueListenable<double>? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<PullMotionScope>()
      ?.translation;

  @override
  bool updateShouldNotify(PullMotionScope oldWidget) =>
      !identical(oldWidget.translation, translation);
}

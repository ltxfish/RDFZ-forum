import 'package:flutter/material.dart';
import 'package:tweaxy/splash/splash_reveal.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';

/// Only presentation follows the existing launch clock. Native PageView
/// already supplies the horizontal channel gesture, so rows retain their
/// shared reading axis instead of adding rank-dependent parallax. Adding a
/// post, recycling a row or returning never replays the launch.
class FeedWave extends StatelessWidget {
  const FeedWave({
    super.key,
    required this.rank,
    required this.tabs,
    required this.channel,
    required this.child,
  });
  final int rank, channel;
  final TabController tabs;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final vivid =
        !MediaQuery.disableAnimationsOf(context) &&
        (AppearanceScope.maybeOf(context)?.motion ?? MotionStyle.vivid) ==
            MotionStyle.vivid;
    final launch = vivid && rank < 7 ? launchProgressOf(context) : null;
    // A single retained child prevents the tile or media from rebuilding.
    return AnimatedBuilder(
      // Keep the stable wrapper identity across launch completion.
      animation: launch ?? const AlwaysStoppedAnimation<double>(1),
      child: child,
      builder: (_, tile) {
        var y = 0.0;
        if (launch != null) {
          final start = .26 + rank * .051;
          final t = ((launch.value - start) / .43).clamp(0.0, 1.0);
          y = (24 + 4 * rank) * (1 - Curves.easeOutBack.transform(t));
        }
        return Transform.translate(offset: Offset(0, y), child: tile);
      },
    );
  }
}

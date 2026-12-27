import 'package:flutter/material.dart';
import 'scene_motion.dart';

/// A tiny confirmation on a *confirmed* control state change. Native button
/// interaction/semantics and its full-size hit area remain outside this leaf.
/// No controller is allocated for a control that never changes state.
class MediaStateGlyph extends StatefulWidget {
  const MediaStateGlyph(this.icon, {super.key, this.size, this.color});
  final IconData icon;
  final double? size;
  final Color? color;
  @override
  State<MediaStateGlyph> createState() => _MediaStateGlyphState();
}

class _MediaStateGlyphState extends State<MediaStateGlyph>
    with SingleTickerProviderStateMixin {
  AnimationController? _scale;
  bool _reduce = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduce == reduced) return;
    _reduce = reduced;
    if (reduced) {
      _scale?.stop();
      if (_scale != null) _scale!.value = 1;
    }
  }

  @override
  void didUpdateWidget(MediaStateGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_reduce || oldWidget.icon == widget.icon) return;
    final controller = _scale ??= AnimationController.unbounded(
      vsync: this,
      value: 1,
    );
    // A new confirmed state receives a brief settle. If state changes again
    // during the settle, keep the live scale rather than teleport it.
    if (!controller.isAnimating && (controller.value - 1).abs() < .001) {
      controller.value = .84;
    }
    controller.animateTo(
      1,
      duration: SceneMotion.feedback,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _scale?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(widget.icon, size: widget.size, color: widget.color);
    final scale = _scale;
    return _reduce || scale == null
        ? glyph
        : ScaleTransition(scale: scale, child: glyph);
  }
}

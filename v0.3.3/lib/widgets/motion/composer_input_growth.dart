import 'package:flutter/material.dart';

/// Whether an IME still owns candidate/preedit text. Never commit that value
/// as a forum post or a private message just because a send affordance exists.
bool composerHasComposition(TextEditingController controller) {
  final r = controller.value.composing;
  return r.isValid && !r.isCollapsed;
}

/// Use the native EditableText's actual laid-out height, never line counting,
/// font heuristics, or an alternate text surface. At the ordinary end of a
/// draft the bottom stays anchored, so the freshly inserted line stays in
/// view while the frame grows upward. Middle edits and composition immediately
/// use native geometry instead of clipping a caret on an older line.
class ComposerInputGrowth extends StatefulWidget {
  const ComposerInputGrowth({
    super.key,
    required this.controller,
    required this.child,
    this.alignment = Alignment.bottomCenter,
  });

  final TextEditingController controller;
  final Widget child;
  final AlignmentGeometry alignment;

  @override
  State<ComposerInputGrowth> createState() => _ComposerInputGrowthState();
}

class _ComposerInputGrowthState extends State<ComposerInputGrowth> {
  // Changing only the sizing wrapper must not replace the native EditableText
  // or its focus/selection state when an IME starts/ends composing.
  final _nativeKey = GlobalKey();

  bool get _safeToClip {
    final v = widget.controller.value;
    return !composerHasComposition(widget.controller) &&
        (v.text.isEmpty ||
            (v.selection.isValid &&
                v.selection.isCollapsed &&
                v.selection.extentOffset == v.text.length));
  }

  @override
  Widget build(BuildContext context) {
    // The parent owns a controller listener and passes the current value.
    // Keep a separate local listener so this remains reusable with any
    // genuine native TextField and never animates based on stale selection.
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      child: KeyedSubtree(key: _nativeKey, child: widget.child),
      builder: (context, _, child) {
        if (MediaQuery.disableAnimationsOf(context) ||
            !TickerMode.of(context) ||
            !_safeToClip) {
          return child!;
        }
        return AnimatedSize(
          duration: const Duration(milliseconds: 170),
          reverseDuration: const Duration(milliseconds: 145),
          curve: Curves.easeOutCubic,
          alignment: widget.alignment,
          clipBehavior: Clip.hardEdge,
          child: child,
        );
      },
    );
  }
}

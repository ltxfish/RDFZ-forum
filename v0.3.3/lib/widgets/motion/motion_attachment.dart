import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

/// The original forum stores a single local video OR still image. This slot
/// animates the real occupied space without inventing multi-image sorting.
///
/// Keep it mounted with both [identity] and [child] null for an empty draft
/// slot. On identity replacement the outgoing subtree is removed immediately;
/// do not continue rendering a player or provider from a discarded file.
/// The caller owns the actual file and draft state. Pass [allowSwipeRemove]
/// false for video controls or use the dedicated multi-image sorting widget.
class MotionAttachment extends StatefulWidget {
  const MotionAttachment({
    super.key,
    required this.identity,
    required this.child,
    required this.onRemove,
    this.enabled = true,
    this.allowSwipeRemove = true,
    this.topSpacing = 12,
  }) : assert((identity == null) == (child == null)),
       assert(topSpacing >= 0);

  final Object? identity;
  final Widget? child;
  final VoidCallback onRemove;
  final bool enabled;
  final bool allowSwipeRemove;
  final double topSpacing;

  @override
  State<MotionAttachment> createState() => _MotionAttachmentState();
}

class _MotionAttachmentState extends State<MotionAttachment> {
  // Preserve the real media/player subtree if the accessibility setting
  // changes while this draft is mounted.
  final _surfaceKey = GlobalKey();

  void _remove(Object actualIdentity) {
    if (mounted && widget.enabled && widget.identity == actualIdentity) {
      widget.onRemove();
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final identity = widget.identity;
    final duration = reduced
        ? Duration.zero
        : const Duration(milliseconds: 220);
    Widget surface = const SizedBox.shrink();
    if (identity != null) {
      final content = Semantics(
        customSemanticsActions: widget.enabled
            ? {
                const CustomSemanticsAction(label: '移除附件'): () =>
                    _remove(identity),
              }
            : const {},
        child: _AttachmentSlide(
          key: ValueKey(('attachment-gesture', identity)),
          enabled: widget.enabled && widget.allowSwipeRemove,
          reduced: reduced,
          onRemove: () => _remove(identity),
          child: widget.child!,
        ),
      );
      surface = Padding(
        padding: EdgeInsets.only(top: widget.topSpacing),
        child: TweenAnimationBuilder<double>(
          key: ValueKey(('attachment-surface', identity)),
          tween: Tween(begin: reduced ? 1 : 0, end: 1),
          duration: duration,
          curve: Curves.easeOutCubic,
          // Single local transform rather than rendering an entire video or
          // image into a changing offscreen opacity layer.
          builder: (context, amount, child) => Transform.scale(
            scale: .985 + amount * .015,
            alignment: Alignment.topCenter,
            child: child,
          ),
          child: content,
        ),
      );
    }
    final stable = KeyedSubtree(key: _surfaceKey, child: surface);
    // Flutter 3.32 AnimatedSize(Duration.zero) may self-invalidate during
    // performLayout. Use immediate normal layout for accessibility instead.
    if (reduced) return stable;
    return AnimatedSize(
      alignment: Alignment.topCenter,
      clipBehavior: Clip.hardEdge,
      duration: duration,
      reverseDuration: const Duration(milliseconds: 170),
      curve: Curves.easeOutCubic,
      child: stable,
    );
  }
}

/// An explicit interruptible horizontal gesture. In particular, pointer
/// cancellation after crossing the threshold must not commit deletion. A
/// high-velocity *short* flick also cannot discard an attachment by accident.
/// The same media widget stays mounted throughout drag and snap-back.
class _AttachmentSlide extends StatefulWidget {
  const _AttachmentSlide({
    super.key,
    required this.enabled,
    required this.reduced,
    required this.onRemove,
    required this.child,
  });

  final bool enabled, reduced;
  final VoidCallback onRemove;
  final Widget child;

  @override
  State<_AttachmentSlide> createState() => _AttachmentSlideState();
}

class _AttachmentSlideState extends State<_AttachmentSlide>
    with SingleTickerProviderStateMixin {
  static const double _removeThreshold = .60;
  late final AnimationController _slide = AnimationController(vsync: this);
  int _epoch = 0;
  bool _dragging = false;
  bool _feedback = false;
  // An accepted Flutter DragGestureRecognizer reports DragEnd on both
  // PointerUp and PointerCancel. Only the actual pointer lifecycle may
  // authorize deletion. Track it independently of gesture arena callbacks.
  final Set<int> _pointers = {};
  bool _released = false, _invalid = false, _caught = false;

  double _width = 1;
  TextDirection _direction = TextDirection.ltr;

  @override
  void didUpdateWidget(covariant _AttachmentSlide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.enabled && !widget.enabled) ||
        (!oldWidget.reduced && widget.reduced)) {
      // A disabled or changed interaction cannot commit a pending removal.
      _epoch++;
      _dragging = false;
      _pointers.clear();
      _released = _caught = false;
      _invalid = true;
      _slide.stop();
      _slide.value = 0;
    }
  }

  void _pointerDown(PointerDownEvent event) {
    if (_pointers.isEmpty) {
      _released = _invalid = false;
      _caught = _slide.isAnimating && _slide.value > 0;
      if (_caught) {
        _epoch++;
        _slide.stop();
      }
    }
    _pointers.add(event.pointer);
    if (_pointers.length > 1) {
      _invalid = true;
      _cancel();
    }
  }

  void _pointerUp(PointerUpEvent event) {
    if (!_pointers.remove(event.pointer)) return;
    if (_pointers.isEmpty && !_invalid) {
      _released = true;
      if (_caught && !_dragging) _settle(remove: false);
    }
  }

  void _pointerCancel(PointerCancelEvent event) {
    if (!_pointers.remove(event.pointer)) return;
    _released = false;
    _invalid = true;
    _cancel();
  }

  void _start(DragStartDetails _) {
    if (!widget.enabled || _invalid || _pointers.length != 1) return;
    _epoch++;
    _slide.stop();
    _dragging = true;
    _feedback = false;
  }

  void _update(DragUpdateDetails details) {
    if (!_dragging || !widget.enabled) return;
    final physical = details.primaryDelta ?? 0;
    final towardLeading = _direction == TextDirection.ltr
        ? -physical
        : physical;
    _slide.value = (_slide.value + towardLeading / _width).clamp(0.0, 1.0);
    if (_slide.value >= _removeThreshold && !_feedback && !widget.reduced) {
      _feedback = true;
      HapticFeedback.selectionClick();
    }
  }

  void _end(DragEndDetails _) {
    if (!_dragging) return;
    _dragging = false;
    _settle(
      remove:
          widget.enabled &&
          _released &&
          !_invalid &&
          _pointers.isEmpty &&
          _slide.value >= _removeThreshold,
    );
  }

  void _cancel() {
    _dragging = false;
    _settle(remove: false);
  }

  Future<void> _settle({required bool remove}) async {
    final current = ++_epoch;
    final target = remove ? 1.0 : 0.0;
    try {
      if (widget.reduced || (_slide.value - target).abs() < .001) {
        _slide.value = target;
      } else {
        await _slide
            .animateTo(
              target,
              duration: const Duration(milliseconds: 190),
              curve: Curves.easeOutCubic,
            )
            .orCancel;
      }
    } on TickerCanceled {
      return;
    }
    if (!mounted || current != _epoch || !widget.enabled || !remove) return;
    widget.onRemove();
    // Caller can refuse a removal if state changes. If our real media remains
    // mounted, restore it rather than leaving a permanently blank card.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && current == _epoch && _slide.value == 1) {
        _settle(remove: false);
      }
    });
  }

  @override
  void dispose() {
    _epoch++;
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    _direction = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth.isFinite
            ? constraints.maxWidth.clamp(1.0, double.infinity)
            : MediaQuery.sizeOf(context).width.clamp(1.0, double.infinity);
        final sign = _direction == TextDirection.ltr ? -1.0 : 1.0;
        return Listener(
          behavior: HitTestBehavior.deferToChild,
          onPointerDown: widget.enabled ? _pointerDown : null,
          onPointerUp: widget.enabled ? _pointerUp : null,
          onPointerCancel: widget.enabled ? _pointerCancel : null,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: widget.enabled ? _start : null,
            onHorizontalDragUpdate: widget.enabled ? _update : null,
            onHorizontalDragEnd: widget.enabled ? _end : null,
            onHorizontalDragCancel: widget.enabled ? _cancel : null,
            child: AnimatedBuilder(
              animation: _slide,
              child: widget.child,
              builder: (context, child) => ClipRect(
                child: Stack(
                  children: [
                    // Only exposed while dragging; never add duplicate
                    // accessibility content to the real attachment.
                    if (_slide.value > 0)
                      Positioned.fill(
                        child: ExcludeSemantics(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.errorContainer,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  end: 24,
                                ),
                                child: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 26,
                                  color: colors.onErrorContainer,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Transform.translate(
                      offset: Offset(sign * _width * _slide.value, 0),
                      child: child,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

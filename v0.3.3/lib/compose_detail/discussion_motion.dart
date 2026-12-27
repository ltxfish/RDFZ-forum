import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'cd_style.dart';

/// Skip AnimatedSize altogether when reduced motion is selected: a zero
/// duration size animation can re-enter RenderAnimatedSize layout in 3.32.
class DiscussionResize extends StatelessWidget {
  const DiscussionResize({
    super.key,
    required this.child,
    this.alignment = Alignment.bottomCenter,
  });
  final Widget child;
  final AlignmentGeometry alignment;
  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? child
      : AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: SceneMotion.settle,
          alignment: alignment,
          clipBehavior: Clip.hardEdge,
          child: child,
        );
}

/// One durable local reply can animate at most once. A row which never becomes
/// visible in this short window is simply painted normally when later built.
class DiscussionArrivalCue {
  DiscussionArrivalCue() {
    _expiry = Timer(const Duration(milliseconds: 480), cancel);
  }

  Timer? _expiry;
  bool _available = true;

  bool take() {
    if (!_available) return false;
    cancel();
    return true;
  }

  void cancel() {
    _available = false;
    _expiry?.cancel();
    _expiry = null;
  }
}

/// Used for the arriving reply's noninteractive text, not the action row or
/// avatar. The row has its actual final height on the first committed frame.
/// Paint alone changes; no relayout of the sliver/adjacent replies, no
/// opacity layer, no retained copy of private text.
class DiscussionArrival extends StatefulWidget {
  const DiscussionArrival({super.key, required this.child, this.cue});

  final Widget child;
  final DiscussionArrivalCue? cue;

  @override
  State<DiscussionArrival> createState() => _DiscussionArrivalState();
}

class _DiscussionArrivalState extends State<DiscussionArrival>
    with SingleTickerProviderStateMixin {
  AnimationController? _clock;
  DiscussionArrivalCue? _considered;
  bool get _canAnimate =>
      !MediaQuery.disableAnimationsOf(context) &&
      TickerMode.of(context) &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  void _consider() {
    if (!_canAnimate) {
      _clock?.stop();
      if (_clock != null) _clock!.value = 1;
    }
    final cue = widget.cue;
    if (cue == null || identical(cue, _considered)) return;
    _considered = cue;
    // Even a reduced/offstage row consumes the cue. Returning to it must not
    // replay the confirmation animation or start another ticker.
    if (!cue.take() || !_canAnimate) return;
    _clock ??= AnimationController(vsync: this, duration: SceneMotion.arrival);
    _clock!.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _consider();
  }

  @override
  void didUpdateWidget(covariant DiscussionArrival oldWidget) {
    super.didUpdateWidget(oldWidget);
    _consider();
  }

  @override
  void dispose() {
    _clock?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _ReplyArrivalPaint(progress: _clock?.view, child: widget.child);
}

/// The render proxy listens only during this one row's animation. Its
/// layout is RenderProxyBox's ordinary stable child size.
class _ReplyArrivalPaint extends SingleChildRenderObjectWidget {
  const _ReplyArrivalPaint({required this.progress, required super.child});
  final Animation<double>? progress;

  @override
  _RenderReplyArrival createRenderObject(BuildContext context) =>
      _RenderReplyArrival(progress);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderReplyArrival renderObject,
  ) {
    renderObject.progress = progress;
  }
}

class _RenderReplyArrival extends RenderProxyBox {
  _RenderReplyArrival(this._progress);
  Animation<double>? _progress;
  Animation<double>? get progress => _progress;
  set progress(Animation<double>? next) {
    if (identical(next, _progress)) return;
    if (attached) _progress?.removeListener(_changed);
    _progress = next;
    if (attached) _progress?.addListener(_changed);
    _changed();
  }

  double get _dy =>
      8 * (1 - SceneMotion.settle.transform(_progress?.value ?? 1));

  void _changed() {
    markNeedsPaint();
    // The translated text's accessibility geometry follows its paint, while
    // the independently fixed action targets do not move.
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress?.addListener(_changed);
  }

  @override
  void detach() {
    _progress?.removeListener(_changed);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final dy = _dy;
    if (dy.abs() < .01) {
      super.paint(context, offset);
      return;
    }
    // Clip only this text block, only during its short entry, so it cannot
    // cover the neighboring row or the permanently available reply actions.
    context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      (ctx, at) => super.paint(ctx, at + Offset(0, dy)),
      clipBehavior: Clip.hardEdge,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    super.applyPaintTransform(child, transform);
    transform.translate(0.0, _dy);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: Offset(0, _dy),
        position: position,
        hitTest: (result, local) =>
            super.hitTestChildren(result, position: local),
      );
}

/// The fixed 48dp outer button owns its own pointer/semantics. This small
/// glyph has one bounded paint-only clock and no loop when the draft is idle.
class DiscussionSendMark extends StatelessWidget {
  const DiscussionSendMark({
    super.key,
    required this.enabled,
    required this.idle,
    required this.active,
  });
  final bool enabled;
  final Color idle, active;

  @override
  Widget build(BuildContext context) => SendFeedbackGlyph(
    phase: SendFeedbackPhase.ready,
    enabled: enabled,
    color: active,
    idleColor: idle,
  );
}

/// Paint only the current authorized label; never preserve an outgoing
/// private label during a transition.
class DiscussionValue extends StatelessWidget {
  const DiscussionValue({super.key, required this.value, required this.style});
  final String value;
  final TextStyle style;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context))
      return Text(value, style: style);
    return TweenAnimationBuilder<double>(
      key: ValueKey(value),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 170),
      curve: SceneMotion.settle,
      child: Text(value, style: style),
      builder: (_, x, child) => ClipRect(
        child: Transform.translate(
          offset: Offset(0, (1 - x) * 5),
          child: child,
        ),
      ),
    );
  }
}

class DiscussionAudience extends StatelessWidget {
  const DiscussionAudience({
    super.key,
    required this.label,
    required this.public,
  });
  final String label;
  final bool public;
  @override
  Widget build(BuildContext context) {
    final c = CdColors.of(context);
    final child = Row(
      children: [
        Icon(
          public ? Icons.public : Icons.lock_outline,
          size: 15,
          color: c.muted,
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            style: CdText.of(context).muted.copyWith(fontSize: 14),
          ),
        ),
      ],
    );
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<Color?>(
      key: ValueKey(label),
      tween: ColorTween(
        begin: c.blue.withValues(alpha: .13),
        end: Colors.transparent,
      ),
      duration: const Duration(milliseconds: 280),
      curve: SceneMotion.settle,
      child: child,
      builder: (_, color, child) => DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(6),
        ),
        child: child,
      ),
    );
  }
}

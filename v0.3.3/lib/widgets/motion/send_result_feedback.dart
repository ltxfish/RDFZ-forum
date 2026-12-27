// One route-owned, truthful, non-modal confirmation for an actual write.
// No delayed/fabricated result, no full-screen blur or input interception.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';

enum SendOutcomePhase { loading, success, failure }

/// Visual verbs describe the operation whose real result drives the handle.
/// Offline application fixtures have a saved application, not a server ACK.
/// Authenticated transports may select submit/send only on their real path.
enum SendOutcomeIntent {
  publish,
  reply,
  localSave,
  schoolApplication,
  applicationSubmit,
  messageSend;

  String label(SendOutcomePhase phase) {
    if (phase == SendOutcomePhase.loading) return '正在加载';
    final ok = phase == SendOutcomePhase.success;
    return switch (this) {
      publish => ok ? '发布成功' : '发布失败',
      reply => ok ? '回复成功' : '回复失败',
      localSave => ok ? '保存成功' : '保存失败',
      schoolApplication => ok ? '申请已保存' : '申请失败',
      applicationSubmit => ok ? '提交成功' : '提交失败',
      messageSend => ok ? '发送成功' : '发送失败',
    };
  }
}

final _outcomes = Expando<_OutcomeHost>('forum-send-outcome');

/// A token is created only when the caller is about to perform its real
/// async operation. Latest intent wins; old completions cannot replace a
/// newer pending write or be shown in another route/account.
class SendOutcomeHandle {
  SendOutcomeHandle._(this._host, this._token, this._route);
  final _OutcomeHost _host;
  final Object _token;
  final Route<dynamic>? _route;

  static SendOutcomeHandle? begin(
    BuildContext context, {
    required String message,
    String? semanticLabel,
    bool localReceipt = false,
    SendOutcomeIntent intent = SendOutcomeIntent.localSave,
  }) {
    final nav = Navigator.maybeOf(context);
    final overlay = nav?.overlay;
    final route = ModalRoute.of(context);
    if (overlay == null ||
        !overlay.mounted ||
        (route != null && !route.isCurrent)) {
      return null;
    }
    final host = _outcomes[overlay] ??= _OutcomeHost(overlay);
    final token = host.begin(
      route,
      _OutcomeData(
        phase: SendOutcomePhase.loading,
        message: message,
        semanticLabel: semanticLabel ?? message,
        localReceipt: localReceipt,
        intent: intent,
      ),
    );
    return SendOutcomeHandle._(host, token, route);
  }

  /// For a destination route which receives an already completed, durable
  /// operation (e.g. the actual newly created community). The drawing starts
  /// its ring-to-check transition from the known result, never pretends a
  /// second write is pending.
  static SendOutcomeHandle? showResult(
    BuildContext context, {
    required String message,
    bool success = true,
    String? semanticLabel,
    SendOutcomeIntent intent = SendOutcomeIntent.localSave,
    Duration duration = const Duration(milliseconds: 1600),
  }) {
    final h = begin(
      context,
      message: message,
      semanticLabel: semanticLabel,
      intent: intent,
    );
    if (success) {
      h?.succeed(message, semanticLabel: semanticLabel, duration: duration);
    } else {
      h?.fail(message, semanticLabel: semanticLabel, duration: duration);
    }
    return h;
  }

  bool get isTerminal => _host.isTerminal(_token);

  void succeed(
    String message, {
    String? semanticLabel,
    Duration duration = const Duration(milliseconds: 1600),
  }) => _host.finish(
    _token,
    SendOutcomePhase.success,
    message,
    semanticLabel ?? message,
    duration,
  );

  void fail(
    String message, {
    String? semanticLabel,
    Duration duration = const Duration(milliseconds: 1800),
  }) => _host.finish(
    _token,
    SendOutcomePhase.failure,
    message,
    semanticLabel ?? message,
    duration,
  );

  /// Only this handle's currently visible state; never dismiss a newer send.
  void dismiss() => _host.dismissToken(_token);

  /// Rebind the very same center entry to the actual previous route. No
  /// artificial success delay, double top receipt, or abandoned loading
  /// widget. Actual ForumApp uses its existing receipt navigator observer.
  bool completeAndPop<T extends Object?>(
    BuildContext context,
    T result,
    String message, {
    Duration duration = const Duration(milliseconds: 2000),
  }) {
    final route = ModalRoute.of(context);
    if (!context.mounted ||
        !identical(route, _route) ||
        (route != null && !route.isCurrent))
      return false;
    final shown = _host.finish(
      _token,
      SendOutcomePhase.success,
      message,
      message,
      duration,
    );
    if (shown && route != null) _host.prepareReturn(_token, route);
    Navigator.of(context).pop<T>(result);
    if (shown && route != null) _host.unobservedReturn(_token, route);
    return true;
  }

  static void clear(BuildContext context) {
    final overlay = Navigator.maybeOf(context)?.overlay;
    if (overlay != null) _outcomes[overlay]?.navigate();
  }

  /// Called by the same observer which owns LocalReceipt's route lifecycle.
  static void navigation(
    OverlayState? overlay, {
    Route<dynamic>? popped,
    Route<dynamic>? previous,
  }) {
    if (overlay != null) {
      _outcomes[overlay]?.navigate(popped: popped, previous: previous);
    }
  }
}

@immutable
class _OutcomeData {
  const _OutcomeData({
    required this.phase,
    required this.message,
    required this.semanticLabel,
    this.localReceipt = false,
    this.exiting = false,
    this.intent = SendOutcomeIntent.localSave,
  });
  final SendOutcomePhase phase;
  final String message, semanticLabel;
  final bool localReceipt, exiting;
  final SendOutcomeIntent intent;
  _OutcomeData withExit() => _OutcomeData(
    phase: phase,
    message: message,
    semanticLabel: semanticLabel,
    localReceipt: localReceipt,
    exiting: true,
    intent: intent,
  );
}

class _OutcomeHost {
  _OutcomeHost(this.overlay);
  final OverlayState overlay;
  OverlayEntry? _entry;
  _OutcomeData? _data;
  Object? _token;
  Route<dynamic>? _route, _returnFrom;
  Timer? _expiry;

  Object begin(Route<dynamic>? route, _OutcomeData data) {
    _dismiss();
    final token = Object();
    _token = token;
    _route = route;
    _data = data;
    final entry = OverlayEntry(
      builder: (_) => SendOutcomeFeedback(
        key: const ValueKey('send-outcome-feedback'),
        phase: _data?.phase ?? data.phase,
        message: _data?.message ?? data.message,
        semanticLabel: _data?.semanticLabel ?? data.semanticLabel,
        intent: _data?.intent ?? data.intent,
        localReceipt: _data?.localReceipt ?? data.localReceipt,
        exiting: _data?.exiting ?? false,
        onExited: () => dismissToken(token),
      ),
    );
    _entry = entry;
    // A whole Navigator can disappear on logout without a didPop callback.
    // The actual OverlayEntry lifecycle still cancels its terminal timer and
    // drops old account/route references. Never remove twice during unmount.
    entry.addListener(() {
      if (entry.mounted || !identical(_entry, entry)) return;
      _expiry?.cancel();
      _expiry = null;
      _entry = null;
      _data = null;
      _token = null;
      _route = null;
      _returnFrom = null;
    });
    overlay.insert(entry);
    return token;
  }

  bool isTerminal(Object token) =>
      identical(_token, token) && _data?.phase != SendOutcomePhase.loading;

  bool finish(
    Object token,
    SendOutcomePhase phase,
    String message,
    String semanticLabel,
    Duration duration,
  ) {
    if (!identical(_token, token) ||
        _entry == null ||
        !overlay.mounted ||
        (_route != null && _route!.isCurrent == false))
      return false;
    if (_data?.phase != SendOutcomePhase.loading) return false;
    _data = _OutcomeData(
      phase: phase,
      message: message,
      semanticLabel: semanticLabel,
      localReceipt: _data!.localReceipt,
      intent: _data!.intent,
    );
    _entry!.markNeedsBuild();
    _expiry?.cancel();
    _expiry = Timer(duration, () {
      if (!identical(_token, token) || !overlay.mounted) {
        dismissToken(token);
        return;
      }
      _data = _data!.withExit();
      _entry?.markNeedsBuild();
      // Defensive cleanup if an exiting overlay never gets another frame.
      _expiry = Timer(
        const Duration(milliseconds: 220),
        () => dismissToken(token),
      );
    });
    return true;
  }

  void prepareReturn(Object token, Route<dynamic> from) {
    if (identical(_token, token)) _returnFrom = from;
  }

  void navigate({Route<dynamic>? popped, Route<dynamic>? previous}) {
    final from = _returnFrom;
    _returnFrom = null;
    if (from != null &&
        identical(from, popped) &&
        previous != null &&
        _data?.phase == SendOutcomePhase.success) {
      // The underlying route simply becomes the owner. Keep the same
      // overlay element, its animation progress and the existing expiry.
      _route = previous;
      return;
    }
    _dismiss();
  }

  void unobservedReturn(Object token, Route<dynamic> from) {
    if (!identical(_returnFrom, from) || !identical(_token, token)) return;
    // Standalone embedders without the app observer: retain only this
    // successful return, not an arbitrary pending or later navigation.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!identical(_token, token) || !identical(_returnFrom, from)) return;
      _returnFrom = null;
      if (!overlay.mounted || from.isCurrent) {
        _dismiss();
      } else {
        _route = null;
      }
    });
  }

  void dismissToken(Object token) {
    if (identical(_token, token)) _dismiss();
  }

  void _dismiss() {
    _expiry?.cancel();
    _expiry = null;
    final old = _entry;
    _entry = null;
    _data = null;
    _token = null;
    _route = null;
    _returnFrom = null;
    if (old != null && overlay.mounted) {
      old.remove();
      old.dispose();
    }
  }
}

/// The actual central feedback widget is public for integration/geometry
/// tests. It has no hit target; all controls beneath it remain reachable.
class SendOutcomeFeedback extends StatelessWidget {
  const SendOutcomeFeedback({
    super.key,
    required this.phase,
    required this.message,
    required this.semanticLabel,
    required this.localReceipt,
    required this.exiting,
    required this.onExited,
    this.intent = SendOutcomeIntent.localSave,
  });
  final SendOutcomeIntent intent;
  final SendOutcomePhase phase;
  final String message, semanticLabel;
  final bool localReceipt, exiting;
  final VoidCallback onExited;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final scaled = MediaQuery.textScalerOf(context).scale(14);
    // All visual verbs have 4–5 CJK characters; full factual details remain
    // in the live region and the owning page, not a huge HUD paragraph.
    // Reserve the same short label geometry across every real result.
    final content = SizedBox(
      key: const ValueKey('send-outcome-card'),
      width: math.max(144.0, scaled * 5 + 36),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.isDark ? p.raisedSurface : p.background,
          borderRadius: CampusShape.radius(26),
          border: Border.all(color: p.divider, width: .7),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: p.isDark ? .16 : .055),
              blurRadius: 14,
              offset: Offset.zero,
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          child: _OutcomeGlyph(
            phase: phase,
            label: intent.label(phase),
            scaled: scaled,
          ),
        ),
      ),
    );
    // A changing key on the containing Semantics would recreate the
    // rotating glyph state at the exact instant a composer finishes.
    // Keep its whole visual subtree stable. The legacy receipt locator is
    // a separate, paintless, card-sized marker rather than the parent key.
    final stableContent = Stack(
      fit: StackFit.passthrough,
      children: [
        content,
        if (localReceipt && phase != SendOutcomePhase.loading)
          const Positioned.fill(
            child: ExcludeSemantics(
              child: SizedBox(key: ValueKey('local-receipt')),
            ),
          ),
      ],
    );
    final region = Semantics(
      key: const ValueKey('send-outcome-semantics'),
      liveRegion: true,
      container: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: reduced
          ? stableContent
          : AnimatedOpacity(
              opacity: exiting ? 0 : 1,
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOutCubic,
              onEnd: exiting ? onExited : null,
              child: stableContent,
            ),
    );
    return Positioned.fill(
      child: IgnorePointer(
        child: LayoutBuilder(
          builder: (context, constraints) {
            // ForumApp's real persistent disk-error warning reserves a top
            // band and shrinks/rebases Navigator MediaQuery. A failure must
            // not suddenly move the same loading circle down by half that
            // new band. Map the physical safe viewport's center back into
            // the bottom-aligned route overlay, respecting actual keyboard
            // insets and clamping only if the visible area becomes too short.
            final view = View.of(context);
            final dpr = view.devicePixelRatio;
            final fullHeight = view.physicalSize.height / dpr;
            final fullTop = view.viewPadding.top / dpr;
            final fullBottom =
                math.max(view.viewPadding.bottom, view.viewInsets.bottom) / dpr;
            final occupiedTop = (fullHeight - constraints.maxHeight)
                .clamp(0.0, fullHeight)
                .toDouble();
            final safeTop = math.max(0.0, fullTop - occupiedTop);
            final targetY =
                (fullTop + fullHeight - fullBottom) / 2 - occupiedTop;
            return CustomSingleChildLayout(
              delegate: _OutcomePosition(
                targetY: targetY,
                safeTop: safeTop,
                safeBottom: fullBottom,
              ),
              child: SingleChildScrollView(
                primary: false,
                physics: const NeverScrollableScrollPhysics(),
                child: region,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _OutcomePosition extends SingleChildLayoutDelegate {
  const _OutcomePosition({
    required this.targetY,
    required this.safeTop,
    required this.safeBottom,
  });
  final double targetY, safeTop, safeBottom;

  @override
  Size getSize(BoxConstraints constraints) => constraints.biggest;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.max(0.0, constraints.maxWidth - 32),
        maxHeight: math.max(0.0, constraints.maxHeight - safeTop - safeBottom),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final high = math.max(safeTop, size.height - safeBottom - childSize.height);
    final y = (targetY - childSize.height / 2).clamp(safeTop, high).toDouble();
    return Offset((size.width - childSize.width) / 2, y);
  }

  @override
  bool shouldRelayout(_OutcomePosition old) =>
      old.targetY != targetY ||
      old.safeTop != safeTop ||
      old.safeBottom != safeBottom;
}

class _OutcomeGlyph extends StatefulWidget {
  const _OutcomeGlyph({
    required this.phase,
    required this.label,
    required this.scaled,
  });
  final SendOutcomePhase phase;
  final String label;
  final double scaled;

  @override
  State<_OutcomeGlyph> createState() => _OutcomeGlyphState();
}

class _OutcomeGlyphState extends State<_OutcomeGlyph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(vsync: this);
  bool? _animate;
  double _fromAngle = -math.pi / 2;
  bool _fromLoading = false;
  static const _spin = Duration(milliseconds: 1050);
  static const _settle = Duration(milliseconds: 320);

  void _drive() {
    final motion =
        !MediaQuery.disableAnimationsOf(context) && TickerMode.of(context);
    if (_animate != motion) _animate = motion;
    _clock.stop();
    if (!motion) {
      _clock.value = 1;
      return;
    }
    if (widget.phase == SendOutcomePhase.loading) {
      _clock.duration = _spin;
      _clock.repeat();
    } else {
      _clock.duration = _settle;
      _clock.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion =
        !MediaQuery.disableAnimationsOf(context) && TickerMode.of(context);
    if (_animate != motion) {
      final hadMode = _animate != null;
      _drive();
      // A settings change must not replay a completed write.
      if (hadMode && widget.phase != SendOutcomePhase.loading) {
        _clock.stop();
        _clock.value = 1;
      }
    }
  }

  @override
  void didUpdateWidget(covariant _OutcomeGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) {
      _fromLoading =
          oldWidget.phase == SendOutcomePhase.loading && (_animate ?? false);
      if (_fromLoading) {
        _fromAngle = -math.pi / 2 + 2 * math.pi * _clock.value;
      }
      _drive();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final glyph = RepaintBoundary(
      child: CustomPaint(
        key: const ValueKey('send-outcome-glyph'),
        size: const Size.square(58),
        painter: _OutcomePainter(
          _clock.view,
          phase: widget.phase,
          fromAngle: _fromAngle,
          fromLoading: _fromLoading,
          motion: _animate ?? false,
          accent: p.blue,
          error: p.danger,
          success: p.success,
          track: p.divider,
        ),
      ),
    );
    Widget word(String value) => Text(
      value,
      key: const ValueKey('send-outcome-label'),
      textAlign: TextAlign.center,
      style: TextStyle(
        inherit: false,
        fontFamily: kXFont,
        fontFamilyFallback: kXFontFallback,
        color: p.primaryText,
        fontSize: 14,
        height: 1.28,
        fontWeight: FontWeight.w500,
        decoration: TextDecoration.none,
      ),
    );
    // One clock governs arc, mark, and exchange of the short word. The
    // outer live region already announces the real result immediately.
    // There is never an overlaid second label or fabricated pending phase.
    final animateWord =
        _fromLoading &&
        (_animate ?? false) &&
        widget.phase != SendOutcomePhase.loading;
    final label = animateWord
        ? AnimatedBuilder(
            animation: _clock,
            builder: (_, _) {
              final t = _clock.value;
              const hinge = .22; // same instant as the mark begins
              final incoming = t >= hinge;
              final alpha = incoming
                  ? Curves.easeOutCubic.transform(
                      ((t - hinge) / .42).clamp(0.0, 1.0).toDouble(),
                    )
                  : 1 -
                        Curves.easeIn.transform(
                          (t / hinge).clamp(0.0, 1.0).toDouble(),
                        );
              return Opacity(
                opacity: alpha,
                child: word(
                  incoming
                      ? widget.label
                      : SendOutcomeIntent.localSave.label(
                          SendOutcomePhase.loading,
                        ),
                ),
              );
            },
          )
        : word(widget.label);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        glyph,
        const SizedBox(height: 5),
        LayoutBuilder(
          builder: (_, constraints) {
            final width = math.max(1.0, constraints.maxWidth);
            final lines = math.max(1, (widget.scaled * 5 / width).ceil());
            return ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: widget.scaled * 1.28 * lines,
              ),
              child: label,
            );
          },
        ),
      ],
    );
  }
}

class _OutcomePainter extends CustomPainter {
  _OutcomePainter(
    this.clock, {
    required this.phase,
    required this.fromAngle,
    required this.fromLoading,
    required this.motion,
    required this.accent,
    required this.error,
    required this.success,
    required this.track,
  }) : super(repaint: clock);
  final Animation<double> clock;
  final SendOutcomePhase phase;
  final double fromAngle;
  final bool motion, fromLoading;
  final Color accent, error, success, track;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final unit = size.shortestSide / 58;
    final r = 21 * unit;
    final rect = Rect.fromCircle(center: c, radius: r);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.25 * unit;
    if (phase == SendOutcomePhase.loading) {
      canvas.drawCircle(c, r, ring..color = track);
      final angle = -math.pi / 2 + (motion ? clock.value * 2 * math.pi : 0);
      canvas.drawArc(rect, angle, math.pi * 1.34, false, ring..color = accent);
      return;
    }
    // A real completion turns the current moving arc into a stable circle;
    // the check or X is then traced along its geometric path. No different
    // image suddenly swaps in or changes the center/ring size.
    final t = motion ? clock.value : 1.0;
    final closing = fromLoading && motion;
    final close = closing
        ? const Interval(0, .62, curve: Curves.easeOutCubic).transform(t)
        : 1.0;
    final draw = Interval(
      closing ? .22 : .04,
      1,
      curve: Curves.easeOutCubic,
    ).transform(t);
    final terminal = phase == SendOutcomePhase.failure ? error : success;
    final ink = closing
        ? Color.lerp(accent, terminal, Curves.easeOutCubic.transform(t))!
        : terminal;
    if (close < 1) canvas.drawCircle(c, r, ring..color = track);
    // Match the loading angular velocity at t=0, then decelerate. At the
    // exact first result frame the actual arc has identical endpoints,
    // color, center, radius, and swept angle. No reset to twelve o'clock.
    final travel = 2 * math.pi * .320 / 1.050 / 3;
    final angle = closing
        ? fromAngle + travel * Curves.easeOutCubic.transform(t)
        : fromAngle;
    final sweep = math.pi * (1.34 + .66 * close);
    canvas.drawArc(rect, angle, sweep, false, ring..color = ink);

    Offset at(double x, double y) => c + Offset(x * unit, y * unit);
    final symbol = Path();
    if (phase == SendOutcomePhase.success) {
      final a = at(-10, 0), b = at(-3, 7), d = at(12, -8);
      symbol
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(d.dx, d.dy);
    } else {
      final a = at(-8, -8), b = at(8, 8), d = at(8, -8), e = at(-8, 8);
      symbol
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..moveTo(d.dx, d.dy)
        ..lineTo(e.dx, e.dy);
    }
    final metrics = symbol.computeMetrics().toList();
    var remaining = metrics.fold(0.0, (sum, m) => sum + m.length) * draw;
    final mark = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.65 * unit
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final m in metrics) {
      if (remaining <= 0) break;
      final length = math.min(remaining, m.length);
      canvas.drawPath(m.extractPath(0, length), mark);
      remaining -= length;
    }
  }

  @override
  bool shouldRepaint(_OutcomePainter old) =>
      old.phase != phase ||
      old.fromAngle != fromAngle ||
      old.fromLoading != fromLoading ||
      old.motion != motion ||
      old.accent != accent ||
      old.error != error ||
      old.success != success ||
      old.track != track;
}

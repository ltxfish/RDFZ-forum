// Transient, local feedback belongs above content, never over the bottom
// navigation, reply composer, keyboard, or a platform action. A save result
// can outlive its row, but it cannot outlive the route that owns the message.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';
import 'package:tweaxy/widgets/visual/campus_spacing.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/send_feedback.dart';
import 'package:tweaxy/widgets/motion/send_result_feedback.dart';

final _receipts = Expando<_ReceiptHost>('forum-receipt-overlay');

class LocalReceiptAction {
  const LocalReceiptAction(this.label, this.onPressed);
  final String label;
  final VoidCallback onPressed;
}

// Tone is declared by the caller with a known result, never inferred from
// phrasing. In particular, a saved school application remains pending.
enum LocalReceiptTone { neutral, saved, pending, error }

class _ReceiptData {
  const _ReceiptData(
    this.message,
    this.duration,
    this.action, [
    this.tone = LocalReceiptTone.neutral,
    this.compactStatus = false,
  ]);
  final String message;
  final Duration duration;
  final LocalReceiptAction? action;
  final LocalReceiptTone tone;
  final bool compactStatus;
}

class _ReturnReceipt {
  const _ReturnReceipt(this.from, this.data);
  final Route<dynamic> from;
  final _ReceiptData data;
}

/// Capture a live navigator overlay and its route before asynchronous writes.
/// This is deliberately independent of a post row's BuildContext; reporting
/// a public post may remove that row immediately.
class LocalReceipt {
  LocalReceipt._(this._host, this._route)
    : _ownerGeneration = _host._navigationGeneration;
  final _ReceiptHost _host;
  final Route<dynamic>? _route;
  final int _ownerGeneration;
  int? _shownEpoch;

  static LocalReceipt? capture(BuildContext context) {
    final nav = Navigator.maybeOf(context);
    final overlay = nav?.overlay;
    if (overlay == null || !overlay.mounted) return null;
    final host = _receipts[overlay] ??= _ReceiptHost(overlay);
    return LocalReceipt._(host, ModalRoute.of(context));
  }

  /// A genuine route/tab navigation (including an away-and-back in one
  /// frame) invalidates this acceptance even when the eventual route is
  /// current again. Inline status hosts may reuse that same ownership gate.
  bool get ownerCurrent =>
      _host.overlay.mounted &&
      _ownerGeneration == _host._navigationGeneration &&
      (_route == null || _route.isCurrent);

  void show(
    String message, {
    LocalReceiptAction? action,
    Duration duration = const Duration(seconds: 2),
    LocalReceiptTone tone = LocalReceiptTone.neutral,
    bool compactStatus = false,
  }) {
    // IndexedStack tabs share the same root route. Clearing it also advances
    // the generation, so an older async completion cannot reappear in a
    // different tab even though that root Route is still current.
    if (_ownerGeneration != _host._navigationGeneration) return;
    _shownEpoch = _host.show(
      _ReceiptData(message, duration, action, tone, compactStatus),
      _route,
    );
  }

  /// Remove only this handle's own currently painted receipt, never a newer
  /// independent result/undo or a pending return handoff.
  void dismiss() {
    if (_shownEpoch != null && _host._epoch == _shownEpoch) _host._dismiss();
    _shownEpoch = null;
  }

  static void clear(BuildContext context) {
    final overlay = Navigator.maybeOf(context)?.overlay;
    if (overlay != null) _receipts[overlay]?.navigation();
    SendOutcomeHandle.clear(context);
  }

  /// Show a durable successful publish on the route it returns to. Do not
  /// insert on the outgoing composer: doing so would create an obsolete
  /// message spanning the next navigation or be cleared by its own pop.
  static void popWithReceipt<T extends Object?>(
    BuildContext context,
    T result,
    String message, {
    LocalReceiptTone tone = LocalReceiptTone.neutral,
    Duration duration = const Duration(seconds: 2),
  }) {
    final navigator = Navigator.of(context);
    final receipt = capture(context);
    final from = receipt?._route;
    final data = _ReceiptData(message, duration, null, tone);
    if (receipt != null && from != null) {
      receipt._host.prepareReturn(from, data);
    }
    navigator.pop<T>(result);
    // Standalone embedders may not install ForumApp's observer. The actual
    // app uses didPop; this consumes only an otherwise-unhandled handoff.
    if (receipt != null && from != null) {
      receipt._host.unobservedReturn(from);
    }
  }

  /// The data-reset setting can pop more than one route. Capture the actual
  /// first Route reached by popUntil, after the synchronous navigation
  /// notifications. A subsequent navigation invalidates the scheduled result.
  static void popToRootWithReceipt(
    BuildContext context,
    String message, {
    LocalReceiptTone tone = LocalReceiptTone.neutral,
  }) {
    final navigator = Navigator.of(context);
    final handle = capture(context);
    Route<dynamic>? destination;
    navigator.popUntil((route) {
      if (!route.isFirst) return false;
      destination = route;
      return true;
    });
    final target = destination;
    if (handle != null && target != null) {
      handle._host.showAtNextFrame(
        _ReceiptData(message, const Duration(seconds: 2), null, tone),
        target,
      );
    }
  }
}

/// The actual app installs one observer. Route changes synchronously remove
/// an obsolete receipt, including a gesture-start; a return handoff is bound
/// to the exact previous route, and canceled if another navigation wins.
class LocalReceiptNavigatorObserver extends NavigatorObserver {
  _ReceiptHost? get _host {
    final overlay = navigator?.overlay;
    return overlay == null ? null : _receipts[overlay];
  }

  void _navigate({Route<dynamic>? popped, Route<dynamic>? previous}) {
    _host?.navigation(popped: popped, previous: previous);
    SendOutcomeHandle.navigation(
      navigator?.overlay,
      popped: popped,
      previous: previous,
    );
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _navigate();
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _navigate(popped: route, previous: previousRoute);
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _navigate();
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _navigate();
  @override
  void didStartUserGesture(
    Route<dynamic> route,
    Route<dynamic>? previousRoute,
  ) => _navigate();
}

class _ReceiptHost {
  _ReceiptHost(this.overlay);
  final OverlayState overlay;
  OverlayEntry? _entry;
  _ReturnReceipt? _returning;
  int _epoch = 0;
  int _navigationGeneration = 0;

  void _dismiss() {
    _epoch++;
    final old = _entry;
    _entry = null;
    if (old != null && overlay.mounted) {
      old.remove();
      old.dispose();
    }
  }

  void prepareReturn(Route<dynamic> from, _ReceiptData data) {
    _dismiss();
    _returning = _ReturnReceipt(from, data);
  }

  void navigation({Route<dynamic>? popped, Route<dynamic>? previous}) {
    _navigationGeneration++;
    final pending = _returning;
    _returning = null;
    _dismiss();
    if (pending == null || !identical(pending.from, popped) || previous == null)
      return;
    final epoch = _epoch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (overlay.mounted && _epoch == epoch && previous.isCurrent) {
        show(pending.data, previous);
      }
    });
  }

  void showAtNextFrame(_ReceiptData data, Route<dynamic> target) {
    final generation = _navigationGeneration;
    final epoch = _epoch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (overlay.mounted &&
          _navigationGeneration == generation &&
          _epoch == epoch &&
          target.isCurrent) {
        show(data, target);
      }
    });
  }

  void unobservedReturn(Route<dynamic> from) {
    final pending = _returning;
    if (pending == null || !identical(pending.from, from)) return;
    final epoch = _epoch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!overlay.mounted ||
          _epoch != epoch ||
          !identical(_returning, pending) ||
          from.isCurrent)
        return;
      _returning = null;
      show(pending.data, null);
    });
  }

  int? show(_ReceiptData data, Route<dynamic>? route) {
    if (!overlay.mounted || (route != null && !route.isCurrent)) return null;
    _returning = null;
    _dismiss();
    final epoch = _epoch;
    final entry = OverlayEntry(
      builder: (context) => _TopReceipt(
        data: data,
        onExpired: () {
          if (_epoch == epoch) _dismiss();
        },
        onAction: data.action == null
            ? null
            : () {
                if (_epoch != epoch || (route != null && !route.isCurrent))
                  return;
                // Consume the visible action once, even if the actual undo awaits IO.
                _dismiss();
                data.action!.onPressed();
              },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
    return epoch;
  }
}

class _TopReceipt extends StatefulWidget {
  const _TopReceipt({
    required this.data,
    required this.onAction,
    required this.onExpired,
  });
  final _ReceiptData data;
  final VoidCallback? onAction;
  final VoidCallback onExpired;
  @override
  State<_TopReceipt> createState() => _TopReceiptState();
}

class _TopReceiptState extends State<_TopReceipt> {
  late final Timer _expiry;
  @override
  void initState() {
    super.initState();
    _expiry = Timer(widget.data.duration, widget.onExpired);
  }

  @override
  void dispose() {
    _expiry.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final onAction = widget.onAction;
    final p = CampusPalette.of(context);
    final noMotion = MediaQuery.disableAnimationsOf(context);
    final top = MediaQuery.viewPaddingOf(context).top + 64;
    final text = Text(
      data.message,
      style: TextStyle(
        inherit: false,
        decoration: TextDecoration.none,
        color: p.primaryText,
        fontSize: 15,
        fontFamily: kXFont,
        fontFamilyFallback: kXFontFallback,
      ),
    );
    final tone = data.tone;
    final ink = switch (tone) {
      LocalReceiptTone.saved => p.blue,
      LocalReceiptTone.pending => p.pendingAccent,
      LocalReceiptTone.error => p.danger,
      LocalReceiptTone.neutral => p.secondaryText,
    };
    // Familiar icons carry the secondary factual state; the neutral receipt
    // alone can use the original human-mark line motif. Exclude the artwork
    // from semantics: the full actual message remains the live-region text.
    final glyph = ExcludeSemantics(
      child: tone == LocalReceiptTone.neutral
          ? CampusInkMark(
              color: ink,
              size: 18,
              strokeWidth: CampusShape.iconStroke,
            )
          : tone == LocalReceiptTone.saved
          ? SendFeedbackGlyph(
              phase: SendFeedbackPhase.saved,
              color: ink,
              circular: false,
              diameter: 18,
            )
          : Icon(
              switch (tone) {
                LocalReceiptTone.saved => Icons.check_rounded,
                LocalReceiptTone.pending => Icons.schedule_rounded,
                LocalReceiptTone.error => Icons.error_outline_rounded,
                LocalReceiptTone.neutral => Icons.circle_outlined,
              },
              size: 18,
              color: ink,
            ),
    );
    final message = data.compactStatus
        ? text
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              glyph,
              const SizedBox(width: CampusSpacing.related),
              Flexible(child: text),
            ],
          );
    // Neither the painted background nor its message captures pointers.
    // A reversible action is the only hit target, bounded to its button.
    final content = Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: CampusShape.layer(p),
                borderRadius: CampusShape.radius(CampusShape.receiptRadius),
                border: Border.all(
                  color: CampusShape.separator(p),
                  width: CampusShape.hairline,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: p.isDark ? .23 : .10),
                    blurRadius: 13,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          // The actionable form needs a real 48dp target, not a second
          // 10dp band above and below it. Keep readable message lines.
          padding: EdgeInsets.symmetric(
            horizontal: CampusSpacing.inset,
            vertical: onAction == null
                ? CampusSpacing.related
                : CampusSpacing.tight,
          ),
          child: data.action == null
              ? IgnorePointer(
                  child: Padding(
                    padding: data.compactStatus
                        ? EdgeInsets.zero
                        : const EdgeInsets.only(right: CampusSpacing.micro),
                    child: message,
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: IgnorePointer(child: message)),
                    const SizedBox(width: CampusSpacing.related),
                    Material(
                      type: MaterialType.transparency,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: p.blue,
                          minimumSize: const Size.square(
                            CampusSpacing.minTouch,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: CampusSpacing.related,
                          ),
                        ),
                        onPressed: onAction,
                        child: Text(data.action!.label),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
    return Positioned(
      top: top,
      left: CampusSpacing.inset,
      right: CampusSpacing.inset,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Semantics(
            key: const ValueKey('local-receipt'),
            liveRegion: true,
            container: true,
            // Ignore the whole informational surface, including animation
            // wrappers. The action variant only has one hit-testable button.
            child: IgnorePointer(
              ignoring: data.action == null,
              child: noMotion || data.compactStatus
                  ? content
                  : TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 160),
                      curve: Curves.easeOutCubic,
                      builder: (_, value, child) => Transform.translate(
                        offset: Offset(0, -8 * (1 - value)),
                        child: Opacity(opacity: value, child: child),
                      ),
                      child: content,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

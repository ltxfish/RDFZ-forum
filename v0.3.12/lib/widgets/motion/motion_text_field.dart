import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';

const _caretEase = Cubic(.21, .36, .29, 1);

/// A real Material TextField, including its EditableText, TextInputConnection,
/// text selection overlay, native/context menus, undo stack, scroll-to-caret,
/// accessibility and IME editing value.
///
/// The only enhanced moving pixels are the caret during short adjacent edits
/// (including incremental end-of-preedit and short IME commits) on Android.
/// Geometry comes from the renderer's own getLocalRectForCaret. Never mutate
/// the editing value, cursorOffset, viewport/selection or platform connection.
/// Native selection, taps, focus changes, viewport scrolling and complex edits
/// keep the real SDK caret. A single-line change softly settles at its new
/// line, rather than dragging a caret diagonally across the text.
/// [smoothCaret] is a local fail-safe; even when off the native cursor fades
/// softly during ordinary blinking (except in reduced-motion mode).
class MotionTextField extends StatefulWidget {
  const MotionTextField({
    super.key,
    required this.controller,
    required this.focusNode,
    this.enabled = true,
    this.readOnly = false,
    this.obscureText = false,
    this.autofocus = false,
    this.showCursor,
    this.enableInteractiveSelection,
    this.enableIMEPersonalizedLearning = true,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.autofillHints = const <String>[],
    this.smoothCaret = true,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.maxLengthEnforcement,
    this.keyboardType,
    this.textInputAction,
    this.style,
    this.strutStyle,
    this.decoration = const InputDecoration(),
    this.cursorColor,
    this.cursorWidth = 2,
    this.cursorHeight,
    this.cursorRadius,
    this.textAlign = TextAlign.start,
    this.textAlignVertical,
    this.textDirection,
    this.keyboardAppearance,
    this.scrollPadding = const EdgeInsets.all(20),
    this.undoController,
    this.scrollController,
    this.scrollPhysics,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    this.onEditingComplete,
    this.onTap,
    this.onTapOutside,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled, readOnly, obscureText, autofocus, smoothCaret;
  final bool? showCursor, enableInteractiveSelection;
  // Match native TextField defaults for existing chat/comment editors.
  // Login callers can switch off keyboard learning and suggestions without
  // sacrificing the original input connection or selection semantics.
  final bool enableIMEPersonalizedLearning, autocorrect, enableSuggestions;
  final Iterable<String>? autofillHints;
  final int? maxLines, minLines, maxLength;
  final MaxLengthEnforcement? maxLengthEnforcement;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextStyle? style;
  final StrutStyle? strutStyle;
  final InputDecoration decoration;
  final Color? cursorColor;
  final double cursorWidth;
  final double? cursorHeight;
  final Radius? cursorRadius;
  final TextAlign textAlign;
  final TextAlignVertical? textAlignVertical;
  final TextDirection? textDirection;
  final Brightness? keyboardAppearance;
  final EdgeInsets scrollPadding;
  final UndoHistoryController? undoController;
  final ScrollController? scrollController;
  final ScrollPhysics? scrollPhysics;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged, onSubmitted;
  final VoidCallback? onEditingComplete, onTap;
  final TapRegionCallback? onTapOutside;

  @override
  State<MotionTextField> createState() => MotionTextFieldState();
}

class MotionTextFieldState extends State<MotionTextField>
    with SingleTickerProviderStateMixin {
  final _field = GlobalKey();
  RenderEditable? _render;
  late TextEditingValue _previous;
  late final AnimationController _travel =
      AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 100),
        )
        ..addListener(_tick)
        ..addStatusListener(_status);

  late final _CaretSurface _surface = _CaretSurface(
    getValue: () => widget.controller.value,
    getProgress: () => _caretEase.transform(_travel.value),
    getLinearProgress: () => _travel.value,
    getDurationMs: () => _travel.duration!.inMicroseconds / 1000,
    lively: () => _vivid,
    getActive: () => _active,
    getColor: () => _tone,
    rejectMotion: _rejectAfterPaint,
  );

  bool _active = false, _reduced = false, _supported = false, _queued = false;
  bool _bindQueued = false, _vivid = false;
  Color _tone = Colors.black;

  @visibleForTesting
  bool get isCaretMoving => _active;

  /// Last visual caret from the actual renderer, not an inferred glyph width.
  @visibleForTesting
  Rect? get paintedCaretRect => _surface.visibleRect;

  @override
  void initState() {
    super.initState();
    _previous = widget.controller.value;
    widget.controller.addListener(_onValue);
    widget.focusNode.addListener(_focusChanged);
    _bindAfterLayout();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    final mode = AppearanceScope.maybeOf(context)?.motion;
    _vivid = mode == MotionStyle.vivid;
    _reduced =
        media.disableAnimations ||
        media.accessibleNavigation ||
        mode == MotionStyle.off;
    // The production target is Android. Other platforms keep their own
    // features such as iOS trackpad/floating caret, Scribble and desktop IME.
    _supported =
        !kIsWeb &&
        Theme.of(context).platform == TargetPlatform.android &&
        !_reduced &&
        TickerMode.of(context);
    if (!_canEnhance) _finish(rebuild: false);
    _bindAfterLayout();
  }

  bool get _canEnhance =>
      _supported &&
      widget.smoothCaret &&
      widget.enabled &&
      !widget.readOnly &&
      !widget.obscureText &&
      widget.showCursor != false &&
      widget.decoration.errorText == null &&
      widget.decoration.error == null &&
      (widget.maxLength == null ||
          widget.maxLength! < 0 ||
          widget.controller.text.characters.length <= widget.maxLength!) &&
      widget.focusNode.hasFocus;

  @override
  void didUpdateWidget(covariant MotionTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onValue);
      widget.controller.addListener(_onValue);
      _previous = widget.controller.value;
      _surface.reset();
      _finish(rebuild: false);
    }
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_focusChanged);
      widget.focusNode.addListener(_focusChanged);
      _surface.reset();
      _finish(rebuild: false);
    }
    if (!_canEnhance) _finish(rebuild: false);
    _bindAfterLayout();
  }

  bool get _wantPainter =>
      _supported &&
      widget.smoothCaret &&
      !widget.obscureText &&
      !widget.readOnly;

  void _bindAfterLayout() {
    if (_bindQueued) return;
    final known = _render;
    if (known != null && known.attached) {
      final existing = known.foregroundPainter;
      // Ordinary edits keep the same mounted editor. Do not traverse its
      // element subtree or add post-frame work on every keystroke.
      if (_wantPainter ? existing != null : !identical(existing, _surface)) {
        return;
      }
    }
    _bindQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bindQueued = false;
      if (!mounted) return;
      RenderEditable? actual;
      void findTextEditor(Element e) {
        if (actual != null) return;
        if (e is StatefulElement && e.state is EditableTextState) {
          final editor = e.state as EditableTextState;
          actual = editor.renderEditable;
        } else {
          e.visitChildren(findTextEditor);
        }
      }

      _field.currentContext?.visitChildElements(findTextEditor);
      if (!identical(_render, actual)) {
        _unbind();
        _render = actual;
        _surface.reset();
        _finish();
      }
      final render = _render;
      if (render != null &&
          render.attached &&
          _wantPainter &&
          render.foregroundPainter == null) {
        // This is Flutter's public paint-only extension point. We do not
        // replace an existing painter supplied by another widget.
        render.foregroundPainter = _surface;
      } else if (render != null &&
          identical(render.foregroundPainter, _surface) &&
          !_wantPainter) {
        render.foregroundPainter = null;
      }
    });
  }

  void _unbind() {
    final previous = _render;
    if (previous != null &&
        previous.attached &&
        identical(previous.foregroundPainter, _surface)) {
      previous.foregroundPainter = null;
    }
    _render = null;
  }

  static bool _composing(TextEditingValue value) =>
      value.composing.isValid && !value.composing.isCollapsed;

  // A preedit caret can be enhanced only at its ordinary trailing edge. If
  // the IME moves within a composing span, selects a candidate range, or
  // exposes a different native selection, all motion yields to the SDK.
  static bool _eligibleCaret(TextEditingValue value) =>
      value.selection.isValid &&
      value.selection.isCollapsed &&
      value.selection.extentOffset <= value.text.length &&
      (!_composing(value) ||
          (value.isComposingRangeValid &&
              value.selection.extentOffset == value.composing.end));

  static bool _shortEdit(String text) =>
      text == '\n' || (!text.contains('\n') && text.characters.length <= 4);

  // Keep the native edit/IME value at its actual position. Only short edits
  // move the painted caret. Paste, undo/redo across large spans, arbitrary
  // preedit replacement and selection movement are left to the platform.
  static bool _adjacent(TextEditingValue a, TextEditingValue b) {
    if (!_eligibleCaret(a) || !_eligibleCaret(b) || a.text == b.text) {
      return false;
    }
    final ao = a.selection.extentOffset;
    final bo = b.selection.extentOffset;
    if (a.text.substring(ao) != b.text.substring(bo)) return false;
    final ac = _composing(a), bc = _composing(b);
    // Candidate selection may replace a whole Pinyin span, or commit its
    // first syllable and keep the remaining syllables under composition.
    // Accept it only when *both* sides of the edited span are unchanged.
    if (ac || bc) {
      final start = ac ? a.composing.start : ao;
      if ((bc && b.composing.start < start) ||
          bo < start ||
          a.text.substring(0, start) != b.text.substring(0, start))
        return false;
      final source = a.text.substring(start, ao);
      final target = b.text.substring(start, bo);
      return source.length <= 48 &&
          target.length <= 48 &&
          !source.contains('\n') &&
          !target.contains('\n') &&
          (bc || target.characters.length <= 12);
    }
    final count = (bo - ao).abs();
    if (count == 0) return false;
    final oldPrefix = a.text.substring(0, ao);
    final newPrefix = b.text.substring(0, bo);
    if (newPrefix.startsWith(oldPrefix)) {
      return count <= 12 && _shortEdit(newPrefix.substring(oldPrefix.length));
    }
    if (oldPrefix.startsWith(newPrefix)) {
      // Android may coalesce several adjacent Backspace repeats into a single
      // editing value; do not arbitrarily turn off paint motion for that
      // short contiguous deletion. Large/selected/multi-line edits remain
      // completely native.
      final removed = oldPrefix.substring(newPrefix.length);
      return count <= 48 &&
          (removed == '\n' ||
              (!removed.contains('\n') && removed.characters.length <= 12));
    }
    return false;
  }

  void _onValue() {
    final value = widget.controller.value;
    final before = _previous;
    _previous = value;
    final render = _render;
    if (_active &&
        _canEnhance &&
        before.text == value.text &&
        before.selection == value.selection &&
        _eligibleCaret(value)) {
      _surface.refresh();
      return;
    }
    if (_canEnhance &&
        render != null &&
        render.attached &&
        identical(render.foregroundPainter, _surface) &&
        !render.floatingCursorOn &&
        _adjacent(before, value) &&
        _surface.prepare(before, allowUnpainted: _active)) {
      final wasActive = _active;
      _active = true;
      final converting = _composing(before) && !_composing(value);
      _travel.duration = Duration(
        milliseconds: !_vivid
            ? 100
            : converting
            ? 159
            : wasActive && _travel.value < .57
            ? 105
            : 139,
      );
      _travel.forward(from: 0);
      if (!wasActive && mounted) setState(() {});
      return;
    }
    _finish();
    _surface.refresh();
  }

  void _focusChanged() {
    // The real FocusNode remains in control; never request focus here.
    _finish();
    _surface.refresh();
  }

  void _tick() => _surface.refresh();

  void _status(AnimationStatus status) {
    if (status == AnimationStatus.completed) _finish();
  }

  void _rejectAfterPaint() {
    // A layout may wrap or scroll after an edit. We draw its actual caret at
    // the endpoint in that very frame and return to native painting next
    // frame. No setState or render-object mutation during paint.
    if (_queued) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted) _finish();
    });
  }

  void _finish({bool rebuild = true}) {
    final wasActive = _active;
    _active = false;
    if (_travel.isAnimating) _travel.stop();
    if (wasActive) _surface.refresh();
    if (wasActive && mounted && rebuild) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onValue);
    widget.focusNode.removeListener(_focusChanged);
    _unbind();
    _travel.dispose();
    _surface.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    _tone =
        widget.cursorColor ??
        DefaultSelectionStyle.of(context).cursorColor ??
        theme.colorScheme.primary;
    _bindAfterLayout();
    final useMotion =
        _active &&
        _canEnhance &&
        _render != null &&
        identical(_render!.foregroundPainter, _surface);

    return Listener(
      behavior: HitTestBehavior.deferToChild,
      onPointerDown: (_) => _finish(),
      child: TextField(
        key: _field,
        controller: widget.controller,
        focusNode: widget.focusNode,
        enabled: widget.enabled,
        readOnly: widget.readOnly,
        obscureText: widget.obscureText,
        autofocus: widget.autofocus,
        showCursor: widget.showCursor,
        enableInteractiveSelection: widget.enableInteractiveSelection,
        enableIMEPersonalizedLearning: widget.enableIMEPersonalizedLearning,
        autocorrect: widget.autocorrect,
        enableSuggestions: widget.enableSuggestions,
        autofillHints: widget.autofillHints,
        maxLines: widget.maxLines,
        minLines: widget.minLines,
        maxLength: widget.maxLength,
        maxLengthEnforcement: widget.maxLengthEnforcement,
        keyboardType: widget.keyboardType,
        textInputAction: widget.textInputAction,
        style: widget.style,
        strutStyle: widget.strutStyle,
        decoration: widget.decoration,
        cursorWidth: widget.cursorWidth,
        cursorHeight: widget.cursorHeight,
        cursorRadius: widget.cursorRadius,
        // Hide only the ordinary painted caret during accepted travel.
        // Native geometry, cursor visibility, IME and selection stay intact.
        cursorColor: useMotion
            ? _tone.withValues(alpha: 0)
            : widget.cursorColor,
        cursorOpacityAnimates: !_reduced,
        textAlign: widget.textAlign,
        textAlignVertical: widget.textAlignVertical,
        textDirection: widget.textDirection,
        keyboardAppearance: widget.keyboardAppearance,
        scrollPadding: widget.scrollPadding,
        undoController: widget.undoController,
        scrollController: widget.scrollController,
        scrollPhysics: widget.scrollPhysics,
        inputFormatters: widget.inputFormatters,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        onEditingComplete: widget.onEditingComplete,
        onTap: widget.onTap,
        onTapOutside: widget.onTapOutside,
      ),
    );
  }
}

/// This painter caches native geometry on previous render passes and draws
/// only during a short active movement. It has no recognizers, semantics node,
/// focus, keyboard client, duplicated editor or external overlay route.
class _CaretSurface extends RenderEditablePainter {
  _CaretSurface({
    required this.getValue,
    required this.getProgress,
    required this.getLinearProgress,
    required this.getDurationMs,
    required this.getActive,
    required this.lively,
    required this.getColor,
    required this.rejectMotion,
  });

  final TextEditingValue Function() getValue;
  final double Function() getProgress, getLinearProgress, getDurationMs;
  final bool Function() getActive, lively;
  final Color Function() getColor;
  final VoidCallback rejectMotion;

  Rect? visibleRect, _endpoint, _origin;
  TextEditingValue? _paintedValue;
  Size? _lastSize, _originSize;
  double? _lastScroll, _originScroll;

  // Velocity is measured from the last actual paint samples and the
  // animation timeline, not the editing value, guessed character widths,
  // or wall-clock time. A new native edit is still committed immediately.
  double? _lastVelocity, _carryVelocity, _sampleTimeMs, _sampleX;

  void _clearVelocity() {
    _lastVelocity = _carryVelocity = _sampleTimeMs = _sampleX = null;
  }

  void _rememberPaint(Rect rect) {
    final timeMs = getLinearProgress() * getDurationMs();
    final previousTime = _sampleTimeMs;
    final previousX = _sampleX;
    if (previousTime != null &&
        previousX != null &&
        timeMs > previousTime + .001) {
      _lastVelocity = (rect.left - previousX) / (timeMs - previousTime);
    }
    _sampleTimeMs = timeMs;
    _sampleX = rect.left;
  }

  // Cubic.transform has a 0.001 inversion tolerance. Differencing it
  // at frame-scale epsilon would measure plateaux instead of velocity.
  // Solve the Bezier parameter and evaluate dy/dx once per bridge duration
  // so the joining slope itself never becomes intermittent.
  static final Map<double, double> _bridgeSlopes = {};
  static double _bridgeSlope(double u) => _bridgeSlopes.putIfAbsent(u, () {
    double point(double a, double b, double t) {
      final k = 1 - t;
      return 3 * a * k * k * t + 3 * b * k * t * t + t * t * t;
    }

    double derivative(double a, double b, double t) {
      final k = 1 - t;
      return 3 * a * k * k + 6 * (b - a) * k * t + 3 * (1 - b) * t * t;
    }

    var low = 0.0, high = 1.0;
    for (var i = 0; i < 18; i++) {
      final mid = (low + high) / 2;
      if (point(_caretEase.a, _caretEase.c, mid) < u) {
        low = mid;
      } else {
        high = mid;
      }
    }
    final t = (low + high) / 2;
    return derivative(_caretEase.b, _caretEase.d, t) /
        derivative(_caretEase.a, _caretEase.c, t);
  });

  Rect _sameLineTravel(Rect origin, Rect actual) {
    final ordinary = Rect.lerp(origin, actual, getProgress())!;
    final carry = _carryVelocity;
    if (carry == null || !carry.isFinite) return ordinary;
    final distance = actual.left - origin.left;
    if (distance.abs() < .01) return actual;
    // An interruption owns its new direction now. Carrying the old signed
    // velocity across a reversal moves away from the new actual insertion
    // point, then returns. Never reproduce that misleading movement.
    if (carry * distance < 0) return ordinary;

    final u = getLinearProgress().clamp(0.0, 1.0);
    final durationMs = getDurationMs();
    final bridgeU = math.min(36.0, durationMs * .45) / durationMs;
    if (u >= bridgeU) return ordinary;
    final bridgeProgress = _caretEase.transform(bridgeU);
    final bridgeDistance = distance.abs() * bridgeProgress;
    if (bridgeDistance < .01) return ordinary;
    // Join the measured same-direction velocity to the existing ease using
    // a monotone cubic Hermite segment. Its normalized endpoint tangents
    // are nonnegative and lie inside the radius-three monotonicity region.
    // The join retains the original duration and endpoint velocity.
    final endTangent = _bridgeSlope(bridgeU) * bridgeU / bridgeProgress;
    if (endTangent < 0 || endTangent >= 3) return ordinary;
    final maxStart = math.sqrt(9 - endTangent * endTangent);
    final startTangent = (carry.abs() * bridgeU * durationMs / bridgeDistance)
        .clamp(0.0, maxStart);
    final z = u / bridgeU;
    final z2 = z * z, z3 = z2 * z;
    final fraction =
        ((z3 - 2 * z2 + z) * startTangent +
                (-2 * z3 + 3 * z2) +
                (z3 - z2) * endTangent)
            .clamp(0.0, 1.0);
    final x = origin.left + distance * bridgeProgress * fraction;
    return ordinary.shift(Offset(x - ordinary.left, 0));
  }

  void refresh() => notifyListeners();

  void reset() {
    visibleRect = _endpoint = _origin = null;
    _paintedValue = null;
    _originSize = _lastSize = null;
    _originScroll = _lastScroll = null;
    _clearVelocity();
  }

  bool prepare(TextEditingValue previous, {required bool allowUnpainted}) {
    // Two real IME updates may be delivered before the next vsync. When an
    // already accepted adjacent edit is pending, retarget from the last
    // *painted* rect rather than skipping motion or extrapolating glyphs.
    if ((!allowUnpainted &&
            (_paintedValue?.text != previous.text ||
                _paintedValue?.selection != previous.selection)) ||
        _paintedValue == null ||
        visibleRect == null ||
        _endpoint == null) {
      return false;
    }
    _origin = visibleRect;
    _originSize = _lastSize;
    _originScroll = _lastScroll;
    // Retarget at the actually painted position and instantaneous visual
    // velocity. A pair of updates before vsync retains the last available
    // sample instead of inventing a zero-speed frame.
    _carryVelocity = allowUnpainted ? _lastVelocity : null;
    _lastVelocity = _carryVelocity;
    _sampleTimeMs = 0;
    _sampleX = _origin!.left;
    return true;
  }

  @override
  bool shouldRepaint(RenderEditablePainter? oldPainter) =>
      !identical(oldPainter, this);

  @override
  void paint(Canvas canvas, Size size, RenderEditable renderEditable) {
    final value = getValue();
    final selection = renderEditable.selection;
    if (!renderEditable.hasFocus ||
        renderEditable.readOnly ||
        renderEditable.obscureText ||
        renderEditable.floatingCursorOn ||
        selection == null ||
        selection != value.selection ||
        !MotionTextFieldState._eligibleCaret(value)) {
      reset();
      if (getActive()) rejectMotion();
      return;
    }

    final actual = renderEditable.getLocalRectForCaret(selection.extent);
    if (!actual.isFinite || actual.isEmpty) {
      reset();
      if (getActive()) rejectMotion();
      return;
    }
    final scroll = renderEditable.offset.pixels;
    _paintedValue = value;
    _endpoint = actual;
    _lastSize = renderEditable.size;
    _lastScroll = scroll;

    if (!getActive()) {
      visibleRect = actual;
      _clearVelocity();
      return; // Native cursor paints; we add no pixels.
    }
    final origin = _origin;
    final nativeBounds = Offset.zero & renderEditable.size;
    final heightMatches =
        origin != null && (origin.height - actual.height).abs() < 1.5;
    final dy = origin == null ? 0.0 : actual.center.dy - origin.center.dy;
    final sameLine =
        origin != null &&
        heightMatches &&
        dy.abs() < 1.5 &&
        (origin.center.dx - actual.center.dx).abs() <
            math.min(168, actual.height * 9);
    final sameWidth =
        _originSize != null &&
        (_originSize!.width - renderEditable.size.width).abs() < .5;
    final noScroll =
        _originScroll != null && (_originScroll! - scroll).abs() < .5;
    final within =
        origin != null &&
        nativeBounds.inflate(.5).contains(origin.center) &&
        nativeBounds.inflate(.5).contains(actual.center);
    final adjacentLine =
        heightMatches && dy.abs() >= 1.5 && dy.abs() <= actual.height * 1.8;
    if (within && sameWidth && noScroll && sameLine) {
      visibleRect = _sameLineTravel(origin, actual);
      // The paint travels only between its last visible and native
      // destination geometry. Native geometry is untouched.
      _rememberPaint(visibleRect!);
    } else if (sameWidth &&
        noScroll &&
        adjacentLine &&
        nativeBounds.inflate(.5).contains(actual.center)) {
      // On Return or a natural wrap, the old and actual new caret are far
      // apart. The destination is painted immediately, with only a 2dp
      // travel in the line's direction, never a diagonal sweep over text.
      _clearVelocity();
      final settle = actual.shift(
        Offset(0, -dy.sign * 2 * (1 - getProgress())),
      );
      visibleRect = settle.top >= 0 && settle.bottom <= nativeBounds.bottom
          ? settle
          : actual;
    } else {
      visibleRect = actual;
      _clearVelocity();
      rejectMotion();
    }

    // A new edit is visible even during the off phase of the old blink.
    // After travel the renderer resumes native blinking.
    final color = getColor();
    final paint = Paint()..color = color;
    canvas.save();
    canvas.clipRect(nativeBounds);
    final r = visibleRect!;
    if (lively() && sameLine && within && sameWidth && noScroll) {
      // Stretch the trailing edge only in flight. No blur, trail texture
      // or duplicate caret remains at either endpoint.
      final distance = actual.left - origin.left;
      final progress = distance.abs() < .01
          ? 1.0
          : ((r.left - origin.left) / distance).clamp(0.0, 1.0);
      // Derive both trailing edge and stretch from the actual monotone
      // paint, not from the previous velocity or a competing ease clock.
      // Both edges then move only toward the destination.
      final tail =
          -distance.sign *
          math.min(4.0, distance.abs() * .18) *
          4 *
          progress *
          (1 - progress);
      final body = Rect.fromLTRB(
        r.left + math.min(0, tail),
        r.top + tail.abs() * .27,
        r.right + math.max(0, tail),
        r.bottom - tail.abs() * .27,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(body, const Radius.circular(3)),
        Paint()..color = color.withValues(alpha: color.a * .32),
      );
    }
    final radius = renderEditable.cursorRadius;
    if (radius == null) {
      canvas.drawRect(r, paint);
    } else {
      canvas.drawRRect(RRect.fromRectAndRadius(r, radius), paint);
    }
    canvas.restore();
  }
}

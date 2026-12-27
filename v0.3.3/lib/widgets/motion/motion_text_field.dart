import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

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
          duration: const Duration(milliseconds: 86),
        )
        ..addListener(_tick)
        ..addStatusListener(_status);

  late final _CaretSurface _surface = _CaretSurface(
    getValue: () => widget.controller.value,
    getProgress: () => Curves.easeOutCubic.transform(_travel.value),
    getActive: () => _active,
    getColor: () => _tone,
    rejectMotion: _rejectAfterPaint,
  );

  bool _active = false, _reduced = false, _supported = false, _queued = false;
  bool _bindQueued = false;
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
    _reduced = media.disableAnimations || media.accessibleNavigation;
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
      text == '\n' || (!text.contains('\n') && text.characters.length <= 2);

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
    if (ac && bc && a.composing.start != b.composing.start) return false;
    if (!ac && bc && b.composing.start != math.min(ao, bo)) return false;
    if (ac && !bc) {
      // A small candidate commit (for example ni -> 你) is safe to settle
      // visually. Longer conversion/segmentation stays native, as do edits
      // that change the text outside the composing span.
      final start = a.composing.start;
      if (bo < start ||
          a.text.substring(0, start) != b.text.substring(0, start)) {
        return false;
      }
      final source = a.text.substring(start, ao);
      final target = b.text.substring(start, bo);
      return !source.contains('\n') &&
          !target.contains('\n') &&
          source.characters.length <= 4 &&
          target.characters.length <= 2;
    }
    final count = (bo - ao).abs();
    if (count == 0 || count > 12) return false;
    final oldPrefix = a.text.substring(0, ao);
    final newPrefix = b.text.substring(0, bo);
    if (newPrefix.startsWith(oldPrefix)) {
      return _shortEdit(newPrefix.substring(oldPrefix.length));
    }
    if (oldPrefix.startsWith(newPrefix)) {
      return _shortEdit(oldPrefix.substring(newPrefix.length));
    }
    return false;
  }

  void _onValue() {
    final value = widget.controller.value;
    final before = _previous;
    _previous = value;
    final render = _render;
    if (_canEnhance &&
        render != null &&
        render.attached &&
        identical(render.foregroundPainter, _surface) &&
        !render.floatingCursorOn &&
        _adjacent(before, value) &&
        _surface.prepare(before, allowUnpainted: _active)) {
      final wasActive = _active;
      _active = true;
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
        // Hide only the ordinary painted caret for 86ms. The actual native
        // geometry, caret visibility notifier and selection model are intact.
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
    required this.getActive,
    required this.getColor,
    required this.rejectMotion,
  });

  final TextEditingValue Function() getValue;
  final double Function() getProgress;
  final bool Function() getActive;
  final Color Function() getColor;
  final VoidCallback rejectMotion;

  Rect? visibleRect, _endpoint, _origin;
  TextEditingValue? _paintedValue;
  Size? _lastSize, _originSize;
  double? _lastScroll, _originScroll;

  void refresh() => notifyListeners();

  void reset() {
    visibleRect = _endpoint = _origin = null;
    _paintedValue = null;
    _originSize = _lastSize = null;
    _originScroll = _lastScroll = null;
  }

  bool prepare(TextEditingValue previous, {required bool allowUnpainted}) {
    // Two real IME updates may be delivered before the next vsync. When an
    // already accepted adjacent edit is pending, retarget from the last
    // *painted* rect rather than skipping motion or extrapolating glyphs.
    if ((!allowUnpainted && _paintedValue != previous) ||
        _paintedValue == null ||
        visibleRect == null ||
        _endpoint == null) {
      return false;
    }
    _origin = visibleRect;
    _originSize = _lastSize;
    _originScroll = _lastScroll;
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
            math.min(58, actual.height * 3);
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
      visibleRect = Rect.lerp(origin, actual, getProgress())!;
    } else if (sameWidth &&
        noScroll &&
        adjacentLine &&
        nativeBounds.inflate(.5).contains(actual.center)) {
      // On Return or a natural wrap, the old and actual new caret are far
      // apart. The destination is painted immediately, with only a 2dp
      // travel in the line's direction, never a diagonal sweep over text.
      final settle = actual.shift(
        Offset(0, -dy.sign * 2 * (1 - getProgress())),
      );
      visibleRect = settle.top >= 0 && settle.bottom <= nativeBounds.bottom
          ? settle
          : actual;
    } else {
      visibleRect = actual;
      rejectMotion();
    }

    // Honor Flutter's own blinking and visibility; it retains the real
    // caret location during the entire motion.
    if (!renderEditable.showCursor.value) return;
    final color = getColor();
    final paint = Paint()..color = color;
    canvas.save();
    canvas.clipRect(nativeBounds);
    final r = visibleRect!;
    final radius = renderEditable.cursorRadius;
    if (radius == null) {
      canvas.drawRect(r, paint);
    } else {
      canvas.drawRRect(RRect.fromRectAndRadius(r, radius), paint);
    }
    canvas.restore();
  }
}

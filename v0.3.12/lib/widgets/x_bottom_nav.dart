import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
// X-style bottom navigation for 人大附中论坛 (RDFZ Forum 0.3.0).
// Drop at: lib/widgets/x_bottom_nav.dart
//
// Measured from X Android scroll recording (1080x2400, DPR ≈ 2.75 → 393dp wide),
// frame ref/v2full/f001.png — see README.md for numbers.
//
// Self-contained (flutter SDK only). Colours are local constants mirroring the
// X dark palette; the integrator may swap them for XColors from
// package:tweaxy/theme/x_theme.dart once that part lands.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:tweaxy/widgets/x_icons.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/elastic_press.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/theme/x_theme.dart'
    show CampusPalette, XDims, kXFont, kXFontFallback;

/// Glyphs drawn by [XNavIconPainter], close to X's line icons.
enum XNavGlyph { home, search, bookmark, profile, notifications, messages }

class XBottomNavItem {
  const XBottomNavItem({
    required this.glyph,
    required this.label,
    this.badgeCount = 0,
    this.showDot = false,
  });

  final XNavGlyph glyph;

  /// Used for semantics/tooltips only — X shows no visible labels.
  final String label;

  /// Number badge (blue circle, white digits) at icon top-right. 0 = none.
  final int badgeCount;

  /// Small blue dot without number (X uses it for "new posts" on home).
  final bool showDot;

  XBottomNavItem copyWith({int? badgeCount, bool? showDot}) => XBottomNavItem(
    glyph: glyph,
    label: label,
    badgeCount: badgeCount ?? this.badgeCount,
    showDot: showDot ?? this.showDot,
  );
}

/// Default 4 tabs from the original app: 首页 / 搜索 / 收藏 / 我的.
const List<XBottomNavItem> kForumNavItems = <XBottomNavItem>[
  XBottomNavItem(glyph: XNavGlyph.home, label: '首页'),
  XBottomNavItem(glyph: XNavGlyph.search, label: '搜索'),
  XBottomNavItem(glyph: XNavGlyph.bookmark, label: '收藏'),
  XBottomNavItem(glyph: XNavGlyph.profile, label: '我的'),
];

class XNavDims {
  XNavDims._();

  /// Bar content height above the system gesture inset (158px/2.75 ≈ 57.5dp
  /// measured incl. a ~4dp inset on the recording device → 53dp content).
  static const double barHeight = XDims.navBarHeight;

  /// Icon box (glyph drawn inside ~21–22dp, measured 58px/2.75).
  static const double iconSize = 24;
  static const double badgeDiameter = 16; // 44px / 2.75
  static const double badgeFontSize = 11;
  static const double dotDiameter = 6;
  static const double dividerWidth = 0.5;
}

class _NavColors {
  static const Color icon = Color(0xFFE7E9EA); // X primary text
}

/// X-style bottom navigation bar.
///
/// [visibility] 1.0 = fully shown, 0.0 = slid fully below the screen. Drive
/// it from the scroll scaffold (X hides the bar progressively while scrolling
/// down and brings it back progressively while scrolling up; frames f005→f008
/// show the bar sliding down and fading in ~3 frames ≈ 120 ms).
class XBottomNav extends StatelessWidget {
  const XBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.items = kForumNavItems,
    this.visibility = 1.0,
    this.onReselect,
    this.onCompose,
    this.bare = false,
    this.preview = false,
  });

  /// true → icons row only (host draws the frosted bar + handles hiding).
  final bool bare, preview;

  final int currentIndex;
  final ValueChanged<int> onTap;

  /// Called when the already-selected tab is tapped again (X scrolls to top).
  final ValueChanged<int>? onReselect;

  /// Action (not a destination); original four destination indices remain stable.
  final VoidCallback? onCompose;
  final List<XBottomNavItem> items;
  final double visibility;

  /// Total height including the bottom system inset.
  static double fullHeight(BuildContext context) =>
      XNavDims.barHeight + MediaQuery.paddingOf(context).bottom;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final double inset = MediaQuery.paddingOf(context).bottom;
    final double h = XNavDims.barHeight + inset;
    // A retained destination has its own fixed semantic selection. Only the
    // indicator and glyphs follow the live clock, not five gesture/ink trees.
    final motion = ShellNavMotion.inputOf(context);
    final retained =
        !preview &&
        motion != null &&
        motion.retainedDestinations &&
        motion.onDrop != null &&
        items.length == motion.from.length;
    final ime = motion?.keyboardInset ?? 0;
    final double raw = MediaQuery.disableAnimationsOf(context)
        ? (visibility > .5 ? 1 : 0)
        : visibility.clamp(0.0, 1.0);
    // When the real keyboard moves in, the bar follows the available travel
    // instead of sitting over suggestion rows above the keyboard.
    final keyboardVisibility = 1 - (ime / math.max(h, 1)).clamp(0.0, 1.0);
    final double v = raw * keyboardVisibility;
    final connected =
        motion != null &&
        (retained || motion.selected == currentIndex) &&
        items.length == motion.from.length;
    final buttons = Row(
      children: <Widget>[
        for (int i = 0; i < items.length; i++) ...[
          if (onCompose != null && i == items.length ~/ 2)
            Expanded(
              child: _ComposeButton(onTap: onCompose!, preview: preview),
            ),
          Expanded(
            child: _NavButton(
              item: items[i],
              selectionMotion: connected ? motion : null,
              index: i,
              selected: i == currentIndex,
              onTap: () {
                if (i == currentIndex) {
                  onReselect?.call(i);
                } else {
                  onTap(i);
                }
              },
            ),
          ),
        ],
      ],
    );
    // A single sliding selection surface under the real button row.
    // AnimatedAlign starts from the currently painted location on retarget.
    final index = currentIndex.clamp(0, math.max(0, items.length - 1));
    final alignment = Alignment(
      items.length <= 1 ? 0 : -1 + 2 * index / (items.length - 1),
      0,
    );
    final Widget row = SizedBox(
      height: XNavDims.barHeight,
      child: retained
          ? Builder(
              builder: (context) {
                final current = ShellNavMotion.dockOf(context, currentIndex)!;
                return _Dock(
                  motion: current,
                  active: current.selected == currentIndex,
                  compose: onCompose != null,
                  child: buttons,
                );
              },
            )
          : connected && motion.onDrop != null
          ? _Dock(motion: motion, compose: onCompose != null, child: buttons)
          : Stack(
              fit: StackFit.expand,
              children: [
                if (items.isNotEmpty && onCompose == null)
                  IgnorePointer(
                    child: AnimatedAlign(
                      alignment: alignment,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      curve: SceneMotion.snap,
                      child: FractionallySizedBox(
                        widthFactor: 1 / items.length,
                        child: Center(
                          child: Container(
                            width: 38,
                            height: 30,
                            decoration: BoxDecoration(
                              color: p.accentFill.withValues(alpha: .20),
                              borderRadius: BorderRadius.circular(15),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                buttons,
              ],
            ),
    );
    if (preview) return row;
    final style = AppearanceScope.maybeOf(context)?.dock ?? DockStyle.capsule;
    final rounded = connected && style == DockStyle.capsule;
    final track = DecoratedBox(
      position: DecorationPosition.background,
      decoration: BoxDecoration(
        color: rounded ? p.navBarBg : null,
        borderRadius: rounded ? BorderRadius.circular(28) : null,
        border: rounded
            ? Border.all(color: p.divider, width: .8)
            : Border(top: BorderSide(color: p.divider, width: .5)),
      ),
      child: row,
    );
    final surface = Padding(
      padding: EdgeInsets.symmetric(horizontal: rounded ? 6 : 0),
      child: track,
    );
    if (bare) return surface;
    final Widget bar = Container(
      height: h,
      padding: EdgeInsets.only(bottom: inset),
      color: p.navBarBg,
      child: surface,
    );

    // Keep the same focus/interaction subtree at all visibility values.
    return Transform.translate(
      offset: Offset(0, h * (1 - v)),
      child: ExcludeFocus(
        excluding: v < .05,
        child: ExcludeSemantics(
          excluding: v < .05,
          child: IgnorePointer(ignoring: v < .05, child: bar),
        ),
      ),
    );
  }
}

// Physical slots include the compose control; destinations do not. The
// same continuous mapping drives the paper selector, icon ink and release.
double _dockDestination(double slot, int count, bool compose) {
  if (!compose) return slot.clamp(0.0, count - 1.0);
  final gap = count ~/ 2;
  if (slot < gap - 1) return slot;
  if (slot > gap + 1) return slot - 1;
  return gap - 1 + (slot - gap + 1) / 2;
}

double _dockWeight(double slot, int count, bool compose, int index) =>
    (1 - (_dockDestination(slot, count, compose) - index).abs()).clamp(
      0.0,
      1.0,
    );

class _DockPreview extends InheritedWidget {
  const _DockPreview({
    required this.motion,
    required this.finger,
    required this.compose,
    required super.child,
  });
  final ShellNavMotion? motion;
  final ValueListenable<double?> finger;
  final bool compose;
  static _DockPreview? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DockPreview>();
  @override
  bool updateShouldNotify(_DockPreview oldWidget) =>
      oldWidget.motion != motion ||
      oldWidget.finger != finger ||
      oldWidget.compose != compose;
}

/// A drag previews selection without creating pages or touching the feed.
/// Page changes happen once, on release. The shell takes over the exact
/// fractional position so the new retained bar can continue the animation.
class _Dock extends StatefulWidget {
  const _Dock({
    this.active = true,
    required this.motion,
    required this.child,
    required this.compose,
  });
  final bool active;
  final ShellNavMotion motion;
  final Widget child;
  final bool compose;
  @override
  State<_Dock> createState() => _DockState();
}

class _DockState extends State<_Dock> {
  final _finger = ValueNotifier<double?>(null);
  int? _pointer;
  int _pointerEpoch = 0;
  bool _released = false, _cancelled = false, _ending = false;
  int get _count => widget.motion.from.length;
  int get _slots => _count + (widget.compose ? 1 : 0);
  int get _gap => _count ~/ 2;
  bool get _rtl => Directionality.of(context) == TextDirection.rtl;

  @override
  void didUpdateWidget(_Dock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active && !widget.active) {
      // A different tab can win while this pointer is still down.
      ++_pointerEpoch;
      _pointer = null;
      _ending = false;
      _finger.value = null;
    }
  }

  void _track(Offset offset) {
    if (!widget.active || _pointer == null) return;
    final width = context.size?.width ?? 0;
    if (width <= 0) return;
    final x = _rtl ? width - offset.dx : offset.dx;
    _finger.value = (x * _slots / width - .5).clamp(0.0, _slots - 1.0);
  }

  void _pointerDown(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _pointerEpoch++;
    _released = _cancelled = false;
  }

  void _pointerUp(PointerUpEvent event) {
    if (_pointer != event.pointer) return;
    _released = true;
    final epoch = _pointerEpoch;
    scheduleMicrotask(() {
      if (mounted &&
          epoch == _pointerEpoch &&
          _finger.value == null &&
          !_ending)
        _pointer = null;
    });
  }

  void _pointerCancel(PointerCancelEvent event) {
    if (_pointer != event.pointer) return;
    _cancelled = true;
    if (_finger.value != null) {
      _finish(cancel: true);
    } else if (!_ending) {
      _pointer = null;
    }
  }

  void _finish({bool cancel = false}) {
    final x = _finger.value;
    if (x == null || !mounted || _ending) return;
    _ending = true;
    final epoch = _pointerEpoch;
    // Flutter's drag recognizer can end an accepted drag on PointerCancel,
    // not just PointerUp. Settle only after raw delivery for this event.
    // A cancelled touch previews ink back to the same authoritative tab.
    scheduleMicrotask(() {
      if (!mounted || epoch != _pointerEpoch) return;
      final cancelled = cancel || _cancelled || !_released;
      _ending = false;
      _pointer = null;
      _finger.value = null;
      final drop = widget.motion.onDrop;
      if (drop == null) return;
      final pos = _dockDestination(x, _count, widget.compose);
      final from = List<double>.generate(
        _count,
        (i) => _dockWeight(x, _count, widget.compose, i),
        growable: false,
      );
      // The entire center button is neutral on drag release, including edges.
      final neutral = widget.compose && (x - _gap).abs() <= .5;
      drop(cancelled || neutral ? widget.motion.selected : pos.round(), from);
    });
  }

  @override
  void dispose() {
    _finger.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: (d) => _track(d.localPosition),
      onHorizontalDragUpdate: (d) => _track(d.localPosition),
      onHorizontalDragCancel: () => _finish(cancel: true),
      onHorizontalDragEnd: (_) => _finish(),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _pointerDown,
        onPointerUp: _pointerUp,
        onPointerCancel: _pointerCancel,
        child: Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              child: !widget.active
                  ? const SizedBox.shrink()
                  : RepaintBoundary(
                      child: CustomPaint(
                        key: const Key('forum-dock'),
                        painter: DockSelectionPainter(
                          widget.motion,
                          _finger,
                          widget.compose,
                          _rtl,
                          MediaQuery.disableAnimationsOf(context),
                          p.schoolAccent,
                          AppearanceScope.maybeOf(context)?.dock ??
                              DockStyle.capsule,
                          AppearanceScope.maybeOf(context)?.motion ??
                              MotionStyle.vivid,
                          p.isDark,
                        ),
                      ),
                    ),
            ),
            _DockPreview(
              motion: widget.active ? widget.motion : null,
              finger: _finger,
              compose: widget.compose,
              child: widget.child,
            ),
          ],
        ),
      ),
    );
  }
}

class DockSelectionPainter extends CustomPainter {
  DockSelectionPainter(
    this.motion,
    this.finger,
    this.compose,
    this.rtl,
    this.reduced,
    this.tint,
    this.style,
    this.effect,
    this.dark,
  ) : super(repaint: Listenable.merge([motion.progress, finger]));

  final ShellNavMotion motion;
  final ValueNotifier<double?> finger;
  final bool compose, rtl, reduced;
  final Color tint;
  final DockStyle style;
  final MotionStyle effect;
  final bool dark;
  int get _count => motion.from.length;
  int get _slots => _count + (compose ? 1 : 0);
  int _slot(int i) => i + (compose && i >= _count ~/ 2 ? 1 : 0);
  double get _start {
    var sum = 0.0;
    for (var i = 0; i < _count; i++) {
      sum += _slot(i) * motion.from[i];
    }
    return sum;
  }

  /// In units of button spacing, with the first destination at zero.
  double get position {
    final to = _slot(motion.selected).toDouble();
    if (finger.value != null) return finger.value!;
    if (reduced) return to;
    return to +
        (_start - to) *
            (1 - SceneMotion.glide.transform(motion.progress.value));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || _count == 0) return;
    final unit = size.width / _slots;
    final x = (position + .5) * unit;
    final center = Offset(rtl ? size.width - x : x, size.height / 2);
    final distance = (_slot(motion.selected) - _start).abs();
    final t = motion.progress.value;
    // Small compression near landing gives way to a round resting shape.
    final stretch = reduced || effect != MotionStyle.vivid
        ? 0.0
        : finger.value != null
        ? .26
        : math.sin(math.pi * t) * (1 - t * 1.45) * math.min(1.0, distance);
    final width = math.min(64.0, unit * .82);
    final rect = Rect.fromCenter(
      center: center,
      width: math.min(
        width + math.min(32.0, unit * .48) * stretch,
        2 * math.min(x, size.width - x),
      ),
      height: math.min(38.0, size.height - 6) - 5 * stretch,
    );
    final capsule = RRect.fromRectAndRadius(rect, const Radius.circular(24));
    if (style == DockStyle.capsule) {
      canvas.drawRRect(
        capsule,
        Paint()..color = tint.withValues(alpha: dark ? .21 : .12),
      );
      if (finger.value != null) {
        canvas.drawRRect(
          capsule,
          Paint()
            ..color = tint.withValues(alpha: .44)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
      }
      return;
    }
    if (style == DockStyle.halo) {
      final oval = Rect.fromCenter(
        center: center,
        width: rect.width * 1.25,
        height: size.height,
      );
      canvas.drawOval(
        oval,
        Paint()
          ..shader = RadialGradient(
            colors: [
              tint.withValues(alpha: dark ? .35 : .24),
              tint.withValues(alpha: 0),
            ],
          ).createShader(oval),
      );
    }
    final mark = Rect.fromCenter(
      center: Offset(center.dx, size.height - 5),
      width: style == DockStyle.halo ? 4 + 8 * stretch : rect.width * .44,
      height: style == DockStyle.halo ? 4 : 3,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(mark, const Radius.circular(3)),
      Paint()..color = tint,
    );
  }

  @override
  bool shouldRepaint(DockSelectionPainter old) =>
      old.motion != motion ||
      old.finger != finger ||
      old.compose != compose ||
      old.rtl != rtl ||
      old.reduced != reduced ||
      old.tint != tint ||
      old.style != style ||
      old.effect != effect ||
      old.dark != dark;
}

class _ComposeButton extends StatelessWidget {
  const _ComposeButton({required this.onTap, required this.preview});
  final bool preview;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Semantics(
      key: const Key('nav-compose'),
      button: true,
      label: preview ? '预览动效' : '发帖',
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: preview ? '预览动效' : '发帖',
        excludeFromSemantics: true,
        child: InkResponse(
          onTap: onTap,
          containedInkWell: true,
          excludeFromSemantics: true,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          radius: 24,
          child: ElasticPress(
            tint: p.background.withAlpha(38),
            radius: 16,
            feedbackSize: const Size.square(32),
            paintInkOverChild: true,
            scale: .86,
            child: Center(
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: p.accentFill,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: XIcon(XIcons.plus, color: p.onAccent, size: 22),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
    required this.index,
    this.selectionMotion,
  });

  final XBottomNavItem item;
  final ShellNavMotion? selectionMotion;
  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: item.label,
        excludeFromSemantics: true,
        child: InkResponse(
          onTap: onTap,
          excludeFromSemantics: true,
          containedInkWell: true,
          highlightShape: BoxShape.circle,
          radius: 18,
          highlightColor: Colors.transparent,
          splashColor: Colors.transparent,
          child: ElasticPress(
            tint: p.pressed,
            radius: 18,
            feedbackSize: const Size.square(36),
            scale: .89,
            child: Center(
              child: SizedBox(
                width: XNavDims.iconSize + 16,
                height: XNavDims.iconSize + 12,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: <Widget>[
                    if (selectionMotion != null)
                      Builder(
                        builder: (context) {
                          final preview = _DockPreview.maybeOf(context);
                          final current = preview == null
                              ? selectionMotion
                              : preview.motion;
                          if (current == null) return const SizedBox.shrink();
                          if (preview == null &&
                              current.from[index] ==
                                  (index == current.selected ? 1.0 : 0.0)) {
                            return XIcon(
                              _sharedNavIcon(item.glyph, selected),
                              size: 22,
                              color: selected
                                  ? p.schoolAccent
                                  : p.secondaryText,
                            );
                          }
                          return RepaintBoundary(
                            child: CustomPaint(
                              key: ValueKey('shell-nav-ink-$index'),
                              size: const Size.square(22),
                              painter: ShellNavInkPainter(
                                motion: current,
                                index: index,
                                finger: preview?.finger,
                                compose: preview?.compose ?? false,
                                glyph: item.glyph,
                                inactiveColor: p.secondaryText,
                                activeColor: p.schoolAccent,
                                lively:
                                    !MediaQuery.disableAnimationsOf(context) &&
                                    (AppearanceScope.maybeOf(context)?.motion ??
                                            MotionStyle.vivid) ==
                                        MotionStyle.vivid,
                              ),
                            ),
                          );
                        },
                      )
                    else
                      AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : SceneMotion.feedback,
                        switchInCurve: SceneMotion.snap,
                        switchOutCurve: Curves.easeIn,
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.center,
                          children: [
                            if (previous.isNotEmpty) previous.last,
                            if (current != null) current,
                          ],
                        ),
                        child: XIcon(
                          _sharedNavIcon(item.glyph, selected),
                          key: ValueKey<bool>(selected),
                          size: 22,
                          color: selected ? p.schoolAccent : p.secondaryText,
                        ),
                      ),
                    if (item.badgeCount > 0)
                      Positioned(
                        left: 20 + 2,
                        top: -2,
                        child: _Badge(count: item.badgeCount),
                      )
                    else if (item.showDot)
                      const Positioned(left: 20 + 6, top: 2, child: _Dot()),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A single paint-only transition on the shell's existing selection clock.
/// A short lift follows the interpolated weight, so even an interrupted
/// transition keeps its position. The bar and hit boxes stay stationary.
/// There is no animated layout, second ticker, or broad opacity compositor.
class ShellNavInkPainter extends CustomPainter {
  ShellNavInkPainter({
    required this.motion,
    required this.index,
    required this.glyph,
    required this.inactiveColor,
    required this.activeColor,
    this.lively = true,
    this.finger,
    this.compose = false,
  }) : super(
         repaint: finger == null
             ? motion.progress
             : Listenable.merge([motion.progress, finger]),
       );

  final ShellNavMotion motion;
  final int index;
  final XNavGlyph glyph;
  final Color inactiveColor, activeColor;

  final ValueListenable<double?>? finger;
  final bool compose;
  // Preview uses the same fractional sample as DockSelectionPainter and
  // _finish. The true selected semantics remain attached to the actual tab.
  double get weight {
    final slot = finger?.value;
    return slot == null
        ? motion.weight(index).clamp(0.0, 1.0)
        : _dockWeight(slot, motion.from.length, compose, index);
  }

  final bool lively;
  double get _pulse {
    if (!lively) return 0;
    final w = weight;
    return w > 0 && w < 1 ? math.sin(math.pi * w) : 0;
  }

  double get inkScale => 1 + .106 * _pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final pulse = _pulse;
    if (pulse == 0) {
      _drawGlyph(canvas, size);
      return;
    }
    final center = size.center(Offset.zero);
    canvas.save();
    canvas.translate(center.dx, center.dy - 2.4 * pulse);
    final tilt = switch (glyph) {
      XNavGlyph.search => -.19,
      XNavGlyph.bookmark => .12,
      _ => .0,
    };
    canvas.rotate(tilt * pulse);
    canvas.scale(1 + .106 * pulse, 1 + .146 * pulse);
    canvas.translate(-center.dx, -center.dy);
    _drawGlyph(canvas, size);
    canvas.restore();
  }

  void _drawGlyph(Canvas canvas, Size size) {
    final w = weight;
    final stroke = size.shortestSide * XIconSizes.strokeRatio;
    final inactive = _sharedNavIcon(glyph, false);
    final active = _sharedNavIcon(glyph, true);
    void draw(XIcons icon, Color color, [double? width]) {
      XIconPainter(
        icon,
        color: color,
        strokeWidth: width ?? stroke,
      ).paint(canvas, size);
    }

    if (w <= 0) {
      draw(inactive, inactiveColor);
      return;
    }
    if (w >= 1) {
      draw(active, activeColor);
      return;
    }
    final color = Color.lerp(inactiveColor, activeColor, w)!;
    if (glyph == XNavGlyph.search) {
      // The search states share identical geometry; thicken one live stroke.
      draw(inactive, color, stroke * (1 + .35 * w));
    } else if (inactive == active) {
      draw(inactive, color);
    } else if (glyph == XNavGlyph.home) {
      // Preserve both unique door shapes and the existing glyph-local cutout.
      // The underlying icon may use its original tiny mask; no widget-level
      // Opacity layers or new broad saveLayer are introduced here.
      draw(inactive, color.withValues(alpha: 1 - w));
      draw(active, color.withValues(alpha: w));
    } else {
      // Bookmark/person/bell share their outlines. Keep one solid contour
      // while the matching selected fill grows, instead of two ghost icons.
      draw(active, color.withValues(alpha: w));
      draw(inactive, color);
    }
  }

  @override
  bool shouldRepaint(ShellNavInkPainter old) =>
      old.motion != motion ||
      old.finger != finger ||
      old.compose != compose ||
      old.lively != lively ||
      old.index != index ||
      old.glyph != glyph ||
      old.inactiveColor != inactiveColor ||
      old.activeColor != activeColor;
}

class _Badge extends StatelessWidget {
  const _Badge({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final String text = count > 99 ? '99+' : '$count';
    return Container(
      constraints: const BoxConstraints(
        minWidth: XNavDims.badgeDiameter,
        minHeight: XNavDims.badgeDiameter,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: p.badge,
        borderRadius: BorderRadius.circular(XNavDims.badgeDiameter / 2),
        border: Border.all(color: p.raisedSurface, width: 1.5),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        style: TextStyle(
          fontFamily: kXFont,
          fontFamilyFallback: kXFontFallback,
          color: p.onAccent,
          fontSize: XNavDims.badgeFontSize,
          fontWeight: FontWeight.w700,
          height: 1.1,
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot();
  @override
  Widget build(BuildContext context) => Container(
    width: XNavDims.dotDiameter,
    height: XNavDims.dotDiameter,
    decoration: BoxDecoration(
      color: CampusPalette.of(context).badge,
      shape: BoxShape.circle,
    ),
  );
}

/// Line icon in X's style; [filled] = selected state.
class XNavIcon extends StatelessWidget {
  const XNavIcon({
    super.key,
    required this.glyph,
    required this.filled,
    this.size = XNavDims.iconSize,
    this.color = _NavColors.icon,
  });

  final XNavGlyph glyph;
  final bool filled;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: XNavIconPainter(glyph: glyph, filled: filled, color: color),
  );
}

/// Draws glyphs on a 24×24 design grid, scaled to the canvas.
class XNavIconPainter extends CustomPainter {
  XNavIconPainter({
    required this.glyph,
    required this.filled,
    required this.color,
  });

  final XNavGlyph glyph;
  final bool filled;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = filled ? 2.6 : 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Paint fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    switch (glyph) {
      case XNavGlyph.home:
        _home(canvas, stroke, fill);
      case XNavGlyph.search:
        _search(canvas, stroke);
      case XNavGlyph.bookmark:
        _bookmark(canvas, stroke, fill);
      case XNavGlyph.profile:
        _profile(canvas, stroke, fill);
      case XNavGlyph.notifications:
        _bell(canvas, stroke, fill);
      case XNavGlyph.messages:
        _bubble(canvas, stroke, fill);
    }
    canvas.restore();
  }

  void _home(Canvas c, Paint s, Paint f) {
    // Rounded house, X style: roof peak, flat base, door notch when outlined.
    final Path p = Path()
      ..moveTo(3.2, 10.4)
      ..lineTo(12, 3.4)
      ..lineTo(20.8, 10.4)
      ..lineTo(20.8, 19.2)
      ..quadraticBezierTo(20.8, 20.8, 19.2, 20.8)
      ..lineTo(4.8, 20.8)
      ..quadraticBezierTo(3.2, 20.8, 3.2, 19.2)
      ..close();
    if (filled) {
      c.drawPath(p, f);
      c.drawPath(p, s..strokeWidth = 1.2);
    } else {
      c.drawPath(p, s);
      final Path door = Path()
        ..moveTo(9.4, 20.8)
        ..lineTo(9.4, 15.2)
        ..quadraticBezierTo(9.4, 14, 10.6, 14)
        ..lineTo(13.4, 14)
        ..quadraticBezierTo(14.6, 14, 14.6, 15.2)
        ..lineTo(14.6, 20.8);
      c.drawPath(door, s);
    }
  }

  void _search(Canvas c, Paint s) {
    // X fills nothing for search; selection = heavier stroke.
    c.drawCircle(const Offset(10.6, 10.6), 6.9, s);
    c.drawLine(const Offset(15.7, 15.7), const Offset(20.6, 20.6), s);
  }

  void _bookmark(Canvas c, Paint s, Paint f) {
    final Path p = Path()
      ..moveTo(5.5, 4.8)
      ..quadraticBezierTo(5.5, 3, 7.3, 3)
      ..lineTo(16.7, 3)
      ..quadraticBezierTo(18.5, 3, 18.5, 4.8)
      ..lineTo(18.5, 21)
      ..lineTo(12, 16.6)
      ..lineTo(5.5, 21)
      ..close();
    if (filled) c.drawPath(p, f);
    c.drawPath(p, s);
  }

  void _profile(Canvas c, Paint s, Paint f) {
    final Rect head = Rect.fromCircle(
      center: const Offset(12, 7.8),
      radius: 4.2,
    );
    final Path body = Path()
      ..moveTo(3.8, 20.6)
      ..quadraticBezierTo(4.4, 13.8, 12, 13.8)
      ..quadraticBezierTo(19.6, 13.8, 20.2, 20.6)
      ..close();
    if (filled) {
      c.drawOval(head, f);
      c.drawPath(body, f);
    }
    c.drawOval(head, s);
    c.drawPath(body, s);
  }

  void _bell(Canvas c, Paint s, Paint f) {
    final Path p = Path()
      ..moveTo(4.5, 17.5)
      ..lineTo(6, 15.4)
      ..lineTo(6, 10.2)
      ..cubicTo(6, 6.6, 8.7, 4, 12, 4)
      ..cubicTo(15.3, 4, 18, 6.6, 18, 10.2)
      ..lineTo(18, 15.4)
      ..lineTo(19.5, 17.5)
      ..close();
    if (filled) c.drawPath(p, f);
    c.drawPath(p, s);
    c.drawArc(
      Rect.fromCircle(center: const Offset(12, 18.2), radius: 2.6),
      0,
      math.pi,
      false,
      s,
    );
  }

  void _bubble(Canvas c, Paint s, Paint f) {
    final Path p = Path()
      ..addOval(Rect.fromCircle(center: const Offset(12.6, 11.2), radius: 8.2));
    final Path tail = Path()
      ..moveTo(6.3, 16.2)
      ..lineTo(3.6, 20.6)
      ..lineTo(8.6, 18.6);
    if (filled) {
      c.drawPath(p, f);
      c.drawPath(tail..close(), f);
    }
    c.drawPath(p, s);
    c.drawPath(tail, s);
  }

  @override
  bool shouldRepaint(XNavIconPainter old) =>
      old.glyph != glyph || old.filled != filled || old.color != color;
}

XIcons _sharedNavIcon(XNavGlyph g, bool on) => switch (g) {
  XNavGlyph.home => on ? XIcons.homeFilled : XIcons.home,
  XNavGlyph.search => on ? XIcons.searchBold : XIcons.search,
  XNavGlyph.bookmark => on ? XIcons.bookmarkFilled : XIcons.bookmark,
  XNavGlyph.profile => on ? XIcons.profileFilled : XIcons.profile,
  XNavGlyph.notifications => on ? XIcons.bellFilled : XIcons.bell,
  XNavGlyph.messages => XIcons.more,
};

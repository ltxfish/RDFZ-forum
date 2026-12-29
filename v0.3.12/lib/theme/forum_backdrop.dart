import 'dart:io';
import 'package:flutter/material.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';

/// A single opaque canvas per route, below ink and media. Its position is
/// independent of the scroll offset. The content never changes parent on
/// wallpaper switches, which preserves drafts, focus and scroll controllers.
class ForumCanvas extends StatelessWidget {
  const ForumCanvas({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      // The SDK legitimately changes its route/gesture wrappers each tick.
      // The paper itself does not: keep the inherited backdrop consumer a
      // stable child rather than rebuilding image/gradient and switcher on
      // every move. Theme and actual appearance changes still rebuild it.
      const Positioned.fill(child: IgnorePointer(child: _CanvasBackdrop())),
      child,
    ],
  );
}

class _CanvasBackdrop extends StatelessWidget {
  const _CanvasBackdrop();

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final a = AppearanceScope.maybeOf(context);
    return !p.hasBackdrop || a == null || !a.localExperienceActive
        ? ColoredBox(color: p.background)
        : RepaintBoundary(
            child: ForumBackdrop(
              palette: p,
              kind: a.background,
              photo: a.photo,
              strength: a.strength,
            ),
          );
  }
}

typedef _BackdropSource = (ForumBackground, String?);

/// Opaque background samples mix only below the true page/preview content.
/// A retarget begins at the *currently drawn* mixture, not the last chosen
/// tile. This is the same interrupted-tween principle as a directly
/// manipulated shared-axis/content transition; no route screenshot or
/// decorative perpetual animation is involved.
class ForumBackdrop extends StatefulWidget {
  const ForumBackdrop({
    super.key,
    required this.palette,
    required this.kind,
    required this.strength,
    this.photo,
    this.sample = false,
  });
  final ForumBackground kind;
  final int strength;
  final CampusPalette palette;
  final String? photo;
  final bool sample;

  @override
  State<ForumBackdrop> createState() => _ForumBackdropState();
}

class _ForumBackdropState extends State<ForumBackdrop>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, value: 1);
  late _BackdropSource _target = _sourceOf(widget);
  late Map<_BackdropSource, double> _from = {_target: 1};
  Duration _duration = const Duration(milliseconds: 230);

  static _BackdropSource _sourceOf(ForumBackdrop widget) =>
      (widget.kind, widget.kind == ForumBackground.photo ? widget.photo : null);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion =
        AppearanceScope.maybeOf(context)?.motion ?? MotionStyle.vivid;
    _duration =
        widget.sample ||
            MediaQuery.disableAnimationsOf(context) ||
            motion == MotionStyle.off
        ? Duration.zero
        : Duration(milliseconds: motion == MotionStyle.quick ? 170 : 230);
    if (_duration == Duration.zero) _settle(_target);
  }

  // Convert the source-over compositor to normalized colour weights. A
  // reversal can then retain every actually visible contribution instead of
  // dropping a previous AnimatedSwitcher's child or dimming the whole preview.
  Map<_BackdropSource, double> _mix() {
    final t = Curves.easeOut.transform(_clock.value);
    final result = <_BackdropSource, double>{
      for (final entry in _from.entries) entry.key: entry.value * (1 - t),
    };
    result.update(_target, (v) => v + t, ifAbsent: () => t);
    result.removeWhere((_, weight) => weight <= 0);
    return result;
  }

  void _settle(_BackdropSource source) {
    _target = source;
    _from = {source: 1};
    _clock.value = 1;
  }

  @override
  void didUpdateWidget(covariant ForumBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _sourceOf(widget);
    // Explicit deletion/replacement must never retain the removed private
    // photo as an outgoing animation layer. All other selections are reversible.
    final removedPhoto =
        oldWidget.photo != null && oldWidget.photo != widget.photo;
    if (_duration == Duration.zero || removedPhoto) {
      _settle(next);
      return;
    }
    if (next == _target) return;
    _from = _mix();
    _target = next;
    _clock.duration = _duration;
    _clock.forward(from: 0);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Same picture/layer widgets are retained during the individual tick.
    // Colour and strength changes from the real HSV/strength sliders are
    // immediate; they never allocate another crossfade clock.
    final layers = <_BackdropSource, Widget>{
      for (final source in {..._from.keys, _target})
        source: _buildSource(source),
    };
    return AnimatedBuilder(
      animation: _clock,
      builder: (context, _) {
        final mix = _mix();
        // Keep the zero-alpha destination mounted for image decode before
        // its first visible frame. A settled source remains the same element.
        mix.putIfAbsent(_target, () => 0);
        // Each source is opaque. Drawing each source above the cumulative
        // lower sources with alpha w/sum(w) gives exactly the normalized mix.
        // An interrupted transition therefore has the same first frame.
        var total = 0.0;
        return Stack(
          fit: StackFit.expand,
          children: [
            for (final entry in mix.entries)
              // The first source is fully opaque; no unnecessary Opacity
              // layer when one choice is settled.
              Opacity(
                key: ValueKey(entry.key),
                opacity: entry.value == 0
                    ? 0
                    : (entry.value / (total += entry.value)).clamp(0.0, 1.0),
                child: layers[entry.key]!,
              ),
          ],
        );
      },
    );
  }

  Widget _buildSource(_BackdropSource source) {
    final p = widget.palette;
    final level = widget.strength.clamp(0, 100) / 100.0;
    final showPhoto = source.$1 == ForumBackground.photo && source.$2 != null;
    final showCampus = source.$1 == ForumBackground.campus;
    final hasImage = showPhoto || showCampus;
    final glow = source.$1 == ForumBackground.mist;
    final backdrop = p.background;
    final intensity = widget.sample ? .78 : (p.isDark ? .23 : .18) * level;
    final accent = p.isDark ? p.selectionAccent : p.accentFill;
    return ColoredBox(
      color: backdrop,
      child: hasImage
          ? Stack(
              fit: StackFit.expand,
              children: [
                Image(
                  image: showPhoto
                      ? FileImage(File(source.$2!)) as ImageProvider
                      : ResizeImage(
                          const AssetImage('assets/campus.jpg'),
                          width: 1440,
                        ),
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.low,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => ColoredBox(color: backdrop),
                ),
                ColoredBox(color: backdrop.withValues(alpha: 1 - intensity)),
              ],
            )
          : DecoratedBox(
              decoration: BoxDecoration(
                gradient: glow
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        stops: const [0, .46, 1],
                        colors: [
                          Color.lerp(backdrop, accent, intensity * 1.25)!,
                          backdrop,
                          Color.lerp(
                            backdrop,
                            p.isDark
                                ? const Color(0xffa48ada)
                                : const Color(0xff7760ac),
                            intensity * .92,
                          )!,
                        ],
                      )
                    : null,
                color: glow ? null : backdrop,
              ),
            ),
    );
  }
}

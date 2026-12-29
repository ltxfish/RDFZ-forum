import 'package:flutter/material.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'forum_color.dart';

/// Small local filters share the same editable control and 48 dp clear target.
/// The caller keeps its controller when changing categories or routes.
class LocalFilterField extends StatelessWidget {
  const LocalFilterField({
    super.key,
    required this.fieldKey,
    required this.controller,
    required this.focus,
    required this.hint,
    required this.onChanged,
  });
  final Key fieldKey;
  final TextEditingController controller;
  final FocusNode focus;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final radius = BorderRadius.circular(p.minimal ? 10 : 24);
    return MotionTextField(
      key: fieldKey,
      controller: controller,
      focusNode: focus,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      onTapOutside: (_) => focus.unfocus(),
      textAlignVertical: TextAlignVertical.center,
      style: TextStyle(fontSize: 15, height: 1.3, color: p.primaryText),
      decoration: InputDecoration(
        filled: true,
        fillColor: p.field,
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: p.selectionAccent),
        ),
        hintText: hint,
        hintMaxLines: 1,
        hintStyle: TextStyle(color: p.secondaryText),
        contentPadding: const EdgeInsets.symmetric(vertical: 11),
        prefixIcon: Icon(
          Icons.search_rounded,
          size: 22,
          color: p.secondaryText,
        ),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: '清空搜索',
                icon: Icon(
                  Icons.cancel_rounded,
                  size: 19,
                  color: p.secondaryText,
                ),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
      ),
    );
  }
}

/// Keep action emphasis distinct from a quiet empty-state or title mark.
/// Existing surfaces keep their original vivid function marks by default.
enum DiscoveryMarkPresentation { vivid, ink, outline }

class FunctionMark extends StatelessWidget {
  const FunctionMark(
    this.icon,
    this.tone, {
    super.key,
    this.size = 40,
    this.presentation = DiscoveryMarkPresentation.vivid,
  });
  final IconData icon;
  final ForumTone tone;
  final double size;
  final DiscoveryMarkPresentation presentation;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final vivid = presentation == DiscoveryMarkPresentation.vivid;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * .32),
          gradient: vivid ? tone.gradient : null,
          border: presentation == DiscoveryMarkPresentation.outline
              ? Border.all(color: p.divider, width: .8)
              : null,
        ),
        child: SizedBox.square(
          dimension: size,
          child: Icon(
            icon,
            size: size * .58,
            color: vivid ? Colors.white : p.primaryText,
          ),
        ),
      ),
    );
  }
}

class DiscoverySection extends StatelessWidget {
  const DiscoverySection(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final heading = Semantics(
      header: true,
      child: Text(
        title,
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: p.primaryText,
        ),
      ),
    );
    final meta = trailing == null
        ? null
        : DefaultTextStyle.merge(
            style: TextStyle(
              fontFamily: kXFont,
              fontFamilyFallback: kXFontFallback,
              color: p.secondaryText,
              fontSize: 13,
            ),
            child: trailing!,
          );
    final stack =
        MediaQuery.textScalerOf(context).scale(13) * 14 >
        MediaQuery.sizeOf(context).width - 34;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 16, 9),
      child: stack
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [heading, if (meta != null) meta],
            )
          : Row(
              children: [
                Expanded(child: heading),
                if (meta != null) meta,
              ],
            ),
    );
  }
}

IconData? communityGlyph(String id) => switch (id) {
  'local-demo-photo-community' => Icons.camera_alt_rounded,
  'local-demo-reading-community' => Icons.auto_stories_rounded,
  _ => null,
};

class DiscoveryPanel extends StatelessWidget {
  const DiscoveryPanel({
    super.key,
    required this.child,
    this.margin = const EdgeInsets.symmetric(horizontal: 14),
  });
  final Widget child;
  final EdgeInsets margin;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Padding(
      padding: margin,
      child: Material(
        color: p.raisedSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.panelRadius),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

class DiscoveryEmpty extends StatelessWidget {
  const DiscoveryEmpty(
    this.title,
    this.message,
    this.icon,
    this.tone, {
    super.key,
    this.action,
    this.markPresentation = DiscoveryMarkPresentation.vivid,
  });
  final String title, message;
  final IconData icon;
  final ForumTone tone;
  final Widget? action;
  final DiscoveryMarkPresentation markPresentation;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return ShellContentReveal(
      key: ValueKey(title),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 42, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FunctionMark(icon, tone, size: 56, presentation: markPresentation),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: p.primaryText,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.5,
                color: p.secondaryText,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 14), action!],
          ],
        ),
      ),
    );
  }
}

typedef FilterItem<T> = ({T value, String label, IconData icon, int count});

enum DiscoveryFilterPresentation { filled, paper, outline }

/// The tap target stays put as the icon lifts and settles. Keep the label width
/// stable while interpolating the ink and background, including on reversal.
class FilterStrip<T> extends StatelessWidget {
  const FilterStrip({
    super.key,
    required this.items,
    required this.value,
    required this.onSelect,
    this.presentation = DiscoveryFilterPresentation.filled,
  });
  final List<FilterItem<T>> items;
  final T value;
  final ValueChanged<T> onSelect;
  final DiscoveryFilterPresentation presentation;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final quick = AppearanceScope.maybeOf(context)?.motion == MotionStyle.quick;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final radius = p.minimal ? 9.0 : 22.0;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(14, 4, 6, 2),
      child: Row(
        children: [
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(right: 7),
              child: Semantics(
                button: true,
                selected: item.value == value,
                label: '${item.label}，${item.count} 项',
                excludeSemantics: true,
                onTap: () => onSelect(item.value),
                child: Builder(
                  builder: (chip) {
                    final selected = item.value == value;
                    return InkWell(
                      key: ValueKey('filter-${item.value}'),
                      borderRadius: BorderRadius.circular(radius),
                      splashFactory: NoSplash.splashFactory,
                      onTap: () {
                        onSelect(item.value);
                        final box = chip.findRenderObject();
                        if (box != null)
                          Scrollable.of(chip).position.ensureVisible(
                            box,
                            alignment: .5,
                            duration: reduce
                                ? Duration.zero
                                : SceneMotion.count,
                            curve: SceneMotion.settle,
                          );
                      },
                      child: ShellContact(
                        radius: radius,
                        scale: .96,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Center(
                            child: TweenAnimationBuilder<double>(
                              duration: reduce
                                  ? Duration.zero
                                  : quick
                                  ? SceneMotion.feedback
                                  : SceneMotion.arrival,
                              curve: SceneMotion.settle,
                              tween: Tween(end: selected ? 1 : 0),
                              builder: (_, t, __) {
                                final ink = Color.lerp(
                                  p.secondaryText,
                                  p.selectionAccent,
                                  t,
                                )!;
                                return Container(
                                  decoration: BoxDecoration(
                                    color: Color.lerp(
                                      presentation ==
                                              DiscoveryFilterPresentation.filled
                                          ? p.field
                                          : p.surface,
                                      p.selectionAccent.withValues(
                                        alpha: p.isDark ? .21 : .12,
                                      ),
                                      t,
                                    ),
                                    borderRadius: BorderRadius.circular(radius),
                                    border:
                                        presentation ==
                                            DiscoveryFilterPresentation.outline
                                        ? Border.all(
                                            color: Color.lerp(
                                              p.divider,
                                              p.selectionAccent.withValues(
                                                alpha: .35,
                                              ),
                                              t,
                                            )!,
                                            width: .7,
                                          )
                                        : null,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Transform.scale(
                                        scale: 1 + t * (1 - t) * .55,
                                        child: Icon(
                                          item.icon,
                                          size: 17,
                                          color: ink,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        item.label,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: ink,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        '${item.count}',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

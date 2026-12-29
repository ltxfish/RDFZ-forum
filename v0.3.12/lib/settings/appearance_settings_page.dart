import 'package:tweaxy/widgets/x_bottom_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/motion/scene_motion.dart';
import 'package:tweaxy/brand/rdfz_mark.dart';
import 'package:tweaxy/theme/appearance_controller.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/theme/forum_backdrop.dart';
import 'package:tweaxy/widgets/motion/shell_motion.dart';
import 'package:tweaxy/widgets/motion/theme_reveal.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';

/// Explicit appearance preferences. The controller owns actual application
/// theme, reading scale and native storage. A preview is rendered from those
/// same palette/text tokens, never a screenshot or an imitation setting.
class AppearanceSettingsPage extends StatelessWidget {
  const AppearanceSettingsPage({super.key});

  void _apply(BuildContext context, VoidCallback change) {
    // An older quick-theme reveal may still be on screen. Settle it before
    // an explicit mode (including system) or palette/size change. The new
    // choice commits immediately; accent ink may ease while the live theme
    // changes, but there is never a screenshot per colour tap.
    context
        .findAncestorStateOfType<ThemeRevealHostState>()
        ?.finishForInteraction();
    change();
  }

  void _selectMode(
    BuildContext context,
    AppearanceController appearance,
    CampusAppearanceMode mode,
  ) {
    final targetDark = mode.resolveDark(
      MediaQuery.platformBrightnessOf(context),
    );
    // A second tap on the currently painted choice may cancel a still
    // pending reveal. Route it into the same reveal host even if brightness
    // has not changed; then commit the explicit (rather than system) mode.
    final samePaint = targetDark == appearance.isDark;
    ThemeRevealHost.setMode(
      context,
      toDark: targetDark,
      currentDark: appearance.isDark,
      apply: (_) => appearance.setMode(mode),
    );
    if (samePaint && appearance.mode != mode) appearance.setMode(mode);
  }

  // At a real choice only, measure the previous selected swatch's actual
  // visual circle (not its larger 48dp hit area). Otherwise the old picture
  // could briefly show two check marks while the radial colour wipe expands.
  List<Rect> _selectedSwatchDiscs(BuildContext container) {
    final result = <Rect>[];
    void visit(Element e) {
      final w = e.widget;
      if (w is _AccentSwatchButton && w.selected) {
        void circle(Element element) {
          final child = element.widget;
          if (child is Container &&
              child.decoration is BoxDecoration &&
              (child.decoration as BoxDecoration).shape == BoxShape.circle) {
            final box = element.findRenderObject();
            if (box is RenderBox && box.attached && box.hasSize) {
              result.add(
                Rect.fromPoints(
                  box.localToGlobal(Offset.zero),
                  box.localToGlobal(box.size.bottomRight(Offset.zero)),
                ),
              );
            }
          } else {
            element.visitChildElements(circle);
          }
        }

        e.visitChildElements(circle);
      } else {
        e.visitChildElements(visit);
      }
    }

    container.visitChildElements(visit);
    return result;
  }

  Future<void> _editAccent(
    BuildContext context,
    AppearanceController appearance,
    BuildContext page,
  ) async {
    final revealAnchor = AccentReturnSurface.anchorOf(
      context,
      previousSelectionDiscs: _selectedSwatchDiscs(page),
    );
    final value = await Navigator.of(context).push<Color>(
      ForumMaterialPageRoute<Color>(
        builder: (_) => _CustomAccentPage(
          initial: appearance.customAccent ?? appearance.accent.day,
          preset: appearance.accent,
        ),
      ),
    );
    if (value != null && context.mounted) {
      ThemeRevealHost.accent(
        context,
        changed:
            appearance.customAccent != Color(value.toARGB32() | 0xff000000),
        returningEditor: true,
        localEditorAnchor: revealAnchor,
        apply: () => appearance.setCustomAccent(value),
      );
    }
  }

  @override
  Widget build(BuildContext context) =>
      AccentReturnSurface(builder: _buildAppearance);

  Widget _buildAppearance(BuildContext context) {
    final appearance = AppearanceScope.of(context);
    final p = CampusPalette.of(context);
    final scale = MediaQuery.textScalerOf(context);
    final toolbarHeight = (scale.scale(17) * 1.4 + 4).clamp(
      XDims.toolbarHeight,
      double.infinity,
    );
    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        backgroundColor: p.background,
        surfaceTintColor: Colors.transparent,
        foregroundColor: p.primaryText,
        elevation: 0,
        toolbarHeight: toolbarHeight,
        titleSpacing: 0,
        leading: const BackButton(),
        actions: [
          TextButton.icon(
            key: const Key('appearance-background'),
            onPressed: () => Navigator.of(context).push(
              ForumMaterialPageRoute<void>(
                builder: (_) => const _BackgroundPage(),
              ),
            ),
            icon: const Icon(Icons.wallpaper_rounded, size: 19),
            label: const Text('背景'),
          ),
          const SizedBox(width: 5),
        ],
        title: const Text(
          '外观',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(.5),
          child: Divider(height: .5, thickness: .5, color: p.divider),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          key: const PageStorageKey('appearance-settings-scroll'),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
          children: [
            const _Heading('实时预览'),
            const SizedBox(height: 6),
            const _AppearancePreview(key: Key('appearance-preview')),
            const SizedBox(height: 18),
            const _Heading('界面模式'),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final horizontal =
                    constraints.maxWidth >= 266 && scale.scale(14) <= 19;
                return _ChoiceGrid(
                  columns: horizontal ? 3 : 1,
                  children: [
                    for (final mode in CampusAppearanceMode.values)
                      Builder(
                        builder: (buttonContext) => _Choice(
                          key: Key('appearance-mode-${mode.name}'),
                          selected: appearance.mode == mode,
                          label: mode.label,
                          onTap: () =>
                              _selectMode(buttonContext, appearance, mode),
                          child: _ChoiceCaption(
                            label: mode.label,
                            selected: appearance.mode == mode,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            const _Heading('主题颜色'),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns =
                    constraints.maxWidth >= 342 && scale.scale(14) <= 16
                    ? 6
                    : constraints.maxWidth / 3 >= scale.scale(14) * 4 + 18
                    ? 3
                    : 2;
                return _ChoiceGrid(
                  columns: columns,
                  children: [
                    for (final accent in CampusAccent.values)
                      Builder(
                        builder: (swatch) => _AccentSwatchButton(
                          key: Key('appearance-accent-${accent.name}'),
                          label: accent.label,
                          color: accent.foregroundFor(
                            Theme.of(context).brightness,
                          ),
                          selected:
                              appearance.customAccent == null &&
                              appearance.accent == accent,
                          onTap: () => ThemeRevealHost.accent(
                            swatch,
                            changed:
                                appearance.customAccent != null ||
                                appearance.accent != accent,
                            previousSelectionDiscs: _selectedSwatchDiscs(
                              context,
                            ),
                            apply: () => appearance.setAccent(accent),
                          ),
                        ),
                      ),
                    for (final choice in _warmAccents)
                      Builder(
                        builder: (swatch) => _AccentSwatchButton(
                          key: Key('appearance-accent-${choice.$1}'),
                          label: choice.$2,
                          color: choice.$3,
                          selected: appearance.customAccent == choice.$3,
                          onTap: () => ThemeRevealHost.accent(
                            swatch,
                            changed: appearance.customAccent != choice.$3,
                            previousSelectionDiscs: _selectedSwatchDiscs(
                              context,
                            ),
                            apply: () => appearance.setCustomAccent(choice.$3),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 6),
            Builder(
              builder: (entry) => _CustomAccentEntry(
                key: const Key('appearance-accent-custom'),
                color: appearance.customAccent ?? appearance.accent.day,
                paintColor: p.accentSample,
                showValue: appearance.customAccent != null,
                onTap: () => _editAccent(entry, appearance, context),
              ),
            ),
            const SizedBox(height: 18),
            const _DockTuner(),
            const SizedBox(height: 18),
            const _Heading('阅读字号'),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) => _ChoiceGrid(
                columns: constraints.maxWidth / 3 >= scale.scale(14) * 2 + 40
                    ? 3
                    : 1,
                children: [
                  for (final reading in CampusReadingSize.values)
                    _Choice(
                      key: Key('appearance-reading-${reading.name}'),
                      selected: appearance.readingSize == reading,
                      label: reading.label,
                      onTap: () => _apply(
                        context,
                        () => appearance.setReadingSize(reading),
                      ),
                      child: _ChoiceCaption(
                        label: reading.label,
                        selected: appearance.readingSize == reading,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '保留系统设置的更大字号。',
              style: TextStyle(fontSize: 13, color: p.secondaryText),
            ),
            const SizedBox(height: 12),
            if (appearance.saveError != null) ...[
              // A persistent error is a true retry action, not a transient
              // snackbar; its content remains available to large text/AT.
              Semantics(
                liveRegion: true,
                child: Text(
                  appearance.saveError!,
                  style: TextStyle(fontSize: 14, color: p.danger),
                ),
              ),
              _ActionRow(
                key: const Key('appearance-retry'),
                icon: Icons.refresh,
                label: '重试保存',
                onTap: appearance.retrySave,
              ),
            ],
            _ActionRow(
              key: const Key('appearance-reset'),
              icon: Icons.restore,
              label: '恢复默认外观',
              onTap: () => _apply(context, appearance.resetAppearance),
            ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      label,
      style: TextStyle(
        color: CampusPalette.of(context).primaryText,
        fontSize: 15,
        fontWeight: FontWeight.w500,
      ),
    ),
  );
}

class _ChoiceGrid extends StatelessWidget {
  const _ChoiceGrid({required this.columns, required this.children});
  final int columns;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) => Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final child in children)
          SizedBox(
            width: (box.maxWidth - (columns - 1) * 6) / columns,
            child: child,
          ),
      ],
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.selected,
    required this.label,
    required this.onTap,
    required this.child,
  });
  final bool selected;
  final String label;
  final VoidCallback onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(22);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          excludeFromSemantics: true,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          child: ShellContact(
            scale: 1,
            radius: 18,
            feedbackInsets: const EdgeInsets.symmetric(
              horizontal: 2,
              vertical: 5,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChoiceCaption extends StatelessWidget {
  const _ChoiceCaption({required this.label, required this.selected});
  final String label;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final singleRow = box.maxWidth > 180;
        final caption = Text(
          label,
          textAlign: singleRow ? TextAlign.start : TextAlign.center,
          style: TextStyle(
            color: selected ? p.primaryText : p.secondaryText,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            fontSize: 15,
          ),
        );
        return Row(
          mainAxisAlignment: singleRow
              ? MainAxisAlignment.start
              : MainAxisAlignment.center,
          children: [
            if (singleRow)
              Expanded(child: caption)
            else
              Flexible(child: caption),
            const SizedBox(width: 5),
            SizedBox(
              width: 18,
              child: selected
                  ? Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: p.selectionAccent,
                    )
                  : null,
            ),
          ],
        );
      },
    );
  }
}

const _warmAccents = <(String, String, Color)>[
  ('clay', '陶红', Color(0xFFAA565C)),
  ('tea', '茶棕', Color(0xFF88643A)),
];

String _rgbHex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).toUpperCase().padLeft(6, '0')}';

class _AccentSwatchButton extends StatelessWidget {
  const _AccentSwatchButton({
    super.key,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          excludeFromSemantics: true,
          borderRadius: BorderRadius.circular(24),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          child: ShellContact(
            radius: 18,
            feedbackSize: const Size.square(36),
            feedbackInsets: const EdgeInsets.only(top: 4),
            feedbackAlignment: Alignment.topCenter,
            paintInkOverChild: true,
            scale: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      padding: const EdgeInsets.all(2),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: p.strongBorder.withValues(alpha: .45),
                            width: .5,
                          ),
                        ),
                        child: selected
                            ? Icon(
                                Icons.check,
                                size: 18,
                                color: color.computeLuminance() > .18
                                    ? Colors.black
                                    : Colors.white,
                              )
                            : null,
                      ),
                    ),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: p.primaryText,
                        fontSize: 14,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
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

class _CustomAccentEntry extends StatelessWidget {
  const _CustomAccentEntry({
    super.key,
    required this.color,
    required this.paintColor,
    required this.showValue,
    required this.onTap,
  });
  final Color color, paintColor;
  final bool showValue;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final caption = Text(
      '自定义颜色',
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: p.primaryText,
      ),
    );
    final hex = Text(
      _rgbHex(color),
      style: TextStyle(fontSize: 13, color: p.secondaryText),
    );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        onTap: onTap,
        child: ShellContact(
          radius: 12,
          scale: 1,
          feedbackInsets: const EdgeInsets.symmetric(
            horizontal: 3,
            vertical: 3,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: paintColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: p.strongBorder),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        // The actual title and optional HEX have the same
                        // natural layout before and after a choice. Keep the
                        // unselected row's one visible title centered, never
                        // paint or expose an unselected HEX to accessibility.
                        // This also keeps the live controls below the row
                        // registered to the outgoing colour-reveal picture.
                        Visibility(
                          visible: showValue,
                          maintainState: true,
                          maintainAnimation: true,
                          maintainSize: true,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [caption, hex],
                          ),
                        ),
                        if (!showValue) caption,
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: p.secondaryText),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Editing stays local to this route. Dragging the colour plane or hue/
/// saturation/value sliders only repaints a small preview. One confirmed RGB
/// value is committed by the caller; cancel/back cannot change global prefs.
class _CustomAccentPage extends StatefulWidget {
  const _CustomAccentPage({required this.initial, required this.preset});
  final Color initial;
  final CampusAccent preset;
  @override
  State<_CustomAccentPage> createState() => _CustomAccentPageState();
}

class _CustomAccentPageState extends State<_CustomAccentPage> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial);
  late Color _draft = widget.initial;
  late final TextEditingController _hex = TextEditingController(
    text: _rgbHex(widget.initial),
  );
  final FocusNode _focus = FocusNode();
  static final _hexPrefix = RegExp(r'^[0-9a-fA-F]{0,6}$');
  bool _valid = true;
  bool _hexError = false;
  ThemeData? _exitTheme;

  ThemeData get _editorTheme => _exitTheme ?? Theme.of(context);
  CampusPalette get _editorPalette =>
      _editorTheme.extension<CampusPalette>() ??
      CampusPalette.forBrightness(_editorTheme.brightness);

  @override
  void initState() {
    super.initState();
    _focus.addListener(_finishHexEditing);
  }

  void _finishHexEditing() {
    if (!_focus.hasFocus && !_valid && !_hexError) {
      setState(() => _hexError = true);
    }
  }

  void _fromHex(String raw) {
    final value = raw.trim();
    final text = value.startsWith('#') ? value.substring(1) : value;
    final canComplete = _hexPrefix.hasMatch(text);
    final parsed = canComplete && text.length == 6
        ? int.parse(text, radix: 16)
        : null;
    setState(() {
      _valid = parsed != null;
      // A short draft is not an error while the person is still typing.
      // Keep the editor at its normal height and leave Apply disabled.
      _hexError = !canComplete;
      if (parsed != null) {
        _draft = Color(0xFF000000 | parsed);
        _hsv = HSVColor.fromColor(_draft);
      }
    });
  }

  void _fromHsv(HSVColor color) {
    setState(() {
      _hsv = color;
      _draft = Color(color.toColor().toARGB32() | 0xFF000000);
      _valid = true;
      _hexError = false;
      final next = _rgbHex(_draft);
      if (_hex.text != next) {
        _hex.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
        );
      }
    });
  }

  @override
  void dispose() {
    _focus.removeListener(_finishHexEditing);
    _hex.dispose();
    _focus.dispose();
    super.dispose();
  }

  Widget _slider(
    String name,
    String id,
    double value,
    double max,
    ValueChanged<double> change,
  ) {
    final p = _editorPalette;
    final ramp = switch (id) {
      'hue' => const [
        Colors.red,
        Colors.yellow,
        Colors.green,
        Colors.cyan,
        Colors.blue,
        Colors.purple,
        Colors.red,
      ],
      'saturation' => [
        _hsv.withSaturation(0).toColor(),
        _hsv.withSaturation(1).toColor(),
      ],
      _ => [Colors.black, _hsv.withValue(1).toColor()],
    };
    // The label and rail form a single slider row. Keep the original
    // label-to-track rhythm while the *native* slider owns the bottom
    // 48dp. No enlarged invisible widget intercepts a neighbouring row.
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Stack(
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      style: TextStyle(fontSize: 15, color: p.primaryText),
                    ),
                  ),
                  Text(
                    id == 'hue'
                        ? '${value.round()}°'
                        : '${(value * 100).round()}%',
                    style: TextStyle(fontSize: 14, color: p.secondaryText),
                  ),
                ],
              ),
              const SizedBox(height: 28),
            ],
          ),
          Positioned(
            left: 14,
            right: 14,
            height: 6,
            bottom: 11,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: ramp),
                borderRadius: BorderRadius.circular(3),
                border: Border.all(
                  color: p.strongBorder.withValues(alpha: .55),
                  width: .5,
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 48,
            child: SliderTheme(
              data: _editorTheme.sliderTheme.copyWith(
                trackShape: const _ColorRampTrack(),
                activeTrackColor: Colors.transparent,
                inactiveTrackColor: Colors.transparent,
                thumbShape: _ColorThumb(
                  fill: p.background,
                  outline: p.primaryText,
                ),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              ),
              child: Semantics(
                label: name,
                child: Slider(
                  key: Key('appearance-color-$id'),
                  min: 0,
                  max: max,
                  value: value.clamp(0.0, max),
                  thumbColor: p.selectionAccent,
                  semanticFormatterCallback: (v) =>
                      id == 'hue' ? '${v.round()} 度' : '${(v * 100).round()}%',
                  onChanged: change,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _editorPalette;
    final preview = CampusPalette.forBrightness(
      _editorTheme.brightness,
      accent: widget.preset,
      customAccent: _draft,
    );
    final header = (MediaQuery.textScalerOf(context).scale(17) * 1.4 + 4).clamp(
      XDims.toolbarHeight,
      double.infinity,
    );
    return Theme(
      data: _editorTheme,
      child: Scaffold(
        backgroundColor: p.canvas,
        appBar: AppBar(
          backgroundColor: p.background,
          surfaceTintColor: Colors.transparent,
          foregroundColor: p.primaryText,
          toolbarHeight: header,
          titleSpacing: 0,
          leading: const BackButton(),
          title: const Text(
            '自定义颜色',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: TextButton(
                key: const Key('appearance-color-apply'),
                onPressed: _valid
                    ? () {
                        // Commit the result now. Only the departing editor
                        // keeps its previously rendered ink, preventing a flash
                        // when the underlying preferences change on this tap.
                        setState(() => _exitTheme = Theme.of(context));
                        _focus.unfocus();
                        Navigator.of(context).pop(_draft);
                      }
                    : null,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: p.selectionAccent,
                ),
                child: const Text('应用'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
            children: [
              const _Heading('实时预览'),
              const SizedBox(height: 6),
              _AppearancePreview(
                key: const Key('appearance-color-preview'),
                palette: preview,
              ),
              const SizedBox(height: 12),
              _ColorPlane(
                key: const Key('appearance-color-plane'),
                hsv: _hsv,
                onChanged: _fromHsv,
              ),
              const SizedBox(height: 10),
              _slider(
                '色相',
                'hue',
                _hsv.hue,
                360,
                (v) => _fromHsv(_hsv.withHue(v)),
              ),
              _slider(
                '饱和度',
                'saturation',
                _hsv.saturation,
                1,
                (v) => _fromHsv(_hsv.withSaturation(v)),
              ),
              _slider(
                '亮度',
                'value',
                _hsv.value,
                1,
                (v) => _fromHsv(_hsv.withValue(v)),
              ),
              const SizedBox(height: 6),
              MotionTextField(
                key: const Key('appearance-color-hex'),
                controller: _hex,
                focusNode: _focus,
                keyboardType: TextInputType.visiblePassword,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                enableSuggestions: false,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[#0-9a-fA-F]')),
                  LengthLimitingTextInputFormatter(7),
                ],
                onChanged: _fromHex,
                onSubmitted: (_) {
                  if (!_valid) {
                    setState(() => _hexError = true);
                  }
                  _focus.unfocus();
                },
                decoration: InputDecoration(
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  labelText: 'HEX 颜色值',
                  hintText: '#RRGGBB',
                  errorText: _hexError ? '请输入六位十六进制颜色' : null,
                  errorMaxLines: 3,
                  prefixIcon: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: _draft,
                        shape: BoxShape.circle,
                        border: Border.all(color: p.strongBorder),
                      ),
                    ),
                  ),
                  filled: false,
                  border: UnderlineInputBorder(
                    borderSide: BorderSide(color: p.strongBorder, width: .7),
                  ),
                  enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: p.strongBorder, width: .7),
                  ),
                  focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(
                      color: p.selectionAccent,
                      width: 1.2,
                    ),
                  ),
                  errorBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: p.danger),
                  ),
                  focusedErrorBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: p.danger, width: 1.2),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '保持文字对比，点赞与身份色不随主题改变。',
                style: TextStyle(fontSize: 14, color: p.secondaryText),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ColorPlane extends StatelessWidget {
  const _ColorPlane({super.key, required this.hsv, required this.onChanged});
  final HSVColor hsv;
  final ValueChanged<HSVColor> onChanged;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth;
      final height = (width * .48).clamp(128.0, 190.0);
      void pick(Offset p) => onChanged(
        hsv
            .withSaturation((p.dx / width).clamp(0.0, 1.0))
            .withValue((1 - p.dy / height).clamp(0.0, 1.0)),
      );
      return Semantics(
        label: '饱和度与亮度色盘，下方也可分别调整',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => pick(d.localPosition),
          onPanStart: (d) => pick(d.localPosition),
          onPanUpdate: (d) => pick(d.localPosition),
          child: SizedBox(
            width: width,
            height: height,
            child: CustomPaint(painter: _ColorPlanePainter(hsv)),
          ),
        ),
      );
    },
  );
}

class _ColorPlanePainter extends CustomPainter {
  const _ColorPlanePainter(this.hsv);
  final HSVColor hsv;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(10));
    final hue = hsv.withSaturation(1).withValue(1).toColor();
    canvas.save();
    canvas.clipRRect(rr);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: [Colors.white, hue],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black],
        ).createShader(rect),
    );
    canvas.restore();
    final centre = Offset(
      (size.width * hsv.saturation).clamp(9.0, size.width - 9),
      (size.height * (1 - hsv.value)).clamp(9.0, size.height - 9),
    );
    canvas.drawCircle(
      centre,
      9,
      Paint()
        ..color = Colors.black54
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    canvas.drawCircle(
      centre,
      8,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.drawCircle(centre, 6, Paint()..color = hsv.toColor());
  }

  @override
  bool shouldRepaint(_ColorPlanePainter old) => old.hsv != hsv;
}

// Draw the native thumb at the original rail centre (14dp from the bottom)
// without shrinking/translating the actual 48dp hit or semantics rectangle.
class _ColorRampTrack extends RoundedRectSliderTrackShape {
  const _ColorRampTrack();
  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    return super
        .getPreferredRect(
          parentBox: parentBox,
          offset: offset,
          sliderTheme: sliderTheme,
          isEnabled: isEnabled,
          isDiscrete: isDiscrete,
        )
        .translate(0, (parentBox.size.height / 2) - 14);
  }
}

class _ColorThumb extends SliderComponentShape {
  const _ColorThumb({required this.fill, required this.outline});
  final Color fill, outline;
  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(17);
  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final radius = 7.0 + activationAnimation.value;
    context.canvas.drawCircle(center, radius, Paint()..color = fill);
    context.canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }
}

class _AppearancePreview extends StatelessWidget {
  const _AppearancePreview({super.key, this.palette});
  final CampusPalette? palette;
  @override
  Widget build(BuildContext context) {
    final p = palette ?? CampusPalette.of(context);
    final a = AppearanceScope.maybeOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(p.panelRadius),
      child: Stack(
        children: [
          Positioned.fill(
            child: ForumBackdrop(
              palette: p,
              kind: a?.background ?? ForumBackground.plain,
              photo: a?.photo,
              strength: a?.strength ?? 55,
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: CampusShape.radius(p.panelRadius),
              border: Border.all(color: p.divider, width: .5),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: p.field,
                          shape: BoxShape.circle,
                        ),
                        child: CustomPaint(
                          painter: RdfzMarkPainter(color: p.primaryText),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '校园随记',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: p.primaryText,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '全校',
                        style: TextStyle(color: p.schoolAccent, fontSize: 13),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '在熟悉的校园里，留下一点新发现。',
                    key: const Key('appearance-preview-body'),
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.35,
                      color: p.primaryText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Divider(height: 1, color: p.divider),
                  const SizedBox(height: 9),
                  ExcludeSemantics(
                    child: Row(
                      children: [
                        Icon(
                          Icons.chat_bubble_outline,
                          color: p.secondaryText,
                          size: 17,
                        ),
                        const SizedBox(width: 22),
                        Icon(Icons.favorite, color: p.like, size: 18),
                        const SizedBox(width: 22),
                        Icon(
                          Icons.bookmark_outline,
                          color: p.secondaryText,
                          size: 18,
                        ),
                        const Spacer(),
                        Icon(
                          Icons.arrow_upward_rounded,
                          color: p.schoolAccent,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    return Material(
      color: p.background,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: ShellContact(
          radius: 12,
          scale: 1,
          feedbackInsets: const EdgeInsets.symmetric(
            horizontal: 3,
            vertical: 3,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Row(
                children: [
                  Icon(icon, color: p.secondaryText, size: 19),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(fontSize: 15, color: p.primaryText),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Real shell bar with an isolated selection clock. Tapping or dragging here
/// only previews motion and cannot navigate, post, or change the reading tab.
class _DockTuner extends StatefulWidget {
  const _DockTuner();
  @override
  State<_DockTuner> createState() => _DockTunerState();
}

class _DockTunerState extends State<_DockTuner>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(
    vsync: this,
    value: 1,
    duration: SceneMotion.tab,
  );
  final _back = ShellBackRegistry();
  List<double> _from = const [1, 0, 0, 0];
  int _at = 0;
  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  void _select(int i, [List<double>? drag]) {
    final f = SceneMotion.glide.transform(_progress.value);
    final mode = AppearanceScope.of(context).motion;
    final next =
        drag ??
        List<double>.generate(
          4,
          (n) => _from[n] * (1 - f) + (n == _at ? f : 0),
        );
    setState(() {
      _from = next;
      _at = i;
    });
    if (mode == MotionStyle.off || MediaQuery.disableAnimationsOf(context)) {
      _progress.value = 1;
    } else {
      _progress.duration = mode.glide;
      _progress.forward(from: 0);
    }
  }

  void _demo() => _select(_at >= 2 ? 0 : 3);

  @override
  Widget build(BuildContext context) {
    final appearance = AppearanceScope.of(context);
    final p = CampusPalette.of(context);
    final scale = MediaQuery.textScalerOf(context);
    Widget strip<T extends Enum>(
      List<T> all,
      T value,
      String Function(T) title,
      void Function(T) choose,
    ) => LayoutBuilder(
      builder: (_, box) {
        final columns = box.maxWidth / 3 >= scale.scale(15) * 2 + 46 ? 3 : 1;
        final compact = columns == 3;
        final reduced = MediaQuery.disableAnimationsOf(context);
        final selected = all.indexOf(value);
        final fill = BoxDecoration(
          color: p.selectionAccent.withValues(alpha: .14),
          borderRadius: BorderRadius.circular(24),
        );
        return Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: LayoutBuilder(
                  builder: (_, measured) {
                    // The non-positioned grid supplies the real strip extent.
                    // Its three equally styled two-character commands use
                    // the actual accessibility line height (not a fixed dp
                    // row). Subtract the same 6dp run gap as _ChoiceGrid.
                    final cross =
                        (measured.maxHeight - 6 * (all.length - 1)) /
                        all.length;
                    return AnimatedAlign(
                      // A system layout-axis change is not a user selection.
                      // Start on the newly laid-out real selected command.
                      key: ValueKey(compact),
                      alignment: compact
                          ? Alignment(selected - 1.0, 0)
                          : Alignment(0, selected - 1.0),
                      duration: reduced
                          ? Duration.zero
                          : appearance.motion.glide,
                      curve: SceneMotion.glide,
                      child: SizedBox(
                        width: compact
                            ? (box.maxWidth - 12) / 3
                            : measured.maxWidth,
                        height: compact ? double.infinity : cross,
                        child: DecoratedBox(decoration: fill),
                      ),
                    );
                  },
                ),
              ),
            ),
            _ChoiceGrid(
              columns: columns,
              children: [
                for (final v in all)
                  _Choice(
                    key: Key('appearance-style-${v.name}'),
                    label: title(v),
                    selected: v == value,
                    onTap: () {
                      context
                          .findAncestorStateOfType<ThemeRevealHostState>()
                          ?.finishForInteraction();
                      choose(v);
                      _demo();
                    },
                    child: _ChoiceCaption(
                      label: title(v),
                      selected: v == value,
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Heading('界面风格'),
        const SizedBox(height: 10),
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: p.divider),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
            child: ShellNavMotion(
              progress: _progress,
              from: _from,
              selected: _at,
              keyboardInset: 0,
              back: _back,
              onDrop: _select,
              child: MediaQuery.removePadding(
                context: context,
                removeBottom: true,
                child: XBottomNav(
                  key: const Key('appearance-dock-preview'),
                  currentIndex: _at,
                  onTap: _select,
                  onCompose: _demo,
                  preview: true,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        strip(
          DockStyle.values,
          appearance.dock,
          (v) => v.label,
          appearance.setDock,
        ),
        const SizedBox(height: 16),
        const _Heading('动效强度'),
        const SizedBox(height: 8),
        strip(
          MotionStyle.values,
          appearance.motion,
          (v) => v.label,
          appearance.setMotion,
        ),
      ],
    );
  }
}

class _BackgroundPage extends StatefulWidget {
  const _BackgroundPage();

  @override
  State<_BackgroundPage> createState() => _BackgroundPageState();
}

class _BackgroundPageState extends State<_BackgroundPage> {
  bool _picking = false;
  String? _error;
  int? _draft;

  Future<void> _choosePhoto() async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final path = await const MethodChannel(
        'campus.local',
      ).invokeMethod<String>('pickBackdrop');
      if (!mounted || path == null || ModalRoute.isCurrentOf(context) == false)
        return;
      AppearanceScope.of(context).usePhoto(path);
    } on PlatformException catch (e) {
      _error = e.message ?? '图片读取失败，请换一张图片重试。';
    } on MissingPluginException {
      _error = '当前设备无法打开相册。';
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = AppearanceScope.of(context);
    final p = CampusPalette.of(context);
    final strength = _draft ?? a.strength;
    final r = BorderRadius.circular(p.panelRadius);
    final hideSlider = a.background == ForumBackground.plain;
    return Scaffold(
      backgroundColor: p.background,
      appBar: AppBar(
        leading: const BackButton(),
        titleSpacing: 0,
        title: const Text('页面背景'),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          children: [
            ClipRRect(
              borderRadius: r,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ForumBackdrop(
                      key: const Key('background-live-preview'),
                      palette: p,
                      kind: a.background,
                      strength: strength,
                      photo: a.photo,
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      borderRadius: r,
                      border: Border.all(color: p.divider),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: p.field,
                              radius: 18,
                              child: Icon(
                                Icons.nightlight_round,
                                color: p.selectionAccent,
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                '晚风与星轨',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: p.primaryText,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '晚自习前的十分钟，操场上空的月亮特别亮。有人想组个观星小队吗？',
                          style: TextStyle(
                            fontSize: 16,
                            height: 1.5,
                            color: p.primaryText,
                          ),
                        ),
                        const SizedBox(height: 28),
                        Container(
                          padding: const EdgeInsets.fromLTRB(13, 8, 8, 8),
                          decoration: BoxDecoration(
                            color: p.field,
                            borderRadius: BorderRadius.circular(
                              p.minimal ? 12 : 24,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.open_in_full_rounded,
                                size: 16,
                                color: p.secondaryText,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '写下你的回复…',
                                  style: TextStyle(
                                    color: p.secondaryText,
                                    fontSize: 15,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              CircleAvatar(
                                backgroundColor: p.accentFill,
                                radius: 16,
                                child: Icon(
                                  Icons.arrow_upward_rounded,
                                  size: 19,
                                  color: p.onAccent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _ChoiceGrid(
              columns:
                  MediaQuery.textScalerOf(context).scale(14) > 20 ||
                      MediaQuery.sizeOf(context).width < 310
                  ? 2
                  : 4,
              children: [
                for (final kind in ForumBackground.values)
                  Semantics(
                    button: true,
                    selected: a.background == kind,
                    child: InkWell(
                      key: Key('background-${kind.name}'),
                      onTap: _picking
                          ? null
                          : () {
                              if (kind == ForumBackground.photo &&
                                  a.photo == null) {
                                _choosePhoto();
                              } else {
                                setState(() {
                                  _error = null;
                                  _draft = null;
                                });
                                a.setBackground(kind);
                              }
                            },
                      borderRadius: r,
                      child: Column(
                        children: [
                          AnimatedContainer(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 160),
                            height: 80,
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              borderRadius: r,
                              border: Border.all(
                                color: a.background == kind
                                    ? p.selectionAccent
                                    : p.divider,
                                width: 1.5,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(
                                p.panelRadius - 3,
                              ),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  ForumBackdrop(
                                    palette: p,
                                    kind: kind,
                                    photo: a.photo,
                                    strength: 100,
                                    sample: true,
                                  ),
                                  if (kind == ForumBackground.photo &&
                                      a.photo == null)
                                    Center(
                                      child: _picking
                                          ? SizedBox.square(
                                              dimension: 20,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: p.selectionAccent,
                                              ),
                                            )
                                          : Icon(
                                              Icons
                                                  .add_photo_alternate_outlined,
                                              color: p.secondaryText,
                                            ),
                                    ),
                                  if (a.background == kind)
                                    Positioned(
                                      right: 5,
                                      bottom: 5,
                                      child: CircleAvatar(
                                        radius: 11,
                                        backgroundColor: p.accentFill,
                                        child: Icon(
                                          Icons.check_rounded,
                                          size: 15,
                                          color: p.onAccent,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            kind.label,
                            style: TextStyle(
                              fontSize: 14,
                              color: a.background == kind
                                  ? p.selectionAccent
                                  : p.primaryText,
                            ),
                          ),
                          const SizedBox(height: 5),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            Builder(
              builder: (context) {
                final controls = hideSlider
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              const Expanded(child: _Heading('背景浓度')),
                              Text(
                                '$strength%',
                                style: TextStyle(color: p.secondaryText),
                              ),
                            ],
                          ),
                          Slider(
                            key: const Key('background-strength'),
                            value: strength.toDouble(),
                            min: 0,
                            max: 100,
                            activeColor: p.selectionAccent,
                            inactiveColor: p.divider,
                            onChanged: (v) =>
                                setState(() => _draft = v.round()),
                            onChangeEnd: (v) {
                              setState(() => _draft = null);
                              a.setStrength(v.round());
                            },
                          ),
                        ],
                      );
                // Duration.zero still runs RenderAnimatedSize's layout clock
                // on this SDK. Reduced motion must be a genuinely static
                // disclosure, not a zero-duration animation wrapper.
                if (MediaQuery.disableAnimationsOf(context) ||
                    a.motion == MotionStyle.off) {
                  return KeyedSubtree(
                    key: const Key('background-strength-disclosure'),
                    child: controls,
                  );
                }
                return AnimatedSize(
                  key: const Key('background-strength-disclosure'),
                  alignment: Alignment.topCenter,
                  clipBehavior: Clip.hardEdge,
                  duration: Duration(
                    milliseconds: a.motion == MotionStyle.quick ? 140 : 180,
                  ),
                  curve: SceneMotion.glide,
                  child: controls,
                );
              },
            ),
            if (_error != null || a.saveError != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _error ?? a.saveError!,
                  style: TextStyle(color: p.danger),
                ),
              ),
            if (a.photo != null)
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: _picking ? null : _choosePhoto,
                    child: const Text('更换照片'),
                  ),
                  TextButton(
                    onPressed: _picking ? null : a.removePhoto,
                    child: Text('移除背景照片', style: TextStyle(color: p.danger)),
                  ),
                ],
              ),
            const SizedBox(height: 10),
            Text(
              '背景跟随深浅色模式。相册照片只在本机保存一份静态副本。',
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: p.secondaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

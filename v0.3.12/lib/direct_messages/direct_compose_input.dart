import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tweaxy/theme/x_theme.dart';
import 'package:tweaxy/widgets/motion/composer_input_growth.dart';
import 'package:tweaxy/widgets/motion/motion_text_field.dart';
import 'package:tweaxy/widgets/visual/campus_shape.dart';

/// The actual native editor determines every line's height and owns its
/// complete input target, selection, focus and IME. Only the non-interactive
/// painted field sits a little inside that target, so a single short line
/// does not look trapped inside a thick 48dp pill.
class DirectComposeInput extends StatelessWidget {
  const DirectComposeInput({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.maxLines,
    required this.maxLength,
    required this.onChanged,
    required this.hintText,
    this.editorKey,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final int maxLines, maxLength;
  final ValueChanged<String> onChanged;
  final String hintText;
  final Key? editorKey;

  @override
  Widget build(BuildContext context) {
    final p = CampusPalette.of(context);
    final body = CampusTypography.of(context).body;
    return ComposerInputGrowth(
      controller: controller,
      child: Stack(
        children: [
          Positioned.fill(
            top: 6,
            bottom: 6,
            child: IgnorePointer(
              child: DecoratedBox(
                key: const ValueKey('direct-compose-visible-field'),
                decoration: BoxDecoration(
                  color: p.raisedSurface,
                  borderRadius: BorderRadius.circular(CampusShape.inputRadius),
                ),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: MotionTextField(
              key: editorKey,
              controller: controller,
              focusNode: focusNode,
              enabled: enabled,
              minLines: 1,
              maxLines: maxLines,
              maxLength: maxLength,
              maxLengthEnforcement: MaxLengthEnforcement.enforced,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              onChanged: onChanged,
              style: body,
              decoration: InputDecoration(
                hintText: hintText,
                hintStyle: body.copyWith(color: p.secondaryText),
                counterText: '',
                filled: false,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

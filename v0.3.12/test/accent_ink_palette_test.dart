import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/theme/appearance_preferences.dart';
import 'package:tweaxy/theme/x_theme.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + .05) / ((x < y ? x : y) + .05);
}

void main() {
  test(
    'accent paint changes only readable ink and keeps chosen RGB semantics',
    () {
      for (final brightness in Brightness.values) {
        final choices = [
          for (final accent in CampusAccent.values)
            CampusPalette.forBrightness(brightness, accent: accent),
          for (final rgb in [
            Colors.black,
            Colors.white,
            Colors.red,
            Colors.yellow,
            Colors.blue,
            Colors.green,
            Colors.purple,
          ])
            CampusPalette.forBrightness(brightness, customAccent: rgb),
        ];
        for (final old in choices) {
          for (final target in choices) {
            final zero = target.accentInkFrom(old, 0);
            expect(zero.selectionAccent, old.selectionAccent);
            expect(zero.accentFill, old.accentFill);
            // ColorSwatch and its equivalent Color have different runtime
            // types, but their actual ARGB paint must match byte for byte.
            expect(zero.accentSample.toARGB32(), old.accentSample.toARGB32());
            expect(target.accentInkFrom(old, 1), same(target));
            for (var i = 0; i <= 16; i++) {
              final shown = target.accentInkFrom(old, i / 16);
              expect(shown.accent, target.accent);
              expect(shown.customAccent, target.customAccent);
              expect(shown.background, target.background);
              expect(shown.identityText, target.identityText);
              expect(shown.verified, target.verified);
              expect(shown.like, target.like);
              expect(shown.danger, target.danger);
              expect(shown.success, target.success);
              expect(
                _contrast(shown.selectionAccent, shown.background),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                _contrast(shown.accentFill, Colors.white),
                greaterThanOrEqualTo(4.5),
              );
            }
          }
        }
      }
      expect(
        CampusPalette.dark.accentInkFrom(CampusPalette.light, .5),
        same(CampusPalette.dark),
      );
    },
  );
}

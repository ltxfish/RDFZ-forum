import 'package:flutter/material.dart';

/// A small curated set, not arbitrary RGB. Each accent has separately
/// measured readable text and solid-button colours for day and night.
enum CampusAppearanceMode {
  system,
  light,
  dark;

  ThemeMode get materialMode => switch (this) {
    system => ThemeMode.system,
    light => ThemeMode.light,
    dark => ThemeMode.dark,
  };
  String get label => switch (this) {
    system => '跟随系统',
    light => '浅色',
    dark => '深色',
  };
  bool resolveDark(Brightness systemBrightness) =>
      this == dark || (this == system && systemBrightness == Brightness.dark);
}

enum CampusAccent {
  blue('校园蓝', Color(0xFF1767A8), Color(0xFF519DDD), Color(0xFF1568AE)),
  teal('松石', Color(0xFF356F65), Color(0xFF94C8BA), Color(0xFF356F65)),
  indigo('暮紫', Color(0xFF64567F), Color(0xFFB9ABC9), Color(0xFF5E5076)),
  slate('岩灰', Color(0xFF566775), Color(0xFFAABDC8), Color(0xFF4C5E6A));

  const CampusAccent(this.label, this.day, this.night, this.fill);
  final String label;
  final Color day, night, fill;
  Color foregroundFor(Brightness brightness) =>
      brightness == Brightness.dark ? night : day;
}

enum CampusReadingSize {
  standard('标准', 1),
  large('稍大', 1.12),
  extraLarge('更大', 1.24);

  const CampusReadingSize(this.label, this.minimumScale);
  final String label;
  final double minimumScale;

  /// Respect the platform's nonlinear scaling. A user's forum preference
  /// can enlarge smaller text, but can never reduce system accessibility.
  TextScaler applyTo(TextScaler platform) => this == standard
      ? platform
      : platform.clamp(minScaleFactor: minimumScale);
}

enum DockStyle {
  capsule('胶囊'),
  halo('柔光'),
  line('极简');

  const DockStyle(this.label);
  final String label;
}

enum MotionStyle {
  vivid('灵动'),
  quick('轻快'),
  off('减少');

  const MotionStyle(this.label);
  final String label;
  Duration get glide => Duration(milliseconds: this == quick ? 170 : 300);
}

/// Background selection is independent of light/dark mode and of the accent.
enum ForumBackground {
  plain('纯色'),
  mist('渐变'),
  campus('校园'),
  photo('相册');

  const ForumBackground(this.label);
  final String label;
}

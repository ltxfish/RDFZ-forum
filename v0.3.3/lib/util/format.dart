// X (Twitter) Chinese-style time & count formatting for 人大附中论坛.
// Drop at: lib/util/format.dart  → import 'package:tweaxy/util/format.dart';
//
// Observed in Ramirez's X recordings (zh-Hans UI):
//   timeline:  "@handle · 21小时", "· 6分钟", "· 14小时"  (no "前")
//   detail:    "13:48 · 2026年12月23日 · 8.6万 浏览"      (24h clock, 浏览)
//   counts:    1, 3, 36, 239, 412, 903 raw; 8.6万; zero counts are hidden.
// Not observed in frames (follows X web/Intl compact zh behaviour):
//   1000–9999 shown as plain digits without separator ("1234");
//   ≥10000 → 万 with 1 decimal TRUNCATED (86499 → 8.6万), drop ".0";
//   ≥1e8 → 亿 same rule.

/// Clock source; override in tests.
DateTime Function() xNow = DateTime.now;

/// Timeline relative time: 刚刚 / N秒 / N分钟 / N小时 / M月D日 / YYYY年M月D日.
String xRelativeTime(DateTime t, {DateTime? now}) {
  final n = now ?? xNow();
  final local = t.toLocal();
  final d = n.difference(t);
  if (d.isNegative || d.inSeconds < 5) return '刚刚';
  if (d.inSeconds < 60) return '${d.inSeconds}秒';
  if (d.inMinutes < 60) return '${d.inMinutes}分钟';
  if (d.inHours < 24) return '${d.inHours}小时';
  if (local.year == n.toLocal().year) return '${local.month}月${local.day}日';
  return '${local.year}年${local.month}月${local.day}日';
}

String _truncate1(double v) {
  final t = (v * 10).floor() / 10; // X truncates, never rounds up
  final s = t.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// Action-row / profile count. Returns '' for 0 (X hides zero counts).
String xCount(int n, {bool showZero = false}) {
  // One formatter app-wide (his original: 931 / 1.8k; X: 8.6万 / 1.2亿).
  if (n <= 0) return showZero ? '0' : '';
  // Truncate (X/his original: 1850 → 1.8k, 86999 → 8.6万), never round up.
  String one(double v) {
    final t = (v * 10 + 1e-9).floor();
    return t % 10 == 0 ? '${t ~/ 10}' : '${t ~/ 10}.${t % 10}';
  }

  if (n < 1000) return '$n';
  if (n < 10000) return '${one(n / 1000)}k';
  if (n < 100000000) return '${one(n / 10000)}万';
  return '${one(n / 100000000)}亿';
}

String _two(int v) => v.toString().padLeft(2, '0');

/// Post-detail timestamp line: "13:48 · 2026年12月23日 · 8.6万 浏览".
/// [views] null or 0 → the views segment is omitted.
String xDetailTimestamp(DateTime t, {int? views}) {
  final l = t.toLocal();
  final base = '${_two(l.hour)}:${_two(l.minute)} · ${l.year}年${l.month}月${l.day}日';
  if (views == null || views <= 0) return base;
  return '$base · ${xCount(views)} 浏览';
}

/// "@handle · 12分钟" header fragment used by the post tile.
String xHandleTime(String handle, DateTime t, {DateTime? now}) =>
    '@$handle · ${xRelativeTime(t, now: now)}';

/// Follow counts on profile, e.g. "128 正在关注", "1.2万 关注者".
String xFollowCount(int n, String label) => '${xCount(n, showZero: true)} $label';

// Count-format tests. Drop at: test/x_count_test.dart
// Run: flutter test test/x_count_test.dart
//
// Decision (main agent, from his original app's "1.8k"): 0 → '' ,
// 1–999 raw, 1000–9999 → one-decimal 'k' (truncated), ≥1万 → 万, ≥1亿 → 亿.
// NOTE: parts/time-format-i18n/format.dart as delivered prints 1000–9999 raw
// ('1800'), so the 'k' cases FAIL until xCount is patched (see README).

import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/data/models.dart';
import 'package:tweaxy/util/format.dart';

void main() {
  group('xCount (the one app-wide formatter)', () {
    test('0 → empty, showZero → 0', () {
      expect(xCount(0), '');
      expect(xCount(0, showZero: true), '0');
    });
    test('below 1000 raw', () {
      expect(xCount(1), '1');
      expect(xCount(931), '931');
      expect(xCount(999), '999');
    });
    test('1000–9999 → k like the original', () {
      expect(xCount(1000), '1k');
      expect(xCount(1800), '1.8k');
      expect(xCount(1899), '1.8k'); // truncated, not rounded
      expect(xCount(9999), '9.9k');
    });
    test('万', () {
      expect(xCount(10000), '1万');
      expect(xCount(86000), '8.6万');
      expect(xCount(86999), '8.6万');
    });
    test('亿', () {
      expect(xCount(120000000), '1.2亿');
      expect(xCount(100000000), '1亿');
    });
  });

  group('ForumStore.compact must agree with xCount', () {
    for (final n in [0, 999, 1800, 86000, 120000000]) {
      test('$n', () => expect(ForumStore.compact(n), xCount(n)));
    }
  });
}

// Drop at: test/format_test.dart. Run: flutter test test/format_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:tweaxy/util/format.dart';

void main() {
  final now = DateTime(2026, 12, 24, 20, 0, 0);

  group('xRelativeTime', () {
    test('刚刚', () {
      expect(xRelativeTime(now, now: now), '刚刚');
      expect(xRelativeTime(now.subtract(const Duration(seconds: 4)), now: now), '刚刚');
      expect(xRelativeTime(now.add(const Duration(minutes: 1)), now: now), '刚刚');
    });
    test('秒/分钟/小时', () {
      expect(xRelativeTime(now.subtract(const Duration(seconds: 30)), now: now), '30秒');
      expect(xRelativeTime(now.subtract(const Duration(minutes: 6)), now: now), '6分钟');
      expect(xRelativeTime(now.subtract(const Duration(minutes: 59, seconds: 59)), now: now), '59分钟');
      expect(xRelativeTime(now.subtract(const Duration(hours: 21)), now: now), '21小时');
    });
    test('dates', () {
      expect(xRelativeTime(DateTime(2026, 12, 23, 13, 48), now: now), '12月23日');
      expect(xRelativeTime(DateTime(2025, 3, 5), now: now), '2025年3月5日');
    });
  });

  group('xCount', () {
    test('zero hidden', () {
      expect(xCount(0), '');
      expect(xCount(0, showZero: true), '0');
    });
    test('raw below 万', () {
      expect(xCount(1), '1');
      expect(xCount(903), '903');
      expect(xCount(1800), '1.8k');
      expect(xCount(9999), '9.9k');
    });
    test('万 truncated', () {
      expect(xCount(10000), '1万');
      expect(xCount(86499), '8.6万');
      expect(xCount(86999), '8.6万');
      expect(xCount(120000), '12万');
      expect(xCount(99999999), '9999.9万');
    });
    test('亿', () {
      expect(xCount(100000000), '1亿');
      expect(xCount(250000000), '2.5亿');
    });
  });

  test('detail timestamp', () {
    final t = DateTime(2026, 12, 23, 13, 48);
    expect(xDetailTimestamp(t, views: 86000), '13:48 · 2026年12月23日 · 8.6万 浏览');
    expect(xDetailTimestamp(DateTime(2026, 1, 2, 9, 5)), '09:05 · 2026年1月2日');
  });

  test('handle · time', () {
    expect(xHandleTime('focus', now.subtract(const Duration(minutes: 12)), now: now), '@focus · 12分钟');
  });
}

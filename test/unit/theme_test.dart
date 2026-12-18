import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_bottle/theme/app_tokens.dart';
import 'package:smart_bottle/widgets/sketch/rough.dart';

double _luminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4);
  return 0.2126 * channel(c.r) +
      0.7152 * channel(c.g) +
      0.0722 * channel(c.b);
}

double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

double pow(double x, double exp) {
  var result = 1.0;
  // Small helper so the test has no extra imports; only used with exp = 2.4.
  var base = x;
  var e = exp;
  while (e >= 2) {
    result *= base * base;
    base = base * base;
    e -= 2;
  }
  if (e > 0) result *= base;
  return result;
}

void main() {
  const t = AppTokens.ios;

  group('手账风设计令牌对比度', () {
    test('正文/次级/强调文字在纸底与卡片上达到 AA 4.5:1', () {
      final pairs = <String, (Color, Color)>{
        '主墨/页面纸': (t.fg, t.screenBg),
        '主墨/卡片纸': (t.fg, t.card),
        '次墨/页面纸': (t.sub, t.screenBg),
        '次墨/卡片纸': (t.sub, t.card),
        '白字/蜡笔蓝': (t.accentInk, t.accent),
        '深蓝小字/浅蓝底': (t.accentText, t.accentSoft),
        '深蓝小字/卡片纸': (t.accentText, t.card),
        '深蓝小字/页面纸': (t.accentText, t.screenBg),
        'good 墨/底': (t.goodInk, t.goodBg),
        'warn 墨/底': (t.warnInk, t.warnBg),
        'bad 墨/底': (t.badInk, t.badBg),
        '主墨/荧光笔底': (t.fg, t.highlight),
      };
      for (final entry in pairs.entries) {
        final ratio = _contrast(entry.value.$1, entry.value.$2);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason: '${entry.key} 对比度 ${ratio.toStringAsFixed(2)} < 4.5',
        );
      }
    });

    test('大号指标与状态色在卡片纸上达到 3:1', () {
      final pairs = <String, (Color, Color)>{
        '蜡笔蓝/卡片纸': (t.accent, t.card),
        'good/卡片纸': (t.good, t.card),
        'warn/卡片纸': (t.warn, t.card),
        'bad/卡片纸': (t.bad, t.card),
        '白字/bad 实底': (t.accentInk, t.bad),
      };
      for (final entry in pairs.entries) {
        final ratio = _contrast(entry.value.$1, entry.value.$2);
        expect(
          ratio,
          greaterThanOrEqualTo(3.0),
          reason: '${entry.key} 对比度 ${ratio.toStringAsFixed(2)} < 3.0',
        );
      }
    });
  });

  group('科幻手账数据层对比度', () {
    test('techInk 小字在纸底/卡片上达到 AA 4.5:1，techLine 装饰线 ≥ 3:1', () {
      final pairs = <String, (Color, Color)>{
        'techInk/页面纸': (t.techInk, t.screenBg),
        'techInk/卡片纸': (t.techInk, t.card),
        'techInk/强调浅底': (t.techInk, t.accentSoft),
      };
      for (final entry in pairs.entries) {
        final ratio = _contrast(entry.value.$1, entry.value.$2);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason: '${entry.key} 对比度 ${ratio.toStringAsFixed(2)} < 4.5',
        );
      }
      final line = _contrast(t.techLine, t.card);
      expect(
        line,
        greaterThanOrEqualTo(3.0),
        reason: 'techLine/卡片纸 对比度 ${line.toStringAsFixed(2)} < 3.0',
      );
      // 网格线只做底纹，不应比铅笔分隔线更抢眼。
      final grid = _contrast(t.grid, t.screenBg);
      expect(grid, lessThan(_contrast(t.line, t.screenBg)));
    });
  });

  group('手绘描边确定性', () {
    test('同一 seed 生成的路径长度一致，不同 seed 产生差异', () {
      const rect = Rect.fromLTWH(0, 0, 240, 120);
      double lengthOf(int seed) {
        final path = roughRoundedRectPath(rect, 16, seed);
        return path.computeMetrics().fold<double>(
          0,
          (sum, metric) => sum + metric.length,
        );
      }

      expect(lengthOf(7), lengthOf(7));
      expect(lengthOf(7), isNot(equals(lengthOf(8))));
    });

    test('波浪线同一 seed 稳定', () {
      double lengthOf(int seed) {
        final path = wavyLinePath(
          const Offset(0, 4),
          const Offset(220, 4),
          seed: seed,
        );
        return path.computeMetrics().fold<double>(
          0,
          (sum, metric) => sum + metric.length,
        );
      }

      expect(lengthOf(3), lengthOf(3));
    });
  });
}

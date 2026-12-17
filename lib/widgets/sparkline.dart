import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'sketch/rough.dart';

/// 固定尺度趋势线：纵轴始终从 0 开始，并画出优 / 一般 / 偏高阈值带。
class Sparkline extends StatelessWidget {
  const Sparkline({
    super.key,
    required this.values,
    this.height = 76,
    this.low = 300,
    this.high = 500,
  });

  final List<double> values;
  final double height;
  final int low;
  final int high;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final summary = values.isEmpty
        ? '暂无测量数据'
        : '最近 ${values.length} 次测量，'
              '最低 ${values.reduce(math.min).round()} ppm，'
              '最高 ${values.reduce(math.max).round()} ppm，'
              '最新 ${values.last.round()} ppm；'
              '优低于 $low ppm，一般 $low 到 $high ppm，偏高高于 $high ppm。';
    return Semantics(
      label: summary,
      child: ExcludeSemantics(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _SparklinePainter(
              values: values,
              accent: tokens.accent,
              baseline: tokens.line,
              label: tokens.sub,
              good: tokens.good,
              warn: tokens.warn,
              bad: tokens.bad,
              low: low.toDouble(),
              high: high.toDouble(),
            ),
          ),
        ),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter({
    required this.values,
    required this.accent,
    required this.baseline,
    required this.label,
    required this.good,
    required this.warn,
    required this.bad,
    required this.low,
    required this.high,
  });

  final List<double> values;
  final Color accent;
  final Color baseline;
  final Color label;
  final Color good;
  final Color warn;
  final Color bad;
  final double low;
  final double high;

  @override
  void paint(Canvas canvas, Size size) {
    const padding = 6.0;
    final usableHeight = size.height - padding * 2;

    // 小尺寸（首页卡片里 64×44）只画趋势线，阈值带与刻度会在几像素内糊成一片。
    final detailed = size.width >= 120 && usableHeight >= 48;
    final rightGutter = detailed ? 30.0 : padding;
    final plotWidth = math.max(0.0, size.width - padding - rightGutter);

    double maxValue = math.max(high * 1.4, 800);
    for (final value in values) {
      maxValue = math.max(maxValue, value * 1.15);
    }
    // 取整到 100，让刻度稳定、不同批次之间可比较。
    maxValue = (maxValue / 100).ceil() * 100;

    double yOf(double value) =>
        padding + usableHeight * (1 - (value / maxValue).clamp(0.0, 1.0));

    if (detailed) {
      // 阈值带：只做背景提示，颜色很浅，数据线始终在最上层。
      final goodTop = yOf(0);
      final goodBottom = yOf(low);
      final warnBottom = yOf(high);
      canvas.drawRect(
        Rect.fromLTRB(padding, goodBottom, padding + plotWidth, goodTop),
        Paint()..color = good.withValues(alpha: 0.05),
      );
      canvas.drawRect(
        Rect.fromLTRB(padding, warnBottom, padding + plotWidth, goodBottom),
        Paint()..color = warn.withValues(alpha: 0.07),
      );
      canvas.drawRect(
        Rect.fromLTRB(padding, padding, padding + plotWidth, warnBottom),
        Paint()..color = bad.withValues(alpha: 0.05),
      );
    }

    final baselinePaint = Paint()
      ..color = baseline
      ..strokeWidth = 1.1
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      wavyLinePath(
        Offset(padding, size.height - padding),
        Offset(padding + plotWidth, size.height - padding),
        amplitude: 0.9,
        wavelength: 14,
        seed: 9,
      ),
      baselinePaint,
    );

    if (detailed) {
      _drawThreshold(canvas, size, padding, plotWidth, yOf(low), low, warn);
      _drawThreshold(canvas, size, padding, plotWidth, yOf(high), high, bad);
    }

    if (values.isEmpty) return;

    final stepX = values.length == 1 ? 0.0 : plotWidth / (values.length - 1);
    final points = <Offset>[
      for (var i = 0; i < values.length; i++)
        Offset(padding + stepX * i, yOf(values[i])),
    ];

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }

    final linePaint = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, linePaint);

    // 第二遍蜡笔叠线
    canvas.save();
    canvas.translate(0.5, -0.6);
    canvas.drawPath(
      path,
      Paint()
        ..color = accent.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();

    final dotPaint = Paint()..color = accent;
    canvas.drawCircle(points.last, 4.0, dotPaint);
    canvas.drawCircle(
      points.last,
      4.0,
      Paint()
        ..color = accent.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  void _drawThreshold(
    Canvas canvas,
    Size size,
    double left,
    double width,
    double y,
    double value,
    Color color,
  ) {
    final linePaint = Paint()
      ..color = color.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    const dash = 4.0;
    var x = left;
    while (x < left + width) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + dash, left + width), y),
        linePaint,
      );
      x += dash * 2;
    }

    final textPainter = TextPainter(
      text: TextSpan(
        text: '${value.round()}',
        style: TextStyle(fontSize: 10, color: label),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width);
    textPainter.paint(
      canvas,
      Offset(left + width + 4, y - textPainter.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) {
    return !listEquals(oldDelegate.values, values) ||
        oldDelegate.accent != accent ||
        oldDelegate.baseline != baseline ||
        oldDelegate.label != label ||
        oldDelegate.low != low ||
        oldDelegate.high != high;
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';
import '../theme/app_type.dart';
import 'sketch/hand_number.dart';
import 'sketch/rough.dart';

class StatRing extends StatelessWidget {
  const StatRing({
    super.key,
    required this.value,
    required this.target,
    this.unit = '次',
    this.size = 74,
    this.showLabel = true,
    this.strokeWidth = 8,
  });

  final int value;
  final int target;
  final String unit;
  final double size;
  final bool showLabel;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final progress = target <= 0 ? 0.0 : (value / target).clamp(0.0, 1.0);
    return SizedBox(
      width: size,
      height: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: progress.toDouble()),
        duration: AppMotion.progress,
        curve: AppMotion.out,
        builder: (context, animatedProgress, _) => CustomPaint(
          painter: _RingPainter(
            progress: animatedProgress,
            accent: tokens.accent,
            track: tokens.grayBg,
            stroke: strokeWidth,
          ),
          child: showLabel
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HandNumber(
                        '$value',
                        style: AppType.metricM.copyWith(
                          fontSize: math.min(22, size * 0.3),
                        ),
                        color: tokens.fg,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        unit,
                        style: TextStyle(
                          fontSize: 11,
                          color: tokens.sub,
                          height: 1,
                        ),
                      ),
                    ],
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

Path _arcPath(
  Offset center,
  double radius,
  double start,
  double sweep,
  int seed,
) {
  final path = Path();
  final rand = SketchRand(seed);
  final steps = math.max(8, (sweep.abs() * radius / 7).round());
  for (var i = 0; i <= steps; i++) {
    final angle = start + sweep * i / steps;
    final jitter = (i == 0 || i == steps) ? 0.0 : rand.range(-0.75, 0.75);
    final r = radius + jitter;
    final point = center + Offset(math.cos(angle), math.sin(angle)) * r;
    if (i == 0) {
      path.moveTo(point.dx, point.dy);
    } else {
      path.lineTo(point.dx, point.dy);
    }
  }
  return path;
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.accent,
    required this.track,
    required this.stroke,
  });

  final double progress;
  final Color accent;
  final Color track;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - stroke) / 2;

    final trackPaint = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(_arcPath(center, radius, 0, math.pi * 2, 41), trackPaint);

    if (progress > 0) {
      final sweep = math.pi * 2 * progress;
      final accentPaint = Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final main = _arcPath(center, radius, -math.pi / 2, sweep, 17);
      canvas.drawPath(main, accentPaint);

      // 第二遍蜡笔叠线
      final echoPaint = Paint()
        ..color = accent.withValues(alpha: 0.38)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke * 0.55
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(
        _arcPath(center, radius - 0.6, -math.pi / 2, sweep, 29),
        echoPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.accent != accent ||
        oldDelegate.track != track ||
        oldDelegate.stroke != stroke;
  }
}

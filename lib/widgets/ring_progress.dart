import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';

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
                      Text(
                        '$value',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: tokens.fg,
                          height: 1,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        unit,
                        style: TextStyle(
                          fontSize: 9.5,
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
    final rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height / 2),
      radius: (size.width - stroke) / 2,
    );
    final trackPaint = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final accentPaint = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, trackPaint);
    if (progress > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        math.pi * 2 * progress,
        false,
        accentPaint,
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

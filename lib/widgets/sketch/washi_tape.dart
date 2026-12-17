import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import 'rough.dart';

/// 和纸胶带：半透明彩条 + 锯齿撕边。
class WashiTape extends StatelessWidget {
  const WashiTape({
    super.key,
    this.width = 54,
    this.height = 16,
    this.color,
    this.angle = -0.12,
    this.seed = 9,
  });

  final double width;
  final double height;
  final Color? color;
  final double angle;
  final int seed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Transform.rotate(
      angle: angle,
      child: ExcludeSemantics(
        child: CustomPaint(
          size: Size(width, height),
          painter: _WashiPainter(color: color ?? tokens.tapeWarm, seed: seed),
        ),
      ),
    );
  }
}

class _WashiPainter extends CustomPainter {
  const _WashiPainter({required this.color, required this.seed});

  final Color color;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final rand = SketchRand(seed);
    final w = size.width;
    final h = size.height;
    final teeth = 5;
    final path = Path()..moveTo(rand.range(0, 2), 0);
    path.lineTo(w - rand.range(0, 2), 0);
    for (var i = 1; i <= teeth; i++) {
      final y = h * i / teeth;
      path.lineTo(w - (i.isEven ? 2.5 : 0.5), y);
    }
    path.lineTo(rand.range(0, 2), h);
    for (var i = teeth - 1; i >= 0; i--) {
      final y = h * i / teeth;
      path.lineTo(i.isEven ? 0.5 : 2.5, y);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.88));

    // 纸带横纹
    final stripePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1.2;
    for (var i = 1; i < 3; i++) {
      final y = h * i / 3;
      canvas.drawLine(
        Offset(3, y + math.sin(i + seed) * 0.6),
        Offset(w - 3, y),
        stripePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WashiPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.seed != seed;
  }
}

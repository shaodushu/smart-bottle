import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import 'rough.dart';

/// 手绘波浪分隔线。
class WavyDivider extends StatelessWidget {
  const WavyDivider({
    super.key,
    this.color,
    this.seed = 3,
    this.thickness = 0.9,
  });

  final Color? color;
  final int seed;
  final double thickness;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ExcludeSemantics(
      child: CustomPaint(
        size: const Size(double.infinity, 5),
        painter: _WavyPainter(
          color: color ?? tokens.line,
          seed: seed,
          thickness: thickness,
        ),
      ),
    );
  }
}

class _WavyPainter extends CustomPainter {
  const _WavyPainter({
    required this.color,
    required this.seed,
    required this.thickness,
  });

  final Color color;
  final int seed;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    final y = size.height / 2;
    final path = wavyLinePath(
      Offset(0, y),
      Offset(size.width, y),
      amplitude: 0.65,
      wavelength: 20,
      seed: seed,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _WavyPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.seed != seed ||
        oldDelegate.thickness != thickness;
  }
}

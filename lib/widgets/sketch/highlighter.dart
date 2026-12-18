import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import 'rough.dart';

/// 荧光笔底纹：画在文字后面的一道斜向马克笔色块。
class Highlighter extends StatelessWidget {
  const Highlighter({
    super.key,
    required this.child,
    this.color,
    this.seed = 5,
  });

  final Widget child;
  final Color? color;
  final int seed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _HighlighterPainter(
                color: color ?? tokens.highlight,
                seed: seed,
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _HighlighterPainter extends CustomPainter {
  const _HighlighterPainter({required this.color, required this.seed});

  final Color color;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final rect = Rect.fromLTRB(
      size.width * 0.02,
      size.height * 0.56,
      size.width * 0.98,
      size.height * 0.86,
    );
    final path = roughRoundedRectPath(rect, 3, seed, amp: 0.8);
    canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.55));
  }

  @override
  bool shouldRepaint(covariant _HighlighterPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.seed != seed;
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

class Waveform extends StatelessWidget {
  const Waveform({
    super.key,
    this.active = true,
    this.height = 28,
    this.bars = 9,
  });

  final bool active;
  final double height;
  final int bars;

  static const _pattern = [0.35, 0.7, 0.5, 0.9, 0.6, 0.8, 0.4, 0.65, 0.5];

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final color = active ? tokens.accent : tokens.line;

    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // 频谱底纹：一条细扫描线横穿波形（静止态也可见，像示波器基线）
            Positioned.fill(
              child: Align(
                alignment: Alignment.center,
                child: Container(
                  height: 1,
                  color: tokens.techLine.withValues(
                    alpha: active ? 0.35 : 0.18,
                  ),
                ),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: List.generate(bars, (index) {
                final scale = _pattern[index % _pattern.length];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  child: Transform.rotate(
                    angle: (index.isEven ? 0.05 : -0.06) * math.sin(index + 1),
                    child: Container(
                      width: 3.2,
                      height: height * scale,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }
}

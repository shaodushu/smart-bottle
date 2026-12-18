import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import 'sketch_box.dart';
import 'washi_tape.dart';

/// 便签纸：浅黄纸片 + 顶部和纸胶带，用来承载吐槽/提醒一句话。
class StickyNote extends StatelessWidget {
  const StickyNote({
    super.key,
    required this.child,
    this.tapeColor,
    this.padding = const EdgeInsets.fromLTRB(14, 14, 14, 12),
    this.seed = 12,
    this.tapeOffset = 14,
  });

  final Widget child;
  final Color? tapeColor;
  final EdgeInsetsGeometry padding;
  final int seed;
  final double tapeOffset;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final fill = Color.lerp(tokens.highlight, tokens.card, 0.62)!;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        SketchBox(
          fill: fill,
          stroke: tokens.fg.withValues(alpha: 0.7),
          strokeWidth: 1.1,
          radius: 8,
          seed: seed,
          padding: padding,
          child: child,
        ),
        Positioned(
          top: -8,
          left: tapeOffset,
          child: WashiTape(
            color: tapeColor ?? tokens.tapeWarm,
            width: 44,
            height: 13,
            seed: seed,
          ),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'sketch/sketch_box.dart';

enum AppChipTone { good, warn, bad, blue, gray }

/// 印章/贴纸风状态徽章：浅色底 + 手绘墨线边框 + 状态墨色文字。
class AppChip extends StatelessWidget {
  const AppChip({super.key, required this.label, this.tone = AppChipTone.gray});

  final String label;
  final AppChipTone tone;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final (background, foreground) = switch (tone) {
      AppChipTone.good => (tokens.goodBg, tokens.goodInk),
      AppChipTone.warn => (tokens.warnBg, tokens.warnInk),
      AppChipTone.bad => (tokens.badBg, tokens.badInk),
      AppChipTone.blue => (tokens.accentSoft, tokens.accentText),
      AppChipTone.gray => (tokens.grayBg, tokens.sub),
    };

    return SizedBox(
      height: 24,
      child: SketchBox(
        fill: background,
        stroke: foreground.withValues(alpha: 0.42),
        strokeWidth: 1.0,
        radius: 8,
        seed: 5,
        shadow: false,
        doubleStroke: false,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: foreground,
              height: 1.05,
            ),
          ),
        ),
      ),
    );
  }
}

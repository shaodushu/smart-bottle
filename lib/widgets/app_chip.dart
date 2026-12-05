import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

enum AppChipTone { good, warn, bad, blue, gray }

class AppChip extends StatelessWidget {
  const AppChip({super.key, required this.label, this.tone = AppChipTone.gray});

  final String label;
  final AppChipTone tone;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final (background, foreground) = switch (tone) {
      AppChipTone.good => (tokens.goodBg, tokens.good),
      AppChipTone.warn => (tokens.warnBg, tokens.warn),
      AppChipTone.bad => (tokens.badBg, tokens.bad),
      AppChipTone.blue => (tokens.accentSoft, tokens.accent),
      AppChipTone.gray => (tokens.grayBg, tokens.sub),
    };

    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: tokens.isMinimal ? Colors.white : background,
        borderRadius: tokens.isMinimal
            ? BorderRadius.zero
            : BorderRadius.circular(999),
        border: tokens.isMinimal ? Border.all(color: tokens.line) : null,
      ),
      child: Align(
        alignment: Alignment.center,
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: tokens.isMinimal ? tokens.fg : foreground,
            height: 1,
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../theme/app_layout.dart';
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
      AppChipTone.good => (tokens.goodBg, tokens.goodInk),
      AppChipTone.warn => (tokens.warnBg, tokens.warnInk),
      AppChipTone.bad => (tokens.badBg, tokens.badInk),
      AppChipTone.blue => (tokens.accentSoft, tokens.accent),
      AppChipTone.gray => (tokens.grayBg, tokens.sub),
    };

    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.chip),
      ),
      child: Align(
        alignment: Alignment.center,
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: foreground,
            height: 1,
          ),
        ),
      ),
    );
  }
}

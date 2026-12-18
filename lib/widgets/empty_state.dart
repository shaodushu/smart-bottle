import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'mascot_view.dart';
import 'sketch/blueprint.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    required this.body,
    this.hint,
    this.mood = MascotMood.sleepy,
    this.illustration,
  });

  final String title;
  final String body;
  final String? hint;
  final MascotMood mood;

  /// 可选科幻手账插画（`assets/art/illustrations/xxx.png`）；为空时用吉祥物。
  final String? illustration;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final art = illustration;
    final copy = Column(
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        Text(
          body,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (hint != null) ...[
          const SizedBox(height: 4),
          Text(
            hint!,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
    final divider = Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ExcludeSemantics(
        child: TechDivider(color: tokens.techLine.withValues(alpha: 0.35)),
      ),
    );
    // 有插图时改为左右排版：插图在左、文案在右，避免空态卡片过高。
    if (art != null) {
      return Column(
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: TechHud(
                  inset: -6,
                  arm: 9,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      art,
                      width: 124,
                      height: 124,
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(child: copy),
            ],
          ),
          divider,
        ],
      );
    }
    return Column(
      children: [
        TechHud(
          inset: -5,
          arm: 8,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: MascotView(size: 64, mood: mood),
          ),
        ),
        const SizedBox(height: 16),
        copy,
        divider,
      ],
    );
  }
}

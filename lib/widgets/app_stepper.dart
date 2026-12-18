import 'package:flutter/cupertino.dart';

import '../theme/app_layout.dart';
import '../theme/app_tokens.dart';
import 'app_icon.dart';
import 'sketch/sketch_box.dart';

class AppStepper extends StatelessWidget {
  const AppStepper({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
    this.suffix = '',
  });

  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final canDecrease = value > min;
    final canIncrease = value < max;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StepButton(
          icon: AppIcons.minus,
          enabled: canDecrease,
          onTap: canDecrease
              ? () => onChanged((value - step).clamp(min, max))
              : null,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            '$value$suffix',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: tokens.fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        _StepButton(
          icon: AppIcons.plus,
          enabled: canIncrease,
          onTap: canIncrease
              ? () => onChanged((value + step).clamp(min, max))
              : null,
        ),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final String icon;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return GestureDetector(
      onTap: enabled ? onTap : null,
      behavior: HitTestBehavior.opaque,
      child: Semantics(
        button: true,
        enabled: enabled,
        child: Opacity(
          opacity: enabled ? 1 : 0.35,
          child: SizedBox(
            width: AppSize.minTap,
            height: AppSize.minTap,
            child: Center(
              child: SizedBox(
                width: 32,
                height: 32,
                child: SketchBox(
                  fill: tokens.grayBg,
                  stroke: tokens.fg.withValues(alpha: 0.38),
                  strokeWidth: 1.0,
                  radius: AppRadius.small,
                  seed: 8,
                  shadow: false,
                  doubleStroke: false,
                  child: Center(
                    child: AppIcon(icon, size: 15, color: tokens.fg),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

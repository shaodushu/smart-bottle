import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

class AppSlider extends StatelessWidget {
  const AppSlider({
    super.key,
    required this.value,
    this.onChanged,
    this.onChangeEnd,
    this.enabled = true,
  });

  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final theme = SliderTheme.of(context).copyWith(
      trackHeight: tokens.isMinimal ? 2 : 6,
      activeTrackColor: tokens.accent,
      inactiveTrackColor: tokens.grayBg,
      thumbColor: tokens.accent,
      overlayColor: tokens.accent.withValues(alpha: 0.10),
      thumbShape: tokens.isMinimal
          ? const _BarThumbShape()
          : const RoundSliderThumbShape(enabledThumbRadius: 10),
      trackShape: const RoundedRectSliderTrackShape(),
      tickMarkShape: SliderTickMarkShape.noTickMark,
      showValueIndicator: ShowValueIndicator.never,
    );

    return SliderTheme(
      data: theme,
      child: Slider(
        value: value.clamp(0, 100).toDouble(),
        min: 0,
        max: 100,
        onChanged: enabled ? onChanged : null,
        onChangeEnd: enabled ? onChangeEnd : null,
      ),
    );
  }
}

class _BarThumbShape extends SliderComponentShape {
  const _BarThumbShape();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(3, 18);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final paint = Paint()..color = sliderTheme.thumbColor ?? Colors.black;
    context.canvas.drawRect(
      Rect.fromCenter(center: center, width: 3, height: 18),
      paint,
    );
  }
}

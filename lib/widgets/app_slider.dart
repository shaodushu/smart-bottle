import 'package:flutter/cupertino.dart';

import '../theme/app_tokens.dart';

/// 0–100 的音量滑杆，内部映射到 CupertinoSlider 的 0–1。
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
    final normalized = (value.clamp(0, 100) / 100).toDouble();
    return CupertinoSlider(
      value: normalized,
      activeColor: tokens.accent,
      thumbColor: tokens.card,
      onChanged: enabled
          ? (next) => onChanged?.call((next * 100).roundToDouble())
          : null,
      onChangeEnd: enabled
          ? (next) => onChangeEnd?.call((next * 100).roundToDouble())
          : null,
    );
  }
}

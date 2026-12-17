import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'press_scale.dart';
import 'sketch/sketch_box.dart';

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding,
    this.flat = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;

  /// 无阴影、单线描边的扁平纸片。
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final effectivePadding = padding ?? const EdgeInsets.all(16);

    Widget content = SketchBox(
      fill: tokens.card,
      stroke: tokens.fg.withValues(alpha: 0.72),
      strokeWidth: tokens.stroke,
      radius: tokens.radius,
      seed: 7,
      shadow: !flat,
      doubleStroke: !flat,
      padding: effectivePadding,
      child: child,
    );

    if (onTap != null) {
      content = PressScale(onTap: onTap, child: content);
    }
    return content;
  }
}

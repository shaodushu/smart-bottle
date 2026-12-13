import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'press_scale.dart';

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
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final effectivePadding = padding ?? const EdgeInsets.all(16);

    final decoration = BoxDecoration(
      color: tokens.card,
      borderRadius: BorderRadius.circular(tokens.radius),
    );

    Widget content = Container(
      decoration: decoration,
      padding: effectivePadding,
      child: child,
    );

    if (onTap != null) {
      content = PressScale(onTap: onTap, child: content);
    }
    return content;
  }
}

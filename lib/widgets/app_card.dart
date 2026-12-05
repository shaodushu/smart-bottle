import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding,
    this.flat = false,
    this.accentBorder = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;
  final bool flat;
  final bool accentBorder;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final effectivePadding =
        padding ??
        (tokens.isMinimal
            ? const EdgeInsets.symmetric(vertical: 14)
            : const EdgeInsets.all(16));

    final border = accentBorder
        ? Border.all(
            color: tokens.isMinimal ? tokens.fg : tokens.accent,
            width: tokens.isMinimal ? 1 : 2,
          )
        : (tokens.isMinimal && !flat ? tokens.cardOutline : null);

    final decoration = BoxDecoration(
      color: tokens.isMinimal ? Colors.transparent : tokens.card,
      borderRadius: tokens.isMinimal
          ? BorderRadius.zero
          : BorderRadius.circular(tokens.radius),
      border: border,
      boxShadow: tokens.isMinimal ? null : tokens.cardShadow,
    );

    Widget content = Container(
      decoration: decoration,
      padding: effectivePadding,
      child: child,
    );

    if (onTap != null) {
      content = GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: content,
      );
    }
    return content;
  }
}

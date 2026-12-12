import 'package:flutter/material.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';
import 'press_scale.dart';

enum AppButtonVariant { primary, ghost, soft, danger }

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = AppButtonVariant.primary,
    this.loading = false,
    this.icon,
    this.height,
    this.expand = false,
    this.horizontalPadding = 18,
  });

  final String label;
  final VoidCallback? onPressed;
  final AppButtonVariant variant;
  final bool loading;
  final IconData? icon;
  final double? height;
  final bool expand;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final isPrimary = variant == AppButtonVariant.primary;

    final background = switch (variant) {
      AppButtonVariant.primary => tokens.accent,
      AppButtonVariant.ghost => Colors.transparent,
      AppButtonVariant.soft => tokens.accentSoft,
      AppButtonVariant.danger => Colors.transparent,
    };
    final foreground = switch (variant) {
      AppButtonVariant.primary => tokens.accentInk,
      AppButtonVariant.ghost => tokens.fg,
      AppButtonVariant.soft => tokens.isMinimal ? tokens.fg : tokens.accent,
      AppButtonVariant.danger => tokens.bad,
    };
    final borderColor = switch (variant) {
      AppButtonVariant.primary => tokens.accent,
      AppButtonVariant.ghost => tokens.isMinimal ? tokens.fg : tokens.line,
      AppButtonVariant.soft => Colors.transparent,
      AppButtonVariant.danger => tokens.bad,
    };
    final disabled = onPressed == null || loading;

    return SizedBox(
      width: expand ? double.infinity : null,
      child: PressScale(
        onTap: onPressed,
        enabled: !disabled,
        child: Opacity(
          opacity: disabled ? 0.5 : 1,
          child: AnimatedContainer(
            duration: AppMotion.control,
            curve: AppMotion.out,
            height: height ?? tokens.buttonHeight,
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
            decoration: BoxDecoration(
              color: background,
              borderRadius: tokens.isMinimal
                  ? BorderRadius.zero
                  : BorderRadius.circular(tokens.radius),
              border: Border.all(color: borderColor, width: isPrimary ? 0 : 1),
              boxShadow: isPrimary ? tokens.buttonShadow : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (loading) ...[
                  SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: foreground,
                    ),
                  ),
                  const SizedBox(width: 8),
                ] else if (icon != null) ...[
                  Icon(icon, size: 18, color: foreground),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: tokens.isMinimal ? 14.5 : 15,
                      fontWeight: FontWeight.w700,
                      color: foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

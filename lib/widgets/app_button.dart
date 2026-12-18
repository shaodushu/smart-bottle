import 'package:flutter/material.dart';

import '../theme/app_layout.dart';
import '../theme/app_tokens.dart';
import 'app_icon.dart';
import 'press_scale.dart';
import 'sketch/sketch_box.dart';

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

  /// 手绘图标名（[AppIcons]）。
  final String? icon;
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
      AppButtonVariant.soft => tokens.accentText,
      AppButtonVariant.danger => tokens.bad,
    };
    final borderColor = switch (variant) {
      AppButtonVariant.primary => tokens.fg,
      AppButtonVariant.ghost => tokens.fg,
      AppButtonVariant.soft => tokens.accent,
      AppButtonVariant.danger => tokens.bad,
    };
    // 主按钮用 0.62 半透明墨线，避免整圈实黑“胶带感”；ghost/soft 更淡。
    final strokeAlpha = switch (variant) {
      AppButtonVariant.primary => 0.62,
      AppButtonVariant.ghost => 0.5,
      AppButtonVariant.soft => 0.45,
      AppButtonVariant.danger => 0.72,
    };
    final disabled = onPressed == null || loading;

    return SizedBox(
      width: expand ? double.infinity : null,
      child: PressScale(
        onTap: onPressed,
        enabled: !disabled,
        child: Opacity(
          opacity: disabled ? 0.5 : 1,
          child: SizedBox(
            height: height ?? tokens.buttonHeight,
            child: SketchBox(
              fill: background,
              stroke: borderColor,
              strokeAlpha: strokeAlpha,
              strokeWidth: isPrimary ? tokens.strokeBold : tokens.stroke,
              radius: AppRadius.button,
              seed: isPrimary ? 3 : 13,
              shadow: isPrimary || variant == AppButtonVariant.soft,
              doubleStroke: false,
              padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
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
                    AppIcon(icon!, size: 18, color: foreground),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.fade,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

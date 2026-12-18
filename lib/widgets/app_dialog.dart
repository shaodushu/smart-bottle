import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'app_button.dart';
import 'sketch/sketch_box.dart';

/// 手账风对话框外壳：纸卡 + 墨线 + 底部按钮行。
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    required this.child,
    required this.actions,
    this.seed = 9,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;
  final int seed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 330),
          child: SketchBox(
            fill: tokens.card,
            stroke: tokens.fg.withValues(alpha: 0.72),
            strokeWidth: 1.35,
            radius: 18,
            seed: seed,
            shadow: true,
            doubleStroke: false,
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  child,
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      for (var i = 0; i < actions.length; i++) ...[
                        if (i > 0) const SizedBox(width: 10),
                        Expanded(child: actions[i]),
                      ],
                    ],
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

/// 二次确认对话框：返回 true 表示确认。
Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  String cancelLabel = '取消',
  required String confirmLabel,
  bool destructive = false,
}) async {
  final result = await showCupertinoDialog<bool>(
    context: context,
    builder: (dialogContext) => AppDialog(
      title: title,
      actions: [
        AppButton(
          label: cancelLabel,
          variant: AppButtonVariant.ghost,
          height: 44,
          expand: true,
          onPressed: () => Navigator.of(dialogContext).pop(false),
        ),
        AppButton(
          label: confirmLabel,
          variant: destructive
              ? AppButtonVariant.danger
              : AppButtonVariant.primary,
          height: 44,
          expand: true,
          onPressed: () => Navigator.of(dialogContext).pop(true),
        ),
      ],
      child: message == null
          ? const SizedBox.shrink()
          : Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(
                dialogContext,
              ).textTheme.bodyMedium?.copyWith(color: context.tokens.sub),
            ),
    ),
  );
  return result == true;
}

/// 单行文本输入对话框：返回输入文本，取消返回 null；校验错误行内显示。
Future<String?> showAppInputDialog(
  BuildContext context, {
  required String title,
  String? message,
  required TextEditingController controller,
  String? placeholder,
  TextInputType? keyboardType,
  TextAlign textAlign = TextAlign.left,
  String confirmLabel = '确定',
  String? Function(String value)? validator,
}) {
  return showCupertinoDialog<String>(
    context: context,
    builder: (dialogContext) {
      String? error;
      return StatefulBuilder(
        builder: (context, setDialogState) {
          final tokens = context.tokens;
          return AppDialog(
            title: title,
            actions: [
              AppButton(
                label: '取消',
                variant: AppButtonVariant.ghost,
                height: 44,
                expand: true,
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
              AppButton(
                label: confirmLabel,
                height: 44,
                expand: true,
                onPressed: () {
                  final value = controller.text.trim();
                  final reason = validator?.call(value);
                  if (reason != null) {
                    setDialogState(() => error = reason);
                    return;
                  }
                  Navigator.of(dialogContext).pop(value);
                },
              ),
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (message != null) ...[
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                ],
                SketchBox(
                  fill: tokens.screenBg,
                  stroke: tokens.line,
                  strokeWidth: 1.2,
                  radius: 10,
                  seed: 4,
                  shadow: false,
                  doubleStroke: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: CupertinoTextField(
                    controller: controller,
                    autofocus: true,
                    keyboardType: keyboardType,
                    textAlign: textAlign,
                    placeholder: placeholder,
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: const BoxDecoration(),
                    style: TextStyle(fontSize: 16, color: tokens.fg),
                    placeholderStyle: TextStyle(
                      fontSize: 15,
                      color: tokens.sub.withValues(alpha: 0.8),
                    ),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: tokens.bad),
                  ),
                ],
              ],
            ),
          );
        },
      );
    },
  );
}

import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';

/// 账号表单统一输入框：卡片内联、无边框、聚焦色跟随主题。
class AuthField extends StatelessWidget {
  const AuthField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.obscure = false,
    this.keyboardType,
    this.textInputAction,
    this.onSubmitted,
    this.autofillHints,
    this.suffix,
    this.enabled = true,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool obscure;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String>? autofillHints;
  final Widget? suffix;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return TextField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      onSubmitted: onSubmitted,
      autofillHints: autofillHints,
      enabled: enabled,
      autocorrect: false,
      enableSuggestions: !obscure,
      style: TextStyle(fontSize: 14, color: tokens.fg),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        hintStyle: TextStyle(fontSize: 13, color: tokens.sub),
        labelStyle: TextStyle(fontSize: 13, color: tokens.sub),
        isDense: true,
        filled: true,
        fillColor: tokens.isMinimal ? Colors.white : tokens.grayBg,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 13,
        ),
        suffixIcon: suffix,
        enabledBorder: OutlineInputBorder(
          borderRadius: tokens.isMinimal
              ? BorderRadius.zero
              : BorderRadius.circular(10),
          borderSide: BorderSide(color: tokens.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: tokens.isMinimal
              ? BorderRadius.zero
              : BorderRadius.circular(10),
          borderSide: BorderSide(color: tokens.accent),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: tokens.isMinimal
              ? BorderRadius.zero
              : BorderRadius.circular(10),
          borderSide: BorderSide(color: tokens.line),
        ),
      ),
    );
  }
}

/// 表单错误提示条。
class AuthErrorBox extends StatelessWidget {
  const AuthErrorBox({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.isMinimal ? Colors.white : tokens.badBg,
        borderRadius: tokens.isMinimal
            ? BorderRadius.zero
            : BorderRadius.circular(12),
        border: tokens.isMinimal ? Border.all(color: tokens.bad) : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: tokens.bad),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12, height: 1.5, color: tokens.bad),
            ),
          ),
        ],
      ),
    );
  }
}

/// 底部文字链（去注册 / 忘记密码）。
class AuthLink extends StatelessWidget {
  const AuthLink({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: tokens.accent,
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../theme/app_motion.dart';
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
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            Icons.error_outline_rounded,
            size: 15,
            color: tokens.bad,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            message,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              height: 1.45,
              color: tokens.bad,
            ),
          ),
        ),
      ],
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
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: tokens.accent,
          ),
        ),
      ),
    );
  }
}

/// iOS 主屏图标式的品牌标识：圆角方形底色 + 白色水滴。
class AuthAppMark extends StatelessWidget {
  const AuthAppMark({super.key, this.size = 84});

  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final radius = tokens.isMinimal ? 0.0 : size * 0.26;
    final gloss = size * 0.88;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tokens.isMinimal ? tokens.fg : null,
        gradient: tokens.isMinimal
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(tokens.accent, Colors.white, 0.08)!,
                  Color.lerp(tokens.accent, Colors.black, 0.10)!,
                ],
              ),
        borderRadius: BorderRadius.circular(radius),
        boxShadow: tokens.isMinimal
            ? null
            : [
                BoxShadow(
                  color: tokens.accent.withValues(alpha: 0.30),
                  blurRadius: size * 0.33,
                  offset: Offset(0, size * 0.14),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          children: [
            // 左上角高光，模拟 iOS 图标的玻璃质感。
            Positioned(
              left: -size * 0.21,
              top: -size * 0.26,
              child: Container(
                width: gloss,
                height: gloss,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.14),
                ),
              ),
            ),
            Center(
              child: Icon(
                Icons.water_drop_rounded,
                size: size * 0.5,
                color: tokens.accentInk,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 顶部柔和光晕，模拟 iOS 大面积留白上的环境光。
class AuthAmbientGlow extends StatelessWidget {
  const AuthAmbientGlow({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -1.05),
            radius: 0.95,
            colors: [
              tokens.accent.withValues(alpha: 0.13),
              tokens.accent.withValues(alpha: 0),
            ],
            stops: const [0, 1],
          ),
        ),
      ),
    );
  }
}

/// Apple 式分组卡片：聚焦时整组描边变蓝。
class AuthGroupCard extends StatelessWidget {
  const AuthGroupCard({super.key, required this.focused, required this.child});

  final bool focused;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AnimatedContainer(
      duration: AppMotion.control,
      curve: AppMotion.out,
      decoration: BoxDecoration(
        color: tokens.isMinimal ? Colors.transparent : tokens.card,
        borderRadius: tokens.isMinimal
            ? BorderRadius.zero
            : BorderRadius.circular(16),
        border: Border.all(
          color: focused
              ? tokens.accent.withValues(alpha: tokens.isMinimal ? 1 : 0.55)
              : tokens.line,
          width: focused ? 1.2 : 1,
        ),
        boxShadow: tokens.cardShadow,
      ),
      child: child,
    );
  }
}

/// 分组列表内的行间细分隔线，左侧内缩与文字对齐。
class AuthGroupDivider extends StatelessWidget {
  const AuthGroupDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 0.7,
      indent: 54,
      color: context.tokens.line,
    );
  }
}

/// 分组列表内的一行输入框：左侧图标 + 无边框输入 + 可选右侧控件。
class AuthFieldRow extends StatelessWidget {
  const AuthFieldRow({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.icon,
    required this.hint,
    required this.focused,
    this.obscure = false,
    this.enabled = true,
    this.keyboardType,
    this.textInputAction,
    this.onSubmitted,
    this.autofillHints,
    this.suffix,
    this.trailing,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final IconData icon;
  final String hint;
  final bool focused;
  final bool obscure;
  final bool enabled;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String>? autofillHints;
  final Widget? suffix;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SizedBox(
      height: 58,
      child: Row(
        children: [
          const SizedBox(width: 14),
          AnimatedContainer(
            duration: AppMotion.control,
            curve: AppMotion.out,
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: focused && !tokens.isMinimal
                  ? tokens.accentSoft
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(tokens.isMinimal ? 0 : 8),
            ),
            child: Icon(
              icon,
              size: 18,
              color: focused ? tokens.accent : tokens.sub,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              obscureText: obscure,
              enabled: enabled,
              keyboardType: keyboardType,
              textInputAction: textInputAction,
              onSubmitted: onSubmitted,
              autofillHints: autofillHints,
              autocorrect: false,
              enableSuggestions: !obscure,
              cursorColor: tokens.accent,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.1,
                color: tokens.fg,
              ),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  color: tokens.sub.withValues(alpha: 0.9),
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 19),
                suffixIcon: suffix,
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 44,
                  minHeight: 44,
                ),
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 4),
            trailing!,
          ],
          const SizedBox(width: 10),
        ],
      ),
    );
  }
}

/// 入场动效：轻微上浮 + 淡入，尊重系统的“减弱动态效果”。
class AuthEntrance extends StatelessWidget {
  const AuthEntrance({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: reduce ? Duration.zero : const Duration(milliseconds: 520),
      curve: AppMotion.out,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 16 * (1 - value)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// iOS 导航栏式返回：蓝色左箭头 + 上一页标题。
class AuthBackButton extends StatelessWidget {
  const AuthBackButton({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 15,
              color: tokens.accent,
            ),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: tokens.accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 行内“获取验证码”文字按钮，发送中或倒计时期间变灰。
class AuthSendCodeAction extends StatelessWidget {
  const AuthSendCodeAction({
    super.key,
    required this.enabled,
    required this.label,
    required this.onTap,
  });

  final bool enabled;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return GestureDetector(
      onTap: enabled ? onTap : null,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 92,
        child: Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: enabled ? tokens.accent : tokens.sub,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../theme/app_motion.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/sketch/blueprint.dart';
import '../../widgets/sketch/sketch_box.dart';
import '../../widgets/sketch/washi_tape.dart';
import '../../widgets/sketch/wavy_divider.dart';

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
          child: AppIcon(AppIcons.errorCircle, size: 15, color: tokens.bad),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            message,
            style: TextStyle(
              fontSize: 13,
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: tokens.accentText,
          ),
        ),
      ),
    );
  }
}

/// 手账相框式品牌插画（登录页主视觉）。：圆角方形底色 + 白色水滴。
class AuthAppMark extends StatelessWidget {
  const AuthAppMark({super.key, this.size = 210});

  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SketchBox(
            fill: tokens.card,
            stroke: tokens.fg.withValues(alpha: 0.62),
            strokeWidth: 1.2,
            radius: 20,
            seed: 5,
            shadow: true,
            doubleStroke: false,
            padding: const EdgeInsets.all(7),
            child: TechHud(
              inset: 0,
              arm: 12,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      'assets/art/illustrations/hero_login.png',
                      fit: BoxFit.cover,
                    ),
                    // 科技手账层：自上而下的轻扫描线（减弱动态时静止）。
                    Positioned.fill(
                      child: ScanLine(
                        height: 2,
                        color: tokens.scan,
                        duration: const Duration(milliseconds: 3200),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: -8,
            right: 18,
            child: WashiTape(
              color: tokens.tapeSage,
              width: 44,
              height: 13,
              seed: 3,
            ),
          ),
        ],
      ),
    );
  }
}

/// 手绘表单分组卡片：聚焦时墨线换成蜡笔蓝。
class AuthGroupCard extends StatelessWidget {
  const AuthGroupCard({super.key, required this.focused, required this.child});

  final bool focused;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SketchBox(
      fill: tokens.card,
      stroke: focused ? tokens.accent : tokens.fg.withValues(alpha: 0.45),
      strokeWidth: focused ? 1.5 : 1.1,
      radius: 16,
      seed: 15,
      shadow: true,
      doubleStroke: false,
      child: child,
    );
  }
}

/// 分组列表内的行间细分隔线，左侧内缩与文字对齐。
class AuthGroupDivider extends StatelessWidget {
  const AuthGroupDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 54),
      child: WavyDivider(color: context.tokens.line, seed: 4),
    );
  }
}

/// 分组列表内的一行输入框：左侧图标 + 无边框输入 + 可选右侧控件。
/// 聚焦或有内容时在输入框上方显示常驻标签，错误在行内显示。
class AuthFieldRow extends StatelessWidget {
  const AuthFieldRow({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.icon,
    required this.hint,
    required this.focused,
    this.label,
    this.errorText,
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
  final String icon;
  final String hint;
  final bool focused;
  final String? label;
  final String? errorText;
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
    final effectiveLabel = label ?? hint;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 58),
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
              color: focused ? tokens.accentSoft : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: AppIcon(
              icon,
              size: 18,
              color: focused ? tokens.accent : tokens.sub,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                final showLabel =
                    focused || controller.text.isNotEmpty || errorText != null;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showLabel)
                        Text(
                          errorText == null
                              ? effectiveLabel
                              : '$effectiveLabel · 需修正',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0.1,
                            color: errorText != null
                                ? tokens.bad
                                : (focused ? tokens.accentText : tokens.sub),
                          ),
                        ),
                      CupertinoTextField(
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
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -0.1,
                          color: tokens.fg,
                        ),
                        placeholder: hint,
                        placeholderStyle: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                          color: tokens.sub.withValues(alpha: 0.9),
                        ),
                        padding: EdgeInsets.symmetric(
                          vertical: showLabel ? 3 : 14,
                        ),
                        decoration: const BoxDecoration(),
                        suffix: suffix,
                        suffixMode: OverlayVisibilityMode.always,
                      ),
                      if (errorText != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            errorText!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: tokens.bad,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 4), trailing!],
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
      duration: reduce ? Duration.zero : AppMotion.entrance,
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
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(AppIcons.backArrow, size: 15, color: tokens.accentText),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: tokens.accentText,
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
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: enabled ? tokens.accentText : tokens.sub,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// 全站设计令牌。
///
/// 只保留一套 iOS 皮肤：颜色与少量形态值集中在这里，页面不再分支主题。
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.appBg,
    required this.screenBg,
    required this.fg,
    required this.sub,
    required this.line,
    required this.card,
    required this.accent,
    required this.accentInk,
    required this.accentSoft,
    required this.accentText,
    required this.orange,
    required this.good,
    required this.goodBg,
    required this.goodInk,
    required this.warn,
    required this.warnBg,
    required this.warnInk,
    required this.bad,
    required this.badBg,
    required this.badInk,
    required this.grayBg,
    required this.radius,
    required this.buttonHeight,
  });

  final Color appBg;
  final Color screenBg;
  final Color fg;
  final Color sub;
  final Color line;
  final Color card;
  final Color accent;
  final Color accentInk;
  final Color accentSoft;

  /// 小号蓝色文字用更深的蓝，保证白底下的对比度。
  final Color accentText;
  final Color orange;
  final Color good;
  final Color goodBg;
  final Color goodInk;
  final Color warn;
  final Color warnBg;
  final Color warnInk;
  final Color bad;
  final Color badBg;
  final Color badInk;
  final Color grayBg;
  final double radius;
  final double buttonHeight;

  static const AppTokens ios = AppTokens(
    appBg: Color(0xFFE5E5EA),
    screenBg: Color(0xFFF2F2F7),
    fg: Color(0xFF000000),
    sub: Color(0xFF6C6C70),
    line: Color(0xFFE3E3E8),
    card: Color(0xFFFFFFFF),
    accent: Color(0xFF007AFF),
    accentInk: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFEAF2FF),
    accentText: Color(0xFF0062CC),
    orange: Color(0xFFFF9500),
    good: Color(0xFF34C759),
    goodBg: Color(0xFFEAF9ED),
    goodInk: Color(0xFF1D6B31),
    warn: Color(0xFFFF9500),
    warnBg: Color(0xFFFFF4E5),
    warnInk: Color(0xFF8A4B00),
    bad: Color(0xFFFF3B30),
    badBg: Color(0xFFFFEBEA),
    badInk: Color(0xFFB3261E),
    grayBg: Color(0xFFF2F2F7),
    radius: 16,
    buttonHeight: 50,
  );

  @override
  AppTokens copyWith({
    Color? appBg,
    Color? screenBg,
    Color? fg,
    Color? sub,
    Color? line,
    Color? card,
    Color? accent,
    Color? accentInk,
    Color? accentSoft,
    Color? accentText,
    Color? orange,
    Color? good,
    Color? goodBg,
    Color? goodInk,
    Color? warn,
    Color? warnBg,
    Color? warnInk,
    Color? bad,
    Color? badBg,
    Color? badInk,
    Color? grayBg,
    double? radius,
    double? buttonHeight,
  }) {
    return AppTokens(
      appBg: appBg ?? this.appBg,
      screenBg: screenBg ?? this.screenBg,
      fg: fg ?? this.fg,
      sub: sub ?? this.sub,
      line: line ?? this.line,
      card: card ?? this.card,
      accent: accent ?? this.accent,
      accentInk: accentInk ?? this.accentInk,
      accentSoft: accentSoft ?? this.accentSoft,
      accentText: accentText ?? this.accentText,
      orange: orange ?? this.orange,
      good: good ?? this.good,
      goodBg: goodBg ?? this.goodBg,
      goodInk: goodInk ?? this.goodInk,
      warn: warn ?? this.warn,
      warnBg: warnBg ?? this.warnBg,
      warnInk: warnInk ?? this.warnInk,
      bad: bad ?? this.bad,
      badBg: badBg ?? this.badBg,
      badInk: badInk ?? this.badInk,
      grayBg: grayBg ?? this.grayBg,
      radius: radius ?? this.radius,
      buttonHeight: buttonHeight ?? this.buttonHeight,
    );
  }

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) {
    if (other is! AppTokens) return this;
    return AppTokens(
      appBg: Color.lerp(appBg, other.appBg, t)!,
      screenBg: Color.lerp(screenBg, other.screenBg, t)!,
      fg: Color.lerp(fg, other.fg, t)!,
      sub: Color.lerp(sub, other.sub, t)!,
      line: Color.lerp(line, other.line, t)!,
      card: Color.lerp(card, other.card, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentInk: Color.lerp(accentInk, other.accentInk, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      orange: Color.lerp(orange, other.orange, t)!,
      good: Color.lerp(good, other.good, t)!,
      goodBg: Color.lerp(goodBg, other.goodBg, t)!,
      goodInk: Color.lerp(goodInk, other.goodInk, t)!,
      warn: Color.lerp(warn, other.warn, t)!,
      warnBg: Color.lerp(warnBg, other.warnBg, t)!,
      warnInk: Color.lerp(warnInk, other.warnInk, t)!,
      bad: Color.lerp(bad, other.bad, t)!,
      badBg: Color.lerp(badBg, other.badBg, t)!,
      badInk: Color.lerp(badInk, other.badInk, t)!,
      grayBg: Color.lerp(grayBg, other.grayBg, t)!,
      radius: lerpDouble(radius, other.radius, t)!,
      buttonHeight: lerpDouble(buttonHeight, other.buttonHeight, t)!,
    );
  }
}

extension AppTokensContext on BuildContext {
  AppTokens get tokens => Theme.of(this).extension<AppTokens>()!;

  TextTheme get text => Theme.of(this).textTheme;
}

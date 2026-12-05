import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'app_design_mode.dart';

/// 全站设计令牌。
///
/// 两套视觉不仅换颜色，卡片/按钮/chip/分段的形态也不同，所以颜色和形态
/// 一起放进 [ThemeExtension]，页面只读 token，不散落 hex。
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.mode,
    required this.appBg,
    required this.screenBg,
    required this.fg,
    required this.sub,
    required this.line,
    required this.card,
    required this.accent,
    required this.accentInk,
    required this.accentSoft,
    required this.orange,
    required this.good,
    required this.goodBg,
    required this.warn,
    required this.warnBg,
    required this.bad,
    required this.badBg,
    required this.grayBg,
    required this.radius,
    required this.buttonHeight,
    required this.cardShadow,
    required this.buttonShadow,
    required this.cardOutline,
    required this.chipOutlined,
    required this.segmentedUnderline,
    required this.showMascot,
  });

  final AppDesignMode mode;
  final Color appBg;
  final Color screenBg;
  final Color fg;
  final Color sub;
  final Color line;
  final Color card;
  final Color accent;
  final Color accentInk;
  final Color accentSoft;
  final Color orange;
  final Color good;
  final Color goodBg;
  final Color warn;
  final Color warnBg;
  final Color bad;
  final Color badBg;
  final Color grayBg;
  final double radius;
  final double buttonHeight;
  final List<BoxShadow>? cardShadow;
  final List<BoxShadow>? buttonShadow;
  final Border? cardOutline;
  final bool chipOutlined;
  final bool segmentedUnderline;
  final bool showMascot;

  bool get isMinimal => mode == AppDesignMode.minimal;

  static const AppTokens vibe = AppTokens(
    mode: AppDesignMode.vibe,
    appBg: Color(0xFFE9EEF6),
    screenBg: Color(0xFFF4F7FC),
    fg: Color(0xFF131A26),
    sub: Color(0xFF7D8899),
    line: Color(0xFFE7EDF6),
    card: Color(0xFFFFFFFF),
    accent: Color(0xFF2F6BFF),
    accentInk: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFEAF0FF),
    orange: Color(0xFFFF7A45),
    good: Color(0xFF12B76A),
    goodBg: Color(0xFFE7F8EF),
    warn: Color(0xFFF79009),
    warnBg: Color(0xFFFFF3E2),
    bad: Color(0xFFF04438),
    badBg: Color(0xFFFEECEB),
    grayBg: Color(0xFFF0F4FA),
    radius: 18,
    buttonHeight: 50,
    cardShadow: [
      BoxShadow(color: Color(0x121C305A), blurRadius: 18, offset: Offset(0, 6)),
    ],
    buttonShadow: [
      BoxShadow(color: Color(0x472F6BFF), blurRadius: 20, offset: Offset(0, 8)),
    ],
    cardOutline: null,
    chipOutlined: false,
    segmentedUnderline: false,
    showMascot: true,
  );

  static const AppTokens minimal = AppTokens(
    mode: AppDesignMode.minimal,
    appBg: Color(0xFFD9DEE6),
    screenBg: Color(0xFFFFFFFF),
    fg: Color(0xFF111111),
    sub: Color(0xFF9A9A9A),
    line: Color(0xFFEDEDED),
    card: Color(0xFFFFFFFF),
    accent: Color(0xFF111111),
    accentInk: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFF3F3F3),
    orange: Color(0xFF111111),
    good: Color(0xFF111111),
    goodBg: Color(0xFFF3F3F3),
    warn: Color(0xFF111111),
    warnBg: Color(0xFFF3F3F3),
    bad: Color(0xFF111111),
    badBg: Color(0xFFF3F3F3),
    grayBg: Color(0xFFF3F3F3),
    radius: 0,
    buttonHeight: 46,
    cardShadow: null,
    buttonShadow: null,
    cardOutline: Border(
      top: BorderSide(color: Color(0xFFEDEDED)),
      bottom: BorderSide(color: Color(0xFFEDEDED)),
    ),
    chipOutlined: true,
    segmentedUnderline: true,
    showMascot: false,
  );

  @override
  AppTokens copyWith({
    AppDesignMode? mode,
    Color? appBg,
    Color? screenBg,
    Color? fg,
    Color? sub,
    Color? line,
    Color? card,
    Color? accent,
    Color? accentInk,
    Color? accentSoft,
    Color? orange,
    Color? good,
    Color? goodBg,
    Color? warn,
    Color? warnBg,
    Color? bad,
    Color? badBg,
    Color? grayBg,
    double? radius,
    double? buttonHeight,
    List<BoxShadow>? cardShadow,
    List<BoxShadow>? buttonShadow,
    Border? cardOutline,
    bool? chipOutlined,
    bool? segmentedUnderline,
    bool? showMascot,
  }) {
    return AppTokens(
      mode: mode ?? this.mode,
      appBg: appBg ?? this.appBg,
      screenBg: screenBg ?? this.screenBg,
      fg: fg ?? this.fg,
      sub: sub ?? this.sub,
      line: line ?? this.line,
      card: card ?? this.card,
      accent: accent ?? this.accent,
      accentInk: accentInk ?? this.accentInk,
      accentSoft: accentSoft ?? this.accentSoft,
      orange: orange ?? this.orange,
      good: good ?? this.good,
      goodBg: goodBg ?? this.goodBg,
      warn: warn ?? this.warn,
      warnBg: warnBg ?? this.warnBg,
      bad: bad ?? this.bad,
      badBg: badBg ?? this.badBg,
      grayBg: grayBg ?? this.grayBg,
      radius: radius ?? this.radius,
      buttonHeight: buttonHeight ?? this.buttonHeight,
      cardShadow: cardShadow ?? this.cardShadow,
      buttonShadow: buttonShadow ?? this.buttonShadow,
      cardOutline: cardOutline ?? this.cardOutline,
      chipOutlined: chipOutlined ?? this.chipOutlined,
      segmentedUnderline: segmentedUnderline ?? this.segmentedUnderline,
      showMascot: showMascot ?? this.showMascot,
    );
  }

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) {
    if (other is! AppTokens) return this;
    return AppTokens(
      mode: t < 0.5 ? mode : other.mode,
      appBg: Color.lerp(appBg, other.appBg, t)!,
      screenBg: Color.lerp(screenBg, other.screenBg, t)!,
      fg: Color.lerp(fg, other.fg, t)!,
      sub: Color.lerp(sub, other.sub, t)!,
      line: Color.lerp(line, other.line, t)!,
      card: Color.lerp(card, other.card, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentInk: Color.lerp(accentInk, other.accentInk, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      orange: Color.lerp(orange, other.orange, t)!,
      good: Color.lerp(good, other.good, t)!,
      goodBg: Color.lerp(goodBg, other.goodBg, t)!,
      warn: Color.lerp(warn, other.warn, t)!,
      warnBg: Color.lerp(warnBg, other.warnBg, t)!,
      bad: Color.lerp(bad, other.bad, t)!,
      badBg: Color.lerp(badBg, other.badBg, t)!,
      grayBg: Color.lerp(grayBg, other.grayBg, t)!,
      radius: lerpDouble(radius, other.radius, t)!,
      buttonHeight: lerpDouble(buttonHeight, other.buttonHeight, t)!,
      cardShadow: BoxShadow.lerpList(cardShadow, other.cardShadow, t),
      buttonShadow: BoxShadow.lerpList(buttonShadow, other.buttonShadow, t),
      cardOutline: Border.lerp(cardOutline, other.cardOutline, t),
      chipOutlined: t < 0.5 ? chipOutlined : other.chipOutlined,
      segmentedUnderline: t < 0.5
          ? segmentedUnderline
          : other.segmentedUnderline,
      showMascot: t < 0.5 ? showMascot : other.showMascot,
    );
  }
}

extension AppTokensContext on BuildContext {
  AppTokens get tokens => Theme.of(this).extension<AppTokens>()!;

  TextTheme get text => Theme.of(this).textTheme;
}

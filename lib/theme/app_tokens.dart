import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// 全站设计令牌（手绘手账风）。
///
/// 颜色与少量形态值集中在这里，页面不再分支主题。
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
    required this.highlight,
    required this.tapeWarm,
    required this.tapeSage,
    required this.tapeRose,
    required this.shadow,
    required this.shadowAlpha,
    required this.shadowOffset,
    required this.stroke,
    required this.strokeBold,
    required this.radius,
    required this.buttonHeight,
    required this.techInk,
    required this.techLine,
    required this.grid,
    required this.scan,
  });

  /// 窗口外底色（宽屏两侧）。
  final Color appBg;

  /// 纸页底色。
  final Color screenBg;

  /// 主墨色（主文字、墨线描边）。
  final Color fg;

  /// 次墨色（次级文字）。
  final Color sub;

  /// 铅笔分隔线。
  final Color line;

  /// 卡片纸色。
  final Color card;

  /// 蜡笔蓝：主按钮、强调、选中态。
  final Color accent;

  /// 强调底上的文字色。
  final Color accentInk;

  /// 强调色浅底。
  final Color accentSoft;

  /// 小号蓝色文字用更深的蓝，保证浅纸底下的对比度。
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

  /// 轨道、未选中底。
  final Color grayBg;

  /// 荧光笔黄（只做标题/重点底纹）。
  final Color highlight;

  /// 和纸胶带色。
  final Color tapeWarm;
  final Color tapeSage;
  final Color tapeRose;

  /// 墨线偏移阴影色（配合 [shadowAlpha] 使用）。
  final Color shadow;

  /// 墨线偏移阴影透明度。
  final double shadowAlpha;

  /// 墨线偏移阴影位移。
  final Offset shadowOffset;

  /// 常规墨线描边宽度。
  final double stroke;

  /// 加粗墨线描边宽度（按钮/主卡）。
  final double strokeBold;

  final double radius;
  final double buttonHeight;

  /// 科幻手账数据层：深靛蓝，用于坐标刻度、精密标注等小字（白纸底 ≥ 4.5:1）。
  final Color techInk;

  /// 科幻手账数据层：青色细线，用于示波折线、刻度环、HUD 角标。
  final Color techLine;

  /// 方格纸网格线（页面/卡片底叠加，低透明度）。
  final Color grid;

  /// 扫描线 / 信号脉冲。
  final Color scan;

  static const AppTokens ios = AppTokens(
    appBg: Color(0xFFE9E2D2),
    screenBg: Color(0xFFF6F1E6),
    fg: Color(0xFF2A241E),
    sub: Color(0xFF6A6053),
    line: Color(0xFFDCD3C2),
    card: Color(0xFFFEFDFA),
    accent: Color(0xFF2F6EA5),
    accentInk: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFEAF2F8),
    accentText: Color(0xFF255A88),
    orange: Color(0xFFC97B1E),
    good: Color(0xFF4F8A5B),
    goodBg: Color(0xFFE4F0DF),
    goodInk: Color(0xFF2F5E3A),
    warn: Color(0xFFC97B1E),
    warnBg: Color(0xFFFCEFD5),
    warnInk: Color(0xFF7A4710),
    bad: Color(0xFFC2453A),
    badBg: Color(0xFFF9E1DC),
    badInk: Color(0xFF8A2A22),
    grayBg: Color(0xFFEFE9DB),
    highlight: Color(0xFFFFE08A),
    tapeWarm: Color(0xFFF2D59B),
    tapeSage: Color(0xFFD9E4C5),
    tapeRose: Color(0xFFF3C9C1),
    shadow: Color(0xFF2A241E),
    shadowAlpha: 0.11,
    shadowOffset: Offset(1.8, 1.8),
    stroke: 1.25,
    strokeBold: 1.75,
    radius: 16,
    buttonHeight: 48,
    techInk: Color(0xFF1F4E79),
    techLine: Color(0xFF4795B8),
    grid: Color(0xFFD3DADF),
    scan: Color(0xFF6BB7D6),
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
    Color? highlight,
    Color? tapeWarm,
    Color? tapeSage,
    Color? tapeRose,
    Color? shadow,
    double? shadowAlpha,
    Offset? shadowOffset,
    double? stroke,
    double? strokeBold,
    double? radius,
    double? buttonHeight,
    Color? techInk,
    Color? techLine,
    Color? grid,
    Color? scan,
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
      highlight: highlight ?? this.highlight,
      tapeWarm: tapeWarm ?? this.tapeWarm,
      tapeSage: tapeSage ?? this.tapeSage,
      tapeRose: tapeRose ?? this.tapeRose,
      shadow: shadow ?? this.shadow,
      shadowAlpha: shadowAlpha ?? this.shadowAlpha,
      shadowOffset: shadowOffset ?? this.shadowOffset,
      stroke: stroke ?? this.stroke,
      strokeBold: strokeBold ?? this.strokeBold,
      radius: radius ?? this.radius,
      buttonHeight: buttonHeight ?? this.buttonHeight,
      techInk: techInk ?? this.techInk,
      techLine: techLine ?? this.techLine,
      grid: grid ?? this.grid,
      scan: scan ?? this.scan,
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
      highlight: Color.lerp(highlight, other.highlight, t)!,
      tapeWarm: Color.lerp(tapeWarm, other.tapeWarm, t)!,
      tapeSage: Color.lerp(tapeSage, other.tapeSage, t)!,
      tapeRose: Color.lerp(tapeRose, other.tapeRose, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      shadowAlpha: lerpDouble(shadowAlpha, other.shadowAlpha, t)!,
      shadowOffset: Offset.lerp(shadowOffset, other.shadowOffset, t)!,
      stroke: lerpDouble(stroke, other.stroke, t)!,
      strokeBold: lerpDouble(strokeBold, other.strokeBold, t)!,
      radius: lerpDouble(radius, other.radius, t)!,
      buttonHeight: lerpDouble(buttonHeight, other.buttonHeight, t)!,
      techInk: Color.lerp(techInk, other.techInk, t)!,
      techLine: Color.lerp(techLine, other.techLine, t)!,
      grid: Color.lerp(grid, other.grid, t)!,
      scan: Color.lerp(scan, other.scan, t)!,
    );
  }
}

extension AppTokensContext on BuildContext {
  AppTokens get tokens => Theme.of(this).extension<AppTokens>()!;

  TextTheme get text => Theme.of(this).textTheme;
}

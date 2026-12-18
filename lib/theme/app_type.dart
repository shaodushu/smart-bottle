import 'package:flutter/painting.dart';

/// 手写字体系。
///
/// - [hand]：全站中文与正文（霞鹜文楷 Lite，OFL-1.1）。
/// - [number]：大号数字指标（Patrick Hand，OFL-1.1），搭配 [HandNumber] 固定槽位。
abstract final class AppFonts {
  static const String hand = 'WenKai';
  static const String number = 'PatrickHand';

  /// 精密副标注层（坐标刻度、单位、时间戳）：系统等宽字体，只做点缀不替换正文。
  static const String tech = 'Menlo';

  /// 缺字与兜底：霞鹜文楷 Lite 覆盖 GB2312，生僻字落回系统字体。
  static const List<String> fallback = ['PingFang SC', 'Noto Sans CJK SC'];
}

/// 数字与特殊文本样式。
///
/// 普通文本优先使用 [TextTheme]；这里只放主题刻度覆盖不到的数字指标、
/// 导航标题和大标题，避免页面继续内联字号。
abstract final class AppType {
  static const TextStyle largeTitle = TextStyle(
    fontFamily: AppFonts.hand,
    fontSize: 30,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.3,
    height: 1.16,
  );

  static const TextStyle navTitle = TextStyle(
    fontFamily: AppFonts.hand,
    fontSize: 17,
    fontWeight: FontWeight.w500,
    height: 1.25,
  );

  static const TextStyle title = TextStyle(
    fontFamily: AppFonts.hand,
    fontSize: 21,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.1,
    height: 1.25,
  );

  static const TextStyle sectionLabel = TextStyle(
    fontFamily: AppFonts.hand,
    fontSize: 12.5,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
    height: 1.25,
  );

  /// 科幻手账数据层的等宽小标注：只用于刻度、HUD 标签、时间戳，不用作正文。
  static const TextStyle techLabel = TextStyle(
    fontFamily: AppFonts.tech,
    fontFamilyFallback: AppFonts.fallback,
    fontSize: 10,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.5,
    height: 1.2,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle chip = TextStyle(
    fontFamily: AppFonts.hand,
    fontSize: 11.5,
    fontWeight: FontWeight.w500,
    height: 1.1,
  );

  static const TextStyle metricHero = TextStyle(
    fontFamily: AppFonts.number,
    fontFamilyFallback: [AppFonts.hand, ...AppFonts.fallback],
    fontSize: 64,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 0.95,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle metricXL = TextStyle(
    fontFamily: AppFonts.number,
    fontFamilyFallback: [AppFonts.hand, ...AppFonts.fallback],
    fontSize: 36,
    fontWeight: FontWeight.w400,
    height: 1.0,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle metricL = TextStyle(
    fontFamily: AppFonts.number,
    fontFamilyFallback: [AppFonts.hand, ...AppFonts.fallback],
    fontSize: 26,
    fontWeight: FontWeight.w400,
    height: 1.0,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle metricM = TextStyle(
    fontFamily: AppFonts.number,
    fontFamilyFallback: [AppFonts.hand, ...AppFonts.fallback],
    fontSize: 22,
    fontWeight: FontWeight.w400,
    height: 1.0,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle metricS = TextStyle(
    fontFamily: AppFonts.number,
    fontFamilyFallback: [AppFonts.hand, ...AppFonts.fallback],
    fontSize: 18,
    fontWeight: FontWeight.w400,
    height: 1.0,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

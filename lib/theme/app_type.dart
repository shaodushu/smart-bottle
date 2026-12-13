import 'package:flutter/painting.dart';

/// 数字与特殊文本样式。
///
/// 普通文本优先使用 [TextTheme]；这里只放主题刻度覆盖不到的数字指标、
/// 导航标题和大标题，避免页面继续内联字号。
abstract final class AppType {
  static const TextStyle largeTitle = TextStyle(
    fontSize: 34,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.8,
    height: 1.12,
  );

  static const TextStyle navTitle = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w600,
    height: 1.2,
  );

  static const TextStyle title = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w700,
    height: 1.2,
  );

  static const TextStyle sectionLabel = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
    height: 1.2,
  );

  static const TextStyle chip = TextStyle(
    fontSize: 11.5,
    fontWeight: FontWeight.w600,
    height: 1,
  );

  static const TextStyle metricHero = TextStyle(
    fontSize: 70,
    fontWeight: FontWeight.w700,
    letterSpacing: -2,
    height: 0.9,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle metricXL = TextStyle(
    fontSize: 38,
    fontWeight: FontWeight.w700,
    height: 1,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle metricL = TextStyle(
    fontSize: 26,
    fontWeight: FontWeight.w700,
    height: 1,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle metricM = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w700,
    height: 1,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle metricS = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 1,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

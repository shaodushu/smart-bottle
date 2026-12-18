import 'package:flutter/material.dart';

import 'sketch/blueprint.dart';

/// 喝水进度环：V3 起改用科幻手账的 [TechRing]（刻度 + 发光弧），
/// 保留原有构造签名，调用方无需修改。
class StatRing extends StatelessWidget {
  const StatRing({
    super.key,
    required this.value,
    required this.target,
    this.unit = '次',
    this.size = 74,
    this.showLabel = true,
    this.label,
    this.strokeWidth = 8,
  });

  final int value;
  final int target;
  final String unit;
  final double size;
  final bool showLabel;

  /// 覆盖中央的主标签（默认显示数字 + 单位）。
  final String? label;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    if (showLabel) {
      return TechRing(
        value: value,
        target: target,
        size: size,
        strokeWidth: strokeWidth,
        label: label,
        unit: unit,
      );
    }
    // 无标签时只画刻度环与进度弧。
    return TechRing(
      value: value,
      target: target,
      size: size,
      strokeWidth: strokeWidth,
      unit: unit,
      hideLabel: true,
    );
  }
}

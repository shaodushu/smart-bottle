import 'package:flutter/material.dart';

/// 全局动效常量。时长与曲线在此唯一定义，组件不得内联。
abstract final class AppMotion {
  /// 强 ease-out：入场、按下响应、状态出现。
  /// 对应 CSS cubic-bezier(0.23, 1, 0.32, 1)。
  static const Cubic out = Cubic(0.23, 1, 0.32, 1);

  /// 强 ease-in-out：屏幕上的位移/形变（开关滑块、分段滑块）。
  /// 对应 CSS cubic-bezier(0.77, 0, 0.175, 1)。
  static const Cubic inOut = Cubic(0.77, 0, 0.175, 1);

  /// 控件状态切换：150ms（AUDIT 150–250ms 档的下限，保持与现值接近）。
  static const Duration control = Duration(milliseconds: 150);

  /// 开关滑块位移：180ms（保持现值，仅替换曲线）。
  static const Duration slider = Duration(milliseconds: 180);

  /// 数据驱动的进度/数字补间：300ms（AUDIT UI 动画上限）。
  static const Duration progress = Duration(milliseconds: 300);

  /// 页面/表单入场：400ms，尊重系统“减弱动态效果”。
  static const Duration entrance = Duration(milliseconds: 400);
}

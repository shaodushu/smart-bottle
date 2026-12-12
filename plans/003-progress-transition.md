# 003 — 为环形进度与关键数字补变化过渡

- **Status**: TODO
- **Commit**: 27b6c5e
- **Severity**: MEDIUM
- **Category**: Missed opportunities / Purpose & frequency
- **Estimated scope**: 3 files（1 个 widget 改造 + 首页 2 处），约 70 行

## Problem

首页最核心的三个数字——今日喝水次数、饮水量 ml、环形进度——在实机数据刷新时**瞬间跳到新值**，没有任何过渡。数据从 server/MQTT 推送过来时是变化点，本该有一次呼吸般的确认，现在是硬切。

现状代码（逐处摘录）：

```dart
// lib/widgets/ring_progress.dart:24-33 —— progress 直接喂给 CustomPaint
final progress = target <= 0 ? 0.0 : (value / target).clamp(0.0, 1.0);
return SizedBox(
  width: size,
  height: size,
  child: CustomPaint(
    painter: _RingPainter(
      progress: progress.toDouble(),
      accent: tokens.accent,
      track: tokens.grayBg,
    ),
```

```dart
// lib/screens/home/home_screen.dart:351-359 —— minimal 分支进度条
Container(
  height: 2,
  color: tokens.line,
  alignment: Alignment.centerLeft,
  child: FractionallySizedBox(
    widthFactor: progress,
    child: Container(color: tokens.fg),
  ),
),
```

```dart
// lib/screens/home/home_screen.dart:314-323 —— 大数字
Text(
  '$count',
  style: TextStyle(
    fontSize: 70,
    height: 0.9,
    fontWeight: FontWeight.w800,
    letterSpacing: -2,
    color: tokens.fg,
  ),
),
```

```dart
// lib/screens/home/home_screen.dart:394-403 —— vibe 分支 ml 数字
Text(
  '$totalMl',
  style: const TextStyle(
    fontSize: 26,
    fontWeight: FontWeight.w800,
    height: 1,
  ),
),
```

为什么重要：AUDIT §8 明确把「state changes that teleport」列为首要补动效机会。数据是低频变化（一天喝几次），完全符合" Occasional → Standard animation"的预算，不属于高频禁止动画的元素。数字跳变还有第二个问题：用户会怀疑"刚才是 3 还是 4？"，过渡能解释变化。

## Target

三处都用 `TweenAnimationBuilder` 把 `progress` 与各数字从旧值补间到新值。精确目标值（来自 AUDIT.md §2 + §8，不得改）：

- 时长：`Duration(milliseconds: 300)`（AUDIT 规定 UI 动画 <300ms，取上限 300ms）
- 曲线：`AppMotion.out`（即 `Cubic(0.23, 1, 0.32, 1)`，来自计划 002）
- 初始值：`0.0`（首次进入从 0 长到实际值，这是"rare / first-time → 可加 delight"的正当场合）
- 数字取整：`value.round()`，避免显示小数

**依赖**：本计划引用计划 002 建立的 `AppMotion.out`。若 002 未执行，先执行 002；不要在本计划里内联自建曲线。

`StatRing` 改造目标（保留 `CustomPaint`，只把 painter 的入参补间）：

```dart
@override
Widget build(BuildContext context) {
  final tokens = context.tokens;
  final progress = target <= 0 ? 0.0 : (value / target).clamp(0.0, 1.0);
  return SizedBox(
    width: size,
    height: size,
    child: TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: progress.toDouble()),
      duration: AppMotion.control,
      curve: AppMotion.out,
      builder: (context, animatedProgress, _) => CustomPaint(
        painter: _RingPainter(
          progress: animatedProgress,
          accent: tokens.accent,
          track: tokens.grayBg,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$value', style: TextStyle(
                fontSize: 22, fontWeight: FontWeight.w800,
                color: tokens.fg, height: 1,
              )),
              const SizedBox(height: 2),
              Text(unit, style: TextStyle(
                fontSize: 9.5, color: tokens.sub, height: 1,
              )),
            ],
          ),
        ),
      ),
    ),
  );
}
```

> 注意：环内中心数字 `$value` 保持即时跳变（它紧跟 `progress` 的终点，若也补间会出现"数字与弧长不同步"）。本计划只补间**弧长**。

首页 minimal 分支进度条改造（替换 351–359 行）：

```dart
TweenAnimationBuilder<double>(
  tween: Tween<double>(begin: 0, end: progress),
  duration: AppMotion.control,
  curve: AppMotion.out,
  builder: (context, animated, _) => Container(
    height: 2,
    color: tokens.line,
    alignment: Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: animated,
      child: Container(color: tokens.fg),
    ),
  ),
),
```

首页数字改造（314–323 行的 `$count` 与 394–403 行的 `$totalMl` 各自包一层）：

```dart
TweenAnimationBuilder<int>(
  tween: IntTween(begin: 0, end: count),
  duration: AppMotion.control,
  curve: AppMotion.out,
  builder: (context, animatedCount, _) => Text(
    '$animatedCount',
    style: TextStyle(
      fontSize: 70, height: 0.9, fontWeight: FontWeight.w800,
      letterSpacing: -2, color: tokens.fg,
    ),
  ),
),
```

ml 数字同理，把 `IntTween(begin: 0, end: totalMl)` 与 `fontSize: 26` 的 `Text` 组合。注意 vibe 分支原文 `style: const TextStyle(...)` 去掉 `const` 才能放进 builder（builder 内仍可重建，但样式本身可提为常量）。

## Repo conventions to follow

- `StatRing` 已经是 `CustomPaint + shouldRepaint` 结构（`ring_progress.dart:60-104`），本计划保留该结构，只在外部包一层 `TweenAnimationBuilder`；不要改成 `AnimatedContainer` 或引入新的绘制方式。
- 时长/曲线一律 `AppMotion`（计划 002 建立），不在本文件写 `Duration(milliseconds: 300)` 字面量。
- 首页两个分支（minimal / vibe）都要改，避免两套视觉出现"一套有一套没有"的不一致——这与计划 006 关注的同类问题一致。
- `IntTween` 来自 `dart:ui`，`package:flutter/material.dart` 已导出，无需额外 import。

## Steps

1. **前置**：确认计划 002 已执行，`lib/theme/app_motion.dart` 存在且含 `AppMotion.out` 与 `AppMotion.control`。不存在则停止，先执行 002。
2. `lib/widgets/ring_progress.dart`：顶部加 `import '../theme/app_motion.dart';`；用上面「Target」的 `TweenAnimationBuilder<double>` 包住 `CustomPaint`，`_RingPainter` 的 `progress` 改传 `animatedProgress`；中心 `$value` 文字保持原样不动。
3. `lib/screens/home/home_screen.dart`：顶部加 `import '../../theme/app_motion.dart';`；minimal 分支替换 351–359 行为上面的 progress bar 代码；同分支把 314–323 行的 `$count` 文字包进 `TweenAnimationBuilder<int>`。
4. 同文件 vibe 分支：把 394–403 行的 `$totalMl` 文字包进 `TweenAnimationBuilder<int>`（`end: totalMl`）；`StatRing` 的调用（383 行）无需改动，它自身已处理。
5. **不改** `home_screen.dart:389` 的「今天喝水」标题、407–410 行的 `AppChip`、其他任何文案与颜色。
6. **不改** 空态逻辑（`empty` 分支仍传 0），过渡从 0 到 0 是无操作，安全。

## Boundaries

- 不修改 `CustomPainter` 的 `paint` / `shouldRepaint` 实现。
- 不引入 Rive / Lottie / flutter_animate 等任何依赖。
- 不改数据层、provider、MQTT 订阅逻辑。
- 不给环形进度加常驻旋转/呼吸动画——那是装饰，本计划只做数据驱动的过渡。
- 若某处代码与摘录不符（commit 已漂移），**停止**并报告，不要凭印象改写。

## Verification

- **Mechanical**：
  - `flutter analyze` → 期望 0 issues。
  - `flutter test` → 期望全部通过。
  - `grep -n "TweenAnimationBuilder" lib/widgets/ring_progress.dart lib/screens/home/home_screen.dart` → 期望 4 处命中（环 1 + 首页 3）。
- **Feel check**（真机）：
  - 冷启动进首页：环形从 0 长到今日完成度（约 300ms），大数字从 0 滚到实际值，两者同步。
  - 用 debug 页（`RoutePaths.debugStates`）模拟一次喝水事件：进度环与数字平滑增长，不是硬跳。
  - 快速连续模拟两次喝水：第二次从当前值继续补间，不回退到 0 重播。
  - minimal 模式下重复上述：细进度条同样平滑增长。
  - 录屏 0.25× 慢放，确认结尾有明显减速段（ease-out），不是匀速直线。
  - 开启系统「减少动态效果」：按 AUDIT §6，位移类可降级——若真机上 `disableAnimations` 为 true，进度条/环可跳到终值，但数字仍应可见（不得因降级而空白）。
- **Done when**：4 个数据展示点均有 300ms ease-out 过渡，连续变化不回退重播，analyze 与 test 通过，慢放可见减速段。

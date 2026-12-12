# 002 — 建立动效 token 并统一现有 4 处缓动

- **Status**: TODO
- **Commit**: 27b6c5e
- **Severity**: HIGH
- **Category**: Easing & duration / Cohesion & tokens
- **Estimated scope**: 4 files（1 个新建 token 类 + 3 处替换），约 45 行

## Problem

全项目 4 处带 `duration` 的动画，全部使用 `AnimatedContainer` / `AnimatedAlign` 的默认 `Curves.ease`，且时长 150ms / 180ms 硬编码散落在三个 widget 里。零 `Curves.` 自定义曲线、零动效 token。

现状代码（逐处摘录）：

```dart
// lib/widgets/app_button.dart:61-62
child: AnimatedContainer(
  duration: const Duration(milliseconds: 150),
```

```dart
// lib/widgets/app_switch.dart:28-29
child: AnimatedContainer(
  duration: const Duration(milliseconds: 180),
```

```dart
// lib/widgets/app_switch.dart:36-37
child: AnimatedAlign(
  duration: const Duration(milliseconds: 180),
  alignment: value ? Alignment.centerRight : Alignment.centerLeft,
```

```dart
// lib/widgets/app_segmented.dart:75-76
child: AnimatedContainer(
  duration: const Duration(milliseconds: 150),
```

`grep -rn "Curves\." lib/` 零命中。对照设计令牌：`lib/theme/app_tokens.dart` 已把颜色/圆角/阴影/按钮高度全部收进 `ThemeExtension`，唯独动效没有对应机制——颜色改一处生效，动效改一处只生效一处。

为什么重要：默认 `Curves.ease` 起步偏慢，用户点下开关到看到滑块移动之间有一个不易察觉的迟滞；AUDIT §2 规定 UI 默认用强 ease-out（起步快、柔和减速），且曲线/时长必须作共享 token。

## Target

新建 `lib/theme/app_motion.dart`，定义唯一的动效值来源，然后把 4 处接入。精确目标值（来自 AUDIT.md §2，不得改）：

```dart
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
}
```

替换目标：

| 位置 | 原值 | 目标 |
| --- | --- | --- |
| `app_button.dart:61-62` | `duration: const Duration(milliseconds: 150)` | `duration: AppMotion.control, curve: AppMotion.out` |
| `app_switch.dart:28-29`（轨道变色） | `duration: const Duration(milliseconds: 180)` | `duration: AppMotion.slider, curve: AppMotion.out` |
| `app_switch.dart:36-38`（滑块位移） | `duration: const Duration(milliseconds: 180)` | `duration: AppMotion.slider, curve: AppMotion.inOut` |
| `app_segmented.dart:75-76`（vibe 分支） | `duration: const Duration(milliseconds: 150)` | `duration: AppMotion.control, curve: AppMotion.out` |

**不改动** `app_segmented.dart:22-59` 的 minimal 分支（它当前无动画，属于计划 006 的范围，本计划不处理）。

## Repo conventions to follow

- token 文件放 `lib/theme/`，与 `app_tokens.dart`、`app_theme.dart`、`app_design_mode.dart` 同目录——这是本项目存放全局设计常量的惯例。
- `AppTokens` 用 `ThemeExtension` 是因为要随主题切换插值；`AppMotion` 是纯常量、不随主题变，所以用 `abstract final class` + `static const`，**不要**做成 `ThemeExtension`。
- 引用方式：`app_tokens.dart` 通过 `BuildContext` extension 暴露（`context.tokens`）；动效无需 context，直接 `AppMotion.control` 静态引用。
- 时长单位统一 `Duration(milliseconds: N)`，与现有 4 处写法一致。

## Steps

1. 新建 `lib/theme/app_motion.dart`，内容照抄上面「Target」代码块，不增删字段。
2. `lib/widgets/app_button.dart`：顶部加 `import '../theme/app_motion.dart';`；把 62 行 `duration: const Duration(milliseconds: 150),` 改为 `duration: AppMotion.control,` 与 `curve: AppMotion.out,` 两行。
3. `lib/widgets/app_switch.dart`：顶部加 `import '../theme/app_motion.dart';`；29 行改为 `duration: AppMotion.slider,` + `curve: AppMotion.out,`；37 行改为 `duration: AppMotion.slider,` + `curve: AppMotion.inOut,`。
4. `lib/widgets/app_segmented.dart`：顶部加 `import '../theme/app_motion.dart';`；76 行改为 `duration: AppMotion.control,` + `curve: AppMotion.out,`。
5. 全仓搜索确认：`grep -rn "Duration(milliseconds: 150)\|Duration(milliseconds: 180)" lib/widgets/` 应只剩与动效无关的命中（若有，逐个判断是否属于这 4 处；不属于则不动）。
6. 不接入计划 001 的 `PressScale`（它有自己的 160ms 按压反馈，本计划不改它）。

## Boundaries

- 不修改 `lib/theme/app_tokens.dart` 或 `app_theme.dart`。
- 不改任何动画的时长数值（150→150、180→180），只替换曲线来源与常量位置。
- 不改 minimal 分支、不改 `StatRing`、`Waveform`、底部导航（无动画）。
- 不新增依赖。
- 若某处代码与摘录不符（commit 已漂移），**停止**并报告，不要凭印象改写。

## Verification

- **Mechanical**：
  - `flutter analyze` → 期望 0 issues。
  - `flutter test` → 期望全部通过。
  - `grep -rn "Curves\.\|Cubic(" lib/` → 期望只在 `lib/theme/app_motion.dart` 命中。
- **Feel check**（真机）：
  - 设置页切换任一开关：滑块从按下那一刻就开始移动（不再是迟滞后启动），到位的最后一段明显减速；连续快速切换 5 次，每次都从当前位置重定向，不跳回起点。
  - 喝水页切换分段控件：选中态卡片出现时起步干脆、收尾柔和；反复横滑切换不闪烁。
  - 点「测一次水质」按钮：按下反馈与全局曲线一致，无"两种手感"。
  - 录屏 0.25× 慢放，对比切换前后，确认减速段存在（`ease-out` 生效）而非匀速。
- **Done when**：4 处动画全部引用 `AppMotion`，全仓无内联动效时长/曲线，analyze 与 test 通过，慢放可见 ease-out 减速段。

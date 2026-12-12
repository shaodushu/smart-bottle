# 001 — 为高频可点元素补按压反馈

- **Status**: TODO
- **Commit**: 27b6c5e
- **Severity**: HIGH
- **Category**: Physicality & origin / Purpose & frequency
- **Estimated scope**: 5 files（1 个新建 widget + 4 处接入），约 90 行

## Problem

全项目 30+ 处 `GestureDetector(onTap:)`，按下瞬间零视觉反馈、零触感。手指触屏到抬起之间界面完全静止，用户无法确认"按到了"，这是手感发木的直接原因。

现状代码（逐处摘录）：

```dart
// lib/widgets/app_button.dart:54-58
return SizedBox(
  width: expand ? double.infinity : null,
  child: GestureDetector(
    onTap: disabled ? null : onPressed,
    behavior: HitTestBehavior.opaque,
```

```dart
// lib/widgets/app_card.dart:52-58
if (onTap != null) {
  content = GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: content,
  );
}
```

```dart
// lib/widgets/app_list.dart:76-79
return GestureDetector(
  onTap: onTap,
  behavior: HitTestBehavior.opaque,
  child: Container(
```

```dart
// lib/screens/shell/app_shell.dart:59-66 —— 底部导航，每天点几十次
return Expanded(
  child: GestureDetector(
    onTap: () => navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    ),
    behavior: HitTestBehavior.opaque,
```

```dart
// lib/screens/home/home_screen.dart:227-234 —— 顶部图标
return GestureDetector(
  onTap: onTap,
  behavior: HitTestBehavior.opaque,
  child: Padding(
    padding: const EdgeInsets.all(6),
    child: Icon(icon, size: 21, color: tokens.fg),
  ),
);
```

全项目 `grep -r HapticFeedback lib/` 零命中；`grep -r onTapDown lib/` 零命中。

为什么重要：按压反馈是 pointer-down 瞬间给的确认，不属于"装饰性动画"，因此不受"高频元素不加动画"的限制——恰恰相反，高频元素最需要它。缺失它，所有交互都像按在玻璃上。

## Target

新建统一组件 `lib/widgets/press_scale.dart`，封装「按下缩放 + 触感 + 可打断」，然后让上述 5 类元素接入。精确目标值（来自 AUDIT.md §3，不得改）：

- 按下缩放：`scale(0.97)`（允许区间 0.95–0.98，取 0.97）
- 反馈时机：`onTapDown` 回调内立即触发，**不等** `onTap`/抬起
- 时长：`Duration(milliseconds: 160)`（按压反馈预算 100–160ms）
- 曲线：`Curves.easeOut`（AUDIT §2 默认 ease-out；入场按 ease-out，此处为按下响应）
- 触感：`HapticFeedback.selectionClick()`，仅在 `enabled` 时触发
- 可打断：用 `AnimationController` + `AnimatedBuilder`，从当前值重定向；**禁止**用 `@keyframes` 式的一次性动画
- 抬手/取消：`onTapUp` / `onTapCancel` 都要回到 1.0，不能卡在按下态
- reduced-motion：`MediaQuery.disableAnimationsOf(context)` 为 true 时，跳过缩放（保留触感）

新组件目标代码：

```dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 按下即给缩放 + 触感反馈；可打断，从当前值重定向。
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    required this.onTap,
    this.enabled = true,
    this.scale = 0.97,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool enabled;
  final double scale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  );
  late Animation<double> _scale = _drive();

  Animation<double> _drive() => CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOut,
      ).drive(Tween<double>(begin: 1, end: widget.scale));

  @override
  void didUpdateWidget(covariant PressScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scale != widget.scale) {
      setState(() => _scale = _drive());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _down(TapDownDetails _) {
    if (!widget.enabled) return;
    HapticFeedback.selectionClick();
    _controller.forward();
  }

  void _release(_) => _controller.reverse();

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      onTap: widget.enabled ? widget.onTap : null,
      onTapDown: widget.enabled ? _down : null,
      onTapUp: widget.enabled ? _release : null,
      onTapCancel: widget.enabled ? _release : null,
      behavior: HitTestBehavior.opaque,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => Transform.scale(
          scale: reduce ? 1 : _scale.value,
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}
```

## Repo conventions to follow

- 组件一律放 `lib/widgets/`，命名 `app_*.dart` 或语义名（`press_scale.dart`、`mascot_view.dart` 都是语义名，可跟随后者）。
- 所有视觉值从 `context.tokens` 取（`lib/theme/app_tokens.dart:231-234` 的 `AppTokensContext`），本组件不改色值，只做 transform，因此无需 token。
- 现有组件都是 `const` 构造 + `StatelessWidget`；本组件因持有 controller 必须是 `StatefulWidget`，这是本项目首个例外，需在类注释写明原因。
- 尺寸/时长常量直接内联 `Duration(milliseconds: 160)`，与现有 `app_button.dart:62` 等写法一致（本轮不建动效 token，那是 002 的范围）。

## Steps

1. 新建 `lib/widgets/press_scale.dart`，内容照抄上面「Target」代码，不增删参数。
2. `lib/widgets/app_button.dart`：把 `GestureDetector`（56–58 行）替换为 `PressScale`，`onTap: disabled ? null : onPressed`、`enabled: !disabled`，`child` 为原 `Opacity`。导入 `import 'press_scale.dart';`。
3. `lib/widgets/app_card.dart`：把 52–58 行的 `if (onTap != null) { content = GestureDetector(...) }` 改为 `content = PressScale(onTap: onTap, child: content)`，条件不变。导入同上。
4. `lib/widgets/app_list.dart`：把 76–79 行的 `GestureDetector` 替换为 `PressScale(onTap: onTap, child: Container(...))`。导入同上。
5. `lib/screens/shell/app_shell.dart`：把 60–65 行的 `GestureDetector` 替换为 `PressScale`，`onTap` 保持原 `goBranch` 闭包。导入 `../../widgets/press_scale.dart`。
6. `lib/screens/home/home_screen.dart`：把 `_HeaderIcon`（227–234 行）的 `GestureDetector` 替换为 `PressScale(onTap: onTap, child: Padding(...))`。导入 `../../widgets/press_scale.dart`。
7. 不改动 169–193 行的两个文字链接（`Text` 点击区）和其他静态展示元素——它们不在本计划范围。

## Boundaries

- 不修改 `lib/theme/` 下任何文件（本轮不建 token）。
- 不改任何页面的布局、文案、颜色、业务状态。
- 不接入 `showModalBottomSheet` / `showDialog` 内部元素（它们有自己的手势体系）。
- 不新增依赖。
- 若某处代码与上述摘录不符（commit 已漂移），**停止**并报告，不要凭印象改写。

## Verification

- **Mechanical**：
  - `cd /Users/baymax/Code/smart-bottle && flutter analyze` → 期望 0 issues（或仅剩改动前已有的 issues）。
  - `flutter test` → 期望全部通过。
  - `grep -rn "onTapDown" lib/widgets/press_scale.dart` → 期望命中 `_down`。
- **Feel check**（真机，非模拟器）：
  - 打开首页，按住「测一次水质」按钮不放：按下瞬间按钮缩小到约 0.97 且有轻微触感；松开后 160ms 内回到原尺寸。
  - 快速连点底部 Tab 四个分支：每次按下都重新缩放，不会出现"卡在缩小态"或动画从头重放。
  - 按住按钮后把手指滑出区域再松开：调用 `onTapCancel`，必须回到 1.0，不残留缩放。
  - 系统设置开启「减少动态效果」后重开 App：按压无缩放但仍可点击，触感保留。
  - 慢放检查：用录屏 0.25× 播放，确认缩放发生在手指落下那一帧，不是抬起那一帧。
- **Done when**：上述 5 类元素按下有即时缩放与触感，抬手/取消均能复位，analyze 与 test 通过，reduced-motion 下无位移。

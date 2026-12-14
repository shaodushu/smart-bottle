# 设计、动效与设备接入计划索引

- **审计基线 commit**: `27b6c5e`
- **审计日期**: 2026-12-08
- **来源**: `ui-design-library` / `improve-animations` 工作流（Phase 1 侦察 → Phase 2 八类审计 → Phase 3 复核排序 → Phase 4 计划）
- **本轮范围**: 用户选定 finding 1 + 2 + 3（按压反馈、缓动令牌、进度过渡）

## 计划表

| 编号 | 标题 | 严重度 | 状态 | 文件 |
| --- | --- | --- | --- | --- |
| 001 | 为高频可点元素补按压反馈 | HIGH | DONE | `001-press-feedback.md` |
| 002 | 建立动效 token 并统一现有 4 处缓动 | HIGH | DONE | `002-easing-token.md` |
| 003 | 为环形进度与关键数字补变化过渡 | MEDIUM | DONE | `003-progress-transition.md` |
| 004 | 单一 iOS 设计系统与全站交互整改 | HIGH | DONE | `004-ios-design-system.md` |
| 005 | 设备接入与产线烧录标准流程 | HIGH | IN PROGRESS | `005-device-provisioning-standard.md` |

## 执行记录（2026-12-13，004）

- 删除双主题与 96 处 `isMinimal` 分支，只保留 iOS 皮肤；新增字号/间距/圆角/触控令牌。
- 控件全面 Cupertino 化，新增 `AppPageScaffold`、overlay toast、行内表单错误、二次确认与首屏加载/失败态。
- 验证：`flutter analyze` 0 issues；`flutter test` 49 项通过。偏差见 `004-ios-design-system.md`。

## 执行记录（2026-12-09）

- 三份计划全部执行完毕，顺序 002 → 001 → 003。每步机械验证均通过：`flutter analyze` → `No issues found!`；`flutter test` → 42 项全部通过。
- **计划偏差 1**（001）：计划里 `_release(_)` 同时用于 `onTapUp` 与 `onTapCancel`，但 `onTapCancel` 回调无参数，签名不匹配。实际实现拆为 `_up(TapUpDetails _)` 与 `_cancel()` 两个方法，行为不变。
- **计划偏差 2**（001）：`MediaQuery.disableAnimationsOf(context)` 保持计划原样（analyze 通过，API 有效）。
- **计划偏差 3**（003）：计划正文写 300ms，但代码片段误写 `AppMotion.control`（150ms）。实际在 `AppMotion` 增加 `progress = Duration(milliseconds: 300)`，4 处补间统一用它，符合 AUDIT 上限。
- **计划偏差 4**（003）：`StatRing` 中心数字按计划保持即时跳变（只补间弧长），避免数字与弧长不同步。
- 仍待真机 feel-check（计划内已列清单）；机械验证不能替代手感确认。

## 推荐执行顺序

**002 → 001 → 003**

1. **002（先做）**：建立 `AppMotion` token。它是 003 的前置依赖，且改动面最小（4 行替换），先做能让后续计划有统一引用。
2. **001**：接入 `PressScale`。改动面最大（5 个文件、30+ 处点击元素中的 5 类），但都是局部替换，不碰业务逻辑。
3. **003**：补进度过渡。它依赖 002 的 `AppMotion.out`，且涉及首页核心数据展示，放最后便于集中做真机 feel-check。

## 依赖关系

- `003` → `002`（硬依赖：003 直接引用 `AppMotion.out` / `AppMotion.control`，002 未执行时 003 应停止）
- `001` → 无（001 的 160ms 按压反馈是独立常量，按自身计划内联，不依赖 002）
- 三个计划**互不冲突**：001 只加 `PressScale` 包装，002 只改 4 处 `duration/curve`，003 只改 `StatRing` 与首页 3 处数字——文件重叠仅 `app_button.dart`（001 改外层 GestureDetector，002 改内层 AnimatedContainer），按 002→001 顺序执行不会互相覆盖。

## 本轮未采纳的发现（留档，未写计划）

| 原编号 | 发现 | 未采纳原因 |
| --- | --- | --- |
| 4 | `status_banner.dart:39-40` 横幅在 `SizedBox.shrink()` 与 `Column` 间硬切 | 用户本轮只选 1+2+3；横幅出现频率低于进度变化，优先级靠后 |
| 5 | 全局零 reduced-motion 处理 | 已在 001 的 `PressScale` 与 003 的降级检查中局部覆盖；全局基建待后续单独立项 |
| 6 | `app_segmented.dart:22-59` minimal 分支分段控件无动画 | 用户本轮未选；与"极简版无动效"的设计意图可能相符，需先与产品确认再动 |

## 执行与复核约定

- 执行方按单个计划文件操作，**不要**跨计划合并改动。
- 每个计划的「Boundaries」是硬边界；遇到代码漂移（commit 已变）**停止并报告**，不要凭印象改写。
- 执行完一个计划，跑该计划 Verification 里的 mechanical 命令，再做真机 feel-check，通过后才进入下一个。
- 全部执行完可用 `improve-animations reconcile` 复核计划状态、刷新 file:line 引用。

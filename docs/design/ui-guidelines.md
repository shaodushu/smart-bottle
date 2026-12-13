# App UI 规范（iOS 设计系统）

本文件描述 Flutter App 当前唯一的视觉与交互规范。2026-12-13 起，App 只保留一套 iOS 皮肤，不再提供极简版或主题切换。

## 1. 基础原则

1. **一套语言**：控件、图标、弹层、动效全部使用 Cupertino 语义；Material 只作为 `ThemeData` 的承载层。
2. **先系统，后页面**：颜色、字号、间距、圆角、触控尺寸、动效都从 `lib/theme/` 取，不在页面里写魔法值。
3. **可读优先**：数据可以小，但正文不小于 13；浅色底只做背景，小字用深色 ink。
4. **可点即像可点**：可点卡片带 `chevron_forward` 或明确动作文案；图标按钮有 `Semantics` label；命中区不小于 44×44。
5. **一句话说明**：页面脚注只解释“口径”，规则细节进说明弹层或长文页面。

## 2. 颜色（`AppTokens`）

| Token | 值 | 用途 |
| --- | --- | --- |
| `appBg` | `#E5E5EA` | 窗口外底色（宽屏两侧） |
| `screenBg` | `#F2F2F7` | 页面背景 |
| `card` | `#FFFFFF` | 卡片、分组列表 |
| `fg` | `#000000` | 主文字、主图标 |
| `sub` | `#6C6C70` | 次级文字（满足白底可读性） |
| `line` | `#E3E3E8` | 分隔线、边框 |
| `accent` | `#007AFF` | 系统蓝：图标、按钮底、大号链接 |
| `accentText` | `#0062CC` | 小号蓝色文字链接 |
| `accentSoft` | 系统蓝 10% | 选中态底、聚焦图标底 |
| `goodFill` / `goodInk` | `#34C759` / `#1D6B31` | 成功：底 / 小字 |
| `warnFill` / `warnInk` | `#FF9500` / `#8A4B00` | 警告：底 / 小字 |
| `badFill` / `badInk` | `#FF3B30` / `#B3261E` | 错误：底 / 小字 |
| `grayBg` | `#F2F2F7` 系 | 轨道、未选中底 |

规则：

- 状态色拆 `fill` 与 `ink`：浅底配深 ink，禁止浅色文字压浅色底。
- 分隔线只用 `line`，不要用黑色低透明度硬编码。
- 一个页面只允许一个主强调色（系统蓝）。

## 3. 字体（`AppType`）

| Token | 字号/字重 | 用途 |
| --- | --- | --- |
| `largeTitle` | 34 / w700 | 页面大标题（随滚动折叠） |
| `navTitle` | 17 / w600 | 折叠后的导航标题 |
| `title` | 22 / w700 | 区块大标题 |
| `sectionLabel` | 13 / w500 | 分组小标题 |
| `body` | 16 | 正文、输入框 |
| `callout` | 15 | 列表行、按钮 |
| `footnote` | 13 | 说明文字、次级信息 |
| `caption` | 12 | 脚注、chip |
| `metricHero` / `metricXL` / `metricL` / `metricM` | 70 / 38 / 26 / 22 | 数字指标，启用 tabular figures |

规则：

- 数字指标必须等宽（tabular），避免刷新时抖动。
- 新增代码不直接写 `fontSize`：优先用 `TextTheme`，数字指标用 `AppType`；存量页面的内联字号仍在逐步收敛。
- 中文正文 15–16，辅助 13，脚注 12；不要用 9.5–11 的正文。

## 4. 间距、圆角、尺寸（`AppSpace` / `AppRadius` / `AppSize`）

- 间距刻度：4 / 8 / 12 / 16 / 20 / 24 / 32。
- 页面水平内边距 18–20；卡片内边距 16；区块间距 24；列表行最小高度 44。
- 圆角：卡片/分组 16，按钮 14，小控件 10，底部弹层 20，chip 999。
- 触控：`AppSize.minTap = 44`；小图标视觉可为 16–20，但外层命中区必须 44。
- 导航栏 44，Tab 栏 49。

## 5. 组件约定

| 组件 | 规范 |
| --- | --- |
| 页头 | 统一 `AppPageScaffold`：`CupertinoSliverNavigationBar` + 大标题随滚动折叠；push 页自动返回，右侧动作走 `trailing` |
| 底部 Tab | `CupertinoTabBar` + 25 个以内 `CupertinoIcons`；当前项用 filled 变体 |
| 卡片 | `AppCard`：白底、16 圆角、16 内边距、无阴影；整卡可点时必须有 affordance |
| 分组列表 | `AppList` / `AppListRow`：白底分组、1px `line` 分隔、chevron 用 `chevron_forward` |
| 按钮 | `AppButton`：主按钮系统蓝、50 高、14 圆角；次级 `soft`；文字按钮 `ghost` |
| 开关 | `CupertinoSwitch`，外层 44 高命中区，带 `toggled` 语义 |
| 滑杆 | `CupertinoSlider`，数值在右侧以等宽数字显示 |
| 分段 | 胶囊底 + 白底选中块；每段带 `selected` 语义 |
| 输入框 | `CupertinoTextField`；聚焦或有内容时显示常驻 label；错误行内显示，不用 toast |
| 底部弹层 | `showCupertinoModalPopup` + 顶部 grabber + 20 圆角 + 底部安全区 |
| 时间选择 | `CupertinoDatePicker(mode: time, use24hFormat: true)` + 取消/完成 |
| 对话框 | `CupertinoAlertDialog`；破坏性操作（解绑、删除）必须二次确认 |
| 加载 | `CupertinoActivityIndicator`；首屏加载、失败横幅 + 重试 |
| Toast | `showAppToast`：info / success / warning / error 四种图标与底色，2.2 秒自动消失 |
| 空态 | `EmptyState` + `MascotView`；吉祥物是装饰，`ExcludeSemantics` |

## 6. 交互与可访问性

- 所有图标按钮：`Semantics(button: true, label: '动作')`，禁用时 `enabled: false`。
- 装饰图形（mascot、波形、周期条）：`ExcludeSemantics`；图表提供一句话语义摘要。
- 可点区域 ≥ 44×44；列表整行可点时不要再放一个重复按钮。
- 错误：输入错误行内显示并聚焦首个错误字段；网络/服务端错误用 `AuthErrorBox` 或 `StatusBanner`，成功才用 toast。
- 离线：数据保持可读，禁用会写硬件的动作，并标注“截至 X 时间”。
- 动效：统一走 `AppMotion`；`entrance` 400ms、`control` 150ms；打开“减弱动态效果”时禁止位移/缩放补间。
- 破坏性操作：归零、校准、解绑、删除语音一律先 `CupertinoAlertDialog` 确认，且显示当前值/影响。

## 7. 文案

- 状态与动作分离：状态写事实（“下次 15:00”），动作写按钮（“现在抽查”）。
- 不在登录前显示设备离线横幅。
- 不写死与当前数据无关的标签（如“毒舌女声”“较上周 +2 次”）。
- 每屏最多一句吐槽，不评价用户本人。
- 脚注一句话；规则放“说明”弹层。

## 8. 机械检查

```bash
cd /Users/baymax/Code/smart-bottle
/Users/baymax/flutter/flutter/bin/flutter analyze
/Users/baymax/flutter/flutter/bin/flutter test

# 不应再有双主题分支
grep -rn "isMinimal\|AppDesignMode\|START_THEME" lib test

# 不应再有 Material 时间选择器 / AlertDialog / SnackBar
grep -rn "showTimePicker\|showSnackBar" lib
grep -rnE "(^|[^A-Za-z])AlertDialog\(" lib
```

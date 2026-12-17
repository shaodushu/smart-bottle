# App UI 规范（手绘手账风）

本文件描述 Flutter App 当前唯一的视觉与交互规范。2026-12-17 起，App 为单一「手绘 / 手账风」皮肤：纸张底、墨线描边、霞鹜文楷手写感字体、WorkBuddy 生图的手绘图标与吉祥物。不再提供 iOS 系统风或主题切换。

## 1. 基础原则

1. **一套语言**：所有页面、卡片、按钮、弹层都使用同一套纸墨令牌与手绘原语；Cupertino 只作为交互与导航机制的承载层。
2. **先系统，后页面**：颜色、字号、间距、描边、动效从 `lib/theme/` 取，页面不写魔法颜色；需要新表面时复用 `lib/widgets/sketch/`。
3. **可读优先**：数据可以小，但正文不小于 13；主墨/次墨在纸底上 ≥ 4.5:1，大号指标与图标 ≥ 3:1（`test/unit/theme_test.dart` 有机械校验）。
4. **手绘元素有配额**：胶带、便签、荧光笔只用在首页吐槽便签、主卡、空态、引导/登录页；数据表、设置列表、表单保持安静，只有纸底 + 墨线 + 手绘图标。
5. **可点即像可点**：可点卡片带 `chevron` 或明确动作文案；图标按钮有 `Semantics` label；命中区不小于 44×44。

## 2. 颜色（`AppTokens`）

| Token | 值 | 用途 |
| --- | --- | --- |
| `appBg` | `#E8DFC9` | 窗口外底色（宽屏两侧） |
| `screenBg` | `#F7F1E3` | 纸页底色 |
| `card` | `#FFFCF4` | 卡片纸色 |
| `fg` | `#2B2620` | 主墨：主文字、墨线描边 |
| `sub` | `#6B6152` | 次墨：次级文字 |
| `line` | `#D9CEB8` | 铅笔分隔线、轨道 |
| `accent` | `#2F6EA5` | 蜡笔蓝：主按钮底、图标、选中态 |
| `accentInk` | `#FFFFFF` | 蜡笔蓝底上的文字 |
| `accentSoft` | `#EAF2F8` | 强调浅底 |
| `accentText` | `#255A88` | 小号蓝色文字（浅底的深蓝字） |
| `highlight` | `#FFE08A` | 荧光笔黄：只做标题/重点底纹 |
| `tapeWarm` / `tapeSage` / `tapeRose` | `#F2D59B / #D9E4C5 / #F3C9C1` | 和纸胶带 |
| `good` / `goodBg` / `goodInk` | `#4F8A5B / #E4F0DF / #2F5E3A` | 成功：标记 / 底 / 小字 |
| `warn` / `warnBg` / `warnInk` | `#C97B1E / #FCEFD5 / #7A4710` | 警告 |
| `bad` / `badBg` / `badInk` | `#C2453A / #F9E1DC / #8A2A22` | 错误 / 危险 |
| `grayBg` | `#EFE7D6` | 轨道、未选中底、中性印章底 |
| `shadow` | `#2B2620` @ ~16% | 墨线偏移阴影（绘制原语内部使用） |

规则：

- 状态色拆 `fill` / `bg` / `ink`，浅底只配深 ink，禁止浅字压浅底。
- 小号强调文字用 `accentText`，不要用 `accent`。
- 一个页面只允许一个主强调色（蜡笔蓝）；荧光笔黄只做底纹不做正文色。
- 页面/组件里不再出现 `Color(0x...)` 硬编码，全部走 `context.tokens`。

## 3. 字体（`AppFonts` / `AppType`）

| 字体族 | 文件 | 用途 |
| --- | --- | --- |
| `WenKai` | `assets/fonts/LXGWWenKaiLite-Regular.ttf` / `-Medium.ttf`（霞鹜文楷 Lite，OFL-1.1） | 全站中文、正文、标题（Regular 400 / Medium 500） |
| `PatrickHand` | `assets/fonts/PatrickHand-Regular.ttf`（OFL-1.1） | 大号数字指标；经 `HandNumber` 逐位固定槽位渲染 |
| 兜底 | 系统 PingFang SC / Noto Sans CJK SC | 生僻字、用户昵称等缺字 |

| Token | 字号/字重 | 用途 |
| --- | --- | --- |
| `largeTitle` | 32 / w500 | 页面大标题（随滚动折叠） |
| `navTitle` | 17 / w500 | 折叠后的导航标题 |
| `title` | 22 / w500 | 区块大标题 |
| `sectionLabel` | 13 / w500 | 分组小标题 |
| `body` | 16 / 15 | 正文、输入框 |
| `footnote` / `caption` | 13 / 12 | 说明、次级信息 |
| `metricHero/XL/L/M/S` | 70/38/26/22/18 | 数字指标，PatrickHand + 固定宽度数字槽位 |

规则：

- 霞鹜文楷没有粗体：标题只用 Medium（w500）+ 字号 / 荧光笔底纹建立层级，不再写 `FontWeight.w600/w700`。
- 数字刷新不变宽：大号数字用 `HandNumber`（逐位固定槽位），普通数字保持等宽。
- 中文正文 15–16，辅助 13，脚注 12；不要用 9.5–11 的正文。

## 4. 间距、圆角、尺寸、描边（`AppSpace` / `AppRadius` / `AppSize` / `AppTokens`）

- 间距刻度：4 / 8 / 12 / 16 / 20 / 24 / 32。
- 页面水平内边距 18–20；卡片内边距 16；区块间距 24；列表行最小高度 44。
- 圆角：卡片/分组 16，按钮 14，小控件 10，底部弹层 20，chip 8（印章）。
- 描边：`tokens.stroke = 1.6` 常规墨线，`tokens.strokeBold = 2.2` 主按钮/主卡；偏移阴影 `Offset(2.4, 2.4)`（`SketchBox` 内置）。
- 触控：`AppSize.minTap = 44`；小图标视觉可为 16–20，但外层命中区必须 44。
- 导航栏 44，Tab 栏 50 + 安全区。

## 5. 手绘原语（`lib/widgets/sketch/`）

| 原语 | 用途 |
| --- | --- |
| `SketchBox` | 纸卡 / 按钮 / 弹层共用表面：纸色填充 + 确定性抖动墨线（双线描边）+ 右下偏移阴影；`shadow/doubleStroke/radius/seed/padding` 可调 |
| `rough.dart` | 确定性抖动路径：`roughRoundedRectPath`、`wavyLinePath`、`paintSketchBox`；同 seed 不随重建/滚动闪动 |
| `PaperBackground` | 纸纹底：页面用 `assets/paper/paper_tile.png`，卡片/弹层用 `paper_tile_card.png`（256×256 平铺） |
| `WavyDivider` | 手绘波浪分隔线（导航栏下沿、列表行间、Tab 栏上沿） |
| `Highlighter` | 荧光笔底纹（标题、Tab 选中标记） |
| `StickyNote` | 便签纸 + 顶部和纸胶带（首页吐槽、一句话提示） |
| `WashiTape` | 和纸胶带（主卡、相框、便签顶部；每屏最多 1–2 处） |
| `HandNumber` | 固定槽位手写数字 |
| `AppSheetSurface` | 底部弹层纸面：纸纹底 + 墨线顶边 + 手绘 grabber + 安全区 |

抖动 seed 必须显式传常量，禁止用随机数/时间；同尺寸的 `SketchBox` 默认 seed 保持一致。

## 6. 图标（`AppIcon` / `AppIcons`）

- 图标来源：WorkBuddy `ImageGen` 生成的手绘单色墨线贴纸表，`tools/art_gen/postprocess.py` 抠白转透明、切格、统一缩放到 24×24pt 画布。
- 资产：`assets/icons/<name>.png`（1x=24px）、`2.0x/`（48px）、`3.0x/`（72px）。
- 组件：`AppIcon(AppIcons.xxx, size:, color:, semanticLabel:)`，用 `ColorFilter(srcIn)` 染色；**禁止再引入 `CupertinoIcons.*` 或 Material Icons 作为界面图标**。
- 新图标需要重新走 `tools/art_gen`（改 `manifest.json` 的图标表提示词 → `gen.py` → `postprocess.py`），不要手画混合风格。
- 底部 Tab 使用 `AppIcons.home/drop/posture/profile`（空心）与 `*Fill`（实心选中）。

## 7. 组件约定

| 组件 | 规范 |
| --- | --- |
| 页头 | `AppPageScaffold`：纸张底 + `CupertinoSliverNavigationBar`（WenKai 大标题折叠）+ 波浪分隔线 |
| 底部 Tab | `AppShell` 纸底手绘 Tab 栏：手绘图标 + 荧光笔选中标记 + 50 高 + 安全区 + `Semantics(selected)` |
| 卡片 | `AppCard`：`SketchBox` 纸卡（墨线 + 偏移阴影）；`flat` 为无阴影单线 |
| 按钮 | `AppButton`：主按钮蜡笔蓝 + 墨线 + 偏移阴影；`soft` 浅蓝底；`ghost`/`danger` 透明底墨线；高度 50 |
| 印章/徽章 | `AppChip`：浅色底 + 状态墨色描边 + 墨色字，圆角 8 |
| 分组列表 | `AppList` / `AppListRow`：纸卡内波浪分隔线 + `AppIcon` chevron |
| 开关/滑杆/步进 | 保留 Cupertino 行为与语义，统一蜡笔蓝/纸色配色；步进按钮 `SketchBox` |
| 分段 | `AppSegmented`：铅笔底槽 + 选中纸片（`SketchBox`） |
| 输入框 | `CupertinoTextField`；`AuthGroupCard` 聚焦时墨线变蜡笔蓝；错误行内显示 |
| 底部弹层 | `AppSheetSurface` + 20 圆角 + 安全区；时间选择保持 `CupertinoDatePicker` |
| 对话框 | `AppDialog` / `showAppConfirmDialog` / `showAppInputDialog`；破坏性操作（退出、解绑、归零、删除）必须二次确认 |
| 加载 | `CupertinoActivityIndicator`；首屏、失败横幅 + 重试 |
| Toast | `showAppToast`：纸卡 + 印章图标，2.2 秒自动消失 |
| 空态 | `EmptyState` + `MascotView`（默认 `sleepy`）；吉祥物是装饰，`ExcludeSemantics` |

## 8. 吉祥物（`MascotView`）

- 资产：`assets/art/mascot/<mood>.png`，7 个表情：`calm / smug / thirsty / worried / measuring / sleepy / offline`。
- 用法：首页吐槽用 `smug`（离线用 `offline`）；空态 `sleepy`；测量中 `measuring`；登录/引导用 `assets/art/illustrations/hero_*.png`；其他位置默认 `calm`。
- 同一屏不堆叠多个大号吉祥物；装饰图不带语义。

## 9. 交互与可访问性

- 所有图标按钮：`Semantics(button: true, label: '动作')`，禁用时 `enabled: false`。
- 可点区域 ≥ 44×44；列表整行可点时不要再放一个重复按钮。
- 错误：输入错误行内显示并聚焦首个错误字段；网络/服务端错误用 `AuthErrorBox` 或 `StatusBanner`，成功才用 toast。
- 离线：数据保持可读，禁用会写硬件的动作，并标注“截至 X 时间”。
- 动效：统一走 `AppMotion`；打开“减弱动态效果”时禁止位移/缩放补间。
- 破坏性操作：归零、校准、解绑、删除语音、退出登录一律先确认，且显示当前值/影响。

## 10. 文案

- 状态与动作分离：状态写事实（“下次 15:00”），动作写按钮（“现在抽查”）。
- 不写死与当前数据无关的标签；每屏最多一句吐槽，不评价用户本人；脚注一句话。

## 11. 机械检查

```bash
cd /Users/baymax/Code/smart-bottle
/Users/baymax/flutter/flutter/bin/flutter analyze   # 0 issues
/Users/baymax/flutter/flutter/bin/flutter test      # wifi_setup 3 项为基线已知失败

# 不应再出现 CupertinoIcons
grep -rn "CupertinoIcons\." lib

# 页面/组件里不应有硬编码颜色（只允许 tokens/theme 与绘制原语）
grep -rn "Color(0x" lib/screens lib/widgets

# 不应再出现 Material 时间选择器 / AlertDialog / SnackBar / 旧 Alert 对话框
grep -rn "showTimePicker\|showSnackBar" lib
grep -rnE "(^|[^A-Za-z])AlertDialog\(" lib
grep -rn "CupertinoAlertDialog" lib
```

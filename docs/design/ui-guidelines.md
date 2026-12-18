# App UI 规范（科幻手账 V3）

本文件描述 Flutter App 当前唯一的视觉与交互规范。2026-12-18 起，App 为单一「科幻手账」风格（V3，在 V2「精致手账」上叠加“精密笔触”数据层）：保留纸张底（`#F6F1E6`）、墨线单描边（`stroke 1.25 / strokeBold 1.75`）、轻阴影（`shadowAlpha 0.11 / Offset(1.8,1.8)`）、霞鹜文楷手写感字体、`PatrickHand` 手写测量值、WorkBuddy 生图的手绘图标/吉祥物/插画；新增**靛蓝/青色等宽精密标注层**（`techInk/techLine/grid/scan`）与代码绘制的方格纸、HUD 角标、扫描线、示波器折线、刻度环——像工程师的手绘实验笔记。科技元素**只用细线 + 低透明度**，不抢正文、不改手绘图标/吉祥物角色。不再提供 iOS 系统风或主题切换。

## 1. 基础原则

1. **一套语言**：所有页面、卡片、按钮、弹层都使用同一套纸墨令牌与手绘原语；Cupertino 只作为交互与导航机制的承载层。
2. **先系统，后页面**：颜色、字号、间距、描边、动效从 `lib/theme/` 取，页面不写魔法颜色；需要新表面时复用 `lib/widgets/sketch/`。
3. **可读优先**：数据可以小，但正文不小于 13；主墨/次墨在纸底上 ≥ 4.5:1，大号指标与图标 ≥ 3:1（`test/unit/theme_test.dart` 有机械校验）。
4. **手绘元素有配额**：胶带、便签、荧光笔只用在首页吐槽便签、主卡、空态、引导/登录页；数据表、设置列表、表单保持安静，只有纸底 + 墨线 + 手绘图标。
5. **科技元素有配额**（V3）：每屏 `TechHud` 角标 ≤ 2、`ScanLine` ≤ 1、方格纸网格全局只叠 1 层（`PaperBackground.showGrid`，Tab 栏不铺）；等宽 `TechTag`/`techLabel` 只做小标注（`TDS`、`TARGET 8`、`LOAD CELL`、`POSTURE`），不替换正文；设置页/表单保持安静。
5. **可点即像可点**：可点卡片带 `chevron` 或明确动作文案；图标按钮有 `Semantics` label；命中区不小于 44×44。

## 2. 颜色（`AppTokens`）

| Token | 值 | 用途 |
| --- | --- | --- |
| `appBg` | `#E9E2D2` | 窗口外底色（宽屏两侧） |
| `screenBg` | `#F6F1E6` | 纸页底色 |
| `card` | `#FEFDFA` | 卡片纸色 |
| `fg` | `#2A241E` | 主墨：主文字、墨线描边 |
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
| `shadow` | `#2A241E` @ `shadowAlpha 0.11` | 墨线偏移阴影（`Offset(1.8, 1.8)`，绘制原语内部使用） |
| `techInk` | `#1F4E79` | 深靛蓝：等宽读数标签/坐标刻度文字（与 `screenBg`/`card`/`accentSoft` 对比度 ≥ 4.5:1） |
| `techLine` | `#4795B8` | 青线：HUD 角标、刻度、柱顶探针点（对 `card` ≥ 3:1，只做装饰线） |
| `grid` | `#D3DADF` | 方格纸线色（`PaperBackground` 以 α 0.5 叠加，对比度刻意低于 `line`） |
| `scan` | `#6BB7D6` | 扫描线/脉冲环高亮 |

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
| `Menlo`（`AppFonts.tech`） | 系统等宽 | 精密副标注层 `AppType.techLabel`（10px / w500 / 字距 0.5 / tabularFigures，色 `techInk` α 0.72）：坐标刻度、`TechTag`（`TDS`、`TARGET 8`、`LOAD CELL` 等）；只做标注，不替换正文 |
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
- 页面水平内边距 20（`AppPageScaffold.padding`，不再二次折半）；卡片内边距 18（列表卡 16）；区块间距 24；列表行最小高度 44。
- 圆角：卡片/分组 16，按钮 14，小控件 10，底部弹层 20，chip 8（印章）。
- 描边：`tokens.stroke = 1.25` 常规墨线，`tokens.strokeBold = 1.75` 主按钮/主卡；偏移阴影 `Offset(1.8, 1.8)` / 透明度 0.11（`SketchBox` 内置，来自 `AppTokens.shadowOffset/shadowAlpha`）。
- 触控：`AppSize.minTap = 44`；小图标视觉可为 16–20，但外层命中区必须 44。
- 导航栏 44，Tab 栏 52 + 安全区。

## 5. 手绘原语（`lib/widgets/sketch/`）

| 原语 | 用途 |
| --- | --- |
| `SketchBox` | 纸卡 / 按钮 / 弹层共用表面：纸色填充 + 确定性抖动单线墨线（抖动振幅 ×0.55，默认 `doubleStroke: false`）+ 轻偏移阴影；`shadow/doubleStroke/radius/seed/padding/shadowAlpha/shadowOffset` 可调 |
| `rough.dart` | 确定性抖动路径：`roughRoundedRectPath`、`wavyLinePath`、`paintSketchBox`；同 seed 不随重建/滚动闪动 |
| `PaperBackground` | 纸纹底：页面用 `assets/paper/paper_tile.png`，卡片/弹层用 `paper_tile_card.png`（256×256 平铺，`scale 2.4`；纸纹已压缩对比度，亮度跨度约 9） |
| `WavyDivider` | 手绘波浪分隔线（振幅 0.65、波长 20、线宽 0.9，用于导航栏下沿、列表行间、Tab 栏上沿） |
| `Highlighter` | 荧光笔底纹（透明度 0.55；仅标题/重点，不再用于 Tab 选中态） |
| `StickyNote` | 便签纸 + 顶部和纸胶带（44×13，首页吐槽、一句话提示） |
| `WashiTape` | 和纸胶带（默认 46×14、透明度 0.8；主卡、相框、便签顶部；每屏最多 1–2 处） |
| `HandNumber` | 固定槽位手写数字 |
| `AppSheetSurface` | 底部弹层纸面：纸纹底 + 墨线顶边 + 手绘 grabber + 安全区 |

### 5.1 精密笔触原语（`lib/widgets/sketch/blueprint.dart`，V3）

全部 `CustomPaint` 确定性绘制；装饰层统一 `ExcludeSemantics` + `IgnorePointer`；动画在 `MediaQuery.disableAnimations` 为真时静止；测试绑定下 `ScanLine` 不启动循环（避免 `pumpAndSettle` 卡住）。

| 原语 | 用途 |
| --- | --- |
| `BlueprintGridPainter` / `BlueprintGrid` | 8px 细格 + 40px 粗格 + 交点圆点；`PaperBackground` 内置（`alpha 0.5`，`showGrid: false` 可关；Tab 栏关闭） |
| `TechHud` | 四角直角折线 + 顶部中点刻度，`inset` 负值向外扩、正值向内收（painter 内平移，不用 Padding）；`pulse` 预留呼吸 |
| `ScanLine` | 青线渐变扫描：`vertical: true` 上下往返（测量中卡片、登录插画、认领页），`vertical: false` 横向（配网搜索中、测量进度条）；减弱动态时静止 |
| `TechDivider` | 笔直细线 + 两端小方块 + 中点十字：数据卡片内替代 `WavyDivider`（喝水/坐姿 mini stat、空态底部、提醒分段下方、语音来源下方） |
| `OscilloscopeChart` | 示波器折线：坐标网格（每 200ppm 横线、最多 6 条竖线）+ 阈值带/虚线 + 等宽刻度字 + 采样点 + 末点脉冲环；尺寸 < 120 宽或 < 48 高自动简化（首页 64×44 小图只画数据线 + 末点） |
| `TechRing` | 刻度环：24 个外圈刻度 + 轨道 + 发光进度弧（`scan` 外辉光 + 蜡笔蓝实线 + 端点高光）+ 中心数值；`StatRing` 委托给它（`showLabel: false` → `hideLabel: true`） |
| `SignalBars` | 设备信号 4 段竖条（强/中/弱 → 青线；离线全灰） |
| `TechTag` | 等宽读数小标签（`techLabel` 样式） |

### 5.2 图表升级

- `Sparkline` 详细模式（水质页主卡）：网格线 + 等宽阈值字（`tick` 色）+ 逐点采样圆点 + 末点脉冲环；`shouldRepaint` 比较 `grid/tick/pulse`。
- `WeekBars`：柱顶探针圆点（`scan` / `techLine`，叠在柱顶中间不占高度）、柱体细描边 `techLine` α 0.55、radius 5、高 100（柱高 8 + 38）。
- `Waveform`：底部/中部 `techLine` 细基线（active 0.35 α，否则 0.18）。
- `StatusBanner`：顶部 `scan` 细边（0.8 宽，α 0.45）。
- `WaterMeasureCard`：测量中吉祥物外包 `TechHud`，进度条叠横向 `ScanLine`。

抖动 seed 必须显式传常量，禁止用随机数/时间；同尺寸的 `SketchBox` 默认 seed 保持一致。

## 6. 图标（`AppIcon` / `AppIcons`）

- 图标来源：WorkBuddy `ImageGen` 生成的手绘单色墨线贴纸表，`tools/art_gen/postprocess.py` 抠白转透明、切格、统一缩放到 24×24pt 画布。
- 资产：`assets/icons/<name>.png`（1x=24px）、`2.0x/`（48px）、`3.0x/`（72px）。
- 组件：`AppIcon(AppIcons.xxx, size:, color:, semanticLabel:)`，用 `ColorFilter(srcIn)` 染色；**禁止再引入 `CupertinoIcons.*` 或 Material Icons 作为界面图标**。
- 新图标需要重新走 `tools/art_gen`（改 `manifest.json` 的图标表提示词 → `gen.py` → `postprocess.py`），不要手画混合风格。
- 底部 Tab 使用 `AppIcons.home/drop/posture/profile`（空心）与 `*Fill`（实心选中）。

### 首页结构（V3）

- 顶部：问候大标题 → 一行「日期 + 在线状态环点（12 外环 + 5 内点）+ 在线/离线」；主卡「今日喝水」外包 `TechHud(inset: 5, arm: 9)`，标题旁 `TechTag('TARGET 8')`，左侧大号手写数字 + 右侧 68pt `TechRing`（刻度环 + 百分比），胶带只保留主卡左上 1 处。
- 中部：吐槽便签（吉祥物 54 + 便签 + 2 个 40 高文字链接）。
- 信息卡：水质 / 坐姿各自「标题 + `TechTag('TDS'/'POSTURE')` + 状态 chip + 数值 + 右侧迷你图（水质 `Sparkline` 简化模式，坐姿 7 点柱）+ 一行 `_CommentLine` 小字」。
- 底部：主按钮「测一次水质」+ 两行小字脚注（提醒 / 设备）。一屏仍放下 3 卡 + 主按钮。

### 其他页结构（V3）

| 页面 | 科技手账元素 |
| --- | --- |
| 喝水记录 | 统计卡 `TechHud` + `TechRing`；`WeekBars` 探针点；两张 mini stat 尾部 `TechDivider`；空态 `EmptyState(illustration: hero_water)` |
| 水质 | 主卡 `TechHud` + `TechTag('TDS · LAB')` + 详细示波图；空态 `hero_water`；测量中 `ScanLine` |
| 坐姿记录 | 统计卡 `TechHud` + 三栏竖线分隔；空态 `hero_posture`；规则/提示明白 |
| 提醒 | 分段下方 `TechDivider`；其余保持安静 |
| 新建语音 | 来源分段下方 `TechDivider`；录音空闲态麦克风外 `TechHud` |
| 设备 | 状态卡 `TechHud` + `SignalBars` + `LOAD CELL` 标签 + 76×76 `hero_device` 裁剪；离线用 `SignalBars` 全灰 |
| 我的 | 安静（只有纸底方格 + 卡片） |
| 登录 | `AuthAppMark`：`hero_login` 16:9 融合插画 + `TechHud` + `ScanLine` + 1 处胶带 |
| 添加设备 | 顶部 16:9 `hero_onboarding` 插图卡（`SketchBox` + `TechHud`），表单保持安静 |
| 配网/认领 | 搜索中卡片底部横向 `ScanLine`；认领说明外包 `TechHud(pulse)` |

## 7. 组件约定

| 组件 | 规范 |
| --- | --- |
| 页头 | `AppPageScaffold`：纸张底 + `CupertinoSliverNavigationBar`（WenKai 大标题折叠）+ 波浪分隔线 |
| 底部 Tab | `AppShell` 纸底手绘 Tab 栏：手绘图标 23 + 选中态 14×3 圆点指示条（替代荧光笔底纹）+ 52 高 + 安全区 + `Semantics(selected)` |
| 卡片 | `AppCard`：`SketchBox` 纸卡（单线墨线 + 轻偏移阴影）；`flat` 为无阴影单线 |
| 按钮 | `AppButton`：主按钮蜡笔蓝 + 细墨线（`strokeBold`，无双线）+ 轻偏移阴影；`soft` 浅蓝底；`ghost`/`danger` 透明底细墨线；高度 48 |
| 印章/徽章 | `AppChip`：浅色底 + 状态墨色细描边（1.0）+ 墨色字，圆角 8 |
| 分组列表 | `AppList` / `AppListRow`：纸卡内波浪分隔线 + `AppIcon` chevron |
| 开关/滑杆/步进 | 保留 Cupertino 行为与语义，统一蜡笔蓝/纸色配色；步进按钮 `SketchBox` |
| 分段 | `AppSegmented`：铅笔底槽 + 选中纸片（细线 1.0 + 轻阴影）；`VoiceSourceSelector` 为胶囊分段（图标 + 文字，高 40） |
| 输入框 | `CupertinoTextField`；`AuthGroupCard` 聚焦时墨线变蜡笔蓝；错误行内显示 |
| 底部弹层 | `AppSheetSurface` + 20 圆角 + 安全区；时间选择保持 `CupertinoDatePicker` |
| 对话框 | `AppDialog` / `showAppConfirmDialog` / `showAppInputDialog`（描边 1.35 单线）；破坏性操作（退出、解绑、归零、删除）必须二次确认 |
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

# 手账风素材风格规范（tools/art_gen）

所有素材通过 WorkBuddy 的 `ImageGen` 能力生成（全局 `codebuddy` CLI headless，模型 `hunyuan-image-alpha`，每张约 5–10 积分）。本文件是提示词的统一风格锚点；`manifest.json` 里的每条提示词末尾都会自动拼接「统一风格要求」。

## 视觉基调

对应 App 设计令牌（`lib/theme/app_tokens.dart`）：

- 纸张：页面底 `#F7F1E3`、卡片 `#FFFCF4`、窗口外 `#E8DFC9`
- 墨色：主墨 `#2B2620`、次墨 `#6B6152`、铅笔线 `#D9CEB8`
- 强调：蜡笔蓝 `#2F6EA5`、荧光笔黄 `#FFE08A`、和纸胶带 `#F2D59B / #D9E4C5 / #F3C9C1`
- 状态：good `#4F8A5B`、warn `#C97B1E`、bad `#C2453A`

## 笔触

- 深棕色墨线，圆头圆角，粗细略有变化，轻微手抖但干净利落；允许少量描边出头与双线。
- 彩铅/淡水彩平涂，颜色克制，不上渐变阴影，不做 3D、写实或厚涂。
- 主体居中、留白充足；不要文字、水印、数字、编号、标签、边框装饰。

## 科幻手账锚点（`tech_style_anchor`，V3 英雄插画）

- 手绘底（纸色、深棕墨线、彩铅）之上叠**靛蓝 `#1F4E79` / 青 `#4795B8` 的等宽精密线**：细方格纸、HUD 角标、横向扫描线、示波器波形、刻度尺、电路走线。
- 线细、颜色淡，像工程师在实验本上手绘的草图；主体（杯子吉祥物/探头/秤盘/相机/麦克风）仍是手绘角色，不被科技元素盖住。
- 不做 3D 渲染、霓虹发光、赛博朋克、写实厚涂；不要文字/数字/水印；纸底保持暖白 `#F6F1E6`。

## 抠图素材（图标、吉祥物）

- **纯白背景 `#FFFFFF`、无纸张纹理**，方便后处理按亮度抠白转透明。
- 单色墨线图标：线条内部不填色、不铺白底阴影，保证 `AppIcon` 用 `ColorFilter(srcIn)` 统一着色。
- 选中态 Tab 图标是实心剪影（单色填充），同样纯白底。
- 主体不接触图片边缘；右下角平台水印由 `postprocess.py` 自动裁掉/背景补丁。

## 交付与后处理

- 原始生成图：`tools/art_gen/out/<id>.png`（1024×1024）；CLI 原始落盘在 `out/generated-images/`。
- 处理产物：
  - 图标：`assets/icons/<name>.png` + `2.0x/`、`3.0x/`（逻辑 24×24pt，1x/2x/3x 分别 24/48/72px，留 2px 边距）
  - 吉祥物：`assets/art/mascot/<mood>.png`（3x，约 180–220px 高，透明底）
  - 插画：`assets/art/illustrations/<name>.png`（`hero_login/onboarding/water/posture/device/voice`，科幻手账锚点）
  - App 图标母图：`tools/art_gen/out/app_icon.png` → `tools/app_icon/generate_icon.py --apply`
- 积分消耗记录在 `tools/art_gen/README.md`。

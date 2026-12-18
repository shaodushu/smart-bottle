# 手账风素材生产（WorkBuddy ImageGen）

App 的手绘图标、吉祥物、插画、App 图标母图都来自 WorkBuddy 的 `ImageGen` 生图能力；描边、纸纹、图表等由 Flutter/PIL 代码生成，不生图。

## 1. 生图通道（2026-12-17 实测）

- **可用命令**：全局 `codebuddy` CLI（`@tencent-ai/codebuddy-code` 2.179.2）headless 模式 + 模型 `hunyuan-image-alpha`：

  ```bash
  codebuddy -p -y "<完整提示词>" \
    --allowedTools ImageGen --text-to-image-model hunyuan-image-alpha \
    --output-format text --max-turns 6
  ```

  - 生成图默认落盘到当前目录 `generated-images/<slug>_<timestamp>.png`，1536×1024 或 1024×1024。
  - 每张约 5–10 积分（CLI 文本输出不一定回报精确数字）。
  - 失败不发图不计费。`-y` 预授权工具调用；不加会被非交互权限拦截。
- **备选通道**：WorkBuddy 自带 CLI（`/Applications/WorkBuddy.app/.../cli/dist/codebuddy-lite-wb.mjs` 2.185.0）直接调用需要 `/login` 登录态，当前未走通；全局 CLI 对话模型走本机 `cbs-proxy`（`http://localhost:34567`，`~/.codebuddy/models.json`），脚本运行前先确认代理已起：

  ```bash
  pgrep -f cbs-proxy >/dev/null || (nohup node ~/.codebuddy/cbs-proxy.js > /tmp/cbs-proxy.log 2>&1 &)
  ```
- **手工回退**：若 CLI 不可用，把 `prompts.md` 里的提示词复制到 WorkBuddy App 里逐张生成，输出保存为 `tools/art_gen/out/<id>.png`，再跑 `postprocess.py`。

## 2. 目录

```
tools/art_gen/
  style_spec.md     风格锚点、配色、抠图/交付规范
  manifest.json     素材清单：id、输出名、提示词（图标表用 icon_style_anchor，科幻英雄插画用 tech_style_anchor）
  prompts.md        由 gen.py 从 manifest 导出的可读提示词
  gen.py            调用 codebuddy CLI 批量生成 → out/<id>.png
  postprocess.py    抠白/切格/透明/缩放/去水印/纸纹/App 图标合成
  out/              原图、日志、预览（generated-images/ 为 CLI 原始落盘）
assets/
  icons/            47 个手绘图标（1x/2x/3x）
  art/mascot/       7 个吉祥物表情（透明 PNG）
  art/illustrations/6 张科幻手账英雄插画（登录/引导/水质/坐姿/设备/语音，已去平台水印）
  paper/            两张 256×256 可平铺纸纹
```

## 3. 流程

```bash
# 在仓库根目录
python3 tools/art_gen/gen.py --dry-run                 # 预览提示词
python3 tools/art_gen/gen.py --only icons_1_nav        # 生成指定素材（已有输出自动跳过）
python3 tools/art_gen/gen.py --only mascot_sheet --force
python3 tools/art_gen/postprocess.py --preview         # 产出 assets/ 与预览拼图
python3 tools/app_icon/generate_icon.py --apply        # 写入 iOS/Android 图标
```

- 单张超时默认 360 秒；CLI 偶发 `Max turns (N) exceeded`（图已生成也算成功，脚本以新文件落盘为准）。
- 图标表固定 4 列 × 2 行、纯白底、严格单色墨线；**图标提示词不带彩铅风格段落**（manifest 用 `icon_style_anchor`），否则模型会追问配色并拒绝生成。
- 吉祥物 6 个表情在 `mascot_sheet.png` 一张表里出齐，保证同一角色；`offline` 由 `calm` 去色派生。
- 平台会在右下角加「AI生成 WORKBUDDY」水印：抠图素材去白后水印随背景消失；插画用 `postprocess.py` 的左侧同尺寸纸纹补丁羽化覆盖。

## 4. 本轮素材与积分记录

- 2026-12-16~17 调用记录（每次一张，失败不计费）：
  - 通道探测 3 次（1 成功 + 2 参数/路由失败）；
  - 校准：`mascot_sheet`、`icons_1_nav`（首版废弃重出）；
  - 批量：`icons_1_nav`、`icons_2_state`、`icons_3_comm`、`icons_4_media`、`icons_5_tools`（2 次，首次模型追问）、`icons_6_tabs`（2 次，首版人像错位）、`hero_login`、`hero_onboarding`、`app_icon`；`hero_onboarding` 与图标表共 13 张成品原图。
  - 估算消耗：约 100–150 积分（按每张 5–10 积分）。
- 图标表来源：
  - `icons_1_nav..icons_5_tools` 来自 `out/icons_*.png`；
  - `home / home_fill / drop / drop_fill` 来自首版 Tab 表（`out/generated-images/A_minimalist_hand_drawn_UI_ico_2026-12-16T16-12-54.png` 第一行）；
  - `posture / posture_fill / profile / profile_fill` 来自重出的 `out/icons_6_tabs.png` 第二行。

### 2026-12-18 科幻手账（V3）英雄插画重出/补图

- 新增 `tech_style_anchor` 风格锚点（手绘墨线 + 靛蓝/青精密线、方格纸、HUD、扫描线、示波、电路；不做 3D/霓虹/赛博；不要文字），`manifest.json` 的 6 张 hero 都带 `"style": "tech_style_anchor"`，`gen.py` 支持 item 级 `style` 选择锚点，`prompts.md` 已重导出。
- 先出 1 张 `hero_login` 校准——画风由纯手绘偏向了更干净的“数字纸感”，与代码层 HUD/网格融合后用户确认继续，随后批量其余 5 张。
- 成品原图（1024×1024，已用 `postprocess.py` 的 `patch_watermark` 去掉右下角平台水印，逐张检查角落）：`out/hero_login.png`、`out/hero_onboarding.png`、`out/hero_water.png`、`out/hero_posture.png`、`out/hero_device.png`、`out/hero_voice.png`（直接来自 `/tmp/generated-images` 的 CLI 落盘，未经 `gen.py` 重出）。
- 旧版手绘 `hero_login`/`hero_onboarding` 原图备份在 `/tmp/hero_backup/`；本轮未重出图标与吉祥物。
- 产物：`assets/art/illustrations/hero_{login,onboarding,water,posture,device,voice}.png`（`postprocess.py` 的 `ILLUSTRATIONS` 已含 6 张）。
- 估算消耗：6 张 × 约 5–10 积分 ≈ 30–60 积分（预算 ≤ 8 张）。

## 5. 重新生成时的注意

- `postprocess.py` 里的 `TABS_V1` 指向首版 Tab 原图文件名；若清空 `out/generated-images/`，需重新生成并更新该路径或重出高质量 Tab 表。
- 修改配色/字体/图标后同步更新 `docs/design/ui-guidelines.md` 与 `README.md` 截图。

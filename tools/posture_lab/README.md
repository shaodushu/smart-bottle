# Posture Lab · 坐姿摄像头算法验证

硬件（桌面基座/立板摄像头）还没回来时，用 **Mac 内置摄像头 + MediaPipe** 先验证坐姿算法：
- MediaPipe 能否稳定输出 33 个关键点；
- 躯干角、颈角、头下垂、肩线倾角等特征是否有区分度；
- 5 帧多数票、可信度过滤、标注、CSV、统计链路是否跑通；
- 10 人测试和 4–6 小时 soak 的数据口径。

> 这是独立验证工具，不是 Flutter App 的一部分。它不改 `lib/`、不接服务器、不上传数据。
> 默认只记录关键点/角度/标签；不保存图像或视频，除非显式加 `--record-video` / `--save-error-frames`。

## 快速开始

```bash
cd /Users/baymax/Code/smart-bottle/tools/posture_lab
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip
python -m pip install -r requirements.txt
bash download_model.sh

# 浏览器 Demo 需要本地 MediaPipe JS/WASM（约 30MB，gitignore）
bash download_web_vendor.sh

# 单元测试（不需要摄像头）
python -m pytest -q

# 冒烟：打开摄像头窗口，按窗口提示操作
python posture_lab.py --subject S01 --distance 60 --lighting office
```

首次真正取流时，macOS 会弹「终端/IDE 想访问摄像头」：
- 允许：系统设置 → 隐私与安全性 → 摄像头；
- 拒绝会导致 `camera not available`；
- SSH/无头会话通常无法访问 AVFoundation 摄像头，需本地 GUI 会话。

如果只想验证「摄像头 + 推理 + 落盘」而不看窗口：

```bash
# 前 5 秒坐直让工具采集基线，之后继续记录
python posture_lab.py --subject S01 --no-window --max-seconds 12 \
  --auto-calibrate-seconds 5
```

> 没有校准的绝对阈值在笔记本机位上通常不可用：屏幕顶部摄像头会俯视，
> 肩线/躯干角被机位放大，容易把正常坐姿判成含胸。正式测试一定要先做本人坐直校准，
> 或使用 `--auto-calibrate-seconds` 并在提示时坐直。

## 窗口按键

| 键 | 作用 |
| --- | --- |
| `r` | 开始一轮：抓 5 帧、间隔 2 秒 |
| `u` / `s` / `n` | 给当前轮 / 当前片段打 GT：坐直 / 含胸 / 无人 |
| `c` | 坐直校准：采集 5 秒坐直基线 |
| `x` | 清除校准 |
| `l` | 开关逐帧 CSV 记录（soak 时用） |
| `q` | 退出并落盘 |

- macOS 上先点一下 OpenCV 窗口再按键；否则 `cv2.waitKey` 收不到。
- 单人可以先按 `r`，自然坐 8 秒（5 帧），抓完再按 `u/s/n` 标注。
- 10 人正式测试建议由第二个人按键标注，避免受试者按键改变姿势。
- 校准：受试者坐直 10 秒，按 `c`；工具取 5 秒内有效帧的中位数作为本人基线。之后分类优先用「相对基线的变化」，同时保留绝对阈值结果（CSV 的 `state_abs` / `state_cal`）。

## 浏览器 Demo（Safari）

```bash
cd /Users/baymax/Code/smart-bottle/tools/posture_lab
python3 -m http.server 8765 --bind 127.0.0.1
# 另开一个终端
open -a Safari "http://127.0.0.1:8765/posture_demo.html"
```

- 首次使用前运行 `bash download_web_vendor.sh`，把 MediaPipe JS/WASM 下载到 `web_vendor/`；页面同源加载，不依赖第三方 CDN。
- 摄像头权限：Safari 弹窗点允许；若没弹窗，Safari → 设置 → 网站 → 摄像头里允许 `127.0.0.1`。
- 页面先点「坐直校准」，再「抓一轮」，抓完点「坐直/含胸/无人」标注。
- 页面默认只做端侧推理、不保存图像、不上传。

## 固件推理 HTTP 服务（posture_service.py）

真板 S3 没有端侧姿态模型：固件收到 MQTT `posture_check` 后抓一帧 JPEG，POST 给 Mac 上的这个轻量服务，再把结果回 `command/result`。它复用本目录的 MediaPipe 模型/特征/分类器（无校准基线，和 `posture_lab.py` 一样先做镜像翻转）：

```bash
tools/posture_lab/.venv/bin/python tools/posture_lab/posture_service.py --port 8090
# 可选：--host 0.0.0.0（默认）、--config config.json、--model models/pose_landmarker_lite.task
```

- `GET /healthz` → `{"ok": true, "service": "posture-infer"}`
- `POST /infer`，body 为原始 `image/jpeg`（≤2 MB）→ `{result, score, confidence, low_confidence, brightness, person_present}`；`result` 为 `upright/slouch/none`。
- 固件按 `prov/api_base` 的主机名拼 `:8090/infer`（NVS `prov/posture_url` 可覆盖）；Mac 防火墙需允许局域网入站 8090。
- 服务未启动时固件会回 `posture_inference_unavailable`，App 抽查超时。
- 日志每帧一行 `[posture-service] infer result=... score=... conf=... bytes=...`。

## 数据目录

```text
data/
├── meta/<session>.json       # 场次元数据、参数、模型哈希、起止时间
├── frames/<session>.csv      # 逐帧/轮内帧：pred、score、confidence、特征、GT、推理耗时
├── rounds/<session>.csv      # 每轮：5 帧统计、多数票、GT、alert、连续计数
├── events/<session>.jsonl    # round_start/round_captured/round_labeled/alert/calibration...
├── logs/<session>.log        # 运行日志
├── videos/<session>.mp4      # 仅 --record-video
└── error_frames/<session>/   # 仅 --save-error-frames，误判轮次的 5 张图
```

- CSV 使用 `utf-8-sig`，Excel 可直接打开；状态码为英文 `upright/slouch/none`。
- 默认匿名 `subject_id`（如 `S01`），不写姓名。
- `meta` 记录距离、光照、眼镜、衣着、摄像头实际分辨率/FPS、MediaPipe/模型版本。
- 默认不保存图像；如启用 `--record-video` / `--save-error-frames`，数据只在本机，标注后删除。

## 评估

```bash
python evaluate.py                       # 评估 data/ 下全部 session
python evaluate.py data/meta/20261206-101500.json
python evaluate.py 20261206-101500
```

输出在 `data/reports/<session>/`：
- `report.md`：准确率、混淆矩阵、每类指标、含胸二分类、误报/小时、阈值扫描、按人拆分。
- `confusion_matrix.csv`
- `threshold_sweep.csv`
- `per_subject.csv`
- `per_slice.csv`

主指标：
- 轮级 3×3 混淆矩阵（坐直/含胸/无人）；
- overall accuracy + Wilson 95% CI；
- 含胸 recall/precision/F1；
- 无人误判率；
- 提醒级误报/小时 + Poisson 95% CI；
- 分数阈值扫描（balanced accuracy 最优阈值）。

## 验证协议

### A. 冒烟（1 人，约 30 分钟）
- 摄像头权限、实际分辨率/FPS、33 点稳定性；
- `r` 抓 5 帧、`u/s/n` 标注、CSV 落盘、`evaluate.py` 可读；
- 无人/暗光/侧身/背景有人不崩。

### B. 预实验（2–3 人 × 10 分钟）
- 每人先坐直校准；
- 采集坐直/含胸/无人，调特征权重/阈值；
- 预实验的人不进最终统计，或明确标为 calibration set。

### C. 正式 10 人（每人 10 分钟）
- 同一桌子/椅子/摄像头位置/光照；记录距离、高度、俯角、lux；
- 平衡脚本：约 4 分钟坐直、4 分钟含胸（看手机/前倾/圆肩）、2 分钟无人；
- 第二个人标注；至少 2 人双标注算 Cohen's kappa；
- 通过线建议：overall accuracy ≥85%，含胸 recall ≥80%，无人误判率 <5%；报告 95% CI；
- 按人、距离、光照、眼镜、衣着拆分。

### D. 误报 soak（至少 4 小时，建议 6 小时）
- 2–3 名受试者正常办公，不刻意摆姿势；
- 按产品逻辑跑 5 帧/2 秒、30 分钟一轮（或等比例压缩并标注）；
- 统计「提醒事件/小时」，不是单帧误判；
- 10×10 分钟只有 1.67 小时，0 次误报时 95% 上限仍约 2.2 次/小时；4 小时约 0.92，6 小时约 0.61。要证明 ≤1 次/小时，至少 4–6 小时。

### E. 机位限制

内置摄像头结论只能写「笔记本视角可行」。产品立板摄像头约：
- 高度 200 mm（可调 150–235）；
- 距离 40–60 cm；
- 俯角 0–10°；
- 立板后倾 12°；
- OV2640 + MJPEG，低光和压缩比笔记本摄像头差。

产品 Go/No-Go 至少要用 USB 摄像头按产品几何复测，最终以基座摄像头实测为准。

## 特征与分类

关键点：鼻 0、耳 7/8、肩 11/12、髋 23/24。

每帧记录：
- `torso_deg`：肩中点相对髋中点的竖直角；髋不可见为空。
- `neck_deg`：耳中点相对肩中点的竖直角。
- `head_drop_ratio`：`(肩中点.y − 鼻.y) / 肩宽`。
- `shoulder_tilt_deg`：左右肩线倾角。
- `face_width_ratio`：两耳距离 / 肩宽。
- `nose_z_rel`：鼻 z − 肩中点 z（辅助）。
- `vis_min`：肩/脸关键点 visibility 的最小值，作为「人物在场」代理。
- `hip_vis`：髋部 visibility；髋不可见时 `torso_deg` 为空，分类回退到头/颈/肩特征。
- `brightness`：灰度均值；暗光当无人（默认 <40）。
- `shoulder_width_px`：两肩像素距离。

分类：
- 校准后优先用相对基线的变化：躯干 +8°、颈 +10°、头下垂 −0.08、肩线 +5°，命中 2 项以上判含胸。
- 同时保留绝对阈值：score ≥70 判坐直。
- 5 帧中 ≥3 帧有人 → 多数票高可信；1–2 帧有人 → 多数票低可信；0 帧 → 无人不记录。
- 连续含胸：slouch 累加、upright 清零、none 不增不清；连续 2 轮触发 alert。
- 记录与提醒分开：有人就写记录；只有连续含胸才 alert。

## 限制

- **不是医疗/临床评估**：只做筛查/提醒，不承诺保护脊椎。
- 2D 正面视角对「头前倾」不敏感，`neck_deg`/`head_drop_ratio` 只是代理；不要宣称单一名为“前倾角”很准。
- 髋部常被桌子挡住，`torso_deg` 可能为空；分类会回退到头/颈/肩特征。
- `vis_min` 是 landmark visibility，不是校准概率；不要当真实置信度。
- 高低肩不是产品指标，只作调试特征。
- 受试者知道自己被测试时会坐得更直；正式测试由第二人标注或录像后复盘。
- 10 人是便利样本，轮次之间不独立；按人拆分并报告范围。
- 默认不保存图像；如保存，需知情同意、本地保存、标注后删除。

## 故障排查

- `camera not available`：检查系统设置 → 隐私与安全性 → 摄像头；确认在本地 GUI 会话运行。
- 页面一直停在「初始化中…」/「模型加载中」：先运行 `bash download_web_vendor.sh`，确认 `web_vendor/vision_bundle.mjs` 和 `web_vendor/wasm/*.wasm` 存在，然后在 Safari 刷新。
- `module 'mediapipe' has no attribute 'solutions'`：本工具用 MediaPipe 1.3.0 Tasks API，不要照 `mp.solutions.pose` 旧教程改。
- `opencv` 冲突：只装 `opencv-contrib-python`，不要装 `opencv-python` 或 headless 版。
- `cv2.imshow` 报 Cocoa 主线程错误：不要放在 Jupyter/后台线程，直接用脚本在终端跑。
- 模型下载失败：重新执行 `bash download_model.sh`，检查 SHA256。
- 窗口按键无效：先点一下 OpenCV 窗口。
- 想用经典 `mp.solutions.pose`：另建 venv，锁 `mediapipe==0.10.21`、`numpy<2`、`model_complexity=1`（模型内置），不要和本 venv 混用。

## 下一步

1. 跑 1 人冒烟，确认摄像头/关键点/CSV/评估。
2. 跑 2–3 人预实验，调阈值。
3. 按时间安排 10 人正式测试 + 4–6 小时 soak。
4. 输出「笔记本视角是否可行 + 失败场景 + 是否需要产品机位复测」。
5. 算法通过后，再把同一套特征/分数公式移植到 Flutter/Dart；Android ML Kit 验证工程另开一轮，不混进主 App。

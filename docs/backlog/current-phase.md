# 智能饮水瓶 · 当前期功能 Backlog

> 版本 v1.1 · 2026-12-21 · 共 19 项待办

> 用途：给固件、算法、后端、App、管理端和产品对齐范围、优先级与验收口径。

## 1. 范围

### 本期做（IN）

- 真机固件闭环：BLE 配网、传感器采样与标定、喝水判定、设备事件与命令、提醒播放。
- 核心体验：坐姿拍照与推理判定（当前为 Mac 局域网推理服务）、语音四来源、App 离线历史、空杯归零/砝码校准。
- 完善项：真实 OTA、安全加固、管理端业务看板、完整验收材料。
- **账号体系**：邮箱验证码免密登录，未注册自动建号并随机分配昵称/头像；无注册、找回密码、改密入口。管理端用户列表；用户↔设备绑定（新流程邮件认领码，旧设备保留绑定码兜底）与每用户独立 MQTT 凭证，数据与实时 topic 按账号隔离；共享 `APP_API_TOKEN` 与 MQTT `app` 账号已下线；设备侧每设备 MQTT 一机一密。详见 [accounts.md](../device-management/accounts.md)、[provisioning.md](../device-management/provisioning.md)。
- 保持 Demo 口径：App 薄客户端；喝水判定在设备、坐姿判定在服务端（当前 Mac 局域网推理服务）；业务数据过服务器，App 不订阅设备 topic。

### 本期不做（OUT）

- Android 真机验证
- 正式签名与上架（Android/iOS 商店发布）
- 多人 / 家庭共享设备
- 多设备管理
- 消息推送
- 摄像头实时预览
- 语音唤醒
- 数据库与运维（Postgres、迁移、备份、监控、告警）
- CI/CD

不做项不进入排期；如要做需单独立项并重新评估依赖。

## 2. 已完成的联调基线

以下能力已可用于演示和后续开发，不在 Backlog 中重复计数。

- 虚拟硬件：双模型 MQTT 在线/心跳/模拟 OTA，喝水/坐姿/水质/提醒事件（Wokwi / sb-sim，仅回归用）。
- 后端：app API、业务表、提醒调度、命令代理、app state 发布；每设备/每用户 MQTT dynsec 凭证；设备接入任务（工位配对/整片烧录/激活）；邮箱验证码（登录、认领、管理员）。
- 管理端：设备/固件/OTA/事件/审计/用户/设备接入/验证码记录临时页，设备详情今日业务数据；邮箱验证码登录与多管理员（`ADMIN_EMAILS`、`add-admin`）。
- App：真实模式 REST + MQTT、邮箱验证码登录（自动建号）、邮件认领码绑定（旧绑定码兜底）、BLE 配网、喝水/水质/坐姿/提醒页、坐姿截图回看、空杯归零/砝码校准、语音内置/文字/录音（试听、上传、改名）。
- 真机固件（`smart-bottle-s3` 1.0.5）：NVS 一机一密直连 MQTT；`hello/status/heartbeat/LWT` 带重量与 TDS；秤上喝水判定（`drank`/`refill`）；命令 `posture_check`/`measure_water`/`tare_weight`/`calibrate_weight`；提醒 WAV 播放与兜底音、回执。
- 部署：本机 lab 与腾讯云 8080；本机/云端 App 数据 E2E 均通过；真机 Android 接入闭环（烧录→激活→BLE 配网→邮件认领→绑定）2026-12-15 实测。
- 文档：MQTT 契约、App API、账号体系、接入流程、管理端 API、安全边界、验收清单、待验证 TODO。

## 3. 里程碑

> 按 2026-12-21 代码核对：固件 `smart-bottle-s3` 1.0.5，App 0.5.0+4。目标/退出条件按当前实现口径改写；每项下列出已实测与缺口。

| 里程碑 | 优先级 | 状态 | 目标（按当前实现口径） | 退出条件（剩余） |
| --- | --- | --- | --- | --- |
| M1 真机基础闭环 | P0 | 进行中 | 手机 BLE 配网成功；真机直连 MQTT，心跳带重量与 TDS 两路；秤上喝水判定、测水质、提醒、设置（静音/音量）从真机到 App | 真机连续 10 次喝水 ≥9 次判对；重量/TDS 实测与标定记录归档 |
| M2 核心体验 | P1 | 进行中 | 坐姿单帧拍照上传与服务端判定（当前为 Mac 局域网推理服务）；语音内置/录音链路与下发播放；空杯归零/砝码校准 | 6 轮坐姿抽查可区分有人/无人/坐直/含胸（真机准确率未验）；文字 TTS、上传入口与审核口径补齐；离线历史、断网本地提醒未做 |
| M3 完善与验收 | P2 | 未开始（SEC-01 部分完成） | 真机 OTA 可回滚；安全加固；管理端业务看板；验收材料 | 真机 OTA 成功/失败/断电场景可复现；TLS/固件签名/安全启动；独立业务事件页与今日看板；验收记录与演示材料归档 |

**M1 进行中** — 对应 FW-01 至 FW-06、QA-01。

- 已实测：
  - BLE 配网 + NVS（FW-01）：Android 真机 2026-12-15 扫描 `SB-S3-EE68` → 写入 2.4G Wi-Fi → 重启连网，NVS 回读一致；iOS 真机未验。
  - 真机直连 MQTT（FW-04）：固件 1.0.1–1.0.5，NVS 一机一密 `client_id=device_id`，`hello/status/heartbeat/LWT`；1.0.3 起订阅 `command/reminder/command/settings/ota/command`，处理 `posture_check`/`measure_water`/`reminder`；1.0.5 增 `tare_weight`/`calibrate_weight`。
  - 心跳两路（FW-02）：1.0.2 起心跳带 `weight_g`（HX711）与 `tds_ppm`（ADS1115，DFRobot 25°C 曲线）。
  - 秤上喝水判定（FW-03）：1.0.4 起 ±5 g 稳 3 s，相对基线降 ≥15 g 发 `drank`、升 ≥15 g 发 `refill`（1 g≈1 ml），归零/校准后重建基线；真机物理验证 2 次（拿走 ~85 g → `drank 85 ml`；放上 ~202 g → `refill 201 ml`）。
  - 提醒播放（FW-06）：收到 `reminder/command` 播 `audio_url` WAV，失败回落内置提示音；静音回 `skipped/muted`，成功回 `spoken`。
- 缺口：
  - FW-02：仅重量/TDS 两路，水温（DS18B20）、浊度（SEN0189）未接线；TDS 未用标准液标定、无温补（干探头漂移 78–225 ppm）；HX711 仅 200 g 单点（50 g 实测约 +2.2%，100/500 g 线性待补）。
  - FW-03：无「端起/放回」语义、20 min 离开、5 s 合并；10 次喝水验收未做。
  - FW-04：固件不发 `.../water` 事件（测水质走 `command/result`，水质随心跳）；断网不缓存、不补传（断线重置喝水基线，事件丢失）。
  - FW-05：设备只消费 `settings.muted`/`volume`，不消费 `settings.voices`（语音经 `reminder/command.audio_url` 下发播放）；提醒时段/免打扰/每日上限仅服务端生效。
  - QA-01：验收记录（重量/TDS 实测、10 次喝水、拔网）未归档。

**M2 进行中** — 对应 POS-01 至 POS-03、VOI-01/02、APP-01、FW-07/08。

- 已实测：
  - 空杯归零 / 砝码校准（FW-07）：1.0.5 处理 `tare_weight`/`calibrate_weight`（`known_g` 10–5000 g），写 NVS `hx711/offset|scale`，校准后重建喝水基线；App 设备页走 `/api/v1/app/weight/tare|calibrate` 真实 API。2026-12-15 真机实测 tare 1.6 s、calibrate(200) 2.1 s，空托盘拒绝 `scale_invalid_weight`。
  - 坐姿拍照上传（POS-01）：`posture_check` 抓 1 帧 JPEG → POST Mac 推理服务 → 非 `none` 时把同一帧 multipart 上传 `/api/v1/app/posture/snapshot`，App 可回看截图；真实空景返回 `none`，模拟 slouch 走通 `posture_records`/帧/提醒。
  - 语音内置 + 录音（VOI-01 部分）：内置语音带预置 WAV、可试听；录音为 App 16 kHz 单声道 16-bit PCM WAV（试听/重录、multipart 上传），后端落盘并限制 ≤2 MB / ≤120 s。
  - 语音下发与播放（VOI-02）：后端 `reminder/command` 带选中语音 `audio_url`（`/api/v1/device/voices/{id}.wav`），固件播放并回 `spoken`；`settings` retained 含 `voices` 但设备未消费。
- 缺口：
  - POS-02：推理服务 `tools/posture_lab/posture_service.py` 跑在 Mac 局域网 `:8090/infer`（MediaPipe pose_landmarker_lite），返回 upright/slouch/none + score/confidence；未上云、单帧、无校准基线，5 帧多数票未接入；10 人准确率 ≥85%、误报 ≤1 次/小时未验。
  - POS-03：产品机位复测未做；真机坐姿准确率仍未验证。
  - VOI-01：文字来源只存文本元数据（服务端无 TTS）；后端接受 `source=upload` 但 App 来源选择只有内置/文字/录音，无选择文件入口；内容审核与审核失败保留输入未做；全程 ≤2 分钟未计时。
  - APP-01：App 本地只缓存 auth/device/settings/voices，喝水/水质/坐姿历史每次走 API，无 7 天离线缓存与联网补齐。
  - FW-08：固件无本地提醒定时与离线事件队列，断网不出声、不补传。

**M3 未开始（SEC-01 部分完成）** — 对应 FW-09、SEC-01、ADM-01、QA-02。

- 已完成：
  - SEC-01 部分：每设备 MQTT 一机一密（接入任务生成 32 位 hex 密码写入 NVS `prov`，dynsec 建同名 client 仅授 `devices/<id>/#`；未设 `MQTT_DEVICE_PASSWORD` 时删除共享 `device` 客户端）；App 每用户 MQTT 凭证；管理端邮箱验证码登录 + 多管理员。
- 缺口：
  - FW-09：固件收到 `ota/command` 仅记日志（`ignored (data transfer not implemented)`）；只有模拟器 OTA 状态机。
  - SEC-01 余项：全链路 TLS（当前 `ws://` 明文）、固件签名/安全启动、吊销后真机重连验证。
  - ADM-01：只有设备详情「今日业务数据」+ 最近业务事件；无独立业务事件页与全局今日看板。
  - QA-02：喝水、坐姿、换声音、断网四项记录与演示材料未归档。

## 4. P0 · 真机与固件（7 项）

阻塞真机验收的前置项；未完成前，后端和 App 只能继续用虚拟硬件联调。

| ID | 功能 | 交付 / 验收口径 | 依赖 | 建议主责 | 状态 |
| --- | --- | --- | --- | --- | --- |
| FW-01 | BLE 配网 + NVS | App 绑定后搜索 `SB-S3-XXXX` → 写入 SSID/密码 → 设备存 NVS → 重启仍连；换网不重烧；失败保留表单可重试 | App 配网页、固件 Wi-Fi | 固件 / App | 已实现，Android 真机已验（2026-12-15）；iOS 真机待验（[provisioning.md](../device-management/provisioning.md)） |
| FW-02 | 传感器采样与标定 | 心跳已带重量(`weight_g`)与 TDS(`tds_ppm`)两路；水温/浊度当前板无传感器、本期不接；TDS 用标准液标定+温补，HX711 100/500 g 线性与标定记录 | 硬件装配、标定液/砝码 | 硬件 / 固件 | 部分实现（重量/TDS 已入心跳；标定与水温/浊度未做） |
| FW-03 | 喝水判定规则 | 10 次喝水 ≥9 次判对；当前固件 1.0.4 按秤上直接喝/倒规则：±5 g 稳 3 s、相对基线 ≥15 g 触发 `drank`/`refill`（1 g≈1 ml）、归零校准后重建基线；无端起/20 min/5 s 合并 | FW-02、称重结构 | 固件 / 产品 | 已实现（秤上直接喝/倒），10 次验收待做 |
| FW-04 | 设备业务事件与命令 | 真机按契约发 hello/status/heartbeat/drink/reminder/command/result；App/管理端 2 秒内可见；断网事件补传不覆盖 | FW-02/03、MQTT 契约 | 固件 / 后端 | 已联调（真机直连 MQTT，1.0.5）；缺 `.../water` 事件与断网补传 |
| FW-05 | 设置与语音选择应用 | App 修改后设备实际生效；设置 retained 重连补发；语音 ID 与设备播放一致 | FW-04、settings topic | 固件 / App | 部分实现：`muted`/`volume` 生效；设备不消费 `voices`，语音按 `reminder/command.audio_url` 下发 |
| FW-06 | 提醒播放与兜底音 | 收到 reminder/command 播放当前语音或内置兜底音；静音时连兜底音也不播；App 提醒计数增长 | FW-05、音频硬件 | 固件 / 硬件 | 已实现，真机已验（2026-12-15，WAV + 兜底 + `spoken`/`skipped` 回执） |
| QA-01 | 真机基础验收 | 形成验收记录：重量/TDS 实测与标定、10 次喝水结果、拔网记录与恢复表现 | FW-01 至 FW-06 | 产品 / 硬件 | 待验收 |

## 5. P1 · 核心体验（8 项）

决定产品是否“像样”的一组能力；可以在 P0 进行中并行开发，但依赖真机项需在 M1 后联调。

| ID | 功能 | 交付 / 验收口径 | 依赖 | 建议主责 | 状态 |
| --- | --- | --- | --- | --- | --- |
| POS-01 | 坐姿拍照上传 | 命令触发抓 1 帧 JPEG；无人返回 none；判定所需帧上传后端供 App 回看（`/api/v1/app/posture/snapshot`） | 摄像头、FW-04 | 固件 / 算法 | 已实现（单帧抓拍 + 快照回看；非 5 帧一组、上传了原图快照） |
| POS-02 | 坐姿推理服务（当前 Mac 局域网） | 返回 upright/slouch/none、score、confidence；App 与设备收到同一结论；10 人准确率 ≥85%、误报 ≤1 次/小时 | POS-01、后端 | 算法 / 后端 | 部分实现：Mac 本机 `posture_service.py:8090`（MediaPipe，单帧，无校准基线）；未上云、多数票与准确率未验 |
| POS-03 | 产品机位复测 | 按产品机位（200mm / 40–60cm / 0–10°）复测准确率与误报，记录样本、光照、距离 | 立板样机 | 算法 / 产品 | 待复测 |
| VOI-01 | 语音四来源真实链路 | 内置、文字、录音、上传各跑通一次，全程 ≤2 分钟；试听前置；审核失败保留输入；统一音频规格与时长上限 | App、后端、审核标准 | App / 后端 | 部分实现：内置（预置 WAV+试听）与录音（16 kHz WAV、上传落盘 ≤2MB/≤120s）已通；文字仅存元数据（无 TTS）、上传无入口、审核未做 |
| VOI-02 | 语音下发与设备播放 | 选中语音经 `reminder/command.audio_url` 下发播放；重连补发；设备只认统一 WAV 规格 | VOI-01、FW-05/06 | 固件 / 后端 | 已实现（真机 1.0.5 播放预置 WAV 成功）；`settings.voices` 设备未消费 |
| APP-01 | App 离线历史 | 断网可看最近 7 天喝水/水质/坐姿；重启后仍在；联网后补齐并处理冲突 | App 本地缓存 | App | 待开发（本地只缓存 auth/device/settings/voices） |
| FW-07 | 空杯归零 / 砝码校准 | 空杯归零、砝码校准结果重启保留（NVS `hx711`）；异常/超范围有提示；与后台重量读数一致 | FW-02、砝码 | 固件 / 硬件 | 已实现，真机已验（2026-12-15 tare/calibrate/异常拒绝） |
| FW-08 | 断网本地提醒兜底 | 拔网后设备仍按本地节拍用兜底音提醒；联网后补传提醒事件，App 计数一致 | FW-06 | 固件 | 待开发（固件无本地定时与离线队列） |

## 6. P2 · 完善与验收（4 项）

阶段后段推进；不影响核心演示，但影响能否交付和长期维护。

| ID | 功能 | 交付 / 验收口径 | 依赖 | 建议主责 | 状态 |
| --- | --- | --- | --- | --- | --- |
| FW-09 | 真实 OTA | 1.0 → 1.1 真机升级成功；坏包/断电不砖；失败可回滚；管理端看到进度与结果 | FW-04、分区表 | 固件 / 后端 | 待开发（固件 `ota/command` 仅记日志） |
| SEC-01 | 安全加固 | 共享 token/账号已下线；每设备 MQTT 一机一密已做；余下：全链路 TLS、固件签名/安全启动、吊销后真机重连验证 | 产品化排期 | 后端 / 固件 | 部分完成，余项待排期 |
| ADM-01 | 管理端业务看板 / 独立事件页 | 独立业务事件页与今日看板；筛选/分页可用；与 App 数据一致；无 console 错误 | 后端业务表 | 管理端 / 后端 | 待开发（现仅设备详情今日业务数据） |
| QA-02 | 完整验收材料 | 喝水、坐姿、换声音、断网四项有记录；演示视频与操作手册归档 | M1 / M2 | 产品 / 全员 | 待验收 |

## 7. 待产品确认（不自动纳入本期）

- **双板组合**：基座 + 底座是否在 App 合并为一个逻辑设备。当前按单设备绑定，水/重量可由同一台 dock 提供；这与“多设备管理”不做项不是同一件事，需产品确认后再单列。
- **语音内容审核**：VOI-01 依赖审核责任人与标准（PRD 待定）。录音/上传/试听可以先开发，但上线前必须定审核口径。

## 8. 口径

- 喝水判定在设备，坐姿判定在服务端（当前为 Mac 局域网 `posture_service.py`），App 只展示；业务数据过服务器，App 不订阅设备 topic。
- 本清单只列剩余功能；已完成基线不作为交付项。不做项不进入排期。
- 关联文档：[App API](../device-management/app-api.md)、[MQTT 契约](../device-management/mqtt-contract.md)、[验收清单](../device-management/acceptance.md)、[待验证与未完成 TODO](verification-todo.md)。

---

智能饮水瓶 Backlog · v1.1 · 2026-12-21

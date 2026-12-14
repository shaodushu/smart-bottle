# 材料归档 · 智能饮水瓶 / 桌面健康助手

本目录是 Obsidian 项目 **「智能饮水瓶 / 桌面健康助手」** 的完整副本，作为 Flutter App 的需求、设计和硬件依据。

- 来源：`/Users/baymax/Documents/我的笔记/智能饮水瓶`
- 归档日期：2026-12-05
- 规模：103 个文件，约 15 MB；源目录未改动
- 结构：`obsidian/` 原样保留 Obsidian 的项目目录结构，未重组、未改写链接

> **内部资料，默认不公开。**
> 归档内含腾讯云公网 IP、飞书内部链接、成员姓名，以及一份包含个人开发环境信息的工作日志。
> 仅限本地/团队内部使用；不要推送到公开仓库，不要外发。
> 公开前请先脱敏，并移除 `obsidian/.workbuddy/`。

## 快速索引

| 想看什么 | 去哪 |
| --- | --- |
| 主项目索引、关键决策、文件地图 | [`obsidian/智能饮水瓶.md`](obsidian/智能饮水瓶.md) |
| Demo 线索引（PRD / 市场 / 硬件 / 原型） | [`obsidian/桌面健康助手-2026-12/桌面健康助手-2026-12.md`](obsidian/桌面健康助手-2026-12/桌面健康助手-2026-12.md) |
| 产品需求文档（PRD） | [`obsidian/桌面健康助手-2026-12/产品需求文档_产品经理版_v2.docx`](obsidian/桌面健康助手-2026-12/产品需求文档_产品经理版_v2.docx) |
| 市场调研与前景分析 | [`obsidian/桌面健康助手-2026-12/市场调研与前景分析.docx`](obsidian/桌面健康助手-2026-12/市场调研与前景分析.docx) |
| 硬件清单与组装方案 | [`obsidian/桌面健康助手-2026-12/硬件清单与组装方案.docx`](obsidian/桌面健康助手-2026-12/硬件清单与组装方案.docx) |
| 可操作 HTML 原型（8 页） | [`obsidian/桌面健康助手-2026-12/桌面助手_可操作原型.html`](obsidian/桌面健康助手-2026-12/桌面助手_可操作原型.html) |
| 静态 UI 原型（9 页 × 2 视觉 + 7 状态稿） | [`obsidian/UI原型_桌面助手小程序.html`](obsidian/UI原型_桌面助手小程序.html) |
| 可行性报告 | [`obsidian/桌面健康助手-2026-12/智能水杯可行性报告.html`](obsidian/桌面健康助手-2026-12/智能水杯可行性报告.html) |
| 方案报告 HTML / PDF | [`obsidian/附件/水瓶集成饮水检测方案报告.html`](obsidian/附件/水瓶集成饮水检测方案报告.html) · [`PDF`](obsidian/附件/水瓶集成饮水检测方案报告.pdf) |
| 检测方案、指标与边界 | [`obsidian/方案与依据.md`](obsidian/方案与依据.md) |
| 硬件工程、PCB、制造状态 | [`obsidian/硬件工程与制造.md`](obsidian/硬件工程与制造.md) |
| 面包板验证方案 | [`obsidian/面包板验证方案.md`](obsidian/面包板验证方案.md) |
| UI 原型页面清单与内部矛盾 | [`obsidian/UI原型说明.md`](obsidian/UI原型说明.md) |
| 飞书资料核对、三处旧口径冲突 | [`obsidian/飞书资料核对与冲突.md`](obsidian/飞书资料核对与冲突.md) |
| 待评审修订清单 | [`obsidian/待评审修订清单.md`](obsidian/待评审修订清单.md) |
| 项目分工、接口契约、四项验收 | [`obsidian/桌面健康助手-2026-12/项目分工.md`](obsidian/桌面健康助手-2026-12/项目分工.md) |
| 设备管理后台（MQTT / OTA / 部署） | [`device-management/README.md`](device-management/README.md) |
| 待验证与未完成功能 TODO | [`backlog/verification-todo.md`](backlog/verification-todo.md) |
| 硬件模拟环境（四层替身 / 接线 / 数据链路） | [`hardware-simulation/README.md`](hardware-simulation/README.md) |
| Wokwi 网页 / VS Code / CLI 固件仿真 | [`hardware-simulation/wokwi-web.md`](hardware-simulation/wokwi-web.md) · [`tools/hardware_lab/wokwi_vscode/`](../tools/hardware_lab/wokwi_vscode/README.md) |
| 真实 S3 接线图与上板指南 | [`hardware-simulation/real-dock-s3-wiring.svg`](hardware-simulation/real-dock-s3-wiring.svg) · [`real-base-s3-wiring.svg`](hardware-simulation/real-base-s3-wiring.svg) · [`real-hardware-guide.md`](hardware-simulation/real-hardware-guide.md) |
| 硬件模拟环境归档（Obsidian） | [`obsidian/硬件模拟环境.md`](obsidian/硬件模拟环境.md) |
| 12 张产品/系统/电路/结构 SVG | `obsidian/附件/*.svg` |
| 真原理图预览 | `obsidian/附件/原理图预览/` |
| 嘉立创 BOM / 面包板材料 | `obsidian/附件/嘉立创BOM_打样版.csv` · `obsidian/附件/面包板材料清单.csv` |
| KiCad 工程 ZIP | `obsidian/附件/智能水杯_立创EDA工程.zip` |
| Gerber / 钻孔 / Pick&Place / 3D 渲染 | `obsidian/附件/制造文件/` |
| 任务与验收 CSV | `obsidian/.sheet-materials/20261205_190545/` |
| 工作日志 | `obsidian/.workbuddy/memory/2026-12-05.md` |

## 与 Flutter App 的关系

- `../lib/` 是 Flutter App 的实现：P0 配网 + P1–P8 业务页 + S1–S7 状态稿 + 互动/极简两套视觉。
- 两份 HTML 原型是设计底稿；App 以可操作原型的 8 个页面和静态稿的 P0/P8/S1–S7 为蓝本，补齐了原型中缺失的 P0、P7 入口和状态稿。
- 静态原型有两份同名文件（根目录与 `桌面健康助手-2026-12/` 各一份），MD5 相同；两份都保留，因为各自的索引都链接到本目录内的版本。
- App 的验收截图在 [`screenshots/`](screenshots/)。

## 已知限制

- 归档是静态快照；后续需求变更以 Obsidian 源目录为准，再同步到本目录。
- 两份 HTML 原型中「配网」「小程序 / Flutter App」等旧口径与最新分工文档存在冲突；App 采用分工文档的新口径（Flutter App；配网已从 SoftAP 改为 BLE，见 [`device-management/provisioning.md`](device-management/provisioning.md)）。
- 可行性报告 HTML 依赖 ECharts CDN，离线打开时图表不显示，正文仍可读。
- ZIP 内中文目录名有源文件自带的编码问题，保持原样，未解压重打包。

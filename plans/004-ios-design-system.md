# 004 — 单一 iOS 设计系统与全站交互整改

- **Status**: DONE
- **日期**: 2026-12-13
- **范围**: Flutter App（`lib/`、`test/`、README、docs/design）
- **依据**: 设计审计 P0/P1 清单；用户决策「只保留互动版 + 全面 Cupertino 化 + 系统性整改」

## 目标

1. 删除双主题（互动版 / 极简版），只保留一套 iOS 皮肤。
2. 建立可复用的颜色、字体、间距、圆角、触控、动效令牌。
3. 控件、图标、弹层、对话框全面 Cupertino 化。
4. 修复影响可用性与可信度的交互问题：假数据、错误星期、断头路、加载态、误触、无确认的破坏性操作。

## 决策记录

- `AppTokens` 只保留一套；删除 `AppDesignMode`、`AppTokens.minimal`、`isMinimal` 分支与设置页“外观”分段。
- 服务端 `design_mode` 契约不变：`toApiJson()` 固定发送 `"vibe"`，旧本地 JSON 字段读取时忽略。
- 登录/注册成功先 `await bootstrapProvider.refresh()`，再按设备绑定状态进入首页或添加设备。
- 归零、校准、解绑、删除语音统一二次确认；时间选择改 `CupertinoDatePicker`。

## 主要落地

### 主题与令牌

- `lib/theme/app_tokens.dart`：单一 iOS token；`sub` 提升到 `#6C6C70`；状态色拆 `good/warn/bad` 与 `goodInk/warnInk/badInk`。
- 新增 `lib/theme/app_layout.dart`（`AppSpace`/`AppRadius`/`AppSize`）与 `lib/theme/app_type.dart`（iOS 字号刻度、等宽数字）。
- `AppMotion.entrance = 400ms`；`PressScale` 走 `AppMotion.control/out`。
- 删除 `lib/theme/app_design_mode.dart`。

### 组件

- 新增 `AppPageScaffold`：`CupertinoSliverNavigationBar` 大标题随滚动折叠，统一返回、右侧动作、底部安全区；四个 Tab 与所有 push 页都改用它，删除旧页头、`AppNavBar` 与静态 `AppLargeTitle`。`CustomScrollView` 设 `primary: false`，避免 IndexedStack 内的 Tab 共享滚动位置。
- 底部导航改 `CupertinoTabBar` + `CupertinoIcons`（模糊底、filled 选中态）。
- `AppSwitch` → `CupertinoSwitch`；`AppSlider` → `CupertinoSlider`；步进器 44pt 命中区。
- `AuthFieldRow` → `CupertinoTextField`，聚焦/有内容时显示常驻 label，支持行内错误；登录、注册、找回密码的校验改为行内提示。
- 底部弹层统一 `showCupertinoModalPopup` + 20 圆角；时间选择用 `CupertinoDatePicker`；对话框全改 `CupertinoAlertDialog`。
- `AppToast` 改 overlay 实现，info/success/warning/error 四种图标与底色；定时器在 `dispose` 取消。
- 品牌标识统一为吉祥物（登录页、空态、首页、坐姿吐槽）；装饰 mascot / waveform 加 `ExcludeSemantics`。
- 补 `cupertino_icons` 依赖：测试环境不渲染真实字体，模拟器上才暴露 CupertinoIcons 全部变成方框。

### 页面与交互

- 首页：右上“设备 + 设置”双入口；脚注设备状态可点；三张主卡增加 chevron；快捷回复改为“看喝水记录 / 去查坐姿”。
- 喝水：标题“最近 7 天”；柱状图标签按真实 `weekday`；删除写死的“较上周 +2 次”；非今天提供“回到今天”。
- 坐姿：状态“下次 X”与动作“现在抽查”分离，抽查中显示 spinner。
- 提醒：删除重复“场景”标签；“恢复默认语音”语义明确；删除语音二次确认；语音库单选态。
- 设置：删除外观；账号区合并；提醒项改为跳转提醒页；阈值滑杆（步长 10）+ 数值显示。
- 水质：固定 0 起尺度、300/500 阈值带与刻度、图表语义摘要、阈值说明；首页 64×44 的小趋势图自动退化为纯折线，避免阈值标签糊在一起。
- 设备：信号 chip 按强/中/弱着色；归零、校准、解绑二次确认并显示当前重量。
- 认证/配网：登录/注册按绑定状态跳转；首启“跳过”移到导航栏；非首启配网页显示标题和返回。
- 全局：`AppShell` 接 `bootstrapProvider`，首载 `CupertinoActivityIndicator`、失败横幅 + 重试、同步中细进度条。

### 可访问性

- 图标按钮补 `Semantics(button, label, enabled)`；分段与来源选择补 `selected`。
- 图表、mascot、波形不再被读屏逐元素朗读。
- 快捷回复、步进器、播放、删除、顶部动作均不小于 44×44。

## 执行偏差与说明

- 截图未重拍：`docs/screenshots/` 仍是整改前素材，README 已标注“控件细节以当前代码为准”。
- 登录/注册跳转未做 widget 级端到端测试：Mock 模式 `requireLogin=false`，认证页不可达；现有 `authRedirect` 纯函数测试覆盖路由守卫，登录监听器通过 `bootstrapProvider.refresh()` + `deviceProvider.paired` 决定目标页面。
- 首屏 loading/error 未单独写 widget 测试：`bootstrapProvider` 在 Mock 模式直接返回，测试环境无法自然进入加载/失败态；UI 已接入，后续可注入 fake notifier 补充。
- `AppType` 已引入，但部分页面仍有内联字号；后续新增代码需先加 token。

## 验证

```bash
/Users/baymax/flutter/flutter/bin/flutter analyze   # No issues found!
/Users/baymax/flutter/flutter/bin/flutter test      # 49 项全部通过
```

新增测试：

- 周柱标签与真实日期一致；
- 首页图标按钮语义与 44pt 命中区;
- 登录/注册/找回密码行内校验文案；
- 首启“跳过”、设置页无“外观”、语音编辑返回手势等既有用例同步更新。

手工验收仍需在 iOS 模拟器完成：375/430 两种宽度、动态字体 1.0/1.5/2.0、减少动态效果、VoiceOver、离线 + 演示模式。

# 验证码邮件模板（科幻手账风）

后端 `server/app/services/email_service.py` 发出的验证码邮件（登录 / 注册 / 重置密码 / 设备认领）统一为 **`multipart/alternative`**：

1. `text/plain`：纯文本兜底（不支持 HTML 的客户端、通知预览）；
2. `text/html`：科幻手账风 HTML 模板，与 App V3 视觉同一套令牌；
3. 内嵌 `image/png`（`Content-ID: <mascot-cup>`，`Content-Disposition: inline`）：水杯吉祥物，**不依赖外链图片**，离线也能显示。

## 样式来源

参考用户提供的 WorkBuddy / CloudBase 验证码邮件（深色顶栏 + 白卡 + 大号验证码框 + 浅橙左边框警告），换成 App「科幻手账」视觉：

| 元素 | 取值 | App 令牌 |
| --- | --- | --- |
| 页面底色 | `#F6F1E6` | `screenBg` 暖白纸底 |
| 卡片纸色 | `#FEFDFA` + 1px `#2A241E` 墨线 + 3px 偏移阴影 | `card` / `fg` 墨线 |
| 顶栏 | `#1F4E79` 深靛蓝，底边 3px `#6BB7D6` 扫描青条 | `techInk` / `scan` |
| 标题 / 正文 | `#2A241E` / `#6A6053` | `fg` / `sub` |
| 等宽小标注 | `Menlo` 系 11px `#1F4E79`（`LOGIN CODE · 一次性验证码`、`LOGIN · 登录` 胶囊） | `AppType.techLabel` / `TechTag` |
| 验证码框 | `#F6F1E6` 底 + `#D9CEB8` 1px 边 + 圆角 14，40px 加粗等宽 `#1F4E79`，字距 10px，居中 | `TechRing` 中心读数 |
| 警告框 | `#FCEFD5` 底 + 4px `#C97B1E` 左边框 + `#7A4710` 字 | `warnBg` / `warn` / `warnInk` |
| 页脚 | 虚线分隔 + “这封邮件由系统自动发送，请勿直接回复。” + 品牌落款 | `line` / `sub` |

字体栈：正文 `'LXGW WenKai','Kaiti SC','STKaiti','KaiTi','PingFang SC','Microsoft YaHei',sans-serif`（收件端没有霞鹜文楷时回落楷体/苹方），等宽 `'Menlo','Consolas','Courier New',monospace`。

## 邮件客户端兼容做法

- 全部用 `table role="presentation"` + 内联 `style`，不写 `<style>` 块、不依赖外链 CSS/字体/图片；
- 最大宽度 600px，外层 `width:100%`，手机端自动收窄（390px 实测见下图）；
- 隐藏 preheader（`display:none`）放「你的登录验证码：xxxxxx，10 分钟内有效。」供通知预览；
- 用 `border-radius` + `box-shadow` 做手账卡片观感；不支持圆角的旧客户端退化为普通细框，不影响读数；
- 所有动态字段（`code`、`ttl_minutes`、文案）经 `html.escape` 转义。

## 文案与主题

- 主题：`【喝一杯水】{登录|管理员登录|注册|重置密码|设备认领}验证码`
- 发件人：`喝一杯水 <SMTP_FROM>`（`SMTP_FROM`/`SMTP_USERNAME` 为空时回落裸地址）
- 各用途标题 / 说明：
  - 登录：你的登录验证码 · 请使用以下验证码安全登录，无需密码。
  - 管理员登录（`admin_login`）：你的管理员登录验证码 · 请使用以下验证码登录设备管理后台。
  - 设备认领：你的设备认领码 · 请在 App 的设备认领页输入以下认领码，确认设备归属。
  - 注册 / 重置密码：保留模板，后续若启用密码体系可直接复用。
- 有效期文本由 `ttl_seconds or EMAIL_CODE_TTL_SECONDS` 换算分钟数（`claim` 传 `claim_code_ttl_seconds`），最小 1 分钟。

## 实现与预览

- `render_code_email_text(code, purpose, ttl_minutes)` → 纯文本
- `render_code_email_html(code, purpose, ttl_minutes)` → HTML 字符串
- `build_code_email(settings, to_email, code, purpose, *, ttl_seconds=None)` → `EmailMessage`
- `send_code_email(...)` 签名与调用点不变（`api/app/auth.py` 登录码、`api/admin/auth.py` 管理员登录码、`services/provisioning_service.py` 认领码）；
- 吉祥物资产：`server/app/assets/email/mascot.png`（由 `assets/art/mascot/calm.png` 缩小为 76×112，约 18 KB）。

本地渲染预览（把 `cid:` 换成 base64 data URI，浏览器可直接打开）：

```bash
cd server
.venv/bin/python -m app.services.email_service --purpose login --code 145896 --out /tmp/sb_mail_login.html
.venv/bin/python -m app.services.email_service --purpose claim --code 654321 --out /tmp/sb_mail_claim.html
```

## 预览截图

| 桌面 640px（登录验证码） | 手机 390px（设备认领码） |
| --- | --- |
| ![登录验证码邮件](../screenshots/email-login.png) | ![设备认领码邮件](../screenshots/email-claim-mobile.png) |

> 截图为 headless Chromium 对 `render_code_email_html` 输出的渲染（2026-12-19），不是收件端截图；真实 QQ 邮箱客户端显示效果以实收邮件为准。

## 测试

`server/tests/test_email_service.py` 覆盖：

- 多部分是 `multipart/alternative` = `text/plain` + `text/html`，且 HTML 内嵌 `image/png`（`cid:mascot-cup`，PNG 魔数校验）；
- `ttl_seconds` 覆盖 `EMAIL_CODE_TTL_SECONDS` 并驱动文案；
- 验证码 HTML 转义；
- 未知 `purpose` 回落通用文案；
- `send_code_email` 成功 / SMTP 异常 / 未配置 `SMTP_HOST` 只写日志三种路径。

## 发送通道说明：为什么不接 WorkBuddy 邮箱（Agent Mail）

- WorkBuddy 的「我的邮箱」是 **Agent Mail**（`xxx@agent.qq.com`，管理端 `agent.qq.com`）：独立邮箱身份，当前账号每日发信额度 50 封（管理端截图 0/50）、容量 1 GB。
- 程序化入口只有官方 CLI `@tencent-qqmail/agently-cli`：`agently-cli auth login` 走浏览器 OAuth 设备流把凭证存系统 keychain，然后 `POST https://api.agent.qq.com/v1/aliases/{alias_id}/messages/send`；发信需两阶段确认（首次返回 `ctk_xxx`，`--confirmed` 或 `--confirmation-token` 后真正发送），支持 `--body-format html`。
- 没有公开 SMTP/IMAP：`smtp.agent.qq.com` / `imap.agent.qq.com` 无 DNS 记录，`agent.qq.com` MX 指向 `mx1-3.qq.com`，CLI 文档与二进制均无 SMTP 发信实现。
- 本机 `agently-cli` 未全局安装（仅 npx 缓存可用），`auth status` = `not_logged_in`，`+me` 返回 `authorization required`；WorkBuddy App 内的登录态不会共享给 CLI。
- 结论：**后端自动验证码仍走 `deploy/.env` 的 QQ 邮箱 SMTP**（新 HTML 模板对 SMTP 和 CLI 都通用）；Agent Mail 可作为人工/Agent 发测试邮件的补充（需先在本机完成 OAuth 授权），不作为自动化验证码通道。

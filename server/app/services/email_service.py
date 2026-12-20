# ruff: noqa: E501  # 邮件 HTML 的内联样式必须单行（邮件客户端兼容），不受 100 列限制。
from __future__ import annotations

import asyncio
import base64
import html
import logging
import smtplib
from email.message import EmailMessage
from email.utils import formataddr, parseaddr
from pathlib import Path

from app.core.config import Settings

logger = logging.getLogger(__name__)

PURPOSE_LABELS = {
    "login": "登录",
    "admin_login": "管理员登录",
    "register": "注册",
    "reset": "重置密码",
    "claim": "设备认领",
}

EMAIL_BRAND = "喝一杯水"
EMAIL_TAGLINE = "桌面健康助手"
EMAIL_MASCOT_PATH = Path(__file__).resolve().parents[1] / "assets" / "email" / "mascot.png"
EMAIL_MASCOT_CID = "mascot-cup"

# 每种用途的邮件文案；未列出的用途回落到通用「验证」文案。
_PURPOSE_COPY: dict[str, dict[str, str]] = {
    "login": {
        "eyebrow": "LOGIN · 登录",
        "code_label": "LOGIN CODE · 一次性验证码",
        "title": "你的登录验证码",
        "lead": "请使用以下验证码安全登录，无需密码。",
        "warning": "请勿将此验证码分享给任何人。如非本人操作，请忽略此邮件。",
    },
    "admin_login": {
        "eyebrow": "ADMIN · 管理员登录",
        "code_label": "ADMIN CODE · 一次性验证码",
        "title": "你的管理员登录验证码",
        "lead": "请使用以下验证码登录设备管理后台。",
        "warning": "请勿将此验证码分享给任何人。如非本人操作，请忽略此邮件。",
        "text_hint": "请使用以上验证码登录设备管理后台。",
    },
    "register": {
        "eyebrow": "REGISTER · 注册",
        "code_label": "SIGN-UP CODE · 一次性验证码",
        "title": "你的注册验证码",
        "lead": "请使用以下验证码完成注册。",
        "warning": "请勿将此验证码分享给任何人。如非本人操作，请忽略此邮件。",
    },
    "reset": {
        "eyebrow": "RESET · 重置密码",
        "code_label": "RESET CODE · 一次性验证码",
        "title": "你的重置密码验证码",
        "lead": "请使用以下验证码重置密码。",
        "warning": "请勿将此验证码分享给任何人。如非本人操作，请忽略此邮件。",
    },
    "claim": {
        "eyebrow": "CLAIM · 设备认领",
        "code_label": "CLAIM CODE · 一次性认领码",
        "title": "你的设备认领码",
        "lead": "请在 App 的设备认领页输入以下认领码，确认设备归属。",
        "warning": "请勿将此认领码分享给任何人。如非本人操作，请忽略此邮件。",
    },
}

_FONT_BODY = "'LXGW WenKai','Kaiti SC','STKaiti','KaiTi','PingFang SC','Microsoft YaHei',sans-serif"
_FONT_MONO = "'Menlo','Consolas','Courier New',monospace"


def _copy_for(purpose: str) -> dict[str, str]:
    copy = _PURPOSE_COPY.get(purpose)
    if copy is not None:
        return copy
    label = PURPOSE_LABELS.get(purpose, "验证")
    return {
        "eyebrow": f"VERIFY · {label}",
        "code_label": "VERIFY CODE · 一次性验证码",
        "title": f"你的{label}验证码",
        "lead": "请使用以下验证码完成验证。",
        "warning": "请勿将此验证码分享给任何人。如非本人操作，请忽略此邮件。",
    }


def render_code_email_text(code: str, purpose: str, ttl_minutes: int) -> str:
    """Plain-text fallback for clients that do not render HTML."""
    label = PURPOSE_LABELS.get(purpose, "验证")
    if purpose == "claim":
        first_line = f"你的{label}码是：{code}"
        hint = "请在 App 的设备认领页输入以上认领码，确认设备归属。"
    else:
        first_line = f"你的{label}验证码是：{code}"
        hint = _copy_for(purpose).get("text_hint") or f"请使用以上验证码安全{label}。"
    return (
        f"{first_line}\n"
        f"{hint}\n"
        f"有效期 {ttl_minutes} 分钟，仅可使用一次。\n"
        "请勿将此码分享给任何人。如非本人操作，请忽略此邮件。\n"
        "\n"
        f"{EMAIL_BRAND} · {EMAIL_TAGLINE}\n"
        "（此邮件由系统自动发送，请勿直接回复）\n"
    )


def render_code_email_html(code: str, purpose: str, ttl_minutes: int) -> str:
    """Render the sci-fi journal styled verification email (table layout + inline CSS)."""
    copy = _copy_for(purpose)
    eyebrow = html.escape(copy["eyebrow"])
    code_label = html.escape(copy["code_label"])
    title = html.escape(copy["title"])
    lead = html.escape(copy["lead"])
    warning = html.escape(copy["warning"])
    safe_code = html.escape(code)
    safe_ttl = html.escape(str(ttl_minutes))
    safe_brand = html.escape(EMAIL_BRAND)
    safe_tagline = html.escape(EMAIL_TAGLINE)
    preheader = html.escape(f"{copy['title']}：{code}，{ttl_minutes} 分钟内有效。")

    return f"""<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<meta name="color-scheme" content="light">
<meta name="supported-color-schemes" content="light">
<title>{title}</title>
</head>
<body style="margin:0;padding:0;background-color:#F6F1E6;color:#2A241E;font-family:{_FONT_BODY};-webkit-font-smoothing:antialiased;">
  <div style="display:none;font-size:1px;line-height:1px;max-height:0;max-width:0;opacity:0;overflow:hidden;color:#F6F1E6;">{preheader}</div>
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background-color:#F6F1E6;">
    <tr>
      <td align="center" style="padding:28px 12px 36px 12px;">
        <table role="presentation" width="600" cellpadding="0" cellspacing="0" border="0" style="width:100%;max-width:600px;">
          <tr>
            <td style="padding:0 4px 12px 4px;">
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
                <tr>
                  <td style="font-family:{_FONT_MONO};font-size:11px;line-height:1.4;letter-spacing:1.5px;color:#1F4E79;">{safe_brand} · {safe_tagline}</td>
                  <td align="right" style="font-family:{_FONT_MONO};font-size:11px;line-height:1.4;letter-spacing:1.5px;color:#6A6053;">SECURE MAIL</td>
                </tr>
              </table>
            </td>
          </tr>
          <tr>
            <td style="padding:0;">
              <div style="background-color:#FEFDFA;border:1px solid #2A241E;border-radius:16px;box-shadow:3px 3px 0 rgba(42,36,30,0.11);">
                <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="width:100%;border-collapse:separate;border-spacing:0;">
                  <tr>
                    <td style="padding:16px 22px;background-color:#1F4E79;border-radius:15px 15px 0 0;">
                      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
                        <tr>
                          <td width="46" valign="middle">
                            <img src="cid:{EMAIL_MASCOT_CID}" width="38" height="56" alt="{safe_brand}" style="display:block;border:0;outline:none;text-decoration:none;">
                          </td>
                          <td valign="middle" style="padding-left:4px;">
                            <div style="font-size:20px;line-height:1.3;font-weight:bold;color:#FEFDFA;letter-spacing:2px;">{safe_brand}</div>
                            <div style="font-size:12px;line-height:1.4;color:#BFE3F2;letter-spacing:1px;">{safe_tagline}</div>
                          </td>
                          <td align="right" valign="middle">
                            <span style="display:inline-block;padding:4px 8px;border:1px solid #4795B8;border-radius:6px;font-family:{_FONT_MONO};font-size:10px;line-height:1.4;letter-spacing:1px;color:#9AD9EE;white-space:nowrap;">{eyebrow}</span>
                          </td>
                        </tr>
                      </table>
                    </td>
                  </tr>
                  <tr>
                    <td height="3" style="height:3px;line-height:3px;font-size:0;background-color:#6BB7D6;">&nbsp;</td>
                  </tr>
                  <tr>
                    <td style="padding:30px 28px 0 28px;">
                      <div style="font-family:{_FONT_MONO};font-size:11px;line-height:1.4;letter-spacing:1.2px;color:#1F4E79;">{code_label}</div>
                      <h1 style="margin:10px 0 0 0;font-size:26px;line-height:1.35;font-weight:bold;color:#2A241E;letter-spacing:1px;">{title}</h1>
                      <p style="margin:10px 0 0 0;font-size:15px;line-height:1.75;color:#6A6053;">{lead}</p>
                    </td>
                  </tr>
                  <tr>
                    <td style="padding:22px 28px 0 28px;">
                      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background-color:#F6F1E6;border:1px solid #D9CEB8;border-radius:14px;">
                        <tr>
                          <td align="center" style="padding:18px 10px 18px 20px;font-family:{_FONT_MONO};font-size:40px;line-height:1.1;font-weight:bold;letter-spacing:10px;color:#1F4E79;">{safe_code}</td>
                        </tr>
                      </table>
                      <div style="padding-top:10px;text-align:center;font-size:13px;line-height:1.5;color:#6A6053;">有效期 <span style="font-family:{_FONT_MONO};color:#1F4E79;font-weight:bold;">{safe_ttl}</span> 分钟 · 仅可使用一次</div>
                    </td>
                  </tr>
                  <tr>
                    <td style="padding:22px 28px 0 28px;">
                      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background-color:#FCEFD5;border-left:4px solid #C97B1E;border-radius:0 8px 8px 0;">
                        <tr>
                          <td style="padding:12px 16px;font-size:13px;line-height:1.75;color:#7A4710;">{warning}</td>
                        </tr>
                      </table>
                    </td>
                  </tr>
                  <tr>
                    <td style="padding:26px 28px 0 28px;">
                      <div style="border-top:1px dashed #D9CEB8;height:1px;line-height:1px;font-size:0;">&nbsp;</div>
                    </td>
                  </tr>
                  <tr>
                    <td style="padding:16px 28px 26px 28px;">
                      <div style="font-size:12px;line-height:1.7;color:#6A6053;">这封邮件由系统自动发送，请勿直接回复。</div>
                    </td>
                  </tr>
                </table>
              </div>
            </td>
          </tr>
          <tr>
            <td align="center" style="padding:16px 8px 0 8px;">
              <div style="font-family:{_FONT_MONO};font-size:10px;line-height:1.6;letter-spacing:1.2px;color:#8A8172;">{safe_brand} · {safe_tagline}</div>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>
"""


def build_code_email(
    settings: Settings,
    to_email: str,
    code: str,
    purpose: str,
    *,
    ttl_seconds: int | None = None,
) -> EmailMessage:
    """Build the multipart (plain + HTML + inline mascot) verification email."""
    label = PURPOSE_LABELS.get(purpose, "验证")
    ttl_minutes = max(1, (ttl_seconds or settings.email_code_ttl_seconds) // 60)
    subject = f"【{EMAIL_BRAND}】{label}验证码"

    message = EmailMessage()
    message["Subject"] = subject
    raw_from = settings.smtp_from or settings.smtp_username
    display_name, from_addr = parseaddr(raw_from)
    if from_addr:
        message["From"] = formataddr((display_name or EMAIL_BRAND, from_addr))
    else:
        message["From"] = raw_from
    message["To"] = to_email

    message.set_content(render_code_email_text(code, purpose, ttl_minutes))
    message.add_alternative(render_code_email_html(code, purpose, ttl_minutes), subtype="html")

    html_part = message.get_body(preferencelist=("html",))
    if html_part is not None and EMAIL_MASCOT_PATH.exists():
        html_part.add_related(
            EMAIL_MASCOT_PATH.read_bytes(),
            "image",
            "png",
            cid=f"<{EMAIL_MASCOT_CID}>",
            filename=EMAIL_MASCOT_PATH.name,
            disposition="inline",
        )
    return message


def _send_smtp(settings: Settings, message: EmailMessage) -> None:
    if settings.smtp_use_ssl:
        client: smtplib.SMTP = smtplib.SMTP_SSL(settings.smtp_host, settings.smtp_port, timeout=10)
    else:
        client = smtplib.SMTP(settings.smtp_host, settings.smtp_port, timeout=10)
    try:
        if settings.smtp_starttls and not settings.smtp_use_ssl:
            client.starttls()
        if settings.smtp_username:
            client.login(settings.smtp_username, settings.smtp_password)
        client.send_message(message)
    finally:
        try:
            client.quit()
        except Exception:  # noqa: BLE001
            pass


async def send_code_email(
    settings: Settings,
    to_email: str,
    code: str,
    purpose: str,
    *,
    ttl_seconds: int | None = None,
) -> bool:
    """Send a verification code. Returns False when it was only logged."""
    if not settings.smtp_host:
        logger.warning(
            "SMTP 未配置，验证码仅写日志: email=%s purpose=%s code=%s", to_email, purpose, code
        )
        return False
    try:
        message = build_code_email(settings, to_email, code, purpose, ttl_seconds=ttl_seconds)
        await asyncio.to_thread(_send_smtp, settings, message)
    except Exception:  # noqa: BLE001
        logger.warning(
            "验证码邮件发送失败，改走日志: email=%s purpose=%s code=%s",
            to_email,
            purpose,
            code,
            exc_info=True,
        )
        return False
    return True


def _preview_html(purpose: str, code: str, ttl_minutes: int) -> str:
    """HTML for local browser preview: inline the mascot as a data URI."""
    rendered = render_code_email_html(code, purpose, ttl_minutes)
    if EMAIL_MASCOT_PATH.exists():
        encoded = base64.b64encode(EMAIL_MASCOT_PATH.read_bytes()).decode("ascii")
        rendered = rendered.replace(f"cid:{EMAIL_MASCOT_CID}", f"data:image/png;base64,{encoded}")
    return rendered


def _main() -> None:
    import argparse

    parser = argparse.ArgumentParser(description="Render a verification email HTML preview.")
    parser.add_argument("--purpose", default="login", choices=sorted(PURPOSE_LABELS))
    parser.add_argument("--code", default="145896")
    parser.add_argument("--ttl-minutes", type=int, default=10)
    parser.add_argument("--out", required=True, help="output HTML file path")
    args = parser.parse_args()
    Path(args.out).write_text(
        _preview_html(args.purpose, args.code, args.ttl_minutes), encoding="utf-8"
    )
    print(f"wrote {args.out}")


if __name__ == "__main__":
    _main()

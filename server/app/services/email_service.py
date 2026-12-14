from __future__ import annotations

import asyncio
import logging
import smtplib
from email.message import EmailMessage

from app.core.config import Settings

logger = logging.getLogger(__name__)

PURPOSE_LABELS = {"login": "登录", "register": "注册", "reset": "重置密码", "claim": "设备认领"}


def _send_smtp(settings: Settings, to_email: str, subject: str, body: str) -> None:
    message = EmailMessage()
    message["Subject"] = subject
    message["From"] = settings.smtp_from or settings.smtp_username
    message["To"] = to_email
    message.set_content(body)

    if settings.smtp_use_ssl:
        client: smtplib.SMTP = smtplib.SMTP_SSL(
            settings.smtp_host, settings.smtp_port, timeout=10
        )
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
    label = PURPOSE_LABELS.get(purpose, "验证")
    ttl_minutes = max(1, (ttl_seconds or settings.email_code_ttl_seconds) // 60)
    subject = f"【智能水杯】{label}验证码"
    body = (
        f"你的{label}验证码是：{code}\n"
        f"{ttl_minutes} 分钟内有效。如非本人操作请忽略本邮件。\n"
    )

    if not settings.smtp_host:
        logger.warning(
            "SMTP 未配置，验证码仅写日志: email=%s purpose=%s code=%s", to_email, purpose, code
        )
        return False
    try:
        await asyncio.to_thread(_send_smtp, settings, to_email, subject, body)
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

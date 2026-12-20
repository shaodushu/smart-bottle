from __future__ import annotations

import base64
from email.message import EmailMessage

import pytest

from app.core.config import Settings
from app.services import email_service
from app.services.email_service import (
    EMAIL_MASCOT_CID,
    build_code_email,
    render_code_email_html,
    render_code_email_text,
    send_code_email,
)


def _settings(**overrides) -> Settings:
    return Settings(
        smtp_host="smtp.example.com",
        smtp_username="bot@example.com",
        smtp_from="bot@example.com",
        **overrides,
    )


def test_build_code_email_is_multipart_with_text_html_and_inline_mascot():
    message = build_code_email(_settings(), "owner@test.dev", "145896", "login")

    assert message["Subject"] == "【喝一杯水】登录验证码"
    assert message["From"] == "喝一杯水 <bot@example.com>"
    assert message["To"] == "owner@test.dev"
    assert message.is_multipart()
    assert message.get_content_type() == "multipart/alternative"

    plain = message.get_body(preferencelist=("plain",))
    html_part = message.get_body(preferencelist=("html",))
    assert plain is not None and html_part is not None
    assert plain.get_content_type() == "text/plain"
    assert html_part.get_content_type() == "text/html"

    plain_text = plain.get_content()
    assert "登录验证码是：145896" in plain_text
    assert "10 分钟" in plain_text

    html_text = html_part.get_content()
    assert "145896" in html_text
    assert "你的登录验证码" in html_text
    assert f"cid:{EMAIL_MASCOT_CID}" in html_text
    assert "<script" not in html_text

    images = [part for part in message.walk() if part.get_content_type() == "image/png"]
    assert len(images) == 1
    image = images[0]
    assert image.get_content_disposition() == "inline"
    assert image["Content-ID"] == f"<{EMAIL_MASCOT_CID}>"
    payload = image.get_payload(decode=True)
    assert payload is not None and payload[:8] == b"\x89PNG\r\n\x1a\n"


def test_ttl_minutes_drives_copy_and_ttl_seconds_override():
    message = build_code_email(
        _settings(email_code_ttl_seconds=600), "owner@test.dev", "654321", "claim", ttl_seconds=300
    )
    html_text = message.get_body(preferencelist=("html",)).get_content()
    plain_text = message.get_body(preferencelist=("plain",)).get_content()

    assert "你的设备认领码" in html_text
    assert "5</span> 分钟" in html_text
    assert "有效期 5 分钟" in plain_text
    assert "10 分钟" not in plain_text


def test_code_is_html_escaped():
    html_text = render_code_email_html("<b>123</b>", "login", 10)
    assert "<b>123</b>" not in html_text
    assert "&lt;b&gt;123&lt;/b&gt;" in html_text


def test_unknown_purpose_falls_back_to_generic_copy():
    html_text = render_code_email_html("111111", "mystery", 10)
    plain_text = render_code_email_text("111111", "mystery", 10)
    assert "你的验证验证码" in html_text
    assert "你的验证验证码是：111111" in plain_text


def test_admin_login_purpose_has_backend_copy():
    message = build_code_email(_settings(), "admin@test.dev", "147258", "admin_login")
    assert message["Subject"] == "【喝一杯水】管理员登录验证码"
    html_text = message.get_body(preferencelist=("html",)).get_content()
    plain_text = message.get_body(preferencelist=("plain",)).get_content()
    assert "你的管理员登录验证码" in html_text
    assert "设备管理后台" in html_text
    assert "你的管理员登录验证码是：147258" in plain_text
    assert "设备管理后台" in plain_text


@pytest.mark.asyncio
async def test_send_code_email_passes_message_to_smtp(monkeypatch):
    sent: list[EmailMessage] = []

    def fake_send_smtp(settings, message):
        sent.append(message)

    monkeypatch.setattr(email_service, "_send_smtp", fake_send_smtp)
    settings = _settings()

    ok = await send_code_email(settings, "owner@test.dev", "222333", "login")

    assert ok is True
    assert len(sent) == 1
    assert sent[0]["To"] == "owner@test.dev"
    assert sent[0].get_body(preferencelist=("html",)).get_content().find("222333") != -1


@pytest.mark.asyncio
async def test_send_code_email_failure_returns_false(monkeypatch):
    def boom(settings, message):
        raise RuntimeError("smtp down")

    monkeypatch.setattr(email_service, "_send_smtp", boom)

    ok = await send_code_email(_settings(), "owner@test.dev", "222333", "login")

    assert ok is False


@pytest.mark.asyncio
async def test_send_code_email_without_host_only_logs(caplog):
    settings = Settings(smtp_host="")
    with caplog.at_level("WARNING"):
        ok = await send_code_email(settings, "owner@test.dev", "222333", "login")
    assert ok is False
    assert "222333" in caplog.text


def test_inline_mascot_is_attached_without_external_url():
    message = build_code_email(_settings(), "owner@test.dev", "145896", "login")
    html_text = message.get_body(preferencelist=("html",)).get_content()
    assert "http://" not in html_text
    assert "https://" not in html_text
    assert 'src="cid:' in html_text
    # 内嵌图确实能解析为 PNG（不依赖外部 URL / 远程图片）。
    images = [p for p in message.walk() if p.get_content_type() == "image/png"]
    assert len(images) == 1
    assert base64.b64encode(images[0].get_payload(decode=True)).decode("ascii").startswith("iVBOR")

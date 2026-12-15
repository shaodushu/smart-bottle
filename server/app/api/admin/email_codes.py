from __future__ import annotations

from fastapi import APIRouter, Depends, Query
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_session, require_admin
from app.core.time import utcnow
from app.db.models import EmailCode

router = APIRouter(
    prefix="/api/v1/admin/email-codes",
    tags=["admin-email-codes"],
    dependencies=[Depends(require_admin)],
)


@router.get("")
async def list_email_codes(
    limit: int = Query(default=50, ge=1, le=200),
    email: str | None = Query(default=None),
    session: AsyncSession = Depends(get_session),
) -> list[dict]:
    """临时测试用：查看最近的邮箱验证码发送记录（含明文验证码）。

    明文验证码只用于本地/测试环境排查登录问题；正式上线前应移除该字段与页面。
    """
    stmt = select(EmailCode).order_by(EmailCode.id.desc()).limit(limit)
    if email and email.strip():
        stmt = (
            select(EmailCode)
            .where(EmailCode.email == email.strip().lower())
            .order_by(EmailCode.id.desc())
            .limit(limit)
        )
    rows = (await session.execute(stmt)).scalars().all()
    now = utcnow()
    result: list[dict] = []
    for row in rows:
        if row.consumed_at is not None:
            status = "used"
        elif row.expires_at <= now:
            status = "expired"
        else:
            status = "valid"
        result.append(
            {
                "id": row.id,
                "email": row.email,
                "purpose": row.purpose,
                "code": row.code_plain,
                "status": status,
                "attempts": row.attempts,
                "expires_at": row.expires_at,
                "consumed_at": row.consumed_at,
                "created_at": row.created_at,
                "requested_ip": row.requested_ip,
            }
        )
    return result

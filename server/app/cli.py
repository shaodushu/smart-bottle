from __future__ import annotations

import argparse
import asyncio

from sqlalchemy import select

from app.core.config import get_settings
from app.db.models import AdminUser
from app.db.seed import normalize_admin_email
from app.db.session import create_engine, create_session_factory


async def set_admin_email(email: str, username: str) -> None:
    settings = get_settings()
    try:
        normalized = normalize_admin_email(email)
    except RuntimeError as exc:
        raise SystemExit(str(exc)) from exc
    engine = create_engine(settings)
    factory = create_session_factory(engine)
    async with factory() as session:
        user = await session.scalar(
            select(AdminUser)
            .where(AdminUser.username == username.strip().lower())
            .order_by(AdminUser.id)
            .limit(1)
        )
        if user is None:
            raise SystemExit(f"管理员不存在：{username}")
        user.email = normalized
        user.failed_login_count = 0
        user.locked_until = None
        await session.commit()
    await engine.dispose()
    print(f"已更新管理员 {username} 的登录邮箱：{normalized}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Smart bottle backend CLI")
    sub = parser.add_subparsers(dest="command", required=True)
    set_email = sub.add_parser("set-admin-email", help="更新管理员登录邮箱并解除登录锁定")
    set_email.add_argument("--email", required=True)
    set_email.add_argument("--username", default="admin")
    args = parser.parse_args()
    if args.command == "set-admin-email":
        asyncio.run(set_admin_email(args.email, args.username))


if __name__ == "__main__":
    main()

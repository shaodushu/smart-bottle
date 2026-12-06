from __future__ import annotations

import argparse
import asyncio

from sqlalchemy import select

from app.core.config import get_settings
from app.core.security import hash_password
from app.db.models import AdminUser
from app.db.session import create_engine, create_session_factory


async def reset_admin_password(username: str, password: str) -> None:
    settings = get_settings()
    if len(password) < 12:
        raise SystemExit("密码必须至少 12 位")
    engine = create_engine(settings)
    factory = create_session_factory(engine)
    async with factory() as session:
        user = await session.scalar(select(AdminUser).where(AdminUser.username == username.lower()))
        if user is None:
            raise SystemExit(f"管理员不存在：{username}")
        user.password_hash = hash_password(password)
        user.failed_login_count = 0
        user.locked_until = None
        await session.commit()
    await engine.dispose()
    print(f"已重置管理员 {username} 的密码")


def main() -> None:
    parser = argparse.ArgumentParser(description="Smart bottle backend CLI")
    sub = parser.add_subparsers(dest="command", required=True)
    reset = sub.add_parser("reset-admin-password", help="重置管理员密码")
    reset.add_argument("--username", required=True)
    reset.add_argument("--password", required=True)
    args = parser.parse_args()
    if args.command == "reset-admin-password":
        asyncio.run(reset_admin_password(args.username, args.password))


if __name__ == "__main__":
    main()

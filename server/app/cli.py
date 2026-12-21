from __future__ import annotations

import argparse
import asyncio

from sqlalchemy import select

from app.core.config import get_settings
from app.db.models import AdminUser
from app.db.seed import ensure_admin_by_email, normalize_admin_email
from app.db.session import create_engine, create_session_factory, init_db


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


async def add_admins(emails: list[str], display_name: str = "") -> None:
    settings = get_settings()
    normalized: list[str] = []
    for raw in emails:
        for item in raw.split(","):
            value = item.strip()
            if not value:
                continue
            try:
                email = normalize_admin_email(value)
            except RuntimeError as exc:
                raise SystemExit(str(exc)) from exc
            if email not in normalized:
                normalized.append(email)
    if not normalized:
        raise SystemExit("至少提供一个管理员邮箱")
    if display_name and len(normalized) > 1:
        raise SystemExit("--display-name 仅支持单个邮箱")

    engine = create_engine(settings)
    factory = create_session_factory(engine)
    try:
        await init_db(engine)
        async with factory() as session:
            for email in normalized:
                existed = await session.scalar(
                    select(AdminUser.id).where(AdminUser.email == email).limit(1)
                )
                user, changed = await ensure_admin_by_email(
                    session, email, display_name=display_name or None
                )
                if existed is None:
                    state = "已添加"
                elif changed:
                    state = "已更新"
                else:
                    state = "已存在"
                print(f"{state}管理员：{email}（username={user.username}）")
    finally:
        await engine.dispose()


def main() -> None:
    parser = argparse.ArgumentParser(description="Smart bottle backend CLI")
    sub = parser.add_subparsers(dest="command", required=True)
    set_email = sub.add_parser("set-admin-email", help="更新管理员登录邮箱并解除登录锁定")
    set_email.add_argument("--email", required=True)
    set_email.add_argument("--username", default="admin")
    add_admin = sub.add_parser("add-admin", help="添加/启用管理员邮箱（幂等）")
    add_admin.add_argument(
        "--email",
        action="append",
        required=True,
        help="管理员邮箱，可重复或逗号分隔",
    )
    add_admin.add_argument("--display-name", default="")
    args = parser.parse_args()
    if args.command == "set-admin-email":
        asyncio.run(set_admin_email(args.email, args.username))
    elif args.command == "add-admin":
        asyncio.run(add_admins(args.email, args.display_name))


if __name__ == "__main__":
    main()

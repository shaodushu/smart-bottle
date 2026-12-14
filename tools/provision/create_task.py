#!/usr/bin/env python3
"""Create a provisioning task and export its identity to a local task file.

    python tools/provision/create_task.py --device-id cam-0001 --model smart-bottle-s3

The task file contains the device's MQTT password and activation token. It is
written with mode 0600 under ~/.config/smart-bottle/tasks/ by default and must
never be committed.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from common import (
    EXIT_OK,
    EXIT_USAGE,
    Identity,
    ToolError,
    create_admin_task,
    fetch_task,
    load_station_config,
    log,
    pair_station,
    register_secret,
    resolve,
    resolve_station_key,
    save_task_file,
    warn,
)


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="创建后台烧录任务并导出本地任务文件")
    parser.add_argument("--device-id", required=True, help="设备 ID / SN，如 cam-0001")
    parser.add_argument("--model", default="smart-bottle-s3", help="设备型号")
    parser.add_argument("--name", help="设备显示名")
    parser.add_argument("--wifi-ssid", help="可选：写入设备的 Wi-Fi SSID（工位/实验室）")
    parser.add_argument("--wifi-pass", help="可选：写入设备的 Wi-Fi 密码")
    parser.add_argument("--firmware-version", help="期望固件版本")
    parser.add_argument("--rework", action="store_true", help="重工：已有 active 设备重新烧录")
    parser.add_argument("--api-base", help="后台地址")
    parser.add_argument("--admin-user", help="管理员用户名，默认 admin")
    parser.add_argument("--admin-password", help="管理员密码（或 SB_ADMIN_PASSWORD）")
    parser.add_argument("--station-key", help="工位 Key，用于导出 identity")
    parser.add_argument("--output", help="任务文件路径，默认 ~/.config/smart-bottle/tasks/<task>.json")
    parser.add_argument("--no-task-file", action="store_true", help="只创建任务，不导出 identity")
    parser.add_argument("--dry-run", action="store_true", help="只打印请求，不调用后台")
    parser.add_argument("--config", help="工位配置，默认 ~/.config/smart-bottle/station.toml")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    try:
        config = load_station_config(args.config)
        api_base = str(
            resolve(args.api_base, "SB_API_BASE", config, "api_base", "http://127.0.0.1:8080")
        ).rstrip("/")
        admin_user = str(
            resolve(args.admin_user, "SB_ADMIN_USER", config, "admin_user", "admin")
        )
        admin_password = str(
            resolve(args.admin_password, "SB_ADMIN_PASSWORD", config, "admin_password", "") or ""
        )
        station_key = resolve_station_key(
            args.station_key, api_base, config, args.config, auto_pair=False
        )
        register_secret(admin_password)
        register_secret(station_key)
        register_secret(args.wifi_pass)

        payload = {
            "device_id": args.device_id,
            "model": args.model,
            "rework": bool(args.rework),
        }
        for key, value in (
            ("name", args.name),
            ("wifi_ssid", args.wifi_ssid),
            ("wifi_pass", args.wifi_pass),
            ("firmware_version", args.firmware_version),
        ):
            if value:
                payload[key] = value

        if args.dry_run:
            log(f"dry-run: POST {api_base}/api/v1/admin/provisioning/tasks")
            log(f"dry-run: payload={payload}")
            log("dry-run: 未调用后台、未写任务文件")
            return EXIT_OK

        if not admin_password:
            raise ToolError("需要管理员密码：--admin-password / SB_ADMIN_PASSWORD / station.toml")

        created = create_admin_task(
            api_base,
            username=admin_user,
            password=admin_password,
            payload=payload,
        )
        task_id = str(created.get("task_id") or "")
        if not task_id:
            raise ToolError("后台未返回 task_id")
        log(f"任务已创建: task_id={task_id} device_id={created.get('device_id')} status={created.get('status')}")

        if args.no_task_file:
            return EXIT_OK

        if not station_key:
            station_key = pair_station(api_base, config_path=args.config)
        fetched = fetch_task(api_base, station_key, task_id)
        identity = Identity.from_dict(fetched["identity"], source=f"task:{task_id}")
        identity.task_id = task_id
        output = args.output or str(
            Path("~/.config/smart-bottle/tasks").expanduser() / f"{task_id}.json"
        )
        path = save_task_file(output, task_id, fetched["identity"])
        log(f"任务文件已写入: {path} (0600，含设备凭证，勿提交/外发)")
        log(f"identity: {identity.summary()}")
        log(f"下一步: python tools/provision/flash_device.py --task-file {path} --port <serial>")
        return EXIT_OK
    except ToolError as exc:
        warn(str(exc))
        return exc.exit_code
    except KeyboardInterrupt:
        warn("已中断")
        return 130


if __name__ == "__main__":
    sys.exit(main())

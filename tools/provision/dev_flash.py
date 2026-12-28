#!/usr/bin/env python3
"""Research/dev one-shot: create a task, build, flash app + NVS.

    python tools/provision/dev_flash.py --device-id dev-mac-01 --port /dev/cu.usbmodem*

Unlike the production path this defaults to app-only flashing (bootloader and
partition table are preserved) while still rewriting the NVS identity. Use
--full when the board has never been flashed with this layout.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from common import (
    EXIT_OK,
    Identity,
    ToolError,
    create_admin_task,
    fetch_task,
    load_station_config,
    load_task_file,
    log,
    pair_station,
    register_secret,
    request_admin_code,
    resolve,
    resolve_station_key,
    warn,
)
from flash_device import run_flash


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="研发自用：预建 dev 设备并烧录 app + NVS")
    parser.add_argument("--device-id", help="dev 设备 ID，建议 dev-<name>")
    parser.add_argument("--task-file", help="复用已有任务文件，不新建后台任务")
    parser.add_argument("--model", default="smart-bottle-s3")
    parser.add_argument("--port", help="串口，默认自动识别唯一串口（macOS: /dev/cu.usbmodem*，Windows: COM*）")
    parser.add_argument("--full", action="store_true", help="整片烧录（bootloader/分区表也写）")
    parser.add_argument("--wifi-ssid", help="写入 NVS 的 Wi-Fi SSID")
    parser.add_argument("--wifi-pass", help="写入 NVS 的 Wi-Fi 密码")
    parser.add_argument("--firmware-version")
    parser.add_argument("--api-base")
    parser.add_argument("--admin-email", help="管理员登录邮箱（或 SB_ADMIN_EMAIL）")
    parser.add_argument("--admin-code", help="管理员邮箱验证码（或 SB_ADMIN_CODE）")
    parser.add_argument("--send-code", action="store_true", help="只请求发送验证码到管理员邮箱")
    parser.add_argument("--station-key")
    parser.add_argument("--station-id")
    parser.add_argument("--manifest")
    parser.add_argument("--skip-build", action="store_true")
    parser.add_argument("--yes", action="store_true", help="跳过烧录前的硬件版本确认")
    parser.add_argument("--skip-backup", action="store_true")
    parser.add_argument("--backup", help="--full 时的整片备份路径")
    parser.add_argument(
        "--before",
        choices=["usb-reset", "default-reset", "no-reset"],
        help="esptool 进入下载模式方式",
    )
    parser.add_argument("--retries", type=int, default=2)
    parser.add_argument("--no-report", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--keep-nvs", action="store_true")
    parser.add_argument("--config")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    try:
        config = load_station_config(args.config)
        api_base = str(
            resolve(args.api_base, "SB_API_BASE", config, "api_base", "http://127.0.0.1:8080")
        ).rstrip("/")
        station_key = resolve_station_key(
            args.station_key, api_base, config, args.config, auto_pair=False
        )
        admin_email = str(
            resolve(args.admin_email, "SB_ADMIN_EMAIL", config, "admin_email", "") or ""
        )
        admin_code = str(resolve(args.admin_code, "SB_ADMIN_CODE", config, "admin_code", "") or "")
        register_secret(station_key)
        register_secret(admin_code)
        register_secret(args.wifi_pass)

        if args.send_code:
            if not admin_email:
                raise ToolError("需要管理员邮箱：--admin-email / SB_ADMIN_EMAIL")
            request_admin_code(api_base, admin_email)
            log(f"验证码已发送到管理员邮箱 {admin_email}，请用 --admin-code 传入")
            return EXIT_OK

        if args.task_file:
            identity, _raw = load_task_file(args.task_file)
        else:
            if not args.device_id:
                raise ToolError("需要 --device-id 或 --task-file")
            if not args.device_id.startswith("dev-"):
                warn("dev 设备建议使用 dev- 前缀，便于从生产设备中筛出")
            if not admin_email:
                raise ToolError("需要管理员邮箱：--admin-email / SB_ADMIN_EMAIL")
            if not admin_code:
                raise ToolError("需要管理员验证码：--admin-code / SB_ADMIN_CODE")
            payload = {
                "device_id": args.device_id,
                "model": args.model,
                "firmware_version": args.firmware_version,
            }
            if args.wifi_ssid:
                payload["wifi_ssid"] = args.wifi_ssid
            if args.wifi_pass:
                payload["wifi_pass"] = args.wifi_pass
            if args.dry_run:
                log(f"dry-run: POST {api_base}/api/v1/admin/provisioning/tasks payload={payload}")
                log("dry-run: 未创建后台任务、未构建、未操作串口")
                return EXIT_OK
            if not station_key:
                station_key = pair_station(api_base, config_path=args.config)
            created = create_admin_task(
                api_base,
                email=admin_email,
                code=admin_code,
                payload=payload,
            )
            task_id = str(created.get("task_id") or "")
            if not task_id:
                raise ToolError("后台未返回 task_id")
            log(f"dev 任务已创建: task_id={task_id} device_id={created.get('device_id')}")
            fetched = fetch_task(api_base, station_key, task_id)
            identity = Identity.from_dict(fetched["identity"], source=f"task:{task_id}")
            identity.task_id = task_id

        ns = argparse.Namespace(
            mode="full" if args.full else "app",
            with_nvs=True,
            backup=args.backup,
            skip_backup=args.skip_backup,
            skip_build=args.skip_build,
            yes=args.yes,
            before=args.before,
            station_id=args.station_id,
            retries=args.retries,
            no_report=args.no_report,
            dry_run=args.dry_run,
            keep_nvs=args.keep_nvs,
            manifest=args.manifest,
            port=args.port,
        )
        return run_flash(
            identity,
            ns,
            api_base=api_base,
            station_key=station_key,
            config=config,
        )
    except ToolError as exc:
        warn(str(exc))
        return exc.exit_code
    except KeyboardInterrupt:
        warn("已中断")
        return 130


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Production-line station runner (serial, one device at a time).

    python tools/provision/flash_station.py --sn cam-0001
    python tools/provision/flash_station.py --batch sn-list.csv --labels labels.csv

Each device gets its own backend task (one device, one credential). The station
writes bootloader + partition table + NVS + boot_app0 + app in a single
write-flash, verifies by read-back, then reports the result. Labels never
contain the claim code: the user requests it in the App after the device is
online and receives it by email.
"""

from __future__ import annotations

import argparse
import csv
import os
import sys
import time
from pathlib import Path

from common import (
    EXIT_OK,
    Identity,
    ToolError,
    admin_login,
    create_admin_task,
    create_admin_task_with_session,
    fetch_task,
    load_station_config,
    list_serial_ports,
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
    parser = argparse.ArgumentParser(description="产线工位：逐台创建任务并整片烧录")
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--sn", help="单台 device_id")
    source.add_argument("--batch", help="批次清单 CSV/TXT：每行 device_id[,model[,wifi_ssid[,wifi_pass]]]")
    parser.add_argument("--model", default="smart-bottle-s3")
    parser.add_argument("--wifi-ssid")
    parser.add_argument("--wifi-pass")
    parser.add_argument("--firmware-version")
    parser.add_argument("--rework", action="store_true")
    parser.add_argument("--max", type=int, help="本次最多处理 N 台（小批试产）")
    parser.add_argument("--keep-going", action="store_true", help="单台失败后继续下一台")
    parser.add_argument("--labels", help="输出标签 CSV（不含任何密钥）")
    parser.add_argument("--port", help="串口；单台时可指定，批量时通常用 --port-prefix 自动取")
    parser.add_argument(
        "--port-prefix",
        default=None,
        help="自动取串口前缀（默认 macOS: /dev/cu.usbmodem，Windows: 所有 COM 口）",
    )
    parser.add_argument("--station-id")
    parser.add_argument("--api-base")
    parser.add_argument("--admin-email", help="管理员登录邮箱（或 SB_ADMIN_EMAIL）")
    parser.add_argument("--admin-code", help="管理员邮箱验证码（或 SB_ADMIN_CODE）")
    parser.add_argument("--send-code", action="store_true", help="只请求发送验证码到管理员邮箱")
    parser.add_argument("--station-key")
    parser.add_argument("--manifest")
    parser.add_argument("--skip-build", action="store_true")
    parser.add_argument("--before", choices=["usb-reset", "default-reset", "no-reset"])
    parser.add_argument("--retries", type=int, default=2)
    parser.add_argument("--no-report", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--config")
    return parser.parse_args(argv)


def read_batch(path: str, default_model: str) -> list[dict[str, str]]:
    candidate = Path(path).expanduser()
    if not candidate.exists():
        raise ToolError(f"批次文件不存在: {candidate}")
    rows: list[dict[str, str]] = []
    with candidate.open(newline="", encoding="utf-8-sig") as fh:
        sample = fh.read(2048)
        fh.seek(0)
        has_header = "device_id" in sample.lower()
        if has_header:
            reader = csv.DictReader(fh)
            for row in reader:
                device_id = (row.get("device_id") or row.get("sn") or "").strip()
                if not device_id or device_id.startswith("#"):
                    continue
                rows.append(
                    {
                        "device_id": device_id,
                        "model": (row.get("model") or default_model).strip(),
                        "wifi_ssid": (row.get("wifi_ssid") or "").strip(),
                        "wifi_pass": row.get("wifi_pass") or "",
                        "firmware_version": (row.get("firmware_version") or "").strip(),
                    }
                )
        else:
            reader = csv.reader(fh)
            for raw in reader:
                if not raw or not raw[0].strip() or raw[0].lstrip().startswith("#"):
                    continue
                values = [value.strip() for value in raw]
                while len(values) < 5:
                    values.append("")
                rows.append(
                    {
                        "device_id": values[0],
                        "model": values[1] or default_model,
                        "wifi_ssid": values[2],
                        "wifi_pass": values[3],
                        "firmware_version": values[4],
                    }
                )
    if not rows:
        raise ToolError("批次文件没有可用行")
    return rows


def auto_port(prefix: str) -> str:
    ports = list_serial_ports(prefix)
    if len(ports) != 1:
        pattern = prefix or ("COM" if os.name == "nt" else "/dev/cu.usbmodem")
        raise ToolError(f"需要恰好一个 {pattern}* 串口，当前: {ports or '无'}")
    return ports[0]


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
        station_id = str(resolve(args.station_id, "SB_STATION_ID", config, "station_id", "station-01"))
        register_secret(station_key)
        register_secret(admin_code)
        register_secret(args.wifi_pass)

        if args.sn:
            devices = [
                {
                    "device_id": args.sn,
                    "model": args.model,
                    "wifi_ssid": args.wifi_ssid or "",
                    "wifi_pass": args.wifi_pass or "",
                    "firmware_version": args.firmware_version or "",
                }
            ]
        else:
            devices = read_batch(args.batch, args.model)
            for row in devices:
                row["wifi_ssid"] = row["wifi_ssid"] or (args.wifi_ssid or "")
                row["wifi_pass"] = row["wifi_pass"] or (args.wifi_pass or "")
                row["firmware_version"] = row["firmware_version"] or (args.firmware_version or "")
        if args.max:
            devices = devices[: args.max]

        log(f"工位 {station_id}: {len(devices)} 台，API {api_base}")
        for row in devices:
            log(f"  - {row['device_id']} ({row['model']})")
        if args.dry_run:
            log("dry-run：未创建任务、未构建、未操作串口、未回传")
            return EXIT_OK
        if args.send_code:
            if not admin_email:
                raise ToolError("需要管理员邮箱：--admin-email / SB_ADMIN_EMAIL")
            request_admin_code(api_base, admin_email)
            log(f"验证码已发送到管理员邮箱 {admin_email}，请用 --admin-code 传入")
            return EXIT_OK
        if not admin_email:
            raise ToolError("需要管理员邮箱：--admin-email / SB_ADMIN_EMAIL")
        if not admin_code:
            raise ToolError("需要管理员验证码：--admin-code / SB_ADMIN_CODE")
        if not station_key:
            station_key = pair_station(api_base, config_path=args.config)
        # The emailed code is single use: log in once, then reuse the session
        # for every device in the batch.
        admin_opener, admin_csrf = admin_login(api_base, admin_email, admin_code)

        results: list[dict[str, str]] = []
        overall_exit = EXIT_OK
        for index, row in enumerate(devices, 1):
            device_id = row["device_id"]
            log(f"=== [{index}/{len(devices)}] {device_id} ===")
            started = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
            task_id = ""
            status = "failed"
            app_sha = ""
            error = ""
            try:
                payload = {
                    "device_id": device_id,
                    "model": row["model"],
                    "rework": bool(args.rework),
                    "firmware_version": row["firmware_version"] or None,
                }
                if row["wifi_ssid"]:
                    payload["wifi_ssid"] = row["wifi_ssid"]
                if row["wifi_pass"]:
                    payload["wifi_pass"] = row["wifi_pass"]
                payload = {key: value for key, value in payload.items() if value not in (None, "")}
                created = create_admin_task_with_session(
                    api_base, admin_opener, admin_csrf, payload
                )
                task_id = str(created.get("task_id") or "")
                if not task_id:
                    raise ToolError("后台未返回 task_id")
                fetched = fetch_task(api_base, station_key, task_id)
                identity = Identity.from_dict(fetched["identity"], source=f"task:{task_id}")
                identity.task_id = task_id
                port = args.port or auto_port(args.port_prefix)
                ns = argparse.Namespace(
                    mode="full",
                    with_nvs=True,
                    backup=None,
                    skip_backup=True,
                    skip_build=args.skip_build,
                    yes=True,
                    before=args.before,
                    station_id=station_id,
                    retries=args.retries,
                    no_report=args.no_report,
                    dry_run=False,
                    keep_nvs=False,
                    manifest=args.manifest,
                    port=port,
                )
                code = run_flash(identity, ns, api_base=api_base, station_key=station_key, config=config)
                status = "success" if code == EXIT_OK else "report_failed"
                if code != EXIT_OK:
                    overall_exit = code or 1
                app_sha = _app_sha(identity, args.manifest)
            except ToolError as exc:
                error = str(exc)
                warn(f"{device_id} 失败: {error}")
                overall_exit = exc.exit_code
            except KeyboardInterrupt:
                error = "interrupted"
                results.append(_row(device_id, task_id, status, app_sha, error, started, station_id))
                break
            results.append(_row(device_id, task_id, status, app_sha, error, started, station_id))
            if error and not args.keep_going:
                warn("已停止（加 --keep-going 可在失败后继续）")
                break

        if args.labels:
            write_labels(args.labels, results)
        success = sum(1 for row in results if row["status"] == "success")
        log(f"工位完成: {success}/{len(results)} 成功；标签={args.labels or '未输出'}")
        return overall_exit if overall_exit != EXIT_OK else (EXIT_OK if success == len(results) else 1)
    except ToolError as exc:
        warn(str(exc))
        return exc.exit_code
    except KeyboardInterrupt:
        warn("已中断")
        return 130


def _app_sha(identity: Identity, manifest_path: str | None) -> str:
    try:
        from common import artifact_paths, load_manifest, sha256_file

        path = artifact_paths(load_manifest(manifest_path or identity.model))["app"]
        return sha256_file(path) if path.exists() else ""
    except ToolError:
        return ""


def _row(device_id, task_id, status, app_sha, error, started, station_id) -> dict[str, str]:
    return {
        "device_id": device_id,
        "task_id": task_id,
        "status": status,
        "firmware_sha256": app_sha,
        "station_id": station_id,
        "time": started,
        "error": error,
    }


def write_labels(path: str, rows: list[dict[str, str]]) -> None:
    target = Path(path).expanduser()
    target.parent.mkdir(parents=True, exist_ok=True)
    with target.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(
            fh,
            fieldnames=["device_id", "task_id", "status", "firmware_sha256", "station_id", "time", "error"],
        )
        writer.writeheader()
        writer.writerows(rows)
    log(f"标签 CSV 已写入: {target}（不含认领码/密钥）")


if __name__ == "__main__":
    sys.exit(main())

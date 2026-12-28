#!/usr/bin/env python3
"""Flash one device from a backend provisioning task.

    python tools/provision/flash_device.py --task-id <id> --port /dev/cu.usbmodem*

Task source: --task-id (fetched with X-Station-Key) or --task-file (JSON
exported by create_task.py). The identity never contains the claim code; that
is emailed to the end user after the device is online and activated.

Default mode is a full flash (bootloader + partition table + NVS + boot_app0 +
app). Use --mode app for day-to-day firmware-only updates.
"""

from __future__ import annotations

import argparse
import os
import socket
import sys
import tempfile
import time
from pathlib import Path

from common import (
    EXIT_FLASH,
    EXIT_OK,
    EXIT_REPORT,
    EXIT_VERIFY,
    FlashError,
    Identity,
    ReportError,
    ToolError,
    VerifyError,
    artifact_paths,
    backup_flash,
    build_firmware,
    fetch_task,
    flash_app,
    flash_full,
    generate_nvs_image,
    load_manifest,
    load_station_config,
    load_task_file,
    log,
    report_result,
    resolve,
    resolve_station_key,
    resolve_port,
    sha256_file,
    verify_flash,
    warn,
)


def add_common_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--task-id", help="后台烧录任务 ID")
    parser.add_argument("--task-file", help="本地任务 JSON（create_task.py 导出）")
    parser.add_argument("--api-base", help="后台地址，如 http://127.0.0.1:8080")
    parser.add_argument("--station-key", help="工位 API Key（X-Station-Key）")
    parser.add_argument("--port", help="串口，默认自动识别唯一串口（macOS: /dev/cu.usbmodem*，Windows: COM*）")
    parser.add_argument("--manifest", help="型号 manifest 路径或型号名")
    parser.add_argument("--mode", choices=["full", "app", "nvs"], help="烧录范围")
    parser.add_argument(
        "--with-nvs",
        action="store_true",
        help="app 模式同时写入 NVS（研发自用需要）",
    )
    parser.add_argument("--backup", help="整片备份输出路径（full 模式建议提供）")
    parser.add_argument("--skip-backup", action="store_true", help="full 模式跳过整片备份")
    parser.add_argument("--skip-build", action="store_true", help="复用已有构建产物")
    parser.add_argument(
        "--yes",
        action="store_true",
        help="跳过烧录前的硬件版本确认（生产/自动化用）",
    )
    parser.add_argument(
        "--before",
        default=None,
        choices=["usb-reset", "default-reset", "no-reset"],
        help="esptool 进入下载模式方式，默认 usb-reset",
    )
    parser.add_argument("--station-id", help="工位名，回传结果用")
    parser.add_argument("--retries", type=int, default=2, help="烧录/校验最多重试次数（默认 2）")
    parser.add_argument("--no-report", action="store_true", help="不回传结果")
    parser.add_argument("--dry-run", action="store_true", help="只解析任务与计划，不构建/不碰串口")
    parser.add_argument("--keep-nvs", action="store_true", help="保留临时 NVS 镜像（调试用）")
    parser.add_argument("--config", help="工位配置，默认 ~/.config/smart-bottle/station.toml")


def reconnect_connection(args, config) -> tuple[str, str]:
    api_base = str(resolve(args.api_base, "SB_API_BASE", config, "api_base", "http://127.0.0.1:8080")).rstrip("/")
    needs_station_auth = bool(args.task_id or (args.task_file and not args.no_report))
    station_key = resolve_station_key(
        args.station_key,
        api_base,
        config,
        args.config,
        auto_pair=needs_station_auth,
    )
    return api_base, station_key


def resolve_identity(args, api_base: str, station_key: str) -> Identity:
    if args.task_file:
        identity, _raw = load_task_file(args.task_file)
        return identity
    if not args.task_id:
        raise ToolError("必须提供 --task-id 或 --task-file")
    if not station_key:
        raise ToolError("拉取任务需要 --station-key（或 SB_STATION_KEY / station.toml）")
    data = fetch_task(api_base, station_key, args.task_id)
    identity = Identity.from_dict(data["identity"], source=f"task:{args.task_id}")
    identity.task_id = str(data.get("task_id") or args.task_id)
    return identity


def confirm_hardware(identity: Identity, manifest: dict, args: argparse.Namespace) -> None:
    """Let the operator confirm the board variant before writing flash."""
    if getattr(args, "yes", False) or getattr(args, "dry_run", False):
        return
    if not sys.stdin.isatty():
        return
    label = manifest.get("hardware_label") or manifest["model"]
    log("")
    log(f"硬件确认: 当前任务准备烧录到【{label}】")
    log("  带摄像头一体板（旧款） = smart-bottle-s3 / 不带摄像头主控板（新款） = bottle-v2 / 独立摄像头板 = camera-v1")
    log(f"  任务 device_id={identity.device_id}，固件型号={manifest['model']}")
    try:
        answer = input("确认硬件无误请输入 y 继续，其他任意输入取消: ").strip().lower()
    except EOFError:
        answer = ""
    if answer not in ("y", "yes"):
        raise ToolError("已取消：硬件版本未确认，未构建、未操作串口")


def run_flash(
    identity: Identity,
    args: argparse.Namespace,
    *,
    api_base: str,
    station_key: str,
    config: dict,
) -> int:
    manifest = load_manifest(args.manifest or identity.model)
    if manifest["model"] != identity.model:
        raise ToolError(
            f"manifest 型号 {manifest['model']} 与任务型号 {identity.model} 不一致"
        )
    confirm_hardware(identity, manifest, args)

    mode = args.mode or manifest.get("default_mode", "full")
    manifest_before = str(manifest.get("esptool_before") or "usb-reset")
    before_explicit = bool(
        args.before
        or os.environ.get("SB_ESPTOOL_BEFORE")
        or config.get("esptool_before")
    )
    before = str(resolve(args.before, "SB_ESPTOOL_BEFORE", config, "esptool_before", manifest_before))
    station_id = str(resolve(args.station_id, "SB_STATION_ID", config, "station_id", socket.gethostname()))
    port = None if args.dry_run else resolve_port(resolve(args.port, "SB_PORT", config, "port", None))

    writes_nvs = mode in ("full", "nvs") or (mode == "app" and args.with_nvs)
    log("烧录计划:")
    log(f"  {identity.summary()}")
    log(f"  manifest={manifest['model']} ({manifest['_path']})")
    log(f"  mode={mode} with_nvs={writes_nvs} before={before} station={station_id}")
    if port:
        log(f"  port={port}")
    if args.dry_run:
        log("dry-run：未构建、未写 NVS、未操作串口、未回传")
        return EXIT_OK

    artifacts = artifact_paths(manifest)
    nvs_image: Path | None = None
    temp_dir: tempfile.TemporaryDirectory[str] | None = None
    try:
        if not args.skip_build:
            build_firmware(manifest)
        else:
            for name, path in artifacts.items():
                if not path.exists():
                    raise ToolError(f"构建产物缺失: {name} -> {path}", EXIT_FLASH)

        if writes_nvs:
            temp_dir = tempfile.TemporaryDirectory(prefix="sb-prov-")
            nvs_image = Path(temp_dir.name) / "nvs.bin"
            generate_nvs_image(identity, manifest, nvs_image)

        if mode == "full":
            if args.backup:
                backup_flash(port, manifest, Path(args.backup).expanduser(), before)
            elif not args.skip_backup:
                warn("full 模式未提供 --backup：跳过首次整片备份")

        attempts = max(0, args.retries) + 1
        last_error: Exception | None = None
        for attempt in range(1, attempts + 1):
            try:
                log(f"烧录尝试 {attempt}/{attempts}")
                if mode == "full":
                    assert nvs_image is not None
                    flash_full(port, manifest, artifacts=artifacts, nvs_image=nvs_image, before=before)
                elif mode == "nvs":
                    assert nvs_image is not None
                    _flash_nvs(port, manifest, nvs_image, before)
                else:
                    flash_app(port, manifest, artifacts=artifacts, before=before)
                    if writes_nvs:
                        _flash_nvs(port, manifest, nvs_image, before)
                verify_flash(
                    port,
                    manifest,
                    artifacts=artifacts,
                    nvs_image=nvs_image if writes_nvs else None,
                    mode=mode if mode in ("full", "nvs") else "app",
                    before=before,
                )
                last_error = None
                break
            except (FlashError, VerifyError) as exc:
                last_error = exc
                warn(str(exc))
                if before == "usb-reset" and not before_explicit:
                    before = "default-reset"
                    log("连接失败：自动切换到 default-reset（CH340/CH343 串口）重试")
                if attempt < attempts:
                    time.sleep(2)
        if last_error is not None:
            raise last_error

        app_sha = sha256_file(artifacts["app"])
        fw_version = identity.firmware_version or ""
        try:
            _report(
                args,
                api_base,
                station_key,
                identity,
                station_id,
                result="success",
                fw_version=fw_version,
                firmware_sha256=app_sha,
            )
        except ReportError as exc:
            # The device is already flashed; never flip the task to failed.
            warn(f"设备已烧录成功，但结果回传失败: {exc}")
            return EXIT_REPORT
        log(f"烧录完成: device_id={identity.device_id} fw_sha256={app_sha}")
        log("下一步：设备连 Wi-Fi 后会自动激活；用户在 App 申请认领码并在邮箱查收。")
        return EXIT_OK
    except (FlashError, VerifyError, ToolError, ReportError) as exc:
        _report_failure(args, api_base, station_key, identity, station_id, str(exc))
        raise
    finally:
        if temp_dir is not None and not args.keep_nvs:
            temp_dir.cleanup()


def _flash_nvs(port: str, manifest, nvs_image: Path, before: str) -> None:
    from common import _base_cmd, _flash_opts, _run

    offset = str(manifest["offsets"]["nvs"])
    cmd = _base_cmd(manifest, port, before, after="no-reset") + [
        "write-flash",
        "-z",
        *_flash_opts(manifest),
        offset,
        str(nvs_image),
    ]
    _run(cmd)


def _report(
    args,
    api_base: str,
    station_key: str,
    identity: Identity,
    station_id: str,
    *,
    result: str,
    fw_version: str | None = None,
    firmware_sha256: str | None = None,
    error: str | None = None,
) -> None:
    if args.no_report or not identity.task_id or not station_key:
        return
    try:
        report_result(
            api_base,
            station_key,
            identity.task_id,
            result=result,
            station_id=station_id,
            fw_version=fw_version or identity.firmware_version,
            firmware_sha256=firmware_sha256,
            error=error,
        )
    except ReportError:
        raise
    except ToolError as exc:
        raise ReportError(str(exc)) from exc


def _report_failure(args, api_base, station_key, identity, station_id, error) -> None:
    try:
        _report(
            args,
            api_base,
            station_key,
            identity,
            station_id,
            result="failed",
            error=error,
        )
    except ReportError as exc:
        warn(f"失败结果也未能回传: {exc}")


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="按后台任务烧录一台设备")
    add_common_args(parser)
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    try:
        config = load_station_config(args.config)
        api_base, station_key = reconnect_connection(args, config)
        identity = resolve_identity(args, api_base, station_key)
        return run_flash(identity, args, api_base=api_base, station_key=station_key, config=config)
    except ReportError as exc:
        warn(f"烧录结果回传失败: {exc}")
        return EXIT_REPORT
    except ToolError as exc:
        warn(str(exc))
        return exc.exit_code
    except KeyboardInterrupt:
        warn("已中断")
        return 130


if __name__ == "__main__":
    sys.exit(main())

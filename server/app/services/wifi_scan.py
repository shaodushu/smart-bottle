"""Windows 本机 WiFi 扫描（由后端代扫）。

App 进程在部分 Windows 环境下没有位置权限 / %TEMP% 写权限，直接调用
``netsh wlan show networks`` 会被系统拒绝（"need location permission /
requires elevation"）。后端进程权限正常，因此由后端执行强制扫描，App 通过
``GET /api/v1/app/wifi/networks`` 取结果。

实现：ctypes 调 wlanapi.dll 的 WlanScan 触发一次真实扫描，再用子进程
跑 ``netsh wlan show networks mode=bssid`` 并解析（GBK 解码）。
"""

from __future__ import annotations

import asyncio
import ctypes
import re
import subprocess
import sys
import time
from ctypes import wintypes

_SSID_RE = re.compile(r"^\s*SSID\s+\d+\s*:\s*(.*)$")
_SIGNAL_RE = re.compile(r"(\d{1,3})\s*%")
_BAND_RE = re.compile(r"(2\.4|5)\s*GHz")


def parse_networks(text: str) -> list[dict]:
    """把 `netsh wlan show networks mode=bssid` 输出解析成热点列表。"""
    entries: list[dict] = []
    current: str | None = None
    max_signal = 0
    band = ""

    def flush() -> None:
        nonlocal current, max_signal, band
        name = (current or "").strip()
        if name:
            entries.append(
                {
                    "ssid": name,
                    "signal": max_signal,
                    "band": band,
                    "is24g": (not band) or ("2.4" in band),
                }
            )
        current = None
        max_signal = 0
        band = ""

    for line in text.splitlines():
        m = _SSID_RE.match(line)
        if m:
            flush()
            current = m.group(1)
            continue
        if current is None:
            continue
        sig = _SIGNAL_RE.search(line)
        if sig:
            value = int(sig.group(1))
            if value > max_signal:
                max_signal = value
        bm = _BAND_RE.search(line)
        if bm:
            band = f"{bm.group(1)} GHz"
    flush()

    entries.sort(key=lambda n: (not n["is24g"], -n["signal"]))
    return entries


class _GUID(ctypes.Structure):
    _fields_ = [
        ("Data1", wintypes.DWORD),
        ("Data2", wintypes.WORD),
        ("Data3", wintypes.WORD),
        ("Data4", ctypes.c_ubyte * 8),
    ]


class _WLAN_INTERFACE_INFO(ctypes.Structure):
    _fields_ = [
        ("InterfaceGuid", _GUID),
        ("strInterfaceDescription", wintypes.WCHAR * 256),
        ("isState", wintypes.DWORD),
    ]


class _WLAN_INTERFACE_INFO_LIST(ctypes.Structure):
    _fields_ = [
        ("dwNumberOfItems", wintypes.DWORD),
        ("dwIndex", wintypes.DWORD),
        ("InterfaceInfo", _WLAN_INTERFACE_INFO * 1),
    ]


def _trigger_wlan_scan() -> None:
    """调 WlanScan 让 Windows 真正扫一轮（netsh 只读缓存，往往只有当前 5G）。"""
    try:
        wlanapi = ctypes.WinDLL("wlanapi")
        handle = wintypes.HANDLE()
        negotiated = wintypes.DWORD()
        rc = wlanapi.WlanOpenHandle(
            2, None, ctypes.byref(negotiated), ctypes.byref(handle)
        )
        if rc != 0:
            return
        try:
            plist = ctypes.POINTER(_WLAN_INTERFACE_INFO_LIST)()
            rc = wlanapi.WlanEnumInterfaces(handle, None, ctypes.byref(plist))
            if rc != 0 or not plist:
                return
            try:
                count = int(plist.contents.dwNumberOfItems)
                base = ctypes.addressof(plist.contents) + 8
                for i in range(count):
                    info = ctypes.cast(
                        base + i * (16 + 512 + 4),
                        ctypes.POINTER(_WLAN_INTERFACE_INFO),
                    ).contents
                    wlanapi.WlanScan(
                        handle,
                        ctypes.byref(info.InterfaceGuid),
                        None,
                        None,
                        None,
                    )
            finally:
                wlanapi.WlanFreeMemory(plist)
        finally:
            wlanapi.WlanCloseHandle(handle, None)
    except Exception:  # noqa: BLE001
        # 扫描触发失败不影响后续 netsh 读取（可能是缓存结果）
        return


def _read_netsh() -> str:
    try:
        proc = subprocess.run(
            ["netsh", "wlan", "show", "networks", "mode=bssid"],
            capture_output=True,
            timeout=25,
        )
    except Exception as exc:  # noqa: BLE001
        return f"netsh failed: {exc}"
    out = proc.stdout or b""
    err = proc.stderr or b""
    text = out.decode("mbcs", errors="replace")
    if not text.strip():
        text = err.decode("mbcs", errors="replace")
    return text


def scan_wifi_sync() -> dict:
    """同步执行一次扫描，返回 {"networks": [...], "error": str|None}。"""
    if sys.platform != "win32":
        return {"networks": [], "error": "only supported on Windows"}
    try:
        _trigger_wlan_scan()
        time.sleep(2.8)
        text = _read_netsh()
        networks = parse_networks(text)
        error = None
        if not networks:
            error = text.strip()[:400] or "未扫描到 WiFi"
        return {"networks": networks, "error": error}
    except Exception as exc:  # noqa: BLE001
        return {"networks": [], "error": str(exc)}


async def scan_wifi_async() -> dict:
    return await asyncio.to_thread(scan_wifi_sync)

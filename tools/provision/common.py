"""Shared helpers for smart-bottle device provisioning.

No secrets are ever printed: every value that comes from a task identity is
registered with :func:`register_secret` and scrubbed from logs/errors.

Exit codes used by the CLI entry points:
  0 success, 2 bad arguments/config, 3 serial/flash failure,
  4 verification failure, 5 result upload failure.
"""

from __future__ import annotations

import csv
import hashlib
import importlib.util
import json
import locale
import os
import re
import secrets
import shlex
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import tomllib
import urllib.error
import urllib.request
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path
from typing import Any, Iterable

EXIT_OK = 0
EXIT_USAGE = 2
EXIT_FLASH = 3
EXIT_VERIFY = 4
EXIT_REPORT = 5

_SECRETS: set[str] = set()

MANIFEST_DIR = Path(__file__).resolve().parent / "manifests"
REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_CONFIG = Path("~/.config/smart-bottle/station.toml")


class ToolError(Exception):
    def __init__(self, message: str, exit_code: int = EXIT_USAGE) -> None:
        super().__init__(redact(message))
        self.exit_code = exit_code


class FlashError(ToolError):
    def __init__(self, message: str) -> None:
        super().__init__(message, EXIT_FLASH)


class VerifyError(ToolError):
    def __init__(self, message: str) -> None:
        super().__init__(message, EXIT_VERIFY)


class ReportError(ToolError):
    def __init__(self, message: str) -> None:
        super().__init__(message, EXIT_REPORT)


def register_secret(value: str | None) -> None:
    if value and len(value) >= 4:
        _SECRETS.add(value)


def redact(text: Any) -> str:
    out = str(text)
    for secret in sorted(_SECRETS, key=len, reverse=True):
        out = out.replace(secret, "***")
    return out


def log(message: str) -> None:
    print(redact(message), flush=True)


def warn(message: str) -> None:
    print(redact(f"警告: {message}"), file=sys.stderr, flush=True)


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ToolError(message)


# ---------------------------------------------------------------------------
# Config / manifest
# ---------------------------------------------------------------------------


def load_station_config(path: str | None = None) -> dict[str, Any]:
    candidate = Path(path).expanduser() if path else DEFAULT_CONFIG.expanduser()
    if not candidate.exists():
        return {}
    try:
        with candidate.open("rb") as fh:
            data = tomllib.load(fh)
    except (OSError, tomllib.TOMLDecodeError) as exc:
        raise ToolError(f"无法读取工位配置 {candidate}: {exc}") from exc
    if not isinstance(data, dict):
        raise ToolError(f"工位配置格式错误: {candidate}")
    return data


def resolve(
    explicit: Any,
    env_name: str | None,
    config: dict[str, Any],
    key: str,
    default: Any = None,
) -> Any:
    if explicit not in (None, ""):
        return explicit
    if env_name and os.environ.get(env_name):
        return os.environ[env_name]
    if key in config and config[key] not in (None, ""):
        return config[key]
    return default


def hash_station_token(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def save_station_config(path: str | None, updates: dict[str, Any]) -> Path:
    """Merge updates into station.toml (0600) without dropping other keys."""
    target = Path(path).expanduser() if path else DEFAULT_CONFIG.expanduser()
    data: dict[str, Any] = {}
    if target.exists():
        data.update(load_station_config(str(target)))
    data.update(updates)
    lines: list[str] = []
    tables: dict[str, dict[str, Any]] = {}
    for key, value in data.items():
        if isinstance(value, dict):
            tables[key] = value
            continue
        if isinstance(value, bool):
            rendered = "true" if value else "false"
        elif isinstance(value, (int, float)):
            rendered = str(value)
        else:
            rendered = json.dumps(str(value), ensure_ascii=False)
        lines.append(f"{key} = {rendered}")
    for table, mapping in tables.items():
        lines.append("")
        lines.append(f"[{table}]")
        for key, value in mapping.items():
            rendered = json.dumps(str(value), ensure_ascii=False)
            lines.append(f"{json.dumps(str(key), ensure_ascii=False)} = {rendered}")
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.with_suffix(target.suffix + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")
    os.replace(tmp, target)
    os.chmod(target, 0o600)
    return target


def _parse_iso_timestamp(value: str) -> float | None:
    if not value:
        return None
    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00")).timestamp()
    except ValueError:
        return None


def pair_station(
    api_base: str,
    *,
    config_path: str | None = None,
    station_name: str | None = None,
) -> str:
    """Pair this computer with the backend through an admin approval click.

    The token never travels to the server: we send its SHA-256 hash and keep
    the token locally, saving it to station.toml once the admin approves.
    """
    token = secrets.token_urlsafe(32)
    register_secret(token)
    name = (station_name or socket.gethostname() or "station").strip()[:128]
    started = _http_json(
        "POST",
        f"{api_base}/api/v1/station/pair/start",
        payload={"station_name": name, "token_hash": hash_station_token(token)},
        timeout=30.0,
    )
    user_code = str(started.get("user_code") or "")
    device_code = str(started.get("device_code") or "")
    if not user_code or not device_code:
        raise ToolError("配对接口返回不完整，请确认后台已升级")
    register_secret(device_code)
    poll_interval = float(started.get("poll_interval_seconds") or 2)
    expires_ts = _parse_iso_timestamp(str(started.get("expires_at") or ""))

    log(f"未配置工位凭证，已发起配对：配对码 {user_code}（工位 {name}）")
    log("请在管理端「设备接入 → 工位」中点击「同意」，等待自动完成...")
    while True:
        if expires_ts is not None and time.time() > expires_ts + 5:
            raise ToolError("配对已过期，请重新运行命令")
        result = _http_json(
            "POST",
            f"{api_base}/api/v1/station/pair/poll",
            payload={"device_code": device_code},
            timeout=20.0,
        )
        status = str(result.get("status") or "")
        if status == "approved":
            current = load_station_config(config_path)
            config_base = str(current.get("api_base") or "").rstrip("/")
            updates: dict[str, Any] = {}
            if not config_base or config_base == api_base:
                updates["api_base"] = api_base
                updates["station_key"] = token
                if not current.get("station_id"):
                    updates["station_id"] = name[:64]
            else:
                # station.toml already belongs to another server (e.g. prod);
                # keep it intact and store this server's token separately.
                keys = current.get("station_keys")
                merged = dict(keys) if isinstance(keys, dict) else {}
                merged[api_base] = token
                updates["station_keys"] = merged
            path = save_station_config(config_path, updates)
            log(f"配对成功，工位凭证已保存到 {path} (0600)")
            return token
        if status in {"denied", "revoked"}:
            raise ToolError("配对请求被拒绝")
        if status == "expired":
            raise ToolError("配对请求已过期，请重新运行命令")
        time.sleep(max(1.0, poll_interval))


def resolve_station_key(
    explicit: Any,
    api_base: str,
    config: dict[str, Any],
    config_path: str | None = None,
    *,
    auto_pair: bool = True,
) -> str:
    """Pick the token for this api_base, ignoring tokens bound to another server."""
    explicit_base = str(api_base).rstrip("/")
    key = ""
    if explicit not in (None, ""):
        key = str(explicit)
    elif os.environ.get("SB_STATION_KEY"):
        key = os.environ["SB_STATION_KEY"]
    else:
        config_base = str(config.get("api_base") or "").rstrip("/")
        if config.get("station_key") and (
            not config_base or config_base == explicit_base
        ):
            key = str(config["station_key"])
        else:
            keys = config.get("station_keys")
            if isinstance(keys, dict):
                for base, token in keys.items():
                    if str(base).rstrip("/") == explicit_base and token:
                        key = str(token)
                        break
    if key:
        register_secret(key)
        return key
    if not auto_pair:
        return ""
    return pair_station(explicit_base, config_path=config_path)


def load_manifest(model_or_path: str) -> dict[str, Any]:
    raw = Path(model_or_path).expanduser()
    if raw.exists():
        path = raw
    else:
        path = MANIFEST_DIR / f"{model_or_path}.json"
    if not path.exists():
        raise ToolError(f"找不到型号 manifest: {path}")
    try:
        manifest = json.loads(path.read_text(encoding="utf-8-sig"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ToolError(f"manifest 解析失败 {path}: {exc}") from exc
    required = {"model", "chip", "project_dir", "build_cmd", "artifacts", "offsets", "nvs"}
    missing = required - manifest.keys()
    if missing:
        raise ToolError(f"manifest 缺少字段: {', '.join(sorted(missing))}")
    manifest["_path"] = str(path)
    return manifest


def project_dir(manifest: dict[str, Any]) -> Path:
    path = Path(manifest["project_dir"]).expanduser()
    if not path.is_absolute():
        path = REPO_ROOT / path
    return path


def platformio_core_dir() -> Path:
    """PlatformIO's package root; honour PLATFORMIO_CORE_DIR on every OS."""
    override = os.environ.get("PLATFORMIO_CORE_DIR")
    if override:
        return Path(override).expanduser()
    return Path.home() / ".platformio"


def _platformio_artifact(value: str) -> Path | None:
    """Resolve ``~/.platformio/...`` against the real PlatformIO core dir.

    Manifests were written on a Mac where PlatformIO packages live under
    ~/.platformio. Windows installs commonly set PLATFORMIO_CORE_DIR to another
    drive (this project uses F:\\platformio), so the boot_app0 path must be
    remapped instead of relying on expanduser() alone.
    """
    normalized = str(value).replace("\\", "/")
    prefix = "~/.platformio/"
    if not normalized.startswith(prefix):
        return None
    core = platformio_core_dir()
    rel = normalized[len(prefix):]
    candidate = core / rel
    if candidate.exists():
        return candidate
    # Some PlatformIO releases append a version suffix to the framework folder.
    framework = "packages/framework-arduinoespressif32/"
    if rel.startswith(framework):
        tail = rel[len(framework):]
        for package in sorted((core / "packages").glob("framework-arduinoespressif32*")):
            versioned = package / tail
            if versioned.exists():
                return versioned
    return candidate


def _module_available(name: str) -> bool:
    try:
        return importlib.util.find_spec(name) is not None
    except (ImportError, ValueError):
        return False


def split_command(value: str) -> list[str]:
    """Split an env override, keeping native paths with spaces intact."""
    candidate = Path(value).expanduser()
    if candidate.exists():
        return [str(candidate)]
    parts = shlex.split(value, posix=(os.name != "nt"))
    if os.name == "nt":
        parts = [part.strip('"') for part in parts]
    return parts


def artifact_paths(manifest: dict[str, Any]) -> dict[str, Path]:
    root = project_dir(manifest)
    out: dict[str, Path] = {}
    for key, value in manifest["artifacts"].items():
        path = Path(value).expanduser()
        if not path.is_absolute():
            path = root / path
        if not path.exists():
            fallback = _platformio_artifact(str(value))
            if fallback is not None:
                path = fallback
        out[key] = path
    return out


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


# ---------------------------------------------------------------------------
# HTTP (stdlib only, so the tool works before the project venv exists)
# ---------------------------------------------------------------------------


def _http_json(
    method: str,
    url: str,
    *,
    payload: dict[str, Any] | None = None,
    headers: dict[str, str] | None = None,
    opener: urllib.request.OpenerDirector | None = None,
    timeout: float = 20.0,
) -> dict[str, Any]:
    body = None
    if payload is not None:
        body = json.dumps(payload).encode("utf-8")
    request = urllib.request.Request(url, data=body, method=method)
    request.add_header("Accept", "application/json")
    request.add_header("User-Agent", "smart-bottle-provision/1")
    if body is not None:
        request.add_header("Content-Type", "application/json")
    for key, value in (headers or {}).items():
        request.add_header(key, value)
    try:
        open_fn = opener.open if opener is not None else urllib.request.urlopen
        with open_fn(request, timeout=timeout) as response:
            raw = response.read()
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", "replace")
        try:
            parsed = json.loads(detail)
            detail = parsed.get("detail", detail)
        except json.JSONDecodeError:
            pass
        raise ToolError(f"{method} {url} -> HTTP {exc.code}: {detail}") from exc
    except urllib.error.URLError as exc:
        raise ToolError(f"无法访问 {url}: {exc.reason}") from exc
    if not raw:
        return {}
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        raise ToolError(f"{url} 返回了非 JSON 响应") from exc
    if not isinstance(data, dict):
        raise ToolError(f"{url} 返回了意外的 JSON 类型")
    return data


def request_admin_code(api_base: str, email: str) -> None:
    """Ask the backend to mail a one-time admin login code."""
    _http_json(
        "POST",
        f"{api_base}/api/v1/admin/auth/email-code",
        payload={"email": email},
    )


def admin_login(api_base: str, email: str, code: str) -> tuple[Any, str]:
    import http.cookiejar

    jar = http.cookiejar.CookieJar()
    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))
    data = _http_json(
        "POST",
        f"{api_base}/api/v1/admin/auth/login",
        payload={"email": email, "code": code},
        opener=opener,
    )
    csrf = str(data.get("csrf_token") or "")
    if not csrf:
        raise ToolError("管理端登录失败：响应中没有 csrf_token")
    register_secret(code)
    return opener, csrf


def create_admin_task_with_session(
    api_base: str,
    opener: Any,
    csrf: str,
    payload: dict[str, Any],
) -> dict[str, Any]:
    """Create a task reusing an existing admin session (codes are single use)."""
    return _http_json(
        "POST",
        f"{api_base}/api/v1/admin/provisioning/tasks",
        payload=payload,
        headers={"X-CSRF-Token": csrf},
        opener=opener,
        timeout=60.0,
    )


def create_admin_task(
    api_base: str,
    *,
    email: str,
    code: str,
    payload: dict[str, Any],
) -> dict[str, Any]:
    opener, csrf = admin_login(api_base, email, code)
    return create_admin_task_with_session(api_base, opener, csrf, payload)


def fetch_task(api_base: str, station_key: str, task_id: str) -> dict[str, Any]:
    register_secret(station_key)
    data = _http_json(
        "GET",
        f"{api_base}/api/v1/station/provisioning/tasks/{task_id}",
        headers={"X-Station-Key": station_key},
        timeout=60.0,
    )
    identity = data.get("identity")
    if not isinstance(identity, dict):
        raise ToolError("工位接口没有返回 identity")
    _register_identity(identity)
    return data


def report_result(
    api_base: str,
    station_key: str,
    task_id: str,
    *,
    result: str,
    station_id: str | None = None,
    fw_version: str | None = None,
    firmware_sha256: str | None = None,
    error: str | None = None,
) -> dict[str, Any]:
    register_secret(station_key)
    payload: dict[str, Any] = {"result": result}
    if station_id:
        payload["station_id"] = station_id[:64]
    if fw_version:
        payload["fw_version"] = fw_version[:32]
    if firmware_sha256:
        payload["firmware_sha256"] = firmware_sha256[:64]
    if error:
        payload["error"] = redact(error)[:512]
    try:
        return _http_json(
            "POST",
            f"{api_base}/api/v1/station/provisioning/tasks/{task_id}/result",
            payload=payload,
            headers={"X-Station-Key": station_key},
            timeout=60.0,
        )
    except ToolError as exc:
        raise ReportError(str(exc)) from exc


def _register_identity(identity: dict[str, Any]) -> None:
    for key in ("mqtt_password", "activation_token", "wifi_pass"):
        register_secret(identity.get(key))


@dataclass
class Identity:
    task_id: str | None
    device_id: str
    model: str
    mqtt_username: str = ""
    mqtt_password: str = ""
    mqtt_uri: str = ""
    api_base: str = ""
    activation_token: str = ""
    wifi_ssid: str | None = None
    wifi_pass: str | None = None
    firmware_version: str | None = None
    source: str = ""
    notes: list[str] = field(default_factory=list)

    @classmethod
    def from_dict(cls, data: dict[str, Any], *, source: str = "") -> "Identity":
        device_id = str(data.get("device_id") or "").strip()
        if not device_id:
            raise ToolError("任务缺少 device_id")
        if not re.fullmatch(r"[A-Za-z0-9._:-]{3,64}", device_id):
            raise ToolError("device_id 含非法字符")
        identity = cls(
            task_id=data.get("task_id") or data.get("id"),
            device_id=device_id,
            model=str(data.get("model") or "").strip(),
            mqtt_username=str(data.get("mqtt_username") or device_id),
            mqtt_password=str(data.get("mqtt_password") or ""),
            mqtt_uri=str(data.get("mqtt_uri") or ""),
            api_base=str(data.get("api_base") or "").rstrip("/"),
            activation_token=str(data.get("activation_token") or ""),
            wifi_ssid=data.get("wifi_ssid") or None,
            wifi_pass=data.get("wifi_pass") or None,
            firmware_version=data.get("firmware_version") or None,
            source=source,
        )
        if not identity.model:
            raise ToolError("任务缺少 model")
        if not identity.activation_token:
            identity.activation_token = identity.mqtt_password
        _register_identity(identity.__dict__)
        return identity

    def summary(self) -> str:
        parts = [
            f"task={self.task_id or '-'}",
            f"device_id={self.device_id}",
            f"model={self.model}",
            f"mqtt_user={self.mqtt_username}",
            f"wifi={'set' if self.wifi_ssid else 'none'}",
            f"token={'set' if self.activation_token else 'missing'}",
        ]
        return " ".join(parts)


def load_task_file(path: str) -> tuple[Identity, dict[str, Any]]:
    candidate = Path(path).expanduser()
    try:
        data = json.loads(candidate.read_text(encoding="utf-8-sig"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ToolError(f"任务文件读取失败 {candidate}: {exc}") from exc
    if not isinstance(data, dict):
        raise ToolError("任务文件必须是 JSON object")
    raw_identity = data.get("identity") if isinstance(data.get("identity"), dict) else data
    task_id = data.get("task_id") or raw_identity.get("task_id")
    if task_id is not None and "task_id" not in raw_identity:
        raw_identity = {**raw_identity, "task_id": task_id}
    return Identity.from_dict(raw_identity, source=str(candidate)), data


def save_task_file(path: str, task_id: str, identity: dict[str, Any]) -> Path:
    target = Path(path).expanduser()
    target.parent.mkdir(parents=True, exist_ok=True)
    payload = {"task_id": task_id, "identity": identity, "saved_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}
    tmp = target.with_suffix(target.suffix + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        json.dump(payload, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    os.replace(tmp, target)
    os.chmod(target, 0o600)
    return target


# ---------------------------------------------------------------------------
# Build / NVS
# ---------------------------------------------------------------------------


def build_firmware(manifest: dict[str, Any]) -> None:
    if _use_native_pio_build(manifest):
        _build_firmware_windows(manifest)
    else:
        root = project_dir(manifest)
        cmd = manifest["build_cmd"]
        if not isinstance(cmd, list) or not cmd:
            raise ToolError("manifest build_cmd 必须是命令数组")
        log(f"构建固件: {' '.join(cmd)} (cwd={root})")
        result = subprocess.run(cmd, cwd=root)
        if result.returncode != 0:
            raise ToolError(f"固件构建失败，退出码 {result.returncode}", EXIT_FLASH)
    for name, path in artifact_paths(manifest).items():
        if not path.exists():
            raise ToolError(f"构建产物缺失: {name} -> {path}", EXIT_FLASH)


def _use_native_pio_build(manifest: dict[str, Any]) -> bool:
    """On Windows skip bash/build.sh and call PlatformIO directly."""
    return os.name == "nt" and bool(manifest.get("pio_env"))


def pio_cmd() -> list[str]:
    override = os.environ.get("PIO_BIN")
    if override:
        return split_command(override)
    for name in ("pio", "pio.exe"):
        found = shutil.which(name)
        if found:
            return [found]
    if _module_available("platformio"):
        return [sys.executable, "-m", "platformio"]
    if shutil.which("uvx"):
        return ["uvx", "--from", "platformio", "pio"]
    raise ToolError("找不到 PlatformIO（pio）。请安装 PlatformIO，或用 PIO_BIN 指定路径。")


def _build_firmware_windows(manifest: dict[str, Any]) -> None:
    root = project_dir(manifest)
    sketch = root / "sketch.ino"
    main_cpp = root / "src" / "main.cpp"
    if sketch.exists():
        main_cpp.parent.mkdir(parents=True, exist_ok=True)
        source = sketch.read_bytes()
        if not main_cpp.exists() or main_cpp.read_bytes() != source:
            shutil.copyfile(sketch, main_cpp)
            log("同步固件源码: sketch.ino -> src/main.cpp")
    env = str(manifest.get("pio_env") or manifest["model"])
    cmd = pio_cmd() + ["run", "-e", env]
    log(f"构建固件: {' '.join(cmd)} (cwd={root})")
    try:
        result = subprocess.run(cmd, cwd=root)
    except OSError as exc:
        raise ToolError(f"无法启动 PlatformIO: {exc}", EXIT_FLASH) from exc
    if result.returncode != 0:
        raise ToolError(f"固件构建失败，退出码 {result.returncode}", EXIT_FLASH)


def _nvs_generator_cmd() -> list[str]:
    override = os.environ.get("NVS_PARTITION_GEN")
    if override:
        return split_command(override)
    if shutil.which("uv"):
        # Prefer the local uv cache: provisioning often runs on an isolated
        # production-line network. generate_nvs_image() retries online if the
        # package is not cached yet.
        return [
            "uv",
            "run",
            "--offline",
            "--with",
            "esp-idf-nvs-partition-gen",
            "python",
            "-m",
            "esp_idf_nvs_partition_gen",
        ]
    if _module_available("esp_idf_nvs_partition_gen"):
        # Windows stations often have PlatformIO + esptool installed in the
        # system Python but no uv. The generator module is a small pure-Python
        # package, so reuse the running interpreter instead of requiring uv.
        return [sys.executable, "-m", "esp_idf_nvs_partition_gen"]
    raise ToolError(
        "缺少 NVS 镜像生成器。安装 esp-idf-nvs-partition-gen（pip install），"
        "或设置 NVS_PARTITION_GEN 指向 esp_idf_nvs_partition_gen 命令。"
    )


def nvs_rows(identity: Identity) -> list[list[str]]:
    rows: list[list[str]] = [["key", "type", "encoding", "value"]]

    def namespace(name: str) -> None:
        rows.append([name, "namespace", "", ""])

    def string(key: str, value: str | None) -> None:
        if value:
            rows.append([key, "data", "string", str(value)])

    if identity.wifi_ssid:
        namespace("wifi")
        string("ssid", identity.wifi_ssid)
        string("pass", identity.wifi_pass or "")

    namespace("prov")
    string("device_id", identity.device_id)
    string("mqtt_uri", identity.mqtt_uri)
    string("mqtt_user", identity.mqtt_username)
    string("mqtt_pass", identity.mqtt_password)
    string("api_base", identity.api_base)
    string("activation", identity.activation_token)

    for row in rows[1:]:
        key = row[0]
        if row[1] == "namespace":
            require(len(key) <= 15, f"NVS namespace 超过 15 字符: {key}")
        else:
            require(len(key) <= 15, f"NVS key 超过 15 字符: {key}")
            require(len(str(row[3]).encode("utf-8")) <= 4000, f"NVS 值过长: {key}")
    return rows


def generate_nvs_image(identity: Identity, manifest: dict[str, Any], out_path: Path) -> None:
    rows = nvs_rows(identity)
    size = str(manifest["nvs"]["size"])
    with tempfile.TemporaryDirectory(prefix="sb-nvs-") as tmp:
        csv_path = Path(tmp) / "nvs.csv"
        with csv_path.open("w", newline="", encoding="utf-8") as fh:
            writer = csv.writer(fh)
            writer.writerows(rows)
        cmd = _nvs_generator_cmd() + ["generate", str(csv_path), str(out_path), size]
        log(f"生成 NVS 镜像: {out_path.name} size={size} keys={len(rows) - 1}")
        # Keep bytes here: the generator's CLI output follows the Windows
        # console code page (GBK/cp936) while the parent may be running with
        # PYTHONUTF8=1. Letting subprocess decode as UTF-8 raises inside its
        # reader thread before we can report the real generator error.
        result = subprocess.run(cmd, cwd=tmp, capture_output=True)
        if result.returncode != 0 and "--offline" in cmd:
            # First run on a machine without the package in uv's cache: retry
            # once with network access. Offline-capable lines never hit this.
            online = [part for part in cmd if part != "--offline"]
            result = subprocess.run(online, cwd=tmp, capture_output=True)
    if result.returncode != 0:
        detail = _decode_output(result.stderr or result.stdout or b"").strip()
        raise ToolError(f"NVS 镜像生成失败: {detail}", EXIT_FLASH)
    expected = int(size, 0)
    actual = out_path.stat().st_size if out_path.exists() else 0
    if actual != expected:
        raise ToolError(f"NVS 镜像大小错误: {actual} != {expected}", EXIT_VERIFY)


def _decode_output(data: bytes | str) -> str:
    if isinstance(data, str):
        return data
    encodings = ["utf-8", locale.getpreferredencoding(False), "gbk", "cp936"]
    seen: set[str] = set()
    for encoding in encodings:
        if not encoding or encoding.lower() in seen:
            continue
        seen.add(encoding.lower())
        try:
            return data.decode(encoding)
        except (UnicodeDecodeError, LookupError):
            continue
    return data.decode("utf-8", "replace")


# ---------------------------------------------------------------------------
# esptool
# ---------------------------------------------------------------------------


def esptool_cmd() -> list[str]:
    override = os.environ.get("ESPTOOL")
    if override:
        return split_command(override)
    local = Path.home() / ".platformio/packages/tool-esptool/esptool"
    if local.exists():
        return [str(local)]
    for name in ("esptool", "esptool.exe"):
        found = shutil.which(name)
        if found:
            return [found]
    if _module_available("esptool"):
        return [sys.executable, "-m", "esptool"]
    if shutil.which("uvx"):
        return ["uvx", "--from", "esptool", "esptool"]
    raise ToolError("找不到 esptool；设置 ESPTOOL 或安装 esptool")


def _flash_opts(manifest: dict[str, Any]) -> list[str]:
    flash = manifest["flash"]
    return [
        "--flash-mode",
        str(flash.get("mode", "dio")),
        "--flash-freq",
        str(flash.get("freq", "80m")),
        "--flash-size",
        str(flash.get("size", "16MB")),
    ]


def _base_cmd(
    manifest: dict[str, Any],
    port: str,
    before: str,
    *,
    after: str = "watchdog-reset",
) -> list[str]:
    flash = manifest["flash"]
    cmd = esptool_cmd() + [
        "--chip",
        str(manifest["chip"]),
        "-p",
        port,
        "-b",
        str(flash.get("baud", 460800)),
    ]
    if before:
        cmd += ["--before", before]
    if after:
        cmd += ["--after", after]
    return cmd


def _run(cmd: list[str], *, timeout: float = 900.0, ok_codes: Iterable[int] = (0,)) -> None:
    log("$ " + " ".join(shlex.quote(part) for part in cmd))
    try:
        result = subprocess.run(cmd, timeout=timeout)
    except subprocess.TimeoutExpired as exc:
        raise FlashError(f"esptool 超时（{timeout:.0f}s）") from exc
    if result.returncode not in ok_codes:
        raise FlashError(f"esptool 失败，退出码 {result.returncode}")


def backup_flash(port: str, manifest: dict[str, Any], path: Path, before: str = "usb-reset") -> None:
    size = str(manifest["flash"].get("backup_bytes", "0x1000000"))
    expected = int(size, 0)
    if path.exists() and path.stat().st_size == expected:
        log(f"备份已存在，复用: {path}")
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    cmd = _base_cmd(manifest, port, before) + ["read-flash", "0", size, str(path)]
    _run(cmd)
    actual = path.stat().st_size if path.exists() else 0
    if actual != expected:
        raise FlashError(f"备份大小错误: {actual} != {expected}")
    log(f"整片备份完成: {path} sha256={sha256_file(path)}")


def flash_full(
    port: str,
    manifest: dict[str, Any],
    *,
    artifacts: dict[str, Path],
    nvs_image: Path,
    before: str,
) -> None:
    offsets = manifest["offsets"]
    pairs: list[str] = []

    def add(offset_key: str, path: Path) -> None:
        pairs.extend([str(offsets[offset_key]), str(path)])

    add("bootloader", artifacts["bootloader"])
    add("partition_table", artifacts["partition_table"])
    add("nvs", nvs_image)
    add("boot_app0", artifacts["boot_app0"])
    add("app", artifacts["app"])
    # Keep the chip in the flasher stub: resetting here would boot the new
    # firmware, whose Wi-Fi/NVS init rewrites the NVS partition before verify.
    cmd = _base_cmd(manifest, port, before, after="no-reset") + [
        "write-flash",
        "-z",
        *_flash_opts(manifest),
        *pairs,
    ]
    _run(cmd)


def flash_app(
    port: str, manifest: dict[str, Any], *, artifacts: dict[str, Path], before: str
) -> None:
    offset = str(manifest["offsets"]["app"])
    cmd = _base_cmd(manifest, port, before, after="no-reset") + [
        "write-flash",
        "-z",
        *_flash_opts(manifest),
        offset,
        str(artifacts["app"]),
    ]
    _run(cmd)


def verify_flash(
    port: str,
    manifest: dict[str, Any],
    *,
    artifacts: dict[str, Path],
    nvs_image: Path | None,
    mode: str,
    before: str = "no-reset",
) -> None:
    offsets = manifest["offsets"]
    pairs: list[str] = []

    def add(offset_key: str, path: Path) -> None:
        pairs.extend([str(offsets[offset_key]), str(path)])

    if mode == "full":
        add("bootloader", artifacts["bootloader"])
        add("partition_table", artifacts["partition_table"])
        if nvs_image is not None:
            add("nvs", nvs_image)
        add("boot_app0", artifacts["boot_app0"])
        add("app", artifacts["app"])
    elif mode == "app":
        if nvs_image is not None:
            add("nvs", nvs_image)
        add("app", artifacts["app"])
    elif mode == "nvs":
        if nvs_image is None:
            raise VerifyError("NVS 校验缺少镜像")
        add("nvs", nvs_image)
    else:
        raise VerifyError(f"未知校验模式: {mode}")
    # Native USB boards keep the stub across processes; CH340/CH343 boards
    # reset when the first esptool process closes the port, so verification
    # must use the same reset entry as the write instead of hard-coded no-reset.
    # Either path connects to the ROM/stub without booting the new app, so NVS
    # is not rewritten before verification.
    cmd = _base_cmd(manifest, port, before) + [
        "verify-flash",
        *_flash_opts(manifest),
        *pairs,
    ]
    _run(cmd)


def read_mac(port: str, manifest: dict[str, Any], before: str) -> str | None:
    cmd = esptool_cmd() + [
        "--chip",
        str(manifest["chip"]),
        "-p",
        port,
        "--before",
        before,
        "--after",
        "no-reset",
        "read-mac",
    ]
    log("$ " + " ".join(shlex.quote(part) for part in cmd))
    try:
        result = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    except (subprocess.TimeoutExpired, OSError):
        return None
    match = re.search(r"([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}", result.stdout or "")
    return match.group(0) if match else None


# ---------------------------------------------------------------------------
# Misc
# ---------------------------------------------------------------------------


def _windows_com_ports() -> list[str]:
    """Read COM ports from the registry when pyserial is unavailable."""
    try:
        import winreg
    except ImportError:
        return []
    try:
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"HARDWARE\DEVICEMAP\SERIALCOMM") as key:
            ports: list[str] = []
            index = 0
            while True:
                try:
                    _name, value, _kind = winreg.EnumValue(key, index)
                except OSError:
                    break
                if isinstance(value, str) and value:
                    ports.append(value)
                index += 1
            return sorted(set(ports))
    except OSError:
        return []


def list_serial_ports(prefix: str | None = None) -> list[str]:
    """Return candidate serial ports for the current OS.

    macOS/Linux keep the historical /dev/cu.usbmodem* behaviour; Windows uses
    pyserial when available and falls back to the registry's SERIALCOMM map.
    """
    if os.name == "nt":
        ports: list[str] = []
        try:
            from serial.tools import list_ports

            ports = [port.device for port in list_ports.comports()]
        except Exception:
            ports = []
        if not ports:
            ports = _windows_com_ports()
        if prefix:
            wanted = prefix.upper()
            ports = [port for port in ports if port.upper().startswith(wanted)]
        return sorted(set(ports))
    import glob

    pattern = f"{prefix or '/dev/cu.usbmodem'}*"
    return sorted(glob.glob(pattern))


def resolve_port(value: str | None) -> str:
    if value:
        return value
    ports = list_serial_ports()
    if len(ports) == 1:
        return ports[0]
    if not ports:
        if os.name == "nt":
            raise ToolError("找不到串口（COM 口），请用 --port 指定，例如 --port COM7")
        raise ToolError("找不到串口 /dev/cu.usbmodem*，请用 --port 指定")
    raise ToolError(f"串口不唯一，请用 --port 指定: {', '.join(ports)}")


def parse_int(value: str | int) -> int:
    if isinstance(value, int):
        return value
    return int(str(value), 0)

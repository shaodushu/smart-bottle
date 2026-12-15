#!/usr/bin/env python3
"""Posture camera validation lab (Mac camera + MediaPipe Tasks).

This is a standalone validation tool, not part of the Flutter app. It records
only landmarks/features/labels by default; no images are saved unless the user
explicitly opts in.
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import platform
import sys
import threading
import time
import urllib.request
from datetime import datetime
from pathlib import Path
from typing import Any, Optional
from urllib.parse import urlsplit, urlunsplit

import cv2
import numpy as np

from posture_features import (
    LEFT_EAR,
    LEFT_HIP,
    LEFT_SHOULDER,
    NOSE,
    RIGHT_EAR,
    RIGHT_HIP,
    RIGHT_SHOULDER,
    CalibrationConfig,
    Landmark,
    PostureBaseline,
    PostureClassification,
    PostureFeatures,
    ScoreConfig,
    STATE_NONE,
    STATE_SLOUCH,
    STATE_UPRIGHT,
    classify,
    extract_features,
    majority_vote,
    no_person_features,
    update_streak,
    baseline_is_plausible,
)

ROOT = Path(__file__).resolve().parent

FRAME_FIELDS = [
    "session_id",
    "subject_id",
    "round_idx",
    "frame_in_round",
    "ts_iso",
    "ts_mono_ms",
    "frame_idx",
    "pred",
    "score",
    "confidence",
    "low_confidence",
    "gt",
    "gt_source",
    "torso_deg",
    "shoulder_tilt_deg",
    "neck_deg",
    "head_drop_ratio",
    "face_width_ratio",
    "nose_z_rel",
    "vis_min",
    "hip_vis",
    "brightness",
    "shoulder_width_px",
    "infer_ms",
    "state_abs",
    "state_cal",
    "calibrated",
]

ROUND_FIELDS = [
    "session_id",
    "subject_id",
    "round_idx",
    "round_start_iso",
    "round_end_iso",
    "n_frames",
    "n_person",
    "n_slouch",
    "n_upright",
    "n_none",
    "round_state",
    "round_score",
    "round_confidence",
    "gt_round",
    "alert_fired",
    "slouch_streak",
    "capture_ms",
]

STATE_COLORS = {
    STATE_UPRIGHT: (0, 200, 0),
    STATE_SLOUCH: (0, 0, 220),
    STATE_NONE: (160, 160, 160),
}


def now_iso() -> str:
    return datetime.now().astimezone().isoformat(timespec="seconds")


def load_config(path: Path) -> dict[str, Any]:
    with path.open("r", encoding="utf-8") as handle:
        return json.load(handle)


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


class Session:
    def __init__(
        self,
        data_dir: Path,
        session_id: str,
        meta: dict[str, Any],
    ) -> None:
        self.id = session_id
        self.data_dir = data_dir
        self.meta = meta
        self.meta_path = data_dir / "meta" / f"{session_id}.json"
        self.frames_path = data_dir / "frames" / f"{session_id}.csv"
        self.rounds_path = data_dir / "rounds" / f"{session_id}.csv"
        self.events_path = data_dir / "events" / f"{session_id}.jsonl"
        self.log_path = data_dir / "logs" / f"{session_id}.log"
        self.video_path = data_dir / "videos" / f"{session_id}.mp4"

        for sub in ("meta", "frames", "rounds", "events", "logs", "videos"):
            (data_dir / sub).mkdir(parents=True, exist_ok=True)

        self.frames_file = self.frames_path.open(
            "w", newline="", encoding="utf-8-sig"
        )
        self.frames_writer = csv.DictWriter(
            self.frames_file,
            fieldnames=FRAME_FIELDS,
            extrasaction="ignore",
        )
        self.frames_writer.writeheader()
        self.frames_file.flush()

        self.rounds_file = self.rounds_path.open(
            "w", newline="", encoding="utf-8-sig"
        )
        self.rounds_writer = csv.DictWriter(
            self.rounds_file,
            fieldnames=ROUND_FIELDS,
            extrasaction="ignore",
        )
        self.rounds_writer.writeheader()
        self.rounds_file.flush()

        self.events_file = self.events_path.open("a", encoding="utf-8")
        self.log_file = self.log_path.open("a", encoding="utf-8")
        self.write_meta()
        self.log(f"session {session_id} started; data={data_dir}")

    def write_meta(self) -> None:
        with self.meta_path.open("w", encoding="utf-8") as handle:
            json.dump(self.meta, handle, ensure_ascii=False, indent=2)

    def log(self, message: str) -> None:
        line = f"{now_iso()} {message}"
        print(line, flush=True)
        self.log_file.write(line + "\n")
        self.log_file.flush()

    def event(self, event_type: str, data: Optional[dict] = None) -> None:
        payload = {
            "ts_iso": now_iso(),
            "type": event_type,
            "data": data or {},
        }
        self.events_file.write(
            json.dumps(payload, ensure_ascii=False) + "\n"
        )
        self.events_file.flush()

    def write_frame(self, row: dict) -> None:
        self.frames_writer.writerow(row)
        self.frames_file.flush()

    def write_round(self, row: dict) -> None:
        self.rounds_writer.writerow(row)
        self.rounds_file.flush()

    def close(self, extra_meta: Optional[dict] = None) -> None:
        if extra_meta:
            self.meta.update(extra_meta)
        self.meta["end_iso"] = now_iso()
        self.write_meta()
        for handle in (
            self.frames_file,
            self.rounds_file,
            self.events_file,
            self.log_file,
        ):
            handle.close()
        print(f"session closed: {self.meta_path}", flush=True)


def parse_args(config: dict[str, Any]) -> argparse.Namespace:
    camera_cfg = config.get("camera", {})
    model_cfg = config.get("model", {})
    round_cfg = config.get("round", {})
    output_cfg = config.get("output", {})

    parser = argparse.ArgumentParser(
        description="Posture camera validation lab (MediaPipe Tasks)"
    )
    parser.add_argument("--config", type=Path, default=ROOT / "config.json")
    parser.add_argument("--subject", default="S01")
    parser.add_argument("--operator", default="OP1")
    parser.add_argument("--camera", type=int, default=camera_cfg.get("index", 0))
    parser.add_argument(
        "--stream-url",
        default="",
        help=(
            "HTTP MJPEG/JPEG source instead of the local webcam, e.g. "
            "http://192.168.1.50/stream (ESP32-S3-CAM). Falls back to /jpg "
            "polling when OpenCV cannot demux the stream."
        ),
    )
    parser.add_argument("--width", type=int, default=camera_cfg.get("width", 1280))
    parser.add_argument("--height", type=int, default=camera_cfg.get("height", 720))
    parser.add_argument("--fps", type=int, default=camera_cfg.get("fps", 30))
    parser.add_argument("--distance", type=float, default=60.0)
    parser.add_argument("--camera-height", type=float, default=None)
    parser.add_argument("--tilt", type=float, default=None)
    parser.add_argument("--lighting", default="office")
    parser.add_argument("--glasses", action="store_true")
    parser.add_argument("--clothing", default="")
    parser.add_argument("--chair", default="")
    parser.add_argument("--desk", default="")
    parser.add_argument("--notes", default="")
    parser.add_argument(
        "--model",
        type=Path,
        default=ROOT / model_cfg.get(
            "path", "models/pose_landmarker_lite.task"
        ),
    )
    parser.add_argument(
        "--data-dir",
        type=Path,
        default=ROOT / output_cfg.get("data_dir", "data"),
    )
    parser.add_argument("--max-seconds", type=float, default=0.0)
    parser.add_argument(
        "--auto-calibrate-seconds",
        type=float,
        default=0.0,
        help="headless smoke: collect upright baseline for N seconds at start",
    )
    parser.add_argument("--no-window", action="store_true")
    parser.add_argument(
        "--check-trigger-file",
        default="",
        help=(
            "trigger file path: when it appears, start a short round immediately "
            "and tag its event with check_id (on-demand posture check)"
        ),
    )
    parser.add_argument("--check-frames", type=int, default=5)
    parser.add_argument("--check-interval", type=float, default=0.35)
    parser.add_argument(
        "--save-round-frames",
        action="store_true",
        help=(
            "save a JPEG snapshot for every round that detected a person "
            "(the App shows the latest frames)"
        ),
    )
    parser.add_argument(
        "--jpg-poll",
        action="store_true",
        help=(
            "skip OpenCV VideoCapture and poll the board's /jpg endpoint "
            "directly (recommended for ESP32-S3-CAM: FFMPEG demux can hang "
            "on its single-client MJPEG stream)"
        ),
    )
    parser.add_argument("--record-video", action="store_true")
    parser.add_argument("--save-error-frames", action="store_true")
    parser.add_argument("--no-frame-log", action="store_true")
    parser.add_argument(
        "--round-frames", type=int, default=round_cfg.get("frames", 5)
    )
    parser.add_argument(
        "--round-interval",
        type=float,
        default=round_cfg.get("interval_sec", 2.0),
    )
    parser.add_argument(
        "--auto-rounds",
        type=float,
        default=0.0,
        help=(
            "headless unattended mode: start a round every N seconds and save "
            "it without a ground-truth label (0 = off, rounds start on 'r')"
        ),
    )
    return parser.parse_args()


class FrameSource:
    """Camera frame source: either the local webcam or an HTTP JPEG stream.

    `posture_lab.py` only ever calls `read()`, `get()` for the two frame-size
    properties, and `release()`, so swapping the local `cv2.VideoCapture` for
    the ESP32-S3-CAM keeps the algorithm untouched.
    """

    def read(self) -> tuple[bool, Optional[np.ndarray]]:
        raise NotImplementedError

    def get(self, prop: int) -> float:
        raise NotImplementedError

    def release(self) -> None:
        raise NotImplementedError

    @property
    def is_stream(self) -> bool:
        return False


class VideoCaptureSource(FrameSource):
    def __init__(self, cap: cv2.VideoCapture) -> None:
        self.cap = cap

    def read(self) -> tuple[bool, Optional[np.ndarray]]:
        return self.cap.read()

    def get(self, prop: int) -> float:
        return float(self.cap.get(prop))

    def release(self) -> None:
        self.cap.release()


class JpegPollerSource(FrameSource):
    """Poll a single-JPEG endpoint (the S3 firmware's `/jpg`) in a thread.

    OpenCV's FFMPEG backend does not reliably demux
    `multipart/x-mixed-replace`, so this is the fallback (and usually the
    better choice): one HTTP GET per frame, decode with `cv2.imdecode`.
    """

    def __init__(self, jpg_url: str, fps: float) -> None:
        self.url = jpg_url
        self.period = 1.0 / max(1.0, fps)
        self._latest: Optional[np.ndarray] = None
        self._lock = threading.Lock()
        self._stop = threading.Event()
        self._width = 0
        self._height = 0
        self._thread = threading.Thread(target=self._loop, daemon=True)
        self._thread.start()

    def _fetch(self) -> Optional[np.ndarray]:
        request = urllib.request.Request(
            self.url, headers={"User-Agent": "posture-lab/1.0"}
        )
        with urllib.request.urlopen(request, timeout=5.0) as response:
            data = response.read()
        if not data:
            return None
        return cv2.imdecode(np.frombuffer(data, np.uint8), cv2.IMREAD_COLOR)

    def _loop(self) -> None:
        while not self._stop.is_set():
            started = time.monotonic()
            try:
                frame = self._fetch()
            except Exception as exc:  # network hiccup: keep the last frame
                print(f"[stream] jpg fetch failed: {exc}", file=sys.stderr)
                frame = None
            if frame is not None:
                with self._lock:
                    self._latest = frame
                    self._height, self._width = frame.shape[:2]
            elapsed = time.monotonic() - started
            self._stop.wait(max(0.0, self.period - elapsed))

    def _wait_first_frame(self, timeout: float = 20.0) -> bool:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            with self._lock:
                if self._latest is not None:
                    return True
            time.sleep(0.1)
        return False

    def read(self) -> tuple[bool, Optional[np.ndarray]]:
        with self._lock:
            if self._latest is None:
                return False, None
            return True, self._latest.copy()

    def get(self, prop: int) -> float:
        with self._lock:
            if prop == cv2.CAP_PROP_FRAME_WIDTH:
                return float(self._width)
            if prop == cv2.CAP_PROP_FRAME_HEIGHT:
                return float(self._height)
        return 0.0

    def release(self) -> None:
        self._stop.set()
        self._thread.join(timeout=2.0)

    @property
    def is_stream(self) -> bool:
        return True


def jpg_url_for(stream_url: str) -> str:
    """Map `http://host:port/stream` to the single-frame endpoint."""
    parts = urlsplit(stream_url)
    path = parts.path.rstrip("/")
    if path.endswith("/stream"):
        path = path[: -len("/stream")] + "/jpg"
    elif not path.endswith("/jpg"):
        path = f"{path}/jpg"
    return urlunsplit((parts.scheme, parts.netloc, path, parts.query, ""))


def _open_video_capture(url: str) -> Optional[cv2.VideoCapture]:
    cap = cv2.VideoCapture(url, cv2.CAP_FFMPEG)
    if not cap.isOpened():
        cap.release()
        return None
    ok, frame = cap.read()
    if not ok or frame is None:
        cap.release()
        return None
    return cap


def open_camera(args: argparse.Namespace) -> FrameSource:
    if args.stream_url:
        if getattr(args, "jpg_poll", False):
            poller = JpegPollerSource(jpg_url_for(args.stream_url), args.fps)
            if not poller._wait_first_frame():
                poller.release()
                print(
                    f"camera stream not reachable: {args.stream_url} "
                    f"(tried {jpg_url_for(args.stream_url)})",
                    file=sys.stderr,
                )
                raise SystemExit(2)
            print(f"[stream] jpg polling: {jpg_url_for(args.stream_url)}", flush=True)
            return poller
        cap = _open_video_capture(args.stream_url)
        if cap is not None:
            print(f"[stream] MJPEG via VideoCapture: {args.stream_url}", flush=True)
            return VideoCaptureSource(cap)
        print(
            f"[stream] VideoCapture could not open {args.stream_url}; "
            f"falling back to /jpg polling",
            flush=True,
        )
        poller = JpegPollerSource(jpg_url_for(args.stream_url), args.fps)
        if not poller._wait_first_frame():
            poller.release()
            print(
                f"camera stream not reachable: {args.stream_url} "
                f"(tried {jpg_url_for(args.stream_url)})",
                file=sys.stderr,
            )
            raise SystemExit(2)
        return poller

    cap = cv2.VideoCapture(
        args.camera,
        cv2.CAP_AVFOUNDATION if sys.platform == "darwin" else cv2.CAP_DSHOW,
    )
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, args.width)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, args.height)
    cap.set(cv2.CAP_PROP_FPS, args.fps)
    if not cap.isOpened():
        print(
            "camera not available: check macOS System Settings -> Privacy & "
            "Security -> Camera, and run from a local GUI session.",
            file=sys.stderr,
        )
        raise SystemExit(2)
    return VideoCaptureSource(cap)


def create_landmarker(model_path: Path):
    if not model_path.exists():
        print(
            f"model not found: {model_path}\n"
            "Run: bash download_model.sh",
            file=sys.stderr,
        )
        raise SystemExit(3)
    try:
        import mediapipe as mp
        from mediapipe.tasks import python as mp_python
        from mediapipe.tasks.python import vision
    except ImportError as error:
        print(
            f"mediapipe import failed: {error}\n"
            "Install the venv dependencies: pip install -r requirements.txt",
            file=sys.stderr,
        )
        raise SystemExit(3)

    base_options = mp_python.BaseOptions(
        model_asset_path=str(model_path)
    )
    options = vision.PoseLandmarkerOptions(
        base_options=base_options,
        running_mode=vision.RunningMode.IMAGE,
        num_poses=1,
        min_pose_detection_confidence=0.5,
        min_pose_presence_confidence=0.5,
        output_segmentation_masks=False,
    )
    landmarker = vision.PoseLandmarker.create_from_options(options)
    return landmarker, mp


def to_landmarks(result) -> Optional[list[Landmark]]:
    poses = getattr(result, "pose_landmarks", None)
    if not poses:
        return None
    pose = poses[0]
    if len(pose) < 33:
        return None
    return [
        Landmark(
            x=float(getattr(lm, "x", 0.0) or 0.0),
            y=float(getattr(lm, "y", 0.0) or 0.0),
            z=float(getattr(lm, "z", 0.0) or 0.0),
            visibility=float(getattr(lm, "visibility", 0.0) or 0.0),
            presence=float(getattr(lm, "presence", 0.0) or 0.0),
        )
        for lm in pose
    ]


def frame_brightness(frame) -> float:
    gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
    return float(gray.mean())


def _px(landmark: Landmark, width: int, height: int) -> tuple[int, int]:
    return int(landmark.x * width), int(landmark.y * height)


def draw_pose(frame, landmarks: Optional[list[Landmark]]) -> None:
    if not landmarks:
        return
    height, width = frame.shape[:2]
    pairs = [
        (LEFT_SHOULDER, RIGHT_SHOULDER),
        (LEFT_HIP, RIGHT_HIP),
        (LEFT_SHOULDER, LEFT_HIP),
        (RIGHT_SHOULDER, RIGHT_HIP),
        (LEFT_EAR, RIGHT_EAR),
        (NOSE, LEFT_SHOULDER),
        (NOSE, RIGHT_SHOULDER),
    ]
    for first, second in pairs:
        cv2.line(
            frame,
            _px(landmarks[first], width, height),
            _px(landmarks[second], width, height),
            (0, 200, 255),
            2,
        )
    for index in (
        NOSE,
        LEFT_EAR,
        RIGHT_EAR,
        LEFT_SHOULDER,
        RIGHT_SHOULDER,
        LEFT_HIP,
        RIGHT_HIP,
    ):
        cv2.circle(
            frame,
            _px(landmarks[index], width, height),
            4,
            (0, 255, 0),
            -1,
        )


def _fmt(value: Optional[float], digits: int = 1) -> str:
    if value is None:
        return "-"
    return f"{value:.{digits}f}"


def draw_hud(
    frame,
    classification: PostureClassification,
    features: PostureFeatures,
    *,
    baseline: Optional[PostureBaseline],
    calibrating: bool,
    round_active: bool,
    round_frames_count: int,
    round_total: int,
    pending_label: bool,
    current_gt: Optional[str],
    slouch_streak: int,
    infer_ms: float,
    fps: float,
    keys_line: str,
) -> None:
    height, width = frame.shape[:2]
    lines = [
        (
            f"STATE {classification.state.upper()}  "
            f"score {_fmt(classification.score, 0)}  "
            f"conf {classification.confidence:.2f}"
        ),
        (
            f"torso {_fmt(features.torso_deg)}  "
            f"neck {_fmt(features.neck_deg)}  "
            f"head_drop {_fmt(features.head_drop_ratio, 2)}"
        ),
        (
            f"shoulder_tilt {_fmt(features.shoulder_tilt_deg)}  "
            f"vis {features.vis_min:.2f}  hip_vis {features.hip_vis:.2f}  "
            f"bright {features.brightness:.0f}"
        ),
        (
            f"round {round_frames_count}/{round_total}"
            f"{' (pending label)' if pending_label else ''}"
            f"{' (capturing)' if round_active else ''}  "
            f"GT {current_gt or '-'}  streak {slouch_streak}"
        ),
        (
            f"calib {'CALIBRATING' if calibrating else ('ON' if baseline else 'OFF')}"
            f"  infer {infer_ms:.0f}ms  fps {fps:.1f}"
        ),
        keys_line,
    ]

    overlay = frame.copy()
    box_width = min(width - 20, 760)
    box_height = 24 * len(lines) + 18
    cv2.rectangle(overlay, (10, 10), (10 + box_width, 10 + box_height), (0, 0, 0), -1)
    cv2.addWeighted(overlay, 0.55, frame, 0.45, 0, frame)

    state_color = STATE_COLORS.get(classification.state, (160, 160, 160))
    for index, line in enumerate(lines):
        y = 36 + index * 24
        color = state_color if index == 0 else (235, 235, 235)
        cv2.putText(
            frame,
            line,
            (20, y),
            cv2.FONT_HERSHEY_SIMPLEX,
            0.54,
            color,
            1,
            cv2.LINE_AA,
        )


def _row_float(value: Optional[float], digits: int = 4) -> Any:
    if value is None:
        return ""
    return round(value, digits)


def build_frame_row(
    *,
    session_id: str,
    subject_id: str,
    round_idx: int,
    frame_in_round: int,
    ts_iso: str,
    ts_mono_ms: int,
    frame_idx: int,
    features: PostureFeatures,
    classification: PostureClassification,
    gt: str,
    gt_source: str,
    infer_ms: float,
    calibrated: bool,
) -> dict:
    return {
        "session_id": session_id,
        "subject_id": subject_id,
        "round_idx": round_idx,
        "frame_in_round": frame_in_round,
        "ts_iso": ts_iso,
        "ts_mono_ms": ts_mono_ms,
        "frame_idx": frame_idx,
        "pred": classification.state,
        "score": _row_float(classification.score, 1),
        "confidence": round(classification.confidence, 3),
        "low_confidence": classification.low_confidence,
        "gt": gt,
        "gt_source": gt_source,
        "torso_deg": _row_float(features.torso_deg),
        "shoulder_tilt_deg": _row_float(features.shoulder_tilt_deg),
        "neck_deg": _row_float(features.neck_deg),
        "head_drop_ratio": _row_float(features.head_drop_ratio),
        "face_width_ratio": _row_float(features.face_width_ratio),
        "nose_z_rel": _row_float(features.nose_z_rel),
        "vis_min": round(features.vis_min, 3),
        "hip_vis": round(features.hip_vis, 3),
        "brightness": round(features.brightness, 1),
        "shoulder_width_px": round(features.shoulder_width_px, 1),
        "infer_ms": round(infer_ms, 1),
        "state_abs": classification.absolute_state,
        "state_cal": classification.calibrated_state,
        "calibrated": calibrated,
    }


def _round_score(rows: list[dict], state: str) -> int:
    scores = [
        float(row["score"])
        for row in rows
        if row.get("pred") in ("upright", "slouch") and row.get("score") is not None
    ]
    if scores:
        return round(sum(scores) / len(scores))
    if state == "upright":
        return 100
    if state == "slouch":
        return 55
    return 0


def _take_check_trigger(path: Path) -> str:
    """Read & remove the check trigger file (empty/missing -> "")."""
    try:
        if not path.exists():
            return ""
        raw = path.read_text(encoding="utf-8").strip()
        path.unlink(missing_ok=True)
        return raw or "check"
    except OSError:
        return ""


def main() -> None:
    config_arg = argparse.ArgumentParser(add_help=False)
    config_arg.add_argument("--config", type=Path, default=ROOT / "config.json")
    known, _ = config_arg.parse_known_args()
    config = load_config(known.config)
    args = parse_args(config)

    score_config = ScoreConfig.from_dict(config.get("score", {}))
    calibration_config = CalibrationConfig.from_dict(
        config.get("calibration", {})
    )
    thresholds = config.get("thresholds", {})
    visibility_min = float(thresholds.get("visibility_min", 0.5))
    confidence_min = float(thresholds.get("confidence_min", 0.6))
    brightness_min = float(thresholds.get("brightness_min", 40.0))
    round_total = max(1, args.round_frames)
    round_interval = max(0.2, args.round_interval)
    check_trigger_file = (
        Path(args.check_trigger_file) if args.check_trigger_file else None
    )
    check_frames = max(1, int(args.check_frames))
    check_interval = max(0.15, float(args.check_interval))
    cur_round_total = round_total
    cur_round_interval = round_interval
    alert_streak = int(config.get("round", {}).get("alert_streak", 2))
    calib_seconds = args.auto_calibrate_seconds or float(
        config.get("calibration", {}).get("seconds", 5.0)
    )

    if args.no_window and args.max_seconds <= 0:
        print("--no-window requires --max-seconds", file=sys.stderr)
        raise SystemExit(2)

    model_path = args.model if args.model.is_absolute() else ROOT / args.model
    data_dir = args.data_dir if args.data_dir.is_absolute() else ROOT / args.data_dir
    data_dir.mkdir(parents=True, exist_ok=True)

    session_id = datetime.now().strftime("%Y%m%d-%H%M%S")
    session = Session(
        data_dir,
        session_id,
        {
            "session_id": session_id,
            "start_iso": now_iso(),
            "subject_id": args.subject,
            "operator": args.operator,
            "camera": {
                "index": -1 if args.stream_url else args.camera,
                "stream_url": args.stream_url or None,
                "requested_width": args.width,
                "requested_height": args.height,
                "requested_fps": args.fps,
            },
            "model": {
                "path": str(model_path),
                "sha256": sha256_file(model_path)
                if model_path.exists()
                else "",
            },
            "environment": {
                "python": platform.python_version(),
                "platform": platform.platform(),
                "cv2": cv2.__version__,
            },
            "args": {
                key: str(value) if isinstance(value, Path) else value
                for key, value in vars(args).items()
            },
            "score_config": score_config.__dict__,
            "calibration_config": calibration_config.__dict__,
            "thresholds": {
                "visibility_min": visibility_min,
                "confidence_min": confidence_min,
                "brightness_min": brightness_min,
            },
        },
    )

    cap = open_camera(args)
    actual_width = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
    actual_height = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
    actual_fps = float(cap.get(cv2.CAP_PROP_FPS))
    session.meta["camera"].update(
        {
            "actual_width": actual_width,
            "actual_height": actual_height,
            "actual_fps": actual_fps,
        }
    )
    session.meta["distance_cm"] = args.distance
    session.meta["camera_height_cm"] = args.camera_height
    session.meta["tilt_deg"] = args.tilt
    session.meta["lighting"] = args.lighting
    session.meta["glasses"] = args.glasses
    session.meta["clothing"] = args.clothing
    session.meta["chair"] = args.chair
    session.meta["desk"] = args.desk
    session.meta["notes"] = args.notes
    session.write_meta()
    source_desc = (
        f"stream={args.stream_url}" if args.stream_url else f"index={args.camera}"
    )
    session.log(
        f"camera {actual_width}x{actual_height}@{actual_fps:.1f} "
        f"{source_desc}; model={model_path.name}"
    )

    landmarker, mp = create_landmarker(model_path)

    record_video = args.record_video or bool(
        config.get("output", {}).get("save_video", False)
    )
    save_error_frames = args.save_error_frames or bool(
        config.get("output", {}).get("save_error_frames", False)
    )
    log_frames = not args.no_frame_log

    video_writer = None
    if record_video:
        fourcc = cv2.VideoWriter_fourcc(*"mp4v")
        video_writer = cv2.VideoWriter(
            str(session.video_path),
            fourcc,
            max(1.0, actual_fps or args.fps),
            (actual_width, actual_height),
        )
        if not video_writer.isOpened():
            session.log("video writer could not open; continuing without video")
            video_writer = None
        else:
            session.log(f"recording video: {session.video_path}")

    baseline: Optional[PostureBaseline] = None
    calibrating = False
    calib_start = 0.0
    calib_features: list[PostureFeatures] = []

    round_active = False
    round_frames: list[dict] = []
    round_idx = 0
    round_start_iso = ""
    round_next_capture = 0.0
    pending_round: Optional[dict] = None
    current_gt: Optional[str] = None
    slouch_streak = 0
    rounds_written = 0
    frames_written = 0
    alerts = 0
    auto_rounds = max(0.0, args.auto_rounds)
    auto_round_next = 0.0
    pending_check_id = ""

    frame_idx = 0
    last_ts_ms = 0
    fps_ema = 0.0
    last_loop_time = time.monotonic()
    loop_start = time.monotonic()

    keys_line = (
        "r=round  u/s/n=label  c=calib  x=clear  l=log  q=quit"
        if not args.no_window
        else "headless mode"
    )

    if args.auto_calibrate_seconds > 0:
        calibrating = True
        calib_start = time.monotonic()
        calib_features = []
        session.event(
            "calibration_start",
            {"auto": True, "seconds": calib_seconds},
        )
        session.log(
            f"auto calibration started: sit upright for {calib_seconds:.0f}s"
        )

    def start_round(
        total: int | None = None, interval: float | None = None
    ) -> None:
        nonlocal round_active, round_frames, round_idx
        nonlocal round_start_iso, round_next_capture
        nonlocal cur_round_total, cur_round_interval
        if pending_round is not None:
            session.log("cannot start a new round: label the pending round first")
            return
        cur_round_total = round_total if total is None else max(1, int(total))
        cur_round_interval = (
            round_interval if interval is None else max(0.15, float(interval))
        )
        round_idx += 1
        round_frames = []
        round_active = True
        round_start_iso = now_iso()
        round_next_capture = time.monotonic()
        session.event("round_start", {"round_idx": round_idx})
        session.log(f"round {round_idx} started ({cur_round_total} frames)")

    def label_round(gt: str) -> None:
        nonlocal pending_round, slouch_streak, rounds_written, alerts
        nonlocal current_gt
        current_gt = gt
        if pending_round is None:
            session.event("gt_changed", {"gt": gt})
            return
        summary = pending_round["summary"]
        round_score = _round_score(pending_round["rows"], summary.state)
        new_streak, alert = update_streak(
            slouch_streak, summary.state, alert_streak
        )
        slouch_streak = new_streak
        for row in pending_round["rows"]:
            row["gt"] = gt
            row["gt_source"] = "operator"
            session.write_frame(row)
            frames_written += 1
        session.write_round(
            {
                "session_id": session_id,
                "subject_id": args.subject,
                "round_idx": pending_round["round_idx"],
                "round_start_iso": pending_round["start_iso"],
                "round_end_iso": now_iso(),
                "n_frames": len(pending_round["rows"]),
                "n_person": summary.n_person,
                "n_slouch": summary.n_slouch,
                "n_upright": summary.n_upright,
                "n_none": summary.n_none,
                "round_state": summary.state,
                "round_score": round_score,
                "round_confidence": summary.confidence_label,
                "gt_round": gt,
                "alert_fired": alert,
                "slouch_streak": slouch_streak,
                "capture_ms": round(
                    (time.monotonic() - pending_round["start_mono"]) * 1000
                ),
            }
        )
        rounds_written += 1
        if alert:
            alerts += 1
            session.event(
                "alert",
                {
                    "round_idx": pending_round["round_idx"],
                    "state": summary.state,
                    "streak": slouch_streak,
                },
            )
        session.event(
            "round_labeled",
            {
                "round_idx": pending_round["round_idx"],
                "gt": gt,
                "pred": summary.state,
                "confidence": summary.confidence_label,
                "score": round_score,
                "alert": alert,
            },
        )
        session.log(
            f"round {pending_round['round_idx']} labeled gt={gt} "
            f"pred={summary.state} ({summary.confidence_label}) "
            f"streak={slouch_streak} alert={alert}"
        )
        if save_error_frames and summary.state != gt:
            error_dir = (
                data_dir
                / "error_frames"
                / session_id
                / f"round_{pending_round['round_idx']:03d}"
            )
            error_dir.mkdir(parents=True, exist_ok=True)
            for index, item in enumerate(pending_round["items"]):
                image = item.get("image")
                if image is not None:
                    cv2.imwrite(
                        str(error_dir / f"frame_{index:02d}.jpg"), image
                    )
            session.event(
                "error_frames_saved",
                {"dir": str(error_dir), "gt": gt, "pred": summary.state},
            )
        pending_round = None

    def save_pending_without_label() -> None:
        nonlocal pending_round, rounds_written, frames_written
        if pending_round is None:
            return
        gt = current_gt or ""
        for row in pending_round["rows"]:
            row["gt"] = gt
            row["gt_source"] = "operator" if gt else ""
            session.write_frame(row)
            frames_written += 1
        summary = pending_round["summary"]
        session.write_round(
            {
                "session_id": session_id,
                "subject_id": args.subject,
                "round_idx": pending_round["round_idx"],
                "round_start_iso": pending_round["start_iso"],
                "round_end_iso": now_iso(),
                "n_frames": len(pending_round["rows"]),
                "n_person": summary.n_person,
                "n_slouch": summary.n_slouch,
                "n_upright": summary.n_upright,
                "n_none": summary.n_none,
                "round_state": summary.state,
                "round_score": _round_score(pending_round["rows"], summary.state),
                "round_confidence": summary.confidence_label,
                "gt_round": gt,
                "alert_fired": False,
                "slouch_streak": slouch_streak,
                "capture_ms": round(
                    (time.monotonic() - pending_round["start_mono"]) * 1000
                ),
            }
        )
        rounds_written += 1
        session.event(
            "round_unlabeled",
            {"round_idx": pending_round["round_idx"], "gt": gt},
        )
        pending_round = None

    try:
        while True:
            ok, frame = cap.read()
            if not ok:
                session.event("camera_error")
                session.log("camera read failed; stopping")
                break

            frame = cv2.flip(frame, 1)
            height, width = frame.shape[:2]
            brightness = frame_brightness(frame)
            rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
            mp_image = mp.Image(
                image_format=mp.ImageFormat.SRGB, data=rgb
            )
            ts_ms = int((time.monotonic() - loop_start) * 1000)
            if ts_ms <= last_ts_ms:
                ts_ms = last_ts_ms + 1
            last_ts_ms = ts_ms

            infer_start = time.perf_counter()
            # Image-mode detect: every frame is classified independently.
            # (VIDEO mode's tracker could keep a ghost person after the real
            # person left, mislabelling an empty scene as slouch/upright.)
            result = landmarker.detect(mp_image)
            infer_ms = (time.perf_counter() - infer_start) * 1000

            landmarks = to_landmarks(result)
            if landmarks is None:
                features = no_person_features(brightness)
            else:
                features = extract_features(
                    landmarks,
                    image_width=width,
                    image_height=height,
                    brightness=brightness,
                    visibility_min=visibility_min,
                    confidence_min=confidence_min,
                    brightness_min=brightness_min,
                )
            classification = classify(
                features,
                score_config,
                calibration_config,
                baseline=baseline,
                confidence_min=confidence_min,
            )

            now = time.monotonic()
            dt = max(1e-3, now - last_loop_time)
            fps_ema = fps_ema * 0.9 + (1.0 / dt) * 0.1
            last_loop_time = now

            if calibrating:
                if features.person_present:
                    calib_features.append(features)
                if now - calib_start >= calib_seconds:
                    candidate = PostureBaseline.from_features(
                        calib_features
                    )
                    has_features = (
                        candidate.torso_deg is not None
                        or candidate.neck_deg is not None
                    )
                    if has_features and baseline_is_plausible(candidate):
                        baseline = candidate
                        session.event(
                            "calibration",
                            {
                                "torso_deg": candidate.torso_deg,
                                "neck_deg": candidate.neck_deg,
                                "head_drop_ratio": candidate.head_drop_ratio,
                                "shoulder_tilt_deg": candidate.shoulder_tilt_deg,
                                "frames": len(calib_features),
                            },
                        )
                        session.log(
                            "calibration baseline "
                            f"torso={_fmt(candidate.torso_deg)} "
                            f"neck={_fmt(candidate.neck_deg)} "
                            f"head_drop={_fmt(candidate.head_drop_ratio, 2)}"
                        )
                    elif has_features:
                        session.event(
                            "calibration_rejected",
                            {
                                "torso_deg": candidate.torso_deg,
                                "neck_deg": candidate.neck_deg,
                                "head_drop_ratio": candidate.head_drop_ratio,
                                "shoulder_tilt_deg": candidate.shoulder_tilt_deg,
                            },
                        )
                        session.log(
                            "calibration rejected: pose looks invalid; "
                            "check the camera view, sit upright, and retry"
                        )
                    else:
                        session.log(
                            "calibration failed: no usable upright features"
                        )
                    calibrating = False
                    calib_features = []
                    if auto_rounds > 0:
                        auto_round_next = now + auto_rounds

            if (
                check_trigger_file is not None
                and not calibrating
                and pending_round is None
                and not pending_check_id
            ):
                _check_id = _take_check_trigger(check_trigger_file)
                if _check_id:
                    pending_check_id = _check_id
                    if auto_rounds > 0:
                        auto_round_next = now + auto_rounds
                    if round_active:
                        # 正在抓一轮（刚开始几秒）→ 直接把这一轮当抽查轮次，不必再等一轮。
                        session.log(
                            f"check round requested ({_check_id[:8]}) on current round"
                        )
                    else:
                        session.log(f"check round requested ({_check_id[:8]})")
                        start_round(total=check_frames, interval=check_interval)

            if (
                auto_rounds > 0
                and not calibrating
                and not round_active
                and pending_round is None
                and now >= auto_round_next
            ):
                start_round()

            if (
                round_active
                and now >= round_next_capture
                and len(round_frames) < cur_round_total
            ):
                row = build_frame_row(
                    session_id=session_id,
                    subject_id=args.subject,
                    round_idx=round_idx,
                    frame_in_round=len(round_frames),
                    ts_iso=now_iso(),
                    ts_mono_ms=ts_ms,
                    frame_idx=frame_idx,
                    features=features,
                    classification=classification,
                    gt="",
                    gt_source="",
                    infer_ms=infer_ms,
                    calibrated=baseline is not None,
                )
                keep_image = save_error_frames or (
                    args.save_round_frames and classification.person_present
                )
                round_frames.append(
                    {
                        "row": row,
                        "item": {
                            "image": frame.copy() if keep_image else None,
                        },
                    }
                )
                round_next_capture = now + cur_round_interval
                if len(round_frames) >= cur_round_total:
                    round_check_id = pending_check_id
                    pending_check_id = ""
                    summary = majority_vote(
                        [item["row"]["pred"] for item in round_frames]
                    )
                    pending_round = {
                        "round_idx": round_idx,
                        "start_iso": round_start_iso,
                        "start_mono": now,
                        "summary": summary,
                        "rows": [item["row"] for item in round_frames],
                        "items": [item["item"] for item in round_frames],
                    }
                    round_active = False
                    round_rows = [item["row"] for item in round_frames]
                    round_score = _round_score(round_rows, summary.state)
                    snapshot_path = ""
                    if (
                        args.save_round_frames
                        and summary.n_person > 0
                        and summary.state in ("upright", "slouch")
                    ):
                        try:
                            candidates = [
                                (item["row"], item["item"].get("image"))
                                for item in round_frames
                                if item["item"].get("image") is not None
                                and item["row"].get("pred")
                                in ("upright", "slouch")
                            ]
                            if candidates:
                                best = max(
                                    candidates,
                                    key=lambda c: float(
                                        c[0].get("shoulder_width_px") or 0.0
                                    ),
                                )
                                ok_enc, encoded = cv2.imencode(".jpg", best[1])
                                if ok_enc:
                                    snap_dir = data_dir / "snapshots"
                                    snap_dir.mkdir(parents=True, exist_ok=True)
                                    snap_file = (
                                        snap_dir / f"{session_id}-r{round_idx}.jpg"
                                    )
                                    snap_file.write_bytes(encoded.tobytes())
                                    snapshot_path = str(snap_file)
                                    olds = sorted(
                                        snap_dir.glob("*.jpg"),
                                        key=lambda p: p.stat().st_mtime,
                                    )
                                    for old_file in olds[:-40]:
                                        old_file.unlink()
                        except Exception as exc:  # noqa: BLE001
                            session.log(f"snapshot save failed: {exc}")
                    session.event(
                        "round_captured",
                        {
                            "round_idx": round_idx,
                            "n_person": summary.n_person,
                            "n_slouch": summary.n_slouch,
                            "n_upright": summary.n_upright,
                            "n_none": summary.n_none,
                            "pred": summary.state,
                            "confidence": summary.confidence_label,
                            "score": round_score,
                            "snapshot": snapshot_path,
                            "check_id": round_check_id,
                        },
                    )
                    if auto_rounds > 0:
                        # Unattended mode: no operator to press u/s/n, so keep
                        # the round rows without GT and immediately line up the
                        # next one. `sb-sim bridge` forwards `round_captured`.
                        save_pending_without_label()
                        auto_round_next = now + auto_rounds
                        session.log(
                            f"round {round_idx} captured: pred={summary.state} "
                            f"({summary.confidence_label}) score={round_score}; "
                            f"auto next round in {auto_rounds:.0f}s"
                        )
                    else:
                        session.log(
                            f"round {round_idx} captured: pred={summary.state} "
                            f"({summary.confidence_label}) score={round_score}; "
                            f"press u/s/n to label GT"
                        )
            elif log_frames and not round_active:
                row = build_frame_row(
                    session_id=session_id,
                    subject_id=args.subject,
                    round_idx=-1,
                    frame_in_round=-1,
                    ts_iso=now_iso(),
                    ts_mono_ms=ts_ms,
                    frame_idx=frame_idx,
                    features=features,
                    classification=classification,
                    gt=current_gt or "",
                    gt_source="operator" if current_gt else "",
                    infer_ms=infer_ms,
                    calibrated=baseline is not None,
                )
                session.write_frame(row)
                frames_written += 1

            draw_pose(frame, landmarks)
            draw_hud(
                frame,
                classification,
                features,
                baseline=baseline,
                calibrating=calibrating,
                round_active=round_active,
                round_frames_count=len(round_frames),
                round_total=cur_round_total,
                pending_label=pending_round is not None,
                current_gt=current_gt,
                slouch_streak=slouch_streak,
                infer_ms=infer_ms,
                fps=fps_ema,
                keys_line=keys_line,
            )
            if not args.no_window:
                cv2.imshow("Posture Lab", frame)
            if video_writer is not None:
                video_writer.write(frame)

            if args.max_seconds > 0 and (time.monotonic() - loop_start) >= args.max_seconds:
                session.log("max seconds reached; stopping")
                break

            if args.no_window:
                frame_idx += 1
                continue

            key = cv2.waitKey(1) & 0xFF
            if key == ord("q"):
                break
            if key == ord("r"):
                start_round()
            elif key == ord("u"):
                label_round(STATE_UPRIGHT)
            elif key == ord("s"):
                label_round(STATE_SLOUCH)
            elif key == ord("n"):
                label_round(STATE_NONE)
            elif key == ord("c"):
                calibrating = True
                calib_start = time.monotonic()
                calib_features = []
                session.event("calibration_start")
                session.log("calibration started: sit upright for 5 seconds")
            elif key == ord("x"):
                baseline = None
                session.event("calibration_cleared")
                session.log("calibration cleared")
            elif key == ord("l"):
                log_frames = not log_frames
                session.event("frame_log_toggled", {"enabled": log_frames})
                session.log(
                    f"frame logging {'enabled' if log_frames else 'disabled'}"
                )

            frame_idx += 1

    except KeyboardInterrupt:
        session.log("interrupted by user")
    finally:
        save_pending_without_label()
        if video_writer is not None:
            video_writer.release()
        cap.release()
        try:
            landmarker.close()
        except Exception:
            pass
        if not args.no_window:
            cv2.destroyAllWindows()
        session.log(
            f"done: frames={frames_written} rounds={rounds_written} "
            f"alerts={alerts} data={data_dir}"
        )
        session.close(
            {
                "frames_written": frames_written,
                "rounds_written": rounds_written,
                "alerts": alerts,
                "slouch_streak": slouch_streak,
                "calibrated": baseline is not None,
            }
        )


if __name__ == "__main__":
    main()

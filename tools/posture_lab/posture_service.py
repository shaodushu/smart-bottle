#!/usr/bin/env python3
"""Posture inference HTTP helper for the smart-bottle-s3 firmware.

The board has no on-device pose model. On a `posture_check` MQTT command the
firmware captures one JPEG and POSTs it here; this service runs the same
MediaPipe classifier as posture_lab.py and returns a JSON result:

    POST /infer   body: image/jpeg          -> {result, score, confidence, ...}
    GET  /healthz                           -> {ok: true}

Run with the posture_lab virtualenv:

    cd tools/posture_lab
    .venv/bin/python posture_service.py --port 8090

The firmware derives the URL from its `prov/api_base` host
(`http://<host>:8090/infer`) unless NVS `prov/posture_url` overrides it.
"""

from __future__ import annotations

import argparse
import json
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import cv2
import numpy as np

import posture_lab as pl
from posture_features import (
    CalibrationConfig,
    ScoreConfig,
    classify,
    extract_features,
    no_person_features,
)

ROOT = Path(__file__).resolve().parent
MAX_IMAGE_BYTES = 2 * 1024 * 1024


class PostureEngine:
    def __init__(self, config_path: Path, model_path: Path) -> None:
        config = pl.load_config(config_path)
        self.score_config = ScoreConfig.from_dict(config.get("score", {}))
        self.calibration_config = CalibrationConfig.from_dict(
            config.get("calibration", {})
        )
        thresholds = config.get("thresholds", {})
        self.visibility_min = float(thresholds.get("visibility_min", 0.5))
        self.confidence_min = float(thresholds.get("confidence_min", 0.6))
        self.brightness_min = float(thresholds.get("brightness_min", 40.0))
        model = model_path if model_path.is_absolute() else ROOT / model_path
        self.landmarker, self.mp = pl.create_landmarker(model)
        self.lock = threading.Lock()

    def infer(self, jpeg: bytes) -> dict:
        array = np.frombuffer(jpeg, dtype=np.uint8)
        frame = cv2.imdecode(array, cv2.IMREAD_COLOR)
        if frame is None:
            raise ValueError("not a JPEG image")
        # Match posture_lab.py's camera preprocessing (mirrored view).
        frame = cv2.flip(frame, 1)
        height, width = frame.shape[:2]
        brightness = pl.frame_brightness(frame)
        rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
        mp_image = self.mp.Image(image_format=self.mp.ImageFormat.SRGB, data=rgb)
        with self.lock:
            result = self.landmarker.detect(mp_image)
        landmarks = pl.to_landmarks(result)
        if landmarks is None:
            features = no_person_features(brightness)
        else:
            features = extract_features(
                landmarks,
                image_width=width,
                image_height=height,
                brightness=brightness,
                visibility_min=self.visibility_min,
                confidence_min=self.confidence_min,
                brightness_min=self.brightness_min,
            )
        classification = classify(
            features,
            self.score_config,
            self.calibration_config,
            baseline=None,
            confidence_min=self.confidence_min,
        )
        score = (
            int(round(classification.score))
            if classification.score is not None
            else 0
        )
        return {
            "result": classification.state,
            "score": score,
            "confidence": round(float(classification.confidence), 3),
            "low_confidence": bool(classification.low_confidence),
            "brightness": round(float(brightness), 1),
            "person_present": bool(classification.person_present),
        }

    def close(self) -> None:
        try:
            self.landmarker.close()
        except Exception:
            pass


class Handler(BaseHTTPRequestHandler):
    engine: PostureEngine

    def _send_json(self, status: int, payload: dict) -> None:
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:  # noqa: N802
        if self.path.split("?", 1)[0] == "/healthz":
            self._send_json(200, {"ok": True, "service": "posture-infer"})
            return
        self._send_json(404, {"error": "not_found"})

    def do_POST(self) -> None:  # noqa: N802
        if self.path.split("?", 1)[0] != "/infer":
            self._send_json(404, {"error": "not_found"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = 0
        if length <= 0 or length > MAX_IMAGE_BYTES:
            self._send_json(422, {"error": "invalid_image_size"})
            return
        data = self.rfile.read(length)
        try:
            result = self.engine.infer(data)
        except ValueError as exc:
            self._send_json(422, {"error": str(exc)})
            return
        except Exception as exc:  # noqa: BLE001
            print(f"[posture-service] infer failed: {exc}", flush=True)
            self._send_json(500, {"error": "inference_failed"})
            return
        print(
            "[posture-service] infer "
            f"result={result['result']} score={result['score']} "
            f"conf={result['confidence']} bytes={len(data)}",
            flush=True,
        )
        self._send_json(200, result)

    def log_message(self, fmt: str, *args) -> None:
        print("[posture-service] " + fmt % args, flush=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8090)
    parser.add_argument("--config", type=Path, default=ROOT / "config.json")
    parser.add_argument(
        "--model",
        type=Path,
        default=ROOT / "models" / "pose_landmarker_lite.task",
    )
    args = parser.parse_args()

    engine = PostureEngine(args.config, args.model)
    Handler.engine = engine
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    server.daemon_threads = True
    print(
        f"[posture-service] listening http://{args.host}:{args.port} "
        "(POST /infer)",
        flush=True,
    )
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
        engine.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())

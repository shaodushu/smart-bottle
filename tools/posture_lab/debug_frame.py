"""Emit one JPEG to the requesting local development server. Never save frames."""
import sys

import cv2

if __name__ == "__main__":
    cap = cv2.VideoCapture(0, cv2.CAP_DSHOW if sys.platform == "win32" else cv2.CAP_ANY)
    try:
        for _ in range(5):
            ok, frame = cap.read()
            if ok:
                encoded, jpg = cv2.imencode(".jpg", frame)
                if encoded:
                    sys.stdout.buffer.write(jpg.tobytes())
                    break
        else:
            sys.exit(1)
    finally:
        cap.release()

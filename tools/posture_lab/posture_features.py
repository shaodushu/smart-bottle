"""Pure posture feature extraction and rule-based classification.

No MediaPipe / OpenCV imports here, so this module can be unit-tested with
synthetic landmarks and later ported to Dart.
"""

from __future__ import annotations

import math
import statistics
from dataclasses import asdict, dataclass
from typing import Iterable, Optional, Sequence

# MediaPipe Pose landmark indices.
NOSE = 0
LEFT_EAR = 7
RIGHT_EAR = 8
LEFT_SHOULDER = 11
RIGHT_SHOULDER = 12
LEFT_HIP = 23
RIGHT_HIP = 24

STATE_UPRIGHT = "upright"
STATE_SLOUCH = "slouch"
STATE_NONE = "none"


@dataclass
class Landmark:
    x: float
    y: float
    z: float = 0.0
    visibility: float = 1.0
    presence: float = 1.0


@dataclass
class PostureFeatures:
    torso_deg: Optional[float]
    neck_deg: Optional[float]
    head_drop_ratio: Optional[float]
    shoulder_tilt_deg: Optional[float]
    face_width_ratio: Optional[float]
    nose_z_rel: Optional[float]
    vis_min: float
    hip_vis: float
    shoulder_width: float
    shoulder_width_px: float
    brightness: float
    person_present: bool
    low_confidence: bool

    def to_row(self) -> dict:
        return asdict(self)


@dataclass(frozen=True)
class ScoreConfig:
    torso_start_deg: float = 5.0
    torso_full_deg: float = 15.0
    torso_weight: float = 40.0
    neck_start_deg: float = 8.0
    neck_full_deg: float = 25.0
    neck_weight: float = 35.0
    shoulder_start_deg: float = 5.0
    shoulder_full_deg: float = 15.0
    shoulder_weight: float = 25.0
    upright_threshold: float = 70.0

    @classmethod
    def from_dict(cls, raw: dict) -> "ScoreConfig":
        return cls(
            torso_start_deg=float(raw.get("torso_start_deg", 5.0)),
            torso_full_deg=float(raw.get("torso_full_deg", 15.0)),
            torso_weight=float(raw.get("torso_weight", 40.0)),
            neck_start_deg=float(raw.get("neck_start_deg", 8.0)),
            neck_full_deg=float(raw.get("neck_full_deg", 25.0)),
            neck_weight=float(raw.get("neck_weight", 35.0)),
            shoulder_start_deg=float(raw.get("shoulder_start_deg", 5.0)),
            shoulder_full_deg=float(raw.get("shoulder_full_deg", 15.0)),
            shoulder_weight=float(raw.get("shoulder_weight", 25.0)),
            upright_threshold=float(raw.get("upright_threshold", 70.0)),
        )


@dataclass(frozen=True)
class CalibrationConfig:
    torso_delta_deg: float = 8.0
    neck_delta_deg: float = 10.0
    head_drop_delta: float = -0.08
    shoulder_tilt_delta_deg: float = 5.0
    hits_for_slouch: int = 2

    @classmethod
    def from_dict(cls, raw: dict) -> "CalibrationConfig":
        return cls(
            torso_delta_deg=float(raw.get("torso_delta_deg", 8.0)),
            neck_delta_deg=float(raw.get("neck_delta_deg", 10.0)),
            head_drop_delta=float(raw.get("head_drop_delta", -0.08)),
            shoulder_tilt_delta_deg=float(
                raw.get("shoulder_tilt_delta_deg", 5.0)
            ),
            hits_for_slouch=int(raw.get("hits_for_slouch", 2)),
        )


@dataclass(frozen=True)
class PostureBaseline:
    torso_deg: Optional[float]
    neck_deg: Optional[float]
    head_drop_ratio: Optional[float]
    shoulder_tilt_deg: Optional[float]

    @classmethod
    def from_features(
        cls, features: Iterable[PostureFeatures]
    ) -> "PostureBaseline":
        valid = [frame for frame in features if frame.person_present]
        return cls(
            torso_deg=_median([f.torso_deg for f in valid]),
            neck_deg=_median([f.neck_deg for f in valid]),
            head_drop_ratio=_median([f.head_drop_ratio for f in valid]),
            shoulder_tilt_deg=_median(
                [f.shoulder_tilt_deg for f in valid]
            ),
        )


def baseline_is_plausible(baseline: PostureBaseline) -> bool:
    """Reject obviously broken calibration (e.g. spurious pose/keypoints).

    A normal upright baseline should have a small torso/neck angle and a
    positive head-drop ratio. 79° / 71° / -0.96 measured in a real smoke run
    means MediaPipe latched onto a bad pose, not a person sitting upright.
    """
    if baseline.torso_deg is not None and not (
        0.0 <= baseline.torso_deg <= 60.0
    ):
        return False
    if baseline.neck_deg is not None and not (
        0.0 <= baseline.neck_deg <= 60.0
    ):
        return False
    if baseline.head_drop_ratio is not None and not (
        0.1 <= baseline.head_drop_ratio <= 2.5
    ):
        return False
    return True


@dataclass(frozen=True)
class PostureClassification:
    state: str
    score: Optional[float]
    confidence: float
    low_confidence: bool
    person_present: bool
    absolute_state: str
    calibrated_state: str
    reasons: tuple[str, ...]


@dataclass(frozen=True)
class RoundSummary:
    state: str
    confidence_label: str
    n_person: int
    n_slouch: int
    n_upright: int
    n_none: int


def extract_features(
    landmarks: Sequence[Landmark],
    image_width: int,
    image_height: int,
    brightness: float,
    visibility_min: float = 0.5,
    confidence_min: float = 0.6,
    brightness_min: float = 40.0,
) -> PostureFeatures:
    """Extract normalized features from MediaPipe's 33 landmarks.

    Hips/ears can be occluded by a desk; missing features are None rather than
    forcing a bogus angle. A person can still be "present" via shoulders/nose.
    """
    if len(landmarks) <= RIGHT_HIP or image_width <= 0 or image_height <= 0:
        return _none_features(brightness)

    ls = landmarks[LEFT_SHOULDER]
    rs = landmarks[RIGHT_SHOULDER]
    lh = landmarks[LEFT_HIP]
    rh = landmarks[RIGHT_HIP]
    nose = landmarks[NOSE]
    le = landmarks[LEFT_EAR]
    re = landmarks[RIGHT_EAR]

    shoulder_width = _distance(ls, rs)
    if shoulder_width < 1e-6:
        return _none_features(brightness)

    shoulder_vis = min(ls.visibility, rs.visibility)
    face_vis = min(le.visibility, re.visibility, nose.visibility)
    person_vis = max(shoulder_vis, face_vis)
    hip_vis = min(lh.visibility, rh.visibility)
    vis_min = person_vis
    person_present = (
        vis_min >= visibility_min and brightness >= brightness_min
    )
    shoulder_mid = _midpoint(ls, rs)
    hip_mid = _midpoint(lh, rh)
    ear_mid = _midpoint(le, re)

    torso_deg = None
    if lh.visibility >= 0.3 and rh.visibility >= 0.3:
        dx = (shoulder_mid.x - hip_mid.x) * image_width
        dy = (hip_mid.y - shoulder_mid.y) * image_height
        if abs(dy) < 1e-6 and abs(dx) < 1e-6:
            torso_deg = 0.0
        elif abs(dy) < 1e-6:
            torso_deg = 90.0
        else:
            torso_deg = math.degrees(math.atan2(abs(dx), abs(dy)))

    neck_deg = None
    if le.visibility >= 0.3 and re.visibility >= 0.3:
        dx = (ear_mid.x - shoulder_mid.x) * image_width
        dy = (shoulder_mid.y - ear_mid.y) * image_height
        if abs(dy) < 1e-6 and abs(dx) < 1e-6:
            neck_deg = 0.0
        elif abs(dy) < 1e-6:
            neck_deg = 90.0
        else:
            neck_deg = math.degrees(math.atan2(abs(dx), abs(dy)))

    shoulder_tilt_deg = None
    dx = (rs.x - ls.x) * image_width
    dy = (ls.y - rs.y) * image_height
    if abs(dx) < 1e-6:
        shoulder_tilt_deg = 90.0 if abs(dy) > 1e-6 else 0.0
    else:
        shoulder_tilt_deg = math.degrees(math.atan2(abs(dy), abs(dx)))

    head_drop_ratio = None
    if nose.visibility >= 0.3:
        head_drop_ratio = (shoulder_mid.y - nose.y) / shoulder_width

    face_width_ratio = None
    if le.visibility >= 0.3 and re.visibility >= 0.3:
        face_width_ratio = _distance(le, re) / shoulder_width

    nose_z_rel = nose.z - (ls.z + rs.z) / 2.0

    return PostureFeatures(
        torso_deg=torso_deg,
        neck_deg=neck_deg,
        head_drop_ratio=head_drop_ratio,
        shoulder_tilt_deg=shoulder_tilt_deg,
        face_width_ratio=face_width_ratio,
        nose_z_rel=nose_z_rel,
        vis_min=vis_min,
        hip_vis=hip_vis,
        shoulder_width=shoulder_width,
        shoulder_width_px=shoulder_width * image_width,
        brightness=brightness,
        person_present=person_present,
        low_confidence=vis_min < confidence_min,
    )


def score_absolute(
    features: PostureFeatures,
    config: ScoreConfig,
) -> tuple[Optional[float], str, list[str]]:
    if not features.person_present:
        return None, STATE_NONE, []

    penalties = 0.0
    reasons: list[str] = []

    if features.torso_deg is not None:
        penalties += _linear_penalty(
            features.torso_deg,
            config.torso_start_deg,
            config.torso_full_deg,
            config.torso_weight,
        )
        if features.torso_deg > config.torso_start_deg:
            reasons.append("torso")

    if features.neck_deg is not None:
        penalties += _linear_penalty(
            features.neck_deg,
            config.neck_start_deg,
            config.neck_full_deg,
            config.neck_weight,
        )
        if features.neck_deg > config.neck_start_deg:
            reasons.append("neck")

    if features.shoulder_tilt_deg is not None:
        penalties += _linear_penalty(
            features.shoulder_tilt_deg,
            config.shoulder_start_deg,
            config.shoulder_full_deg,
            config.shoulder_weight,
        )
        if features.shoulder_tilt_deg > config.shoulder_start_deg:
            reasons.append("shoulder_tilt")

    if (
        not reasons
        and features.torso_deg is None
        and features.neck_deg is None
        and features.shoulder_tilt_deg is None
    ):
        # No usable posture feature (e.g. only shoulders visible). Do not
        # pretend the person is upright.
        return None, STATE_NONE, ["no_usable_landmarks"]

    score = max(0.0, 100.0 - penalties)
    state = (
        STATE_UPRIGHT if score >= config.upright_threshold else STATE_SLOUCH
    )
    return score, state, reasons


def classify(
    features: PostureFeatures,
    config: ScoreConfig,
    calibration: CalibrationConfig,
    baseline: Optional[PostureBaseline] = None,
    confidence_min: float = 0.6,
) -> PostureClassification:
    abs_score, abs_state, abs_reasons = score_absolute(features, config)
    if not features.person_present:
        return PostureClassification(
            state=STATE_NONE,
            score=None,
            confidence=0.0,
            low_confidence=True,
            person_present=False,
            absolute_state=STATE_NONE,
            calibrated_state=STATE_NONE,
            reasons=(),
        )

    cal_state = abs_state
    cal_score = abs_score
    cal_reasons: list[str] = list(abs_reasons)

    if baseline is not None and abs_score is not None:
        hits = 0
        penalties = 0.0
        reasons: list[str] = []

        if (
            features.torso_deg is not None
            and baseline.torso_deg is not None
        ):
            delta = features.torso_deg - baseline.torso_deg
            if delta > calibration.torso_delta_deg:
                hits += 1
                reasons.append("torso_delta")
                penalties += min(
                    40.0,
                    (delta - calibration.torso_delta_deg)
                    / calibration.torso_delta_deg
                    * 40.0,
                )

        if features.neck_deg is not None and baseline.neck_deg is not None:
            delta = features.neck_deg - baseline.neck_deg
            if delta > calibration.neck_delta_deg:
                hits += 1
                reasons.append("neck_delta")
                penalties += min(
                    35.0,
                    (delta - calibration.neck_delta_deg)
                    / calibration.neck_delta_deg
                    * 35.0,
                )

        if (
            features.head_drop_ratio is not None
            and baseline.head_drop_ratio is not None
        ):
            delta = features.head_drop_ratio - baseline.head_drop_ratio
            if delta < calibration.head_drop_delta:
                hits += 1
                reasons.append("head_drop_delta")
                span = abs(calibration.head_drop_delta)
                penalties += min(
                    15.0,
                    (abs(delta) - span) / span * 15.0,
                )

        if (
            features.shoulder_tilt_deg is not None
            and baseline.shoulder_tilt_deg is not None
        ):
            delta = (
                features.shoulder_tilt_deg - baseline.shoulder_tilt_deg
            )
            if delta > calibration.shoulder_tilt_delta_deg:
                hits += 1
                reasons.append("shoulder_tilt_delta")
                penalties += min(
                    10.0,
                    (delta - calibration.shoulder_tilt_delta_deg)
                    / calibration.shoulder_tilt_delta_deg
                    * 10.0,
                )

        cal_state = (
            STATE_SLOUCH
            if hits >= calibration.hits_for_slouch
            else STATE_UPRIGHT
        )
        cal_score = max(0.0, 100.0 - penalties)
        cal_reasons = reasons

    state = cal_state if baseline is not None else abs_state
    score = cal_score if baseline is not None else abs_score
    reasons = cal_reasons if baseline is not None else abs_reasons

    confidence = max(0.0, min(1.0, features.vis_min))
    return PostureClassification(
        state=state,
        score=score,
        confidence=confidence,
        low_confidence=confidence < confidence_min,
        person_present=True,
        absolute_state=abs_state,
        calibrated_state=cal_state,
        reasons=tuple(reasons),
    )


def majority_vote(states: Sequence[str]) -> RoundSummary:
    n_slouch = sum(1 for s in states if s == STATE_SLOUCH)
    n_upright = sum(1 for s in states if s == STATE_UPRIGHT)
    n_none = sum(1 for s in states if s == STATE_NONE)
    n_person = n_slouch + n_upright

    if n_person == 0:
        return RoundSummary(
            state=STATE_NONE,
            confidence_label="low",
            n_person=0,
            n_slouch=0,
            n_upright=0,
            n_none=n_none,
        )

    if n_slouch > n_upright:
        state = STATE_SLOUCH
    elif n_upright > n_slouch:
        state = STATE_UPRIGHT
    else:
        # Tie: be conservative for a posture reminder.
        state = STATE_SLOUCH

    return RoundSummary(
        state=state,
        confidence_label="high" if n_person >= 3 else "low",
        n_person=n_person,
        n_slouch=n_slouch,
        n_upright=n_upright,
        n_none=n_none,
    )


def update_streak(
    streak: int,
    state: str,
    alert_streak: int = 2,
) -> tuple[int, bool]:
    if state == STATE_SLOUCH:
        streak += 1
        return streak, streak >= alert_streak
    if state == STATE_UPRIGHT:
        return 0, False
    return streak, False


def no_person_features(brightness: float = 0.0) -> PostureFeatures:
    """Public helper for frames where MediaPipe found no pose."""
    return _none_features(brightness)


def _none_features(brightness: float) -> PostureFeatures:
    return PostureFeatures(
        torso_deg=None,
        neck_deg=None,
        head_drop_ratio=None,
        shoulder_tilt_deg=None,
        face_width_ratio=None,
        nose_z_rel=None,
        vis_min=0.0,
        hip_vis=0.0,
        shoulder_width=0.0,
        shoulder_width_px=0.0,
        brightness=brightness,
        person_present=False,
        low_confidence=True,
    )


def _linear_penalty(
    value: float,
    start: float,
    full: float,
    weight: float,
) -> float:
    if value <= start:
        return 0.0
    if value >= full:
        return weight
    return weight * (value - start) / (full - start)


def _distance(a: Landmark, b: Landmark) -> float:
    return math.hypot(a.x - b.x, a.y - b.y)


def _midpoint(a: Landmark, b: Landmark) -> Landmark:
    return Landmark(
        x=(a.x + b.x) / 2.0,
        y=(a.y + b.y) / 2.0,
        z=(a.z + b.z) / 2.0,
        visibility=min(a.visibility, b.visibility),
        presence=min(a.presence, b.presence),
    )


def _median(values: Iterable[Optional[float]]) -> Optional[float]:
    clean = [value for value in values if value is not None]
    if not clean:
        return None
    return float(statistics.median(clean))

import math

import pytest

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
    PostureFeatures,
    ScoreConfig,
    STATE_NONE,
    STATE_SLOUCH,
    STATE_UPRIGHT,
    classify,
    extract_features,
    majority_vote,
    score_absolute,
    update_streak,
    baseline_is_plausible,
)


def make_landmarks(
    *,
    shoulder_mid_x: float = 0.5,
    hip_mid_x: float = 0.5,
    shoulder_y: float = 0.5,
    hip_y: float = 0.8,
    shoulder_width: float = 0.2,
    nose_y: float = 0.3,
    nose_x: float | None = None,
    ear_y: float = 0.35,
    ear_mid_x: float | None = None,
    visibility: float = 0.99,
) -> list[Landmark]:
    landmarks = [Landmark(0.5, 0.5, 0.0, visibility) for _ in range(33)]
    landmarks[LEFT_SHOULDER] = Landmark(
        shoulder_mid_x - shoulder_width / 2, shoulder_y, 0.0, visibility
    )
    landmarks[RIGHT_SHOULDER] = Landmark(
        shoulder_mid_x + shoulder_width / 2, shoulder_y, 0.0, visibility
    )
    landmarks[LEFT_HIP] = Landmark(
        hip_mid_x - shoulder_width / 2, hip_y, 0.0, visibility
    )
    landmarks[RIGHT_HIP] = Landmark(
        hip_mid_x + shoulder_width / 2, hip_y, 0.0, visibility
    )
    landmarks[NOSE] = Landmark(
        nose_x if nose_x is not None else shoulder_mid_x,
        nose_y,
        0.0,
        visibility,
    )
    ear_x = ear_mid_x if ear_mid_x is not None else shoulder_mid_x
    landmarks[LEFT_EAR] = Landmark(ear_x - 0.06, ear_y, 0.0, visibility)
    landmarks[RIGHT_EAR] = Landmark(ear_x + 0.06, ear_y, 0.0, visibility)
    return landmarks


def features_for(landmarks: list[Landmark], brightness: float = 200.0):
    return extract_features(
        landmarks,
        image_width=1000,
        image_height=1000,
        brightness=brightness,
    )


def config() -> ScoreConfig:
    return ScoreConfig()


def calibration() -> CalibrationConfig:
    return CalibrationConfig()


def test_upright_features_and_score():
    features = features_for(make_landmarks())
    assert features.person_present is True
    assert features.torso_deg == pytest.approx(0.0, abs=1e-6)
    assert features.neck_deg == pytest.approx(0.0, abs=1e-6)
    assert features.shoulder_tilt_deg == pytest.approx(0.0, abs=1e-6)
    assert features.head_drop_ratio == pytest.approx(1.0, abs=1e-6)

    score, state, reasons = score_absolute(features, config())
    assert state == STATE_UPRIGHT
    assert score is not None and score >= 70
    assert reasons == []


def test_slouch_features_and_score():
    features = features_for(
        make_landmarks(
            shoulder_mid_x=0.6,
            hip_mid_x=0.5,
            nose_x=0.63,
            ear_mid_x=0.63,
            nose_y=0.38,
            ear_y=0.42,
        )
    )
    assert features.person_present is True
    assert features.torso_deg is not None and features.torso_deg > 15
    assert features.neck_deg is not None and features.neck_deg > 15

    score, state, reasons = score_absolute(features, config())
    assert state == STATE_SLOUCH
    assert score is not None and score < 70
    assert "torso" in reasons


def test_no_person_when_visibility_low():
    features = features_for(make_landmarks(visibility=0.1))
    assert features.person_present is False
    result = classify(features, config(), calibration())
    assert result.state == STATE_NONE
    assert result.score is None
    assert result.person_present is False


def test_low_confidence_person_is_flagged_but_classified():
    features = features_for(make_landmarks(visibility=0.55))
    assert features.person_present is True
    assert features.low_confidence is True
    result = classify(features, config(), calibration())
    assert result.person_present is True
    assert result.low_confidence is True
    assert result.state in (STATE_UPRIGHT, STATE_SLOUCH)


def test_hips_occluded_person_still_present():
    landmarks = make_landmarks()
    landmarks[LEFT_HIP].visibility = 0.01
    landmarks[RIGHT_HIP].visibility = 0.01
    features = features_for(landmarks)
    assert features.person_present is True
    assert features.torso_deg is None
    assert features.hip_vis < 0.1
    result = classify(features, config(), calibration())
    assert result.person_present is True
    assert result.state in (STATE_UPRIGHT, STATE_SLOUCH)


def test_calibrated_baseline_detects_slouch():
    upright = features_for(make_landmarks())
    baseline = PostureBaseline.from_features([upright])
    assert baseline.torso_deg is not None

    slouch = features_for(
        make_landmarks(
            shoulder_mid_x=0.6,
            hip_mid_x=0.5,
            nose_x=0.63,
            ear_mid_x=0.63,
            nose_y=0.38,
            ear_y=0.42,
        )
    )
    result = classify(slouch, config(), calibration(), baseline=baseline)
    assert result.calibrated_state == STATE_SLOUCH
    assert "torso_delta" in result.reasons
    assert result.absolute_state == STATE_SLOUCH


def test_majority_vote():
    high = majority_vote(
        [STATE_SLOUCH, STATE_SLOUCH, STATE_SLOUCH, STATE_UPRIGHT, STATE_UPRIGHT]
    )
    assert high.state == STATE_SLOUCH
    assert high.confidence_label == "high"
    assert high.n_person == 5

    low = majority_vote([STATE_SLOUCH, STATE_UPRIGHT])
    assert low.state == STATE_SLOUCH  # tie -> conservative
    assert low.confidence_label == "low"
    assert low.n_person == 2

    none = majority_vote([STATE_NONE] * 5)
    assert none.state == STATE_NONE
    assert none.confidence_label == "low"
    assert none.n_person == 0

    mixed = majority_vote(
        [STATE_NONE, STATE_NONE, STATE_UPRIGHT, STATE_UPRIGHT, STATE_UPRIGHT]
    )
    assert mixed.state == STATE_UPRIGHT
    assert mixed.confidence_label == "high"
    assert mixed.n_none == 2


def test_streak_semantics():
    assert update_streak(0, STATE_SLOUCH) == (1, False)
    assert update_streak(1, STATE_SLOUCH) == (2, True)
    assert update_streak(2, STATE_NONE) == (2, False)
    assert update_streak(2, STATE_UPRIGHT) == (0, False)


def test_baseline_median_handles_none():
    f1 = features_for(make_landmarks())
    f2 = features_for(make_landmarks(shoulder_mid_x=0.52, hip_mid_x=0.5))
    baseline = PostureBaseline.from_features([f1, f2])
    assert baseline.torso_deg is not None
    assert math.isfinite(baseline.torso_deg)


def test_config_from_dict():
    cfg = ScoreConfig.from_dict({"upright_threshold": 75, "torso_weight": 50})
    assert cfg.upright_threshold == 75
    assert cfg.torso_weight == 50
    cal = CalibrationConfig.from_dict({"hits_for_slouch": 3})
    assert cal.hits_for_slouch == 3


def test_baseline_plausibility():
    assert baseline_is_plausible(PostureBaseline(0.0, 0.0, 1.0, 0.0))
    assert not baseline_is_plausible(PostureBaseline(79.4, 71.4, -0.96, 30.0))
    assert not baseline_is_plausible(PostureBaseline(None, 71.4, 0.8, 0.0))

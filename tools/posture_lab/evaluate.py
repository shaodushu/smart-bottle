#!/usr/bin/env python3
"""Evaluate posture-lab sessions.

Usage:
    python evaluate.py                       # all sessions under data/
    python evaluate.py data/meta/20261206-101500.json
    python evaluate.py 20261206-101500
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from datetime import datetime
from pathlib import Path
from typing import Any, Optional

import numpy as np
import pandas as pd
from scipy import stats

ROOT = Path(__file__).resolve().parent
LABELS = ["upright", "slouch", "none"]
LABEL_CN = {"upright": "坐直", "slouch": "含胸", "none": "无人"}


def wilson_ci(successes: int, total: int, z: float = 1.96) -> tuple[float, float]:
    if total <= 0:
        return (0.0, 0.0)
    p = successes / total
    denom = 1 + z * z / total
    center = (p + z * z / (2 * total)) / denom
    margin = (
        z
        * math.sqrt(p * (1 - p) / total + z * z / (4 * total * total))
        / denom
    )
    return (max(0.0, center - margin), min(1.0, center + margin))


def poisson_rate_ci(
    events: int, hours: float
) -> tuple[float, float, float]:
    if hours <= 0:
        return (0.0, 0.0, 0.0)
    rate = events / hours
    if events == 0:
        lower = 0.0
    else:
        lower = stats.chi2.ppf(0.025, 2 * events) / (2 * hours)
    upper = stats.chi2.ppf(0.975, 2 * (events + 1)) / (2 * hours)
    return (rate, lower, upper)


def to_bool(series: pd.Series) -> pd.Series:
    return series.astype(str).str.lower().isin(["true", "1", "yes"])


def session_paths(
    data_dir: Path, session_id: str
) -> dict[str, Path]:
    return {
        "meta": data_dir / "meta" / f"{session_id}.json",
        "rounds": data_dir / "rounds" / f"{session_id}.csv",
        "frames": data_dir / "frames" / f"{session_id}.csv",
    }


def discover_sessions(
    data_dir: Path, positional: list[str]
) -> list[tuple[Path, str]]:
    found: list[tuple[Path, str]] = []
    if positional:
        for item in positional:
            path = Path(item)
            if path.suffix == ".json":
                found.append((path.parent.parent, path.stem))
            elif path.exists() and path.is_dir():
                for meta in sorted((path / "meta").glob("*.json")):
                    found.append((path, meta.stem))
            else:
                found.append((data_dir, item))
        return found

    for rounds_path in sorted((data_dir / "rounds").glob("*.csv")):
        found.append((data_dir, rounds_path.stem))
    return found


def load_session(data_dir: Path, session_id: str) -> Optional[dict[str, Any]]:
    paths = session_paths(data_dir, session_id)
    if not paths["rounds"].exists():
        return None
    try:
        rounds = pd.read_csv(paths["rounds"], encoding="utf-8-sig")
    except pd.errors.EmptyDataError:
        return None
    frames = pd.DataFrame()
    if paths["frames"].exists():
        try:
            frames = pd.read_csv(paths["frames"], encoding="utf-8-sig")
        except pd.errors.EmptyDataError:
            frames = pd.DataFrame()
    meta: dict[str, Any] = {}
    if paths["meta"].exists():
        with paths["meta"].open("r", encoding="utf-8") as handle:
            meta = json.load(handle)

    for column in ("subject_id", "distance_cm", "lighting", "glasses", "clothing"):
        if column not in rounds.columns:
            value = meta.get(column)
            if column == "subject_id":
                value = value or meta.get("subject_id", session_id)
            rounds[column] = value
    rounds["session_id"] = session_id
    rounds["pred"] = rounds.get("round_state", "")
    rounds["gt"] = rounds.get("gt_round", "")
    rounds["alert_fired"] = to_bool(
        rounds.get("alert_fired", pd.Series([False] * len(rounds)))
    )
    rounds["capture_ms"] = pd.to_numeric(
        rounds.get("capture_ms", pd.Series([np.nan] * len(rounds))),
        errors="coerce",
    )

    if not frames.empty:
        frames["session_id"] = session_id
        frames["score"] = pd.to_numeric(frames.get("score"), errors="coerce")
        frames["gt"] = frames.get("gt", "")
        frames["pred"] = frames.get("pred", "")
        if "subject_id" in frames.columns:
            pass
        elif len(rounds) > 0:
            frames["subject_id"] = rounds["subject_id"].iloc[0]
        else:
            frames["subject_id"] = meta.get("subject_id", session_id)

    duration_hours = 0.0
    start = pd.to_datetime(meta.get("start_iso"), errors="coerce")
    end = pd.to_datetime(meta.get("end_iso"), errors="coerce")
    if pd.notna(start) and pd.notna(end) and end >= start:
        duration_hours = (end - start).total_seconds() / 3600.0
    elif not rounds.empty:
        round_start = pd.to_datetime(
            rounds.get("round_start_iso"), errors="coerce"
        )
        round_end = pd.to_datetime(
            rounds.get("round_end_iso"), errors="coerce"
        )
        if round_start.notna().any() and round_end.notna().any():
            duration_hours = (
                round_end.max() - round_start.min()
            ).total_seconds() / 3600.0

    return {
        "meta": meta,
        "rounds": rounds,
        "frames": frames,
        "duration_hours": max(0.0, duration_hours),
        "paths": paths,
    }


def classification_metrics(
    rounds: pd.DataFrame,
) -> dict[str, Any]:
    valid = rounds[rounds["gt"].isin(LABELS)].copy()
    valid = valid[valid["pred"].isin(LABELS)]
    total = len(valid)
    confusion = pd.crosstab(
        pd.Categorical(valid["gt"], categories=LABELS),
        pd.Categorical(valid["pred"], categories=LABELS),
        dropna=False,
    )
    confusion = confusion.reindex(index=LABELS, columns=LABELS, fill_value=0)

    correct = int((valid["gt"] == valid["pred"]).sum())
    accuracy = correct / total if total else 0.0
    ci = wilson_ci(correct, total)

    per_class = {}
    for label in LABELS:
        tp = int(((valid["gt"] == label) & (valid["pred"] == label)).sum())
        fp = int(((valid["gt"] != label) & (valid["pred"] == label)).sum())
        fn = int(((valid["gt"] == label) & (valid["pred"] != label)).sum())
        precision = tp / (tp + fp) if tp + fp else None
        recall = tp / (tp + fn) if tp + fn else None
        f1 = (
            2 * precision * recall / (precision + recall)
            if precision is not None
            and recall is not None
            and precision + recall > 0
            else None
        )
        per_class[label] = {
            "support": int((valid["gt"] == label).sum()),
            "tp": tp,
            "fp": fp,
            "fn": fn,
            "precision": precision,
            "recall": recall,
            "f1": f1,
        }

    gt_slouch = valid["gt"] == "slouch"
    pred_slouch = valid["pred"] == "slouch"
    tp = int((gt_slouch & pred_slouch).sum())
    fp = int((~gt_slouch & pred_slouch).sum())
    fn = int((gt_slouch & ~pred_slouch).sum())
    tn = int((~gt_slouch & ~pred_slouch).sum())
    precision = tp / (tp + fp) if tp + fp else None
    recall = tp / (tp + fn) if tp + fn else None
    fpr = fp / (fp + tn) if fp + tn else None
    f1 = (
        2 * precision * recall / (precision + recall)
        if precision is not None and recall is not None and precision + recall > 0
        else None
    )

    return {
        "n_rounds": total,
        "correct": correct,
        "accuracy": accuracy,
        "accuracy_ci": ci,
        "confusion": confusion,
        "per_class": per_class,
        "binary_slouch": {
            "tp": tp,
            "fp": fp,
            "fn": fn,
            "tn": tn,
            "precision": precision,
            "recall": recall,
            "fpr": fpr,
            "f1": f1,
        },
    }


def false_alarm_metrics(
    rounds: pd.DataFrame, duration_hours: float
) -> dict[str, Any]:
    labeled = rounds[rounds["gt"].isin(LABELS)]
    alerts = labeled[labeled["alert_fired"]]
    false_alarms = alerts[alerts["gt"] != "slouch"]
    events = len(false_alarms)
    rate, lower, upper = poisson_rate_ci(events, duration_hours)
    return {
        "alerts": len(alerts),
        "false_alarms": events,
        "hours": duration_hours,
        "events_per_hour": rate,
        "ci_lower": lower,
        "ci_upper": upper,
        "false_alarm_rounds": false_alarms,
    }


def threshold_sweep(frames: pd.DataFrame) -> tuple[pd.DataFrame, Optional[float]]:
    if frames.empty:
        return pd.DataFrame(), None
    valid = frames[
        frames["gt"].isin(["upright", "slouch"])
        & frames["score"].notna()
    ].copy()
    if valid.empty:
        return pd.DataFrame(), None

    gt_slouch = valid["gt"] == "slouch"
    rows = []
    for threshold in range(0, 101, 5):
        predicted_slouch = valid["score"] < threshold
        tp = int((gt_slouch & predicted_slouch).sum())
        fp = int((~gt_slouch & predicted_slouch).sum())
        fn = int((gt_slouch & ~predicted_slouch).sum())
        tn = int((~gt_slouch & ~predicted_slouch).sum())
        recall = tp / (tp + fn) if tp + fn else 0.0
        specificity = tn / (tn + fp) if tn + fp else 0.0
        balanced = (recall + specificity) / 2
        precision = tp / (tp + fp) if tp + fp else 0.0
        rows.append(
            {
                "threshold": threshold,
                "tp": tp,
                "fp": fp,
                "fn": fn,
                "tn": tn,
                "recall": recall,
                "specificity": specificity,
                "precision": precision,
                "balanced_accuracy": balanced,
            }
        )
    sweep = pd.DataFrame(rows)
    best = sweep.loc[sweep["balanced_accuracy"].idxmax()]
    return sweep, float(best["threshold"])


def format_pct(value: Optional[float]) -> str:
    if value is None or (isinstance(value, float) and math.isnan(value)):
        return "-"
    return f"{value * 100:.1f}%"


def format_num(value: Optional[float], digits: int = 2) -> str:
    if value is None or (isinstance(value, float) and math.isnan(value)):
        return "-"
    return f"{value:.{digits}f}"


def write_report(
    out_dir: Path,
    sessions: list[str],
    combined_rounds: pd.DataFrame,
    combined_frames: pd.DataFrame,
    metrics: dict[str, Any],
    false_alarms: dict[str, Any],
    sweep: pd.DataFrame,
    best_threshold: Optional[float],
    per_subject: pd.DataFrame,
    per_slice: pd.DataFrame,
    config_threshold: float,
) -> Path:
    out_dir.mkdir(parents=True, exist_ok=True)
    metrics["confusion"].to_csv(
        out_dir / "confusion_matrix.csv", encoding="utf-8-sig"
    )
    sweep.to_csv(out_dir / "threshold_sweep.csv", index=False, encoding="utf-8-sig")
    per_subject.to_csv(
        out_dir / "per_subject.csv", index=False, encoding="utf-8-sig"
    )
    per_slice.to_csv(
        out_dir / "per_slice.csv", index=False, encoding="utf-8-sig"
    )

    confusion = metrics["confusion"]
    lines = [
        "# 坐姿验证报告",
        "",
        f"- 生成时间：{datetime.now().astimezone().isoformat(timespec='seconds')}",
        f"- Sessions：{', '.join(sessions) if sessions else '-'}",
        f"- 有效轮次：{metrics['n_rounds']}",
        f"- 总体准确率：{format_pct(metrics['accuracy'])} "
        f"(95% CI {format_pct(metrics['accuracy_ci'][0])} – "
        f"{format_pct(metrics['accuracy_ci'][1])})",
        "",
        "## 混淆矩阵（轮级）",
        "",
        "| GT \\ Pred | 坐直 | 含胸 | 无人 |",
        "| --- | --- | --- | --- |",
    ]
    for label in LABELS:
        row = confusion.loc[label]
        lines.append(
            f"| {LABEL_CN[label]} | {int(row['upright'])} | "
            f"{int(row['slouch'])} | {int(row['none'])} |"
        )
    lines += [
        "",
        "## 每类指标（轮级）",
        "",
        "| 类别 | Support | Precision | Recall | F1 |",
        "| --- | --- | --- | --- | --- |",
    ]
    for label in LABELS:
        item = metrics["per_class"][label]
        lines.append(
            f"| {LABEL_CN[label]} | {item['support']} | "
            f"{format_pct(item['precision'])} | "
            f"{format_pct(item['recall'])} | {format_pct(item['f1'])} |"
        )
    binary = metrics["binary_slouch"]
    lines += [
        "",
        "## 含胸 vs 非含胸（轮级）",
        "",
        f"- TP {binary['tp']} / FP {binary['fp']} / "
        f"FN {binary['fn']} / TN {binary['tn']}",
        f"- Precision {format_pct(binary['precision'])}，"
        f"Recall {format_pct(binary['recall'])}，"
        f"F1 {format_pct(binary['f1'])}，FPR {format_pct(binary['fpr'])}",
        "",
        "## 提醒级误报",
        "",
        f"- 观察时长：{false_alarms['hours']:.2f} 小时",
        f"- 提醒事件：{false_alarms['alerts']}，"
        f"其中误报 {false_alarms['false_alarms']}",
        f"- 误报率：{false_alarms['events_per_hour']:.2f} 次/小时 "
        f"(95% CI {false_alarms['ci_lower']:.2f} – "
        f"{false_alarms['ci_upper']:.2f})",
        f"- 注意：10×10 分钟不足以证明 ≤1 次/小时；需 4–6 小时 soak。",
        "",
        "## 分数阈值扫描",
        "",
        f"- 当前配置阈值：{config_threshold:.0f}（score ≥ 阈值判坐直）",
        f"- 最佳 balanced accuracy 阈值："
        f"{format_num(best_threshold, 0)}",
    ]
    if not sweep.empty:
        best_row = sweep.loc[sweep["balanced_accuracy"].idxmax()]
        lines += [
            f"- 最佳 balanced accuracy："
            f"{format_pct(best_row['balanced_accuracy'])}，"
            f"recall {format_pct(best_row['recall'])}，"
            f"specificity {format_pct(best_row['specificity'])}",
        ]
    lines += [
        "",
        "## 按人拆分",
        "",
        "| Subject | N | Accuracy | Slouch Recall |",
        "| --- | --- | --- | --- |",
    ]
    for _, row in per_subject.iterrows():
        lines.append(
            f"| {row['subject_id']} | {int(row['n'])} | "
            f"{format_pct(row['accuracy'])} | "
            f"{format_pct(row['slouch_recall'])} |"
        )
    lines += [
        "",
        "## 机位与限制",
        "",
        "- 本轮使用 Mac 内置摄像头，结论限定为「笔记本视角」。",
        "- 产品立板摄像头约 200 mm 高、40–60 cm、0–10° 俯角、12° 后倾，"
        "低光和压缩更差；产品 Go/No-Go 需 USB/基座摄像头按产品几何复测。",
        "- 髋部常被桌子挡住，躯干角可能为空；分类会回退到头/颈/肩特征。",
        "- 10 人是便利样本，轮次之间不独立；报告按人拆分，结论需谨慎。",
        "- 默认不保存图像/视频；如启用，属于本地调试数据，标注后删除。",
        "",
    ]
    report_path = out_dir / "report.md"
    report_path.write_text("\n".join(lines), encoding="utf-8")
    return report_path


def main() -> None:
    parser = argparse.ArgumentParser(description="Evaluate posture lab sessions")
    parser.add_argument(
        "--data-dir", type=Path, default=ROOT / "data"
    )
    parser.add_argument(
        "sessions",
        nargs="*",
        help="session id or path to data/meta/<id>.json; empty = all sessions",
    )
    args = parser.parse_args()
    data_dir = args.data_dir.resolve()

    discovered = discover_sessions(data_dir, args.sessions)
    if not discovered:
        print(f"no sessions found under {data_dir}", file=sys.stderr)
        raise SystemExit(1)

    loaded = []
    all_rounds = []
    all_frames = []
    for session_dir, session_id in discovered:
        data = load_session(session_dir, session_id)
        if data is None:
            print(f"skip missing rounds: {session_id}", file=sys.stderr)
            continue
        loaded.append((session_id, data))
        if not data["rounds"].empty:
            frame = data["rounds"].copy()
            frame["session_id"] = session_id
            all_rounds.append(frame)
        if not data["frames"].empty:
            frame = data["frames"].copy()
            frame["session_id"] = session_id
            all_frames.append(frame)

    if not all_rounds:
        print("no rounds CSV data found", file=sys.stderr)
        raise SystemExit(1)

    combined_rounds = pd.concat(all_rounds, ignore_index=True)
    combined_frames = (
        pd.concat(all_frames, ignore_index=True)
        if all_frames
        else pd.DataFrame()
    )
    metrics = classification_metrics(combined_rounds)
    duration_hours = sum(data["duration_hours"] for _, data in loaded)
    false_alarms = false_alarm_metrics(combined_rounds, duration_hours)
    sweep, best_threshold = threshold_sweep(combined_frames)

    config_threshold = 70.0
    if loaded:
        first_meta = loaded[0][1]["meta"]
        config_threshold = float(
            first_meta.get("score_config", {}).get(
                "upright_threshold", 70.0
            )
        )

    labeled = combined_rounds[combined_rounds["gt"].isin(LABELS)]
    per_subject_rows = []
    for subject, group in labeled.groupby("subject_id"):
        n = len(group)
        acc = (
            float((group["gt"] == group["pred"]).mean()) if n else 0.0
        )
        slouch_group = group[group["gt"] == "slouch"]
        recall = (
            float((slouch_group["pred"] == "slouch").mean())
            if len(slouch_group)
            else float("nan")
        )
        per_subject_rows.append(
            {
                "subject_id": subject,
                "n": n,
                "accuracy": acc,
                "slouch_recall": recall,
            }
        )
    per_subject = pd.DataFrame(per_subject_rows)

    slice_rows = []
    for column in ("distance_cm", "lighting", "glasses", "clothing"):
        if column not in labeled.columns:
            continue
        for value, group in labeled.groupby(column, dropna=False):
            n = len(group)
            if n == 0:
                continue
            acc = float((group["gt"] == group["pred"]).mean())
            slouch_group = group[group["gt"] == "slouch"]
            recall = (
                float((slouch_group["pred"] == "slouch").mean())
                if len(slouch_group)
                else float("nan")
            )
            slice_rows.append(
                {
                    "slice": column,
                    "value": str(value),
                    "n": n,
                    "accuracy": acc,
                    "slouch_recall": recall,
                }
            )
    per_slice = pd.DataFrame(slice_rows)

    session_ids = [session_id for session_id, _ in loaded]
    out_dir = data_dir / "reports" / (
        "all-" + datetime.now().strftime("%Y%m%d-%H%M%S")
        if len(session_ids) > 1
        else session_ids[0]
    )
    report_path = write_report(
        out_dir,
        session_ids,
        combined_rounds,
        combined_frames,
        metrics,
        false_alarms,
        sweep,
        best_threshold,
        per_subject,
        per_slice,
        config_threshold,
    )

    print(f"report: {report_path}")
    print(
        f"accuracy: {format_pct(metrics['accuracy'])} "
        f"({metrics['n_rounds']} rounds)"
    )
    print(
        f"slouch recall: {format_pct(metrics['binary_slouch']['recall'])}"
    )
    print(
        f"false alarms: {false_alarms['false_alarms']} / "
        f"{false_alarms['hours']:.2f}h = "
        f"{false_alarms['events_per_hour']:.2f}/h"
    )


if __name__ == "__main__":
    main()

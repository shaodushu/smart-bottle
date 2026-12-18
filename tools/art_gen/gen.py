#!/usr/bin/env python3
"""通过 WorkBuddy 的 ImageGen（全局 codebuddy CLI headless）批量生成手账风素材。

用法（在仓库根目录或任意目录）：
    python3 tools/art_gen/gen.py --dry-run                 # 只打印将要执行的任务
    python3 tools/art_gen/gen.py --only mascot_sheet       # 只生成指定素材
    python3 tools/art_gen/gen.py --only icons_nav --force  # 强制重生成（覆盖已有输出）
    python3 tools/art_gen/gen.py                           # 生成 manifest 里全部素材
    python3 tools/art_gen/gen.py --export-prompts          # 重新生成 prompts.md 后退出

产物：
    tools/art_gen/out/<id>.png            本次选用的原图（1024×1024）
    tools/art_gen/out/generated-images/   CLI 落盘的原始图
    tools/art_gen/out/logs/<id>.log       每次调用的完整输出
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "out"
RAW = OUT / "generated-images"
LOGS = OUT / "logs"
MANIFEST_PATH = ROOT / "manifest.json"
PROMPTS_MD = ROOT / "prompts.md"

IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp"}
PATH_RE = re.compile(r"`?((?:/|\./)[^`\s\"']+?\.(?:png|jpg|jpeg|webp))`?", re.I)


def load_manifest() -> dict:
    return json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))


def full_prompt(manifest: dict, item: dict) -> str:
    prompt = item["prompt"]
    if "{mascot_character}" in prompt or prompt.rstrip().endswith("："):
        prompt = prompt.rstrip() + manifest.get("mascot_character", "")
    style_key = item.get("style")
    if style_key and style_key in manifest:
        style = manifest[style_key]
    elif item["id"].startswith("icons_") or item["id"] == "app_icon":
        style = manifest["icon_style_anchor"]
    else:
        style = manifest["style_anchor"]
    return f"{prompt}\n\n统一风格要求：{style}"


def export_prompts(manifest: dict) -> None:
    lines = [
        "# 生图提示词（由 gen.py 从 manifest.json 导出，勿手改）",
        "",
        "WorkBuddy 生图通道：全局 `codebuddy` CLI headless + `hunyuan-image-alpha`。",
        "在 WorkBuddy App 内手动生成时，直接复制每节的完整提示词即可；生成图放到 `tools/art_gen/out/<id>.png`。",
        "",
    ]
    for item in manifest["items"]:
        lines += [
            f"## `{item['id']}` → `out/{item['output']}`",
            "",
            "```text",
            full_prompt(manifest, item),
            "```",
            "",
        ]
    PROMPTS_MD.write_text("\n".join(lines), encoding="utf-8")
    print(f"wrote {PROMPTS_MD.relative_to(ROOT.parent.parent)}")


def snapshot_raw() -> set[Path]:
    if not RAW.exists():
        return set()
    return {p for p in RAW.iterdir() if p.suffix.lower() in IMAGE_EXTS}


def pick_new_image(before: set[Path], started: float, stdout: str) -> Path | None:
    after = [p for p in snapshot_raw() if p not in before]
    if not after:
        # 有些版本会把图写到 cwd 或别处：从输出里提取真实存在的路径
        for m in PATH_RE.finditer(stdout):
            p = Path(m.group(1))
            if p.exists() and p.suffix.lower() in IMAGE_EXTS:
                return p
        return None
    after.sort(key=lambda p: p.stat().st_mtime)
    return after[-1]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--only", action="append", default=[], help="只跑指定 id，可重复")
    parser.add_argument("--force", action="store_true", help="已有输出也重新生成")
    parser.add_argument("--dry-run", action="store_true", help="只打印提示词，不调用 CLI")
    parser.add_argument("--export-prompts", action="store_true", help="导出 prompts.md 后退出")
    parser.add_argument("--timeout", type=int, default=360, help="单张超时秒数")
    args = parser.parse_args()

    manifest = load_manifest()
    export_prompts(manifest)
    if args.export_prompts:
        return 0

    OUT.mkdir(parents=True, exist_ok=True)
    RAW.mkdir(parents=True, exist_ok=True)
    LOGS.mkdir(parents=True, exist_ok=True)

    cli = manifest["cli"]
    cmd_bin = shutil.which(cli["command"])
    if not cmd_bin:
        print(f"error: 找不到 CLI `{cli['command']}`", file=sys.stderr)
        return 2

    items = manifest["items"]
    if args.only:
        wanted = set(args.only)
        unknown = wanted - {i["id"] for i in items}
        if unknown:
            print(f"error: manifest 里没有这些 id: {sorted(unknown)}", file=sys.stderr)
            return 2
        items = [i for i in items if i["id"] in wanted]

    for item in items:
        target = OUT / item["output"]
        prompt = full_prompt(manifest, item)
        if target.exists() and not args.force:
            print(f"[skip] {item['id']}: {target.relative_to(ROOT)} 已存在（--force 重生成）")
            continue
        if args.dry_run:
            print(f"[dry-run] {item['id']} → {target.name}\n{prompt}\n")
            continue

        cmd = [
            cmd_bin,
            *cli["extra_args"],
            "--text-to-image-model",
            cli["model"],
            prompt,
        ]
        before = snapshot_raw()
        started = time.time()
        print(f"[gen] {item['id']} …", flush=True)
        try:
            proc = subprocess.run(
                cmd,
                cwd=OUT,
                capture_output=True,
                text=True,
                timeout=args.timeout,
            )
            output = (proc.stdout or "") + ("\n[stderr]\n" + proc.stderr if proc.stderr else "")
        except subprocess.TimeoutExpired as e:
            output = f"TIMEOUT after {args.timeout}s\n{e}"
            print(f"[fail] {item['id']}: 超时", file=sys.stderr)
            (LOGS / f"{item['id']}.log").write_text(output, encoding="utf-8")
            continue

        log_path = LOGS / f"{item['id']}.log"
        log_path.write_text(output, encoding="utf-8")
        picked = pick_new_image(before, started, output)
        if picked is None:
            print(f"[fail] {item['id']}: 未找到新图片，输出见 {log_path.relative_to(ROOT)}")
            print("       " + " ".join(output.strip().splitlines()[-3:])[:300])
            continue
        shutil.copy2(picked, target)
        credit = re.search(r"消耗积分[：:]\s*([^\n]+)", output)
        spent = credit.group(1).strip() if credit else "未报告"
        print(f"[ok]   {item['id']} → {target.relative_to(ROOT)}（积分：{spent}）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

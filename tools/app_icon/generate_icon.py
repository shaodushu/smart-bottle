#!/usr/bin/env python3
"""把 WorkBuddy 生成的手账风 App 图标母图写入 iOS/Android 资源。

母图来源（由 tools/art_gen/postprocess.py 生成）：
    tools/art_gen/out/app_icon_final.png        1024×1024 纸底 + 水杯吉祥物合成图
    tools/art_gen/out/app_icon_background.png   纸纹底
    tools/art_gen/out/app_icon_foreground.png   透明背景水杯（Android 自适应前景）

用法：
    python3 tools/app_icon/generate_icon.py            # 只生成预览
    python3 tools/app_icon/generate_icon.py --apply    # 写入 iOS/Android 资源
"""

from __future__ import annotations

import argparse
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
ART_OUT = ROOT / "tools/art_gen/out"
IOS_DIR = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
ANDROID_RES = ROOT / "android/app/src/main/res"
PREVIEW_DIR = Path(__file__).resolve().parent / "preview"

IOS_SIZES = {
    "Icon-App-20x20@1x.png": 20,
    "Icon-App-20x20@2x.png": 40,
    "Icon-App-20x20@3x.png": 60,
    "Icon-App-29x29@1x.png": 29,
    "Icon-App-29x29@2x.png": 58,
    "Icon-App-29x29@3x.png": 87,
    "Icon-App-40x40@1x.png": 40,
    "Icon-App-40x40@2x.png": 80,
    "Icon-App-40x40@3x.png": 120,
    "Icon-App-60x60@2x.png": 120,
    "Icon-App-60x60@3x.png": 180,
    "Icon-App-76x76@1x.png": 76,
    "Icon-App-76x76@2x.png": 152,
    "Icon-App-83.5x83.5@2x.png": 167,
    "Icon-App-1024x1024@1x.png": 1024,
}

ANDROID_SIZES = {
    "mipmap-mdpi/ic_launcher.png": 48,
    "mipmap-hdpi/ic_launcher.png": 72,
    "mipmap-xhdpi/ic_launcher.png": 96,
    "mipmap-xxhdpi/ic_launcher.png": 144,
    "mipmap-xxxhdpi/ic_launcher.png": 192,
}

ADAPTIVE_SIZES = {
    "mipmap-mdpi": 108,
    "mipmap-hdpi": 162,
    "mipmap-xhdpi": 216,
    "mipmap-xxhdpi": 324,
    "mipmap-xxxhdpi": 432,
}

ADAPTIVE_ICON_XML = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
"""


def _load(name: str) -> Image.Image:
    path = ART_OUT / name
    if not path.exists():
        raise SystemExit(f"缺少母图：{path}，先运行 python3 tools/art_gen/postprocess.py")
    return Image.open(path)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true", help="写入 iOS/Android 资源")
    args = parser.parse_args()

    icon = _load("app_icon_final.png").convert("RGB")
    if icon.size != (1024, 1024):
        icon = icon.resize((1024, 1024), Image.Resampling.LANCZOS)

    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)
    icon.save(PREVIEW_DIR / "icon_1024.png")
    small = Image.new("RGB", (560, 200), (247, 241, 227))
    x = 20
    for size in (180, 120, 80, 40):
        thumb = icon.resize((size, size), Image.Resampling.LANCZOS)
        small.paste(thumb, (x, 20 + (180 - size) // 2))
        x += size + 20
    small.save(PREVIEW_DIR / "preview.png")
    print(f"preview -> {PREVIEW_DIR}")

    if not args.apply:
        return

    for name, size in IOS_SIZES.items():
        icon.resize((size, size), Image.Resampling.LANCZOS).save(IOS_DIR / name)
    for name, size in ANDROID_SIZES.items():
        icon.resize((size, size), Image.Resampling.LANCZOS).save(ANDROID_RES / name)

    background = _load("app_icon_background.png").convert("RGB")
    foreground = _load("app_icon_foreground.png").convert("RGBA")
    for folder, size in ADAPTIVE_SIZES.items():
        directory = ANDROID_RES / folder
        background.resize((size, size), Image.Resampling.LANCZOS).save(
            directory / "ic_launcher_background.png"
        )
        foreground.resize((size, size), Image.Resampling.LANCZOS).save(
            directory / "ic_launcher_foreground.png"
        )

    adaptive_dir = ANDROID_RES / "mipmap-anydpi-v26"
    adaptive_dir.mkdir(parents=True, exist_ok=True)
    (adaptive_dir / "ic_launcher.xml").write_text(ADAPTIVE_ICON_XML)
    print(
        f"applied {len(IOS_SIZES)} iOS + {len(ANDROID_SIZES)} Android "
        f"+ {len(ADAPTIVE_SIZES)} adaptive icons"
    )


if __name__ == "__main__":
    main()

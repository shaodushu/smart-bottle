#!/usr/bin/env python3
"""生成「喝一杯水」App 图标。

设计：iOS 风格蓝色渐变底 + 白色水杯吉祥物（可选笑脸与水线）。
输出 iOS AppIcon 全尺寸与 Android mipmap。

用法：
    python3 tools/app_icon/generate_icon.py            # 只生成预览
    python3 tools/app_icon/generate_icon.py --apply    # 写入 iOS/Android 资源
"""

from __future__ import annotations

import argparse
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
IOS_DIR = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
ANDROID_RES = ROOT / "android/app/src/main/res"
PREVIEW_DIR = Path(__file__).resolve().parent / "preview"

S = 1024
SS = 4  # 超采样倍数，最后缩放回目标尺寸
W = S * SS

# 颜色
BG_TOP = (107, 190, 255)      # #6BBEFF
BG_BOTTOM = (0, 98, 234)      # #0062EA
WHITE = (255, 255, 255)
FACE = (10, 107, 224)         # #0A6BE0
WATER = (191, 231, 255)       # #BFE7FF
WATER_LINE = (143, 212, 255)  # #8FD4FF


def _scale(*values: float) -> tuple[float, ...]:
    return tuple(v * SS for v in values)


def gradient_background() -> Image.Image:
    """竖向渐变 + 左上柔光。"""
    gradient = Image.new("RGB", (1, W))
    top = gradient.load()
    for y in range(W):
        t = y / (W - 1)
        # ease-in 让上端亮色停留更久
        e = t**0.82
        top[0, y] = tuple(
            round(BG_TOP[i] + (BG_BOTTOM[i] - BG_TOP[i]) * e) for i in range(3)
        )
    bg = gradient.resize((W, W), Image.Resampling.BICUBIC)

    glow = Image.new("L", (W, W), 0)
    gd = ImageDraw.Draw(glow)
    cx, cy, radius = _scale(290, 120, 780)
    gd.ellipse((cx - radius, cy - radius, cx + radius, cy + radius), fill=70)
    glow = glow.filter(ImageFilter.GaussianBlur(120 * SS))
    light = Image.new("RGB", (W, W), WHITE)
    return Image.composite(light, bg, glow)


def bottle_mask() -> Image.Image:
    """白色瓶身（含瓶盖、瓶颈、瓶身）的蒙版，用于裁剪水面。"""
    mask = Image.new("L", (W, W), 0)
    d = ImageDraw.Draw(mask)
    body = _scale(330, 306, 694, 812)
    cap = _scale(428, 174, 596, 258)
    neck = _scale(448, 240, 576, 320)
    d.rounded_rectangle(body, radius=64 * SS, fill=255)
    d.rounded_rectangle(cap, radius=28 * SS, fill=255)
    d.rounded_rectangle(neck, radius=24 * SS, fill=255)
    # 瓶身底部用更大的圆角
    d.rounded_rectangle(
        _scale(330, 640, 694, 812), radius=130 * SS, fill=255
    )
    return mask


def draw_bottle(layer: Image.Image, variant: str) -> None:
    d = ImageDraw.Draw(layer)
    cap = _scale(428, 174, 596, 258)
    neck = _scale(448, 240, 576, 320)
    body = _scale(330, 306, 694, 812)

    # 瓶盖与瓶颈比瓶身略暗，增加层次
    d.rounded_rectangle(cap, radius=28 * SS, fill=WHITE)
    d.rounded_rectangle(neck, radius=24 * SS, fill=WHITE)
    d.rounded_rectangle(body, radius=64 * SS, fill=WHITE)
    d.rounded_rectangle(
        _scale(330, 640, 694, 812), radius=130 * SS, fill=WHITE
    )

    # 瓶盖上的小高光
    d.rounded_rectangle(
        _scale(452, 196, 500, 230), radius=16 * SS, fill=(236, 247, 255)
    )

    if variant == "playful":
        water_base = 664
        wave_amp = 9
    else:
        water_base = 600
        wave_amp = 12

    # 水面：一条正弦波，裁剪进瓶身
    water_layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    wd = ImageDraw.Draw(water_layer)
    points = []
    step = 8 * SS
    x = 330
    while x <= 694:
        y = water_base + wave_amp * math.sin((x / 1024) * math.pi * 4)
        points.append((x * SS, y * SS))
        x += 4
    points += [(694 * SS, 812 * SS), (330 * SS, 812 * SS)]
    wd.polygon(points, fill=WATER + (255,))
    layer.alpha_composite(water_layer)

    # 水线稍微加深
    line = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ld = ImageDraw.Draw(line)
    x = 330
    prev = None
    while x <= 694:
        y = water_base + wave_amp * math.sin((x / 1024) * math.pi * 4)
        point = (x * SS, y * SS)
        if prev is not None:
            ld.line([prev, point], fill=WATER_LINE + (255,), width=6 * SS)
        prev = point
        x += 4
    layer.alpha_composite(line)

    if variant == "playful":
        # 眼睛
        for cx in (438, 586):
            d.ellipse(
                _scale(cx - 14, 466, cx + 14, 512),
                fill=FACE,
            )
        # 微笑
        d.arc(
            _scale(446, 508, 578, 626),
            start=24,
            end=156,
            fill=FACE,
            width=20 * SS,
        )


def render(variant: str) -> Image.Image:
    base = gradient_background().convert("RGBA")
    bottle = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    draw_bottle(bottle, variant)

    mask = bottle_mask()
    clipped = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    clipped.paste(bottle, (0, 0), mask)
    base.alpha_composite(clipped)
    return base.convert("RGB").resize((S, S), Image.Resampling.LANCZOS)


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

# Android 8+ 自适应图标：108dp 画布，前景缩到安全区内。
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


def render_foreground(variant: str) -> Image.Image:
    """透明背景的瓶身，缩小后放进自适应图标安全区。"""
    bottle = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    draw_bottle(bottle, variant)
    mask = bottle_mask()
    clipped = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    clipped.paste(bottle, (0, 0), mask)

    scale = 0.86
    shrunk = clipped.resize(
        (round(W * scale), round(W * scale)), Image.Resampling.LANCZOS
    )
    canvas = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    offset = (W - shrunk.width) // 2
    canvas.alpha_composite(shrunk, (offset, offset))
    return canvas


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true", help="写入 iOS/Android 资源")
    parser.add_argument(
        "--variant",
        choices=["playful", "clean"],
        default="playful",
        help="playful=带笑脸，clean=纯瓶身",
    )
    args = parser.parse_args()

    icon = render(args.variant)

    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)
    icon.save(PREVIEW_DIR / f"icon_{args.variant}_1024.png")
    # 小尺寸预览，检查辨识度
    small = Image.new("RGB", (560, 200), (242, 242, 247))
    x = 20
    for size in (180, 120, 80, 40):
        thumb = icon.resize((size, size), Image.Resampling.LANCZOS)
        small.paste(thumb, (x, 20 + (180 - size) // 2))
        x += size + 20
    small.save(PREVIEW_DIR / f"preview_{args.variant}.png")
    print(f"preview -> {PREVIEW_DIR}")

    if not args.apply:
        return

    for name, size in IOS_SIZES.items():
        target = icon.resize((size, size), Image.Resampling.LANCZOS)
        target.save(IOS_DIR / name)
    for name, size in ANDROID_SIZES.items():
        target = icon.resize((size, size), Image.Resampling.LANCZOS)
        target.save(ANDROID_RES / name)

    background = gradient_background()
    foreground = render_foreground(args.variant)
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

#!/usr/bin/env python3
"""把 tools/art_gen/out/ 的 WorkBuddy 生图原图处理成 App 可直接打包的素材。

处理内容：
    1. 图标贴纸表 → 抠白转透明、切格、统一尺寸 → assets/icons/${1x,2.0x,3.0x}
    2. 吉祥物表情表 → 去纯白外背景、切格、裁边 → assets/art/mascot/*.png（+ offline 去色派生）
    3. 登录/引导插画 → 右下角平台水印背景补丁 → assets/art/illustrations/*.png
    4. App 图标母图 → 抠白 + 纸纹底合成 → tools/art_gen/out/app_icon_final.png
    5. 纸纹可平铺底图 → assets/paper/paper_tile*.png

用法：
    python3 tools/art_gen/postprocess.py
    python3 tools/art_gen/postprocess.py --preview   # 额外输出预览拼图到 out/preview_*.png
"""

from __future__ import annotations

import argparse
import shutil
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
OUT = HERE / "out"
RAW = OUT / "generated-images"
ASSETS = ROOT / "assets"

INK = (43, 38, 32)  # #2B2620
PAGE_PAPER = (246, 241, 230)  # #F6F1E6
CARD_PAPER = (254, 253, 250)  # #FEFDFA

# 图标贴纸表 → 按行优先的图标名（与 manifest.json 提示词顺序一致）
ICON_SHEETS: list[tuple[str, int, int, list[str]]] = [
    (
        "icons_1_nav.png",
        4,
        2,
        [
            "chevron_right",
            "chevron_left",
            "chevron_up",
            "chevron_down",
            "back_arrow",
            "plus",
            "minus",
            "close",
        ],
    ),
    (
        "icons_2_state.png",
        4,
        2,
        [
            "circle",
            "check_circle",
            "refresh",
            "undo",
            "info_circle",
            "warn_triangle",
            "error_circle",
            "octagon_x",
        ],
    ),
    (
        "icons_3_comm.png",
        4,
        2,
        [
            "wifi",
            "bluetooth",
            "lock",
            "mail",
            "eye",
            "eye_off",
            "seal_check",
            "chat_bubble",
        ],
    ),
    (
        "icons_4_media.png",
        4,
        2,
        [
            "mic",
            "play",
            "stop",
            "pause_circle",
            "play_circle",
            "music_note",
            "textformat",
            "number",
        ],
    ),
    (
        "icons_5_tools.png",
        4,
        2,
        [
            "camera",
            "photo",
            "pencil",
            "trash",
            "rectangle_stack",
            "square_arrow_right",
            "arrow_up",
            None,
        ],
    ),
]

# 第一次生成版 icons_6_tabs 的 house/drop 四格质量更好；第二次生成版的人像四格正确。
TABS_V1 = RAW / "A_minimalist_hand_drawn_UI_ico_2026-12-16T16-12-54.png"
TABS_V2 = OUT / "icons_6_tabs.png"


def grid_cells(img: Image.Image, cols: int, rows: int) -> list[Image.Image]:
    w, h = img.size
    cells = []
    for r in range(rows):
        for c in range(cols):
            box = (
                round(c * w / cols),
                round(r * h / rows),
                round((c + 1) * w / cols),
                round((r + 1) * h / rows),
            )
            cells.append(img.crop(box))
    return cells


def ink_alpha(rgb: np.ndarray, cutoff_hi: float = 235, cutoff_lo: float = 110) -> np.ndarray:
    lum = 0.299 * rgb[..., 0] + 0.587 * rgb[..., 1] + 0.114 * rgb[..., 2]
    a = np.clip((cutoff_hi - lum) / (cutoff_hi - cutoff_lo), 0, 1)
    a[a < 0.08] = 0
    return a


def keep_big_components(alpha: np.ndarray, min_area: int = 25) -> np.ndarray:
    mask = alpha > 0.15
    lbl, n = ndimage.label(mask, structure=np.ones((3, 3), dtype=int))
    if n == 0:
        return alpha
    counts = np.bincount(lbl.ravel())
    keep = np.zeros(n + 1, dtype=bool)
    keep[1:] = counts[1:] >= min_area
    return np.where(keep[lbl], alpha, 0)


def crop_to_alpha(alpha: np.ndarray, pad_frac: float = 0.04) -> np.ndarray:
    ys, xs = np.where(alpha > 0.2)
    if len(xs) == 0:
        return alpha
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    pad = int(round(max(x1 - x0, y1 - y0) * pad_frac))
    x0, y0 = max(0, x0 - pad), max(0, y0 - pad)
    x1, y1 = min(alpha.shape[1], x1 + pad), min(alpha.shape[0], y1 + pad)
    return alpha[y0:y1, x0:x1]


def fit_into(alpha: np.ndarray, canvas: int, content: int) -> Image.Image:
    h, w = alpha.shape
    scale = content / max(h, w)
    nw, nh = max(1, round(w * scale)), max(1, round(h * scale))
    a_img = Image.fromarray((alpha * 255).astype(np.uint8), "L").resize((nw, nh), Image.LANCZOS)
    out = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    ink_img = Image.new("RGBA", (nw, nh), (*INK, 255))
    ink_img.putalpha(a_img)
    out.alpha_composite(ink_img, ((canvas - nw) // 2, (canvas - nh) // 2))
    return out


def extract_icon(cell: Image.Image) -> Image.Image:
    rgb = np.asarray(cell.convert("RGB")).astype(np.float32)
    a = keep_big_components(ink_alpha(rgb))
    a = crop_to_alpha(a)
    return fit_into(a, canvas=72, content=60)


def convert_icons() -> dict[str, Image.Image]:
    icons: dict[str, Image.Image] = {}
    for sheet_name, cols, rows, names in ICON_SHEETS:
        img = Image.open(OUT / sheet_name)
        for name, cell in zip(names, grid_cells(img, cols, rows)):
            if name is None:
                continue
            icons[name] = extract_icon(cell)

    if not TABS_V1.exists():
        raise SystemExit(f"缺少旧版 Tab 图标表: {TABS_V1}")
    v1_cells = grid_cells(Image.open(TABS_V1), 4, 2)
    for name, cell in zip(["home", "home_fill", "drop", "drop_fill"], v1_cells[:4]):
        icons[name] = extract_icon(cell)
    v2_cells = grid_cells(Image.open(TABS_V2), 4, 2)
    for name, cell in zip(
        ["posture", "posture_fill", "profile", "profile_fill"], v2_cells[4:8]
    ):
        icons[name] = extract_icon(cell)

    base = ASSETS / "icons"
    for d in (base, base / "2.0x", base / "3.0x"):
        d.mkdir(parents=True, exist_ok=True)
    for name, img72 in icons.items():
        img72.save(base / "3.0x" / f"{name}.png", optimize=True)
        img72.resize((48, 48), Image.LANCZOS).save(base / "2.0x" / f"{name}.png", optimize=True)
        img72.resize((24, 24), Image.LANCZOS).save(base / f"{name}.png", optimize=True)
    print(f"icons: {len(icons)} 个 → assets/icons/{{,2.0x,3.0x}}")
    return icons


def key_white_background(cell: Image.Image) -> Image.Image:
    """只把与格子边缘连通的近白背景设透明，保留杯子内部的白色区域。"""
    rgb = np.asarray(cell.convert("RGB")).astype(np.int16)
    near_white = (rgb.min(axis=2) >= 230) & ((rgb.max(axis=2) - rgb.min(axis=2)) <= 22)
    lbl, _ = ndimage.label(near_white)
    border = np.unique(
        np.concatenate([lbl[0, :], lbl[-1, :], lbl[:, 0], lbl[:, -1]])
    )
    border = border[border != 0]
    bg = np.isin(lbl, border)
    alpha = np.where(bg, 0.0, 1.0)
    # 边缘轻微羽化，去掉锯齿
    alpha = ndimage.gaussian_filter(alpha, sigma=0.6)
    # 裁掉残留的平台水印/杂点：只保留较大的前景连通块
    lbl_fg, n_fg = ndimage.label(alpha > 0.5, structure=np.ones((3, 3), dtype=int))
    if n_fg:
        counts = np.bincount(lbl_fg.ravel())
        keep = np.zeros(n_fg + 1, dtype=bool)
        keep[1:] = counts[1:] >= 120
        alpha = np.where(keep[lbl_fg] | (alpha < 0.5) & (alpha > 0), alpha, 0) * keep[lbl_fg]
    rgba = np.dstack([rgb.astype(np.uint8), (np.clip(alpha, 0, 1) * 255).astype(np.uint8)])
    return Image.fromarray(rgba, "RGBA")


def convert_mascot() -> dict[str, Image.Image]:
    sheet = Image.open(OUT / "mascot_sheet.png")
    moods = ["calm", "smug", "thirsty", "worried", "measuring", "sleepy"]
    cells = grid_cells(sheet, 3, 2)
    out: dict[str, Image.Image] = {}
    for mood, cell in zip(moods, cells):
        rgba = key_white_background(cell)
        bbox = rgba.getchannel("A").point(lambda v: 255 if v > 20 else 0).getbbox()
        if bbox:
            rgba = rgba.crop(bbox)
        # 统一输出高度 360px（3x 下够 100pt 内展示）
        target_h = 360
        scale = target_h / rgba.height
        rgba = rgba.resize(
            (round(rgba.width * scale), target_h), Image.LANCZOS
        )
        out[mood] = rgba

    gray = ImageOps.grayscale(out["calm"])
    cool = Image.new("RGBA", gray.size, (120, 118, 114, 255))
    offline = Image.merge(
        "RGBA",
        (
            Image.blend(gray, cool.getchannel("R"), 0.35),
            Image.blend(gray, cool.getchannel("G"), 0.35),
            Image.blend(gray, cool.getchannel("B"), 0.35),
            out["calm"].getchannel("A"),
        ),
    )
    out["offline"] = offline

    base = ASSETS / "art" / "mascot"
    base.mkdir(parents=True, exist_ok=True)
    for mood, img in out.items():
        img.save(base / f"{mood}.png", optimize=True)
    print(f"mascot: {len(out)} 个表情 → assets/art/mascot/")
    return out


ILLUSTRATIONS = (
    "hero_login",
    "hero_onboarding",
    "hero_water",
    "hero_posture",
    "hero_device",
    "hero_voice",
)


def patch_watermark(img: Image.Image) -> Image.Image:
    """用左侧同尺寸纸纹块羽化覆盖右下角平台水印。"""
    w, h = img.size
    x0, y0 = int(w * 0.845), int(h * 0.915)
    rw, rh = w - x0, h - y0
    src = img.crop((x0 - rw - 24, y0, x0 - 24, h))
    mask = Image.new("L", (rw, rh), 255)
    edge = 10
    px = np.asarray(mask).copy()
    ramp = np.linspace(0, 1, edge)
    for i in range(edge):
        px[: i + 1, :] = np.minimum(px[: i + 1, :], (ramp[i] * 255).astype(np.uint8))
        px[-i - 1 :, :] = np.minimum(px[-i - 1 :, :], (ramp[i] * 255).astype(np.uint8))
        px[:, : i + 1] = np.minimum(px[:, : i + 1], (ramp[i] * 255).astype(np.uint8))
        px[:, -i - 1 :] = np.minimum(px[:, -i - 1 :], (ramp[i] * 255).astype(np.uint8))
    out = img.copy()
    out.paste(src, (x0, y0), Image.fromarray(px, "L"))
    return out


def convert_illustrations() -> None:
    base = ASSETS / "art" / "illustrations"
    base.mkdir(parents=True, exist_ok=True)
    for name in ILLUSTRATIONS:
        img = Image.open(OUT / f"{name}.png").convert("RGB")
        img = patch_watermark(img)
        img.save(base / f"{name}.png", optimize=True)
    print(f"illustrations: {len(ILLUSTRATIONS)} 张 → assets/art/illustrations/")


def make_paper_tile(base_rgb: tuple[int, int, int], seed: int, size: int = 256) -> Image.Image:
    rng = np.random.default_rng(seed)
    base = np.array(base_rgb, dtype=np.float32)
    noise = rng.normal(0, 0.9, (size, size, 1)).astype(np.float32)
    # 低对比纸浆斑块（可平铺：低分辨率噪声本身经 FFT 周期化）
    low = rng.normal(0, 1.0, (32, 32)).astype(np.float32)
    low = ndimage.gaussian_filter(low, sigma=2.2, mode="wrap")
    low = np.kron(low, np.ones((size // 32, size // 32), dtype=np.float32))
    low = ndimage.gaussian_filter(low, sigma=2.0, mode="wrap")
    low = low / (np.abs(low).max() + 1e-6) * 0.8
    arr = base[None, None, :] + noise + low[..., None]
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")

    # 细纤维：在 3×3 平铺上画，再取中间块，保证边缘无缝
    big = Image.new("RGB", (size * 3, size * 3))
    for dy in range(3):
        for dx in range(3):
            big.paste(img, (dx * size, dy * size))
    draw = ImageDraw.Draw(big, "RGBA")
    for _ in range(46):
        cx, cy = rng.integers(size, size * 2, size=2)
        ang = rng.uniform(0, np.pi)
        length = rng.uniform(4, 16)
        shade = int(rng.choice([-1, 1]) * rng.uniform(1.5, 3))
        color = tuple(int(np.clip(c + shade, 0, 255)) for c in base_rgb) + (24,)
        x1, y1 = cx + np.cos(ang) * length, cy + np.sin(ang) * length
        draw.line((cx, cy, x1, y1), fill=color, width=1)
    return big.crop((size, size, size * 2, size * 2))


def make_paper() -> Image.Image:
    base = ASSETS / "paper"
    base.mkdir(parents=True, exist_ok=True)
    page = make_paper_tile(PAGE_PAPER, seed=11)
    card = make_paper_tile(CARD_PAPER, seed=23)
    page.save(base / "paper_tile.png", optimize=True)
    card.save(base / "paper_tile_card.png", optimize=True)
    print("paper: paper_tile.png, paper_tile_card.png → assets/paper/")
    return page


def make_app_icon(page_tile: Image.Image) -> Image.Image:
    src = Image.open(OUT / "app_icon.png").convert("RGB")
    rgb = np.asarray(src).astype(np.float32)
    a = keep_big_components(ink_alpha(rgb, cutoff_hi=235, cutoff_lo=130), min_area=40)
    a = crop_to_alpha(a, pad_frac=0.02)
    art = fit_into(a, canvas=1024, content=860)
    bg = Image.new("RGB", (1024, 1024))
    for y in range(0, 1024, 256):
        for x in range(0, 1024, 256):
            bg.paste(page_tile, (x, y))
    bg.save(OUT / "app_icon_background.png", optimize=True)
    art.save(OUT / "app_icon_foreground.png", optimize=True)
    bg = bg.convert("RGBA")
    bg.alpha_composite(art)
    final = bg.convert("RGB")
    final.save(OUT / "app_icon_final.png", optimize=True)
    print("app_icon: out/app_icon_final.png (+ background/foreground)")
    return final


def make_icon_preview(icons: dict[str, Image.Image], page: Image.Image) -> None:
    names = sorted(icons)
    cols = 8
    rows = (len(names) + cols - 1) // cols
    cell_w, cell_h = 132, 112
    canvas = Image.new("RGB", (cols * cell_w, rows * cell_h), PAGE_PAPER)
    for i, name in enumerate(names):
        r, c = divmod(i, cols)
        x, y = c * cell_w, r * cell_h
        # 用中性墨色在卡片色块上展示
        tile = Image.new("RGB", (72, 72), CARD_PAPER)
        canvas.paste(tile, (x + 30, y + 10))
        icon = icons[name]
        canvas.paste(icon, (x + 30, y + 10), icon)
    canvas.save(OUT / "preview_icons.png", optimize=True)
    print("preview: out/preview_icons.png")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--preview", action="store_true")
    args = parser.parse_args()

    icons = convert_icons()
    convert_mascot()
    convert_illustrations()
    page_tile = make_paper()
    make_app_icon(page_tile)
    if args.preview:
        make_icon_preview(icons, page_tile)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

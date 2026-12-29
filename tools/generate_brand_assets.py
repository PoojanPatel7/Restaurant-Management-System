"""Generates every Dawatos brand asset + platform launcher icon from the two
master files `app_logo.jpeg` (rounded-square app icon) and `Full_logo.jpeg`
(horizontal lock-up).

Usage (from the repo root):
    python tools/generate_brand_assets.py <dir containing app_logo.jpeg & Full_logo.jpeg>

Outputs
  assets/branding/app_icon.png          1024px rounded icon, transparent corners
  assets/branding/app_icon_square.png   1024px full-bleed square (maskable)
  assets/branding/mark.png              transparent emblem (navy + amber)
  assets/branding/wordmark.png          transparent "Dawatos" word (alpha mask)
  lib/core/branding/dawatos_wordmark_metrics.dart   letter slice metrics
  android / ios / macos / web / windows launcher icons
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SRC = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT
BRAND = ROOT / "assets" / "branding"
BRAND.mkdir(parents=True, exist_ok=True)

NAVY = (11, 26, 54)


def smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def rounded_mask(size: int, radius_ratio: float, ss: int = 4) -> Image.Image:
    big = size * ss
    m = Image.new("L", (big, big), 0)
    ImageDraw.Draw(m).rounded_rectangle(
        (0, 0, big - 1, big - 1), radius=int(big * radius_ratio), fill=255
    )
    return m.resize((size, size), Image.LANCZOS)


# --------------------------------------------------------------------------
# 1. App icon
# --------------------------------------------------------------------------
icon_src = Image.open(SRC / "app_logo.jpeg").convert("RGB")
# measured bounds of the rounded square inside the 1254px JPEG
box = (42, 41, 1212, 1211)
rounded_crop = icon_src.crop((box[0] + 3, box[1] + 3, box[2] - 3, box[3] - 3))
app_icon = rounded_crop.resize((1024, 1024), Image.LANCZOS).convert("RGBA")
app_icon.putalpha(rounded_mask(1024, 0.255))
app_icon.save(BRAND / "app_icon.png")

# full-bleed (no rounded corners) – crop well inside so only art remains
inner = icon_src.crop((box[0] + 40, box[1] + 40, box[2] - 40, box[3] - 40))
square = inner.resize((1024, 1024), Image.LANCZOS)
square.save(BRAND / "app_icon_square.png")

# --------------------------------------------------------------------------
# 2. Transparent emblem ("mark")
# --------------------------------------------------------------------------
arr = np.asarray(icon_src.crop(box)).astype(np.float32)
diff = (255.0 - arr).max(axis=2)
alpha = smoothstep(95.0, 210.0, diff)
a3 = np.clip(alpha, 1e-3, 1.0)[..., None]
rgb = np.clip((arr - (1.0 - a3) * 255.0) / a3, 0, 255)
mark = np.dstack([rgb, alpha * 255.0]).astype(np.uint8)
mark_img = Image.fromarray(mark, "RGBA")
bbox = mark_img.getchannel("A").point(lambda v: 255 if v > 24 else 0).getbbox()
mark_img = mark_img.crop(bbox)
side = int(max(mark_img.size) * 1.08)
canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
canvas.paste(
    mark_img,
    ((side - mark_img.width) // 2, (side - mark_img.height) // 2),
    mark_img,
)
mark_final = canvas.resize((1024, 1024), Image.LANCZOS)
mark_final.save(BRAND / "mark.png")

# --------------------------------------------------------------------------
# 3. Wordmark ("Dawatos") from the full lock-up – navy only, alpha mask
# --------------------------------------------------------------------------
full = Image.open(SRC / "Full_logo.jpeg").convert("RGB")
wm_box = (490, 330, 1450, 540)
wm = np.asarray(full.crop(wm_box)).astype(np.float32)
luma = wm @ np.array([0.299, 0.587, 0.114], dtype=np.float32)
orange = (wm[..., 0] - wm[..., 2]) > 55
wm_alpha = np.clip((225.0 - luma) / (225.0 - 70.0), 0.0, 1.0)
wm_alpha[orange] = 0.0
rgba = np.zeros(wm.shape[:2] + (4,), dtype=np.uint8)
rgba[..., 0:3] = NAVY
rgba[..., 3] = (wm_alpha * 255).astype(np.uint8)
wm_img = Image.fromarray(rgba, "RGBA")
wb = wm_img.getchannel("A").point(lambda v: 255 if v > 40 else 0).getbbox()
wm_img = wm_img.crop(wb)
wm_img.save(BRAND / "wordmark.png")

# letter slices via column projection
cols = np.asarray(wm_img.getchannel("A")).max(axis=0) > 90
spans: list[tuple[int, int]] = []
start = None
for x, on in enumerate(cols):
    if on and start is None:
        start = x
    if not on and start is not None:
        spans.append((start, x))
        start = None
if start is not None:
    spans.append((start, len(cols)))
print("wordmark", wm_img.size, "letter spans:", spans)

# amber sparkle centre (orange pixels inside the 'o'), normalised to wordmark
oy, ox = np.where(orange)
sx = (ox.mean() + wm_box[0] - 490 - wb[0]) / wm_img.width if len(ox) else 0.86
sy = (oy.mean() + wm_box[1] - 330 - wb[1]) / wm_img.height if len(oy) else 0.5
print("sparkle", sx, sy)

# Letters touch each other, so cut at the ink-minimum nearest to the expected
# D|a|w|a|t|o|s joins (expected positions are fractions of the wordmark width).
W = wm_img.width
col_ink = np.asarray(wm_img.getchannel("A")).astype(float).sum(axis=0)
boundaries = [0.0]
for frac in (0.160, 0.312, 0.506, 0.671, 0.742, 0.885):
    centre = int(frac * W)
    lo, hi = max(1, centre - 30), min(W - 1, centre + 30)
    boundaries.append(float(lo + int(col_ink[lo:hi].argmin())) / W)
boundaries.append(1.0)
print("letter bounds", [round(b, 4) for b in boundaries])
metrics_dart = f"""// GENERATED by tools/generate_brand_assets.py - do not edit by hand.
// Slice metrics for assets/branding/wordmark.png ({wm_img.width}x{wm_img.height}).

const double kDawatosWordmarkAspect = {wm_img.width / wm_img.height:.5f};
const double kDawatosSparkleX = {sx:.5f};
const double kDawatosSparkleY = {sy:.5f};

/// Normalised x boundaries between the letters D-a-w-a-t-o-s.
const List<double> kDawatosLetterBounds = <double>[
  {', '.join(f'{b:.5f}' for b in boundaries)},
];
"""
(ROOT / "lib" / "core" / "branding").mkdir(parents=True, exist_ok=True)
(ROOT / "lib" / "core" / "branding" / "dawatos_wordmark_metrics.dart").write_text(
    metrics_dart, encoding="utf-8"
)

# --------------------------------------------------------------------------
# 4. Platform launcher icons
# --------------------------------------------------------------------------
def save_png(img: Image.Image, path: Path, size: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    img.resize((size, size), Image.LANCZOS).save(path)


# Android legacy launcher icons
for folder, px in {
    "mdpi": 48,
    "hdpi": 72,
    "xhdpi": 96,
    "xxhdpi": 144,
    "xxxhdpi": 192,
}.items():
    save_png(app_icon, ROOT / f"android/app/src/main/res/mipmap-{folder}/ic_launcher.png", px)
    save_png(app_icon, ROOT / f"android/app/src/main/res/mipmap-{folder}/ic_launcher_round.png", px)

# Android adaptive icon: transparent emblem on the pale brand background
fg_sizes = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}
for folder, px in fg_sizes.items():
    fg = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    inner_px = int(px * 0.60)
    m = mark_final.resize((inner_px, inner_px), Image.LANCZOS)
    fg.paste(m, ((px - inner_px) // 2, (px - inner_px) // 2), m)
    out = ROOT / f"android/app/src/main/res/drawable-{folder}/ic_launcher_foreground.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    fg.save(out)

res = ROOT / "android/app/src/main/res"
(res / "mipmap-anydpi-v26").mkdir(parents=True, exist_ok=True)
(res / "mipmap-anydpi-v26" / "ic_launcher.xml").write_text(
    """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@drawable/ic_launcher_foreground"/>
    <monochrome android:drawable="@drawable/ic_launcher_foreground"/>
</adaptive-icon>
""",
    encoding="utf-8",
)
(res / "mipmap-anydpi-v26" / "ic_launcher_round.xml").write_text(
    (res / "mipmap-anydpi-v26" / "ic_launcher.xml").read_text(encoding="utf-8"),
    encoding="utf-8",
)
(res / "values").mkdir(parents=True, exist_ok=True)
(res / "values" / "ic_launcher_background.xml").write_text(
    """<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#EEF2FF</color>
</resources>
""",
    encoding="utf-8",
)

# iOS
ios_dir = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
if ios_dir.exists():
    contents = json.loads((ios_dir / "Contents.json").read_text(encoding="utf-8"))
    for item in contents["images"]:
        base = float(item["size"].split("x")[0])
        scale = int(item["scale"].rstrip("x"))
        px = int(round(base * scale))
        # iOS icons must be opaque
        sq = square.resize((px, px), Image.LANCZOS).convert("RGB")
        sq.save(ios_dir / item["filename"])

# macOS
mac_dir = ROOT / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
if mac_dir.exists():
    for px in (16, 32, 64, 128, 256, 512, 1024):
        save_png(app_icon, mac_dir / f"app_icon_{px}.png", px)

# Web
web = ROOT / "web"
if web.exists():
    save_png(app_icon, web / "favicon.png", 64)
    save_png(app_icon, web / "icons/Icon-192.png", 192)
    save_png(app_icon, web / "icons/Icon-512.png", 512)
    save_png(square, web / "icons/Icon-maskable-192.png", 192)
    save_png(square, web / "icons/Icon-maskable-512.png", 512)

# Windows .ico (multi-resolution)
ico_path = ROOT / "windows/runner/resources/app_icon.ico"
app_icon.save(
    ico_path,
    format="ICO",
    sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)],
)

# Installer wizard images (Inno Setup)
installer = ROOT / "installer"
if installer.exists():
    wiz = Image.new("RGB", (164, 314), (255, 255, 255))
    ic = app_icon.resize((120, 120), Image.LANCZOS)
    wiz.paste(ic, (22, 40), ic)
    wiz.save(installer / "wizard_large.bmp")
    small = Image.new("RGB", (55, 55), (255, 255, 255))
    ic2 = app_icon.resize((44, 44), Image.LANCZOS)
    small.paste(ic2, (5, 5), ic2)
    small.save(installer / "wizard_small.bmp")

print("brand assets generated")

#!/usr/bin/env python3
"""Build matched GRUB2 + Plymouth assets for the 'aminus' boot theme.

Reference geometry is 3840x2160 (DeviceScale=1). At that size the animation is
drawn 1:1; other resolutions scale by screen_height/2160 at runtime.
Usage: build_assets.py <frames_dir> <ubuntu_spinner_dir> <out_dir>
"""
import os
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw

FRAMES_DIR, SPINNER_DIR, OUT = sys.argv[1:4]
NAME = "aminus"
REF_W, REF_H = 3840, 2160
SRC_BG = np.array([0, 4, 30], float)          # navy backdrop baked into the frames
TARGET = (0xF4, 0xF5, 0xFF)                   # replaces Ubuntu orange
UB_ORANGES = [(0xE9, 0x54, 0x20), (0xEF, 0x86, 0x61)]  # #E95420 + its focus-ring tint
UB_FILL = np.array([54, 58, 61], float)       # Ubuntu entry/lock dark fill
HIDPI = 2                                     # Ubuntu assets are 1x; two-step doubles them at 4K
CROP = (344, 296, 680, 732)                   # union bbox of all 70 frames + 8px pad (336x436)
KEY_FLOOR = 4.0                               # RGB distance: kills +/-2 LSB noise in the backdrop
KEY_RAMP = 64.0                               # distance at which a pixel is fully opaque

ply = os.path.join(OUT, "plymouth", NAME)
grub = os.path.join(OUT, "grub", NAME)
os.makedirs(ply, exist_ok=True)
os.makedirs(grub, exist_ok=True)


def color_to_alpha(rgb):
    """GIMP-style colour-to-alpha against SRC_BG (content is always brighter than bg)."""
    c = rgb.astype(float)
    dist = np.linalg.norm(np.clip(c - SRC_BG, 0, None), axis=2)
    a = np.clip((dist - KEY_FLOOR) / (KEY_RAMP - KEY_FLOOR), 0, 1)
    # Keep the source RGB (hue-faithful); alpha alone fades dim dots into black.
    out = np.dstack([c, a[..., None] * 255]).round().astype(np.uint8)
    out[a == 0] = 0
    return Image.fromarray(out, "RGBA")


# ---------------------------------------------------------------- animation
frames = sorted(
    (f for f in os.listdir(FRAMES_DIR) if f.endswith(".png") and not f.startswith("._")),
    key=lambda f: int(f.rsplit("-", 1)[1].split(".")[0]),
)
keyed = []
for i, f in enumerate(frames):
    im = Image.open(os.path.join(FRAMES_DIR, f)).convert("RGB").crop(CROP)
    k = color_to_alpha(np.array(im))
    k.save(os.path.join(ply, f"frame-{i}.png"), optimize=True)
    keyed.append(k)
FW, FH = keyed[0].size
print(f"frames: {len(keyed)} @ {FW}x{FH}")

# ------------------------------------------------- GRUB handoff backgrounds
# Plymouth places frame-0 at (W/2 - w/2, H/2 - h/2); integer division in both.
def placed(canvas_w, canvas_h):
    bg = Image.new("RGBA", (canvas_w, canvas_h), (0, 0, 0, 255))
    bg.alpha_composite(keyed[0], ((canvas_w - FW) // 2, (canvas_h - FH) // 2))
    return bg.convert("RGB")

# Theme desktop-image: square, fit-height + centred => logo is always
# FH/2160 of screen height, horizontally centred, on any aspect ratio.
placed(REF_H, REF_H).save(os.path.join(grub, "background.png"), optimize=True)
# gfxterm background for hidden-menu / post-selection: full 16:9 frame, stretch.
placed(REF_W, REF_H).save(os.path.join(grub, "handoff.png"), optimize=True)

# ------------------------------------------- Ubuntu dialog assets, recoloured
def recolor(path, mode):
    im = Image.open(path).convert("RGBA")
    a = np.array(im).astype(float)
    rgb = a[..., :3]
    if mode == "ring":  # orange blended over the dark fill -> blue-white over the dark fill
        best = np.zeros(rgb.shape[:2])
        for o in UB_ORANGES:
            d = np.array(o, float) - UB_FILL
            t = np.clip(((rgb - UB_FILL) * d).sum(2) / (d * d).sum(), 0, 1)
            # only pixels that actually lie on the fill->orange line
            resid = np.linalg.norm(rgb - (UB_FILL + t[..., None] * d), axis=2)
            t = np.where(resid < 18, t, 0)
            best = np.maximum(best, t)
        rgb = UB_FILL + best[..., None] * (np.array(TARGET, float) - UB_FILL) + \
            (rgb - UB_FILL) * (1 - best[..., None])
    elif mode == "tint":  # near-white glyph -> TARGET
        lum = rgb.max(2, keepdims=True) / 255.0
        rgb = lum * np.array(TARGET, float)
    a[..., :3] = np.clip(rgb, 0, 255)
    out = Image.fromarray(a.round().astype(np.uint8), "RGBA")
    return out.resize((out.width * HIDPI, out.height * HIDPI), Image.NEAREST)

recolor(os.path.join(SPINNER_DIR, "entry.png"), "ring").save(os.path.join(ply, "entry.png"))
recolor(os.path.join(SPINNER_DIR, "lock.png"), "ring").save(os.path.join(ply, "lock.png"))
recolor(os.path.join(SPINNER_DIR, "bullet.png"), "tint").save(os.path.join(ply, "bullet.png"))
# Progress bar swatches (two-step: bg 0x606060, fg was 0xffffff -> TARGET)
Image.new("RGBA", (4, 4), (0x60, 0x60, 0x60, 255)).save(os.path.join(ply, "bar-bg.png"))
Image.new("RGBA", (4, 4), TARGET + (255,)).save(os.path.join(ply, "bar-fg.png"))

# ----------------------------------- GRUB 9-slice boxes in the same style
B = 2 * HIDPI  # Ubuntu ring is 2px at 1x
fill = tuple(int(v) for v in UB_FILL) + (255,)
ring = TARGET + (255,)

def nine_slice(prefix, fill_rgba, ring_rgba, inset=0):
    """GRUB offsets box content by the w/e slice widths, so the horizontal
    text inset lives inside the side slices (ring + `inset` px of fill)."""
    side = B + inset

    def side_piece(h, ring_left):
        im = Image.new("RGBA", (side, h), fill_rgba)
        ImageDraw.Draw(im).rectangle(
            [(0, 0) if ring_left else (inset, 0), (B - 1, h - 1) if ring_left else (side - 1, h - 1)],
            fill=ring_rgba)
        return im

    pieces = {
        "c": Image.new("RGBA", (B, B), fill_rgba),
        "n": Image.new("RGBA", (B, B), ring_rgba),
        "s": Image.new("RGBA", (B, B), ring_rgba),
        "w": side_piece(B, True), "e": side_piece(B, False),
        "nw": Image.new("RGBA", (side, B), ring_rgba), "ne": Image.new("RGBA", (side, B), ring_rgba),
        "sw": Image.new("RGBA", (side, B), ring_rgba), "se": Image.new("RGBA", (side, B), ring_rgba),
    }
    for k, im in pieces.items():
        im.save(os.path.join(grub, f"{prefix}_{k}.png"))

ITEM_INSET = 24
nine_slice("select", fill, ring, ITEM_INSET)
nine_slice("item", (0, 0, 0, 0), (0, 0, 0, 0), ITEM_INSET)   # same geometry, invisible

# ------------------------------------------------------------- GRUB fonts
dejavu = "/usr/share/fonts/truetype/dejavu"
latin = ["-r", "0x20-0x7E,0xA0-0x17F,0x2010-0x2027,0x2190-0x2193"]
for face, ttf, size in [("Aminus Sans", "DejaVuSans.ttf", 36),
                        ("Aminus Sans", "DejaVuSans.ttf", 28),
                        ("Aminus Mono", "DejaVuSansMono.ttf", 32)]:
    tag = face.split()[1].lower()
    subprocess.run(["grub-mkfont", "-n", face, "-s", str(size), *latin,
                    "-o", os.path.join(grub, f"{tag}-{size}.pf2"),
                    os.path.join(dejavu, ttf)], check=True)

with open(os.path.join(OUT, "geometry.txt"), "w") as fh:
    fh.write(f"ref={REF_W}x{REF_H} frame={FW}x{FH} frames={len(keyed)} fps=10 "
             f"origin=({(REF_W-FW)//2},{(REF_H-FH)//2})\n")
print(open(os.path.join(OUT, "geometry.txt")).read().strip())

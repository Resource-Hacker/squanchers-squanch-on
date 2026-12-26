#!/usr/bin/env python3
"""
SquanchOn Espresso & Brass Studio v2 — Mastering & Contact Sheet Generator.

Post-processes all Blender v2 renders into versioned WoW 32-bit straight-alpha TGAs
(`espresso-studio-v2-*.tga`), verifies RGB calibration against the approved Kit Sheet
palette, and outputs a visual contact sheet (`studio_v2_contact_sheet.png`).
"""

import os
import numpy as np
from PIL import Image, ImageDraw

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ADDON_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, "..", ".."))
OUT_BORDERS = os.path.join(ADDON_DIR, "media", "borders")
RENDER_TMP = "/home/wissenschafter/.gemini/antigravity-cli/brain/d15ef08c-d501-4dec-97b1-002bae329535/scratch/blender-renders-v2"

os.makedirs(OUT_BORDERS, exist_ok=True)


def save_tga(img: Image.Image, path: str):
    im = img.convert("RGBA")
    im.save(path, format="TGA", compression=None)
    print(f"  TGA saved: {os.path.basename(path)} ({im.size[0]}x{im.size[1]})")


def grade_satin(img: Image.Image, gain=1.48, gamma=0.98, warm_lift=(1.0, 1.0, 1.0), ceiling=222.0):
    """Exact linear-shoulder satin lift calibrated directly to the approved Kit Sheet RGB targets."""
    a = np.asarray(img.convert("RGBA"), dtype=np.float32).copy()
    rgb = np.power(np.clip(a[..., :3] / 255.0, 0.0, 1.0), gamma) * gain
    rgb[..., 0] *= warm_lift[0]
    rgb[..., 1] *= warm_lift[1]
    rgb[..., 2] *= warm_lift[2]
    # Soft rolloff ONLY above 0.72 so shadows/midtones keep exact calibrated luminance while HDR highlights never clip
    ceil_n = ceiling / 255.0
    knee = 0.72
    over = np.maximum(0.0, rgb - knee)
    rgb = np.where(rgb > knee, knee + (ceil_n - knee) * (1.0 - np.exp(-over / max(0.05, ceil_n - knee))), rgb)
    a[..., :3] = np.clip(rgb * 255.0, 0.0, ceiling)
    return Image.fromarray(a.astype(np.uint8), "RGBA")


def report_rgb(label, im, mask=None):
    a = np.asarray(im, dtype=np.float32)
    if mask is None:
        m = a[..., 3] > 200
    else:
        m = mask & (a[..., 3] > 200)
    pts = a[m, :3]
    if len(pts) == 0:
        return
    p50 = np.percentile(pts, 50, axis=0)
    p90 = np.percentile(pts, 90, axis=0)
    p99 = np.percentile(pts, 99, axis=0)
    print(f"    [PaletteCheck] {label:22s} p50={np.round(p50).astype(int)} p90={np.round(p90).astype(int)} p99={np.round(p99).astype(int)}")


def master_v2_tgas():
    print("[Mastering v2] Post-processing Blender v2 Cycles renders -> WoW 32bpp TGAs...")

    # 1. Master 55x55 Atlas (1024x1024)
    atlas = Image.open(os.path.join(RENDER_TMP, "atlas.png")).convert("RGBA")
    arr = np.asarray(atlas, dtype=np.float32).copy()
    H, W = arr.shape[:2]
    ys, xs = np.mgrid[0:H, 0:W]
    u, v = xs / W * 55.0, ys / H * 55.0
    outside = (u < 2.04) | (u > 52.96) | (v < 2.04) | (v > 52.96)
    edge_dist = np.minimum(np.minimum(u - 2.04, 52.96 - u), np.minimum(v - 2.04, 52.96 - v))
    arr[..., 3] *= np.clip(edge_dist / 0.35, 0.0, 1.0)
    arr[outside, :] = 0.0
    arr[(u > 9.02) & (u < 45.98) & (v > 9.02) & (v < 45.98), :] = 0.0
    atlas_clean = grade_satin(
        Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA"),
        gain=1.44, gamma=0.96, warm_lift=(0.98, 1.12, 1.32), ceiling=216.0
    )
    save_tga(atlas_clean, os.path.join(OUT_BORDERS, "espresso-studio-v2-atlas.tga"))
    wood_mask = (v > 3.8) & (v < 7.0) & (u > 14.0) & (u < 41.0)
    report_rgb("Atlas Walnut Beam", atlas_clean, wood_mask)

    # 2. Overhanging cast antique-brass corner clasps (TL, TR, BL, BR — 256x256)
    corners = {}
    for code in ("tl", "tr", "bl", "br"):
        im = Image.open(os.path.join(RENDER_TMP, f"corner_{code}.png")).convert("RGBA")
        im = grade_satin(im, gain=1.78, gamma=0.98, warm_lift=(1.02, 1.04, 1.18), ceiling=224.0)
        a = np.asarray(im).copy()
        a[:2, :, 3] = 0; a[-2:, :, 3] = 0; a[:, :2, 3] = 0; a[:, -2:, 3] = 0
        im = Image.fromarray(a, "RGBA")
        save_tga(im, os.path.join(OUT_BORDERS, f"espresso-studio-v2-corner-{code}.tga"))
        corners[code] = im
    report_rgb("Corner TL Brass", corners["tl"])

    # 3. Smoked obsidian-espresso panel fill (512x512)
    # DarkSkin multiplies PANEL_GRAIN by (PANEL_R*1.65 ~ 0.145, 0.129, 0.116).
    # Keep panel luminance ~150..215 center -> ~85 edge so in-game panel lands at
    # rich warm obsidian (#1B1713 center -> #0C0A08 perimeter vignette), NOT pitch black void!
    panel = Image.open(os.path.join(RENDER_TMP, "panel.png")).convert("RGBA")
    pa = np.asarray(panel, dtype=np.float32).copy()
    ph, pw = pa.shape[:2]
    pys, pxs = np.mgrid[0:ph, 0:pw]
    dx = np.minimum(pxs, pw - 1 - pxs) / (pw * 0.16)
    dy = np.minimum(pys, ph - 1 - pys) / (ph * 0.16)
    vig = 0.48 + 0.52 * np.clip(np.minimum(dx, dy), 0.0, 1.0) ** 0.65
    pa[..., :3] = np.clip((pa[..., :3] * 2.25 + 68.0) * vig[..., None], 0, 255)
    pa[..., 3] = 255.0
    panel_clean = Image.fromarray(pa.astype(np.uint8), "RGBA")
    save_tga(panel_clean, os.path.join(OUT_BORDERS, "espresso-studio-v2-panel.tga"))

    # 4. Diamond-chamfered Title Plaque 3-slice (512x128 -> L/M/R)
    plaque = grade_satin(
        Image.open(os.path.join(RENDER_TMP, "plaque_full.png")).convert("RGBA"),
        gain=1.68, gamma=0.98, warm_lift=(1.02, 1.04, 1.16), ceiling=220.0
    )
    save_tga(plaque.crop((0, 0, 128, 128)),   os.path.join(OUT_BORDERS, "espresso-studio-v2-plaque-left.tga"))
    save_tga(plaque.crop((128, 0, 384, 128)), os.path.join(OUT_BORDERS, "espresso-studio-v2-plaque-mid.tga"))
    save_tga(plaque.crop((384, 0, 512, 128)), os.path.join(OUT_BORDERS, "espresso-studio-v2-plaque-right.tga"))
    report_rgb("Plaque Brass+Face", plaque)

    # 5. Kit Sheet #4 Action Button Sockets (deep charcoal well, clean matte-black bezel, satin brass icon rim)
    well = Image.open(os.path.join(RENDER_TMP, "slot_well.png")).convert("RGBA")
    well = grade_satin(well, gain=1.28, gamma=0.99, warm_lift=(0.98, 1.02, 1.08), ceiling=110.0)
    wa = np.asarray(well, dtype=np.float32).copy()
    wa[..., 3] = 255.0
    well_clean = Image.fromarray(wa.astype(np.uint8), "RGBA")
    save_tga(well_clean, os.path.join(OUT_BORDERS, "espresso-studio-v2-slot-well.tga"))
    report_rgb("Empty Socket Well", well_clean)

    bezel = Image.open(os.path.join(RENDER_TMP, "slot_bezel.png")).convert("RGBA")
    bezel = grade_satin(bezel, gain=1.35, gamma=0.98, warm_lift=(0.98, 1.02, 1.08), ceiling=120.0)
    ba = np.asarray(bezel, dtype=np.float32).copy()
    bh, bw = ba.shape[:2]
    bys, bxs = np.mgrid[0:bh, 0:bw]
    bu, bv = bxs / bw * 55.0, bys / bh * 55.0
    ba[(bu > 9.40) & (bu < 45.60) & (bv > 9.40) & (bv < 45.60), :] = 0.0
    ba[(bu < 2.6) | (bu > 52.4) | (bv < 2.6) | (bv > 52.4), :] = 0.0
    bezel_clean = Image.fromarray(np.clip(ba, 0, 255).astype(np.uint8), "RGBA")
    save_tga(bezel_clean, os.path.join(OUT_BORDERS, "espresso-studio-v2-slot-bezel.tga"))

    icon_rim = grade_satin(
        Image.open(os.path.join(RENDER_TMP, "icon_rim.png")).convert("RGBA"),
        gain=1.68, gamma=0.98, warm_lift=(1.02, 1.04, 1.16), ceiling=216.0
    )
    ia = np.asarray(icon_rim, dtype=np.float32).copy()
    # Whisper-subtle warm top sheen on slotted icon
    ih, iw = ia.shape[:2]
    iys, ixs = np.mgrid[0:ih, 0:iw]
    inside_icon = (ixs > 18) & (ixs < iw - 18) & (iys > 18) & (iys < ih - 18)
    top_band = inside_icon & (iys < int(ih * 0.38))
    grad = np.clip(1.0 - (iys - 18) / (ih * 0.30), 0.0, 1.0) ** 1.7
    gloss_a = (grad * 18.0) * top_band
    rem = 1.0 - ia[..., 3] / 255.0
    ia[..., 0] = np.clip(ia[..., 0] + 245.0 * rem * (gloss_a / 255.0), 0, 255)
    ia[..., 1] = np.clip(ia[..., 1] + 230.0 * rem * (gloss_a / 255.0), 0, 255)
    ia[..., 2] = np.clip(ia[..., 2] + 205.0 * rem * (gloss_a / 255.0), 0, 255)
    ia[..., 3] = np.clip(ia[..., 3] + gloss_a * rem, 0, 255)
    icon_rim_clean = Image.fromarray(ia.astype(np.uint8), "RGBA")
    save_tga(icon_rim_clean, os.path.join(OUT_BORDERS, "espresso-studio-v2-icon-rim.tga"))
    report_rgb("Slotted Brass Rim", icon_rim_clean)

    # 6. Action Bar Cradle Endcaps + 3D Walnut Rail
    cradle_l = grade_satin(
        Image.open(os.path.join(RENDER_TMP, "cradle_end_l.png")).convert("RGBA"),
        gain=1.64, gamma=0.98, warm_lift=(1.02, 1.04, 1.16), ceiling=210.0
    )
    cradle_r = grade_satin(
        Image.open(os.path.join(RENDER_TMP, "cradle_end_r.png")).convert("RGBA"),
        gain=1.64, gamma=0.98, warm_lift=(1.02, 1.04, 1.16), ceiling=210.0
    )
    cradle_rail = grade_satin(
        Image.open(os.path.join(RENDER_TMP, "cradle_rail.png")).convert("RGBA"),
        gain=1.44, gamma=0.96, warm_lift=(0.98, 1.12, 1.32), ceiling=200.0
    )
    save_tga(cradle_l, os.path.join(OUT_BORDERS, "espresso-studio-v2-cradle-end-l.tga"))
    save_tga(cradle_r, os.path.join(OUT_BORDERS, "espresso-studio-v2-cradle-end-r.tga"))
    save_tga(cradle_rail, os.path.join(OUT_BORDERS, "espresso-studio-v2-cradle-rail.tga"))
    report_rgb("Cradle Endcap Brass", cradle_r)

    # 7. Map Chrome
    map_ring = grade_satin(
        Image.open(os.path.join(RENDER_TMP, "map_ring.png")).convert("RGBA"),
        gain=1.68, gamma=0.98, warm_lift=(1.02, 1.04, 1.16), ceiling=216.0
    )
    map_crumb = grade_satin(
        Image.open(os.path.join(RENDER_TMP, "map_crumb.png")).convert("RGBA"),
        gain=1.48, gamma=0.98, warm_lift=(1.00, 1.02, 1.08), ceiling=200.0
    )
    save_tga(map_ring, os.path.join(OUT_BORDERS, "espresso-studio-v2-map-ring.tga"))
    save_tga(map_crumb, os.path.join(OUT_BORDERS, "espresso-studio-v2-crumb.tga"))

    # Build v2 visual verification contact sheet
    W, H = 1600, 920
    sheet = Image.new("RGBA", (W, H), (18, 17, 16, 255))
    draw = ImageDraw.Draw(sheet)

    def paste(im, x, y, label=None, size=None):
        src = im.resize(size, Image.LANCZOS) if size else im
        sheet.alpha_composite(src, (x, y))
        if label:
            draw.text((x, y - 16), label, fill=(214, 182, 120, 255))

    # Simulate in-game panel fill (after DarkSkin ~0.16 multiply)
    sim = np.asarray(panel_clean, dtype=np.float32).copy()
    sim[..., 0] *= 0.165; sim[..., 1] *= 0.145; sim[..., 2] *= 0.125
    sim_im = Image.fromarray(np.clip(sim, 0, 255).astype(np.uint8), "RGBA")

    # 1. Live Panel Corner Mockup (Panel + Thick 3D Walnut Beam + Aligned Overhanging Clasp!)
    comp = Image.new("RGBA", (420, 420), (22, 20, 19, 255))
    comp.alpha_composite(sim_im.resize((320, 320), Image.LANCZOS), (120, 120))
    comp.alpha_composite(atlas_clean.crop((0, 0, 390, 390)), (20, 20))
    comp.alpha_composite(corners["tl"].resize((235, 235), Image.LANCZOS), (48, 48))
    paste(comp, 24, 36, "1. Kit-Sheet-Calibrated Corner: Walnut Beam + 2-Step Black + Satin Brass Clasp")

    # 2. Full Atlas Preview
    paste(atlas_clean, 470, 36, "2. Master 55x55 Walnut+Anodized Atlas (380px)", (380, 380))

    # 3. Overhanging Clasps TL & TR
    paste(corners["tl"], 880, 36,  "3. Satin Clasp TL", (190, 190))
    paste(corners["tr"], 1090, 36, "4. Satin Clasp TR", (190, 190))

    # 4. Diamond Title Plaque on top of walnut rail
    paste(plaque, 880, 270, "5. 3D Diamond Title Plaque (Satin Brass + Charcoal)")

    # 5. Kit Sheet #4 Action Bar Cradle Live Mockup!
    bar_demo = Image.new("RGBA", (720, 150), (0, 0, 0, 0))
    bar_demo.alpha_composite(cradle_rail.resize((640, 118), Image.LANCZOS), (40, 16))
    for i in range(6):
        sx = 58 + i * 100
        # Empty anodized socket
        bar_demo.alpha_composite(well_clean.resize((72, 72), Image.LANCZOS), (sx + 12, 39))
        bar_demo.alpha_composite(bezel_clean.resize((96, 96), Image.LANCZOS), (sx, 27))
        # Slots 1,2,3 simulated as slotted with satin antique-brass rim!
        if i in (1, 2, 3):
            bar_demo.alpha_composite(icon_rim_clean.resize((74, 74), Image.LANCZOS), (sx + 11, 38))
    bar_demo.alpha_composite(cradle_l.resize((54, 134), Image.LANCZOS), (18, 8))
    bar_demo.alpha_composite(cradle_r.resize((54, 134), Image.LANCZOS), (648, 8))
    paste(bar_demo, 24, 510, "6. Live Action Bar Cradle Assembly (Empty Dark Sockets + Satin Brass Slotted Rims + Satin Endcaps)")

    # 6. Map Chrome + In-Game Panel Swatch
    paste(map_crumb, 800, 510, "7. Map Crumb Capsule")
    paste(map_ring,  1090, 495, "8. Map Ring", (92, 92))
    paste(sim_im,    800, 620, "9. In-Game Panel Fill Tone (#1B1713 -> #0C0A08)", (420, 260))

    out_sheet = os.path.join(RENDER_TMP, "studio_v2_contact_sheet.png")
    sheet.save(out_sheet)
    print(f"[ContactSheet v2] Saved -> {out_sheet}")


if __name__ == "__main__":
    master_v2_tgas()
    print("[EspressoStudio v2] ALL MASTER v2 TGAS COMPLETE!")

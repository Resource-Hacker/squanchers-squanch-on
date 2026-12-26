#!/usr/bin/env python3
"""
SquanchOn Espresso & Brass Studio — Inkscape 1.4 Vector Icons & TGA Mastering Pipeline.

1. Drafts crisp geometric monochrome vector icons (SVG) and renders via Inkscape 1.4 CLI
   with a subtle brushed antique-brass vertical gradient & top-edge specular polish.
2. Post-processes all Blender Cycles PNG renders into WoW-ready 32-bit straight-alpha
   power-of-two TGA assets (`espresso-studio-v1-*.tga`):
   - Enforces strict alpha=0 outer border guard (<2.0/55) and interior void (9..46/55)
     on the 1024x1024 master atlas so WoW edge clamping never bleeds.
   - Slices the 512x128 3D title plaque cleanly into tileable L/M/R 3-slice TGAs.
   - Normalizes `bar-espresso.tga` peak brightness so WoW `SetStatusBarColor` stays vivid.
   - Builds a studio contact sheet PNG for visual verification before Lua wiring.
"""

import os
import subprocess
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ADDON_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, "..", ".."))
OUT_BORDERS = os.path.join(ADDON_DIR, "media", "borders")
OUT_TEXTURES = os.path.join(ADDON_DIR, "media", "textures")
SVG_DIR = os.path.join(SCRIPT_DIR, "icons")
RENDER_TMP = "/home/wissenschafter/.gemini/antigravity-cli/brain/d15ef08c-d501-4dec-97b1-002bae329535/scratch/blender-renders"

os.makedirs(OUT_BORDERS, exist_ok=True)
os.makedirs(OUT_TEXTURES, exist_ok=True)
os.makedirs(SVG_DIR, exist_ok=True)
os.makedirs(RENDER_TMP, exist_ok=True)

BRASS_DEFS = """
  <defs>
    <linearGradient id="brassGrad" gradientUnits="userSpaceOnUse" x1="0" y1="18" x2="0" y2="112">
      <stop offset="0%"   stop-color="#F0D48E"/>
      <stop offset="38%"  stop-color="#CFA759"/>
      <stop offset="78%"  stop-color="#9B7532"/>
      <stop offset="100%" stop-color="#74541F"/>
    </linearGradient>
    <filter id="softDrop" x="-20%" y="-20%" width="140%" height="140%">
      <feGaussianBlur in="SourceAlpha" stdDeviation="2.5" result="blur"/>
      <feOffset in="blur" dx="0" dy="3" result="off"/>
      <feFlood flood-color="#000000" flood-opacity="0.78" result="col"/>
      <feComposite in="col" in2="off" operator="in" result="sh"/>
      <feMerge>
        <feMergeNode in="sh"/>
        <feMergeNode in="SourceGraphic"/>
      </feMerge>
    </filter>
  </defs>
"""

BRASS_DEFS_64 = """
  <defs>
    <linearGradient id="brassGrad" gradientUnits="userSpaceOnUse" x1="0" y1="12" x2="0" y2="52">
      <stop offset="0%"   stop-color="#F0D48E"/>
      <stop offset="40%"  stop-color="#CFA759"/>
      <stop offset="100%" stop-color="#8A6629"/>
    </linearGradient>
    <filter id="softDrop" x="-20%" y="-20%" width="140%" height="140%">
      <feGaussianBlur in="SourceAlpha" stdDeviation="1.5" result="blur"/>
      <feOffset in="blur" dx="0" dy="2" result="off"/>
      <feFlood flood-color="#000000" flood-opacity="0.75" result="col"/>
      <feComposite in="col" in2="off" operator="in" result="sh"/>
      <feMerge>
        <feMergeNode in="sh"/>
        <feMergeNode in="SourceGraphic"/>
      </feMerge>
    </filter>
  </defs>
"""

ICONS_SVG = {
    # Navigation arrow / "Locate me" compass dart (Waybound X.KNOEPFE.ich)
    "compass": f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">
{BRASS_DEFS}
  <g filter="url(#softDrop)" fill="none" stroke="url(#brassGrad)" stroke-width="7.5" stroke-linecap="round" stroke-linejoin="round">
    <circle cx="64" cy="64" r="44"/>
    <polygon points="86,42 70,74 42,86 58,54" fill="url(#brassGrad)" stroke="none"/>
    <circle cx="64" cy="64" r="5" fill="#1A1410" stroke="none"/>
  </g>
</svg>""",

    # Folded map / switch layer (Waybound X.KNOEPFE.wechsel)
    "map": f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">
{BRASS_DEFS}
  <g filter="url(#softDrop)" fill="none" stroke="url(#brassGrad)" stroke-width="7.5" stroke-linecap="round" stroke-linejoin="round">
    <polygon points="20,34 49,24 79,36 108,26 108,94 79,104 49,92 20,102"/>
    <line x1="49" y1="24" x2="49" y2="92"/>
    <line x1="79" y1="36" x2="79" y2="104"/>
  </g>
</svg>""",

    # Padlock locked (Waybound X.KNOEPFE.schloss closed)
    "lock": f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">
{BRASS_DEFS}
  <g filter="url(#softDrop)">
    <path d="M42,56 V42 A22,22 0 0 1 86,42 V56" fill="none" stroke="url(#brassGrad)" stroke-width="9" stroke-linecap="round"/>
    <rect x="30" y="56" width="68" height="50" rx="9" fill="url(#brassGrad)"/>
    <circle cx="64" cy="77" r="7" fill="#17120E"/>
    <rect x="60.5" y="80" width="7" height="14" rx="3" fill="#17120E"/>
  </g>
</svg>""",

    # Padlock unlocked (Waybound X.KNOEPFE.schloss open)
    "unlock": f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">
{BRASS_DEFS}
  <g filter="url(#softDrop)">
    <path d="M42,56 V40 A22,22 0 0 1 84,32" fill="none" stroke="url(#brassGrad)" stroke-width="9" stroke-linecap="round"/>
    <rect x="30" y="56" width="68" height="50" rx="9" fill="url(#brassGrad)"/>
    <circle cx="64" cy="77" r="7" fill="#17120E"/>
    <rect x="60.5" y="80" width="7" height="14" rx="3" fill="#17120E"/>
  </g>
</svg>""",

    # Gear / Settings (Waybound X.KNOEPFE.rad)
    "gear": f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">
{BRASS_DEFS}
  <g filter="url(#softDrop)" fill="url(#brassGrad)">
    <path d="M56,18 H72 L75,31 A35,35 0 0 1 86,36 L98,29 L109,40 L102,52 A35,35 0 0 1 107,63 L120,66 V82 L107,85 A35,35 0 0 1 102,96 L109,108 L98,119 L86,112 A35,35 0 0 1 75,117 L72,130 H56 L53,117 A35,35 0 0 1 42,112 L30,119 L19,108 L26,96 A35,35 0 0 1 21,85 L8,82 V66 L21,63 A35,35 0 0 1 26,52 L19,40 L30,29 L42,36 A35,35 0 0 1 53,31 Z" transform="translate(0,-10) scale(0.92) translate(5.5,6)"/>
    <circle cx="64" cy="64" r="18" fill="#16120E"/>
  </g>
</svg>""",

    # Right chevron (Waybound X.AUSFAHREN expand)
    "chevron-r": f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">
{BRASS_DEFS}
  <polyline filter="url(#softDrop)" points="46,28 84,64 46,100" fill="none" stroke="url(#brassGrad)" stroke-width="12" stroke-linecap="round" stroke-linejoin="round"/>
</svg>""",

    # Left chevron (Waybound X.AUSFAHREN collapse)
    "chevron-l": f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">
{BRASS_DEFS}
  <polyline filter="url(#softDrop)" points="82,28 44,64 82,100" fill="none" stroke="url(#brassGrad)" stroke-width="12" stroke-linecap="round" stroke-linejoin="round"/>
</svg>""",

    # Breadcrumb separator diamond-chevron (World ▸ Kalimdor ▸ Orgrimmar)
    "crumb-sep": f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
{BRASS_DEFS_64}
  <polygon filter="url(#softDrop)" points="20,14 48,32 20,50 27,32" fill="url(#brassGrad)"/>
</svg>""",
}


def save_tga(img: Image.Image, path: str):
    """Save crisp 32-bit RGBA uncompressed TGA (WoW standard)."""
    im = img.convert("RGBA")
    im.save(path, format="TGA", compression=None)
    print(f"  TGA saved: {os.path.basename(path)} ({im.size[0]}x{im.size[1]})")


def build_inkscape_icons():
    print("[VectorIcons] Rendering SVG icons via Inkscape 1.4...")
    built = {}
    for name, svg_text in ICONS_SVG.items():
        svg_path = os.path.join(SVG_DIR, f"{name}.svg")
        png_path = os.path.join(RENDER_TMP, f"icon_{name}.png")
        with open(svg_path, "w") as f:
            f.write(svg_text)
        size = 64 if name == "crumb-sep" else 128
        subprocess.run(
            ["inkscape", svg_path, "--export-type=png", f"--export-filename={png_path}",
             f"--export-width={size}", f"--export-height={size}"],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        im = Image.open(png_path).convert("RGBA")
        out_tga = os.path.join(OUT_BORDERS, f"espresso-studio-v1-icon-{name}.tga")
        save_tga(im, out_tga)
        built[name] = im
    return built


def master_blender_tgas():
    print("[Mastering] Post-processing Blender Cycles renders -> WoW 32bpp TGAs...")

    # 1. Master 55x55 Atlas (1024x1024) — strict alpha mask at u<2.0 and interior 9.0..46.0
    atlas = Image.open(os.path.join(RENDER_TMP, "atlas.png")).convert("RGBA")
    arr = np.asarray(atlas, dtype=np.float32).copy()
    H, W = arr.shape[:2]
    ys, xs = np.mgrid[0:H, 0:W]
    u = xs / W * 55.0
    v = ys / H * 55.0
    # Strict zero outside [2.02..52.98] so WoW clamp never smears a dark fringe
    outside = (u < 2.04) | (u > 52.96) | (v < 2.04) | (v > 52.96)
    # Soft outer shadow feather from 2.04..2.35 so shadow fades smoothly to 0
    edge_dist = np.minimum(np.minimum(u - 2.04, 52.96 - u), np.minimum(v - 2.04, 52.96 - v))
    feather = np.clip(edge_dist / 0.35, 0.0, 1.0)
    arr[..., 3] *= feather
    arr[outside, :] = 0.0
    # Strict zero inside the [9.0..46.0] interior void
    inside = (u > 9.02) & (u < 45.98) & (v > 9.02) & (v < 45.98)
    arr[inside, :] = 0.0
    atlas_clean = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")
    save_tga(atlas_clean, os.path.join(OUT_BORDERS, "espresso-studio-v1-atlas.tga"))

    # Verify alpha safety
    chk = np.asarray(atlas_clean)
    print(f"    Atlas alpha check: outer(1,512)={chk[512,1,3]}, shadow(48,512)={chk[512,48,3]}, beam(110,512)={chk[512,110,3]}, center(512,512)={chk[512,512,3]}")

    # 2. Overhanging corner hardware (TL, TR, BL, BR — 256x256 each)
    corners = {}
    for code in ("tl", "tr", "bl", "br"):
        im = Image.open(os.path.join(RENDER_TMP, f"corner_{code}.png")).convert("RGBA")
        # Clear 2px edge perimeter so no clamp smear
        a = np.asarray(im).copy()
        a[:2, :, 3] = 0; a[-2:, :, 3] = 0; a[:, :2, 3] = 0; a[:, -2:, 3] = 0
        im = Image.fromarray(a, "RGBA")
        save_tga(im, os.path.join(OUT_BORDERS, f"espresso-studio-v1-corner-{code}.tga"))
        corners[code] = im

    # 3. Smoked obsidian-espresso panel fill (512x512, opaque RGB, clean alpha=255)
    # DarkSkin multiplies PANEL_GRAIN by (PANEL_R*1.65 ~ 0.145, 0.129, 0.116), so
    # keep panel luminance in ~[105..195] with crisp inner perimeter shadow vignette
    # so the in-game panel lands at luxurious dark smoked obsidian (#181410 -> #0A0807).
    panel = Image.open(os.path.join(RENDER_TMP, "panel.png")).convert("RGBA")
    pa = np.asarray(panel, dtype=np.float32).copy()
    ph, pw = pa.shape[:2]
    pys, pxs = np.mgrid[0:ph, 0:pw]
    dx = np.minimum(pxs, pw - 1 - pxs) / (pw * 0.18)
    dy = np.minimum(pys, ph - 1 - pys) / (ph * 0.18)
    vig = 0.52 + 0.48 * np.clip(np.minimum(dx, dy), 0.0, 1.0) ** 0.65
    pa[..., :3] = np.clip((pa[..., :3] * 1.95 + 22.0) * vig[..., None], 0, 255)
    pa[..., 3] = 255.0
    panel_clean = Image.fromarray(pa.astype(np.uint8), "RGBA")
    save_tga(panel_clean, os.path.join(OUT_BORDERS, "espresso-studio-v1-panel.tga"))

    # 4. Diamond-chamfered Title Plaque 3-slice (512x128 -> 128x128 L, 256x128 M, 128x128 R)
    plaque = Image.open(os.path.join(RENDER_TMP, "plaque_full.png")).convert("RGBA")
    pl_l = plaque.crop((0, 0, 128, 128))
    pl_m = plaque.crop((128, 0, 384, 128))
    pl_r = plaque.crop((384, 0, 512, 128))
    save_tga(pl_l, os.path.join(OUT_BORDERS, "espresso-studio-v1-plaque-left.tga"))
    save_tga(pl_m, os.path.join(OUT_BORDERS, "espresso-studio-v1-plaque-mid.tga"))
    save_tga(pl_r, os.path.join(OUT_BORDERS, "espresso-studio-v1-plaque-right.tga"))

    # 5. Action button socket kit (well, single-tex bezel, machined brass icon rim)
    well = Image.open(os.path.join(RENDER_TMP, "slot_well.png")).convert("RGBA")
    wa = np.asarray(well, dtype=np.float32).copy()
    wa[..., 3] = 255.0
    well_clean = Image.fromarray(wa.astype(np.uint8), "RGBA")
    save_tga(well_clean, os.path.join(OUT_BORDERS, "espresso-studio-v1-slot-well.tga"))

    bezel = Image.open(os.path.join(RENDER_TMP, "slot_bezel.png")).convert("RGBA")
    ba = np.asarray(bezel, dtype=np.float32).copy()
    bh, bw = ba.shape[:2]
    bys, bxs = np.mgrid[0:bh, 0:bw]
    bu, bv = bxs / bw * 55.0, bys / bh * 55.0
    ba[(bu > 9.45) & (bu < 45.55) & (bv > 9.45) & (bv < 45.55), :] = 0.0
    ba[(bu < 2.2) | (bu > 52.8) | (bv < 2.2) | (bv > 52.8), :] = 0.0
    bezel_clean = Image.fromarray(np.clip(ba, 0, 255).astype(np.uint8), "RGBA")
    save_tga(bezel_clean, os.path.join(OUT_BORDERS, "espresso-studio-v1-slot-bezel.tga"))

    icon_rim = Image.open(os.path.join(RENDER_TMP, "icon_rim.png")).convert("RGBA")
    ia = np.asarray(icon_rim, dtype=np.float32).copy()
    # Add whisper-subtle top-edge glass satin gloss across upper 36% of open icon well
    ih, iw = ia.shape[:2]
    iys, ixs = np.mgrid[0:ih, 0:iw]
    inside_icon = (ixs > 18) & (ixs < iw - 18) & (iys > 18) & (iys < ih - 18)
    top_band = inside_icon & (iys < int(ih * 0.42))
    grad = np.clip(1.0 - (iys - 18) / (ih * 0.34), 0.0, 1.0) ** 1.6
    gloss_a = (grad * 26.0) * top_band
    # Only composite gloss where brass rim isn't already opaque
    rem = (1.0 - ia[..., 3] / 255.0)
    ia[..., 0] = np.clip(ia[..., 0] + 255.0 * rem * (gloss_a / 255.0), 0, 255)
    ia[..., 1] = np.clip(ia[..., 1] + 244.0 * rem * (gloss_a / 255.0), 0, 255)
    ia[..., 2] = np.clip(ia[..., 2] + 220.0 * rem * (gloss_a / 255.0), 0, 255)
    ia[..., 3] = np.clip(ia[..., 3] + gloss_a * rem, 0, 255)
    icon_rim_clean = Image.fromarray(ia.astype(np.uint8), "RGBA")
    save_tga(icon_rim_clean, os.path.join(OUT_BORDERS, "espresso-studio-v1-icon-rim.tga"))

    # 6. Action Bar Cradle End-Caps (128x256 L & R)
    cradle_l = Image.open(os.path.join(RENDER_TMP, "cradle_end_l.png")).convert("RGBA")
    cradle_r = Image.open(os.path.join(RENDER_TMP, "cradle_end_r.png")).convert("RGBA")
    save_tga(cradle_l, os.path.join(OUT_BORDERS, "espresso-studio-v1-cradle-end-l.tga"))
    save_tga(cradle_r, os.path.join(OUT_BORDERS, "espresso-studio-v1-cradle-end-r.tga"))

    # 7. Satin-Metallic Neutral-White Bar Fill (512x64 -> media/textures/bar-espresso.tga)
    bar = Image.open(os.path.join(RENDER_TMP, "bar_espresso.png")).convert("RGBA")
    bara = np.asarray(bar, dtype=np.float32).copy()
    # Convert to pure neutral luminance so WoW SetStatusBarColor never color-shifts class/resource hues!
    lum = 0.299 * bara[..., 0] + 0.587 * bara[..., 1] + 0.114 * bara[..., 2]
    # Stretch to luxury satin metallic range [132 .. 252] with crisp top specular & rich bottom depth
    lo, hi = np.percentile(lum, 2), np.percentile(lum, 99)
    norm = np.clip((lum - lo) / max(1.0, hi - lo), 0.0, 1.0)
    # Subtle top-edge crisp specular highlight + thin recessed bottom shadow
    by = np.linspace(0.0, 1.0, bara.shape[0])[:, None]
    profile = 0.72 + 0.28 * np.sin(np.clip(by * 1.15, 0, 1) * np.pi)
    top_hi = np.exp(-((by - 0.14) / 0.09) ** 2) * 0.20
    bot_sh = np.exp(-((by - 0.96) / 0.07) ** 2) * 0.28
    final_l = np.clip((0.58 + 0.42 * norm) * profile + top_hi - bot_sh, 0.42, 0.99) * 255.0
    bara[..., 0] = final_l
    bara[..., 1] = final_l
    bara[..., 2] = final_l
    bara[..., 3] = 255.0
    bar_clean = Image.fromarray(bara.astype(np.uint8), "RGBA")
    save_tga(bar_clean, os.path.join(OUT_TEXTURES, "bar-espresso.tga"))

    # 8. Map Chrome (3D circular brass ring + chamfered dark obsidian crumb pill)
    map_ring = Image.open(os.path.join(RENDER_TMP, "map_ring.png")).convert("RGBA")
    map_crumb = Image.open(os.path.join(RENDER_TMP, "map_crumb.png")).convert("RGBA")
    save_tga(map_ring, os.path.join(OUT_BORDERS, "espresso-studio-v1-map-ring.tga"))
    save_tga(map_crumb, os.path.join(OUT_BORDERS, "espresso-studio-v1-crumb.tga"))

    return {
        "atlas": atlas_clean,
        "corner_tl": corners["tl"],
        "corner_tr": corners["tr"],
        "panel": panel_clean,
        "plaque": plaque,
        "well": well_clean,
        "bezel": bezel_clean,
        "icon_rim": icon_rim_clean,
        "cradle_l": cradle_l,
        "cradle_r": cradle_r,
        "bar": bar_clean,
        "map_ring": map_ring,
        "map_crumb": map_crumb,
    }


def make_contact_sheet(assets, icons):
    """Compose a dark studio contact sheet so we can visually inspect every single 3D & SVG render."""
    W, H = 1600, 1020
    sheet = Image.new("RGBA", (W, H), (18, 16, 15, 255))
    draw = ImageDraw.Draw(sheet)

    def paste_alpha(im, x, y, label=None, scale=None):
        src = im
        if scale is not None:
            src = im.resize(scale, Image.LANCZOS)
        sheet.alpha_composite(src, (x, y))
        if label:
            draw.text((x, y - 16), label, fill=(216, 180, 108, 255))

    # Left column: 1:1 macro zoom of atlas TL corner (320x320) + full atlas preview (420x420)
    paste_alpha(assets["atlas"], 24, 34, "1. Master 55x55 Atlas (420px preview)", (420, 420))
    # Composite panel fill behind atlas TL zoom to see how real panel looks!
    zoom_bg = assets["panel"].resize((320, 320), Image.LANCZOS).copy()
    zoom_crop = assets["atlas"].crop((0, 0, 320, 320))
    zoom_bg.alpha_composite(zoom_crop, (0, 0))
    paste_alpha(zoom_bg, 24, 490, "2. Atlas TL Corner 1:1 Pixel Macro + Panel Fill")

    # Middle column: Overhanging Corner Clasps (TL + TR), Title Plaque, Action Button Assembly
    # Show TL corner clasp mounted onto walnut beam preview!
    paste_alpha(assets["corner_tl"], 480, 34, "3. Overhanging Corner TL (256)", (220, 220))
    paste_alpha(assets["corner_tr"], 720, 34, "4. Overhanging Corner TR (256)", (220, 220))

    paste_alpha(assets["plaque"], 480, 290, "5. 3D Diamond Title Plaque (512x128)")

    # Composite action slot demo (well + bezel + icon_rim + cradle endcaps!)
    paste_alpha(assets["cradle_l"], 480, 456, "6. Cradle L", (64, 128))
    paste_alpha(assets["well"],     556, 466, "7. Empty Well", (108, 108))
    paste_alpha(assets["bezel"],    676, 456, "8. Slot Bezel", (128, 128))
    # Composite well + bezel + icon_rim together!
    slot_demo = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    slot_demo.alpha_composite(assets["well"].resize((88, 88), Image.LANCZOS), (20, 20))
    slot_demo.alpha_composite(assets["bezel"].resize((128, 128), Image.LANCZOS), (0, 0))
    slot_demo.alpha_composite(assets["icon_rim"].resize((88, 88), Image.LANCZOS), (20, 20))
    paste_alpha(slot_demo,          816, 456, "9. Assembled Socket")
    paste_alpha(assets["cradle_r"], 956, 456, "10. Cradle R", (64, 128))

    # Right column: Satin StatusBar tinted green/amber/gold + Map Chrome + Vector Icons
    bar_raw = assets["bar"]
    def tint_bar(rgb):
        a = np.asarray(bar_raw, dtype=np.float32).copy()
        a[..., 0] = a[..., 0] * rgb[0]
        a[..., 1] = a[..., 1] * rgb[1]
        a[..., 2] = a[..., 2] * rgb[2]
        return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA")

    paste_alpha(tint_bar((0.22, 0.72, 0.34)), 1050, 40,  "11. bar-espresso (Health tint)", (480, 44))
    paste_alpha(tint_bar((0.92, 0.60, 0.14)), 1050, 108, "12. bar-espresso (Focus/Cast tint)", (480, 44))
    paste_alpha(tint_bar((0.20, 0.48, 0.90)), 1050, 176, "13. bar-espresso (Mana tint)", (480, 44))

    paste_alpha(assets["map_crumb"], 1050, 260, "14. Map Crumb Capsule (256x64)")
    paste_alpha(assets["map_ring"],  1330, 240, "15. Map Brass Ring", (96, 96))

    # Inkscape monochrome antique-brass icons row
    ix = 1050
    draw.text((ix, 376), "16. Inkscape 1.4 Monochrome Antique-Brass Map Icons", fill=(216, 180, 108, 255))
    for name, im in icons.items():
        paste_alpha(im, ix, 400, None, (58, 58))
        ix += 66

    # Panel fill swatch (simulated with DarkSkin's ~0.145 espresso multiply so we see real in-game tone!)
    sim_panel = np.asarray(assets["panel"], dtype=np.float32).copy()
    sim_panel[..., 0] *= 0.165; sim_panel[..., 1] *= 0.145; sim_panel[..., 2] *= 0.125
    sim_panel_im = Image.fromarray(np.clip(sim_panel, 0, 255).astype(np.uint8), "RGBA")
    paste_alpha(sim_panel_im, 480, 620, "17. In-Game Smoked Obsidian-Espresso Panel Fill (360px)", (360, 360))

    # Simulated full unit/panel corner composite showing overhanging clasp properly aligned on walnut corner!
    comp = Image.new("RGBA", (360, 360), (22, 20, 18, 255))
    comp.alpha_composite(sim_panel_im.resize((270, 270), Image.LANCZOS), (120, 120))
    comp.alpha_composite(assets["atlas"].crop((0, 0, 340, 340)), (16, 16))
    comp.alpha_composite(assets["corner_tl"].resize((210, 210), Image.LANCZOS), (48, 48))
    paste_alpha(comp, 880, 620, "18. Live Composite: Panel + 3D Walnut Beam + Aligned Brass Clasp")

    out_sheet = os.path.join(RENDER_TMP, "studio_contact_sheet.png")
    sheet.save(out_sheet)
    print(f"[ContactSheet] Saved -> {out_sheet}")


if __name__ == "__main__":
    icons = build_inkscape_icons()
    assets = master_blender_tgas()
    make_contact_sheet(assets, icons)
    print("[EspressoStudio] ALL VECTOR ICONS & MASTER TGAS COMPLETE!")

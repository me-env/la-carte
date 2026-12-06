# /// script
# requires-python = ">=3.13"
# dependencies = ["pillow"]
# ///
"""App Store creative assets ("Header and Search Results"), docs/marketing/app-store-media.md.

    uv run marketing/build-creative.py <set_dir> [out_dir]

<set_dir>: the approved dark screenshot set (iphone-6.9-N-<what>.png from marketing/build-app-store.py).
out_dir defaults to <set_dir>/creative. Option A of App Store Connect: one universal PNG, 5244 x 2950 (16:9),
RGB (no alpha), its key art inside Apple's safe box (1402 x 962 at x 1921, y 660). Apple crops it to 21:9 for the
product page header and to 3:2 for search results. Option B: a header (3840 x 1646) and a search-results asset
(3840 x 2560), each with its own safe box (FORMATS).

Two directions, each <direction>-<format>.png plus previews (never uploaded):
- hero:     the logo and the set's first caption ("Remember what you learn"), nothing else;
- triptych: a word, a person and a metro card (the set's real screens), the rest of the set dimmed beside them.
Previews: <direction>-universal-crop-{21x9,3x2}.png (centred crops, the safe box outlined), and compare.png.
"""

import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SET = Path(sys.argv[1])
OUT = Path(sys.argv[2]) if len(sys.argv) > 2 else SET / "creative"

# name: (canvas w, h), safe box (x, y, w, h). Option A: "universal"; option B: "header" + "search".
FORMATS = {
    "universal": ((5244, 2950), (1921, 660, 1402, 962)),
    "header": ((3840, 1646), (1097, 493, 1646, 661)),
    "search": ((3840, 2560), (836, 765, 2168, 1030)),
}
BG = (26, 26, 26)  # `background`, dark
INK = (242, 242, 240)
SECONDARY = (138, 138, 136)
PINK = (237, 110, 140)  # accent on dark: the one highlighted word
FONT = "/System/Library/Fonts/SFNS.ttf"
# The device inside a set screenshot (build-app-store.py: 1104 x 2398 screen + 5 px edge, top at 390).
DEVICE = (103, 385, 1217, 2793)
GAP = 0.13  # gap between devices, in device widths


def font(size: int, weight: str = "Medium") -> ImageFont.FreeTypeFont:
    f = ImageFont.truetype(FONT, size)
    f.set_variation_by_name(weight)
    return f


def device(name: str, height: int, dim: float = 0.0) -> Image.Image:
    """The framed device of a set screenshot (on the same `background`) at `height`, blended `dim` into it."""
    im = Image.open(SET / f"iphone-6.9-{name}.png").convert("RGB").crop(DEVICE)
    im = im.resize((round(im.width * height / im.height), height), Image.LANCZOS)
    return Image.blend(im, Image.new("RGB", im.size, BG), dim) if dim else im


def logo(height: int) -> Image.Image:
    """The brand kit's dark logo, rendered from its SVG at `height` (RGBA)."""
    with tempfile.TemporaryDirectory() as tmp:
        png = Path(tmp) / "logo.png"
        subprocess.run(["rsvg-convert", "-h", str(height), "-o", png,
                        ROOT / "docs/design/brand/logo-dark.svg"], check=True)
        return Image.open(png).convert("RGBA")


def fit(im: Image.Image, w: int, h: int) -> Image.Image:
    k = min(w / im.width, h / im.height)
    return im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)


def phrase(size: int) -> Image.Image:
    """The set's first caption, "Remember" in the accent pink, on `background` (RGB)."""
    f = font(size)
    probe = ImageDraw.Draw(Image.new("RGB", (1, 1)))
    parts = (("Remember", PINK), (" what you learn", INK))
    w = sum(probe.textlength(t, font=f) for t, _ in parts)
    im = Image.new("RGB", (round(w), round(size * 1.25)), BG)
    d, x = ImageDraw.Draw(im), 0.0
    for t, fill in parts:
        d.text((x, round(size * 0.95)), t, font=f, fill=fill, anchor="ls")
        x += probe.textlength(t, font=f)
    return im


def hero(size: tuple[int, int], safe: tuple[int, int, int, int]) -> Image.Image:
    """The logo and one short phrase, filling the safe box: stacked in a tall box, side by side in a wide one.
    The group is centred on the phrase; the logo on its card (the pink line weighs its bounding box left)."""
    sx, sy, sw, sh = safe
    L = 1000  # nominal logo height; the art is drawn large, then scaled down to the box
    stacked = sw / sh < 1.8
    # The phrase is long: sized against the logo so the logo keeps its weight once the group fits the box.
    mark, text = logo(L), phrase(round(L * (0.25 if stacked else 0.3)))
    optical = round(mark.width * 0.08)  # half-way from the bbox centre to the card's centre (like the app icon)
    if stacked:  # logo over the phrase
        w = max(text.width, mark.width + 2 * optical)
        art = Image.new("RGB", (w, L + round(L * 0.35) + text.height), BG)
        art.paste(mark, ((w - mark.width) // 2 - optical, 0), mark)
        art.paste(text, ((w - text.width) // 2, L + round(L * 0.35)))
    else:  # logo left, the phrase right, on the logo's middle
        gap = round(mark.width * 0.5)
        art = Image.new("RGB", (mark.width + gap + text.width, L), BG)
        art.paste(mark, (0, 0), mark)
        art.paste(text, (mark.width + gap, round(L * 0.5 - text.height * 0.55)))
    art = fit(art, round(sw * 0.92), round(sh * 0.92))
    im = Image.new("RGB", size, BG)
    im.paste(art, (sx + (sw - art.width) // 2, sy + (sh - art.height) // 2))
    return im


def triptych(size: tuple[int, int], safe: tuple[int, int, int, int]) -> Image.Image:
    """A word, a person and a metro card; their bezels may pass the safe box, their content stays in it. The rest
    of the set dimmed beside them, whole devices only, never the revealed station (it would spoil the hidden one)."""
    sx, sy, sw, sh = safe
    ratio = (DEVICE[2] - DEVICE[0]) / (DEVICE[3] - DEVICE[1])
    h = min(round(sh * 1.3), round(sw / (3 + 2 * GAP) / ratio))
    w, gap = round(h * ratio), round(h * ratio * GAP)
    cx, cy = sx + sw // 2, sy + sh // 2
    row = ["7-deck", "6-menu", "7-deck", "1-study", "2-person", "3-metro", "5-interchange", "6-menu", "5-interchange"]
    mid = len(row) // 2
    im = Image.new("RGB", size, BG)
    for i, name in enumerate(row):
        x = cx - w // 2 + (i - mid) * (w + gap)
        if x >= 0 and x + w <= size[0] and 2 * cx - x - w >= 0:  # whole devices, mirrored on both sides
            im.paste(device(name, h, 0.0 if abs(i - mid) <= 1 else 0.85), (x, cy - h // 2))
    return im


def outline(im: Image.Image, safe: tuple[int, int, int, int], left: int = 0, top: int = 0) -> Image.Image:
    x, y, w, h = safe
    im = im.copy()
    ImageDraw.Draw(im).rectangle([x - left, y - top, x - left + w, y - top + h], outline=(0, 200, 255), width=6)
    return im


def crops(name: str, im: Image.Image, safe: tuple[int, int, int, int]) -> list[Image.Image]:
    """Centred 21:9 and 3:2 crops of a universal asset, the safe box outlined (previews only)."""
    out = []
    W, H = im.size
    for label, (cw, ch) in (("21x9", (W, round(W * 9 / 21))), ("3x2", (round(H * 3 / 2), H))):
        left, top = (W - cw) // 2, (H - ch) // 2
        c = outline(im.crop((left, top, left + cw, top + ch)), safe, left, top)
        c.save(OUT / f"{name}-crop-{label}.png", optimize=True)
        out.append(c)
    return out


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    rows = []
    for direction, make in (("hero", hero), ("triptych", triptych)):
        row = []
        for fmt, (size, safe) in FORMATS.items():
            im = make(size, safe)
            assert im.size == size and im.mode == "RGB"
            path = OUT / f"{direction}-{fmt}.png"
            im.save(path, optimize=True)
            print(f"{path}: {im.width}x{im.height} {im.mode}, {path.stat().st_size / 1e6:.2f} MB")
            if fmt == "universal":
                row += [im, *crops(f"{direction}-{fmt}", im, safe)]
            else:
                row.append(outline(im, safe))
        rows.append(row)
    # compare.png: one row per direction: A (full, 21:9 crop, 3:2 crop) | B (header, search), at one height.
    th, pad = 600, 40
    scaled = [[c.resize((round(c.width * th / c.height), th), Image.LANCZOS) for c in r] for r in rows]
    sw = max(sum(c.width for c in r) + pad * (len(r) + 1) for r in scaled)
    sheet = Image.new("RGB", (sw, len(scaled) * (th + pad) + pad), (90, 90, 90))
    for j, r in enumerate(scaled):
        x = pad
        for c in r:
            sheet.paste(c, (x, pad + j * (th + pad)))
            x += c.width + pad
    sheet.save(OUT / "compare.png", optimize=True)
    print(OUT / "compare.png")


if __name__ == "__main__":
    main()

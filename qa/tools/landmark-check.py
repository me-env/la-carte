#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.13"
# dependencies = ["pillow==12.0.0", "numpy==2.5.5", "scipy==1.16.3"]
# ///
"""Spec 066 QA: every landmark on a map screenshot is a named badge, clear of the dots (iOS draws them in a Canvas:
no elements to measure, so the shots are measured).

    uv run qa/tools/landmark-check.py SHOT.png --frame x0,y0,x1,y1 --scheme light|dark [--scale 3] [--json]

Finds `mapLandmark` pixels (light #8A6A2E, dark #CFAE6E, at any opacity: a pixel on the paper → ochre segment with
alpha ≥ 0.2) inside the map's `--frame` (points). Components 13–19.5 pt on both sides and ≥ 45 % filled are badges
(the 16 pt rounded square; its paper glyph makes holes); the rest, up to 16 pt tall, are letters, merged into names
(same line, ≤ 5 pt apart). Each name is paired with the nearest badge (edge to edge 1.5–8 pt: the 4 pt
`placeLabelGap`, ± glyph bearings). Per badge: its name's box, side and gap, the badge's and name's alpha (opacity),
the `secondaryInk` dot-ring pixels within 4.5 pt of its 16 pt box (1.5 pt halo + 3 pt margin: must be ~0), and the
non-paper, non-ochre, non-base (water, park, road) pixels in the name–badge gap strip (decision 6; both halos cover most of it, so a crossing line
shows as a short stub). Exit 1 on a badge with no name, a name with no badge, dot-ring pixels in the margin, ink in
a gap, or a badge and its name at different alphas. In the 40 pt edge fade a faded line can match faded ochre, so an
unpaired badge or name there is listed (`…_in_fade`), not failed: judge those on the shot. Scale: 1206 px wide → 3, else 2, or --scale.
"""
import argparse
import json
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

OCHRE = {"light": (0x8A, 0x6A, 0x2E), "dark": (0xCF, 0xAE, 0x6E)}
PAPER = {"light": (0xF9, 0xFA, 0xF5), "dark": (0x1A, 0x1A, 0x1A)}
RING = {"light": (0x9D, 0x9D, 0x9B), "dark": (0x8A, 0x8A, 0x88)}
# Base layers (water, parks, roads): not a track or a dot, allowed in a gap.
BASE = {"light": [(0xC2, 0xD6, 0xE2), (0xE3, 0xEB, 0xD9), (0xEC, 0xEC, 0xE6)],
        "dark": [(0x26, 0x38, 0x46), (0x20, 0x2A, 0x20), (0x2A, 0x2A, 0x2A)]}


def rect_gap(b, m):
    dx = max(b[0] - m[2], m[0] - b[2], 0)
    dy = max(b[1] - m[3], m[1] - b[3], 0)
    return (dx * dx + dy * dy) ** 0.5


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("png")
    ap.add_argument("--frame", required=True)
    ap.add_argument("--scheme", choices=["light", "dark"], required=True)
    ap.add_argument("--scale", type=float)
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()
    img = np.asarray(Image.open(a.png).convert("RGB")).astype(np.float64)
    s = a.scale or (3 if img.shape[1] == 1206 else 2)
    x0, y0, x1, y1 = (float(v) for v in a.frame.split(","))
    fx0, fy0, fx1, fy1 = (int(round(v * s)) for v in (x0, y0, x1, y1))
    paper, ochre, ring = (np.array(t, dtype=np.float64) for t in (PAPER[a.scheme], OCHRE[a.scheme], RING[a.scheme]))

    d = ochre - paper
    c = img - paper
    alpha = (c @ d) / (d @ d)
    resid = np.linalg.norm(c - alpha[..., None] * d, axis=-1)
    mask = (alpha >= 0.12) & (alpha <= 1.15) & (resid < 12)
    inside = np.zeros(mask.shape, bool)
    inside[fy0:fy1, fx0:fx1] = True
    mask &= inside

    lab, _ = ndimage.label(mask, structure=np.ones((3, 3)))
    badges, letters, other = [], [], 0
    for i, sl in enumerate(ndimage.find_objects(lab), start=1):
        if sl is None:
            continue
        own = lab[sl] == i
        h, w = (sl[0].stop - sl[0].start) / s, (sl[1].stop - sl[1].start) / s
        area = own.sum() / s / s
        box = [sl[1].start / s, sl[0].start / s, sl[1].stop / s, sl[0].stop / s]
        if 13 <= w <= 19.5 and 13 <= h <= 19.5 and area / (w * h) >= 0.45 and np.median(alpha[sl][own]) >= 0.2:
            badges.append({"box": box, "alpha": float(np.median(alpha[sl][own]))})
        elif h <= 16 and w <= 40 and area >= 0.3:
            letters.append({"box": box, "alpha": float(np.percentile(alpha[sl][own], 90))})
        elif area >= 0.5:
            other += 1

    # Letters → names: same line (vertical overlap ≥ 40 % of the shorter), ≤ 5 pt apart; repeat until stable.
    names = [{"box": list(L["box"]), "alpha": L["alpha"], "letters": 1} for L in letters]
    merged = True
    while merged:
        merged = False
        for i in range(len(names)):
            for j in range(i + 1, len(names)):
                A, B = names[i]["box"], names[j]["box"]
                ov = min(A[3], B[3]) - max(A[1], B[1])
                if ov >= 0.4 * min(A[3] - A[1], B[3] - B[1]) and A[0] - B[2] <= 5 and B[0] - A[2] <= 5:
                    names[i] = {
                        "box": [min(A[0], B[0]), min(A[1], B[1]), max(A[2], B[2]), max(A[3], B[3])],
                        "alpha": max(names[i]["alpha"], names[j]["alpha"]),
                        "letters": names[i]["letters"] + names[j]["letters"],
                    }
                    del names[j]
                    merged = True
                    break
            if merged:
                break
    names = [nm for nm in names if nm["letters"] >= 3 and (nm["box"][2] - nm["box"][0]) >= 10 and (nm["box"][3] - nm["box"][1]) >= 5]

    def px(box):
        return tuple(max(int(round(v * s)), 0) for v in box)

    def ring_pixels(box, exclude):
        bx0, by0, bx1, by1 = px(box)
        reg = img[by0:by1, bx0:bx1]
        if reg.size == 0:
            return 0
        chroma = reg.max(-1) - reg.min(-1)
        hit = (np.abs(reg - ring).max(-1) <= 16) & (chroma <= 10)
        ex0, ey0, ex1, ey1 = px(exclude)  # the paired name's box (its letters' edges can be grey-ish)
        hit[max(ey0 - by0, 0):max(ey1 - by0, 0), max(ex0 - bx0, 0):max(ex1 - bx0, 0)] = False
        return int(hit.sum())

    def in_fade(box):
        """Any part in the 40 pt edge fade: there a faded line matches faded ochre, so it is reported, not failed."""
        return box[0] < x0 + 40 or box[2] > x1 - 40 or box[1] < y0 + 40 or box[3] > y1 - 40

    used, out, bad = set(), [], []
    for b in badges:
        m = b["box"]
        cx, cy = (m[0] + m[2]) / 2, (m[1] + m[3]) / 2
        box16 = [cx - 8, cy - 8, cx + 8, cy + 8]
        best, bg = None, 99.0
        for j, nm in enumerate(names):
            g = rect_gap(nm["box"], box16)
            if j not in used and g < bg:
                best, bg = j, g
        rec = {"badge_centre": [round(cx, 1), round(cy, 1)], "badge_alpha": round(b["alpha"], 3)}
        name_box = [0, 0, 0, 0]
        if best is not None and 1.5 <= bg <= 8:
            used.add(best)
            nm = names[best]
            L = name_box = nm["box"]
            rec.update(name_box=[round(v, 1) for v in L], name_alpha=round(nm["alpha"], 3), gap_pt=round(bg, 2))
            if L[0] >= box16[2] - 0.5 and L[1] < box16[3] and L[3] > box16[1]:
                side, strip = "right", [box16[2], box16[1], L[0], box16[3]]
            elif L[2] <= box16[0] + 0.5 and L[1] < box16[3] and L[3] > box16[1]:
                side, strip = "left", [L[2], box16[1], box16[0], box16[3]]
            elif L[1] >= box16[3] - 0.5:
                side, strip = "below", [min(L[0], box16[0]), box16[3], max(L[2], box16[2]), L[1]]
            else:
                side, strip = "above", [min(L[0], box16[0]), L[3], max(L[2], box16[2]), box16[1]]
            rec["side"] = side
            sx0, sy0, sx1, sy1 = px(strip)
            reg = img[sy0:max(sy1, sy0 + 1), sx0:max(sx1, sx0 + 1)]
            cd = reg - paper
            al = (cd @ d) / (d @ d)
            rs = np.linalg.norm(cd - al[..., None] * d, axis=-1)
            ink = (np.abs(cd).max(-1) > 40) & ~((al >= 0.1) & (rs < 24))
            for base in BASE[a.scheme]:
                ink &= np.abs(reg - np.array(base, dtype=np.float64)).max(-1) > 14
            rec["ink_px_in_gap"] = int(ink.sum())
            if rec["ink_px_in_gap"] > 2:
                bad.append(f"ink in the name–badge gap of the badge at {rec['badge_centre']} ({rec['ink_px_in_gap']} px)")
            if abs(rec["name_alpha"] - rec["badge_alpha"]) > 0.1:
                rec["alpha_mismatch"] = True
                bad.append(f"badge at {rec['badge_centre']} alpha {rec['badge_alpha']} vs its name {rec['name_alpha']}")
        elif in_fade(box16):
            rec["unnamed_in_fade"] = f"nearest name {bg:.1f} pt (faded letters are not separable from faded lines)"
        else:
            bad.append(f"badge at {rec['badge_centre']} has no name (nearest {bg:.1f} pt)")
        outer = [box16[0] - 4.5, box16[1] - 4.5, box16[2] + 4.5, box16[3] + 4.5]
        rec["ring_px_within_4.5pt"] = ring_pixels(outer, name_box)
        if rec["ring_px_within_4.5pt"] > 3:
            bad.append(f"dot-ring pixels within 3 pt of the halo of the badge at {rec['badge_centre']} "
                       f"({rec['ring_px_within_4.5pt']} px)")
        out.append(rec)
    for j, nm in enumerate(names):
        if j in used:
            continue
        L = [round(v, 1) for v in nm["box"]]
        if in_fade(L):
            out.append({"name_without_badge_in_fade": L, "alpha": round(nm["alpha"], 3)})
        else:
            bad.append(f"name with no badge at {L}")
    result = {"png": a.png, "badges": len(badges), "names": len(names), "other_ochre_components": other,
              "landmarks": out, "problems": bad}
    if a.json:
        print(json.dumps(result, indent=1))
    else:
        print(f"{a.png}: {len(badges)} badges, {len(names)} names, {other} other ochre components")
        for r in out:
            print("  ", r)
        for p in bad:
            print("  PROBLEM:", p)
        print("  OK" if not bad else f"  {len(bad)} problem(s)")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())

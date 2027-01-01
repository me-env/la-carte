#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.13"
# dependencies = ["pillow==12.0.0", "numpy==2.5.5"]
# ///
"""Spec 065 QA: did everything on a map move rigidly between two screenshots (a pan), or did something jump?

    uv run qa/tools/rigid-shift.py A.png B.png --frame x0,y0,x1,y1 [--shift dx,dy] [--search 3] [--inset 40]
                                   [--tol 60] [--cell 6] [--min 12]

A and B: full-screen shots of the same map before / after a pan. `--frame`: the map's frame in points (the same in
both). `--shift`: the pan in points (B = A moved by it), e.g. the target's measured delta; refined by a pixel search
of ±`--search` px around it (or found from scratch over ±200 pt when omitted: coarse, then fine). Compared: the part of
the frame inside both the A frame shifted and the B frame, less `--inset` points from each frame edge (the 40 pt fade is
fixed on screen, so it differs by design). A pixel differs when any channel differs by more than `--tol`. Differences
are grouped on a `--cell`-point grid; groups with at least `--min` differing pixels are reported as blobs (point bbox in
B), i.e. a label that appeared, vanished or moved other than with the map. Exit 1 when any blob is reported.
Scale: 1206 px wide → 3, 804 → 2, 780 → 2 (web 390 @2x), 2560 → 2 (web 1280 @2x), else --scale.
"""
import argparse
import sys

import numpy as np
from PIL import Image


def load(path: str) -> np.ndarray:
    return np.asarray(Image.open(path).convert("RGB")).astype(np.int16)


def window(a, b, frame, sx, sy, inset):
    """Slices of A and B over the overlap of frame-shifted-by-(sx, sy) and frame, less the inset, in pixels."""
    x0, y0, x1, y1 = frame
    bx0, by0, bx1, by1 = x0 + inset, y0 + inset, x1 - inset, y1 - inset  # B's fade-free area
    ox0, oy0 = max(bx0, bx0 + sx), max(by0, by0 + sy)
    ox1, oy1 = min(bx1, bx1 + sx), min(by1, by1 + sy)
    if ox1 - ox0 < 10 or oy1 - oy0 < 10:
        return None
    wb = b[oy0:oy1, ox0:ox1]
    wa = a[oy0 - sy:oy1 - sy, ox0 - sx:ox1 - sx]
    return wa, wb, (ox0, oy0)


def score(a, b, frame, sx, sy, inset, step=1) -> float:
    w = window(a, b, frame, sx, sy, inset)
    if w is None:
        return float("inf")
    return float(np.abs(w[0][::step, ::step] - w[1][::step, ::step]).max(axis=2).mean())


def search(a, b, frame, gx, gy, r, inset):
    """Coarse (every 4th px, stride 4 on the grid) then fine (±4 around the coarse best) shift search."""
    if r > 4:
        _, gx, gy = min((score(a, b, frame, gx + x, gy + y, inset, 4), gx + x, gy + y)
                        for x in range(-r, r + 1, 4) for y in range(-r, r + 1, 4))
        r = 4
    return min((score(a, b, frame, gx + x, gy + y, inset, 2), gx + x, gy + y)
               for x in range(-r, r + 1) for y in range(-r, r + 1))


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("a")
    p.add_argument("b")
    p.add_argument("--frame", required=True)
    p.add_argument("--shift")
    p.add_argument("--search", type=int, default=3)
    p.add_argument("--inset", type=float, default=40)
    p.add_argument("--tol", type=int, default=60)
    p.add_argument("--cell", type=float, default=6)
    p.add_argument("--min", type=int, default=12)
    p.add_argument("--scale", type=float)
    args = p.parse_args()
    a, b = load(args.a), load(args.b)
    scale = args.scale or {1206: 3, 804: 2, 780: 2, 2560: 2, 2880: 2}.get(a.shape[1])
    if not scale:
        sys.exit(f"unknown width {a.shape[1]}: pass --scale")
    frame = [round(float(v) * scale) for v in args.frame.split(",")]
    inset = round(args.inset * scale)
    if args.shift:
        gx, gy = (round(float(v) * scale) for v in args.shift.split(","))
        r = args.search
    else:
        _, gx, gy = min((score(a, b, frame, x, y, inset, 8), x, y) for x in range(-600, 601, 8) for y in range(-600, 601, 8))
        r = 8
    _, sx, sy = search(a, b, frame, gx, gy, r, inset)
    wa, wb, (ox, oy) = window(a, b, frame, sx, sy, inset)
    diff = np.abs(wa - wb).max(axis=2) > args.tol
    cell = max(1, round(args.cell * scale))
    h, w = diff.shape
    gh, gw = (h + cell - 1) // cell, (w + cell - 1) // cell
    pad = np.zeros((gh * cell, gw * cell), bool)
    pad[:h, :w] = diff
    counts = pad.reshape(gh, cell, gw, cell).sum(axis=(1, 3))
    hot = counts > 0
    seen = np.zeros_like(hot)
    blobs = []
    for i in range(gh):
        for j in range(gw):
            if not hot[i, j] or seen[i, j]:
                continue
            stack, cells = [(i, j)], []
            seen[i, j] = True
            while stack:
                ci, cj = stack.pop()
                cells.append((ci, cj))
                for di in (-1, 0, 1):
                    for dj in (-1, 0, 1):
                        ni, nj = ci + di, cj + dj
                        if 0 <= ni < gh and 0 <= nj < gw and hot[ni, nj] and not seen[ni, nj]:
                            seen[ni, nj] = True
                            stack.append((ni, nj))
            n = int(sum(counts[c] for c in cells))
            if n >= args.min:
                ii, jj = [c[0] for c in cells], [c[1] for c in cells]
                box = [(ox + min(jj) * cell) / scale, (oy + min(ii) * cell) / scale,
                       (ox + (max(jj) + 1) * cell) / scale, (oy + (max(ii) + 1) * cell) / scale]
                blobs.append((n, [round(v, 1) for v in box]))
    area = (wb.shape[1] / scale, wb.shape[0] / scale)
    print(f"shift {sx / scale:+.2f},{sy / scale:+.2f} pt (px {sx},{sy}); compared {area[0]:.0f}x{area[1]:.0f} pt at "
          f"({ox / scale:.0f},{oy / scale:.0f}); differing px {int(diff.sum())} of {diff.size} "
          f"({100 * diff.mean():.3f} %); blobs ≥{args.min} px: {len(blobs)}")
    for n, box in sorted(blobs, reverse=True):
        print(f"  blob {n} px at {box}")
    return 1 if blobs else 0


if __name__ == "__main__":
    sys.exit(main())

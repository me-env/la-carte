# /// script
# requires-python = ">=3.13"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""App Store media (docs/marketing/app-store-media.md) and the listing's length check.

    uv run marketing/build-app-store.py [shots_dir] [out_dir]   # screenshots + App Preview
    uv run marketing/build-app-store.py --check-listing         # field lengths of docs/marketing/app-store-listing.md

Inputs (MarketingUITests on the iPhone 17 Pro Max simulator, light):
- <shots_dir>/appstore/         testMarketing_5_appStore stills (store-N-<what>-light.png, 1320 x 2868)
- <shots_dir>/appstore-motion/  the --record run of testMotion_1…4 (recordings + clip-<name>-start/end shots)
shots_dir defaults to qa/screenshots; out_dir to marketing/app-store.

Outputs: <out_dir>/iphone-6.9-N-<what>.png (1320 x 2868, RGB, no alpha, status bar painted over) and
<out_dir>/app-preview-6.9.mp4 (886 x 1920, 30 fps, H.264 High, silent stereo AAC 256 kbps 48 kHz, 15–30 s).
"""

import importlib.util
import re
import subprocess
import sys
from pathlib import Path

import imageio_ffmpeg
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("build_demo", ROOT / "marketing/build-demo.py")
demo = importlib.util.module_from_spec(_spec)
sys_argv, sys.argv = sys.argv, sys.argv[:1]  # build-demo reads sys.argv at import
_spec.loader.exec_module(demo)  # reuse its clip cutting (recording_frames, still_run, seam, ease)
sys.argv = sys_argv

ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
SHOTS = Path(ARGS[0]) if ARGS else ROOT / "qa/screenshots"
OUT = Path(ARGS[1]) if len(ARGS) > 1 else ROOT / "marketing/app-store"

SCREEN = (1320, 2868)  # 6.9" iPhone portrait
BAR = 165  # px @3x: the status bar band, painted over (no simctl status-bar override)
# Screenshot order on the product page: (test still, file name). The first three show in search results.
STILLS = [("store-1-reveal", "1-study"), ("store-2-person", "2-person"), ("store-4-deck", "3-deck"),
          ("store-5-widget", "4-widget"), ("store-3-menu", "5-menu"), ("store-7-signin", "6-sign-in")]

PREVIEW = (886, 1920)  # App Preview, 6.9" iPhone portrait
PRE_H = round(SCREEN[1] * PREVIEW[0] / SCREEN[0])  # 1925: the screen scaled to 886 wide, then cropped to 1920
FPS = demo.MOTION_FPS  # 30
END_HOLD = 3.0  # s on the sign-in screen (discloses that an account is needed)
POSTER = 1.0  # s: the poster frame time (the first card, at rest)


def painted(im: Image.Image, bar: int) -> Image.Image:
    """Status bar (real simulator clock) painted in the colour just below it."""
    im = im.convert("RGB")
    ImageDraw.Draw(im).rectangle([0, 0, im.width, bar], fill=im.getpixel((8, bar + 4)))
    return im


def screenshots() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for src, name in STILLS:
        im = painted(Image.open(SHOTS / "appstore" / f"{src}-light.png"), BAR)
        if im.size != SCREEN:  # an iPhone 17 Pro run (1206 x 2622, same aspect within 0.1%): scaled up
            assert abs(im.width / im.height - SCREEN[0] / SCREEN[1]) < 0.002, f"{src}: {im.size} is not a 6.3/6.9 screen"
            print(f"{src}: {im.width}x{im.height} scaled to {SCREEN[0]}x{SCREEN[1]} (not a Pro Max run)")
            im = im.resize(SCREEN, Image.LANCZOS)
        path = OUT / f"iphone-6.9-{name}.png"
        im.save(path, optimize=True)
        print(f"{path.relative_to(ROOT)}: {SCREEN[0]}x{SCREEN[1]}, {path.stat().st_size / 1e6:.2f} MB")


def fit(im: Image.Image) -> Image.Image:
    """A full screen (any recording or still size) at 886 x 1920, status bar painted over."""
    bar = round(BAR * PRE_H / 2622) + 2  # 165 px of 2622 (iPhone 17 Pro): a little more than on a Pro Max
    im = painted(im.convert("RGB").resize((PREVIEW[0], PRE_H), Image.LANCZOS), bar)
    top = (PRE_H - PREVIEW[1]) // 2
    return im.crop((0, top, PREVIEW[0], top + PREVIEW[1]))


def cut(name: str, test: str) -> list[Image.Image]:
    """Same cut as the README clip (build-demo.clips_webp), full screen."""
    shots = SHOTS / "appstore-motion"
    frames = demo.recording_frames(shots / "recordings" / f"{test}.mp4")
    load = lambda what: Image.open(shots / f"clip-{name}-{what}.png").convert("RGB").resize(
        (demo.CLIP_W, demo.CLIP_H), Image.LANCZOS)
    s0, s1 = demo.still_run(frames, load("start"))
    e0, e1 = demo.still_run(frames, load("end"), after=s1)
    start = max(s0, s1 - round(demo.LEAD_IN * FPS))
    end = min(e1, e0 + round(demo.TAIL.get(name, 1.8) * FPS))
    return [fit(f) for f in frames[start:end + 1]]


def preview() -> None:
    # Cut at preview size: build-demo's helpers read its module-level clip size.
    demo.CLIP_W, demo.CLIP_H = PREVIEW[0], PRE_H
    cuts = [cut(name, test) for name, test in demo.CLIPS]  # reveal, tap, drag, finish
    cuts.append([fit(Image.open(SHOTS / "appstore" / "store-7-signin-light.png"))] * round(END_HOLD * FPS))
    blank = Image.new("RGB", PREVIEW, demo.BG["light"])
    frames: list[Image.Image] = []
    for i, c in enumerate(cuts):
        frames += c
        if i + 1 < len(cuts):
            frames += demo.seam(c[-1], cuts[i + 1][0], blank)
    seconds = len(frames) / FPS
    assert 15 <= seconds <= 30, f"preview is {seconds:.1f} s, App Store wants 15–30 s"
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / "app-preview-6.9.mp4"
    w, h = PREVIEW
    cmd = [imageio_ffmpeg.get_ffmpeg_exe(), "-y", "-loglevel", "error",
           "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{w}x{h}", "-r", str(FPS), "-i", "-",
           "-f", "lavfi", "-i", "anullsrc=channel_layout=stereo:sample_rate=48000",
           "-map", "0:v", "-map", "1:a", "-shortest",
           "-c:v", "libx264", "-profile:v", "high", "-level", "4.0", "-pix_fmt", "yuv420p", "-r", str(FPS),
           "-b:v", "10M", "-maxrate", "12M", "-bufsize", "24M",
           "-c:a", "aac", "-b:a", "256k", "-ar", "48000", "-ac", "2", "-movflags", "+faststart", str(path)]
    subprocess.run(cmd, input=b"".join(f.tobytes() for f in frames), check=True)
    poster = OUT / "app-preview-6.9-poster.png"
    frames[round(POSTER * FPS)].save(poster, optimize=True)
    print(f"{path.relative_to(ROOT)}: {w}x{h}, {seconds:.1f} s, {path.stat().st_size / 1e6:.1f} MB; "
          f"poster frame {POSTER:.2f} s")


def check_listing() -> None:
    """Lengths of the fenced fields in the listing against App Store Connect's limits."""
    text = (ROOT / "docs/marketing/app-store-listing.md").read_text()
    limits = {"Subtitle": 30, "Promotional text": 170, "Description": 4000, "Keywords": 100,
              "Notes": 4000, "Beta App Description": 4000, "What to Test": 4000}
    ok = True
    for heading, limit in limits.items():
        m = re.search(rf"^#+ {re.escape(heading)}\b.*?\n```\n(.*?)\n```", text, re.S | re.M)
        value = m.group(1)
        n = len(value.encode()) if heading == "Notes" else len(value)  # review notes are limited in bytes
        ok &= n <= limit
        print(f"{'OK ' if n <= limit else 'TOO LONG'} {heading}: {n}/{limit}")
        if heading == "Keywords":
            assert ", " not in value and " " not in value, "keywords: no spaces"
            name_words = {"alfred", "la", "carte", "flashcards", "your", "ai", "agents", "fill"}
            dup = name_words & set(value.lower().split(","))
            assert not dup, f"keywords repeat the name or subtitle: {dup}"
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    if "--check-listing" in sys.argv:
        check_listing()
    screenshots()
    if (SHOTS / "appstore-motion").is_dir():
        preview()
    else:
        print(f"preview skipped: no {SHOTS / 'appstore-motion'}")

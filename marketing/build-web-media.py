# /// script
# requires-python = ">=3.13"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Media for the web landing page (spec 030h) → api/src/la_carte_api/site/media/.

Inputs (from the MarketingUITests runs documented in docs/marketing/app-demo.md):
- qa/screenshots/marketing/            stills (readme-1-front, readme-2-reveal, widget-small-nine; light + dark)
- qa/screenshots/marketing-motion/     the --record run (testMotion_* recordings + clip-<name>-start/end shots)

Outputs: WebP stills (2x), one H.264 MP4 demo (no audio, faststart) and its WebP poster. Screens are plain
rectangles with the status bar painted over: the page's CSS rounds them (no device frame, no transparency, so the
same file works on a light or a dark page). Run: [LA_CARTE_MARKETING_SHOTS=<checkout>/qa/screenshots] uv run marketing/build-web-media.py
"""

import importlib.util
import os
import subprocess
from pathlib import Path

import imageio_ffmpeg
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("build_demo", ROOT / "marketing/build-demo.py")
demo = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(demo)  # reuse its clip cutting (recording_frames, still_run, seam); its main doesn't run

OUT = ROOT / "api/src/la_carte_api/site/media"
SHOTS = Path(os.environ.get("LA_CARTE_MARKETING_SHOTS", ROOT / "qa/screenshots"))  # not in git: a worktree points
STILLS, MOTION = SHOTS / "marketing", SHOTS / "marketing-motion"                    # it at the main checkout's
W, H = demo.CLIP_W, demo.CLIP_H  # 600 x 1304: 2x of a 300 px wide phone
VIDEO_ORDER = ["reveal", "tap", "drag", "finish"]


def painted(im: Image.Image) -> Image.Image:
    """Status bar (real simulator clock) painted in the colour just below it."""
    im = im.convert("RGB")
    bar = round(demo.STATUS_BAR * im.height / 2622)
    ImageDraw.Draw(im).rectangle([0, 0, im.width, bar], fill=im.getpixel((4, bar + 3)))
    return im


def save(im: Image.Image, name: str, quality: int = 86) -> None:
    path = OUT / name
    im.save(path, quality=quality, method=6)
    print(f"{name}: {im.width}x{im.height}, {path.stat().st_size / 1000:.0f} kB")


def stills() -> None:
    for src, dst in [("readme-1-front", "study"), ("readme-2-reveal", "reveal")]:
        for scheme in ("light", "dark"):
            im = painted(Image.open(STILLS / f"{src}-{scheme}.png")).resize((W, H), Image.LANCZOS)
            save(im, f"{dst}-{scheme}.webp")
    for scheme in ("light", "dark"):  # small widget, 170 pt @3x; corners are its own surface, CSS rounds them
        save(Image.open(STILLS / f"widget-small-nine-{scheme}.png").convert("RGB"), f"widget-{scheme}.webp")


def cut(name: str, test: str) -> list[Image.Image]:
    """Same cut as the README clip (build-demo.clips_webp), without the rounded frame."""
    frames = demo.recording_frames(MOTION / "recordings" / f"{test}.mp4")
    load = lambda what: Image.open(MOTION / f"clip-{name}-{what}.png").convert("RGB").resize((W, H), Image.LANCZOS)
    s0, s1 = demo.still_run(frames, load("start"))
    e0, e1 = demo.still_run(frames, load("end"), after=s1)
    start = max(s0, s1 - round(demo.LEAD_IN * demo.MOTION_FPS))
    end = min(e1, e0 + round(demo.TAIL.get(name, 1.8) * demo.MOTION_FPS))
    return [painted(f) for f in frames[start:end + 1]]


def video() -> None:
    """app-demo.mp4: reveal → tap → drag → finish, joined (and looped) through the bare background."""
    tests = dict(demo.CLIPS)
    cuts = [cut(name, tests[name]) for name in VIDEO_ORDER]
    blank = Image.new("RGB", (W, H), demo.BG["light"])
    frames: list[Image.Image] = []
    for i, c in enumerate(cuts):
        frames += c + demo.seam(c[-1], cuts[(i + 1) % len(cuts)][0], blank)
    save(frames[0], "app-demo-poster.webp", quality=80)
    path = OUT / "app-demo.mp4"
    cmd = [imageio_ffmpeg.get_ffmpeg_exe(), "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
           "-s", f"{W}x{H}", "-r", str(demo.MOTION_FPS), "-i", "-", "-an", "-c:v", "libx264", "-preset", "veryslow",
           "-crf", "20", "-tune", "animation", "-pix_fmt", "yuv420p", "-profile:v", "high", "-movflags", "+faststart",
           str(path)]
    subprocess.run(cmd, input=b"".join(f.tobytes() for f in frames), check=True)
    print(f"app-demo.mp4: {W}x{H}, {len(frames) / demo.MOTION_FPS:.1f} s, {path.stat().st_size / 1000:.0f} kB")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    stills()
    video()

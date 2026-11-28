# /// script
# requires-python = ">=3.13"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Media for the web landing page (spec 030h) → api/src/la_carte_api/site/media/.

Inputs (from the MarketingUITests runs documented in docs/marketing/app-demo.md):
- qa/screenshots/marketing/            stills (readme-3-person, widget-small-nine; light + dark)
- qa/screenshots/marketing-motion/     the light --record run (testMotion_* recordings + clip-<name>-start/end shots)
- qa/screenshots/marketing-motion-dark/ the same in dark (testMotionDark_*)

Outputs: WebP stills (2x), the H.264 MP4 demo (no audio, faststart) and its WebP poster, light (app-demo*) and dark
(app-demo-dark*); a scheme whose run folder is missing is skipped. Screens are plain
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
STILLS = SHOTS / "marketing"                                                        # it at the main checkout's
MOTION = {"light": SHOTS / "marketing-motion", "dark": SHOTS / "marketing-motion-dark"}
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
    for src, dst in [("readme-3-person", "person")]:
        for scheme in ("light", "dark"):
            im = painted(Image.open(STILLS / f"{src}-{scheme}.png")).resize((W, H), Image.LANCZOS)
            save(im, f"{dst}-{scheme}.webp")
    for scheme in ("light", "dark"):  # small widget, 170 pt @3x; corners are its own surface, CSS rounds them
        save(Image.open(STILLS / f"widget-small-nine-{scheme}.png").convert("RGB"), f"widget-{scheme}.webp")


def cut(shots: Path, name: str, test: str) -> list[Image.Image]:
    """Same cut as the README clip (build-demo.clips_webp), without the rounded frame."""
    frames = demo.recording_frames(shots / "recordings" / f"{test}.mp4")
    load = lambda what: Image.open(shots / f"clip-{name}-{what}.png").convert("RGB").resize((W, H), Image.LANCZOS)
    s0, s1 = demo.still_run(frames, load("start"))
    e0, e1 = demo.still_run(frames, load("end"), after=s1)
    start = max(s0, s1 - round(demo.LEAD_IN * demo.MOTION_FPS))
    end = min(e1, e0 + round(demo.TAIL.get(name, 1.8) * demo.MOTION_FPS))
    return [painted(f) for f in frames[start:end + 1]]


def video(scheme: str) -> None:
    """app-demo[-dark].mp4: reveal → tap → drag → finish, joined (and looped) through the bare background."""
    shots, stem = MOTION[scheme], "app-demo" if scheme == "light" else "app-demo-dark"
    if not shots.is_dir():
        print(f"{stem}: skipped, no {shots}")
        return
    tests = {name: test if scheme == "light" else test.replace("testMotion_", "testMotionDark_") for name, test in demo.CLIPS}
    cuts = [cut(shots, name, tests[name]) for name in VIDEO_ORDER]
    blank = Image.new("RGB", (W, H), demo.BG[scheme])
    frames: list[Image.Image] = []
    for i, c in enumerate(cuts):
        frames += c + demo.seam(c[-1], cuts[(i + 1) % len(cuts)][0], blank)
    save(frames[0], f"{stem}-poster.webp", quality=80)
    path = OUT / f"{stem}.mp4"
    cmd = [imageio_ffmpeg.get_ffmpeg_exe(), "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
           "-s", f"{W}x{H}", "-r", str(demo.MOTION_FPS), "-i", "-", "-an", "-c:v", "libx264", "-preset", "veryslow",
           "-crf", "20", "-tune", "animation", "-pix_fmt", "yuv420p", "-profile:v", "high", "-movflags", "+faststart",
           str(path)]
    subprocess.run(cmd, input=b"".join(f.tobytes() for f in frames), check=True)
    print(f"{stem}.mp4: {W}x{H}, {len(frames) / demo.MOTION_FPS:.1f} s, {path.stat().st_size / 1000:.0f} kB")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    stills()
    for scheme in ("light", "dark"):
        video(scheme)

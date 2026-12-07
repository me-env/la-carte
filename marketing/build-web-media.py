# /// script
# requires-python = ">=3.13"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""Media for the web landing page (spec 030h) → api/src/la_carte_api/site/media/, cut from the App Store set.

    uv run marketing/build-web-media.py <app_store_out_dir>

Input: the out_dir of `marketing/build-app-store.py` (docs/marketing/app-store-media.md, dark, 6.9"):
- app-preview-6.9.mp4          the 15 s App Preview → the demo video, without its sign-in tail
- iphone-6.9-2-person.png      Hermann Ebbinghaus revealed → person still
- iphone-6.9-3-metro.png       Châtelet on line 1, the station a "?" → metro still

Outputs (600 x 1304, 2x of a 300 px wide phone): the H.264 MP4 demo (no audio, faststart) and its WebP poster, the
WebP stills. The App Store set is dark only, so each light-named file (app-demo*, *-light) is a copy of its dark
twin: the page shows the dark screen in both schemes. Screens are plain rectangles (status bar already painted over):
the page's CSS rounds them at 12% of the width. widget-{light,dark}.webp are not in the App Store set: kept as they are.
"""

import importlib.util
import shutil
import subprocess
import sys
from pathlib import Path

import imageio_ffmpeg
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("build_demo", ROOT / "marketing/build-demo.py")
demo = importlib.util.module_from_spec(_spec)
sys_argv, sys.argv = sys.argv, sys.argv[:1]  # build-demo reads sys.argv at import
_spec.loader.exec_module(demo)  # reuse its frame reading, matching and loop seam; its main doesn't run
sys.argv = sys_argv

if len(sys.argv) != 2:
    sys.exit(__doc__)
SET = Path(sys.argv[1])
OUT = ROOT / "api/src/la_carte_api/site/media"
W, H = demo.CLIP_W, demo.CLIP_H  # 600 x 1304
FPS = demo.MOTION_FPS  # 30
BG = demo.BG["dark"]
PREVIEW_DONE, DONE_HOLD = 1.3, 2.5  # s: "All caught up" rests 1.3 s in the preview, 2.5 s here before the loop
# build-app-store.py framed each screenshot: the screen 2398 px tall, its top at y 390, centred, 12% corners.
SCREEN_TOP, SCREEN_H = 390, 2868 - 390 - 80
STILLS = [("iphone-6.9-2-person.png", "person"), ("iphone-6.9-3-metro.png", "metro")]


def save(im: Image.Image, name: str, quality: int = 86) -> Path:
    path = OUT / name
    im.save(path, quality=quality, method=6)
    print(f"{name}: {im.width}x{im.height}, {path.stat().st_size / 1000:.0f} kB")
    return path


def twin(path: Path, name: str) -> None:
    """The light-named copy of a dark file (the App Store set has no light scheme)."""
    shutil.copyfile(path, OUT / name)
    print(f"{name}: copy of {path.name}")


def unframed(path: Path) -> Image.Image:
    """The screen inside an App Store screenshot, its rounded corners filled with the screen's own background."""
    im = Image.open(path).convert("RGB")
    sw = round(im.width * SCREEN_H / im.height)
    x = (im.width - sw) // 2
    screen = im.crop((x, SCREEN_TOP, x + sw, SCREEN_TOP + SCREEN_H))
    inside = Image.new("L", screen.size, 0)  # an inset rounded mask: the corners and the edge ring get filled
    ImageDraw.Draw(inside).rounded_rectangle([3, 3, sw - 4, SCREEN_H - 4], round(sw * 0.12), fill=255)
    out = Image.new("RGB", screen.size, screen.getpixel((sw // 2, 8)))
    out.paste(screen, (0, 0), inside)
    return out.resize((W, H), Image.LANCZOS)


def stills() -> None:
    for src, name in STILLS:
        twin(save(unframed(SET / src), f"{name}-dark.webp"), f"{name}-light.webp")


def video() -> None:
    """The App Preview up to the end of its "All caught up" rest, held, then looped to petrichor through the bare
    background (the preview's sign-in tail is for Apple's login disclosure, not for the page)."""
    frames = demo.recording_frames(SET / "app-preview-6.9.mp4")  # resampled to 600 x 1304
    sign_in, _ = demo.still_run(frames, frames[-1])
    done = sign_in - 2 * round(demo.SEAM * FPS)  # build-app-store's seam into the sign-in screen
    assert demo.matches(frames[done], frames[done - FPS]), "no 1 s 'All caught up' rest before the sign-in fade"
    cut = frames[:done + 1] + [frames[done]] * round((DONE_HOLD - PREVIEW_DONE) * FPS)
    frames = cut + demo.seam(cut[-1], cut[0], Image.new("RGB", (W, H), BG))
    twin(save(frames[0], "app-demo-dark-poster.webp", quality=80), "app-demo-poster.webp")
    path = OUT / "app-demo-dark.mp4"
    cmd = [imageio_ffmpeg.get_ffmpeg_exe(), "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
           "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-", "-an", "-c:v", "libx264", "-preset", "veryslow",
           "-crf", "20", "-tune", "animation", "-pix_fmt", "yuv420p", "-profile:v", "high", "-movflags", "+faststart",
           str(path)]
    subprocess.run(cmd, input=b"".join(f.tobytes() for f in frames), check=True)
    print(f"{path.name}: {W}x{H}, {len(frames) / FPS:.1f} s, {path.stat().st_size / 1000:.0f} kB")
    twin(path, "app-demo.mp4")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    stills()
    video()

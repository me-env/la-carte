# /// script
# requires-python = ">=3.13"
# dependencies = ["pillow", "imageio-ffmpeg"]
# ///
"""App Store media (docs/marketing/app-store-media.md) and the listing's length check.

    uv run marketing/build-app-store.py [shots_dir] [out_dir]   # screenshots + App Preview
    uv run marketing/build-app-store.py --check-listing         # field lengths of docs/marketing/app-store-listing.md

Inputs (MarketingUITests, dark; iPhone 17 Pro Max gives 1320 x 2868, an iPhone 17 / 17 Pro run is scaled up):
- testMarketing_5_appStore stills (store-N-<what>-dark.png) and the --record run of testAppStorePreview (its
  recordings/testAppStorePreview.mp4 + hold-<name>.png), either in two local runs, <shots_dir>/appstore/ and
  <shots_dir>/appstore-preview/, or both in one run folder (CI: the `screenshots-selected` artifact's ci-selected/).
shots_dir defaults to qa/screenshots; out_dir to marketing/app-store (git-ignored: keep the PNGs out of git).

Outputs (the contract with ci/asc-sync: docs/marketing/app-store-media.md -> "Output contract"):
<out_dir>/iphone-6.9-N-<what>.png (1320 x 2868, RGB, no alpha), N = upload order: the screen, status bar painted
over, rounded with a hairline edge on the dark `background` (light set: plus a soft shadow), a one-line caption above
(one word in the accent pink); <out_dir>/app-preview-6.9.mp4 (886 x 1920, 30 fps, H.264 High, silent stereo AAC 256 kbps 48 kHz,
exactly 15.0 s) + app-preview-6.9-poster.png; <out_dir>/manifest.json (what to upload, in order).
"""

import importlib.util
import json
import re
import subprocess
import sys
from pathlib import Path

import imageio_ffmpeg
from PIL import Image, ImageDraw, ImageFilter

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
# The App Store set is dark (user, 2026-12-18; light 2026-12-17 only): the app in dark mode on the dark `background`.
# MarketingUITests' App Store tests shoot the same appearance (`appStoreLook`): switch both together.
SCHEME = "dark"
FRAME = {  # per scheme: hairline colour, its width (px), accent pink, the phone's shadow (black alpha, blur of width)
    # dark: a brighter, wider edge, visible at search-result size; no shadow (it would not show on the dark ground)
    "dark": {"edge_color": (74, 74, 74), "edge": 5, "pink": (237, 110, 140), "shadow": None},  # pink #ED6E8C
    # light: the app's ground is the frame's ground (#F9FAF5), the edge draws the screen; brand kit shadow
    "light": {"edge_color": (226, 226, 221), "edge": 3, "pink": (184, 50, 90), "shadow": (0.06, 0.08)},  # #B8325A
}[SCHEME]
EDGE_COLOR, EDGE, PINK, SHADOW = FRAME["edge_color"], FRAME["edge"], FRAME["pink"], FRAME["shadow"]
HOME = 2815  # px @3x: from here down, the home indicator band, painted over (it shows on some screens only)
DECK_END = 2492  # px @3x: the gap above the deck's "Capital of Australia?" row, cut by the home band: ends on Jupiter
# Settings ends under the Ask AI footer: Privacy Policy / Delete Account (off-message) painted out. Its y depends on the
# device, runtime and the test's centring drag (CI landed elsewhere than a local run), so it is found in the still
# (`ask_ai_end`): the one-row Ask AI card, its footer text, then SETTINGS_GAP px into the empty band under it.
SETTINGS_CARD = (120, 200)  # px @3x: a one-row grouped card's height (Ask AI: ~155); the others are 2+ rows
SETTINGS_GAP = 35  # px @3x: the paint line's depth into the band under the Ask AI footer (it is ~75 px)
# Settings' bar shows the scrolled-away section headers blurred under it (scroll-edge effect): its rows are repainted
# in their own colour, sampled right of the title (the bar is a soft vertical gradient), except the close button and
# the title, between the sheet's edges on that row (not the grey behind its rounded top corners).
SHEET_BAR = {"rows": (238, 462), "sample_x": 1000, "button": (125, 361, 80), "title": (530, 320, 790, 405)}
DISPLAY_TYPE = "APP_IPHONE_67"  # App Store Connect's 6.9" iPhone slot (1320 x 2868)
# Screenshot order on the product page: (test still, file name, caption, the caption's pink word[, bottom paint y or
# "ask_ai_end" (found in the still)[, a sheet bar to clean (SHEET_BAR)]]). The paint lines are checked against the still (see `still`).
# The first three show in search results. Captions: one line, at most 6 words, sentence case, no period.
STILLS = [
    ("store-1-reveal", "1-study", "Remember what you learn", "Remember"),
    ("store-2-person", "2-person", "Put names to faces", "faces"),
    ("store-12-map", "3-metro-map", "Learn the metro, stop by stop", "metro"),
    ("store-13-lines-revealed", "4-lines", "Know which lines stop where", "lines"),
    ("store-14-place-right", "5-place", "Find every station on the map", "map"),
    ("store-15-reminder", "6-reminder", "Keep your streak, gently", "streak", "ask_ai_end", SHEET_BAR),
    ("store-4-deck", "7-deck", "One deck, nothing to sort", "deck", DECK_END),
    # store-3-menu ("Flag it, your AI fixes it") is out since 2026-12-17: the report submenu hides the question
]
CAPTION_SIZE = 84  # px, SF Pro medium
CAPTION_Y = 220  # px: the caption's centre line
PHONE_TOP, PHONE_BOTTOM = 390, 80  # px: the screen's top edge, margin under it

PREVIEW = (886, 1920)  # App Preview, 6.9" iPhone portrait
PRE_H = round(SCREEN[1] * PREVIEW[0] / SCREEN[0])  # 1925: the screen scaled to 886 wide, then cropped to 1920
FPS = demo.MOTION_FPS  # 30
POSTER = 0.3  # s: the poster frame time (the first card, at rest)
# The App Preview is one recorded session (testAppStorePreview), cut to exactly PREVIEW_S (App Store: 15–30 s).
# HOLDS: the rests kept, in the order of the test's hold-<name> marks (s; each prompt and answer readable at a
# glance). Every other pause (XCUITest's waits, a photo loading) is trimmed to PAUSE. The sign-in screen (Apple asks
# previews to disclose a login requirement) gets what is left, at least MIN_SIGN_IN.
PREVIEW_S = 15.0
HOLDS = [("word", 1.0), ("word-answer", 2.8), ("person", 1.0), ("person-answer", 1.4),
         ("station", 1.0), ("station-answer", 1.1), ("done", 1.0)]  # word-answer: 20 words to read (backlog 163)
LOADS = {"person"}  # rests whose card loads a photo: the cut goes from the last frame of the card before (the drag
# ring still on it) to the first with the photo at full, so the empty screen and the photo fading in never show
PAUSE = 0.2  # s
MIN_SIGN_IN = 2.5  # s


def run_dir(kind: str) -> Path:
    """<shots_dir>/<kind>/ (two local runs) or <shots_dir> itself (one CI run holding both tests)."""
    return SHOTS / kind if (SHOTS / kind).is_dir() else SHOTS


def shown(path: Path) -> Path:
    """Repo-relative when inside the repo (out_dir may be a scratch folder)."""
    return path.relative_to(ROOT) if path.is_relative_to(ROOT) else path


def painted(im: Image.Image, bar: int) -> Image.Image:
    """Status bar (real simulator clock) painted in the colour just below it."""
    im = im.convert("RGB")
    ImageDraw.Draw(im).rectangle([0, 0, im.width, bar], fill=im.getpixel((8, bar + 4)))
    return im


def clean_bar(im: Image.Image, bar: dict) -> None:
    """Repaint a sheet's bar row by row in the colour at `sample_x` (see SHEET_BAR)."""
    cx, cy, r = bar["button"]
    tx0, ty0, tx1, ty1 = bar["title"]
    px = im.load()
    for y in range(*bar["rows"]):
        fill = px[bar["sample_x"], y]
        # the sheet: pixels of the row's own colour, not the grey behind its rounded corners
        sheet = [x for x in range(im.width) if max(abs(a - b) for a, b in zip(px[x, y], fill)) <= 12]
        for x in range(sheet[0] + 3, sheet[-1] - 2):
            if (x - cx) ** 2 + (y - cy) ** 2 > r * r and not (tx0 <= x <= tx1 and ty0 <= y <= ty1):
                px[x, y] = fill


def ask_ai_end(im: Image.Image) -> int:
    """Settings' paint line: SETTINGS_GAP px into the empty band under the Ask AI footer (see SETTINGS_CARD)."""
    px = im.load()
    xs = range(60, im.width - 60, 2)

    def plain(y: int) -> bool:  # the sheet's background only, edge to edge (no card, no text)
        bg = px[30, y]
        return all(max(abs(a - b) for a, b in zip(px[x, y], bg)) <= 3 for x in xs)

    def card(y: int) -> bool:  # a grouped card's row: its fill at x 100 (left of its text), the sheet's at x 30
        return max(abs(a - b) for a, b in zip(px[100, y], px[30, y])) > 6

    top = SHEET_BAR["rows"][1]
    runs, start = [], None  # card runs (top, bottom), top-down
    for y in range(top, HOME + 1):
        if y < HOME and card(y):
            start = y if start is None else start
        elif start is not None:
            runs.append((start, y))
            start = None
    ask = [r for r in runs if SETTINGS_CARD[0] <= r[1] - r[0] <= SETTINGS_CARD[1] and r[0] > top and r[1] < HOME]
    assert len(ask) == 1, f"Settings: no single one-row (Ask AI) card in {runs}: re-measure SETTINGS_CARD"
    y = ask[0][1]
    while y < HOME and plain(y):  # the gap above the footer
        y += 1
    while y < HOME and not plain(y):  # the footer text (its lines are ~15 px apart: a short plain run is a line gap)
        y += 1
        while y < HOME and plain(y) and not all(plain(y + d) for d in range(SETTINGS_GAP + 5)):
            y += 1
    band = y
    assert band + SETTINGS_GAP + 5 < HOME, f"Settings: no empty band under the Ask AI footer (from y {band})"
    return band + SETTINGS_GAP


def still(src: str, bottom: int | str = HOME, bar: dict | None = None) -> Image.Image:
    """A test still at 1320 x 2868, status bar and the band from `bottom` down painted over."""
    im = Image.open(run_dir("appstore") / f"{src}-{SCHEME}.png").convert("RGB")
    if im.size != SCREEN:  # an iPhone 17 / 17 Pro run (1206 x 2622, same aspect within 0.1%, CI): scaled up
        assert abs(im.width / im.height - SCREEN[0] / SCREEN[1]) < 0.002, f"{src}: {im.size} is not a 6.3/6.9 screen"
        print(f"{src}: {im.width}x{im.height} scaled to {SCREEN[0]}x{SCREEN[1]} (not a Pro Max run)")
        im = im.resize(SCREEN, Image.LANCZOS)
    im = painted(im, BAR)
    if bottom == "ask_ai_end":
        bottom = ask_ai_end(im)
        print(f"{src}: paint line at y {bottom} (under the Ask AI footer)")
    if bottom != HOME:  # a layout change must fail here, not cut a row in half on the store
        row = [im.getpixel((x, bottom)) for x in range(60, im.width - 60, 4)]
        assert len(set(row)) == 1, f"{src}: the paint line y {bottom} crosses content: re-measure it"
    ImageDraw.Draw(im).rectangle([0, bottom, im.width, im.height], fill=im.getpixel((8, bottom)))
    if bar:
        clean_bar(im, bar)
    return im


def rounded(im: Image.Image, height: int) -> Image.Image:
    """The screen scaled to `height`, corners rounded at 12% of its width, inside a hairline edge (RGBA)."""
    w = round(im.width * height / im.height)
    im = im.resize((w, height), Image.LANCZOS)
    r, ss = round(w * 0.12), 4  # supersampled masks for smooth corners

    def mask(mw: int, mh: int, radius: int) -> Image.Image:
        m = Image.new("L", (mw * ss, mh * ss), 0)
        ImageDraw.Draw(m).rounded_rectangle([0, 0, mw * ss - 1, mh * ss - 1], radius * ss, fill=255)
        return m.resize((mw, mh), Image.LANCZOS)

    out = Image.new("RGBA", (w + 2 * EDGE, height + 2 * EDGE), (0, 0, 0, 0))
    out.paste(EDGE_COLOR, (0, 0), mask(w + 2 * EDGE, height + 2 * EDGE, r + EDGE))
    out.paste(im, (EDGE, EDGE), mask(w, height, r))
    return out


def shadow(size: tuple[int, int], phone: Image.Image, at: tuple[int, int]) -> Image.Image:
    """The phone's soft shadow (black SHADOW[0], blur SHADOW[1] of its width) as an RGBA layer of `size`."""
    alpha, blur = SHADOW
    layer = Image.new("L", size, 0)
    layer.paste(round(255 * alpha), at, phone.getchannel("A"))
    layer = layer.filter(ImageFilter.GaussianBlur(phone.width * blur / 2))
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    out.putalpha(layer)
    return out


def caption(draw: ImageDraw.ImageDraw, text: str, pink: str) -> None:
    """One centred line in `ink`, the word `pink` in the accent."""
    f = demo.font(CAPTION_SIZE)
    assert len(text.split()) <= 6 and pink in re.findall(r"\w+", text), f"caption: {text!r} / {pink!r}"
    x = (SCREEN[0] - draw.textlength(text, font=f)) / 2
    assert x >= 90, f"caption too wide: {text}"
    head, tail = text.split(pink, 1)
    for part, fill in ((head, demo.INK[SCHEME]), (pink, PINK), (tail, demo.INK[SCHEME])):
        draw.text((x, CAPTION_Y), part, font=f, fill=fill, anchor="lm")
        x += draw.textlength(part, font=f)


def framed(src: str, text: str, pink: str, bottom: int | str = HOME, bar: dict | None = None) -> Image.Image:
    canvas = Image.new("RGBA", SCREEN, demo.BG[SCHEME] + (255,))
    phone = rounded(still(src, bottom, bar), SCREEN[1] - PHONE_TOP - PHONE_BOTTOM)
    at = ((SCREEN[0] - phone.width) // 2, PHONE_TOP - EDGE)
    if SHADOW:
        canvas.alpha_composite(shadow(SCREEN, phone, at))
    canvas.alpha_composite(phone, at)
    canvas = canvas.convert("RGB")
    caption(ImageDraw.Draw(canvas), text, pink)
    return canvas


def screenshots() -> list[str]:
    OUT.mkdir(parents=True, exist_ok=True)
    for old in OUT.glob("iphone-6.9-*.png"):  # a renamed or dropped shot must not be uploaded again
        old.unlink()
    files = []
    for src, name, *look in STILLS:
        path = OUT / f"iphone-6.9-{name}.png"
        framed(src, *look).save(path, optimize=True)
        files.append(path.name)
        print(f"{shown(path)}: {SCREEN[0]}x{SCREEN[1]}, {path.stat().st_size / 1e6:.2f} MB")
    return files


def manifest(files: list[str], with_preview: bool) -> None:
    """<out_dir>/manifest.json: what ci/asc-sync uploads (docs/marketing/app-store-media.md -> Output contract)."""
    data = {"locale": "en-US", "screenshots": {DISPLAY_TYPE: files},
            "previews": {DISPLAY_TYPE: [{"file": "app-preview-6.9.mp4", "poster_frame": f"00:00:{POSTER:05.2f}"}]}
            if with_preview else {}}
    (OUT / "manifest.json").write_text(json.dumps(data, indent=2) + "\n")
    print(f"{shown(OUT / 'manifest.json')}: {len(files)} screenshots, preview {'yes' if with_preview else 'no'}")


def fit(im: Image.Image) -> Image.Image:
    """A full screen (any recording or still size) at 886 x 1920, status bar painted over."""
    bar = round(BAR * PRE_H / 2622) + 2  # 165 px of 2622 (iPhone 17 Pro): a little more than on a Pro Max
    im = painted(im.convert("RGB").resize((PREVIEW[0], PRE_H), Image.LANCZOS), bar)
    top = (PRE_H - PREVIEW[1]) // 2
    return im.crop((0, top, PREVIEW[0], top + PREVIEW[1]))


def is_still(a: Image.Image, b: Image.Image) -> bool:
    """No visible change between two consecutive frames (status bar ignored)."""
    small = lambda im: im.crop((0, 60, im.width, im.height)).convert("L").resize((111, 240)).tobytes()
    x, y = small(a), small(b)
    return sum(abs(p - q) > 16 for p, q in zip(x, y)) <= 2


def trimmed(frames: list[Image.Image]) -> list[Image.Image]:
    """Motion between two rests, with every still run longer than PAUSE cut to PAUSE."""
    out, run, limit = [], 0, round(PAUSE * FPS)
    for i, f in enumerate(frames):
        run = run + 1 if i and is_still(frames[i - 1], f) else 0
        if run < limit:
            out.append(f)
    return out


def ink(frame: Image.Image, still: Image.Image, against: Image.Image | None = None) -> float:
    """How much of `still`'s content (the card's middle band, above the drag ring) `frame` shows: the mean distance
    of `frame` from the background (or from `against`) over the pixels where `still` is not background, relative to
    `still`'s own. 1: all of it (0 against `still`); 0: none."""
    h = still.height
    band = lambda im: im.crop((0, round(h * 0.2), im.width, round(h * 0.54))).convert("L").resize((111, 80)).tobytes()
    s, f = band(still), band(frame)
    bg = band(Image.new("RGB", still.size, still.getpixel((8, h // 2))))
    mask = [i for i in range(len(s)) if abs(s[i] - bg[i]) > 24]
    ref = band(against) if against else bg
    return sum(abs(f[i] - ref[i]) for i in mask) / max(1, sum(abs(s[i] - bg[i]) for i in mask))


def loaded(frames: list[Image.Image], start: int, end: int, before: Image.Image, card: Image.Image) -> tuple[int, int]:
    """In the move frames[start:end] into a photo card: (first frame without the card `before`, first frame showing
    `card` at full). The cut drops the frames between. `card` is a frame of the recording's own rest, not the hold
    screenshot: a PNG and a video frame of the same screen differ slightly everywhere (encoder, colour range), enough
    to keep a photo's mean distance above the threshold on CI's runners."""
    inks = [ink(frames[i], before) for i in range(start, end)]
    gone = next((start + k for k, v in enumerate(inks) if v < 0.15), None)
    assert gone is not None, f"frames {start}-{end - 1}: the card before never leaves (min ink {min(inks):.3f})"
    inks = [ink(frames[i], card, against=card) for i in range(gone, end + 1)]
    full = next((gone + k for k, v in enumerate(inks) if v < 0.15), None)
    assert full is not None, (f"frames {gone}-{end}: the photo card never shows at full "
                              f"(min ink {min(inks):.3f} at frame {gone + inks.index(min(inks))})")
    return gone, full


def session() -> tuple[list[Image.Image], list[tuple[str, float, float]]]:
    """The recorded session cut at preview size: each HOLDS rest for its time, the motion between, pauses trimmed.
    Also returns the timeline: (rest, start s, length s)."""
    shots = run_dir("appstore-preview")
    frames = demo.recording_frames(shots / "recordings" / "testAppStorePreview.mp4")
    load = lambda name: Image.open(shots / f"hold-{name}.png").convert("RGB").resize(
        (demo.CLIP_W, demo.CLIP_H), Image.LANCZOS)
    out: list[Image.Image] = []
    timeline, after, before = [], 0, None
    for name, hold in HOLDS:
        s0, s1 = demo.still_run(frames, load(name), after=after)
        if after and name in LOADS:
            gone, full = loaded(frames, after, s0, before, frames[s1])
            out += [fit(f) for f in trimmed(frames[after:gone]) + frames[full:s0]]
        elif after:
            out += [fit(f) for f in trimmed(frames[after:s0])]
        before = frames[s0]
        n = round(hold * FPS)
        assert s1 - s0 + 1 >= n, f"hold-{name}: the recording rests {(s1 - s0 + 1) / FPS:.2f} s, under {hold} s"
        timeline.append((name, len(out) / FPS, n / FPS))
        out += [fit(f) for f in frames[s0:s0 + n]]
        after = s1 + 1
    return out, timeline


def preview() -> None:
    demo.CLIP_W, demo.CLIP_H = PREVIEW[0], PRE_H  # build-demo's helpers read its module-level clip size
    cut, timeline = session()
    blank = Image.new("RGB", PREVIEW, demo.BG[SCHEME])
    sign_in = fit(Image.open(run_dir("appstore") / f"store-7-signin-{SCHEME}.png"))
    frames = cut + demo.seam(cut[-1], sign_in, blank)
    rest = round(PREVIEW_S * FPS) - len(frames)
    assert rest >= MIN_SIGN_IN * FPS, f"sign-in would get {rest / FPS:.2f} s: shorten HOLDS"
    timeline.append(("sign-in", len(frames) / FPS, rest / FPS))
    frames += [sign_in] * rest
    seconds = len(frames) / FPS
    assert seconds == PREVIEW_S, f"preview is {seconds:.2f} s, not {PREVIEW_S}"
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / "app-preview-6.9.mp4"
    w, h = PREVIEW
    cmd = [imageio_ffmpeg.get_ffmpeg_exe(), "-y", "-loglevel", "error",
           "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{w}x{h}", "-r", str(FPS), "-i", "-",
           "-f", "lavfi", "-i", "anullsrc=channel_layout=stereo:sample_rate=48000",
           "-map", "0:v", "-map", "1:a", "-t", f"{PREVIEW_S:.3f}",
           "-c:v", "libx264", "-profile:v", "high", "-level", "4.0", "-pix_fmt", "yuv420p", "-r", str(FPS),
           "-b:v", "10M", "-maxrate", "12M", "-bufsize", "24M",
           "-c:a", "aac", "-b:a", "256k", "-ar", "48000", "-ac", "2", "-movflags", "+faststart", str(path)]
    subprocess.run(cmd, input=b"".join(f.tobytes() for f in frames), check=True)
    poster = OUT / "app-preview-6.9-poster.png"
    frames[round(POSTER * FPS)].save(poster, optimize=True)
    print(f"{shown(path)}: {w}x{h}, {seconds:.2f} s ({len(frames)} frames), {path.stat().st_size / 1e6:.1f} MB; "
          f"poster frame {POSTER:.2f} s")
    for name, start, length in timeline:
        print(f"  {start:5.2f} s  {name:<15} rest {length:.2f} s")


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
    shots = screenshots()
    recording = run_dir("appstore-preview") / "recordings" / "testAppStorePreview.mp4"
    if recording.is_file():
        preview()
    else:
        print(f"preview skipped: no {recording}")
    manifest(shots, recording.is_file())

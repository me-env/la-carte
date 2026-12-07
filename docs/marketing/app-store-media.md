# App Store screenshots and App Preview

**Status (2026-12-05): dark set, with the metro cards (spec 039).** Rendered on the iPhone 17 Pro Max simulator
(1320 × 2868 native, no scaling). The PNGs and the preview are **not tracked in git** (`marketing/app-store/` is
git-ignored): build them with "Reproduce" into the external SSD (`<ssd>/la-carte/marketing/app-store-dark/`)
or a scratch folder, and upload from there. An iPhone 17 Pro run (1206 × 2622) also works: the script scales it up
to 1320 × 2868 (same aspect, slightly softer).

Real app screens from the simulator, in **dark mode**, on demo data only:
- words, the people and the deck: the in-process stub deck of `MarketingUITests` (demo deck words, the person card
  "Hermann Ebbinghaus, Discovered the forgetting curve", and "Ada Lovelace, Mathematician, first programmer" as a row
  of the deck list and the App Preview's person card; public-domain portraits, see "Person photos" below);
- the metro cards: the app's `mock-transit` deck (`LA_CARTE_API=mock-transit`), Paris metro stations taken from
  the bundled network (`api/src/la_carte_api/networks/paris-metro.json`); in the App Preview, the same Châtelet
  card served by the stub (`withChatelet`);
- the sign-in screen (App Preview only): the app's signed-out state.

No real server, URL, token or person: the stub listens on 127.0.0.1 and no screen shows a URL. The status bar is
painted over in the colour below it (no `simctl status_bar` override: it needs the user at the Mac). The home
indicator band is painted over the same way (it shows on some screens only), and the deck list is painted out
below its last full row, so no text runs under the indicator or the rounded corner.

**Frame** (brand kit, dark variant): flat `background` `#1A1A1A`; the screen scaled to 2398 px tall, centred, corners
rounded at 12% of its width, inside a 5 px `#4A4A4A` edge (a shadow would not show on a dark ground, and the
README's `#343434` hairline vanished at search-result size); above it one caption line, SF Pro medium 84 px, `ink` `#F2F2F0`, one word in the accent `#ED6E8C`.

## Screenshots: 6.9" iPhone, 1320 × 2868

Upload in this order (the first three show in search results). Smaller iPhones are scaled from this set, so no
6.5" set is needed.

| # | File | Caption (pink word) | Screen |
|---|---|---|---|
| 1 | `iphone-6.9-1-study.png` | **Remember** what you learn | petrichor, answer revealed, Forgot / Got it |
| 2 | `iphone-6.9-2-person.png` | Put names to **faces** | person card revealed: Hermann Ebbinghaus, Discovered the forgetting curve |
| 3 | `iphone-6.9-3-metro.png` | Learn the **metro**, stop by stop | Châtelet on line 1: the strip, the station a "?" |
| 4 | `iphone-6.9-4-metro-revealed.png` | Tap, and the **station** appears | the same strip, "Châtelet" revealed in place |
| 5 | `iphone-6.9-5-interchange.png` | Know which **lines** stop where | République: roundels 3, 5, 8, 9, 11 revealed |
| 6 | `iphone-6.9-6-menu.png` | Flag it, your AI **fixes** it | Capital of Australia? / Canberra, the Study menu's "Report a problem…" submenu open: the five report reasons (spec 046) |
| 7 | `iphone-6.9-7-deck.png` | One **deck**, nothing to sort | the deck list, Ada Lovelace's row (photo, name, description) on top |

Search results show 1–3: a word, a person, a hidden station (design-critic: hidden and revealed metro both in the
trio wasted a slot). The metro pair stays adjacent (3–4) so it reads "hidden, then revealed".
Out of the set: the widget gallery (its tiles carry debug names like "sixtyFrozen"; a clean widget shot needs a
Home Screen render) and Settings.

**Person photos (user, 2026-12-05: real, long-dead, non-controversial people instead of the silhouette).** Both in
`marketing/assets/`, 800 × 1000 (the card's 4:5), JPEG quality 85:

| File | Person (caption) | Source | Licence |
|---|---|---|---|
| `hermann-ebbinghaus.jpg` | Hermann Ebbinghaus, "Discovered the forgetting curve" (shot 2) | Wikimedia Commons [File:Ebbinghaus2.jpg](https://commons.wikimedia.org/wiki/File:Ebbinghaus2.jpg) (original <https://upload.wikimedia.org/wikipedia/commons/9/92/Ebbinghaus2.jpg>, 775 × 1024), photographer unknown, before 1909; cropped, scaled up from 700 px | **Public domain** (Commons `PD-old-70`) |
| `ada-lovelace-chalon.jpg` | Ada Lovelace, "Mathematician, first programmer" (shot 7 row, App Preview person card) | Wikimedia Commons [File:Ada Lovelace portrait.jpg](https://commons.wikimedia.org/wiki/File:Ada_Lovelace_portrait.jpg) (original <https://upload.wikimedia.org/wikipedia/commons/a/a4/Ada_Lovelace_portrait.jpg>), watercolour by Alfred Edward Chalon, c. 1840, Science Museum Group; cropped to head and shoulders (the deck row's circle shows the face) | **Public domain** (Commons `PD-Art`: a faithful reproduction of a 2D work whose author died over 70 years ago) |

No living person (guideline 5.2 publicity/endorsement) and no estate licensing their likeness. Demo data only: the
stub serves the files at `/assets/…` (`DemoPerson.ebbinghaus` / `.lovelace` in `MarketingUITests`); they never go
into a real deck. The web landing page reuses this set (`web-landing.md`, `marketing/build-web-media.py`); the
README keeps the made-up Nora Vale (`DemoPerson.nora`).

**Photos fully drawn:** a person photo's accessibility label is "Photo" both while it loads and once drawn, so the
tests wait for the pixels instead (`waitForPhoto`: luma spread of the element's screenshot, the check of
`NotesUITests.testNotesStudy_largePhotoLoads`), on the front, again after the reveal, and on the deck row.

**Credit (licence):** the metro shots are a produced work of the bundled Paris data (ODbL 1.0 + Licence Ouverte
2.0). The credit line is the last paragraph of the listing's Description (`app-store-listing.md`), naming every
bundled network's attribution as in `api/src/la_carte_api/networks/SOURCES.md`; the app shows each station's
attribution too (spec 039 AC 25).

## App Preview: 6.9" iPhone, 886 × 1920

`app-preview-6.9.mp4`, dark, **exactly 15.0 s** (Apple: 15–30 s; user, 2026-12-05: as short as allowed). One
recorded session (`testAppStorePreview`), one card of each type, so the counter reads 3, 2, 1 without a jump:
H.264 High 4.0, 30 fps, ~10 Mbps cap, silent stereo AAC 256 kbps 48 kHz track (App Store Connect has rejected previews
with no audio track). App footage only, no device frame, plain fades.

| Start | Shot | Rest kept |
|---|---|---|
| 0.00 s | "petrichor", tap Show answer | 1.0 s |
| 1.03 s | "the smell of rain on dry earth", thumb swipe to Got it | 1.4 s |
| 3.30 s | Ada Lovelace's portrait ("Name and description?"), tap | 1.0 s |
| 4.37 s | "Ada Lovelace, Mathematician, first programmer", thumb swipe | 1.8 s |
| 7.07 s | Châtelet on line 1, the station a "?", tap | 1.4 s |
| 8.53 s | "Châtelet" revealed, Got it button | 1.1 s |
| 10.30 s | "All caught up" (the logo lays itself flat) | 1.3 s |
| 11.83 s | fade, the sign-in screen (Apple asks previews to disclose a login requirement) | 3.17 s |

The rests are `HOLDS` in `marketing/build-app-store.py`, found by the test's `hold-<name>` screenshots; every other
pause in the recording (XCUITest waits, the photo loading) is cut to 0.2 s and the sign-in screen takes what is left
of the 15 s. Start times move a little with each recording (the motions are real time).

**Thumb swipe** (`thumbSwipe`): one synthesized touch path (XCTest's `XCPointerEventPath`, through the Objective-C
runtime: the public `press(forDuration:thenDragTo:)` only draws a straight line at constant speed). Touch-down low on
the card's right half, where a right thumb rests (a different spot per swipe), a 0.14 s press, a 0.5 s eased move
(slow start, faster middle, soft stop) right and a little up along a slight arc, 0.45 s on "Got it" so the dial reads,
lift. The test asserts both swipes posted `good`. The simulator recording shows no touch indicator (turning one on is
a simulator preference, outside the repo scripts); the dial around the finger shows the path.

**Poster frame: 00:00.3** (the first card at rest; `app-preview-6.9-poster.png`). The old 28 s cut stays as
`app-preview-6.9-old-30s.mp4` / `app-preview-6.9-poster-old-30s.png` in the SSD folder until the user approves.

## Creative assets: "Header and Search Results" (iOS 27)

Status (2026-12-06): two directions, waiting for the owner's choice. Built by `marketing/build-creative.py` from the
approved dark set above (its framed devices, unchanged), flat `background` `#1A1A1A`, RGB PNG (no alpha), not tracked
in git: `<ssd>/la-carte/marketing/app-store-dark/creative/`.

| Direction | Key art | Text |
|---|---|---|
| `hero` | the dark logo (brand kit SVG, unmodified), the phrase beside it (stacked in a tall safe box) | "**Remember** what you learn" (the set's first caption) |
| `triptych` | three real screens: petrichor, Hermann Ebbinghaus, the metro strip with the station hidden; the rest of the set 85% dimmed beside them, whole devices only | none |

Each direction in both of App Store Connect's options: A, `<direction>-universal.png` 5244 × 2950 (safe box
1402 × 962 at x 1921, y 660; Apple crops it to 21:9 and 3:2, previews `-crop-21x9` / `-crop-3x2`, centred, safe
box outlined); B, `<direction>-header.png` 3840 × 1646 (safe 1646 × 661 at x 1097, y 493) and
`<direction>-search.png` 3840 × 2560 (safe 2168 × 1030 at x 836, y 765). `compare.png` puts them side by side.
design-critic (2026-12-06, SHIP TO OWNER after one iteration): prefer B (A's safe box is 27% of the width: its key
art reads small in both crops); hero for both slots, triptych if the owner wants the real app in search results
(Apple's search guidance: "show the real app experience").

```bash
uv run marketing/build-creative.py <set_dir>   # <set_dir>: the screenshot set's out_dir; writes <set_dir>/creative/
```

## Reproduce

```bash
export LACARTE_AGENT=marketing SIMULATOR="iPhone 17 Pro Max" UI_WORKERS=1
scripts/ios-ui-test.sh appstore -only-testing:LaCarteUITests/MarketingUITests/testMarketing_5_appStore
scripts/ios-ui-test.sh --record appstore-preview -only-testing:LaCarteUITests/MarketingUITests/testAppStorePreview
uv run marketing/build-app-store.py qa/screenshots <out_dir>   # screenshots + preview (out_dir: SSD or scratch)
uv run marketing/build-app-store.py --check-listing            # listing field lengths
```

The demo deck for live recordings (`marketing/demo-deck.json`, seeded by `marketing/seed-demo.sh` into a throwaway
local API) also imports Paris metro lines 1 and 11 (both angles).

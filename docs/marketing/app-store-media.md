# App Store screenshots and App Preview

**Status (2026-12-18): dark set, refreshed for 1.0.11** (station map cards 049, lines map, place on a map 051,
streak reminder 055). The user picked dark over the light set of 2026-12-17 (Telegram, 2026-12-18). The appearance
is one switch on each side: `SCHEME` in `marketing/build-app-store.py` (frame values per scheme in `FRAME`) and
`MarketingUITests.appStoreLook` (stills and preview). Rebuilt for every TestFlight tag and uploaded to the pending App Store version without the
user's approval (user, 2026-12-17); see "Output contract" and "Capture on CI". The PNGs and the preview are **not
tracked in git** (`marketing/app-store/` is git-ignored). The first dark set (2026-12-05) stays on the SSD
(`<ssd>/la-carte/marketing/app-store-dark/`).

Real app screens from the simulator, in **dark mode**, on demo data only:
- words, the people, the report menu, the deck and Settings: the in-process stub deck of `MarketingUITests` (demo
  deck words, the person card "Hermann Ebbinghaus, Discovered the forgetting curve", "Ada Lovelace, Mathematician,
  first programmer" as a deck row and the App Preview's person card; public-domain portraits, see "Person photos");
- the map cards: the app's `mock-station-map` deck (`LA_CARTE_API=mock-station-map`), Paris stations and the Paris
  network map from the bundle (spec 049/051/052). Nothing from spec 056 (city/landmark maps) until it is on main;
- the sign-in screen (App Preview only): the app's signed-out state.

No real server, URL, token or person: the stub listens on 127.0.0.1, no screen shows a URL, Settings is launched
with `-aiApp copyOnly` (no third-party app named as the chosen AI app) and the account row is off-screen. The status
bar is painted over in the colour below it (no `simctl status_bar` override: it needs the user at the Mac). The home
indicator band is painted over the same way, and the deck list is painted out below its last full row.

**Frame** (brand kit, dark variant): flat `background` `#1A1A1A`; the screen scaled to 2398 px tall, centred, corners
rounded at 12% of its width, inside a 5 px `#4A4A4A` edge (a shadow would not show on a dark ground, and the README's
`#343434` hairline vanished at search-result size); above it one caption line, SF Pro medium 84 px, `ink` `#F2F2F0`,
one word in the accent `#ED6E8C`. (Light variant, kept in `FRAME`: `#F9FAF5` ground, 3 px `#E2E2DD` hairline, the
brand kit's soft shadow, `ink` `#1C1C1C`, accent `#B8325A`.)

## Screenshots: 6.9" iPhone, 1320 × 2868 (`APP_IPHONE_67`)

Upload in this order (the first three show in search results). Smaller iPhones are scaled from this set, so no
6.5" set is needed.

| # | File | Caption (pink word) | Test still | Screen |
|---|---|---|---|---|
| 1 | `iphone-6.9-1-study.png` | **Remember** what you learn | `store-1-reveal` | State invalidation bug, its three-line answer revealed (the owner's own card, backlog 163), Forgot / Got it |
| 2 | `iphone-6.9-2-person.png` | Put names to **faces** | `store-2-person` | Hermann Ebbinghaus revealed, "Discovered the forgetting curve" |
| 3 | `iphone-6.9-3-metro-map.png` | Learn the **metro**, stop by stop | `store-12-map` | 049 map card: central Paris around Châtelet, the station ringed, "?" |
| 4 | `iphone-6.9-4-lines.png` | Know which **lines** stop where | `store-13-lines-revealed` | Châtelet's lines map revealed: lines drawn, roundels 1 4 7 11 14 |
| 5 | `iphone-6.9-5-place.png` | Find every station on the **map** | `store-14-place-right` | 051 place card: La Défense placed on the whole network map, "Right" |
| 6 | `iphone-6.9-6-reminder.png` | Keep your **streak**, gently | `store-15-reminder` | Settings, Reminder on at 8:00 PM, the footer "you can miss one day a week…"; painted out below the Ask AI footer (no Delete Account on a store shot) and the blurred section header under the bar |
| 7 | `iphone-6.9-7-deck.png` | One **deck**, nothing to sort | `store-4-deck` | the deck list, Ada Lovelace's row on top, ending on a full row (Jupiter) |

Search results show 1–3: a word, a person, a station map (one card type each). The two other map shots follow
(lines, place) so the metro story reads in one swipe. Out of the set: the widget gallery (debug tile names; a clean
widget shot needs a Home Screen render), the zoomed-out map (052: on a still it looks like the place card) and the
report menu (`store-3-menu`, "Flag it, your AI fixes it": the reasons submenu covers the question; design-critic
2026-12-17. The test still takes it: put it back with a capture that keeps the question visible). `DECK_END` and
`SHEET_BAR` are measured on the CI capture; Settings' paint line is found in the still (`ask_ai_end`: the empty band
under the Ask AI footer), since its y moves with the device, runtime and the test's centring drag. The script stops if
a line crosses content or the band isn't found, so a layout change asks for a re-measure instead of uploading a cut
row.
To change the set: edit `testMarketing_5_appStore` (qa-validator owns `ios/LaCarteUITests/`) and `STILLS` in
`marketing/build-app-store.py`; the file names follow `iphone-6.9-<N>-<what>.png`, N = upload order.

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

`app-preview-6.9.mp4`, dark (light on 2026-12-17 only), **exactly 15.0 s** (Apple: 15–30 s; user, 2026-12-05: as short as allowed). One
recorded session (`testAppStorePreview`), one card of each type, so the counter reads 3, 2, 1 without a jump:
H.264 High 4.0, 30 fps, ~10 Mbps cap, silent stereo AAC 256 kbps 48 kHz track (App Store Connect has rejected previews
with no audio track). App footage only, no device frame, plain fades.

| Start | Shot | Rest kept |
|---|---|---|
| 0.00 s | "State invalidation bug", tap Show answer | 1.0 s |
| 1.30 s | its three-line answer ("Mutating underlying data…"), thumb swipe to Got it | 2.8 s |
| 4.73 s | Ada Lovelace's portrait ("Name and description?"), tap | 1.0 s |
| 5.80 s | "Ada Lovelace, Mathematician, first programmer", thumb swipe | 1.4 s |
| 8.10 s | Châtelet on line 1, the station a "?", tap | 1.0 s |
| 9.17 s | "Châtelet" revealed, Got it button | 1.1 s |
| 10.97 s | "All caught up" (the logo lays itself flat) | 1.0 s |
| 12.20 s | fade, the sign-in screen (Apple asks previews to disclose a login requirement) | 2.8 s |

The rests are `HOLDS` in `marketing/build-app-store.py`, found by the test's `hold-<name>` screenshots; every other
pause in the recording (XCUITest waits, the photo loading) is cut to 0.2 s and the sign-in screen takes what is left
of the 15 s. Start times move a little with each recording (the motions are real time). The word answer (backlog 163,
three lines, 20 words) holds 2.8 s, paid for by the person answer, the station prompt and "All caught up" (sign-in
keeps at least 2.5 s); the test settles 3.0 s before its `hold-word-answer` mark so the recording rests long enough.
Into the portrait (`LOADS`), the cut goes from the word card with the drag ring still on it straight to the first frame
with the photo at full: the empty screen and the photo fading in as it loads are dropped, the ring's fade-out is kept.

**Thumb swipe** (`thumbSwipe`): one synthesized touch path (XCTest's `XCPointerEventPath`, through the Objective-C
runtime: the public `press(forDuration:thenDragTo:)` only draws a straight line at constant speed). Touch-down low on
the card's right half, where a right thumb rests (a different spot per swipe), a 0.14 s press, a 0.5 s eased move
(slow start, faster middle, soft stop) right and a little up along a slight arc, 0.45 s on "Got it" so the dial reads,
lift. The test asserts both swipes posted `good`. The simulator recording shows no touch indicator (turning one on is
a simulator preference, outside the repo scripts); the dial around the finger shows the path.

**Poster frame: 00:00.3** (the first card at rest; `app-preview-6.9-poster.png`). The old 28 s cut stays as
`app-preview-6.9-old-30s.mp4` / `app-preview-6.9-poster-old-30s.png` in the SSD folder until the user approves.

## Creative assets: "Header and Search Results" (iOS 27)

Status (2026-12-06): two directions, waiting for the owner's choice; still cut from the dark 2026-12-05 set (not rebuilt from the current dark set: they are not uploaded until the owner picks one). Built by `marketing/build-creative.py` from the
approved dark set above (its framed devices, unchanged), flat `background` `#1A1A1A`, RGB PNG (no alpha), not tracked
in git: `<ssd>/la-carte/marketing/app-store-dark/creative/`.

| Direction | Key art | Text |
|---|---|---|
| `hero` | the dark logo (brand kit SVG, unmodified), the phrase beside it (stacked in a tall safe box) | "**Remember** what you learn" (the set's first caption) |
| `triptych` | three real screens: the basic word card, Hermann Ebbinghaus, the metro strip with the station hidden; the rest of the set 85% dimmed beside them, whole devices only | none |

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

## Output contract (read by `ci/asc-sync`)

`marketing/build-app-store.py <shots_dir> <out_dir>` writes, and only this goes to App Store Connect:

| File | Use |
|---|---|
| `<out_dir>/manifest.json` | What to upload, in order: `{"locale": "en-US", "screenshots": {"APP_IPHONE_67": ["iphone-6.9-1-study.png", …]}, "previews": {"APP_IPHONE_67": [{"file": "app-preview-6.9.mp4", "poster_frame": "00:00:00.30"}]}}`. `previews` is `{}` when the run had no recording: then leave the version's preview as it is |
| `<out_dir>/iphone-6.9-<N>-<what>.png` | Screenshots, 1320 × 2868 RGB PNG, N = position (1-based). The script deletes older `iphone-6.9-*.png` in out_dir first, so the folder never holds a dropped shot |
| `<out_dir>/app-preview-6.9.mp4` | App Preview, 886 × 1920, 15.0 s, H.264 + silent AAC |
| `<out_dir>/app-preview-6.9-poster.png` | Its poster frame, for review only (ASC takes the time code) |

Sync rule: the pending version's `APP_IPHONE_67` screenshot set becomes exactly `manifest.screenshots` in that
order (delete the others); other display types stay empty (Apple scales the 6.9" set). Locale `en-US` only. Text
fields (description, promotional text, keywords, What's New) come from the fenced blocks of
`docs/marketing/app-store-listing.md`, checked by `uv run marketing/build-app-store.py --check-listing`.

## Capture on CI (every tag)

Every tag's stills come from CI's selected UI tests (local runs work too since 2026-12-19, see "Reproduce"):

```bash
gh workflow run ui-only.yml --ref <tag or branch> -f record=true \
  -f tests="LaCarteUITests/MarketingUITests/testMarketing_5_appStore LaCarteUITests/MarketingUITests/testAppStorePreview"
gh run download <run id> -n screenshots-selected -D <dir>
uv run marketing/build-app-store.py <dir>/ci-selected <out_dir>   # stills + recording in one run folder
```

The runner's simulator is `vars.CI_SIMULATOR` (iPhone 17, 1206 × 2622): the script scales it to 1320 × 2868
(same aspect, slightly softer). A job that sets `SIMULATOR="iPhone 17 Pro Max"` gets native pixels. ~25–30 min
for both tests. The two tests use stubs only (no API, no secrets).

## Reproduce

```bash
# local (when a simulator works): two runs, out_dir on the SSD or in scratch
export LACARTE_AGENT=marketing SIMULATOR="iPhone 17 Pro Max" UI_WORKERS=1
scripts/ios-ui-test.sh appstore -only-testing:LaCarteUITests/MarketingUITests/testMarketing_5_appStore
scripts/ios-ui-test.sh --record appstore-preview -only-testing:LaCarteUITests/MarketingUITests/testAppStorePreview
uv run marketing/build-app-store.py qa/screenshots <out_dir>   # screenshots + preview (out_dir: SSD or scratch)
uv run marketing/build-app-store.py --check-listing            # listing field lengths
```

The demo deck for live recordings (`marketing/demo-deck.json`, seeded by `marketing/seed-demo.sh` into a throwaway
local API) also imports Paris metro lines 1 and 11 (both angles).

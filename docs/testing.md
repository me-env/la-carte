# Testing

| Layer | Where | Tool | Owner | Run |
|---|---|---|---|---|
| API unit/integration | `api/tests/` | pytest (in-memory SQLite, `TestClient`, MCP in-process `Client`) | api-engineer | `scripts/api-test.sh` |
| Feature logic | `ios/LaCarteKit/Tests/` | Swift Testing + TCA `TestStore` | ios-engineer | `scripts/ios-test.sh` |
| API contract (iOS side) | `Tests/APIClientTests/DecodingTests.swift` | real JSON payloads from the API | ios-engineer + api-engineer | `scripts/ios-test.sh` |
| UI end-to-end (mock) | `ios/LaCarteUITests/` | XCUITest, `LA_CARTE_API=mock` (3 basic cards) or `mock-notes` (notes with several directions + a person, spec 014b) | **qa-validator** | `scripts/ios-ui-test.sh <run>` |
| Full-stack E2E | same, `*_liveAPI` tests | XCUITest against a fresh seeded API | **qa-validator** | `scripts/e2e.sh <run>` |

**Web Anki import fixtures** (spec 053). After a change to the `POST /import/anki` report, regenerate the web's
decoding fixtures from real responses, then run `scripts/web-test.sh` and commit the diff:
`uv run --project api python api/scripts/anki_web_fixtures.py` (from the repo root; writes
`web/tests/fixtures/anki/*.json`, or to a folder given as the first argument).

**One test.** A Swift Testing test id ends in `()`: `scripts/ios-test.sh --render -only-testing:ScreenColorTests/StudyRenders/curvesMorph()`
(without it 0 tests match, exit 66, and the script prints that hint).

**Logo renders.** `scripts/ios-test.sh --render -only-testing:DesignSystemTests/RenderTests` (about 15 s) writes
`logo-<light|dark|forest>-p<000|025|050|075|100>.png` (1024 × 1024 px, `ImageRenderer`, on the theme
background) to `$LA_CARTE_SCRATCH/renders` or `build/renders`, or to `LA_CARTE_RENDER_DIR` if you set it. The
suite is skipped in normal runs and on CI. It also writes `gallery-<light|dark|forest>.png` (390 pt wide at 3×):
the gallery's content without its ScrollView (`DesignSystemGalleryContent`), since `ImageRenderer` draws a
ScrollView as empty.

**Study renders.** `scripts/ios-test.sh --render -only-testing:ScreenColorTests/StudyRenders` (about 30 s) draws
the real `StudyView` in a window (`Screen`, 402 × 874 pt at 3×) and writes 44 PNGs to the same folder,
`screen-study-<state>-<theme>-<scheme>.png`: front short / medium / long / overflowing, revealed short and long
answer, rating drag held at ease 0, 0.25, 0.5, 0.76 and 1, editing the back, in light, dark and forest; empty and
done also in system. Liquid Glass is hidden (`layer.render` blanks on it; `drawHierarchy` draws nothing in the test
process), so judge glass on UI-test screenshots. Add a state as one line in `catalogue` in
`ios/LaCarteKit/Tests/ScreenColorTests/StudyRenders.swift`, using only store state.

**Main serial executor.** `AppFeatureTests`, `DeckFeatureTests` and `SettingsFeatureTests` set the global
`uncheckedUseMainSerialExecutor = true` in `init()`: `TestStore` waits by hopping through background-priority
tasks, which a loaded CI runner left unscheduled past the suite's time limit; the main serial executor runs them on
the main actor. The global switch is safe only because each suite is the only one in its test bundle and xcodebuild
runs each bundle in its own process, so it can't leak into other suites. Keep such a suite alone in its bundle, or
switch it to the scoped `withMainSerialExecutor { … }`.

**Widget renders** (spec 024). `scripts/ios-test.sh --render -only-testing:ScreenColorTests/WidgetRenders` draws the
real `DeckWidgetView` with `ImageRenderer` (plain SwiftUI) and writes 68 PNGs,
`widget-<small|medium>-<id>-<light|dark|forest>.png` (170 × 170 / 364 × 170 pt at 3×, `background`, radius 22): every
scenario in `DeckWidgetEntry.scenarios` plus `unavailable`, and `widget-<family>-nine-accented.png` (tinted Home
Screen inks; the system's tint itself only shows on a device).

## Script output and exit codes

- **Live:** `ios-test.sh`, `ios-ui-test.sh` and `e2e.sh` print each test as it finishes, even redirected to a
  file or agent log (`NSUnbufferedIO=YES` + `grep --line-buffered`), plus 🔒 lock lines and `error:` lines.
  `tail -f` the file to follow a long run.
- **Summary:** the last line is `TESTS: 69 passed, 0 failed, 6 skipped (49.3 min)` (from the xcresult), followed by
  one `✘ Class/test(): message` line per failed test. `TESTS: none run (exit N…)` means the build failed or a lock timed out.
- **Infra retry:** if the simulator refuses the test runner before any test ran (`preflight checks` / `reason: Busy`,
  no test result), the test step runs once more without rebuilding, after `UI_INFRA_RETRY_WAIT` s (10; 30 on GitHub
  Actions, plus a `::warning`), on a freshly taken pool slot (it may be the same simulator; `scripts/_ui-retry.sh`, also per `--split` shard and in
  `e2e.sh`). It prints `⚠️ INFRA: …` and adds `infra-retry: yes` to the TESTS line; refused again, the line is
  `TESTS: infra failure (simulator refused the runner)` (exit code still non-zero). A run where any test ran is never retried.
- **Exit code** = xcodebuild's: 0 green, 65 build or test failure, 70 no simulator for the destination, 75 lock
  timeout, 124 stalled run killed by the stall guard. **0 means tests ran:** a 0 with no result bundle, 0 tests in
  it or an unreadable summary becomes 66, and an `Unable to find a device` line makes it 70. Screenshot export,
  renaming and the contact sheet only print a ⚠️ warning when they fail. `e2e.sh` exits with `ios-ui-test.sh`'s code.
- **Contact sheet:** when `uv` is on PATH, `ios-ui-test.sh` runs `scripts/contact-sheet.py` on the run's
  screenshots after the export (writes `contact-sheet*.png` into `qa/screenshots/<run>/`).

## UI tests

**UI tests test UI, not logic.** A UI test exists only for what a TestStore/unit test can't see: the screen
renders right (layout, colours, light/dark, accessibility sizes), navigation and gestures work on real UIKit,
and the app wires to the API end to end (a few `_liveAPI` tests). Reducer logic (state changes, API calls made,
errors, debounce, in-flight guards, persistence) is a unit test. Before adding a UI test, ask "could a TestStore
test catch this?" — if yes, write that instead. One UI test per flow, one appearance pass unless the look differs.
**No accessibility tests for now** (user, 2026-11-21): no Dynamic Type / text-size (XL, XXXL, AX5) and no
VoiceOver tests (labels read aloud, custom actions, rotor). Revisit before release. Don't add them, don't block a
verdict on them. Accessibility identifiers stay: they are how UI tests find elements.

- Test names: `test<Screen>_<scenario>` (e.g. `testStudy_revealAndRateGood`). Live-API variants end in `_liveAPI`
  and `XCTSkip` when `LA_CARTE_API_URL` is unset.
- Find elements **only** by accessibility identifier (`<feature>.<element>`), never by visible text or index.
- Mock tests run in **light and dark** (`XCUIDevice.shared.appearance`).
- Call `snapshot("<screen>-<state>", appearance:)` at every state worth reviewing. Names are stable:
  QA compares runs by filename.
- Debug galleries (debug builds only, no network): `LA_CARTE_SCREEN=design-system` (tokens and components),
  `LA_CARTE_SCREEN=widget` (spec 007: every Home Screen widget state in 170 pt tiles, `widgetGallery.title`,
  `widgetGallery.tile.<due|caughtUp|caughtUpLater|empty|unavailable|long>`). Widgets themselves aren't reachable
  from XCUITest. Both follow `-theme forest`.
- Mock data comes from `[Card].fixtures` (`APIClient/InMemoryAPIClient.swift`). Changing fixtures changes
  screenshots — coordinate with qa-validator.

## Splitting a run

`scripts/ios-ui-test.sh --split [N] [--wait] [--record] <run> [-only-testing:LaCarteUITests/<Class>[/<test>] …]` builds once, lists
the tests from the built bundle on a pool simulator (no filter or `-only-testing:LaCarteUITests` = all), deals
the selected test methods into N shards (default: the free UI slots, at most `SPLIT_MAX` = 3; balanced by the last measured durations in
`<results dir>/ui-test-durations.tsv`, else by count) and runs them at once, one UI pool simulator each. Output is
the same as a plain run: screenshots in `qa/screenshots/<run>/`, one merged `<run>.xcresult`, one `TESTS: …` line
(wall time), exit code non-zero if any shard fails. Shard lines are prefixed `[k]`.
- **Logs:** each shard's (and the retry's) runner output is exported from its own bundle, before the merge:
  `logs/<k>-console.txt`, `logs/retry-console.txt`, plus `logs/<Class>_<test>.txt` per test (see Screenshots).
- **Not run:** a crash can end a shard early. Selected tests with no result in any shard are retried once in one
  extra run (lines `[retry]`); any still missing are counted as `N not run` and listed `⊘ <test>: not run`, and the
  exit code is non-zero (65 if nothing else failed).
- **When:** 8+ tests or about 4 min of runtime; below that run plainly (each shard costs ~1 min of fixed overhead).
- **N** defaults to, and is capped by, the free UI simulators; with one free (busy pool) it is a plain run.
- **Run name vs N:** a run name starting with `-` is refused (exit 2), here and in a plain run. A number right after
  `--split` is N unless no run name follows it (end of args or a `-…` token): then it is the run name, so
  `--split 057 -only-testing:…` is run `057` with the default N. Give both as `--split 3 057 …`. Check the parsing
  without a simulator: `scripts/test-ui-args.sh` (`UI_PARSE_ONLY=1` prints what the scripts parsed).
- **`--wait`:** N defaults to `UI_POOL_SIZE` and is capped only by it and the test count; the `🔀 N shards, W waiting`
  line says how many start without a simulator. Those wait for a slot (up to `LOCK_TIMEOUT`, one `[k] 🔒` line each).
  A shard that gets none counts as `N not run (no simulator within <s>s)`, is not retried, and the exit code is 75.
  `--split 1 --wait`, or a caller already holding a simulator, is a plain run.

Full parallel runs use `--split` (`UI_WORKERS=N` is shorthand for `--split N`). Xcode's parallel-testing clones are
not used: they boot cold each run and trigger PosterBoard crash pop-ups.

## Running the app against a local API

The app has no built-in server (spec 008). To run it from Xcode on the simulator against `scripts/api-dev.sh`,
set `LA_CARTE_API_URL=http://127.0.0.1:8000` and any `LA_CARTE_API_TOKEN` in the scheme, or type both once in
Settings. A server started without `LA_CARTE_API_TOKEN` ignores the header. UI tests' `APIMode.live` always
sends a token for the same reason.

## Screenshots

`scripts/ios-ui-test.sh <run>` exports to `qa/screenshots/<run>/`:
```
qa/screenshots/<run>/home-light.png
qa/screenshots/<run>/home-dark.png
qa/screenshots/<run>/recordings/<test>.mp4   # Xcode's screen recording: failed tests only, every test with --record
qa/screenshots/<run>/recordings/<test>.activities.tsv  # next to each recording: XCTest steps at video seconds (video_s, activity)
qa/screenshots/<run>/logs/console.txt        # the test runner's output: tests' print(), XCTest's "t = …" steps
qa/screenshots/<run>/logs/<Class>_<test>.txt # the same, one test (a retried test has one block per attempt)
```
The run prints `📝 logs: …` under the `📸 screenshots:` line. Logs come from the bundle's action log
(`xcresulttool get log --type action`, per-test sections; its `--type console` log is empty for these runs); an export
failure only warns. `print` is for debugging: anything a test asserts on or a QA report cites also goes in an
`XCTContext.runActivity` note or an attachment, which stay in the `.xcresult` and in Xcode's report.
`scripts/ios-ui-test.sh --record <run> …` (or `UI_RECORD=1`; with `--split` too) keeps the recordings of passing
tests as well, for that run only: it sets the attachment lifetime to `keepAlways` in the run's own copy of the test
products, never in the scheme. The run ends with `🎬 recordings: N files, SIZE`; about 1–10 MB per test, so record
only the tests you need. A test name found in two classes becomes `<Class>-<test>.mp4`.
Next to each recording, `<test>.activities.tsv` lists every XCTest activity (taps, waits, attachments, your
`runActivity` notes; nested ones indented) at its video time (`video_s`, 3 decimals), so `image-ops.py track --from/--to`
can go straight to a step. The offset is exact within a run but ±0.16 s absolute (the `#` line; scripts/_ui-activities.py).
`qa/screenshots/` is gitignored; the QA report references the run, and the manager shows the user the key images.
Colour, contrast and spacing criteria are measured, not eyeballed: QA cites `uv run scripts/screen-sample.py`
output (`at`, `region`, `diff`, `contrast`, `gap`; coordinates in points) per criterion in `qa/reports/`.
Layout (ink = max per-channel |Δ| from the region's commonest colour > `--tol 24`):
```bash
uv run scripts/screen-sample.py bbox  <png> x0,y0,x1,y1                     # ink bounding box + size (pt)
uv run scripts/screen-sample.py bands <png> x0,y0,x1,y1 [--min-gap 4]       # text lines: start/end/gap (--axis x: columns)
uv run scripts/screen-sample.py compare <A> <B> x0,y0,x1,y1 --max-offset 0.34   # B - A offsets; exit 1 if something moved
#   compare … --coverage 0.5   # colour-only change (ink -> recededInk): per-image threshold = 0.5 x its own text Δ
uv run scripts/screen-sample.py dots <png> x0,y0,x1,y1 [--ring] [--sym x|y|both] [--dots-list]
#   dots (ink components): count, diameters, filled/ring, merged, ink/track Δ, min/max edge gap, mirror symmetry
uv run scripts/screen-sample.py dots f0.png f1.png … x0,y0,x1,y1 --ring   # frame sequence: per frame + worst frame
```
Image and video ops (`uv run scripts/image-ops.py --selftest`; same point/scale rules, outputs in `$TMPDIR/image-ops/`):
```bash
uv run scripts/image-ops.py crop <png|svg> x0,y0,x1,y1 --zoom 8             # pixel-level inspection (--zoom 2.5: LANCZOS;
                                                                             # an SVG is rasterised at 1024, --svg-size N)
uv run scripts/image-ops.py montage a.svg b.png --apple --mask [--sizes 1024,58,29] [--cols N]   # icon contact sheet:
                                                                             # one row per candidate (1024 shown at 256,
                                                                             # 58/29 + 4x zoom, Apple icons at 58/29 beside);
                                                                             # without --apple a grid <= ~1.5x as tall as wide
uv run scripts/image-ops.py frames <mp4> --from 2 --to 4 [--every 0.1]       # PNGs named by real timestamp
uv run scripts/image-ops.py track <mp4> x0,y0,x1,y1 [--from S --to S] [--json]  # luma per frame + 10-90 % transition times
#   track … --match HEX[:TOL] (repeatable)   # + per frame the region's share of pixels near that colour
#   track … --scroll-indicator              # + per frame whether an iOS scroll indicator shows at the right edge
#   track … --color '#RRGGBB' [--tol 5]     # + per frame % within ΔE2000 tol; runs where present (a one-frame flash = 1 line)
uv run scripts/image-ops.py grid 'dir/{col}-{row}.png' --cols a,b,c --rows x,y [--col-label a=TEXT]  # variants (cols)
                                                                             # x cases (rows) sheet with headers
uv run scripts/image-ops.py strip <mp4> [x0,y0,x1,y1] (--every S | --at t1,t2,…) [--height PX] [--cols N]   # frames
                                                                             # side by side, labelled with their timestamp
                                                                             # (--cols N: wrap into a grid)
```
Ad-hoc capture of a running simulator, only when the user is at the Mac (macOS privacy prompt):
`xcrun simctl io booted screenshot qa/screenshots/adhoc.png`.

## Web pages

The API's pages (`/`, `/privacy`, `/support`, `/connect`, specs 030h, 033c) are rendered by `scripts/web-render.sh` (WebKit, no
simulator, no lock) and measured by `design-review.py --mode web`. Don't hand-roll a renderer or a mimic server.

```bash
scripts/web-render.sh --out qa/screenshots/<run>/web/ [--root <worktree>]   # 4 pages x 320,390,1280 x light,dark x unset,set
scripts/web-render.sh --out DIR --only landing --width 390 --scheme dark --state set [--reduce-motion] [--viewport]
scripts/web-render.sh --out DIR --only connect --details-open      # also a -open render with every <details> open
scripts/web-render.sh --out DIR --url http://127.0.0.1:8000        # a server that is already running (one state)
scripts/web-render.sh --out DIR --file diagram.svg --width 680     # a local SVG / HTML file (pick the SVG's width)
scripts/web-render.sh --out DIR --path '/app/:signin' --width 390,768x1024,1440x900 --local-storage theme=forest
scripts/web-render.sh --out DIR --env LA_CARTE_WEB_DIR=<wt>/web/dist-render \
  --path '/app/render.html#study-front:study-front' --crop-id <id>   # web app harness, real API + CSP
uv run scripts/design-review.py --mode web DIR/*.png [--json]      # PASS/FAIL per check; exit 1 on any FAIL
uv run scripts/design-review.py --mode web --make-synthetic DIR    # regression: one fixture per defect
uv run scripts/design-review.py --mode text DIR/*.png [--centered] [--json] [--out DIR]   # even lines of every p/h1-h3/li
uv run scripts/design-review.py --mode text shot.png --box 52,562,298,114:caption --centered [--lines 5]   # iOS, pt at 3x
#   person question/caption: add --min-last 0.45 (their criterion: docs/design-system.md, web/e2e/person-lines.spec.ts)
uv run scripts/design-review.py --mode text --make-synthetic DIR   # regression: clean blocks + one per defect
```

Even lines (line count, widths, last/widest, notches, stub, centring, leading edge) are measured by `design-review.py
--mode text` on any PNG (a web render's own boxes, or `--box` / `--boxes` frames in pt), not by throwaway pixel
scripts; checks and limits: the `Text mode` section of `scripts/design-review.py`.

- `--root` is the checkout whose `api/` is served (a feature worktree); its short HEAD (`-dirty` when `api/` has
  uncommitted changes) is printed and stored in every `<name>.boxes.json`: check it before judging a render.
- Each state is the real API on a free loopback port with a temp database, no `api/.env` and no inherited
  `LA_CARTE_*`: `unset` = no page settings, `set` = `help@example.com`, `https://apps.apple.com/app/id0`, `Example`.
  It is stopped on exit, error and Ctrl-C.
- Renders: `<slug>-<width>-<scheme>-<state>[-reduce].png` (`--file`: `<stem>-<width>-<scheme>.png`), the whole page at
  exactly 2x CSS px, fresh WebKit store per render (no stale `max-age` cache), deterministic (two runs are
  byte-identical: videos sit on their poster, animations finished). 48 renders take ~10 s.
- Exit 1 when a render overflows horizontally, has a broken image, a CSP violation or a console error (printed after
  all PNGs are written); 2 when a case fails; 64 on usage errors, including two cases that would write the same PNG.
- `--path P[:name]` (repeatable, API or `--url`) replaces the four pages; query and hash allowed. The name is after
  the last `:`, else `P` with non-alphanumerics as `-` (`/` -> `landing`); `--only` filters by name. `boxes.json`
  `path` is the full requested path.
- `--width W` or `WxH`: `WxH` sets the viewport height (vh units, `--viewport`) and names `<name>-WxH-...`; a full-page
  render still grows to the document height (`viewport_height` in `boxes.json`).
- `--local-storage KEY=VAL` (repeatable) is set on the page's origin before any page script runs and adds `-<VAL>`
  after the state (`study-front-390-dark-set-forest.png`); `boxes.json` `local_storage`.
- `--env KEY=VAL` (repeatable, only with the API the script starts; else exit 64) overrides the state's vars;
  `boxes.json` `env_keys` holds the keys, never the values.
- `--crop-id ID` (repeatable) also writes `DIR/crop/<png stem>--<ID>.png`, the element's border box at 2x cut from the
  capture (outside `DIR/*.png`); a missing or zero-size element fails the case. Crops are detail evidence only:
  verdicts and critic/QA judgments are always made on the full-page render.
- Every render records CSP violations and console errors (`console.error`, script errors, script/link/img/video/source
  load failures, unhandled rejections) from document start: `CSP` / `CONSOLE` lines, `csp_violations` /
  `console_errors` in `boxes.json` (an image already reported as `BROKEN` is not repeated). For the web app this is an
  early warning: Playwright (`web/e2e`) stays the proof for spec 034 AC 4 and AC 38; for the API pages it is the proof.
- `--reduce-motion` forces `prefers-reduced-motion: reduce` (WebKit has no switch): a `-reduce` render per case.
- `--details-open` adds a `-open` render per case (`-reduce-open` with `--reduce-motion`) with every `<details>` opened
  by a user script: render-only, never edit the page to add `open`. A page without `<details>` prints `skipped` and
  writes nothing. `boxes.json` says `details_open` and lists `pre`/`code`/`details`/`summary` (`overflow_x` on
  `pre`/`code`); content of a closed `<details>` is left out.
- Checks (`--mode web`): media siblings of the same size, no distorted images, even gaps in rows/columns, no band
  along a raster capture's edge, WCAG contrast (4.5:1, 3:1 large), overflow, broken images; INFO: lines over 80
  characters at >= 1024 px, which picture/badge images swap between the light and dark render. Limits and details:
  the `Web mode` section of `scripts/design-review.py`.
- It renders while the Mac's display sleeps or is locked (WebKit's window-occlusion detection is switched off) and
  shows nothing on screen. No privacy prompt.

## Web app E2E (Playwright)

The web app (`web/`, spec 034) is tested end to end by Playwright in `web/e2e/` (qa-validator), Chromium and WebKit:

```bash
scripts/web-e2e.sh <run> [playwright args]   # e.g. scripts/web-e2e.sh 034-web --project=webkit -g study_
scripts/web-e2e.sh ci                         # CI: installs the browsers with their system packages
scripts/web-e2e.sh --baseline main <run> [playwright args]  # regressions vs failures that were already there
```

- `--baseline <ref>`: runs the same tests on a temp detached worktree of `<ref>` (in `$LA_CARTE_SCRATCH` when set,
  else `$TMPDIR`; it borrows this checkout's `web/node_modules` when `package-lock.json` matches, else `npm ci`
  there) into `qa/screenshots/<run>-base/`, then on this tree into `qa/screenshots/<run>/`, and diffs both
  `logs/results.jsonl` by project + file + full test title. It prints REGRESSIONS (fail here, passed on the
  baseline), STILL FAILING (failed on both: report them as pre-existing, not as passes), fixed, and tests found on one
  side only. Exit 1 only on regressions; exit 2 when the baseline didn't run to the end (bad ref, worktree, npm, API
  start): never read "no regressions" from it. A `<ref>` equal to the clean tree's HEAD skips the baseline run with
  a warning. The worktree is removed on exit and Ctrl-C.

- It builds `web/` into a temp folder (never `web/dist`), starts three fresh APIs on free loopback ports with the fake
  identity provider (main: the owner's seeded deck; empty; denied: `LA_CARTE_SIGNUP=allowlist`), runs the tests, and
  stops everything on exit. Screenshots: `qa/screenshots/<run>/web/<browser>/web-<screen>-<state>-<width>-<scheme>.png`;
  logs (APIs, build, Playwright) in `qa/screenshots/<run>/logs/`.
- Every test signs in through the UI (`signIn.google` → fake provider → `/app/`). Tests that need their own deck make
  a fresh user (`newUser()` in `web/e2e/helpers.ts`: PAT over HTTP, then the UI sign-in routed to that email), so
  tests run in parallel without sharing state.
- `test` from `helpers.ts` fails any test whose page raised a CSP violation or a console error (AC 4); a test lists
  the console lines it expects with `test.use({ allowConsole: { patterns: [...] } })`.
- Browsers go to `$LA_CARTE_SCRATCH/ms-playwright` when that disk answers, else Playwright's default; set
  `PLAYWRIGHT_BROWSERS_PATH=0` to keep them in `web/node_modules`. Chromium runs as the full browser in new headless
  mode (`channel: "chromium"`): the headless shell never fires `requestAnimationFrame` on this Mac.
- WebKit gotchas: `page.screenshot` injects a `<style>` the app's CSP refuses (only the screenshot test allows those
  reports); a navigation can't be fulfilled with a 302 (the fake-identity hop is a meta refresh there); Tab skips
  buttons and links (use Alt+Tab).

## Simulator

Defaults to `iPhone 17 Pro` (same as the user's phone) on the latest installed iOS (27). The scripts create it (and
the pool devices) when missing; `scripts/sim-devices.sh` creates the whole set at once. On this Mac the devices live
on the external SSD (docs/dev-velocity.md): if a script stops with exit 78 "not mounted", the SSD is unplugged.
Override with `SIMULATOR=… OS=…` (CI uses `iPhone 17`).

**Dark on a local iOS 26.5 simulator** (docs/tooling.md P9): the device appearance can't be switched unattended
(`simctl ui` triggers a macOS privacy prompt). Check dark rendering there with the forced Dark / Forest theme
(`-theme dark`). "System theme follows device dark" on iOS 26 is checked on CI shards only
(`ci/boot-simulator.sh`), or locally only with the user at the Mac.

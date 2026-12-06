# QA: 046 amendment, the Study menu opens only on a held long press (iOS)

Verdict: **FAIL** (1 regression: the long press on the caught-up logo opens the menu in about 1 of 3 runs)
Date: 2026-12-06 · Simulator: iPhone 17 Pro / iOS 27 · Branch `fix/menu-hold` (app 148b5c7 + 3516c68, specs d0b42bb)
Runs: `qa/screenshots/046-menu-hold-mock/` (affected classes, `--split`, 3 shards), `qa/screenshots/046-menu-hold-mock2/`
(Transit AC 23 inverted + caughtUp re-run), `qa/screenshots/046-menu-hold-logo/` (caughtUp × 6),
`qa/screenshots/046-menu-hold-e2e/`; throwaway SwiftUI-`onEnded` build: `<scratch>/wt-bug/qa/screenshots/046-menu-hold-bugcheck*/`,
`046-menu-hold-logo-swiftui/`.
Commands:
- `scripts/ios-ui-test.sh --split 046-menu-hold-mock` with StudyMenu, Report, TapEdit, Transit (whole classes), plus
  `DeckUITests/testDeckLabels_reported`, `MarketingUITests/testMotionDark_4_finish`,
  `RatingsUITests/testRatings_tapAndDoubleTapUnchanged`, and StudyEdit `doubleTapUnrevealedOnlyReveals` and
  `caretAndSelectionDragKeepEditing`. Result ❌: 40 passed, 1 failed (`testStudyMenu_caughtUp`, logo), 3 skipped (`_liveAPI`).
- `scripts/ios-ui-test.sh 046-menu-hold-mock2` (caughtUp + Transit AC 23 after the coordinator's inversion): ✅ 2/2.
- `scripts/ios-ui-test.sh 046-menu-hold-logo … testStudyMenu_caughtUp -test-iterations 6`: ❌ 4 passed, 2 failed.
- Same 6 iterations on the SwiftUI `LongPressGesture().onEnded` build (as on main): ✅ 6/6 (and 1/1 before).
- `scripts/e2e.sh 046-menu-hold-e2e`: ✅ 17/17 (incl. `testReport_dropCard_liveAPI`, `testStudyMenu_sendFeedback_liveAPI`, which open the menu by long press)
- Full UI suite: not run locally (owner rule: local QA runs only the affected classes; CI runs the full suite).

## Tests changed (ios/LaCarteUITests)
- `StudyMenuUITests`: #13 moved out of `revealedLongPress`, plus four new tests:
  - `testStudyMenu_holdOpensWhileDown`: a 3 s still hold on the hidden and on the revealed card, light and dark.
    The `TouchPath` is performed on a background queue while the main thread polls `study.menu.settings` every 0.1 s,
    and the menu must be seen before 2.6 s.
  - `testStudyMenu_holdThenSlide`: hold 1 s, slide 120 pt, lift. The menu shows, the hidden card stays hidden, and
    the revealed card stays unrated with the same counter.
  - `testStudyMenu_doubleTapNeverOpens` (light and dark): double taps on the revealed card's empty area,
    `study.back` (which must end in `study.backField`) and `study.front`, then on the person card's `study.photo`
    and `study.front` (when present), then on the hidden card (which only reveals). No menu may show within 2 s.
  - `testStudyMenu_quickTapReveals` (light and dark): a quick tap reveals, with no menu within 2 s.
- `ReportUITests.openMenu`: now `press(forDuration: 1.0)` at (0.08, 0.08). `testReport_doubleTapTextStillEdits` also
  checks that a double tap on the revealed card's corner opens nothing and that a long press there opens the dialog.
- `TapEditUITests` #9: a double tap on the empty area opens no menu and changes nothing, and a long press there opens
  the menu. #10: a tap or double tap on the photo does nothing, and a long press opens the menu. Header comment updated.
- `TransitUITests` AC 23: a double tap on the station name, and on the card, opens no menu; a long press on the card does.
- `DeckUITests.testDeckLabels_reported` and `MarketingUITests.openMenu` now long-press. `testMotionDark_4_finish`
  never opened the menu and passes unchanged.

## Timings (simulator, `testStudyMenu_holdOpensWhileDown`, lift at 3.0 s)
| Build | hidden light | hidden dark | revealed light | revealed dark |
|---|---|---|---|---|
| fix/menu-hold (UIKit `.began`) | 0.70 s | 0.69 s | 0.75 s | 0.69 s |
| SwiftUI `LongPressGesture().onEnded` (throwaway) | **3.45 s** → test FAILS ("the menu opened only at the lift") | (not reached) | | |

Notes:
- The held-snapshot was taken about 0.07 s after the first sighting, and `perform()` returned at about 3.3 s.
  `study-menu-held-*.png` therefore shows the sheet sliding in while the finger is still down.
- Quick tap → `study.back` seen 0.35 s after the tap call (light and dark).
- `testStudyMenu_holdThenSlide` passes on **both** builds. The SwiftUI version also shows the menu after a 1 s hold
  followed by a slide. Only the timing test tells the two apart.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 015 #1 (amended) | PASS | `ReportUITests` (all 14 non-live) via `openMenu` long press; `study-report-menu-{light,dark}.png`, `study-report-doubletap-text-light.png` |
| 015 #2 | PASS | `testReport_doubleTapTextStillEdits`, `study-tap-doubletap-text-edits-{light,dark}.png` |
| 016 #1 (amended) | PASS | `study-ask-menu-{light,dark}.png` (ReportUITests ask tests) |
| 044 #9 (amended) | PASS | `study-tap-doubletap-area-none-{light,dark}.png` (no menu, still revealed), `study-tap-longpress-area-menu-{light,dark}.png`, `study-tap-doubletap-text-edits-*.png` |
| 044 #10 (amended) | PASS | `study-tap-person-photo-menu-{light,dark}.png` (long press), `study-menu-doubletap-person-{light,dark}.png` (double tap: no menu) |
| 046 #6 (opens while the finger is down) | PASS | `study-menu-held-revealed-{light,dark}.png` at 0.75/0.69 s; `study-menu-revealed-*.png` |
| 046 #7 (hidden; held) | PASS | `study-menu-held-hidden-{light,dark}.png` at 0.70/0.69 s; `study-menu-hidden-*.png`; `study-menu-hold-slide-hidden-light.png` (not revealed) |
| 046 #8 caught up / offline / empty | PASS (menu opens) | `study-menu-caughtup-light.png`, `study-menu-offline-light.png`, `study-menu-empty-light.png` |
| 046 #9 excluded targets | **FAIL** | `study.deck`, `study.add`, `study.rate.good`, `study.back`, `study.front`, `study.retry` open no menu (PASS). **`study.logo`: opened the menu in 3 of 8 runs**. See bug 1 |
| 046 #10 (`study.back` hold opens no menu) | PASS | `study-menu-longpress-back-light.png` |
| 046 #11 person photo long press | PASS | `study-menu-photo-light.png` |
| 046 #12 rating drag | PASS | `testStudyMenu_ratingDragUnchanged`; hold + slide also rates nothing (`study-menu-hold-slide-revealed-light.png`) |
| 046 #13 (amended) double tap never opens | PASS | `study-menu-doubletap-{empty,back,person}-{light,dark}.png`; Transit `study-strip-report-menu-light.png` (mock2) |
| Decision 4: quick tap reveals | PASS | `study-menu-quicktap-revealed-{light,dark}.png` (0.35 s) |
| Decision 5: haptic at open | deferred (not observable in the simulator; review checks the `sensoryFeedback` trigger fires with `.began`) | — |
| VoiceOver "Report" (`reportActionTapped`) | unit (engineer's TestStore tests); VoiceOver UI deferred (`docs/testing.md`) | — |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light and dark (`study-menu-held-*`, `study-menu-doubletap-*`)
- [x] nothing competes with the centred text; the menu sheet sits below the answer (`study-menu-hold-slide-revealed-light.png`)
- [x] no stray field, keyboard or dimming after a double tap (`study-menu-doubletap-empty-light.png`, `-person-dark.png`)
- [x] long text wraps (serendipity's answer on one line, no truncation)
- [ ] Dynamic Type XL: deferred (no accessibility checks for now)

## Bugs
1. **A long press on the caught-up logo sometimes opens the Study menu (046 #9 regression).**
   - Steps: run `scripts/ios-ui-test.sh <run> -only-testing:LaCarteUITests/StudyMenuUITests/testStudyMenu_caughtUp
     -test-iterations 6`. By hand: rate all mock cards → "All caught up" → `study.logo.press(forDuration: 1.0)`.
   - Expected: no menu. The logo has its own gesture (035), and 046 decision 3 excludes it.
   - Actual: `study.menu.settings` shows in 2 of 6 runs (3 of 8 counting the split and mock2 runs): "long press on
     study.logo opened the menu (study.menu.settings)". See `qa/screenshots/046-menu-hold-logo/logs/`.
   - The same test passes 7 of 7 on the old SwiftUI `LongPressGesture().onEnded` build. The UIKit recognizer on the
     centred-message container (`centeredMessage`) now races the logo's own gesture. The logo must win every time:
     its gesture should make the menu's recognizer fail, or the container's recognizer should not begin on the
     logo. The card's children (text, rating buttons, photo) did not race in these runs: `excludedTargets`, offline
     `study.retry`, `personPhoto` and `ratingDragUnchanged` all passed.

## Tooling request
- None blocking. `TouchPath` lives in `MarketingUITests.swift`. It is now shared by `StudyMenuUITests`, so it should
  move to `Support.swift`; that is a tidy-up for QA in a later pass.

## Re-validation (2026-12-06, after fix 1a48b9d and review fix 45aa70e)

Verdict: **PASS** on `fix/menu-hold` at **45aa70e** (bug 1 fixed; no regressions in the affected classes)
Simulator: iPhone 17 Pro / iOS 27. Runs: `qa/screenshots/046-menu-hold-r3-{logo,excl,mock,new}/` (45aa70e),
`qa/screenshots/046-menu-hold-r2-{logo,excl,mock}/` (1a48b9d).

### Iteration counts
| Run | 1a48b9d | 45aa70e |
|---|---|---|
| `testStudyMenu_caughtUp` (logo long press: no menu) `-test-iterations 20` | ✅ 20/20 | ✅ 20/20 |
| `testStudyMenu_excludedTargets` (`study.deck`, `study.add`, `study.rate.good`, `study.back`, `study.front`) `-test-iterations 10` | ✅ 10/10 | ✅ 10/10 |
| `--split` StudyMenu + TapEdit + Report + Transit + Curves (whole classes) | ✅ 46 passed, 4 skipped (`_liveAPI`) | ✅ 48 passed, 4 skipped, 1 failed: the old `holdThenLiftKeepsOwnAction`, a wrong premise, replaced (see below) |
| New: `holdOnTextThenDragRates`, `holdOnTextThenScrolls`, `holdThenLiftNoMenu` `-test-iterations 5` | ❌ drag and scroll (see below) | ✅ 5/5 each |

Before the fix (5b06b17), the logo opened the menu in 3 of 8 runs. On 45aa70e it opened it in 0 of 21 (20 iterations plus the split run).

### Hold timing (`testStudyMenu_holdOpensWhileDown`, lift at 3.0 s: menu first seen)
| Build | hidden light | hidden dark | revealed light | revealed dark |
|---|---|---|---|---|
| 1a48b9d | 0.70 s | 0.72 s | 0.68 s | 0.73 s |
| 45aa70e | 0.74 s | 0.71 s | 0.64 s | 0.66 s |

The menu still opens while the finger is down, at about 0.7 s, as before the fix.

### New tests (ios/LaCarteUITests/StudyMenuUITests.swift, `study-menu` shard, about +50 s)
- `testStudyMenu_holdOnTextThenDragRates`: a still 0.6 s hold on editable `study.back`, then on the revealed
  `study.front` (fresh launch each), then a drag of 0.3 × card width to the right and lift. Expected: the next card
  shows, the counter reads "2 new", no menu and no field. On 1a48b9d it was not rated. On 45aa70e it passes 6 of 6
  (`study-menu-hold-text-drag-rated-light.png`).
- `testStudyMenu_holdOnTextThenScrolls`: on a stub card of about 1,000 characters (basic, so editable), a still 0.6 s
  hold on `study.front`, then a drag 300 pt up. Expected: the card scrolls, stays the same card, and shows no menu
  and no field. `study.front` minY went from 122 to 122 on 1a48b9d, and from 122 to −60.7 on 45aa70e, 6 of 6 times
  (`study-menu-hold-text-scrolled-light.png`).
- `testStudyMenu_holdThenLiftNoMenu`: a 1 s hold then lift on `study.logo` (caught up), on `study.back` and on
  `study.front` opens no menu. ✅ 5/5.
- Baseline check, both on `main` (fd8a5d4) and on 5b06b17, using a throwaway control test outside the repo.
  - The same synthesized drag rates the card with no hold and with a 0.3 s hold. With a 0.6 s hold it does not rate.
  - The same scroll moves the card with no hold and with a 0.3 s hold. With a 0.6 s hold it does not move.
  - So hold-then-drag and hold-then-scroll were blocked on `main` too. 45aa70e fixes behaviour that was older than
    this branch, and the test now guards it.

### Side effect: lifting after a hold on editable text starts no edit
Acceptable. On `main` (fd8a5d4) a 1 s `press` on `study.back` / `study.front` then lift opens no field either
(control run: `backField=false`, `frontField=false`). So this is not a change from 1a48b9d or 45aa70e. Spec 044 defines the edit as a
**tap** (decisions 2–4: a touch that isn't a tap starts no edit), and 046 decision 3 says lifting after a long
press on editable text "is 044's business and isn't asserted here". The same applies to the logo. Spec 035 opens the
curves on a **tap**, and a 1 s hold then lift does not open them, on `main` either. The test asserts only that no
menu opens. The coordinator's first brief expected an edit or the curves on lift; that premise was wrong, so the
test was narrowed.

### Visual check (full screens)
`study-menu-logo-none-light.png` (caught up, no sheet), `study-menu-hold-text-drag-rated-light.png` (next card
"la carte", "2 new", no sheet), `study-menu-hold-text-scrolled-light.png` (end of the answer above the ratings,
chrome in place, no sheet or field). All are edge to edge with nothing stray. Dynamic Type: deferred.

# QA: Widget studied-today mark (spec 024, `todayStudied` row)

Verdict: PASS (real StandBy / tinted Home Screen on a device left for the user)
Date: 2026-12-05 · Simulator: iPhone 17 Pro / iOS 27 · Branch `widget-today-dot` at 97bf891 (main at e445cb7 for the
"unchanged" comparison)
Runs: `qa/screenshots/widget-today-dot-mock/` (XCUITest gallery), `qa/screenshots/widget-today-dot-renders/`
(`WidgetRenders` PNGs of the branch; `main/` = the same renders from main; `diff-vs-main.txt` = per-file pixel diff)
Commands:
- `scripts/ios-ui-test.sh widget-today-dot-mock -only-testing:LaCarteUITests/WidgetUITests`: ✅ 4 passed, 0 failed
  (galleryAllStates, galleryForest, galleryForcedThemes, storedThemeFromSettings; light, dark, forest, forced themes)
- `scripts/ios-test.sh --render -only-testing:ScreenColorTests/WidgetRenders -only-testing:DeckWidgetTests`: ✅ 23 passed
  (incl. the new `StreakGridViewTests.vibrantPunchesTheDotOut` / `fullColorFillsTheDotWithTheAccent`), 74 PNGs
- Same `WidgetRenders` on main (e445cb7): ✅ 68 PNGs, used as the baseline
- No `e2e.sh` run: the change is drawing only (no API or data change); full suite left to CI (UI test scope rule).
- No UI test changes: the existing gallery tests already snapshot every studied-today scenario in every theme.

## Acceptance criteria
Coordinates in points at 3×, `uv run scripts/screen-sample.py --scale 3`. Today = last mark of the grid.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Studied today = the `run` circle (`ink`, solid, Ø 9) | PASS | `dots`: today 9 × 9 pt filled at (139.5, 120.83) small / (338.5, 120.83) medium, same size as the run circle beside it; its ring samples = the run ink: `#1C1C1C` light, `#F2F2F0` dark, `#EEF2EC` forest (`widget-today-dot-mock/widget-{small,medium}-three-{light,dark,forest}.png`) |
| 2 | 3 pt `accent` dot in the centre | PASS | `bbox` inside the circle (bg = ink): ink box 138–141 × 119.33–122.33 = **3 × 3 pt**, centre (139.5, 120.83) = the circle's centre exactly (0 pt offset); medium 337–340, centre 338.5 = circle centre. `at` centre: `#B8325A` light, `#ED6E8C` dark and forest = `Theme.accent` per theme. Same numbers on the `WidgetRenders` PNGs (box 138–141 × 116.33–119.33 around circle centre 139.5, 117.83). |
| 3 | StandBy (`.vibrant`): the dot is a punched-out hole | PASS | `widget-today-dot-renders/widget-{small,medium}-three-vibrant.png`: today is a ring (`dots`: d 8.8, "ring"), hole `bbox` 3 × 3 pt centred at (139.5, 117.83); centre pixel `#1A1A1A` = the tile background at (129.5, 117.83) `#1A1A1A`, i.e. see-through, not a painted colour. Unit test `vibrantPunchesTheDotOut` (alpha < 40 at centre) green. |
| 4 | Tinted Home Screen: only today's accent is `.widgetAccentable()` | PASS (code + render) | `*-three-accented.png`: circle and dot both `.primary` (white) since `ImageRenderer` doesn't apply the system tint; the modifier sits on the 3 pt dot only (StreakGridView.swift). The real tint is left for the user. |
| 5 | Pending today unchanged vs main | PASS | Pixel diff (RGB) of all 68 baseline renders: `nine` and `zero` (today pending) identical in light, dark, forest, small, medium, and `nine-accented` identical. |
| 6 | Every other mark unchanged vs main | PASS | The 36 renders that differ (three, freezes, broken, lone, sixty, sixtyFrozen × small/medium × 3 themes) differ only inside the today mark's 9 × 9 pt box (135–144 × 113.33–122.33 small, 334–343 medium); `twoHundred`, `eightHundred`, `unavailable`, `zero`, `nine` identical. Text, other marks, weeks/months, frozen rings: untouched. |
| 7 | Accessibility (VoiceOver, text size) | deferred | docs/testing.md |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark + forest (`widget-gallery-{light,dark}.png`, `widget-gallery-forest-*.png`)
- [x] accent in a very small amount: the 3 pt dot is the only pink on the tile when today is studied
- [x] the studied-today mark reads as part of the run (same ink, same size) with a distinct centre; the pending ring
      stays clearly different (pink ring over grey fill vs solid ink disc)
- [x] long text / layout: unchanged (diff confined to the today mark)
- [n/a] Dynamic Type XL: deferred

Observation (not a bug, matches the spec): in `.vibrant` the two today states are both "white ring + darker centre"
(pending: 2 pt ring over a grey 35 % fill; studied: 3 pt ring around a 3 pt see-through hole). They are told apart by
the centre (grey disc vs small black hole), which is subtle at StandBy distance; worth a look on the device.

## Left for the user
- Real StandBy on an iPhone (vibrant, including the red night mode): the hole reads as a hole.
- Tinted / clear Home Screen on a device: only the centre dot takes the tint.

## Bugs
None.

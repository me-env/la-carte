# QA: Widget studied-today mark is a plain run dot (spec 024 `todayStudied`, AC 15; spec 047 gallery)

Verdict: PASS (real StandBy / tinted Home Screen on a device left for the user)
Date: 2026-12-06 · Simulator: iPhone 17 Pro / iOS 27 · Branch `fix/widget-plain-today` at 75b253f
Runs: `qa/screenshots/024-plain-today-mock/` (XCUITest gallery), `qa/screenshots/024-plain-today-renders/`
(`WidgetRenders` PNGs incl. `accented` and `vibrant`, plus the two contact sheets
`contact-{small,medium}-studied-vs-pending.png`)
Commands:
- `scripts/ios-ui-test.sh --split 024-plain-today-mock -only-testing:LaCarteUITests/WidgetUITests/{testWidget_galleryAllStates,testWidget_galleryForest,testWidget_galleryForcedThemes,testWidget_galleryLadderStatus}`:
  4 passed, 0 failed (3 shards, 5.1 min)
- `LA_CARTE_RENDER_DIR=… scripts/ios-test.sh --render -only-testing:ScreenColorTests/WidgetRenders`: 1 passed, 92 PNGs
- `scripts/ios-test.sh -only-testing:DeckWidgetTests`: 24 passed (incl. `StreakGridViewTests.fullColorHasNoAccentDot`,
  `vibrantHasNoHole`)
- No `e2e.sh` run: drawing-only change, no API or data path. Full UI suite left to CI (UI test scope rule).
- No UI test changes: the gallery tests already snapshot every studied-today and pending scenario in every theme.

## Acceptance criteria
Today = the grid's last mark: (139.5, 117.83) pt small / (338.5, 117.83) medium in the renders, y 120.83 in the
gallery tile snapshots; sampled at 3× (`screen-sample.py --scale 3 at`, plus a pixel count of accent colours
#B8325A / #ED6E8C within 60 RGB-distance over the whole tile).

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Studied today = a plain `run` circle, no accent centre dot (light, dark, forest) | PASS | Every studied-today scenario (three, freezes, broken, lone, sixty, sixtyFrozen, atRisk, report, newStep) × small/medium: centre pixel = edge pixel (+3 pt) = run ink `#1C1C1C` light, `#F2F2F0` dark/forced-dark, `#EEF2EC` forest; **0 accent pixels** on the whole tile. Same in the gallery snapshots (`024-plain-today-mock/widget-{small,medium}-*-{light,dark,forest,forced-dark}.png`) and the renders. A 4 pt-radius disc around today's centre has exactly 1 colour, same as its left neighbour. |
| 2 | Tinted (`.accented`): plain mark | PASS | `widget-{small,medium}-three-accented.png`: centre = edge = `#FFFFFF`, single colour, identical to the run neighbour. |
| 3 | StandBy (`.vibrant`): no punched hole | PASS | `widget-{small,medium}-three-vibrant.png`: centre = edge = `#FFFFFF` (background `#1A1A1A` beside it), single colour; unit test `vibrantHasNoHole` green. |
| 4 | Pending today unchanged: pink ring over grey fill | PASS | zero, nine, twoHundred, eightHundred: ring `#B8325A` light, `#ED6E8C` dark and forest, centre grey fill (`#D9DAD6` / `#414140` / `#37443D`); in accented/vibrant a white ring over a grey fill (`#464648`). ~360 accent px per tile, as the only pink. |
| 5 | AC 15: at most one accent element per widget, none once studied | PASS | pink pixel counts above: 0 on every studied tile, only the today ring on pending tiles. |
| 6 | 047 status line (gallery `testWidget_galleryLadderStatus`) unaffected | PASS | test green, both families. |
| 7 | Accessibility (VoiceOver, text size) | deferred | docs/testing.md |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark + forest (`widget-gallery-{light,dark}.png`, `widget-gallery-forest-*.png`,
      `widget-gallery-forced-*.png`)
- [x] accent in a very small amount: only the pending ring; a studied tile has no pink at all
- [x] studied today reads as the end of the run (same ink, size, shape as its neighbours); pending stays clearly
      different (ring over grey fill) in every mode, including accented/vibrant (white ring vs solid white disc)
- [x] layout unchanged; text, frozen rings, weeks/months untouched
- [n/a] Dynamic Type XL: deferred

Contact sheets (full widgets + 9× zoom of today and its left neighbour, light / dark / forest / accented / vibrant):
`qa/screenshots/024-plain-today-renders/contact-small-studied-vs-pending.png`,
`qa/screenshots/024-plain-today-renders/contact-medium-studied-vs-pending.png`.

## Left for the user
- Real StandBy (vibrant, night mode) and a tinted / clear Home Screen on the iPhone: `ImageRenderer` doesn't apply the
  system tint, so the renders show the inks, not the tint itself.

## Bugs
None.

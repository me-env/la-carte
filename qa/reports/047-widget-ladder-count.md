# QA: 047 Widget count = Study's counter

Verdict: PASS
Date: 2026-12-06 · Simulator: iPhone 17 Pro / iOS 27 · Build: branch `widget-ladder` @ 16be39d
Runs: `qa/screenshots/047-mock/` (gallery tiles + full-screen gallery, light / dark / forest / forced themes)
Commands:
- `scripts/ios-ui-test.sh --split 047-mock -only-testing:LaCarteUITests/WidgetUITests -only-testing:LaCarteUITests/StudyMilestonesUITests -only-testing:LaCarteUITests/MarketingUITests/testMarketing_1_videoSession`
  ✅ `TESTS: 9 passed, 0 failed, 1 skipped` (the skip is `testStudyMilestones_ladderFromStats_liveAPI`, live-only)
- `scripts/ios-test.sh --render -only-testing:ScreenColorTests/WidgetRenders -only-testing:APIClientTests -only-testing:DeckWidgetTests -only-testing:StudyFeatureTests`
  ✅ `TESTS: 376 passed, 0 failed, 0 skipped`, renders for every scenario × light/dark/forest
- `scripts/e2e.sh`: not run. The widget makes no app-to-API calls that this spec changes (no API change, decision 4 "no new mechanism"). The `_liveAPI` ladder test belongs to 021 and is unaffected.
- Full UI suite: not run locally (CI's job). I ran only the affected classes.

## UI test changes (`ios/LaCarteUITests/WidgetUITests.swift`)
- `scenarios` gains `atRisk`, `report`, `newStep`. Every gallery pass (light, dark, forest, forced themes, stored theme) now
  checks their small and medium tiles (size, background, wallpaper) and saves screenshots of them.
- New `testWidget_galleryLadderStatus`: for small and medium, the tile's label (one element, ends with the status line
  lowercased, spec 024) must end with Study's counter: zero "no cards yet", three "all caught up", nine "8 to review",
  sixty "3 to review", twoHundred "12 to review", eightHundred "4 to review", atRisk "8 at risk", report "8 to review",
  newStep "6 new". Takes about 34 s, in the existing `widget` CI shard.
- No older UI test asserted the widget's count, so there was no old count to change. `MarketingUITests.swift:74`
  (`waitForCounter(app, "5 to review")`) is Study's own counter. `testMarketing_1_videoSession` passes unchanged, and so
  do `StudyMilestonesUITests` (atRiskLadder, normalDay, manyNew), whose `Ladder` now comes from `APIClient`.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `StudyFeature/Ladder.swift` is gone and `APIClient/Ladder.swift` is public. The only change to `LadderTests` in `APIClientTests` is the import line. StudyFeatureTests and APIClientTests pass (376 unit). Study's counter in the UI is unchanged (StudyMilestones and Marketing_1 green). |
| 2 | PASS | Unit test `DeckStatusTests.statusIsStudysCounter` (user's report → `.count(8, "to review")`). UI: `widget-small-report-light.png` and `widget-medium-report-light.png` show "8 to review", not 16. |
| 3 | PASS | `DeckStatusTests` checks the five 021 states (8 at risk, 22 to review, 6 new, 11 new, 8 to review), all green |
| 4 | PASS | `DeckStatusTests.noCardsIsEmpty`, `nothingDueIsCaughtUpEvenWithAnOpenStep`, row d (`reviews 5/5, due 3` → 3 to review), all green |
| 5 | PASS | `DeckStatusTests.studysTopBarMatchesTheWidget` (parameterised over every fixture), green |
| 6 | PASS | DeckWidgetTests green. Screens: the small status line reads "8 at risk" / "8 to review" / "6 new" / "4 to review" / "All caught up" / "No cards yet". The medium hero shows the number with the unit on the detail line (`widget-medium-atRisk-light.png`: "8" / "at risk"). Caught-up and empty tiles are unchanged (`widget-medium-three-light.png` "All caught up / Next at 6:40 PM", `widget-medium-zero-light.png`). |
| 7 | PASS | Unit (`accessibilityText`). UI: tile labels end with the expected status (`testWidget_galleryLadderStatus`). VoiceOver itself is deferred (docs/testing.md). |
| 8 | PASS | Unit (DeckWidgetTests, cached content renders through `status`). UI: `widget-unavailable-*` and `widget-signed-out-*` tiles are unchanged and still checked in every gallery pass. |
| 9 | PASS | `DeckWidgetScenarios.swift` reviewed: eightHundred = due 64, due_new 60, new_today 14, reviews 0/4 → "4 to review" (`widget-small-eightHundred-light.png`). atRisk, report and newStep are added with the stats the spec gives. |
| 10 | PASS | Gallery tiles for both families in light, dark, forest and forced dark: `widget-{small,medium}-{atRisk,report,newStep}-{light,dark,forest,forced-dark}.png`. Regression tiles: `widget-small-eightHundred-*`, `widget-small-three-*`, `widget-small-zero-*`. Renders: `WidgetRenders` writes `widget-{small,medium}-{atRisk,report,newStep}-{light,dark,forest}.png`, which I inspected. "999 to review": no fixture has a 3-digit count, so I measured it. SF Pro 17 pt medium (the small line's `.body.weight(.medium)`) gives 107.3 pt in a 138 pt line (170 − 2 × 16). "All caught up" measures 102.2 pt, and the gallery draws it on one line without shrinking (≈ 100 pt in `widget-gallery-light.png`), so "999 to review" fits on one line at the default size with no scale factor applied. |
| 11 | PASS | `docs/architecture.md` says that `Ladder` (in `APIClient`) drives Study's counter and, through `DeckStats.status`, the widget. The `docs/design-system.md` Widget section says "The status line is Study's counter". |

## Visual review (docs/design-system.md checklist, widget)
- [x] Tile `background` with 22 pt radius on the `surface` wallpaper, light / dark / forest (sampled by the color asserts on every tile)
- [x] The hero number stays `ink`, not pink (decision 5). Only the today dot is pink, as before.
- [x] Layout unchanged from 024. Only the words changed: small line top-leading, medium hero number with the unit underneath.
- [x] No truncation or shrinking on any status line. "8 to review" and "4 to review" are well short of the width; "All caught up" is the longest drawn line, and the 999 measurement is above.
- [ ] Dynamic Type XL: deferred (no text-size checks for now)

## Bugs
None.

## Notes (non-blocking)
- To have a gallery screenshot for the "999 to review" fit instead of a measurement, a fixture with a 3-digit count
  would be needed (for example an existing scenario with `reviews 0/999`). That is a choice for the engineer.

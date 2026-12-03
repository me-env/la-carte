# QA: 041 Card font options (American Typewriter, heavier first letter)

Verdict: **PASS**
Date: 2026-12-03 · Simulator: iPhone 17 Pro / iOS 27 · Browsers: Chromium + WebKit (Playwright)
Tree: branch `qa-041` = main (24ed2ea, spec with the design-critic tuning) + `ios-041` (467bd92) + `web-041` (f20db0b)
Runs: `qa/screenshots/041-mock/` (iOS, light + dark + forest, with recordings), `qa/screenshots/041-web/web/{chromium,webkit}/`
(screenshots are gitignored: local only)

Commands:
- `LACARTE_AGENT=qa scripts/ios-ui-test.sh --split 3 --record 041-mock -only-testing:LaCarteUITests/CardFontUITests`: ✅ 4 passed
- `scripts/web-e2e.sh 041-web card-font.spec.ts`: ✅ 16 passed (2 tests × 390/1440 × light/dark × Chromium/WebKit)
- Regressions, web: `scripts/web-e2e.sh 041-web-full` (whole Playwright suite): ✅ 344 passed, 40 skipped (the suite's usual skips)
- Regressions, iOS (classes touching Study and Settings): `--split 3 041-regress` Study, StudyLengths, StudyLineBreak,
  StudyAnswerAlign, StudyEdit, Settings: 34 passed, 3 skipped (`_liveAPI`), 1 runner crash
  (`SettingsUITests/testSettings_openFromDeckAndClose`, "Crash: LaCarteUITests-Runner", the test runner and not the app). It passed when run again on its own (`041-regress2`).
- AC 2 renders: `scripts/ios-test.sh --render -only-testing:ScreenColorTests/StudyRenders` on main (aeba0b0) and on
  qa-041: **all 313 existing `screen-study-*` renders are byte-identical**. The 16 new `screen-study-style-*` renders
  come from the new `cardStyles()` suite.
- `scripts/e2e.sh` not run: no API or contract change in this spec, so there is no `_liveAPI` flow.

New tests:
- `ios/LaCarteUITests/CardFontUITests.swift` (CI shard `curves-tokens`, ≈ 16 → ≈ 20 min; listed in `rest`'s skips):
  `testCardFont_settingsControlsLiveAndRelaunch`, `testCardFont_study_light`, `testCardFont_study_dark`,
  `testCardFont_study_forest`. Study runs use a stub deck (short, apostrophe, long, CJK + emoji, person) and the launch
  arguments `-cardFont americanTypewriter -cardFirstLetter "<true/>"`. The Settings test taps the real controls and
  puts the stored values back, also on failure (teardown).
- `web/e2e/card-font.spec.ts`: `cardFont_settings_*` and `cardFont_study_*`.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | iOS: `settings.cardFont` (menu "System" / "American Typewriter") and `settings.firstLetter` sit in this order under `settings.theme` (frames asserted). Defaults are System and off. `041-mock/settings-cardtype-default-{light,dark}.png`, `settings-cardtype-menu-*`, `settings-cardtype-*`. Web: `<select>` value `system`, the two options, `role="switch"` unchecked, same order; `041-web/web/*/web-settings-cardtype-default-*`, `web-settings-cardtype-*` |
| 2 | PASS | 313/313 existing Study renders are byte-identical to main. Web: no `data-card-font` and no accent spans with the defaults (asserted). `study-default-short-a-*` (iOS and web) look like today's study screen. The regression classes are green |
| 3 | PASS | The card text is drawn differently from the default (pixel diff on the question and the answer). The rating buttons and toolbar are pixel-identical to the default run. `study-typewriter-short-q/-short-a-*`. Web: the font stack is `"American Typewriter", "Courier New", Courier, monospace`, line height 1.45, the body answer at 19/17, and the chrome keeps the system face (asserted). WebKit and Chromium on macOS draw real American Typewriter (`web-study-typewriter-*`) |
| 4 | PASS | Each word of 3+ graphemes has its first character heavier, in the same colour. The receded question keeps its accent in `recededInk` (8A8A88, sampled). iOS: `study-firstletter-short-a-*`, `study-typewriter-firstletter-long-a-*`. Web asserts the exact accented characters, SF weight +100, and the typewriter accent as the same face with a stroke (`-webkit-text-stroke`) in the same colour. `web-study-typewriter-firstletter-long-a-*` |
| 5 | PASS | iOS: picking the options in Settings changes the Study card without a relaunch (pixel diff). After a relaunch both values and the look are kept, then put back. Web: applies at once, survives a reload, `cardFont`/`cardFirstLetter` are in localStorage. `study-cardtype-applied-*` |
| 6 | PASS | Light, dark and forest (`study-typewriter-firstletter-long-a-forest-dark.png`, `...-person-forest-dark.png`). Ink and receded ink are the theme tokens (sampled) |
| 7 | PASS | The long question leads at the column edge on 3+ lines, and the long answer wraps on the same edge. Nothing is clipped or overlapping (`assertTextsReadable`; web: no overflow, inside the window). `study-typewriter-long-q/-long-a-*`, `web-study-*-long-*` |
| 8 | PASS | "東京 — Tokyo 🗼" / "日本の首都 🇯🇵" draw every glyph (Hiragino/PingFang fallback, colour emoji, no boxes), with and without the accent. Web asserts the accents `T` and `日` ("東京" is 2 graphemes, so no accent; emoji never). `study-typewriter-cjk-emoji(-noaccent)-*`, `web-study-*-cjk-emoji-*` |
| 9 | PASS | The person card's name and description use the font and accent, and the photo is unchanged. `study-typewriter(-firstletter)-person-*`. **The name's `.contentTransition(.interpolate)` still animates** with typewriter + accent: the reveal recording shows it shrinking and receding over ≈ 0.3 s (`041-mock/study-typewriter-firstletter-person-reveal-strip.png`, from `recordings/testCardFont_study_light.mp4` 55.96–56.69 s) |
| 10 | PASS | iOS: the inline field matches the text's height (±2.5 pt), left edge and gap to the question. The glyphs stay put when editing starts (pixel diff, the card's scroll above the keyboard subtracted) and when it ends (frame ±1 pt, < 10 changed points). `study-typewriter-editing-long-a-*`. Web: same face, size and line height; same top and height in and out |
| 11 | PASS | The past card (back-swipe / Back) has the same frames and glyphs as the live card. `study-typewriter-firstletter-past-*`, `web-study-*-past-*` |
| 12 | PASS | Web: ids, keys `cardFont` (`system`/`americanTypewriter`) and `cardFirstLetter` (`true`/`false`). The unknown stored values `comicSans`/`yes` read as the defaults (asserted) |
| 13 | PASS | Web: `textContent` and a selected range of each accented card text equal the original string, on every card. iOS: `study.front`/`study.back` keep their whole label (one element, the accent doesn't split it). The plain-text copy is covered by `CardStyleTests.segmentsJoinBackIntoTheString` |

Cross-platform check (coordinator's request): "I'm in the cell's hat" gives the accents I, t, c, h on both platforms
("in" has no accent; "I'm" counts its inner apostrophe as one of its 3 graphemes). Web asserts it; iOS shows it on
`study-typewriter-firstletter-apostrophe-light.png`. "l’homme" gives l, and "cell's" gives c (web assertion, iOS
`CardStyleTests.apostrophesStayInsideTheWord`).

Switch colour (design-critic round): the knob is #FFFFFF in every state. The on track is #1C1C1C in light and
#8E8E93 in dark (sampled on `settings-cardtype-{light,dark}.png`; web asserts the computed colours).

## Visual review (docs/design-system.md checklist)
- [x] Background edge to edge, light, dark and forest. No default blue tint (the keyboard's Done key is the system keyboard, as before)
- [x] Nothing competes with the card text. The accent reads as a slightly heavier letter, never as random bold
- [x] Circle buttons unchanged (chrome pixel-identical to the default)
- [x] Long text wraps with no truncation (typewriter answers wrap to 5 lines)
- [ ] Dynamic Type / VoiceOver: deferred (docs/testing.md)

## Bugs
None.

Notes (not blocking):
- The Settings test writes the real stored values. Its teardown puts them back. A test killed mid-run (before
  teardown) would leave American Typewriter on for the next suites on that simulator.
- Neither platform's unit tests have "I'm". The Playwright test covers it on the web, iOS only by screenshot.
  Suggest adding `accented("I'm") == ["I"]` to `CardStyleTests` and `cardType.test.ts`.

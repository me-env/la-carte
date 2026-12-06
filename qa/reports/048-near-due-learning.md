# QA: 048 A (re)learning card due within 15 s is shown now

Verdict: PASS
Date: 2026-12-06 · Simulator: iPhone 17 Pro / iOS 27 · Branch `feat/048`
Runs: `qa/screenshots/048-mock/`
Commands: `scripts/api-test.sh` (✅ 1142 passed, 1 skipped), `scripts/ios-ui-test.sh --split 048-mock
-only-testing:` InstantFrame, Refresh, Curves, Study (✅ 26 passed, 0 failed, 4 skipped = `_liveAPI`, 7.4 min, 3 shards),
`scripts/web-test.sh` (✅ 475 vitest, build, lint:design OK), `scripts/ios-test.sh` (✅ 662 passed, 0 failed, 22 skipped).
`scripts/e2e.sh`: not run, the spec puts live/web E2E for the lead out of scope (the live API can't seed a relearning
card due in seconds); AC 1–7 are pytest. Full UI suite: left to CI (local runs cover only the affected classes).

## Tests added
`ios/LaCarteUITests/InstantFrameUITests.swift`, MARK "Spec 048" (same class as spec 040's `LA_CARTE_DUE_IN` tests, so it
stays in its CI shard `rest`, median 17.6 min, + ≈ 1.5 min; no new class, no CI change):
- `testNearDue_relearningShownAtOnce` (AC 11), `testNearDue_relearningCountdownThenCard` (AC 12),
  `testNearDue_reviewKeepsExactDue` (AC 13), each light + dark.

The mock has no request log, so AC 12/13 timing is judged against the app's own countdown: the test reads
`study.nextDue` once (`n` s left at time `read`), then samples `study.front` every 0.1 s. AC 12: the card must be seen
no earlier than `read + n − 1` (the countdown's end) and before `read + n + 14` (the card's due is `next_due + 15`).
AC 13: the card must not be seen before `read + n − 1`.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1–7 | PASS | pytest in `scripts/api-test.sh` (`api/tests/test_learning_lead.py` + updated `test_deck/notes/note_next/rest`), 1142 passed |
| 8 | n/a (review) | code-reviewer's item; `LEARNING_LEAD` seen once in `deck.py` |
| 9–10 | PASS | `InMemoryAPIClientTests` in `scripts/ios-test.sh` |
| 11 | PASS | `study-neardue-card-{light,dark}.png`: "serendipity", "3 to review" at launch; `study.message` never seen from launch to 11 s past the card's display (past its due) |
| 12 | PASS | `study-neardue-countdown-{light,dark}.png`: "All caught up", "Next card in 9 seconds" (≤ 10, so it targets due − 15 s; without the lead it would read ≈ 24). Card seen 9.1 s (light) / 9.2 s (dark) after the 9 s reading, i.e. at the countdown's end, ≈ 15 s before its due: `study-neardue-switched-{light,dark}.png` |
| 13 | PASS | `study-neardue-review-countdown-{light,dark}.png`: review cards due in 10 s are not pulled early, "All caught up" + "Next card in 9 seconds"; card seen 9.2 s / 8.8 s after reading 9 s, i.e. at its due, not before: `study-neardue-review-due-{light,dark}.png` |
| 14 | PASS | Since the merge-base, the branch changes only `api/src/la_carte_api/deck.py`, `InMemoryAPIClient.swift` and `InMemoryAPIClientTests.swift` among code: no change to `DecodingTests`, `StudyFeatureTests`, `DeckWidgetTests`, `web/**` (`decoding.test.ts` included) or API models. `scripts/web-test.sh` green, `scripts/ios-test.sh` green |

Regression (mock): `RefreshUITests` (incl. `testStudy_autoRefreshAtNextDue`), `InstantFrameUITests` (040's
`warmResume`, `dueWhileOpen`, `coldLaunchRestored`), `CurvesUITests` (10 tests), `StudyUITests` (5 tests): all pass.

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (all 10 screenshots)
- [x] nothing competes with the centered text, no default blue tint
- [x] circle buttons aligned (menu, add, counter pill unchanged)
- [x] long text wraps, no truncation (single-word fronts; subtitle on one line)
- [ ] Dynamic Type XL: deferred (no accessibility checks for now)

No new screen or state; the screens match the existing `study-card` / `study-caughtup` look.

## Notes
- The spec's screen list writes the subtitle as "Next card in … sec."; the app renders "Next card in 9 seconds"
  (existing `nextDueText`, unchanged by 048). Not a bug of this spec.

## Bugs
None.

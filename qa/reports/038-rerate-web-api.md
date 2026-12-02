# QA: 038 Re-rate a past card — web (038c) + API (038a)

Verdict: PASS (web + API scope; iOS 038b, ACs 7–19, gets its own QA)
Date: 2026-12-02 · Chromium + WebKit (Playwright), branch `rerate` @ 289a73d
Runs: `qa/screenshots/038-web/web/{chromium,webkit}/`, full web suite `qa/screenshots/038-web-full/`
Commands: `scripts/web-e2e.sh 038-web rerate.spec.ts` (✅ 18 passed, 2 skipped by design),
`scripts/web-e2e.sh 038-web-full` (✅ 311 passed, 33 skipped by design), `scripts/api-test.sh` (✅ 977 passed),
`scripts/web-test.sh` (✅ format, lint, svelte-check, vitest 344 passed, build, lint:design)

New tests: `web/e2e/rerate.spec.ts`. The REST checks run against the real local API `web-e2e.sh` starts (fresh DB,
fake sign-in, PAT); `scripts/api-live-check.sh` only compares the deployed build hash, so it doesn't apply here.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | pytest (`scripts/api-test.sh`, 977 passed) |
| 2 | PASS | pytest; plus live REST: `rerate_api` (good → PUT again ends with the same `state` and due−last_review interval as a fresh card rated `again` once, `last_review` unchanged) and `rerate_flow` (same check on the card re-rated from the UI) |
| 3 | PASS | pytest; plus live: `/stats` `reviewed_today` identical before and after the UI re-rate (`rerate_flow`) |
| 4 | PASS | pytest; plus live `rerate_api`: 409 `{"detail":"This review can no longer be changed"}` with no review (card unchanged) and with `reviewed_at` 5 s off (card unchanged); 0.5 s off accepted; 422 bad rating / missing `reviewed_at`; 404 unknown, deleted and another user's card. 24 h age and pre-038 rows: pytest only (can't be produced live without clock/DB surgery) |
| 5 | PASS | pytest (MCP `review_card(replace_last=true)`); not exercised over live `/mcp` |
| 6 | PASS | pytest (`review_replaced`, no `review_rated`) |
| 7–19 | n/a | iOS (038b), separate QA |
| 20 | PASS | `rerate_flow` (both browsers): `study.previous` absent before any rating (also after reveal, `B` does nothing); appears after rating, accessible name "Previous card"; click → `study.pastCard` with front + back and `study.rated` "Rated Got it"; `Esc`, key `3` and the `study.rate.good` button each return to the live card with no request; `study.rate.again` sends exactly one `PUT /cards/<id>/review` `{rating: "again", reviewed_at}` (= the review's time, < 1 s) and returns to the live card; `B` again reads "Rated Forgot"; rating the next card, `B` twice walks back through both. `rerate_shortcutsSheet`: `?` lists `B` "Previous card". vitest: `studyStore.test.ts`, `StudyView.test.ts`, `api.test.ts` |
| 21 | PASS | vitest 344 passed; full web E2E incl. `study.spec.ts` (✅ 311 passed, 33 skipped by design) |

Also checked (decisions 1, 4, 5, 11):
- Re-rate from "All caught up" (`rerate_fromCaughtUp`): Back shown on caught up, "Rated Easy", `1` sends PUT, the card is rescheduled < 15 min.
- Failures (`rerate_failures`, PUT routed): 500 → stays on the past card, `study.reportNotice` "Couldn't change the rating"; 409 → back to live, same notice, the entry leaves the stack (`study.previous` gone).
- No browser-history entry: URL and `history.length` unchanged by Back.
- The queue continues after a re-rate (next card rates normally, Back/Back reaches both entries).

## Screens (light + dark, 390 × 844 and 1440 × 900, 2×; WebKit light)
- `web-study-revisit-{390,1440}-{light,dark}.png`: past card, receded question + answer, row echoes the given side
  (Got it semibold, others secondary), "Rated Got it" centred in the bar.
- `web-study-revisit-caughtup-*`: the last card revisited from caught up, "Rated Forgot", Back icon left of the label.
- `web-study-front-afterrating-*`, `web-study-caughtup-afterrating-*`: live screens with the Back icon.

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark
- [x] nothing competes with the centred text, no default blue tint (Back is the ink icon button, same as Cards/Add)
- [x] icon buttons aligned, 44 px; the bar's text stays centred (spacer balances Back)
- [x] text wraps, no truncation
- deferred: text size / screen reader checks (docs/testing.md)

## Bugs
None.

## Notes
- Back (and `B`) is ignored while a rating is in flight; the test waits for the next card before pressing `B`. Consistent with decision 4 / AC 10's spirit, not a bug.

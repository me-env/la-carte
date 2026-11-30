# QA: 034 Web app, phase 0 (browser side) + phase 1 (sign-in and Study)

Verdict: **PASS**
Date: 2026-11-30 · Branch `web-app` at f33757d (web-app.md §11 design fixes included) · Playwright 1.65.1, Chromium (new
headless) and WebKit 27.2, macOS
Run: `qa/screenshots/034-phase1/web/{chromium,webkit}/` (126 PNGs, 2× device scale), logs `qa/screenshots/034-phase1/logs/`
Commands: `scripts/web-e2e.sh 034-phase1` ✅ (76 passed, 8 skipped by design: WebKit screenshot combos the spec doesn't
ask for, and AC 17's clipboard test, Chromium only per spec), `scripts/web-test.sh` ✅ (format, eslint, svelte-check,
133 vitest, build, lint:design).
iOS suites not run: this feature touches no iOS code (local runs cover affected classes only; CI runs the full suite).

## Phase 0, end to end in a real browser
| # | Result | Evidence (test) |
|---|---|---|
| A5 cookie flags | PASS | `session_cookieFlags`: `Set-Cookie: lc_web=lc_rt_…; HttpOnly; SameSite=Strict; Path=/oauth/session; Max-Age=7776000`, no `Secure` on loopback; the browser stores exactly one cookie with those flags; `/cards/due` carries no cookie |
| A8 Origin rejection | PASS | `session_originRejected`: all three routes × {no Origin, `http://evil.example`, `localhost` instead of `127.0.0.1`, trailing `/`} → 403, no `Access-Control-Allow-Origin`; the cookie value is unchanged after; a real cross-origin page (another port of 127.0.0.1, so same-site and the cookie IS sent) posting `/oauth/session/refresh` is refused and rotates nothing; the session still reloads signed in |

## Phase 1 acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `signIn_screen` (Apple above Google, both 44 px, empty error slot, Privacy → `/privacy`, exactly 3 controls); `web-signin-idle-*` |
| 2 | PASS | `signIn_googleFlow`: Google shows `aria-busy` + spinner while Apple is disabled, goes through the real `/authorize` → callback → `/app/callback`, lands on `/app/` with no `code`/`state`; sessionStorage empty after |
| 3 | PASS | `signIn_notAllowed` (allowlist API → "This account can't be used yet."), `signIn_stateMismatch` (forged state → "Couldn't sign in. Try again.", no `POST /oauth/session` sent); other codes: unit |
| 4 | PASS | Every test runs under an automatic guard (CSP `securitypolicyviolation` listener + console errors + page errors) in both browsers: zero. The guard is proven live by `guard_sanity` (a `data:` image is caught). Allowed lines, each listed in its test: the browser's own "Failed to load resource" log for the signed-out start's 401 refresh, the 403s of the Origin test, the aborted `/cards/due` of the offline test, the 404 photo of the broken-photo test |
| 5 | PASS | `signIn_googleFlow`: reload and a second tab stay signed in; local/sessionStorage, `document.cookie` and the URL hold neither the access token (read from the exchange response) nor the refresh token |
| 6 | PASS | `session_twoTabsRefreshAtOnce`: two tabs, clock moved 61 min, both reload at once → two refreshes, both 200, both tabs still on Study; both then reload signed in (family alive) |
| 7 | PASS (unit) | vitest `session`/`studyStore`; offline-not-signed-out also in `study_offline` |
| 8 | PASS | `study_fullFlow` (counter "15 new", only "15" in accent); tiers and axis visible in `web-study-front-*` (short, centred) and `web-study-long-*` (2 lines, centred) |
| 9 | PASS | `study_revealKeepsQuestionInPlace_390/_1440`: question box identical after Space and Enter, colour = `text-ink-receded`; person photo box identical after reveal (`study_person`) |
| 10 | PASS | `study_buttons_390` (Forgot · Got it), `_719` (still two), `_720/_768/_1440` (Forgot · Hard · Got it · Easy, left to right) |
| 11 | PASS | `study_fullFlow` posts the expected rating for 1/2/3/4 and ←/↓/→/↑ (and the buttons); `study_ratingBeforeRevealDoesNothing` (all eight keys + Ctrl+3: no request); `study_buttons_390`: holding ↓/↑ relabels Forgot→Hard / Got it→Easy, the release rates, and neither button moves (§11 fix 12) |
| 12 | PASS | `study_fullFlow`: each rating shows the next card question-only, counter counts down, "15 new done" in `study.milestoneNotice` |
| 13 | PASS | `study_keyHints_mouse` (1440: Space, then 1 2 3 4; 640: ← →; 599: none); `study_keyHints_touch_390/_768` (`hasTouch`: no caps before or after reveal), both browsers |
| 14 | PASS | `study_milestones`: popover with `study.milestone.new` "15 new 0/15"; Esc and an outside click close it; `web-study-milestones-*` |
| 15 | PASS | `study_person` at 1440 × 800: photo + hint, then name + description, both above the rating row; `study_brokenPhoto`: one silent `broken_photo` report, card skipped |
| 16 | PASS | `study_report`: R before reveal does nothing; after, the seven iOS titles; Drop → "Reported", card leaves (server agrees); Other → comment focused, Report disabled when blank/whitespace, sends; `study_doubleClickBeforeReveal` (double-click after reveal opens it); `web-study-report-*` (bottom sheet < 720, centred ≥ 720) |
| 17 | PASS | `study_ask` (Chromium): clipboard holds the prompt with question and answer, Claude's `?q=` URL opens in a tab with `window.opener === null`, "Copied"; card stays |
| 18 | PASS | `study_inlineEdit`: E → `study.frontField` focused in place (≤ 2 px), Esc cancels, Enter saves (`/cards/due` returns the new text), double-click on the answer edits the back; `web-study-edit-*` (keys hint "Enter to save · Esc to cancel" with a keyboard, empty slot on touch) |
| 19 | PASS | `study_fullFlow` (All caught up, `study.logo`, "Next card in …"), `study_emptyDeck` (empty API), `study_offline` (+ retry recovers); loading mark: unit only |
| 20 | PASS (unit) | vitest fake-clock tests |
| 21 | PASS | `study_phase1Keys`: no `study.deck`/`study.add`, D/N change nothing, `?` opens the shortcuts list, Esc closes, keys work after |
| 22 | PASS | `study_motion_reduced` vs `_full`: shortcuts sheet and report menu `fade-in` instead of `sheet-in`, launch mark no animation (fade-in when not reduced); answer fade and colour transition stay |
| 23 | PASS (partial) / deferred | testids present for every element used above; `signIn_tabOrder` (Tab, or Option+Tab in WebKit, reaches Apple → Google → Privacy with a visible ring). Accessible names / screen-reader checks: deferred (project rule) |
| 24 | PASS | `scripts/web-test.sh` green |
| Regression: double-click before reveal | PASS | `study_doubleClickBeforeReveal`: reveals, no report menu (both browsers) |

## Visual review (full screens, both schemes, 390 / 768 / 1440)
Opened: study front/revealed (1440 light, 390 forest), person front (390 dark) and revealed (1440 light, WebKit 390
light), long (768), report (390 light, 1440 dark), report-other (390 dark), shortcuts (768 dark), milestones (768),
edit (390, 1440), caught up (390), empty (WebKit 390), offline (768 dark), sign-in idle (WebKit 1440) and error
(390 dark).
- [x] Background edge to edge, light, dark and forest; nothing competes with the card text; accent only on the
  counter's number and the caret.
- [x] Question recedes on reveal, answer in ink one tier below; long question wraps (2 lines, centred), no truncation.
- [x] Person card: photo capped, name and description clear of the row at 1440 × 900 and 1440 × 800 (coordinator's
  check), photo doesn't move on reveal.
- [x] Report sheet at the bottom on a phone (rating row visible through the gap: accepted in §11), centred from 720,
  no group shadows.
- [x] Sign-in: Apple black on light / white on dark, Google outline, one-line error slot, Privacy under it.
- Text size / Dynamic Type equivalents: deferred.
Design-lead / design-critic still judge these renders against the mockups (spec 034 Phases).

## Bugs
None.

## Notes for the engineer (not failures)
1. A key pressed in the same instant as the Esc that closes a `<dialog>` (shortcuts, What's wrong?) is ignored:
   `open` turns false at once but the `close` event, which clears `shortcutsOpen` / `isReportCommentShown`, comes a
   task later. Not reachable by a person (needs < 1 ms between keys); the tests wait 100 ms.
2. The milestones popover reads "15 new 0/15" while the counter reads "3 new" (3 cards in the deck): that is 021's
   rule (counter = min(left in step, due new)), same as iOS.

## Setup notes
- `@playwright/test` 1.65.1 added to `web/package.json` (exact pin) with the `e2e` script; `web/playwright.config.ts`;
  web-engineer owns the file, this is the agreed e2e addition.
- `scripts/_e2e-seed.sh` now holds the owner seed for both `e2e.sh` and `web-e2e.sh` (spec decision 4).
- `docs/testing.md`: new "Web app E2E (Playwright)" section.

Tooling request: the external SSD (`$LA_CARTE_SCRATCH`) hung during this run: an `ls` of
`<ssd>/la-carte/ms-playwright` never returned (uninterruptible), and Playwright's browser install and WebKit launches
from it stalled, failing every test at 10 s. `web-e2e.sh` now probes the scratch disk with `bounded` before using it;
dev-velocity may want the same probe in `_ios-env.sh`, and to check the SSD. Browsers for this run came from
`PLAYWRIGHT_BROWSERS_PATH=0` (in `web/node_modules`).

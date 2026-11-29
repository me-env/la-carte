# QA: release-accounts (030a–h, 032a combined)

Verdict: FAIL (not fully validated: the regression run hit stuck simulators again; no product bug found)
Date: 2026-11-30 (rerun after the Mac reboot) · Simulator: iPhone 17 Pro / iOS 27 · Branch `release-accounts` @ 8718d14 + this commit
Runs: `qa/screenshots/030d-mock/`, `qa/screenshots/030d-mock-cap/`, `qa/screenshots/release-accounts-e2e/`,
`qa/screenshots/release-accounts-regression/` (empty, see Blocker), `qa/screenshots/release-accounts-web/`
Commands (rerun 2026-11-29/30, `LACARTE_AGENT=qa-validator`):
- `scripts/api-test.sh`: ✅ exit 0 (earlier run: ruff clean, 481 passed, `api-fake-signin.sh` self-check OK)
- `scripts/ios-ui-test.sh 030d-mock -only-testing:LaCarteUITests/AccessTokensUITests`: exit 65.
  `testAccessTokens_listCreateCopyDoneRevoke` ✅ passed (light + dark). `testAccessTokens_capMessage` ❌, a **test bug**:
  it counted all 19 rows, but the List is lazy, so rows below the fold aren't in the accessibility tree. All 16
  creations had succeeded (each showed its value). Fixed: the test now checks that the newest row, `t16`, comes
  first, and after the 422 that it is still first and that no "one too many" row appears.
- `scripts/ios-ui-test.sh 030d-mock-cap -only-testing:…/testAccessTokens_capMessage` (after the fix): ✅ exit 0, passed.
- `scripts/e2e.sh release-accounts-e2e`: ✅ exit 0. `fake sign-in OK: app tokens → personal access token → /me`, then
  11/11 live tests passed (Activity, Deck ×2, Notes ×2, Report, StudyEdit, StudyMilestones, Study ×2, Theme).
- `scripts/ios-ui-test.sh --split release-accounts-regression` (SignIn, Settings, Deck, Study, Theme, Launch; 56 tests,
  5 shards): ❌ infra, exit 1. All 5 shards: "no progress for 15 min (process tree used <1 s CPU)", killed by the
  stall guard; the retry was terminated. 0 tests ran. Afterwards `simctl list` showed `iPhone 17 Pro`, `la-carte-ui-2`
  … `la-carte-ui-5` stuck in "Shutting Down" and `iPhone 17` in "Booting". I stopped there, as instructed.
- `scripts/web-render.sh` (36 renders) + 6 consent renders: ✅ exit 0, 0 overflow/broken images.
  `design-review.py --mode web` on all 42: ✅ exit 0, no FAIL (INFO only).

## What this commit adds
- `ios/LaCarteUITests/AccessTokensUITests.swift` (030d AC 1, 2, 4, 5, 6, 8, mock, light + dark):
  - `testAccessTokens_listCreateCopyDoneRevoke`: the list (3 rows, no Widget row; Created / Last used / Never used /
    Expires). The form (Create disabled when the name is empty, default 90 days, Cancel adds nothing). Create
    "deploy bot" with a 30-day expiry. Token Created (`lc_pat_mock…`, the warning line, Copy → "Copied"), then Done:
    the new row comes first and shows no value. Back and reopen: still no value. Revoke by swipe (laptop script) and
    by context menu (CI).
  - `testAccessTokens_capMessage`: creates 16 tokens (20 with the Widget token), then the 21st gets "You have 20
    tokens. Revoke one first." and the form stays open. (Rerun fix: it checks the newest row instead of counting
    rows, because the List is lazy.)
  - Snapshots: `tokens-list`, `tokens-new`, `tokens-expiry-menu`, `tokens-created`, `tokens-copied`,
    `tokens-list-after-create`, `tokens-revoke-swipe`, `tokens-revoke-menu`, `tokens-list-after-revoke` (light + dark),
    `tokens-cap` (light).
- `ios/LaCarteUITests/SettingsSupport.swift`: `assertNoServerUI` now allows the label "Access Tokens" (030d puts the row
  in Settings). Before, any label containing "token" failed `testSettings_accountSectionAndDelete`.
- `scripts/e2e.sh` (030b AC 18): the main API runs with `LA_CARTE_IDENTITY_PROVIDER=fake
  LA_CARTE_FAKE_EMAIL=e2e@example.com` (placeholder owner) and no static token. `TOKEN=$(scripts/api-fake-signin.sh
  "$LA_CARTE_API_URL")` signs in over HTTP (PKCE, `la-carte-ios`) and mints the PAT. That PAT seeds the deck and is the
  UI tests' `LA_CARTE_API_TOKEN`. The empty and activity APIs start afterwards and import the same PAT as their owner's
  token (`LA_CARTE_API_TOKEN` on a fresh database), so one token reaches all three. Each API must pass `/health`, and
  the PAT must read `/me` on both other APIs, before the UI step. Locks and scratch are unchanged: still one
  `ios-ui-test.sh` call, which takes its own locks, and the `mktemp` database dir is removed by the trap.

## Acceptance criteria
| Spec · # | Result | Evidence |
|---|---|---|
| 030d · 1, 2, 4, 5 (UI half) | PASS | `030d-mock/tokens-list`, `-new`, `-expiry-menu`, `-created`, `-copied`, `-list-after-create`, `-revoke-swipe`, `-revoke-menu`, `-list-after-revoke` (light + dark) |
| 030d · 3, 7 | unit (engineer's TestStore/Decoding tests) | — |
| 030d · 6 (UI half: cap message) | PASS | `030d-mock-cap/tokens-cap-light.png`: "You have 20 tokens. Revoke one first." under the form, which stays open, no value shown |
| 030d · 8 `tokens-list`, `tokens-created` light + dark | PASS | `030d-mock/tokens-list-{light,dark}.png`, `030d-mock/tokens-created-{light,dark}.png` |
| 030b · 18 live e2e | PASS | `e2e.sh` exit 0: `fake sign-in OK…`, 11/11 live tests, `release-accounts-e2e/` |
| 030g · 1–5 | PASS (pytest, `scripts/api-test.sh` exit 0) | 481 passed |
| 030g · 6 | manual (manager + user, deployed server) | — |
| 030h web pages | PASS | `release-accounts-web/*.png`, design-review exit 0 |
| Consent page (030g, production Google setup) | PASS | `release-accounts-web/consent-{320,390,1280}-{light,dark}.png` |
| Privacy log wording | PASS | curl `/privacy`: "Server logs: … They are rotated automatically: only the newest few megabytes are kept." and "How long: … server logs until rotated out. Server backups are kept up to 30 days" (no 30-day log claim; matches 030h) |
| 030a · 10 `DELETE /me` app-only | PASS (curl, fresh fake-provider API) | PAT → **403**, `GET /me` with that PAT still 200 (nothing deleted); app access token → **204**, then the PAT gets 401 |
| Regression (030c/f sign-in, settings, deletion, deck, study, theme, launch) | NOT RUN (infra: stuck simulators, see Blocker) | `--split` exit 1, 0 tests ran |

## Visual review
Web (looked at full pages):
- [x] Consent at 390 light and dark, and at 1280 light: centred block, masked app icon, black/white Apple button,
  outlined Google button with the official multicolour G, client name in bold, redirect host shown. The Google
  button's border has enough contrast on both backgrounds. design-review passes contrast and gaps.
- [x] Landing 1280 dark: logo, App Store badge, two phone stills and the widget, feature lines, "How it works"
  diagram with the "encrypted at rest" chip, footer. Nothing overflows.
- [x] Support 390 light: clear headings, the email is a link, footer links.
- [x] Privacy 390 light: full page rendered. Text checked through curl rather than by eye: at 2x the image comes
  down to 188 px wide.
iOS (full screens, `030d-mock/` and `030d-mock-cap/`):
- [x] `tokens-list` light + dark: inset grouped list on the app's warm background (light) and near-black (dark). Name
  in primary, Created / Last used or Never used / Expires lines in secondary. Claude Desktop has no Expires line. The
  footer explains tokens. Glass back and + buttons. Nothing clipped, readable contrast in both modes.
- [x] `tokens-created` light + dark: "Token Created" sheet with only Done, the value in monospace and wrapped across
  two lines without clipping, a Copy row, and "You won't see this token again." in secondary.
- [x] Contact sheet (`030d-mock/contact-sheet.png`): the expiry menu (Never / 30 / 90 / 1 year), the form with
  Create greyed out while the name is empty, Revoke on swipe (red) and in the context menu, and the lists after
  create and revoke all look consistent in light and dark.
- [x] `tokens-cap-light`: the message is under the form in primary text and Create stays enabled.

## Bugs
None blocking. Minor (API, not in any AC):
1. **`DELETE /me` with a PAT answers with the wrong 403 message.** Steps: a fake-provider API → `scripts/api-fake-signin.sh
   <url>` → `curl -X DELETE <url>/me -H "Authorization: Bearer <PAT>"`. Expected: a 403 about deletion, e.g. "Delete
   your account from the la-carte app". Actual: `{"detail":"Create access tokens from the la-carte app"}` (the
   `POST /me/tokens` message; `api/src/la_carte_api/auth.py:274`, used for both). An agent that calls it gets told to
   create tokens. Status code and the no-deletion behaviour are correct.

## Blocker (infra, for the manager / dev-velocity)
2. **The simulators got stuck again during the 5-shard regression run.** After the reboot, single-simulator runs
   worked (030d mock and the cap rerun on 1 sim; e2e). The `--split` run (5 pool sims) made no progress for 15 min on
   any shard, and the stall guard killed all five. Afterwards `iPhone 17 Pro` and `la-carte-ui-2..5` were "Shutting
   Down" and `iPhone 17` was "Booting". So the hang looks tied to booting or shutting down several simulators at once
   (5 shards plus whatever else holds the pool). Still to run once the service is healthy:
   `scripts/ios-ui-test.sh --split release-accounts-regression -only-testing:LaCarteUITests/{SignIn,Settings,Deck,Study,Theme,Launch}UITests`
   (or without `--split`, on one simulator, which worked today).

Tooling request: `scripts/unstick.sh` doesn't detect simulators stuck in "Booting" or "Shutting Down" (or a `ps` that
hangs on `launchd_sim`). It should flag a device that stays in either state past ~3 min as "reboot needed / restart
CoreSimulatorService". Also, `ios-ui-test-split.sh` waits 15 min before noticing a shard that never booted; a boot
check of ~3 min per shard would fail fast and could fall back to fewer shards.

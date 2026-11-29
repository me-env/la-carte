# QA: release-accounts (030a–h, 032a combined)

Verdict: FAIL (not validated: every simulator run was refused by the simulator service; no product bug found)
Date: 2026-11-29 · Simulator: iPhone 17 Pro / iOS 27 · Branch `release-accounts` @ 06e9a1f + this commit
Runs: `qa/screenshots/030d-mock/`, `qa/screenshots/release-accounts-e2e/`, `qa/screenshots/release-accounts-regression/`,
`qa/screenshots/release-accounts-web/`
Commands:
- `scripts/api-test.sh`: ✅ exit 0 (ruff clean, 481 passed, `api-fake-signin.sh` self-check OK)
- `scripts/ios-ui-test.sh 030d-mock -only-testing:LaCarteUITests/AccessTokensUITests`: ❌ infra, twice. The UI test
  target **built** (build-for-testing passed, so the new tests compile). Run 1: exit 124, the stall guard killed it
  after 15 min, `Mach error -308 (ipc/mig) server died`. Run 2: exit 65, `Failed to prepare device 'iPhone 17 Pro' …
  Timed out trying to boot simulator after waiting 60.00s`. No test ran.
- `scripts/e2e.sh release-accounts-e2e`: ❌ infra, exit 65. The new setup worked (`fake sign-in OK: app tokens →
  personal access token → /me`, all three APIs healthy, the PAT reads `/me` on each). The UI step failed with
  `la-carte-ui-2 … Timed out trying to boot simulator`. No test ran.
- `scripts/ios-ui-test.sh --split release-accounts-regression` (SignIn, Settings, Deck, Study, Theme, Launch): ❌
  infra, exit 1: `listing the tests failed: … la-carte-ui-3 … Timed out trying to boot simulator`.
- `scripts/web-render.sh` (36 renders) + 6 consent renders: ✅ exit 0, 0 overflow/broken images.
  `design-review.py --mode web` on all 42: ✅ exit 0, no FAIL (INFO only).
- `scripts/unstick.sh --dry-run`: "0 stuck, reboot needed: no". It misses this state, see Tooling request.

State at 23:28: `iPhone 17 Pro` (42891DD3…), `la-carte-ui-2` (C2042609…) and `la-carte-ui-3` (942E65F3…) had been
"Booting" in `simctl list` for 15+ minutes. `ps -p <launchd_sim pid>` hung, which points to a process stuck in the
kernel. Another checkout's run (`la-carte-wt/app-store-shots`, `_sim-pool.sh`, iPhone 17 Pro Max) was on the pool at
the same time. The next agent needs a working simulator service, probably after a reboot.

## What this commit adds
- `ios/LaCarteUITests/AccessTokensUITests.swift` (030d AC 1, 2, 4, 5, 6, 8, mock, light + dark):
  - `testAccessTokens_listCreateCopyDoneRevoke`: the list (3 rows, no Widget row; Created / Last used / Never used /
    Expires). The form (Create disabled when the name is empty, default 90 days, Cancel adds nothing). Create
    "deploy bot" with a 30-day expiry. Token Created (`lc_pat_mock…`, the warning line, Copy → "Copied"), then Done:
    the new row comes first and shows no value. Back and reopen: still no value. Revoke by swipe (laptop script) and
    by context menu (CI).
  - `testAccessTokens_capMessage`: creates 16 tokens (20 with the Widget token), then the 21st gets "You have 20
    tokens. Revoke one first." and the form stays open.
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
| 030d · 1, 2, 4, 5 (UI half) | NOT RUN (infra) | test written and compiles; no result |
| 030d · 3, 6, 7 | unit (engineer's TestStore/Decoding tests); 6's UI half is NOT RUN | — |
| 030d · 8 `tokens-list`, `tokens-created` light + dark | NOT RUN (infra) | no screenshots |
| 030b · 18 live e2e | PARTIAL: the API half passes, the UI half was NOT RUN | `e2e.log`: `fake sign-in OK…`; UI: boot timeout |
| 030g · 1–5 | PASS (pytest, `scripts/api-test.sh` exit 0) | 481 passed |
| 030g · 6 | manual (manager + user, deployed server) | — |
| 030h web pages | PASS | `release-accounts-web/*.png`, design-review exit 0 |
| Consent page (030g, production Google setup) | PASS | `release-accounts-web/consent-{320,390,1280}-{light,dark}.png` |
| Privacy log wording | PASS | curl `/privacy`: "Server logs: … They are rotated automatically: only the newest few megabytes are kept." and "How long: … server logs until rotated out. Server backups are kept up to 30 days" (no 30-day log claim; matches 030h) |
| 030a · 10 `DELETE /me` app-only | PASS (curl, fresh fake-provider API) | PAT → **403**, `GET /me` with that PAT still 200 (nothing deleted); app access token → **204**, then the PAT gets 401 |
| Regression (030c/f sign-in, settings, deletion, deck, study, theme) | NOT RUN (infra) | — |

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
- iOS screens: not reviewed, no screenshots (infra).

## Bugs
None blocking. Minor (API, not in any AC):
1. **`DELETE /me` with a PAT answers with the wrong 403 message.** Steps: a fake-provider API → `scripts/api-fake-signin.sh
   <url>` → `curl -X DELETE <url>/me -H "Authorization: Bearer <PAT>"`. Expected: a 403 about deletion, e.g. "Delete
   your account from the la-carte app". Actual: `{"detail":"Create access tokens from the la-carte app"}` (the
   `POST /me/tokens` message; `api/src/la_carte_api/auth.py:274`, used for both). An agent that calls it gets told to
   create tokens. Status code and the no-deletion behaviour are correct.

## Blocker (infra, for the manager / dev-velocity)
2. **The simulators don't boot, so no UI test can run.** `iPhone 17 Pro`, `la-carte-ui-2` and `la-carte-ui-3` stay
   "Booting" for 15+ min, `ps -p <their launchd_sim>` hangs, and xcodebuild gives up after 60 s (exit 65) or the stall
   guard kills the run (exit 124, "server died"). `unstick.sh` reports nothing. Likely a reboot (user) or a
   CoreSimulatorService restart once nothing is booted. Then rerun, in this order:
   `scripts/ios-ui-test.sh 030d-mock -only-testing:LaCarteUITests/AccessTokensUITests`, `scripts/e2e.sh
   release-accounts-e2e`, and the `--split` regression run above.

Tooling request: `scripts/unstick.sh` doesn't detect simulators stuck in "Booting" (or a `ps` that hangs on
`launchd_sim`). It said "reboot needed: no" while three devices had been booting for 15 min and every run failed. It
should flag a device that stays "Booting" past ~3 min as "reboot needed / restart CoreSimulatorService".

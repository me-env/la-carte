# QA: 034 Web app, phase 3 (Settings and access tokens)

Verdict: **PASS**
Date: 2026-11-30 · Branch `web-app-3` at 49b479d (ea9b48b phase 3; 3b1b174 token expiry defaults to Never, user;
49b479d code review follow-ups + design §13: delete-failure alert, Revoke confirm, token row copy, Back blocked while a
token is shown, sign out stops Study) · Playwright, Chromium (new headless) and WebKit, macOS, real API with the fake
provider.
Runs: `scripts/web-e2e.sh 034-phase3` ✅ 169 passed, 17 skipped by design (phases 1–3 together; skips = WebKit
screenshot combos the spec doesn't ask for, and the two Chromium-only clipboard tests); `scripts/web-e2e.sh
034-phase3-rerun e2e/settings.spec.ts` ✅ 29 passed, 1 skipped (no flake); `scripts/web-test.sh` ✅ (format, eslint,
svelte-check, 269 vitest, build, lint:design).
Screenshots: `qa/screenshots/034-phase3/web/{chromium,webkit}/` (2×, full window; logs in `logs/`).
Tests: `web/e2e/settings.spec.ts` (functional, ACs 36–45), `web/e2e/settings-screens.spec.ts` (screenshots);
`helpers.ts` gained `User.access` + `asApp()` (the first-party token `POST /me/tokens` requires, to seed tokens).
AC 43 is checked against the amended default **Never** (spec 96e8896). iOS suites not run (no iOS code touched).

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 36 | PASS | `settings_groups` (both engines): `deck.settings` → `/app/settings`; ids laid out top to bottom in §5's order; group titles exactly Account, Connect an AI App, Appearance, Ask AI; both footers; `settings.privacy` → `/privacy`; `settings.back` and the browser's Back return to `/app/cards`. Account line = `/me` email (the API lowercases it) + "Signed in" (the fake provider is neither Google nor Apple, so "Signed in with Google/Apple" is unit-tested only). `web-settings-*` |
| 37 | PASS | `settings_connect`: same tab (no new page) to `/connect`; Back → `/app/settings`, email shown, no sign-in. |
| 38 | PASS | `settings_theme`: each segment sets `data-theme` at once (none for System), `aria-pressed`, `localStorage.theme`; after reload in dark the attribute is already `dark` when the first stylesheet node appears (init-script observer), theme.js is a classic script before the CSS link in the served HTML. `web-settings-forest-*` |
| 39 | PASS | `settings_aiApp`: options Vibe, Claude, ChatGPT, Perplexity, Grok, Copy only; default `vibe`; persists in `localStorage.aiApp` across reload. `settings_aiAppDrivesAsk` (Chromium): ChatGPT picked in Settings → Ask opens `https://chatgpt.com/?q=…`. |
| 40 | PASS | `settings_signOut` (both): no confirmation; `DELETE /oauth/session` 204; sign-in shown; `lc_web` cookie gone; the old refresh token presented again → 401 (family revoked); reload stays signed out; no request at all after sign out over an hour + visibilitychange (Study stopped); theme `forest` and aiApp `claude` kept and applied; a second tab, an hour later, refreshes → 401 → sign-in with "You were signed out. Sign in again." |
| 41 | PASS | `settings_deleteAlert`: copy exact, Cancel focused, Cancel sends no DELETE. `settings_deleteFailure`: 500 → alert `settings.error` "Couldn't delete your account. Try again." with one OK; OK closes; still signed in, cookie kept, deck intact. `settings_deleteAccount`: `DELETE /me 204` then `DELETE /oauth/session 204`; cookie cleared, old refresh → 401, old PAT → 401; signing in again with the same email → "No cards yet", new account id, empty `/notes`; theme and aiApp kept. `web-settings-delete-*`, `web-settings-error-*` |
| 42 | PASS | `tokens_list`: `/app/settings/tokens`; stats token not listed; e2e row "Created 30 Nov · Last used …" (no "Never expires", no current year); 30-day row "· Never used · Expires <day> <mon>" (same year, no year); 1-year row keeps "2027"; parts `nowrap`; Revoke red; `tokens.back` → Settings. `tokens_revoke`: alert "Revoke “Spare”?" / "Scripts and agents using it stop working.", Cancel focused, Cancel sends nothing; confirm + forced 500 → row restored + "Couldn't revoke the token. Try again."; confirm again → 204, row gone, gone from the API and after reload. `web-tokens-list-*`, `web-tokens-revoke-*` |
| 43 | PASS | `tokens_create_Never` / `_30days` (both): name focused; expiry options Never/30 days/90 days/1 year, default Never; Create disabled blank and whitespace-only; name capped at 60; body `{name, scope:"deck", expires_in_days: null|30}`; value monospace, "You won't see this token again."; Copy → "Copied" and clipboard = value (Chromium); browser Back and Esc keep the value shown; Done → list; value absent from the DOM, also after reload. `tokens_cancel`: nothing created. `tokens_limit`: 20 tokens → 422 → "You have 20 tokens. Revoke one first."; forced 500 → "Couldn't create the token. Try again.". `web-tokens-create-*`, `web-tokens-created-*` |
| 44 | PASS | Same tests: the value from `tokens.value` reads `GET /notes` → 200 with the deck; `expires_at` null for Never, 30 days ± 0.1 for 30 days. |
| 45 | PASS | The `test` fixture fails any test with a CSP violation or console error; the functional phase-3 tests allow only the browser's own log lines for the deliberately forced 500s/422 and the signed-out 401. All new ids exercised. `scripts/web-test.sh` green. |

## Visual check (full windows, opened)
- `chromium/web-settings-390-light.png`, `web-settings-1440-dark.png`, `web-settings-forest-768-light.png`: groups,
  insets and footers as §5; forest thumb clearly selected; light/dark backgrounds edge to edge.
- `chromium/web-settings-error-390-dark.png`, `web-settings-error-1440-light.png`: the failure is now a centred alert
  with OK (design §13 item 1), visible at every width.
- `chromium/web-tokens-list-390-light.png`, `web-tokens-revoke-390-light.png`: Revoke sits at the row's trailing inset (not measured),
  confirm alert with destructive semibold Revoke; dates without the current year, 2027 kept.
- `chromium/web-tokens-created-768-dark.png`, `webkit/web-tokens-create-390-light.png`: monospace value, Copy row,
  footnote; Never default.

Non-blocking observations (no AC or checklist item fails):
1. WebKit only: the alert's initially focused Cancel draws the 2 px inset focus ring even after a mouse click
   (`webkit/web-settings-delete-390-light.png`; same as phase 2's `web-editor-discard-390-light.png`). The square ring
   meets the alert's rounded bottom-left corner. Chromium shows no ring after a click. For design-lead to judge.
2. At 1440 × 900 the floating Settings sheet puts Delete Account just below its fold (`web-settings-1440-dark.png`);
   it scrolls into view. At 390 a token row's detail can wrap after "Created 30 Nov ·", leaving the dot at the line end
   (`web-tokens-list-390-light.png`); acceptable with the nowrap parts.

## Bugs
None.

## Deferred
Accessibility (VoiceOver labels, text sizes): deferred per docs/testing.md.

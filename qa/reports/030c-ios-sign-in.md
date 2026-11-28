# QA: 030c Sign in with Google (iOS), Settings account section

Verdict: **PASS** for every mock/stub criterion (bug 1 fixed in f1c8fa3, re-checked 2026-11-28); ACs 16 and 18 stay
**PENDING** until the 030b server is deployed
Date: 2026-11-28 · Simulator: iPhone 17 Pro / iOS 27 · App: branch `accounts-ios` @ f1c8fa3 (first run @ b0c045b)
Runs: `qa/screenshots/030c-mock/` (4 classes), `qa/screenshots/030c-mock2/`, `qa/screenshots/030c-mock3/` (first verdict),
`qa/screenshots/030c-mock4/` (re-check after the fix, final)
Commands:
- `scripts/ios-ui-test.sh --split 030c-mock -only-testing:…/SignInUITests …/SettingsUITests …/ThemeUITests …/WidgetUITests`:
  ThemeUITests and WidgetUITests green (Theme live variant skipped); SignIn/Settings failures there were test-side
  (overlap check hitting the combined header / the Study under the sheet, a timing assert), fixed in later runs.
- `scripts/ios-ui-test.sh --split 030c-mock3 -only-testing:…/SignInUITests -only-testing:…/SettingsUITests`:
  **8 passed, 1 failed**; the failure is bug 1 below.
- Re-check: `scripts/ios-ui-test.sh --split 030c-mock4 -only-testing:…/SignInUITests -only-testing:…/SettingsUITests`:
  **9 passed, 0 failed, 0 skipped** (5 shards, light + dark).
- `scripts/ios-test.sh`: 417 passed, 0 failed, 12 skipped.
- `scripts/e2e.sh`: not run. The live ACs 16-18 wait for the 030b server deploy (pending). The full UI suite is CI's job.

Manager decision applied (not yet in the spec): signed-out Study and Deck show one line, "Sign in to get your deck.",
with no Settings button.

## Tests (ios/LaCarteUITests)
- `SignInUITests.swift` (replaces spec 008's `SetupUITests.swift`): `testSignIn_signedOutLaunchThenSignIn`,
  `testSignIn_notAllowed`, `testSignIn_noServer`, `testSignIn_signedOutStudyLine` (mock, light + dark), and
  `testSignIn_browserSheetStub`: the **real `ASWebAuthenticationSession`** against a stub OAuth server
  (`StubAccountServer` in `SettingsSupport.swift`: `/authorize` page or 302 to `lacarte://oauth`, `/token`, `/me`,
  `/me/tokens`, `DELETE /me` 500 (held 4 s to capture the in-progress row) then 204, `/revoke`, `/privacy`).
- `SettingsUITests.swift`: URL/token/Test connection tests removed; `testSettings_accountSectionAndDelete`,
  `testSettings_signOut` (light + dark), `openFromDeckAndClose` and `aiAppPicker` kept.
- `ThemeUITests.swift`: no `settings.url` / `settings.test` left. The keyboard-scheme checks now use the new-card
  editor, and the colour checks use the Sign Out row.
- `WidgetUITests.swift`: the gallery's `widgetGallery.tile.signedOut` is in the tile list (`widget-signed-out-*`).
- `StubAPIServer.swift`: a response can carry extra headers (`Location`).

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `030c-mock3/signin-idle-{light,dark}.png`. The test asserts `signIn.google` and `signIn.privacy` are present; no URL, host, "Change", token or `settings.*` / `study.openSettings` element exists; `study.deck`, `study.add` and `study.card` are not hittable. A full-height swipe down leaves the cover in place (`signin-after-swipe-down-*`). |
| 2 | PASS | `signin-signing-in-{light,dark}.png`: spinner at the button's trailing edge, the button frame is unchanged. Then `signin-signed-in-study-*`: Study shows "serendipity". Stub: `study-after-signin-stub-light.png` (`/token` got `grant_type=authorization_code` + `code_verifier`). |
| 3 | PASS | `signin-not-allowed-{light,dark}.png`: "This account can't be used yet.", still on the cover, no "invit…" text. Stub `not_allowed` callback: `signin-not-allowed-stub-light.png`. Error line is ink (`screen-sample region`: #1C1C1C light, #F2F2F0 dark). Logo, title and button don't move when the message appears (`compare idle vs not-allowed 0,300,402,770`: max offset 0 pt). |
| 4 | PASS (unit + UI) | `SignInFeatureTests.aCancelledSheetReturnsToIdleWithoutAMessage`. On the real browser sheet (`signin-browser-sheet-light.png`), Cancel returns to idle with no message (`signin-cancelled-light.png`). iOS showed no "wants to use … to sign in" alert (logged). |
| 5 | PASS (unit) | `SignInFeatureTests` (failed/unverified copy, second tap ignored, new tap clears) |
| 6 | PASS (unit + UI) | `ServerResolutionTests`. UI: `signin-no-server-{light,dark}.png`: the button is disabled (38 % look), "This build has no server set.", no Privacy. |
| 7 | PASS (unit) | `LiveAuthClientTests` (PKCE, state/iss refusal, session stored). UI: the stub's `/authorize` query has `client_id=la-carte-ios`, `redirect_uri=lacarte://oauth`, `code_challenge_method=S256`, `scope=deck`, `resource=<base>/mcp`, `state`. |
| 8 | PASS (unit) | `SessionRefreshTests` (7 tests) |
| 9 | PASS (unit) | `AppFeatureTests.withoutACredentialSignInCoversStudyAndSigningInReloadsIt` and the related tests |
| 10 | PASS | `settings-account-{light,dark}.png`: Account section first, "you@example.com", "Signed in with Google", Sign Out; no `settings.token/url/test/status`. Stub: the `/me` email `qa-stub@example.com` (`settings-account-stub-light.png`). |
| 11 | PASS | `signin-after-signout-{light,dark}.png`: no confirmation, Settings and the deck close, the cover is idle. Stub: `POST /revoke` and `DELETE /me/tokens/{widget id}` sent (`signin-after-signout-stub-light.png`). |
| 12 | PASS | `settings-delete-confirm-{light,dark}.png`: title, message and buttons match the spec; `settings.deleteAccount.confirm` **is** on the alert's Delete Account button (logged `true`). Cancel changes nothing. Confirm leads to an idle cover (`signin-after-delete-*`). Stub 500: "Couldn't delete your account. Try again." with OK, still signed in (`settings-delete-failed-light.png`). Stub 204: cover, and a relaunch is still signed out. Activity buffer deletion: `SettingsFeatureTests.confirmingDeletesTheAccountAndTheActivityBufferThenTellsTheParent`. |
| 13 | PASS (unit) | `LiveAuthClientTests`. UI stub: `POST /me/tokens` after sign-in. |
| 14 | PASS (unit) | `ServerResolutionTests.aLegacyTokenAloneKeepsTheAppSignedIn`, `LiveAuthClientTests` (drops the legacy token). On the pool simulator a leftover legacy `api-token` that the stub rejects gives "You were signed out. Sign in again." (`signin-stub-start-light.png`), as expected. |
| 15 | PASS (unit) | `DecodingTests` (`TokenResponse`, `OAuthError`, `Me`, `PersonalToken`) |
| 16 | PENDING | Live e2e against the 030b server: waits for the deploy. The stub run covers the same path in the app: the auth sheet opens, closes by itself on a redirect, and Study shows the stub's card. |
| 17 | PASS | `signin-idle`, `signin-not-allowed`, `settings-account`, `settings-delete-confirm`, each in light + dark (`030c-mock4/`) |
| 18 | PENDING | Manual, on the iPhone against the deployed server (manager with the user) |
| Manager decision | PASS | `testSignIn_signedOutStudyLine`: under the cover `study.message` = "Sign in to get your deck.", no `study.openSettings` and no detail. The line is never visible on screen, because the cover always hides it. Deck: same copy in `DeckFeature` (`.signedOut`), covered by `AppFeatureTests.aRejectedSessionInTheDeckCoversItWithSignIn`. |
| Widget `.signedOut` | PASS | `030c-mock/widget-signed-out-{light,dark,forest,forced-dark}.png` and `widget-gallery-*`: logo top-left, "Sign in to see your streak" over "Open la-carte", no grid. The gallery has a small tile only, no medium one (renders cover medium). |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (sign-in, Settings, alerts)
- [x] nothing competes with the centred text, no default blue tint (Sign Out is ink; the Google button follows Google's Light/Dark themes)
- [x] buttons ≥ 44 pt (`signIn.google` and `signIn.privacy` asserted; Sign Out row ≥ 44 pt)
- [x] text wraps, no truncation (error line, alert copy)
- [x] **Delete Account in system red** (fixed): `screen-sample region 33,650,148,668` on `030c-mock4/settings-account-bottom-light.png`
  gives #FF383C (iOS system red, light), `settings-account-bottom-dark.png` #FF4245 (system red, dark); the UI test's
  red-pixel assert passes in both. Sign Out stays ink, so the two rows read differently.
- [x] **Delete in progress** (`030c-mock4/settings-deleting-light.png`, stub `DELETE /me` held 4 s): the spinner sits at
  the trailing end of the Delete Account row, the row is disabled (`isEnabled == false`) and its text dims to #FF9B9D, so
  it no longer looks tappable. Asserted in `testSignIn_browserSheetStub`. Light only: the stub test runs in light mode;
  dark relies on the same `.disabled` dimming.
- Dynamic Type / VoiceOver: deferred (docs/testing.md)

The sign-in screen matches the design renders `docs/design/renders/030c/01-*`, `04-*` and `08-*`: logo block above
the middle, button at the bottom, error line and Privacy under it.

## Bugs
None open.

Fixed: 1. **"Delete Account" row is ink, not system red.** (fixed in f1c8fa3, re-checked in `030c-mock4/`) Steps: `LA_CARTE_API=mock`, open the deck, the gear, and look at
   the last section. Expected (030c design note, Settings 3.): `Button(role: .destructive)` in system red, so it
   reads as destructive and sits apart from Sign Out. Actual: same ink as every other row. `screen-sample region
   settings-account-light.png 33,650,148,668` gives top colours #FFFFFF / #1C1C1C (ink), dark #252525 / #F2F2F0, no
   red. The alert's button is red; only the row isn't. Likely cause: the Form's `.foregroundStyle(Theme.ink)` /
   `.tint(Theme.ink)` overrides the role colour, so the row needs its own `.foregroundStyle(.red)` (or the ink
   moved off the Form). Evidence: `030c-mock3/settings-account-{light,dark}.png`, `settings-delete-confirm-dark.png`
   (the red alert button above the ink row). Test: `SettingsUITests.testSettings_accountSectionAndDelete` ("Delete
   Account is not system red").

## Notes (not blocking)
- The brief mentions `LA_CARTE_AUTH=use-google`; the app has no such mode (`AuthClient.inMemory`: only `not-allowed`
  refuses; any other value signs in). The unverified-email message is unit-tested only (AC 5).
- After sign-out, Study keeps the previous card in its state under the cover until the next sign-in reloads it. It's
  never visible; the stub test waits for the cover to go before acting.
- The sign-in header's combined accessibility element still exposes its "la-carte" child text to XCUITest
  (VoiceOver checks are deferred, so this is just noted).

Tooling request: none new.

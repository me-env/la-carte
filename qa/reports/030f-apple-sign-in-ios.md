# QA: 030f Sign in with Apple (iOS)

Verdict: PASS (ACs 1, 2, 3, 7, 10). AC 11 is still pending: it needs the iPhone against the deployed server.
Date: 2026-11-28 · Simulator: iPhone 17 Pro / iOS 27 · App: `accounts-ios` @ 85ffc4c (merged into `qa-030f` at 54d8f09)
Run: `qa/screenshots/030f-recheck2/`
Command: `LACARTE_AGENT=qa-030f-2 scripts/ios-ui-test.sh --split 030f-recheck2
-only-testing:LaCarteUITests/SignInUITests -only-testing:LaCarteUITests/SettingsUITests`. Result: 13 passed, 0 failed
(5 shards). No e2e run, because there is no live Apple flow to drive. Full suite: not run (that is CI's job).

Scope: ACs 1, 2, 3, 7 and 10 are UI criteria. ACs 4–6 and 8 are unit, 9 is CI and 11 is manual, so they are outside
this check.

Tests: `SignInUITests.testSignIn_appleButtonAndSignIn`, `testSignIn_googleSigningInDisablesApple`,
`testSignIn_appleUseGoogle`, and `SettingsUITests.testSettings_providerCaption`. Each one runs in light, dark (device
appearance, `-theme system`) and forest (`-theme forest`). Screenshots are named `<state>-<light|dark|forest>.png`.

## History
- **First check (FAIL).** Tapping "Continue with Apple" did nothing, which blocked ACs 2, 3, 7 and 10. The Apple control
  sat inside a SwiftUI `Button` and took the touch itself. The fix (34cf37a) makes the `ASAuthorizationAppleIDButton`
  itself the `signIn.apple` element. Since 85ffc4c the message slot reserves two lines, so the idle buttons now sit
  18 pt higher (Apple at y 634.33, previously 652.33).
- **Test changes for this re-check:**
  - Frames are now compared within 0.5 pt (`assertSameRect`), because an exact `XCTAssertEqual` failed on 1e-13 pt float
    noise.
  - `assertAppleAboveGoogle` now checks that exactly one element is labelled "Continue with Apple", and that this
    element is `signIn.apple`.
  - `testSignIn_signedOutLaunchThenSignIn` (030c) now reads the Google frame while the spinner shows. Before, it read
    the frame after the screenshot, when the cover was already sliding off (y 1570). That was a race in the test, not
    an app bug.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `signin-idle-{light,dark,forest}.png`. `signIn.apple` is at (24, 634.33, 354 × 50) and `signIn.google` at (24, 696.33, 354 × 50) in every theme. Apple is above Google, with the same x, width and 50 pt height, centred, and a 12.0 pt gap between them. There is exactly **one** accessible element labelled "Continue with Apple": `signIn.apple` (a Button). The old nested, unidentified duplicate is gone. `signIn.apple` is hittable and enabled. |
| 2 | PASS | `signin-apple-signing-in-{light,dark,forest}.png`. After tapping `signIn.apple`, there is one spinner at (338, 649.33, 20 × 20), on the trailing side inside the Apple button and in no other button. `signIn.google` is disabled (and dimmed in the screenshot), and the Apple button does not move. Then the cover goes away and Study shows the first mock card (`signin-apple-signed-in-study-*.png`). Mirror case: while Google signs in, the spinner is in Google only and `signIn.apple` is disabled (`signin-google-signing-in-*.png`). |
| 3 | PASS | `signin-use-google-{light,dark,forest}.png`. With `LA_CARTE_AUTH=use-google`, tapping Apple shows "This email already has an account. Use Continue with Google." on two lines under the buttons (`signIn.error` at y 762.33, 33.7 pt tall). The screen stays, neither button moves (within 0.5 pt), both buttons are enabled again afterwards, and Study is not shown. Google then signs in. |
| 7 | PASS | `settings-account-apple-{light,dark,forest}.png` and `settings-account-google-*.png`. "Signed in with Apple" / "Signed in with Google" sit right under `settings.account.email`: the email ends at y 217.7, the caption spans 221.7–237.3, and Sign Out starts at 252.3, in every theme. `null` → "Signed in" has no mock mode, so it is covered by `SettingsFeatureTests` instead. |
| 10 | PASS | `signin-idle-*`, `signin-use-google-*` and `settings-account-apple-*` all exist in light, dark and forest, and each shows the state the spec describes. |
| 11 | Pending | Sign in with Apple on the iPhone against the deployed server. This is left for the manager and the user. |

## Measurements
- **Apple button colour.** `assertAppleColors` measured both ends of the pill: black (< 10 on each channel) in light,
  and white (> 245) in dark and forest. This matches decision 4.
- **Capsule shape.** The frame corner shows the screen background in every theme, so the corners are rounded and match
  Google's pill.
- **Spacing.** The Apple–Google gap is 11.99998 pt in all themes (XCUITest frames).
- **Layout.** Both buttons span 24 → 378 pt on the 402 pt screen, which gives 24 pt margins on each side.

## Visual review (docs/design-system.md checklist)
- [x] `Theme.background` runs edge to edge in light, dark and forest.
- [x] There is no default blue tint. The Apple and Google buttons carry equal weight: same pill, same size, Apple above.
- [x] The buttons are 50 pt tall, which is at least 44 pt.
- [x] No copy is truncated. The two-line use-Google message wraps cleanly above Privacy and moves nothing.
- [ ] Dynamic Type XL: deferred (no accessibility checks for now).

## Bugs
None.

## Observations (not failing)
- While a button is signing in, the tapped button itself still reports `isEnabled == true`. Only the other button is
  disabled. AC 2 only requires the other button to be disabled, and repeat taps are covered by unit AC 4. Decision 4's
  text says "both buttons are disabled", so the engineer may want `.disabled` on the tapped button too.
- Each spinner appears twice in the accessibility tree, with the same frame. The tests de-duplicate it.

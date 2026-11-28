# QA: 030f Sign in with Apple (iOS)

Verdict: FAIL
Date: 2026-11-28 · Simulator: iPhone 17 Pro / iOS 27 · App: `accounts-ios` @ ebb7135
Runs: `qa/screenshots/030f-mock/` (both classes, 13 tests), `qa/screenshots/030f-mock2/` (the 4 new 030f tests, with
coordinate-tap probes)
Commands: `LACARTE_AGENT=qa-030f scripts/ios-ui-test.sh --split 030f-mock -only-testing:LaCarteUITests/SignInUITests
-only-testing:LaCarteUITests/SettingsUITests` (❌ 9 passed, 4 failed: all 4 new 030f tests; every 030c test passes),
`scripts/ios-ui-test.sh --split 4 030f-mock2 -only-testing:…` (❌ 0/4). No e2e run: AC 11 (iPhone against the deployed
server) stays pending with the manager and the user. Full suite: not run (CI's job).

Scope: ACs 1, 2, 3, 7, 10 (UI). ACs 4–6, 8 unit, 9 CI, 11 manual: not part of this check.

New tests: `SignInUITests.testSignIn_appleButtonAndSignIn`, `testSignIn_googleSigningInDisablesApple`,
`testSignIn_appleUseGoogle`; `SettingsUITests.testSettings_providerCaption`. All loop over light, dark (device
appearance, `-theme system`) and forest (`-theme forest`). Screenshots are named `<state>-<light|dark|forest>.png`.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `030f-mock2/signin-idle-{light,dark,forest}.png`. The test measured `signIn.apple` at (24, 652.33, 354 × 50) and `signIn.google` at (24, 714.33, 354 × 50) in all three themes: Apple is above Google, with the same x, width and 50 pt height, centred, and a 12.0 pt gap. `screen-sample bands` on the light image found two 50 pt bands with a gap of 12. |
| 2 | **FAIL** | Tapping `signIn.apple` does nothing in any theme: no spinner, Google stays enabled, no sign-in. See bug 1. `030f-mock2/signin-apple-signing-in-*.png` and `signin-apple-coordinate-tap-{50,10}-*.png` look the same as idle. The mirror case works: while Google signs in, the spinner sits in the Google button only (one indicator at (338, 729, 20 × 20), on its trailing side), `signIn.apple` is disabled and dimmed, and neither button moves (`signin-google-signing-in-*.png`). |
| 3 | **FAIL** | With `LA_CARTE_AUTH=use-google`, tapping Apple (by element, then by coordinate) leaves `signIn.error` at `' '`. The message never appears (`signin-use-google-*.png`). Same cause, bug 1. |
| 7 | **FAIL** (Apple) / PASS (Google) | "Signed in with Google" sits right under `settings.account.email`: email ends at y 217.7, caption at 221.7–237.3, above Sign Out at 252.3, in all themes (`settings-account-google-{light,dark,forest}.png`). "Signed in with Apple" can't be reached: Apple sign-in never completes (bug 1). For `null` → "Signed in" there is no mock mode, so it is covered by `SettingsFeatureTests` (provider table incl. `nil`), not by a UI test. |
| 10 | **FAIL** | `signin-idle` was taken in all three themes. `signin-use-google` and `settings-account-apple` can't show the specified state (bug 1). |

## Measurements (`uv run scripts/screen-sample.py`, `030f-mock2/signin-idle-*.png`)
- **Apple button colour.** Light: `at 50,677` `#000000`, `at 352,677` `#000000`. The region is 92.2 % `#000000` and 5.0 % `#FFFFFF` (the label), which is `.black`. Dark: `#FFFFFF` at both ends, 92.2 % `#FFFFFF` and 5 % `#000000`, which is `.white`. Forest: the same as dark, which is `.white`. All three match decision 4.
- **Capsule shape.** The frame corner (25.5, 653.8) shows the screen background in every theme: `#F9FAF5`, `#1A1A1A`, `#0E1913`. So the corners are rounded, matching Google's pill (visible in the screenshots).
- **Spacing.** Light `bands 20,640,382,775`: y 652.33–702.33 (50) and 714.33–764.33 (50), gap 12. In dark and forest the white band runs 652.67–702, and the Google fill `#131314` starts at 714.33 against the background `#1A1A1A`. The XCUITest frames give a gap of 11.99998 pt in all themes.
- **Ink box** of both buttons: 24 → 378 × 652.33 → 764.33 in every theme. They are centred on the 402 pt screen, with 24 pt margins.

## Visual review (docs/design-system.md checklist)
- [x] Background `Theme.background` runs edge to edge in light, dark and forest (`#F9FAF5`, `#1A1A1A`, `#0E1913` around the buttons).
- [x] No default blue tint. The Apple and Google buttons carry equal visual weight: same pill, same size, Apple above.
- [x] Buttons are 50 pt tall, at least 44 pt.
- [x] Copy isn't truncated ("Continue with Apple" / "Continue with Google").
- [ ] Dynamic Type XL: deferred (no accessibility checks for now).
- Note: the disabled Apple button while Google signs in turns mid-grey (`signin-google-signing-in-light.png`). This is
  the system's disabled look for the black style, and it reads correctly as disabled.

## Bugs
1. **Tapping "Continue with Apple" does nothing (mock modes, all themes).** This blocks ACs 2, 3, 7 (Apple) and 10.
   Repro:
   1. Launch with `LA_CARTE_AUTH=signed-out` (or `use-google`), any theme.
   2. Tap `signIn.apple`.

   Expected: a spinner inside the Apple button, `signIn.google` disabled, then Study shows the mock deck (or, with
   `use-google`, the line "This email already has an account. Use Continue with Google.").

   Actual: nothing changes. The screen still shows idle 2 s later, `study.front` is absent and `signIn.error` is `' '`.
   - Ruled out: XCUITest's element resolution. A raw coordinate tap at the button's centre, then at 10 % of its width,
     doesn't work either (`030f-mock2/logs/SignInUITests_testSignIn_appleButtonAndSignIn.txt`: "coordinate tap at
     50 % / 10 % of signIn.apple: progress false").
   - The accessibility tree shows the `signIn.apple` Button containing a second, unidentified Button labelled
     "Continue with Apple" with the same frame (`030f-mock/App UI hierarchy for fr.lacarte.txt`).
   - `signIn.apple` reports `isEnabled true` but `isHittable false`. The touch seems to land on Apple's own control
     (whose request/completion closures are unused) instead of the wrapping `Button` that sends
     `appleButtonTapped`, so the hit testing on the Apple view isn't actually off.
   - The Google button and the existing 030c flows work in the same run.

   Re-check after the fix with `scripts/ios-ui-test.sh --split 4 <run>
   -only-testing:LaCarteUITests/SignInUITests/testSignIn_appleButtonAndSignIn
   -only-testing:LaCarteUITests/SignInUITests/testSignIn_appleUseGoogle
   -only-testing:LaCarteUITests/SignInUITests/testSignIn_googleSigningInDisablesApple
   -only-testing:LaCarteUITests/SettingsUITests/testSettings_providerCaption`.

## Observations (not failing)
- While Google signs in, `signIn.google` itself reports `isEnabled == true` (Apple reports `false`). Decision 4 says
  "both buttons are disabled", but AC 2 only requires the other button to be disabled. The tapped button keeps its
  look, as in the 030c design note, and repeat taps are a unit criterion (AC 4). So the UI test doesn't assert this.
  The engineer may still want `.disabled` on the tapped button too, for consistency with the decision text.
- Each Google spinner appears twice in the accessibility tree (same frame). The test de-duplicates it.

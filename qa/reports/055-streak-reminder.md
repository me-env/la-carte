# QA: 055 Streak reminder (iOS)

Verdict: PASS
Date: 2026-12-16 · Simulator: CI runner `iPhone 17` / latest iOS (local Xcode unavailable: license not accepted)
Runs: `qa/screenshots/055/` (from CI run 49908342626, artifact `screenshots-selected`; recordings in `recordings/`)
Commands (GitHub, `ui-only.yml --ref feat/055 -f tests=LaCarteUITests/SettingsUITests -f record=true`):
- run 49873673995: ❌ test-side (footer query > 128 chars; Account row unloaded by the longer form)
- run 49885557633: ❌ test-side (NNBSP in "9:30 PM", lazy Ask AI row, overlap check caught texts behind the sheet)
- run 49898469864: ✅ 9/9 (28.3 min)
- run 49908342626: ✅ 9/9 (26.8 min), final test code (fewer relaunches)
- `scripts/e2e.sh`: not applicable (no API change, mock UI only; live flows need no new coverage)
- Full suite: not run (local simulator unavailable; scope was SettingsUITests, full suite is CI's job)

Tests (`ios/LaCarteUITests/SettingsUITests.swift`, mock API, `LA_CARTE_NOTIFICATIONS=allow|deny|denied`):
`testSettings_reminderOnOff`, `testSettings_reminderPickTime`, `testSettings_reminderPromptRefused`,
`testSettings_reminderDenied`. The existing `testSettings_accountSectionAndDelete` now scrolls back to the Account
row and to Delete Account (the Reminder section makes the Form long enough that those rows leave the hierarchy).

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `reminderOnOff`: on first launch `settings.reminder` value `0`, enabled, no `settings.reminderTime`; header "Reminder" above the switch; footer matches the Copy text exactly (label predicate); after `settings.firstLetter` (Appearance) and before `settings.aiApp` (Ask AI). `settings-reminder-off-{light,dark}.png` |
| 2 | unit | `ReminderSettingsTests` (engineer, CI green); not observable in UI |
| 3 | PASS (UI part) | `allow`: tap → switch `1`, time row shows "8:00 PM" (en_US 12 h form of 20:00); kept after relaunch. Sync part: unit. `settings-reminder-on-{light,dark}.png` |
| 4 | PASS (UI part) | `deny`: tap → switch stays `0`, no time row, `settings.reminderDenied` = "Notifications are off for La Carte." with `settings.reminderOpenSettings` "Open Settings" under it; relaunch: still off (`reminderEnabled` not stored true). Activity log: unit. `settings-reminder-refused-{light,dark}.png` |
| 5 | PASS | `denied` with `reminderEnabled` = true from a previous launch: switch `0` and `isEnabled == false`, tap changes nothing, denied row shown, no time row; Open Settings brings `com.apple.Preferences` to the foreground. `settings-reminder-denied-{light,dark}.png` |
| 6 | unit | `ReminderSettingsTests` (scene phase rereads permission) |
| 7 | PASS (UI part) | off → `settings.reminderTime` disappears; stays off after relaunch. `update(.none)`: unit |
| 8 | PASS | `reminderPickTime`: wheels set to 9:30 PM → row shows 9:30 PM after closing/reopening Settings and after relaunch; reset to 8:00 PM. `settings-reminder-picked-light.png` |
| 9–14 | unit | `ReminderClientTests`, `ReminderSettingsTests`, `AppFeatureTests` (engineer; CI green on PR #2) |
| 15 | PASS | no `web/` change on the branch |
| 16 | left for the user | real notification on the iPhone at the chosen time, tap opens Study: check on TestFlight |
| ids | PASS | `settings.reminder`, `settings.reminderTime`, `settings.reminderDenied`, `settings.reminderOpenSettings` all queried by identifier |

Accessibility (VoiceOver, text sizes): deferred (docs/testing.md).

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark; rows on `surface`, section matches Appearance's style
- [x] switch tint matches "Heavier first letter" (ink track on, light grey off; dark: grey track, white knob)
- [x] no default blue: "Open Settings" is a quiet ink text button; time chip neutral grey, ink text
- [x] footer wraps on 4 lines in system footer style, no lone last word, no clipping or overlap
- [x] denied row: secondary-ink text, Open Settings directly under it; disabled switch visibly dimmed
- [ ] Dynamic Type XL: deferred

Minor, QA-side only: in `settings-reminder-off-*` the footer's last line sits at the bottom screen edge (the scroll
stops once the footer is hittable). The full footer is visible in `settings-reminder-on-*` and `-denied-*`.

## Bugs
None.

## Notes for the manager
- **CI shard time**: SettingsUITests now takes ≈ 27 min on CI (reminder tests ≈ 13 min of it; the older tests also
  ran slower than usual on these runners). Its shard `settings-tokens` (docs/ci-cd.md: Settings 13 + AccessTokens 6.7)
  will exceed the ≈ 21 min median rule and may reach the 36 min deadline. cicd-lead should re-shard (e.g. move
  `testSettings_reminder*` to a shard with room, by `-only-testing` test names) before this merges.

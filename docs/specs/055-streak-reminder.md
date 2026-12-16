# 055 — Streak reminder (local notification)

Status: ready
Owners: ios-engineer → code-reviewer → qa-validator (design-lead: optional pass on the Settings section, see
"Design notes"). No api-engineer, no web-engineer.
Depends on: 024 (forgiving streak; `/stats` `streak`, `history`, `history_start`), 041 (Settings › Appearance toggle
style), 029 (activity log).
Design reference: the Settings sheet as it is (`settings-*` screenshots, spec 041 toggle with `Theme.switchTrack`);
03-detail-light.jpg for the sheet. Apple reference: Settings-style `Form` section with a `Toggle`, a compact
`DatePicker` row and a footer (e.g. Screen Time › Downtime, Fitness › Notifications).

## Goal
Owner request (2026-12-16): "add notification features. By default it's disabled, but you can go in Settings and
enable it. It sends a notification at the hour you want if you didn't review anything today and you are about to
break your streak. It only fires if you have a streak going. In that section, also write that if you miss a day, it
doesn't kill your streak."

After this ships, Settings has a **Reminder** section: a "Streak reminder" switch (off by default) and a time
(default 20:00). When on, the iPhone shows one notification at that time on a day the user has a streak and hasn't
reviewed yet, e.g. "12-day streak / You haven't reviewed today. One review keeps it going."

## User stories
- As the user, I turn on the streak reminder in Settings, allow notifications once, and pick 21:30.
- As the user with a 12-day streak who hasn't studied by 21:30, I get one notification saying so.
- As the user who already studied today, or who has no streak, I get nothing.
- As the user, I read in that section that one missed day a week doesn't break my streak.
- As the user who refused notifications, Settings tells me and takes me to the iOS setting.

## Decisions
1. **iOS only.** The web app has no reliable background (a browser tab can't notify at 20:00 when closed; Web Push
   needs a service worker, VAPID keys and a server scheduler). Web: nothing changes. Rejected: web notifications
   (no value while the tab is closed).
2. **Local notifications (`UNUserNotificationCenter`), recomputed by the app; no server change.** The app keeps at
   most **one** pending request (`streak-reminder`), always rebuilt from a fresh `/stats` (the server stays the
   source of truth for the streak; the device only picks a date). It is rebuilt when:
   - the app becomes active and when it goes to the background (after a study session the background sync moves
     the reminder to tomorrow);
   - the reminder settings change in Settings;
   - a **background app refresh** (`BGAppRefreshTask`) runs, requested for 1 hour before the next reminder time:
     a review made on the web or through MCP cancels that day's reminder there;
   - the user signs out, from Settings or from the Deck sheet's Settings, or the app shows sign-in (removed,
     nothing rescheduled).
   A `/stats` failure leaves the pending reminder as it is (offline must not silently drop the reminder) and only
   requests the next refresh, so one offline refresh doesn't end the refresh chain.
   **Known gap, accepted:** reviewing elsewhere (web/MCP) without opening the app can still give a false reminder
   when iOS doesn't run the refresh (app force-quit, Low Power Mode, rarely used). The owner studies mostly on the
   iPhone, and the cost of a false reminder is one banner; tapping it opens the app, which resyncs.
   Rejected:
   - APNs server push: needs an APNs key on the Apple account, a device-token table, a per-user, per-time-zone
     scheduler and a deploy change; only worth it if false reminders turn out common (backlog row added).
   - Rescheduling from the widget's timeline refresh: only helps users with the widget, budgeted by iOS; revisit
     with APNs if needed.
   - A repeating daily trigger: it can't skip studied days.
3. **The rule (`StreakReminder.plan`, pure).** Let *D* = the last day of `history` (the server's today, in the
   device zone `/stats` already gets), *T* = the chosen time, *S* = `streak`.
   - Off, or notifications not authorized → no reminder, no refresh.
   - *D* pending (`history` ends in `p`) and *S* > 0 → remind on *D* at *T*.
   - *D* studied (`history` ends in `s`; then *S* ≥ 1) → remind on *D* + 1 at *T*: tomorrow's streak with tomorrow
     still to do is the run up to today, so *S* again.
   - *S* = 0 → no reminder ("it only fires if you have a streak going").
   - A target at or before `now` is dropped (today's time has passed; stale stats).
   - The refresh is requested for the next *T* − 1 h after `now` whenever the reminder is on and authorized
     (also when no reminder is pending: it is how tomorrow's reminder gets planned after a day without the app).
   The notification shows *S* as of the last sync. Dates are wall-clock times in the device calendar (the trigger
   holds date components); a time skipped by a DST change is left to the system and not tested.
4. **A day that would be frozen still triggers it.** The reminder fires whenever there is a streak (*S* > 0) and
   today has no review, even if missing today would be frozen by 024's rule. Why: the device can't know whether a
   freeze is available without duplicating the server rule; freezes are invisible by design (024 decision 3); a
   reminder that fires some days and not others feels broken. The copy says "keeps it going", not "you'll lose it".
   Rejected: only on last-chance days (needs a new `/stats` field such as `streak_at_risk`, and makes the reminder
   unpredictable). See "Question for the owner".
5. **Settings live on the device**, `@Shared(.appStorage)` in the App Group suite (like the theme, 041):
   `reminderEnabled` (Bool, `false`) and `reminderMinute` (Int, minutes after midnight, `1200` = 20:00). The
   background refresh reads them from the same `UserDefaults`. Not synced across devices or to the server.
6. **Permission is asked only when the switch is turned on** and the status is not determined
   (`[.alert, .sound]`). Refused → the switch stays off, the denied row shows, and `reminder_changed` is logged
   with `on: false, permission: "denied"`. Already denied → the switch is
   disabled and the denied row shows; "Open Settings" opens `UIApplication.openNotificationSettingsURLString`.
   `reminderEnabled` is kept if the user revokes permission in iOS Settings, so the reminder resumes when it is
   allowed again. The switch shows `enabled && permission != .denied`.
7. **Activity (spec 029)**: one event, `reminder_changed`, logged when the switch or the time changes:
   `data: {on: Bool, minute: Int, permission: "authorized" | "denied" | "not_determined"}`. Unknown kinds are stored
   by `/activity` (029 AC 4): no API change. Turning the switch on while the permission is not determined logs once,
   after the prompt's answer (a refusal logs `on: false, permission: "denied"`). No event for a fired or tapped notification (that needs a
   notification-center delegate; out of scope).
8. **Tapping the notification** just opens the app (no delegate, no deep link): Study is the home and reloads on
   `.active`. A reminder due while the app is in the foreground isn't shown (iOS default without a delegate); the
   user is in the app anyway.

## Copy
| Where | Text |
|---|---|
| Section header | `Reminder` |
| Switch | `Streak reminder` |
| Time row (shown when on) | `Time` (compact `DatePicker`, hour and minute, device 12/24 h format) |
| Footer (always shown) | `A notification at this time when you have a streak and haven't reviewed today. You can miss one day a week without losing your streak; two missed days in a row end it.` |
| Denied row (when permission is denied) | One row: `Notifications are off for La Carte.` with the button `Open Settings` under it |
| Notification title | `<S>-day streak` (e.g. `12-day streak`, `1-day streak`, same form as the widget label) |
| Notification body | `You haven't reviewed today. One review keeps it going.` |

The footer matches 024 decision 3: a missed day is frozen only if the days on both sides are studied (or the next is
today) and no other day was frozen in the 6 days before, so "one day a week", and two misses in a row always break.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | On a fresh install, Settings shows a **Reminder** section after Appearance and before Ask AI: the switch `settings.reminder` (off), no `settings.reminderTime` row, and the footer text from "Copy" word for word | UI |
| 2 | Opening Settings or launching the app never asks for notification permission and schedules nothing while the switch is off | unit |
| 3 | Turning `settings.reminder` on with permission not determined asks for permission once; granted → `reminderEnabled` is `true`, the switch is on, `settings.reminderTime` shows 20:00, and a sync runs (`/stats` then `update(plan)`) | unit + UI (`LA_CARTE_NOTIFICATIONS=allow`) |
| 4 | Refusing the permission prompt leaves the switch off (`reminderEnabled` stays `false`), shows `settings.reminderDenied` with `settings.reminderOpenSettings`, and logs `reminder_changed` with `on: false, permission: "denied"` | unit + UI (`LA_CARTE_NOTIFICATIONS=deny`) |
| 5 | With permission already denied, the switch is disabled (shown off even if `reminderEnabled` is `true`), the denied row shows, and `settings.reminderOpenSettings` opens the app's notification settings URL | unit + UI (`LA_CARTE_NOTIFICATIONS=denied`) |
| 6 | Coming back to the foreground with Settings open reads the permission again: once authorized, the denied row disappears and the switch reflects `reminderEnabled` again | unit |
| 7 | Turning the switch off sets `reminderEnabled` to `false`, hides `settings.reminderTime`, and removes the pending reminder and the refresh request (`update(.none)`) | unit + UI |
| 8 | Picking a time stores it in `reminderMinute` and syncs; reopening Settings and relaunching the app shows the same switch and time | unit + UI (relaunch) |
| 9 | `StreakReminder.plan` follows decision 3 for every row of the scenario table below (pure, no clock or calendar from the environment) | unit |
| 10 | The scheduled notification's title and body are the "Copy" texts with *S* from the last `/stats` | unit |
| 11 | The app syncs on `.active` and on `.background` (fetch `/stats`, compute the plan, `update`); a `/stats` failure calls no `update` and only requests the next refresh (`requestRefresh`) | unit |
| 12 | Signing out (Settings, or the Deck sheet's Settings) or being sent to sign-in removes the pending reminder and the refresh request | unit |
| 13 | The background refresh fetches `/stats`, reads the settings from the App Group defaults, updates the reminder and requests the next refresh; when signed out or off it removes both; a `/stats` failure keeps the reminder and still requests the next refresh | unit |
| 14 | Changing the switch or the time logs one `reminder_changed` event with `on`, `minute`, `permission` | unit (`ActivityClient.recording()`) |
| 15 | The web app is unchanged | — (no web change) |
| 16 | On a real iPhone, with the reminder on, a streak and no review today, the notification appears at the chosen time with the copy above, and tapping it opens Study. Known limit to check: a reminder can survive a review if iOS suspends the app mid-sync after studying (the `.background` sync doesn't finish); the next sync (foreground or refresh) fixes it | manual, left for the user (TestFlight) |

### Scenarios for AC 9 (fixtures)
Device zone Europe/Paris, *T* = 20:00. "today" = the last day of `history`. Expected: reminder date (streak) and
refresh date.

| id | now | history ends | S | Reminder | Refresh |
|---|---|---|---|---|---|
| `pendingBefore` | 12-16 09:00 | `…s p` (today 12-16 pending) | 5 | 12-16 20:00 (5) | 12-16 19:00 |
| `pendingAfter` | 12-16 20:30 | `…s p` | 5 | none | 12-17 19:00 |
| `studied` | 12-16 09:00 | `…s s` | 6 | 12-17 20:00 (6) | 12-16 19:00 |
| `studiedLate` | 12-16 22:00 | `…s s` | 6 | 12-17 20:00 (6) | 12-17 19:00 |
| `noStreak` | 12-16 09:00 | `…m p` | 0 | none | 12-16 19:00 |
| `frozenYesterday` | 12-16 09:00 | `…s f p` | 7 | 12-16 20:00 (7) | 12-16 19:00 |
| `staleStudied` | 12-17 08:00 | stats from 12-16, `…s s` | 6 | 12-17 20:00 (6) | 12-17 19:00 |
| `stalePast` | 12-17 21:00 | stats from 12-16, `…s s` | 6 | none | 12-18 19:00 |
| `off` | any | any | any | none | none |
| `denied` | any | any | 5 | none | none |
| `earlyTime` (*T* = 00:30) | 12-16 09:00 | `…s s` | 6 | 12-17 00:30 (6) | 12-16 23:30 |

## Screens & states
Settings sheet, Reminder section (light + dark; forest optional):
- **off** (default): switch off, footer.
- **on**: switch on, `Time` row with 20:00 (or the picked time), footer.
- **denied**: switch disabled and off, denied row ("Notifications are off for La Carte." + "Open Settings"), footer.

Screenshots QA captures: `settings-reminder-off`, `settings-reminder-on`, `settings-reminder-denied` (light + dark,
full device screen, the section scrolled into view).

## TCA shape (iOS)
- **New module `ReminderClient`** (deps `APIClient`, `Dependencies`; no ComposableArchitecture, like the other
  clients). Linked by `SettingsFeature` and `AppFeature`, never by the widget.
  - `ReminderSettings`: storage keys `reminderEnabled`, `reminderMinute` (no dots: swift-sharing observes
    `UserDefaults` through KVO, which treats a dot as a key path) and defaults (`false`, `1200`), so both
    features declare the same `@Shared(.appStorage(…))`.
  - `StreakReminder: Equatable, Sendable { date: Date; streak: Int; title; body }` (title/body computed from the
    copy).
  - `ReminderPlan: Equatable, Sendable { reminder: StreakReminder?; refreshAt: Date? }` and
    `static func plan(stats: DeckStats, isOn: Bool, permission: Permission, minuteOfDay: Int, now: Date, calendar: Calendar) -> ReminderPlan`
    (decision 3), plus `ReminderPlan.none`.
  - `enum Permission { notDetermined, denied, authorized }` (provisional/ephemeral count as authorized).
  - `@DependencyClient struct ReminderClient`:
    - `permission: () async -> Permission`
    - `requestPermission: () async -> Bool` (errors count as refused)
    - `update: (ReminderPlan) async -> Void`: removes the pending `streak-reminder` and the pending
      `BGAppRefreshTaskRequest`, then adds the new ones (a `UNCalendarNotificationTrigger` with year, month, day,
      hour, minute, not repeating; `earliestBeginDate = refreshAt`).
    - `requestRefresh: (Date) async -> Void`: replaces only the `BGAppRefreshTaskRequest`, leaving the reminder
      (used after a `/stats` failure).
    - `testValue` unimplemented; `previewValue` authorized, no-op; a DEBUG fake for `LA_CARTE_NOTIFICATIONS`.
  - `ReminderSync.backgroundRefresh(…)`: the refresh task body (AC 13), taking `apiClient`, `reminderClient`,
    `defaults`, `now`, `calendar` so it is unit-tested with fakes. `bootstrap()` registers the task handler
    (`BGTaskScheduler.register` before launch ends); the app shell stays as it is.
  - One sync helper used by both reducers: `/stats` → `plan` → `update`; failure → `requestRefresh` only.
- **`SettingsFeature`** (`SettingsFeature.swift`, `SettingsView.swift`):
  - State: `@Shared(.appStorage(ReminderSettings.enabledKey)) var reminderEnabled = false`,
    `@Shared(.appStorage(ReminderSettings.minuteKey)) var reminderMinute = 1200`,
    `var reminderPermission: Permission?` (nil until read).
  - Actions: `reminderToggled(Bool)`, `reminderTimePicked(hour: Int, minute: Int)`,
    `reminderPermissionResponse(Permission)`, `reminderPermissionRequestResponse(granted: Bool)`,
    `reminderOpenSettingsTapped`, `scenePhaseChanged(ScenePhase)` (`.active` rereads the permission).
    `onAppear` also reads the permission.
  - Dependencies: `\.reminderClient`, existing `\.apiClient`, `\.openURL`, `\.activity`, `\.date`, `\.calendar`.
  - Logging from the trailing `Reduce` that maps actions to `reminder_changed` (tca-conventions, ActivityClient).
  - The view converts the `DatePicker`'s `Date` to hour/minute and back (formatting only).
- **`AppFeature`**: new `scenePhaseChanged(ScenePhase)` (AppView forwards the scene phase it already observes; Study
  keeps getting its own): `.active` and `.background` run the sync. Presenting sign-in
  (Settings sign-out, the Deck sheet's sign-out, `signInRequired` from Study or Deck) also calls `update(.none)`.
- **`ActivityClient`**: `Activity.reminderChanged(isOn: Bool, minute: Int, permission: String)`, kind
  `reminder_changed`.
- **App target config** (`ios/Config/Info.plist`): `UIBackgroundModes` = `fetch`;
  `BGTaskSchedulerPermittedIdentifiers` = `$(PRODUCT_BUNDLE_IDENTIFIER).reminder-refresh`. No new entitlement or
  capability (local notifications need none).
- No delegate actions to new parents; no new screens.

## API / MCP changes
None. `/stats` already returns `streak`, `history`, `history_start`. `reminder_changed` uses `/activity` as is.

## Accessibility identifiers
- `settings.reminder`: the Streak reminder switch
- `settings.reminderTime`: the Time picker (only when on)
- `settings.reminderDenied`: the denied row's text
- `settings.reminderOpenSettings`: the denied row's Open Settings button

## Testing
- **Unit (ios-engineer)**: `ReminderClientTests` (plan scenarios AC 9, copy AC 10, background refresh AC 13),
  `SettingsFeatureTests` (AC 2–8, 14) and `AppFeatureTests` (AC 11–12) with a controllable `reminderClient`
  (`permission`, `requestPermission`, `update` recording plans) and `TestClock`/fixed `\.date`.
- **UI (qa-validator)**: only `SettingsUITests` (+ a new `ReminderUITests` class if cleaner), mock API, with
  `LA_CARTE_NOTIFICATIONS=allow | deny | denied` (DEBUG only: the fake client answers without the system alert,
  so no UI test ever meets a real permission prompt). AC 1, 3, 4, 5, 7, 8 and the screenshots.
- **Local simulator is unavailable right now**: unit and UI tests run in CI (`docs/ci-cd.md`); report CI run links
  instead of local runs. AC 16 is left for the user on TestFlight.
- New launch variable (already listed in `docs/architecture.md` › Runtime configuration):
  `LA_CARTE_NOTIFICATIONS=allow|deny|denied` (DEBUG: fake reminder client; `allow`/`deny` answer the first request,
  `denied` starts denied).

## Design notes (design-lead, optional)
Defaults if design-lead doesn't weigh in (all native `Form` parts, like Appearance):
- Section placement after Appearance; rows on `Theme.surface`; switch `.tint(Theme.switchTrack)` like
  "Heavier first letter".
- Time: compact `DatePicker` (`.hourAndMinute`), tinted `Theme.ink`, no accent.
- Denied row: `.body` `secondaryInk` text, "Open Settings" a quiet text button (design-system "Open Settings" rule).
- Footer: system `Form` footer style (no lone last word).
- [ ] design-lead: confirm or adjust the above; nothing here blocks implementation.

## Question for the owner
Decision 4: should the reminder also fire on a day where missing would only use the weekly free day (streak safe),
or only when missing today would really break it? Default shipped: every day with a streak and no review.

## Out of scope
- Web reminders; APNs / server push (backlog); widget-driven rescheduling.
- Several reminders a day, per-weekday schedules, snooze, custom text, sound choice.
- Notification actions ("Study now" button), deep links, badges, a notification-center delegate (foreground
  banners, open tracking).
- Syncing the reminder setting across devices or to the server.
- Showing freezes or a "free day left" count anywhere.

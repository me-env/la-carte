# QA: 067 Offline launch

Verdict: **FAIL** (3 bugs: 1 iOS, 2 web)
Date: 2027-01-02 · Simulator: iPhone 17 Pro / iOS 27 · Browsers: Chromium + WebKit (Playwright), 390 × 844 @2x
Branch: `qa/offline-launch` from `int/offline-launch` 3f88a37e
Runs (gitignored, on this Mac):
- iOS: `qa/screenshots/067-mock/` (all of `StudyUITests`), `qa/screenshots/067-diag/` (the two spinner tests rerun with
  `continueAfterFailure` and a description of the element, + recordings)
- Web: `qa/screenshots/067-web/web/{chromium,webkit}/`
Commands:
- `scripts/ios-ui-test.sh 067-mock -only-testing:LaCarteUITests/StudyUITests` ❌ 10 passed, 2 failed (bug 1)
- `scripts/ios-ui-test.sh 067-diag -only-testing:…/testStudy_loadingSpinnerOnlyPast2s -only-testing:…/testStudy_offlineNoConnection` ❌ (bug 1 only; every other assertion passed)
- `scripts/web-e2e.sh 067-web e2e/offline-launch.spec.ts` ❌ 14 passed, 4 failed (bugs 2, 3)
- `npx vitest run` (web) ✅ 1119 passed
- Not run: `scripts/e2e.sh` (every UI AC of this spec is a stub flow; no `_liveAPI` variant was added) and the full UI
  suite (brief: affected classes only, Mac load kept moderate; CI runs the full suite). No `--split`.

New tests: `StudyUITests` (CI shard `settings-reminder`, no CI change): `testStudy_offlineNoConnection`,
`testStudy_offlineServer`, `testStudy_loadingSpinnerOnlyPast2s`, `testStudy_cachedCardNoSpinner`,
`testStudy_offlineCachedPhotoCard`; `assertOffline` now also checks the logo (AC 5) for every existing offline test.
Web: `web/e2e/offline-launch.spec.ts`.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1–4, 12, 16 | not UI (unit) | engineer's `RequestTimeoutTests`, `NoConnectionTests`, `StudyNoConnectionTests` (unit run not repeated here) |
| 5 iOS | PASS | `067-diag/study-offline-no-connection-{light,dark}.png`, `067-mock/study-offline-server-{light,dark}.png`: logo 64 × 64 pt, centred (±1 pt), above the message, retry below; all existing offline tests (cannotConnectToHost → "Can't reach your deck") green with the logo check |
| 5 web | PASS | `067-web/web/chromium/web-study-offline-{no-connection,server}-390-{light,dark}.png`; `offline_browserOffline` (setOffline → "No internet connection", aborted online → "Can't reach your deck") green in both browsers |
| 6 iOS | PASS | "No internet connection" 9.98 s (light) / 9.99 s (dark) after `GET /cards/due`; spinner present at 2.6 s and 9 s |
| 6 web | **FAIL (WebKit)** | Chromium: mark from 2 s, "No internet connection" by 12 s. WebKit: "Can't reach your deck" after the stall (bug 2) |
| 7 iOS | PASS | retry with the API back → card (`testStudy_offlineNoConnection`, `_offlineServer`); 018/059 `offlineBackgroundForegroundRecovers`, `offlineControlCenterPeekReloads`, `offlineThenRetry` green |
| 7 web | **FAIL** | retry tapped within 1 s of the offline screen does nothing (bug 3); after 1.5 s it works |
| 8 iOS | **FAIL** | `study.loading` exists from the first frame as an invisible 370 × 702 "Other" element (bug 1). Visually nothing shows (`067-diag/study-loading-early-light.png`) |
| 8 web | PASS | `loading_fastQueue`, polled every 100 ms, both browsers |
| 9 iOS | **FAIL** | same element present at 1.5 s (bug 1); at 2.5 s present; gone with the card ✅ |
| 9 web | PASS | `loading_slowQueue`: absent 1.5 s, visible 2.5 s, gone with the card |
| 10 iOS | PASS (frame caveat, bug 1) | past 2 s `study.loading` resolves to `.activityIndicator` (the engineer's question: yes, but only past 2 s, and its frame is the 370 × 702 container, not the spinner). Drawn spinner centred at 201, 473 pt vs card centre 201, 443 (`067-diag/study-loading-slow-{light,dark}.png`). Fade measured on `067-diag/recordings/testStudy_offlineNoConnection.mp4` (`image-ops.py track 186,458,216,488`): ≈ 0.2 s 10–90 %, consistent with `Theme.Motion.standard` (easeInOut 0.25 s). Reduce Motion path not exercised (a11y deferred) |
| 10 web | PASS | `web-study-loading-slow-390-{light,dark}.png` (launch screen, auth unknown: intended), the mark contains the logo svg |
| 11 | PASS | `testStudy_cachedCardNoSpinner`: cached card on screen at launch, 6 s of 3.5 s-latency reconcile, no `study.loading`, card never left |
| 13 | PASS | `testStudy_offlineCachedPhotoCard`: photo host `*.invalid` (cannotFindHost), queue stalled 12 s: cached card with placeholder (`067-mock/study-offline-cached-photo-light.png`), no spinner, no gap, then "No internet connection"; `reports == []` |
| 14 | PASS (vitest) + browser check | vitest green; but vitest mocks the timeout as `TimeoutError` only, which WebKit doesn't throw (bug 2) |
| 15 | PASS | vitest + `offline_photoWithoutNetwork` (both browsers): photo aborted while offline, card stays as "Photo unavailable", no report |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (iOS and web)
- [x] nothing competes with the centred content; no default blue tint; spinner is the quiet grey system one
- [x] circle buttons aligned, 44 pt (corner buttons + retry, asserted)
- [x] text doesn't wrap or truncate ("No internet connection" fits on one line at 390 px web, iPhone 17 Pro)
- [ ] Dynamic Type XL: deferred (no accessibility checks for now)

design-critic (quick glance, iOS `study-offline-*` pair, light + dark): **GOOD ENOUGH**. The logo ink measures the same
as on caught-up (190 px @3x), and it sits at the same height as caught-up and the spinner. Spacing is logo → message
20 pt and message → retry ≈ 20 pt. Dark-mode contrast is fine. Two optional notes for design-lead, neither blocking:
(a) the mark's ink is about 8.5 pt right-heavy in a centred frame. This comes from the mark itself, and caught-up has
the same offset; an optical shift of about 4 pt in the logo view would fix it everywhere. (b) It asked to confirm that
caught-up and offline use the same rest pose (the caught-up shot may have been mid-animation).

## Bugs
1. **iOS: `study.loading` exists before the spinner shows (AC 8, 9, and the 10 frame).**
   `ios/LaCarteKit/Sources/StudyFeature/StudyView.swift:340` puts `.accessibilityIdentifier("study.loading")` on
   `DelayedProgress()`, whose root is a full-size `Color.clear` with an overlay
   (`ios/LaCarteKit/Sources/DesignSystem/DelayedProgress.swift:14-20`). Repro: `testStudy_loadingSpinnerOnlyPast2s`
   (the stub answers `/cards/due` in 1 s). Expected: no `study.loading` element until the spinner is shown (2 s).
   Actual: from the first frame there is an element of type Other, frame (16, 122, 370, 702), empty label, no children. Past 2 s it
   becomes an activityIndicator, but it keeps the 370 × 702 frame. Nothing is drawn early, so the look is right, but
   the observable criterion fails and a UI test can't tell "waiting" from "spinner shown". Fix idea: put the
   identifier on the `ProgressView` itself (e.g. `DelayedProgress(id:)`, or an identifier applied inside the
   `if isShown` branch).
2. **Web/Safari: a stalled network says "Can't reach your deck", not "No internet connection" (AC 6, WebKit).**
   `web/src/lib/api.ts:47` (`noAnswer`) treats only `error.name === "TimeoutError"` as a timeout. WebKit rejects a fetch
   aborted by `AbortSignal.timeout` with `AbortError: Fetch is aborted`, not `TimeoutError`. I measured this with a
   probe in Playwright WebKit; Chromium throws `TimeoutError: signal timed out`. The session refresh path inherits it
   through `noAnswer(auth.error)`. Repro: `scripts/web-e2e.sh 067-web e2e/offline-launch.spec.ts --project=webkit -g stalledLaunch`.
   Stall `/oauth/session/refresh`, `/cards/due` and `/stats`, then reload. After 10 s Safari shows "Can't reach your
   deck". Fix idea: also count an `AbortError` as a timeout when this request's own timeout signal has fired, for
   example by checking `signal.aborted` and `signal.reason?.name === "TimeoutError"`. The vitest cases
   (`web/tests/api.test.ts:243,284`, `web/tests/session.test.ts:148`) should add the WebKit error shape.
3. **Web: Retry within 1 s of the offline screen does nothing (AC 7).**
   `web/src/lib/session.ts:98` reuses an unanswered refresh for 1 s (`unansweredReuse`, `:38`). After a stalled launch,
   the offline screen appears about 0.4 s after the refresh timed out. A Retry tapped in the next ~0.6 s therefore
   gets "offline" at once: no request goes out and the screen stays. Probe: the first click sent nothing, and a second
   click 4 s later loaded the card. Repro: test `offline_quickRetry` (both browsers). Stall the same routes, reload,
   wait for `study.retry`, let the API back, click at once. Expected: card. Actual: still "No internet connection"
   after 10 s. Fix idea: apply the 1 s reuse only to the launch's own follow-up request, never to a user-initiated
   retry (or clear `unanswered` on `retry()`).

Tooling request: `scripts/ios-ui-test.sh` has no easy way to say "this element is drawn" versus "it exists in the tree".
Today I use `describe()` (a snapshot's type, frame and children) in the test. A shared `Support.swift` helper for
that, documented in docs/testing.md, would make the "appears at T" criteria uniform across specs.

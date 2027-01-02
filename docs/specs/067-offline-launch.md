# 067 — Offline launch: a fast, friendly "No internet connection", and a spinner only past 2 s

Status: ready
Owners: ios-engineer ∥ web-engineer → code-reviewer → qa-validator (design-critic glances at the two new iOS
screenshots before QA's verdict)
Design reference: no new reference. Borrows Study's caught-up mark (the logo at rest, 64 pt, `CurvesView`
`MorphFrame.mark`) and the existing offline layout (message + `CircleIconButton` retry, spec 009c).
Touches: iOS `APIClient/LiveAPIClient.swift` (`response(…)`: request timeout), `APIClient/OAuth.swift` (`post`:
timeout), `DesignSystem/CardPhoto.swift` (`onFailure` passes the error), new `DesignSystem/DelayedProgress.swift`,
`StudyFeature/StudyFeature.swift` (`isNoConnection`, `photoLoadFailed`), `StudyFeature/StudyView.swift` (loading +
offline cases), `StudyFeature/StudyCardView.swift` (photo failure), unit tests. Web `lib/api.ts` (timeout),
`state/study.svelte.ts` (offline reason, photo failure), `components/Study.svelte` (2 s mark, offline logo), vitest.
QA: `LaCarteUITests/` + `web/e2e/`. No API change.
Amends: 009c AC 4 / 009 AC 11 and 034 AC 19 (the loading cue now waits 2 s, and on iOS it is a system spinner, not
the loading mark); 059 "Out of scope" (a shorter request timeout is now in scope); `docs/design-system.md` "Loading
and waiting" (300 ms → 2 s, rewritten in this change).
Source: owner in-app feedback 2027-01-02 on 1.0.14: 451e020f, 773d469a, eff329b3.

## Goal
Opening the app with no usable network shows, within seconds, a calm screen with the logo saying "No internet
connection" (with retry), instead of a blank screen for up to a minute. A fast launch stays exactly as it is: no
indicator at all; a wait that passes 2 s gets a quiet system spinner so the app never looks broken.

## Evidence (why)
- 451e020f: "When I open the app with no internet it shows nothing instead of using cached cards to do or show a cute
  logo saying no internet". 773d469a: "I like how there is no loading indicator when everything is fast" (a
  constraint). eff329b3: "past like 2s of waiting it should show some indicator so the user does not think it's
  broken".
- Activity log, session 05993a00: launched at 10:11:21Z with Study `loading` (`provisional: true`), which lasted
  38.9 s and ended in `studying`, never `offline`. Session 4b4ff7a2: `studying` → `offline` after 16 s → `loading`.

### Root cause of the 39 s blank (code read on main, 1dbb0dad)
1. **The request waits up to 60 s.** The app's client sends every request through `URLSession.shared` with a plain
   `URLRequest(url:)` (`LiveAPIClient.swift:104`, `:330`): `timeoutInterval` is the 60 s default. With no network at
   all iOS fails at once (`notConnectedToInternet`, `waitsForConnectivity` is off), but on a network iOS believes is
   up (weak cellular, the metro between stations, a Wi-Fi without internet) the request waits silently until 60 s
   without a byte. 059's quiet retry deliberately skips `.timedOut`. In 05993a00 the network came back at ~39 s,
   the same request completed, and Study went straight to `studying`: no `offline` was ever reached.
2. **Study's loading state draws nothing, however long.** `StudyView.swift:298` renders `Color.clear`; 009c AC 4's
   loading mark after 0.5 s never shipped on iOS (the web has it, `Study.svelte:91`). `design-system.md` lists this
   as a known gap.
3. **The cached cards were not on screen either.** `provisional: true` with a visible `loading` means the 040
   snapshot was restored (`StudySnapshot.restore`) and then emptied. The only path that empties a provisional queue
   without a load is `photoLoadFailed` (`StudyFeature.swift:749-760`): offline, a photo-prompt card's photo fails,
   Study treats it as a broken photo, skips the card, sends a report (which fails offline), and once no card is left
   sets `.loading`. To confirm: `activity_log(session="05993a00…")` should show `photo_failed` (side `front`) at
   ~10:11:21-22Z. Either way it is a bug: a missing network is not a broken photo.
4. **A shown cached card is replaced by the error** (4b4ff7a2): `queueResponse(.failure)` sets `.offline` even while a
   provisional card is on screen (040 decision 4, backlog 116).

## Decisions
1. **v1 is a fast, friendly offline screen; no offline studying.** Studying cached cards offline needs ratings kept on
   the device and replayed later: a persistent queue, an API that accepts a past `reviewed_at` on `POST
   /cards/{id}/review` (it doesn't today: `ReviewCreate` has only the rating), idempotent replay, and rules for
   re-rates, sibling hold-back and the new-card ladder. That is its own spec (backlog 9, now with a user report).
   A cached card that is readable but can't be rated would be a dead end. See the owner question at the end.
2. **Every app request gives up after 10 s without data** (`URLRequest.timeoutInterval = 10`, an idle timeout, not a
   total one). Observed healthy loads take 36 ms to 4.4 s (060). The web does the same with `AbortSignal.timeout`,
   except the Anki import upload (server work can be long). No `NWPathMonitor`, no `waitsForConnectivity`.
3. **The offline screen says why.** A failure whose `URLError` code means the phone has no usable network
   (`notConnectedToInternet`, `networkConnectionLost`, `timedOut`, `dataNotAllowed`, `internationalRoamingOff`,
   `cannotFindHost`, `dnsLookupFailed`) shows **"No internet connection"**; anything else (HTTP 5xx,
   `cannotConnectToHost`, decoding) keeps **"Can't reach your deck"**. Both show the logo at rest above the line and
   the retry button below. `timedOut` counts as no network: on a phone a stalled network is far more likely than a
   stalled server, and the server's health is watched separately (060).
4. **The loading rule becomes "nothing under 2 s, then a system spinner"** for every screen (`design-system.md`). On
   iOS, a new `DelayedProgress` view in DesignSystem shows nothing for 2 s, then fades in a system `ProgressView`. The
   delay is purely visual, so it lives in the view (`.task` + `Task.sleep`), not in State: nothing in the reducer or
   the activity log depends on it (`tca-conventions.md` updated). The web keeps its pulsing loading mark, now after
   2 s instead of 0.5 s.
5. **A photo that fails for lack of network is not broken.** `CardPhoto`'s `onFailure` passes the error; Study skips
   and reports the card only when the error is not a no-network error (decision 3's list). A no-network failure
   leaves the card on screen with the photo's failed placeholder and logs `photo_failed` as today.

Accepted edge: launching offline with a cached queue shows the cached card until the load fails (about 1 s for an
immediate failure, thanks to 059's retry; up to 10 s on a stalled network), then the offline screen cross-fades in.
Keeping the card studyable is backlog 116 / backlog 9, not v1.

## User stories
- As the user, when I open the app without internet, I see the logo and "No internet connection" with a retry
  within about 10 s, never a blank screen.
- As the user, when my deck loads quickly, I see no spinner at all; when it takes more than 2 s, I see a quiet
  spinner until it arrives.
- As the user, when the internet comes back, retry (or returning to the app) brings my cards back, as today.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | iOS: every request built by the app's `APIClient` (`LiveAPIClient.response(…)`, all methods) and the session refresh (`OAuth.post`) has `timeoutInterval == 10`; the widget's client and the activity uploader are unchanged | unit (capture the `URLRequest` in the `load` closure) |
| 2 | iOS: a queue load failing with `URLError(.timedOut)` → `phase == .offline`, `isNoConnection == true`, no retry (059 AC 5 unchanged) | unit |
| 3 | iOS: a queue load failing with each code of decision 3's list (after 059's single retry for the non-timeout ones) → `.offline`, `isNoConnection == true`; with `cannotConnectToHost` or an `APIError` 500 → `.offline`, `isNoConnection == false`; a 401/403 still → `unauthorized` | unit (parameterised) |
| 4 | iOS: a rating failing offline (`reviewResponse(.failure)`) sets `isNoConnection` by the same rule | unit |
| 5 | Offline, no-network: Study shows the logo at rest (`study.offlineLogo`, 64 pt, centred), then `study.message` "No internet connection", then `study.retry`; server failure: same layout, `study.message` "Can't reach your deck" | UI (iOS: stub stalls `GET /cards/due` 12 s → offline at ~10 s; web: route aborted with `net::ERR_INTERNET_DISCONNECTED` / `context.setOffline(true)`) |
| 6 | Launch with the API stalled: `study.message` shows "No internet connection" no later than 12 s after launch (10 s timeout + margin), and `study.loading` is visible from ~2 s until then | UI (iOS + web) |
| 7 | Tapping `study.retry` with the API back → `study.card` appears; 018's 30 s offline reload and the `.active` reload still recover by themselves (existing tests stay green) | UI (iOS + web) |
| 8 | A queue answering in 1 s (stub delay 1 s, no snapshot): `study.loading` never appears (checked every 100 ms until `study.card` exists) | UI (iOS + web) |
| 9 | A queue answering in 3.5 s (no snapshot): `study.loading` is absent at 1.5 s, present at 2.5 s, gone once `study.card` appears | UI (iOS + web) |
| 10 | iOS: `study.loading` is a system `ProgressView` (no text, no logo), centred where the card will be; it fades in with `Theme.Motion.standard` (Reduce Motion: appears without fade). Web: the existing loading mark (`Logo variant="loading"`, `data-testid="study.loading"`) after 2 s | UI (iOS: element type `activityIndicator`) + screenshot |
| 11 | A cached (provisional) card or any other content on screen never shows `study.loading`, however long the reconcile takes | UI (iOS: snapshot launch with 3.5 s delay, as `InstantFrameUITests`) |
| 12 | iOS: `photoLoadFailed` with a no-network error (decision 3's list) neither removes the card, nor sends `reportCard`, nor changes the phase; `photo_failed` is still logged. With another error (HTTP 404 body, `cannotDecodeContentData`) the 014d/015 behaviour is unchanged (front: skipped and reported) | unit |
| 13 | iOS: launch with a cached queue whose first card is a photo prompt and no network: the card stays (placeholder photo) until the load fails, then the offline screen of AC 5 appears; no `brokenPhoto` report is sent | UI (stub: snapshot kept with `LA_CARTE_KEEP_QUEUE=1`, photo URL and queue both unreachable) |
| 14 | Web: every `api.ts` request except `importAnki` aborts after 10 s; an abort or a fetch `TypeError` while `navigator.onLine === false` → offline phase with `noConnection: true` ("No internet connection"); any other transport failure or 5xx → `noConnection: false` ("Can't reach your deck") | vitest |
| 15 | Web: `photoFailed` while `navigator.onLine === false` neither skips nor reports the card | vitest |
| 16 | Activity log unchanged in shape: the offline `screen_state` and `api_error` (with `error: "timedOut"` etc.) still come through; no new event | unit (existing 060 tests stay green) |

## Screens & states
Study only. States (light + dark, iOS and web):
- `study-loading-slow`: no content, the load past 2 s: the centred spinner (iOS) / loading mark (web).
- `study-offline-no-connection`: logo at rest, "No internet connection", retry.
- `study-offline-server`: logo at rest, "Can't reach your deck", retry (iOS: stub returns 500 to `/cards/due`).
Web files go to `qa/screenshots/<run>/web/` with the same names. design-critic looks at the iOS pair
`study-offline-*` (logo size and spacing against the caught-up screen) before QA's verdict.

Layout (iOS, inside the existing `centeredMessage`): `VStack(spacing: Theme.Spacing.m)`: `LaCarteLogo()` 64 × 64
(no animation, no tilt), `message(…)`, the existing `CircleIconButton("arrow.clockwise")`. Web: `<Logo class="size-16" />`
above the existing message and `IconButton`.

## TCA shape (iOS)
- Module: `StudyFeature` (unchanged composition). DesignSystem gains `DelayedProgress` (reusable by Cards, backlog 171).
- State: `var isNoConnection = false`: set whenever `phase` becomes `.offline` from a failure (true for decision 3's
  codes), read by the view only while `.offline`. No other new field.
- Actions: `photoLoadFailed(cardID:url:side:isNoConnection:)` gains the flag (the view computes it from the error
  `CardPhoto` passes). No new action for the spinner.
- One helper, `URLError.Code.isNoConnection` (or `static let noConnection: Set<URLError.Code>`), in `APIClient`, used
  by the reducer and by `StudyCardView`. `CardPhoto.onFailure` becomes `((any Error) -> Void)?` (DesignSystem stays
  free of APIClient).
- `StudyView` `.loading`: `centeredMessage { DelayedProgress().accessibilityIdentifier("study.loading") }`. `.studying`
  with no card (visible `loading`, 060) shows the same.
- Dependencies: unchanged (`apiClient`, `continuousClock`).
- Delegate actions: none.

## API / MCP changes
None.

## Accessibility identifiers
- `study.loading` (new on iOS; existing on web): the delayed spinner / loading mark. On web the launch session
  refresh (auth unknown, before Study mounts) shows the same mark with the same id on purpose, so AC 6 reads one id.
- `study.offlineLogo` (new, iOS + web): the logo on the offline screen; VoiceOver: an image labelled "Alfred la
  Carte" (as the caught-up mark).
- Existing: `study.message`, `study.retry`, `study.card`, `study.photo`.

## Out of scope
- Studying cached cards offline and syncing ratings later (backlog 9) and keeping a shown card when the reconcile
  fails (backlog 116).
- Reloading the moment the network returns (`NWPathMonitor`); 018's 30 s offline reload, `.active` and retry stay the
  ways back.
- Cards' loading rule and on-disk cache (backlog 171, now with the 2 s threshold) and the web Cards cue (161).
- A new illustration: the logo at rest is the "cute" part.
- The widget's and Deck's offline messages.
- Re-loading a photo that failed for lack of network while the same card stays on screen online (the placeholder
  stays until the card view is redrawn, e.g. after the offline screen).

## Owner question
v1 replaces the blank screen with a logo + "No internet connection" screen within 10 s, and the cached card is
not studyable offline. Is that enough for now, with offline studying (ratings synced later, backlog 9) as a separate,
larger spec? Recommended: yes, ship this first.

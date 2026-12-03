# 040 — Instant first frame: Study never waits on the network to show something

Status: ready
Owners: api-engineer (040a) ∥ ios-engineer (040b), coding against the contract below → code-reviewer →
design-critic (blind A/B of the transition, 040b only) → qa-validator; secrets-guard before the push.
Amends: 001 / 018 (what `.active`, `.inactive` and the timer do while caught up; the caught-up subtitle), 037 (one
interplay rule, decision 9). Touches: `api/src/la_carte_api/rest.py` (+ tests), `ios/LaCarteKit/Sources/{APIClient,
StudyFeature,AppFeature}`, `docs/architecture.md`, `docs/tca-conventions.md` (done in this change). `web/`: nothing.
Design reference: the Study screens as they are (`study-card`, `study-caughtup` from the 035 / 038 QA runs); no new
look, only how the screens hand over to each other.

## Goal
The owner: "I was on All caught up, now a card is due; when I open the app there's a delay before the question
appears and glitches in between. Reduce this time to zero; the first decision to display something should not be
gated by a network call." After this ships, opening or returning to the app shows the right screen on its first
frame, from what the app already knows (the server's own answer, fetched earlier), and the network only confirms or
corrects it afterwards. The screens hand over with one cross-fade, never through an empty or stale frame.

## User stories
- As the user, caught up, I come back to the app after a card became due and see the question at once.
- As the user, I launch the app cold and see the card I left (or "All caught up") at once, not a blank screen.
- As the user, I never read "Next card 3 min. ago", and Study never flashes empty between two screens.

## What happens today (ios-engineer's code read, 2026-12-02)
- Warm foreground: backgrounding cancels the timer; on `.active` Study fetches `dueCards(100)` ∥ `stats()` (plus a
  token refresh after 1 h). Meanwhile the stale caught-up screen shows "Next card 3 min. ago" (relative numeric
  format of a passed date); then caught-up is cut (no transition; `curves = nil` empties it at once), ~0.25 s of
  nothing, the card fades in, the counter capsule pops in, a person photo arrives later.
- Cold launch: `.loading` is `Color.clear` for one or two round trips.
- The app can't do better alone: `/cards/due` only answers "what is servable now", and the app must not compute
  servability itself (burying, order: the API is the single source of truth).

## Decisions
1. **Ask the server ahead of time.** `GET /cards/due` takes an optional `at`: the queue exactly as `_queue` computes
   it at that moment, assuming nothing changes meanwhile (`deck.due_cards` already takes `now`). The app never
   decides which card is due; it only compares its clock with the server's `next_due`, as the 018 timer already does.
2. **Which moment: `at = next_due`.** While caught up with a `nextDue`, Study fetches `upcomingCards(at: nextDue,
   limit: 100)` once (same batch size as `dueCards(100)`) and keeps the answer as `upcoming {at, cards}`. By the
   API's definition of `next_due`, it is non-empty unless the deck changes. Cards becoming due later than `at` come
   with the reconciliation (decision 4); no bigger window, no per-card times on the device. No upper bound on `at`:
   any future moment is a valid question, and the app persists the answer (decision 6), so a launch days later is
   instant too. A past `at` is "now".
3. **Promotion is synchronous.** On `.scenePhaseChanged(.inactive)`, `.scenePhaseChanged(.active)` and
   `.autoRefreshFired`, if Study is `.caughtUp(nextDue: N)` with `N ≤ date.now` and `upcoming.at == N` with cards,
   the same action makes Study `.studying` with those cards (first one unrevealed), `isProvisional = true`,
   `upcoming = nil`, then starts the usual queue fetch. `.inactive` is included because it arrives on the way back
   from the background, before `.active`; it only promotes, it never fetches (018 kept). The same guard as today
   applies (`!isReviewing, !isRerating, editing == nil, !isSavingEdit`).
4. **Reconciliation: the server wins, through today's rule.** The fetch that follows a promotion or a restore lands
   in `queueResponse` unchanged: the server's list replaces the provisional one; if the visible card is still served
   it stays first, with the server's content, revealed or not; if it is not served any more (deleted, reported,
   reviewed elsewhere) the server's first card replaces it, unrevealed, even if it was revealed: it can't be studied.
   Empty → caught up / empty as the server says. `isProvisional` becomes false. No step notice (`afterRating: false`).
   A failure while provisional goes `.offline` as today: studying needs the server.
5. **Rating a provisional card is not blocked.** It is sent at once (an inert button would be a worse glitch, and
   reading + revealing takes longer than the reconciliation round trip). Its `review` cancels the in-flight load as
   today, so `reviewResponse` refetches the queue (`afterRating: true`) **whenever `isProvisional`**, not only when the
   batch is empty; the next provisional card shows meanwhile. Accepted risk: a card reviewed on another device in the
   gap gets an early second review (FSRS handles early reviews); a deleted one fails as today.
6. **Persist the last queue for cold launch.** `StudySnapshot {baseURL, cards, stats, upcoming}` in
   `@Shared(.fileStorage(URL.cachesDirectory/"study-queue.json"))`, the app's own container (never the App Group: the
   widget doesn't need card text), default file protection (Complete Until First User Authentication: readable by a
   prewarmed launch, encrypted at rest before the first unlock), excluded from backups by being in Caches (the OS
   may purge it: that only costs one slow launch). Kept in step by the reducer: `cards` on every change of
   `state.cards` (a rated, reported or skipped card leaves it, so a cold launch never re-shows a rated card), `stats`
   on every `/stats` answer, `upcoming` on every change.
7. **Restore in `State.init`, synchronously.** `@Shared` loads the file when the state is created, before the first
   frame. A pure `StudySnapshot.restored(now:)` decides: cards → `.studying`, provisional; no cards, `stats.total ==
   0` → `.empty`; else `.caughtUp(nextDue)`, promoted at once if `nextDue ≤ now` and `upcoming` matches (decision 3);
   ladder from `stats`; curves state created when caught up (the `onChange` that creates it doesn't fire for an
   initial value). `now` is `@Dependency(\.date.now)`. Then `.onAppear` fetches as today (= reconciliation).
8. **One account, one snapshot.** No user id is known on the device, and none is needed: every way to another
   account goes through a cleared snapshot. Cleared (`nil`) on `.signedOut`, on `unauthorized` (session expired), on
   `.notSetUp`; and dropped at `.onAppear` when `snapshot.baseURL != apiClient.baseURL()` (phase back to `.loading`).
   Test and dev launches never inherit one: `bootstrap()` deletes the file when the launch environment sets
   `LA_CARTE_API`, `LA_CARTE_API_URL` or `LA_CARTE_API_TOKEN`, unless `LA_CARTE_KEEP_QUEUE=1`.
9. **037 stays meaningful.** Promotion and restore start no `study_latency` measure, and the `cardAppeared` they cause
   logs nothing (037 AC 9). A rating of a provisional card is measured as usual; its reconciling fetch lands after the
   next card appeared, so `refill_ms` stays null: "refill" still means "the rated card was the last one".
10. **View polish.** (a) The caught-up subtitle never shows a passed time: `StudyView.nextDueText(_:now:)` returns nil
    when `nextDue ≤ now` (the view passes `.now`; formatting only). (b) Study's screens (loading, card, caught up,
    empty, offline, signed out) hand over with **one cross-fade**: the outgoing screen fades out while the incoming
    fades in, together, `Theme.Motion.standard` (0.25 s), same under Reduce Motion (opacity only). The outgoing
    caught-up screen stays drawn through its fade (today `curves = nil` empties it at once: keep the curves view
    drawn, e.g. drop `curves` once caught up is left but let the view keep its last content, or keep the state
    until the next caught up; engineer's call, the observable rule is "no frame where the logo vanishes before
    fading"). The card's own fade-in must not stack after it (no gap, then a second fade). Card → next card after a
    rating is unchanged (insertion fades, removal is immediate, spec 017/019). (c) The counter capsule fades in and
    out (`.transition(.opacity)`, `Motion.standard`) instead of popping. During a provisional queue the counter shows
    what the restored or last ladder gives (often the batch count "to review"); the reconciled stats may change it
    with the existing numeric transition.
11. **Not in this spec**: person photo prefetching (a photo prompt still loads its image after the card shows; backlog
    #114), an on-device metric of resume time (backlog #115), the system's app-switcher snapshot (iOS shows the last
    drawn screen during the zoom-in animation, before the app draws; nothing the app can change without blanking it).

## API / MCP changes (040a)
- **`GET /cards/due?limit=&at=`**: `at` optional ISO 8601 datetime (naive = UTC, as `/cards/curves`); the server
  calls `deck.due_cards(session, user, limit, now=max(at, utcnow()))`. Unparsable → 422 (FastAPI's default). Response
  unchanged (`[Card]`). No `at` → exactly today.
- **MCP**: none (`due_cards` keeps its arguments; agents quiz now, not ahead).
- **Web**: none. A browser tab reloads on focus and caching card text in the browser is out of scope; the contract
  change is one optional query parameter with an unchanged response, so `web/src/lib/types.ts`, `api.ts` and
  `decoding.test.ts` need no change, and neither does iOS `DecodingTests` (the all-sides rule is about shapes).
- **iOS contract** (040b): `APIClient.upcomingCards: (_ at: Date, _ limit: Int) async throws -> [Card]` →
  `GET cards/due?limit=<limit>&at=<at>`, `at` formatted `.iso8601` (UTC, `Z`) after **rounding up to the next whole
  second** (a `next_due` with microseconds truncated down would ask for a moment just before the card is due).
  `dueCards` is unchanged (no stub churn in existing tests). `InMemoryAPIClient.upcomingCards` serves its queue
  evaluated at `max(at, now)`.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | `GET /cards/due?at=<now+2h>` returns a review card due in 1 h and not one due in 3 h; a card buried by a sibling's review until now+1 h is served with `at=now+2h` and not without `at`; the order is `_queue`'s at `at`; `limit` applies | pytest |
| 2 | `at` in the past or omitted returns exactly the current queue; a naive `at` is read as UTC; `at=abc` → 422; `due_cards` MCP tool unchanged | pytest |
| 3 | `LiveAPIClient.upcomingCards(at, 100)` with `at = 10:15:00.4Z` sends `GET cards/due` with `limit=100` and `at=…T10:15:01Z`; a whole-second `at` is sent as is; the body decodes like `dueCards` | unit (APIClientTests, stubbed `load`) |
| 4 | A `queueResponse` that makes Study `.caughtUp(nextDue: N)` starts one `upcomingCards(N, 100)`; its success stores `upcoming = {at: N, cards}`; a later caught-up response with the same N fetches nothing more; a different N replaces it; `nextDue` nil, studying or empty → `upcoming = nil` and no request; a response arriving after the phase left `.caughtUp(N)` is ignored; a failure leaves `upcoming` nil and changes nothing else | unit |
| 5 | Caught up with N = now − 1 s and `upcoming(at: N)` holding 2 cards: `send(.scenePhaseChanged(.active))` itself (before any `receive`) sets `.studying`, `cards` = the 2 cards, `isRevealed` false, `isProvisional` true, `upcoming` nil; then a `dueCards` ∥ `stats` fetch runs. Same for `.autoRefreshFired`; `.inactive` promotes the same way and starts no fetch | unit (TestStore) |
| 6 | No promotion when N > now, when `upcoming.at != N`, when `upcoming` is empty, or while re-rating / editing (the existing guard): the phase stays `.caughtUp` and today's behaviour runs | unit |
| 7 | Reconciliation: visible provisional card still served → stays first with the server's fields and its reveal state; not served → the server's first card, unrevealed (even if it was revealed); empty → `.caughtUp` / `.empty` per stats; `isProvisional` false; no step notice; a failure → `.offline` | unit |
| 8 | Rating the first of 2 provisional cards sends the review at once; on its success the second card shows (still provisional) and a queue fetch with `afterRating: true` runs; its response reconciles. Not provisional: unchanged (ladder only while cards remain) | unit |
| 9 | 037: promotion, restore and the reconciling fetch log no `study_latency`; rating a provisional card (with a card left) logs `study_latency` `outcome: next_card`, `refill_ms: null`, ending on the next card's `cardAppeared` | unit (activity spy) |
| 10 | The snapshot follows Study: after a queue response it holds `baseURL`, `cards`, `stats`; a rated, reported or front-photo-skipped card leaves `snapshot.cards`; an inline edit updates it; `upcoming` is saved when stored and removed on promotion; a post-rating `/stats` updates `snapshot.stats` | unit (in-memory file storage) |
| 11 | `StudySnapshot.restored(now:)`: with cards → `.studying`, provisional, ladder from stats; no cards, N > now, upcoming → `.caughtUp(N)` with `upcoming` kept and curves state present; no cards, N ≤ now, matching upcoming → `.studying` provisional; `stats.total == 0` → `.empty`; no snapshot → `.loading` (today) | unit |
| 12 | `.onAppear` with a snapshot whose `baseURL` differs from `apiClient.baseURL()` → `.loading`, `cards` empty, snapshot nil, then the fetch; not configured → `.notSetUp` and snapshot nil; `.signedOut` and a 401 (`unauthorized`) → snapshot nil | unit (Study + AppFeature) |
| 13 | The snapshot file is `cachesDirectory/study-queue.json`, not in the App Group container; `bootstrap`'s rule deletes it for an environment with `LA_CARTE_API`, `LA_CARTE_API_URL` or `LA_CARTE_API_TOKEN` and keeps it with `LA_CARTE_KEEP_QUEUE=1` or with none of them (pure function of the environment) | unit |
| 14 | `StudyView.nextDueText(N, now:)` is nil for N ≤ now and today's text, unchanged, for N = now + 3 min (`"Next card " +` the relative numeric format) | unit |
| 15 | **Warm foreground, zero wait**: mock deck `LA_CARTE_DUE_IN=15`, `LA_CARTE_LATENCY_MS=5000`: rate every card → "All caught up"; press Home; wait until the cards are due; `activate()`: `study.card` exists ≤ 2 s after `activate()` returns (a network-gated path needs ≥ 5 s), and `study.message` ("All caught up") is not in the tree at the first query after `activate()`. Screenshot `study-resumed` | UI (mock) |
| 16 | **Cold launch, zero wait**: same deck with `LA_CARTE_KEEP_QUEUE=1`, a card on screen; terminate; relaunch with `LA_CARTE_DUE_IN=-60`, `LA_CARTE_LATENCY_MS=5000`, `LA_CARTE_KEEP_QUEUE=1`: `study.card` showing the same front exists ≤ 2 s after `launch()` returns; after the reconciliation (≤ 8 s) it is still the same card. Screenshot `study-launch-restored`. Without `LA_CARTE_KEEP_QUEUE` the relaunch starts empty as today (no leak between tests) | UI (mock) |
| 17 | **One cross-fade**: in a recording of AC 15 (and of a fresh install's first load), no frame between "All caught up" and the card is empty (neither the logo nor the card text drawn), the logo is never cut (it fades), the card fades in once, the counter capsule fades in (no pop), and the whole change lasts ≤ 0.3 s. Light + dark | UI (`--record`, QA inspects frames) |
| 18 | The caught-up subtitle never reads "ago": covered by AC 14; `study-caughtup` re-captured as no-regression | unit (AC 14) + UI (screenshot) |
| 19 | Existing Study, App and APIClient tests pass; changes only for new State fields' defaults and `@Shared` snapshot assertions | unit |
| 20 | Live (e2e.sh): caught up on a seeded deck, then a card comes due (seed one due in ~20 s), background/foreground: the card shows at once and stays after the real API answers | UI (live) |

## Screens & states
No new screen. QA captures (light + dark): `study-resumed` (AC 15), `study-launch-restored` (AC 16), and the
existing `study-card`, `study-caughtup` as no-regression. Recordings for AC 17 go to `qa/screenshots/<run>/` with
the run's report naming the frames inspected.

QA hooks (built by ios-engineer, DEBUG and `mock*` modes only, listed in `docs/architecture.md`):
- `LA_CARTE_LATENCY_MS=<ms>`: every `dueCards`, `upcomingCards`, `stats`, `review`, `reportCard` call of the mock
  sleeps that long first (prod-like: 300–600; the zero-wait ACs use 5000 so a gated path can't pass).
- `LA_CARTE_DUE_IN=<s>`: every mock card is a started review due `<s>` s after launch (negative = already due), and
  the mock serves by the real clock instead of its fixed launch `now`. Fixture ids stay fixed across launches.
- `LA_CARTE_KEEP_QUEUE=1`: keep the snapshot across a test launch (decision 8).

## TCA shape (iOS, 040b)
- Module: `StudyFeature` (unchanged composition). `APIClient`: `upcomingCards` (+ live, in-memory, hooks).
  `AppFeature/Bootstrap`: the snapshot-deleting rule.
- State: `upcoming: Upcoming?` (`struct Upcoming: Codable, Equatable { at: Date; cards: [Card] }`),
  `isProvisional = false`, `saved: SavedSnapshot` (wraps `@Shared(.studySnapshot) var value: StudySnapshot?`; its `==` is always true, see docs/tca-conventions.md, so snapshot writes are checked with `#expect` on the file). `State.init()` restores
  (decision 7). `StudySnapshot` and the `.studySnapshot` key live in `StudyFeature` (public: `bootstrap` needs the
  file URL).
- Actions: new `upcomingResponse(Result<[Card], any Error>, at: Date)`; `scenePhaseChanged(.inactive)` now promotes.
  The promotion is one private helper shared by `.inactive`, `.active` and `.autoRefreshFired`.
- Effects: `upcomingCards` runs under `CancelID.load` (a newer load cancels it). Snapshot writes:
  `state.$snapshot.withLock`, from one `.onChange(of: \.cards)` plus the `stats` / `upcoming` sites.
- Dependencies: `apiClient`, `date` (already used). No new client.
- Delegate actions: none new.

## Accessibility identifiers
None new. Used: `study.card`, `study.front`, `study.message`, `study.nextDue`, `study.remaining`.

## Privacy
- Card text, the last queue and stats are now kept **on the device**, in the app's own sandbox (Caches, encrypted at
  rest by iOS data protection, not in backups, not shared with the widget), and deleted on sign-out or an expired
  session. Nothing new leaves the device or reaches the server.
- App Store label: no change ("collected" means sent off the device). `/privacy`: no change needed; it describes
  what we collect. If the owner wants it said, one generic sentence fits under "How your data is protected": "The
  app keeps a copy of the cards it is about to show on your device, so it opens instantly; signing out deletes it."
  (manager's call with the owner; not required for this spec).

## Phases
- **040a, api-engineer** (`api/**`): `at` on `/cards/due` + pytest (AC 1–2), architecture table. Small; deploy alone.
- **040b, ios-engineer** (`APIClient/**`, `StudyFeature/**`, `AppFeature/**`; `StudyFeature/**` lane: one at a time),
  against the contract with the in-memory client, in this order (each step green on `scripts/ios-test.sh`):
  1. View polish (decision 10) — visible on its own, fixes the glitches even before the rest;
  2. `upcomingCards` + upcoming + promotion + reconciliation + provisional rating (AC 3–9);
  3. snapshot, restore, clearing, bootstrap rule, QA hooks (AC 10–13).
- **design-critic**: blind A/B of the AC 17 recording, current vs new, before QA (team rule for design evolutions).
- **qa-validator** after both merge: AC 15–18 (mock, only the Study UI test classes), AC 20 (live).

## Out of scope
- Person photo prefetching / an image cache (backlog #114).
- Measuring resume time on the owner's iPhone (`study_resumed` activity, backlog #115).
- Offline studying (rating without the server), any device-side scheduling, the web app, MCP.
- A logo or skeleton on a first-ever launch (no snapshot yet): it stays blank until the first answer, then
  cross-fades (decision 10b).
- The iOS app-switcher snapshot shown during the system's zoom-in animation.

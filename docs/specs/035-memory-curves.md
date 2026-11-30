# 035 — Memory curves behind the caught-up logo

Status: ready (low priority: start only when nothing else wants the `StudyFeature` lane)
Owners: design-lead (morph + chart look, step 0) ∥ api-engineer (step 1) → ios-engineer (step 2) → qa-validator
Depends on: nothing new. Uses `reviewlog.stability_before` / `last_review_before` (spec 021) and the caught-up
mark (`LaCarteLaunchMark`, `study.logo`).
Design reference: the caught-up screen as it is (`StudyRenders`: `screen-study-caughtUp-*`); feel from
`docs/design/reference/02-editor-light.jpg` / `01-editor-dark.jpg` (one quiet thing on paper) and
`05-theme-forest.jpg`. Chart look: Apple's Health and Fitness trend charts (thin lines, almost no axes), not
Vyst (it has no chart).

## Goal
User request (2026-11-30): "Once we are all set (card finished) the logo appears. On click of this logo: make the
card of the logo leave and the curve becomes a real one, part of a chart showing the learning / forgetting curve,
one line per item we just reviewed. And a Show all button that shows curves for all items (only if reviewed at
least once). Animate only the first one from the logo. Make the plot minimalist and clean."

The logo is already the idea: a card crossed by a forgetting curve that rises (a review) then decays. After a
session, tapping it turns that drawing into the real data: your memory of each card you just reviewed, over time.

## Decisions
1. **"Just reviewed" = today** (the user's local day), not "this app session". Reasons: the server already owns
   "today" (`reviewed_today`, streak, the widget); it survives an app relaunch (opening the app at caught-up after
   a session still shows that session); an agent quiz (`review_card` over MCP) counts, as it does for the streak;
   and the client keeps no session list. The caught-up screen is reached about once a day (milestones only pause
   Study, they don't show caught-up), so "today" and "this session" are almost always the same cards.
2. **"Learning / forgetting curve" = the sawtooth.** Each card's line is its retrievability R(t) (0–100 %) over
   time: at every review it jumps back to 100 %, then decays at that review's stability, more slowly each time
   the card is remembered. The decays are the forgetting curve; the rising, flattening teeth are the learning
   curve. This is also exactly the logo's shape (a vertical rise, then the decay), which is what makes the morph
   read. The line continues past "now" into the future (the prediction until the next review).
3. **The client computes R(t); the API returns parameters.** The API stays the source of truth for the memory
   state (stability, last review, the review log, the decay parameter). Drawing a published formula over those
   numbers is display, not scheduling: the device never decides what is due.
4. **One fixed window.** x runs from `start` to `now + 30 days`, where `start = max(earliest plotted review,
   now − 30 days)`. Older history is clipped at the left edge. For cards first seen today the past is a sliver at
   the left (today's learning steps as a near-vertical rise) and the 30-day future fills the chart, like the logo.
5. **No new screen.** The chart replaces the 64 pt logo in place on the caught-up screen and stays until Study
   leaves caught-up (new cards due, spec 018 auto-refresh). No close button, no reverse animation (v1).
6. **Prefetch.** Today's curves are fetched when caught-up appears (one small request), so the tap morphs at
   once. "Show all" fetches on first tap and caches.
7. **First line = the most recently reviewed card** (the last one rated: the card the user just saw). It is the
   only animated line and the only accent element (proposal for design-lead, below).
8. **iOS first, Swift Charts.** `Chart` + vectorized `LinePlot` (iOS 18+; we target 26) for the lines; a
   `chartOverlay` hosts the morphing shape. The web app (034) gets the same endpoint later (backlog row 86).

## User stories
- As the user, after finishing my reviews, I tap the logo and see how well I'll remember each card I just
  reviewed, and how that will fade until its next review.
- As the user, I tap "Show all" to see every card I've ever reviewed, and "Today" to go back.

## Retrievability (FSRS 6, `fsrs` 6.3.3, `Scheduler(enable_fuzzing=False)`, default parameters)
```
decay  = w[20]                       (0.1542 today; the API sends it)
factor = 0.9^(−1/decay) − 1          (0.980346…)
R(t)   = (1 + factor · t / S)^(−decay)   t = days since the segment's review (continuous), S = stability (days)
```
R(S) = 0.9 by construction. The library floors `t` to whole days for scheduling; the chart uses continuous `t`
(a smooth line that agrees with the library at whole days). Reference values (from the library):
S 3, t 3 → 0.900000; S 3, t 10 → 0.799507; S 0.5, t 30 → 0.532120; S 20, t 30 → 0.869825.

**A card's line** (all timestamps from the API):
- For each review in `reviews` (ascending): if `stability_before` and `last_review_before` are set, the segment
  from `last_review_before` to `reviewed_at` with S = `stability_before`; then a vertical jump to 100 % at
  `reviewed_at`. Null (the card was new, or the row predates spec 021) = no segment before that review; the line
  starts at 100 % there.
- The last segment: from `last_review` with S = `stability` to the window's end. The part after `now` is the
  prediction.
- Clipped to the window. A segment that starts before `start` enters at the left edge at its R(start).
- Sampling: each segment is evaluated at the window's 120 evenly spaced columns that fall inside it, plus its two
  ends. So a card has at most 120 + 2 × (reviews in the window + 1) points, whatever its history.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | `GET /cards/curves` returns `decay` (the scheduler's `parameters[20]`) and every card of the caller with `last_review` set, ordered by `last_review` descending (ties: id), each with `id`, `stability`, `last_review` and its `reviews` ascending by `reviewed_at`. Never-reviewed cards are absent. | pytest |
| 2 | `?since=<ISO 8601 with offset>` keeps only cards with at least one review at or after `since`. | pytest |
| 3 | `?from=<ISO 8601>` keeps only reviews at or after `from` in each card's `reviews`; a card is not dropped for having none in the window (its last segment still draws). Without `from`, all reviews. | pytest |
| 4 | Each review carries `reviewed_at`, `rating`, `stability_before`, `last_review_before` (null when the card was new or the row predates spec 021). | pytest |
| 5 | Deleted cards are absent (their logs stay in the table); another user's cards never appear (cross-user matrix of 030a). An invalid `since`/`from` returns 422. | pytest |
| 6 | `Retrievability.value(days:stability:decay:)` matches the four reference values above to 1e-6, and the API's `decay` is used (a fixture with decay 0.5 changes the result). | unit |
| 7 | `CardCurve.points(in: window)` builds the sawtooth exactly as specified: a segment per review with `stability_before`, a jump to 100 % at each review, the last segment from `last_review`, clipping at `start`, and at most 120 + 2 × (reviews in window + 1) points. | unit |
| 8 | When Study enters caught-up, `curves` state is created and fetches `GET /cards/curves?since=<start of local day>&from=<now − 30 d>` (dates from `\.date` and `\.calendar`). Leaving caught-up (phase `studying`, `empty`, `offline`, …) clears it; the next caught-up starts again from the logo. A caught-up → caught-up refresh (new `nextDue`) keeps it. | unit |
| 9 | If today's response is empty, the feature fetches all (`from` only) and opens in Show all mode with no `curves.showAll` button. If that is empty too, or a fetch fails, `study.logo` stays as it is today: not a button, no message. | unit |
| 10 | Once curves are loaded, `study.logo` is a button (`.isButton`, label "Memory curves"). Tapping it: the logo's card leaves, its pink curve morphs into the first line (the most recently reviewed card) at its place in `curves.chart`, then the other lines and the axes fade in. Total ≤ 1.0 s, ease-in-out, nothing bounces. Before curves load, a tap does nothing. | unit (state) + UI (`curves.chart` appears) + render frames (morph) |
| 11 | With Reduce Motion on: no morph; the logo fades out and the whole chart fades in (`Theme.Motion.standard`). | render |
| 12 | The chart: y 0–100 %, x the window of decision 4; one line per card as in "A card's line"; the part after now is visibly the prediction (design-lead's choice, e.g. lighter); a "now" mark. No gridlines, no legend, no plot background, at most 3 labels per axis in `.meta` `secondaryInk`. Tokens only, correct in light, dark and forest. | render + UI screenshots |
| 13 | `curves.showAll` ("Show all", under the caught-up text) adds a line for every card reviewed at least once (fetched once per caught-up, then cached); the new lines fade in, nothing morphs; its label becomes "Today". Tapping "Today" returns to today's lines without a refetch. While Show all loads, today's lines stay; on failure they stay and the button keeps "Show all". | unit + UI |
| 14 | Show all at scale: a 2,000-card fixture (10 reviews each, all in the window) draws its first chart frame in under 500 ms on the iPhone 17 Pro simulator, and the morph/fades in today mode stay smooth with 200 cards. | render (timed) |
| 15 | Accessibility: `curves.chart` reads "Memory curves, N cards" (N the lines shown). Dynamic Type doesn't clip the axis labels or the button (no AX-size test runs until release). | UI |

UI-validated: 10, 12, 13, 15 (UI tests, mock deck + live e2e); 11, 12, 14 also by renders.

## Screens & states
The caught-up screen keeps its layout: mark, "All caught up" (`study.message`), next due (`study.nextDue`). The
chart takes the mark's place, full width (side margins 24) and about 3:2; "Show all" sits below the next-due line
as a quiet text button (ink, like "Open Settings"), not glass, not pink.

Screenshots (light, dark, forest; full device screens, mock deck after rating its cards):
- `study-caughtUp` (unchanged at rest; regression)
- `study-curves-today` (after tapping `study.logo`)
- `study-curves-all` (after tapping `curves.showAll`)
- `study-curves-allOnly` (no review today: chart opened in all mode, no button)
Renders (`ScreenColorTests/StudyRenders`, store state only): `screen-study-curves-today-*`,
`screen-study-curves-all-*`, and the morph frames `RenderTests/curvesMorph` at progress 0, 0.25, 0.5, 0.75, 1
(normal + Reduce Motion), like `launchMark`.

## Design notes (for design-lead, step 0, before ios-engineer starts)
Design-lead owns the morph and the chart look; the numbers below are the defaults to beat, not the design.
- **Morph.** The logo's curve (`LogoGeometry.curve`, with its bar = the rise) is resampled to the same point count
  as the first line's last tooth (its last reset + the decay to the window's end) and interpolated in screen
  space (`ChartProxy.position(forX:y:)`), the stroke thinning from the logo's width to the chart's. The card
  "leaves" (e.g. slides down and fades, `Motion.standard`); the line's earlier teeth then draw in leftward
  (trim), and the other lines and labels fade in. When it ends, the overlay hands over to the chart's own line
  (identical pixels, no jump).
- **Accent (proposal).** The morphed line stays `Theme.accent`: it *is* the logo's line, moved (accent rule 1).
  It's the only pink on screen (the logo is gone; `study.remaining` isn't shown at caught-up). Every other line is
  `ink` at low opacity, thinner; in Show all, today's lines stay at today's weight and older ones are fainter
  (opacity can scale with the line count so 2,000 lines read as a density, not a black blob). If accepted,
  design-lead adds this case to the accent rule in `docs/design-system.md` (rule 1) and documents the chart under
  Components (`MemoryChart`).
- **Open for design-lead:** a faint 90 % reference (the retention the scheduler aims for: where a card becomes
  due) or none; how the prediction differs (lighter vs dashed); axis labels (e.g. "100%", "0%"; "Now", end date).
- **Judging.** The caught-up screen at rest must not change (so no A/B for it). The chart and morph are new:
  design-lead proposes at least two variants (e.g. 90 % rule vs none; prediction lighter vs dashed), design-critic
  ranks them blind against each other and against Apple Health/Fitness charts, on full-screen renders, before the
  user sees them. Design-lead writes the outcome into this section.

## TCA shape (iOS)
- New module `CurvesFeature` (`Sources/CurvesFeature/`): reducer, `CurvesView` (the mark ↔ chart in one view, so
  the morph has both ends), `Retrievability` + `CardCurve.points(in:)` (pure maths), `MemoryChart` (the chart).
  Study's own files change only by the hooks below, keeping the busy `StudyFeature/**` lane short.
- `CurvesFeature.State`: `mode: Mode` (`.today`, `.all`), `today: Curves?`, `all: Curves?`,
  `isShowAllAvailable: Bool` (false when opened in all mode), `isChartShown: Bool`, `isLoadingAll: Bool`.
  Derived: `shown: Curves?`, `canOpen: Bool` (shown has cards).
- Actions: `task` (view `.task`: prefetch today), `logoTapped`, `showAllTapped`, `todayTapped`,
  `curvesResponse(Result<Curves, any Error>, Mode)`.
- Dependencies: `\.apiClient` (new endpoint `curves(since: Date?, from: Date) async throws -> Curves`), `\.date`,
  `\.calendar`.
- Delegate actions: none.
- `StudyFeature`: `var curves: CurvesFeature.State?`, `case curves(CurvesFeature.Action)`,
  `.ifLet(\.curves, action: \.curves)`. Set to `CurvesFeature.State()` when the phase becomes `.caughtUp` from any
  other phase, `nil` when it becomes anything else (AC 8). `StudyView.caughtUp` shows
  `CurvesView(store: store.scope(\.curves, action: \.curves))` in place of `LaCarteLaunchMark()`, with the text
  below unchanged; the `study.logo` id moves onto the mark inside `CurvesView`.
- The morph and fades are view animations driven by `isChartShown` (view sends `logoTapped` inside
  `withAnimation`, per `docs/tca-conventions.md`); Reduce Motion is read in the view.
- `APIClient` models: `Curves { decay: Double; cards: [CardCurve] }`,
  `CardCurve { id: Card.ID; stability: Double; lastReview: Date; reviews: [CurveReview] }`,
  `CurveReview { reviewedAt: Date; rating: Rating; stabilityBefore: Double?; lastReviewBefore: Date? }`;
  `DecodingTests` for the response. `InMemoryAPIClient.curves`: no FSRS on the device, so it returns canned
  curves for the cards it has seen rated (stability 2.5 for today's ratings, plus two older fixed reviews on the
  first card so the sawtooth shows); the `mock` deck therefore shows today's lines after rating its 3 cards.

## API / MCP changes
`GET /cards/curves` (REST, app scope like `/cards/due`; declared before `/cards/{card_id}`). Query: `since`
(optional, ISO 8601), `from` (optional, ISO 8601). Response 200:
```json
{
  "decay": 0.1542,
  "cards": [
    {
      "id": "6f1c…",
      "stability": 4.93,
      "last_review": "2026-11-30T08:12:04Z",
      "reviews": [
        {"reviewed_at": "2026-11-27T19:02:11Z", "rating": "good", "stability_before": null, "last_review_before": null},
        {"reviewed_at": "2026-11-30T08:12:04Z", "rating": "good", "stability_before": 2.31, "last_review_before": "2026-11-27T19:02:11Z"}
      ]
    }
  ]
}
```
Implementation: one query for cards (`last_review` not null, joined to `reviewlog` for `since`), one for their
logs (`reviewed_at >= from`); `decay` from `deck._scheduler.parameters[20]`. No card text (the chart has no labels;
keeps Show all small: about 100 bytes per review). No MCP tool: agents already have `review_history`, and they
don't draw charts.

## Accessibility identifiers
- `study.logo`: the caught-up mark; a button (label "Memory curves") once curves are loaded (AC 10).
- `curves.chart`: the chart (label "Memory curves, N cards").
- `curves.showAll`: "Show all" / "Today" toggle.

## Out of scope
- Tapping a line to see its card, labels per line, zoom or scrolling the time axis (backlog if asked).
- Collapsing the chart back into the logo; any chart elsewhere (Deck, Settings, widget).
- Aggregates (median, bands), per-card retrievability in `find_notes` or other MCP tools.
- The web app's version (backlog row 86): same endpoint and maths, an inline SVG under `/app`, after 034 v1.
- Changing the scheduler, its parameters or the caught-up layout at rest.

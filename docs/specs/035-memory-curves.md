# 035 — Memory curves behind the caught-up logo

Status: ready (low priority: start only when nothing else wants the `StudyFeature` lane)
Owners: design-lead (morph + chart look, step 0) ∥ api-engineer (step 1) → ios-engineer (step 2) → qa-validator
Depends on: nothing new. Uses `reviewlog.stability_before` / `last_review_before` (spec 021) and the caught-up
mark (`LaCarteLaunchMark`, `study.logo`).
Design reference: the caught-up screen as it is (`StudyRenders`: `screen-study-caughtUp-*`); feel from
`docs/design/reference/02-editor-light.jpg` / `01-editor-dark.jpg` (one quiet thing on paper) and
`05-theme-forest.jpg`. Chart look: Apple's Health and Fitness trend charts (thin lines, almost no axes), not
Vyst (it has no chart).

## Amendment (owner, 2026-12-06)
1. **No Show all / Show today toggle.** The chart opens as before: on today's lines, or on every reviewed card when
   nothing was reviewed today (AC 9). There is no way to switch. `curves.showAll`, the cached all-cards plot and the
   eased toggle (`MemoryChart` was `Animatable` for it) are gone.
2. **Tapping the chart closes it** back to the caught-up mark: the same animation as opening, played in reverse
   (`progress` 1 → 0, `Motion.curvesMorph`; Reduce Motion: `Motion.standard` fades). The mark it lands on is the
   still logo, not a second draw-in. The curves stay loaded, so the next tap on the logo morphs again at once.
   VoiceOver: `curves.chart` is a button (hint "Shows the logo again"; activating it closes the chart).
3. **No y-axis labels.** The "100%" and lowest-value labels are removed (not moved), so the plot spans the full width
   and sits centred like the mark it replaces. There were no gridlines or ticks; none are added.
4. **The texts below the chart explain it.** While the chart shows, "All caught up" (`study.message`) becomes
   "Forgetting curves" (`curves.title`) and the next-due line (`study.nextDue`) becomes "The chance you recall each
   card, fading over time." (`curves.caption`, `.meta` `secondaryInk`, one line on an iPhone SE width at default
   size). Closing the chart brings both back. Within the morph the old texts fade out in its first half and the new
   ones fade in during the second, so the two never overlap (QA 2026-12-06).

The ACs, screens, design notes and TCA shape below are updated to match; superseded design text is marked.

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
   leaves caught-up (new cards due, spec 018 auto-refresh) or the user taps it (amendment 2026-12-06: it closes back
   to the mark, the morph reversed). No close button.
6. **Prefetch.** Today's curves are fetched when caught-up appears (one small request), so the tap morphs at
   once. Only when today's is empty is a second request made, for all reviewed cards.
7. **First line = the most recently reviewed card** (the last one rated: the card the user just saw). It is the
   only animated line and the only accent element (proposal for design-lead, below).
8. **iOS first, Swift Charts.** `Chart` + vectorized `LinePlot` (iOS 18+; we target 26) for the lines; a
   `chartOverlay` hosts the morphing shape. The web app (034) gets the same endpoint later (backlog row 86).

## User stories
- As the user, after finishing my reviews, I tap the logo and see how well I'll remember each card I just
  reviewed, and how that will fade until its next review.
- As the user, I tap the chart to go back to the logo.
- As the user who reviewed nothing today, I tap the logo and see every card I've ever reviewed.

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
| 9 | If today's response is empty, the feature fetches all (`from` only) and the chart opens on every reviewed card (amended 2026-12-06: there is no toggle in any mode). If that is empty too, or a fetch fails, `study.logo` stays as it is today: not a button, no message. | unit |
| 10 | Once curves are loaded, `study.logo` is a button (`.isButton`, label "Memory curves"). Tapping it: the logo's card leaves, its pink curve morphs into the first line (the most recently reviewed card) at its place in `curves.chart`, then the other lines and the axes fade in. Total ≤ 1.0 s, ease-in-out, nothing bounces. Before curves load, a tap does nothing. | unit (state) + UI (`curves.chart` appears) + render frames (morph) |
| 11 | With Reduce Motion on: no morph; the logo and texts fade out, the layout jumps to the chart's while nothing shows, then the whole chart and its texts fade in (`Theme.Motion.standard`). Closing is the same in reverse: nothing moves on screen (amended 2026-12-06, QA). | render + UI |
| 12 | The chart (design notes below): y from the lowest plotted value of the lines shown to 100 % (user, 2026-12-01), x the window of decision 4; the lead line and today's lines as in "A card's line", in the all-cards chart (AC 9) the older cards only their last segment (from `last_review`); the part after now is the same line at 55 % opacity; a "Now" hairline. No gridlines, no legend, no plot background, no dashes, no y-axis labels (amended 2026-12-06), at most 3 x labels in `.meta` `secondaryInk`. Tokens only (`Theme.Chart`), correct in light, dark and forest. | render + UI screenshots |
| 13 | (Amended 2026-12-06; was the Show all / Show today toggle, now removed.) Tapping `curves.chart` closes it: the reverse of AC 10's morph (Reduce Motion: of AC 11's fades), ending on the still logo (no draw-in replay); `study.logo` is again the "Memory curves" button and a tap reopens the chart with no refetch. While the chart shows, `study.message` / `study.nextDue` are replaced by `curves.title` "Forgetting curves" and `curves.caption` "The chance you recall each card, fading over time."; closing brings both back; old texts fade out in the first half of the animation, new ones in during the second. | unit (state) + UI |
| 14 | All cards at scale (AC 9): a 2,000-card fixture (10 reviews each, all in the window) draws its first chart frame in under 500 ms on the iPhone 17 Pro simulator, and the morph/fades in today mode stay smooth with 200 cards. As built: ~0.1 s (fastest of 3). | render (timed) |
| 15 | Accessibility: `curves.chart` reads "Memory curves, N cards" (N the lines shown); it is a button with the hint "Shows the logo again", and activating it closes the chart (amended 2026-12-06). Dynamic Type doesn't clip the axis labels or the button (no AX-size test runs until release). | UI |

UI-validated: 10, 12, 13, 15 (UI tests, mock deck + live e2e); 11, 12, 14 also by renders.

## Screens & states
The caught-up screen keeps its layout: mark, "All caught up" (`study.message`), next due (`study.nextDue`). The
chart takes the mark's place, full width (side margins 24) at 4:3; the two texts below it explain the chart while it
shows (amendment 4). Exact layout in the design notes.

Screenshots (light, dark, forest; full device screens, mock deck after rating its cards):
- `study-caughtUp` (unchanged at rest; regression)
- `study-curves-today` (after tapping `study.logo`)
- `study-curves-allOnly` (no review today: chart opened on all cards)
- `study-caughtUp-closed` (after tapping `curves.chart`: the mark and the caught-up texts again)
Renders (`ScreenColorTests/StudyRenders`, store state only): `screen-study-curves-today-*`,
`screen-study-curves-allOnly-*`, `screen-study-curves-firstDay-*`, and the morph frames `StudyRenders/curvesMorph()` at progress 0, 0.25, 0.5, 0.75, 1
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
  `ink` at low opacity, thinner; in the all-cards chart, today's lines stay at today's weight and older ones are fainter
  (opacity can scale with the line count so 2,000 lines read as a density, not a black blob). If accepted,
  design-lead adds this case to the accent rule in `docs/design-system.md` (rule 1) and documents the chart under
  Components (`MemoryChart`).
- **Open for design-lead:** a faint 90 % reference (the retention the scheduler aims for: where a card becomes
  due) or none; how the prediction differs (lighter vs dashed); axis labels (e.g. "100%", "0%"; "Now", end date).
- **Judging.** The caught-up screen at rest must not change (so no A/B for it). The chart and morph are new:
  design-lead proposes at least two variants (e.g. 90 % rule vs none; prediction lighter vs dashed), design-critic
  ranks them blind against each other and against Apple Health/Fitness charts, on full-screen renders, before the
  user sees them. Design-lead writes the outcome into this section.

### Outcome (design-lead, 2026-12-01)
Prototype renders (the real `StudyView` caught-up screen with a Swift Charts prototype in the mark's place, synthetic
data): `docs/design/renders/035/prototype-chart-<today|all>-<light|dark|forest>.png`; the logo release:
`docs/design/renders/035/logo-release.png`. Rules and tokens: `docs/design-system.md` ("Memory chart", accent rule 6,
`Motion.curvesMorph`), `Theme.Chart`, `LaCarteLogo(release:)` in `DesignSystem`.

**Accent**: the proposal above is accepted (accent rule 6 in `docs/design-system.md`).

**Judging.** design-critic ranked three variants blind against Health/Fitness trends: prediction lighter 7/10,
lighter + dashed 90 % rule 6/10, prediction dashed 4/10 (hundreds of dashes become a hatched fog). Round 2, the
winner with its fixes vs the same plus an unlabelled 90 % hairline: 7.5 vs 6.5 (an unexplained line). Round 3, the
winner with the label fixes: 8/10, "show to user". Decided: **no 90 % reference, prediction lighter, never dashed.**

**Chart** (`MemoryChart`, Swift Charts; `LineMark` series for the lines with history, a `Canvas` in the chart
background for the all-cards chart's older lines):
- Lines: lead = `Theme.accent`, `Chart.leadWidth` 2 pt; today's others = `Theme.ink` at `Chart.lineOpacity` 0.35,
  `Chart.lineWidth` 1 pt. Lines with history are sampled at 120 even columns.
- Older cards (all-cards chart, AC 9): `Theme.ink`, `Chart.olderWidth` 0.5 pt, **only their last segment** (from `last_review`
  to the window's end, clipped at `start`; their `reviews` are not drawn), each sampled at 30 points crowded toward
  the review (quadratic spacing). Drawn as one layer on a `Canvas` in `chartBackground` (not Swift Charts series):
  each strand at `Chart.olderStrandOpacity` (0.35), the layer at `Chart.olderLayerOpacity(isDark:)` (0.2 light,
  0.12 dark/forest), so overlaps cap at the layer's tone; the layer fades in over `Chart.olderEntryFade` (the
  leftmost 15 % of the plot). Above `MemoryPlot.olderLimit` (150) older cards, an evenly spaced sample of 150 is
  drawn (newest-first order); the chart's accessibility label still counts all cards, and `low` covers the drawn
  lines only.
- Round caps and joins, linear interpolation. Draw order: older, today's, lead last (on top). In all-only mode (AC 9) the lead is the most recently reviewed card,
  drawn with its full history.
- Prediction: each line is two series split at now (sharing the point at now); the part after now has
  `.opacity(Chart.predictionOpacity)` (0.55) of the line's own style. Same width, solid.
- Now: `RuleMark(x: now)`, `Theme.secondaryInk` at `Chart.nowOpacity`, `Chart.nowWidth` 0.75 pt, with
  `.annotation(position: .bottom, alignment: .center, spacing: 4, overflowResolution: (x: .fit(to: .plot), y:
  .disabled)) { Text("Now") }` (fit, so on a first day, with now on the plot's left edge, it shifts right instead of
  being cut; QA 2026-12-02), which puts it on the date labels' baseline (measured equal).
- y: `.chartYScale(domain: low...1, range: .plotDimension(startPadding: Chart.floorMargin))`, `low` = the lowest R of every point of the lines shown (both parts), floored at
  0.99 only if everything sits above it (so the domain never collapses). The floor line sits `Chart.floorMargin`
  (12 pt) above the plot's bottom edge so no line touches the edge (user, 2026-12-02). `.chartYAxis(.hidden)`: no
  labels, grid lines or ticks (amendment 2026-12-06; the trailing "100%" / low labels pushed the plot off centre).
- x: `.chartXScale(domain: start...end)`. `AxisMarks(values: [end])`, plus `start` only when
  `(now − start) / (end − start) > 0.25` (else it would crowd "Now"); `AxisValueLabel(anchor: .topTrailing` for end,
  `.topLeading` for start`, collisionResolution: .disabled, horizontalSpacing: 0)`, format
  `.dateTime.month(.abbreviated).day()`: flush with the plot's edges. No grid lines or ticks.
- `.chartLegend(.hidden)`, `.chartPlotStyle { $0.background(.clear) }`, all labels `.meta` `Theme.secondaryInk`.

**Layout** (`CurvesView` inside Study's centred caught-up stack, Study's own 16 pt margins + 8):
- Chart frame: full width minus 2 × 8 (= 24 pt screen margins), height = width × `Chart.aspect` (4:3, 265 pt on
  iPhone 17 Pro). Bottom padding `Spacing.m`, so with the stack's `Spacing.s` the chart sits 24 pt above "All caught
  up".
- (Removed 2026-12-06: the "Show all" / "Show today" button.) While the chart shows, the title and the next-due
  line read "Forgetting curves" / "The chance you recall each card, fading over time." in the same fonts and slots.
- While the chart shows, the whole group gets `.padding(.bottom, Chart.liftAbove)` (120 pt): it sits at the optical
  centre (~45 % of the screen height) instead of the geometric one. At rest (logo) nothing changes.
- Dynamic Type: labels scale (text styles); the chart keeps 4:3; the stack already scrolls (`centeredMessage`).

**Morph** (normal motion; one driver, `withAnimation(Theme.Motion.curvesMorph)` = ease-in-out 1.0 s, on
`isChartShown`; sub-phases are linear slices of its progress `p`, each smoothstepped):
1. Release, p 0–0.3: `LaCarteLogo(release:)` 0 → 1 in the mark's 64 pt frame. The card and its cut-out fade, the line
   inside the card fills in pink, the reset bar narrows to the stroke. At 1 it is exactly
   `LaCarteLogo.centreline` (unit square, y down) stroked at `LaCarteLogo.lineWidth` × side (6.7 pt), accent, round
   caps and joins: the overlay takes over there with identical pixels.
2. Morph, p 0.3–0.75: the overlay (drawn from p 0.3, where the logo hides) polyline interpolates point by point from the logo's
   centreline (mapped into the logo's frame) to the lead line in the chart (`ChartProxy.position(forX:y:)` +
   plot frame origin, all in `CurvesView`'s coordinate space). Correspondence, so the shape reads as the same
   object: logo points `0..<resetIndex` (decay 1) → the lead line's segment just before its last review (clipped to
   the window; if it has none, they all collapse onto the top of the last rise); the reset (`resetIndex - 1 →
   resetIndex`) → the last jump to 100 %; points `resetIndex...` (plateau + decay 2) → the last segment, from the last
   review to the window's end. Resample each side to the same count by x (e.g. 24 + 96 points). Stroke width lerps
   6.7 → 2 pt; the part after now lerps opacity 1 → 0.55 as it lands.
3. Reveal, p 0.65–1: the lead line's earlier teeth (before the segment of step 2) draw in leftward (`trim` from the end
   at their right), and the other lines, the Now hairline and the labels fade in (opacity 0 → 1).
4. Layout: the frame grows from the 64 pt mark to the chart (and the group's bottom padding from 0 to 120) within the
   same animation, so "All caught up" and the next-due line slide down once, smoothly; the logo stays centred in the
   growing frame while it releases. At p = 1 the overlay is removed and the chart's own lead line shows (same points,
   width, colour: no jump). Nothing bounces, nothing overshoots.
- Reduce Motion (AC 11): no release, no morph, no slide: the logo and texts fade out (p 0–0.5), the layout jumps
  to the lifted one at p 0.5 while nothing shows, then the whole chart and its texts fade in, `Motion.standard`.
  Closing runs it backwards (amended 2026-12-06: the jump used to sit at p 0, so a close snapped at its end).
- Render frames (`StudyRenders/curvesMorph()` in `ScreenColorTests`, p 0, 0.25, 0.5, 0.75, 1, normal + Reduce Motion): they need the driver
  to be a value the view takes (e.g. `CurvesView`'s morph progress as an `Animatable` parameter), not hidden view
  state, so a render can draw any frame. Same approach as `LaCarteLaunchMark.frame(at:)`.

**Show all toggle** (superseded 2026-12-06: the toggle is gone and `MemoryChart` is no longer `Animatable`; kept
for history): lines added or removed fade (`Motion.standard`), the y domain eases to its new `low` in the same
animation; nothing morphs. Implementation (QA 2026-12-02): `MemoryChart` is `Animatable` over x start/end, `low` and
the older layer's opacity, and turns Swift Charts' own animations off (`.transaction { $0.animation = nil }`): Swift
Charts eased the Now `RuleMark` but held the vectorized `LinePlot`s in the old scale until the animation ended, then
jumped. Every layer is now redrawn in the same eased scale each frame. The older lines of the cached Show all plot
stay drawn after Show today until their opacity reaches 0 (clipped below the plot). The edge labels read the eased
domain's values on each frame, and the start label shows only while now is more than 25 % in (its opacity eases with
the toggle, so it fades across that threshold instead of popping). With Reduce Motion on, the toggle is instant. The
label is "Show today" (not "Today"), so it names the action, as "Show all" does (critic round 3).

**Not decided by design, for the architect**: the client draws no `reviews` for older cards in the all-cards chart, so the all
fetch could omit them (smaller response, easier AC 14). Contract unchanged for now.


## TCA shape (iOS)
- New module `CurvesFeature` (`Sources/CurvesFeature/`): reducer, `CurvesView` (the mark ↔ chart in one view, so
  the morph has both ends), `Retrievability` + `CardCurve.points(in:)` (pure maths), `MemoryChart` (the chart).
  Study's own files change only by the hooks below, keeping the busy `StudyFeature/**` lane short.
- `CurvesFeature.State` (amended 2026-12-06): `plot: MemoryPlot?` (today's, or all cards' when none today),
  `isChartShown: Bool`. Derived: `canOpen: Bool` (plot exists).
- Actions: `task` (view `.task`: prefetch today), `logoTapped`, `chartTapped`, `todayResponse(Result<Curves, any
  Error>)`, `allResponse(Result<Curves, any Error>)`.
- Dependencies: `\.apiClient` (new endpoint `curves(since: Date?, from: Date) async throws -> Curves`), `\.date`,
  `\.calendar`.
- Delegate actions: none.
- `StudyFeature`: `var curves: CurvesFeature.State?`, `case curves(CurvesFeature.Action)`,
  `.ifLet(\.curves, action: \.curves)`. Set to `CurvesFeature.State()` when the phase becomes `.caughtUp` from any
  other phase, `nil` when it becomes anything else (AC 8). `StudyView.caughtUp` shows
  `CurvesView(store: store.scope(\.curves, action: \.curves))` in place of `LaCarteLaunchMark()`, with the text
  below unchanged; the `study.logo` id moves onto the mark inside `CurvesView`.
- The morph and fades are view animations driven by `isChartShown` (view sends `logoTapped` / `chartTapped` inside
  the same `withAnimation`, per `docs/tca-conventions.md`); Reduce Motion is read in the view. `CurvesView`'s message
  builder gets `isChartShown`, so Study swaps its texts in that animation.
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
keeps the all-cards response small: about 100 bytes per review). No MCP tool: agents already have `review_history`, and they
don't draw charts.

## Accessibility identifiers
- `study.logo`: the caught-up mark; a button (label "Memory curves") once curves are loaded (AC 10).
- `curves.chart`: the chart (label "Memory curves, N cards"); a button that closes it (amendment 2026-12-06).
- `curves.title`: "Forgetting curves", in place of `study.message` while the chart shows.
- `curves.caption`: "The chance you recall each card, fading over time.", in place of `study.nextDue` while the
  chart shows.
- (Removed 2026-12-06: `curves.showAll`.)

## Out of scope
- Tapping a line to see its card, labels per line, zoom or scrolling the time axis (backlog if asked).
- Any chart elsewhere (Deck, Settings, widget).
- Aggregates (median, bands), per-card retrievability in `find_notes` or other MCP tools.
- The web app's version (backlog row 86): same endpoint and maths, an inline SVG under `/app`, after 034 v1.
- Changing the scheduler, its parameters or the caught-up layout at rest.

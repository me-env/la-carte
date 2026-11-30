# Web app: design exploration (2026-11-30)

Owner: design-lead. **Status: exploration, nothing built.** The web version of La Carte: sign in, then study and
edit the one deck in a browser. Same feature set as the iOS app, nothing new. When the user has answered the open
questions (end of this doc), architect turns this into a spec; this doc stays the design reference for it.

**Stack (user, 2026-11-30):** plain **Svelte** (a Vite single-page app calling the existing REST API), not SvelteKit.
Its own codebase and **its own stylesheet**: no code shared with the static site pages (`api/.../site/`, `site.css`,
`oauth.py` templates). Same design-system *values* (colours, type scale, spacing) as `Theme.swift` and the site,
defined again in the app. Writing good CSS twice is cheap; coupling the app to the marketing pages costs more.

Mockups (static HTML/CSS, framework-neutral, not committed): `<scratchpad>/design-lead/webapp/` (`mock/app.css` is the
proposed stylesheet, `gen.py` writes the pages, `renders/` holds the PNGs). Each screen's HTML marks its Svelte
component with `data-component`.

## 1. Principles: the iOS app's minimalism, in a browser

1. **One thing on screen.** Study is the card's text, centred, large; everything else is quiet. No sidebar, no
   dashboard, no stats. The window is the phone screen.
2. **Paper, not UI.** Flat `background`, no card surface behind the text (the blind A/B rejected one, §6), no
   gradients, no shadows except a sheet over the window.
3. **Same composition at every width.** A wide window doesn't get a different layout; Study keeps the phone's
   composition in a centred column of 640 × 600 px (from 720 px wide), so the eye never travels to the window's
   corners. Lists and forms use the same 640 px measure.
4. **Keyboard-first, pointer and touch equal.** Every action has a key; key hints show only where there is a
   keyboard (`(hover: hover) and (pointer: fine)`, from 600 px wide), under the control they trigger, never as a
   separate instruction line. On touch the screen is exactly the phone app.
5. **The platform's own components first** (the web's "native first"): `<dialog>` for sheets and alerts (focus trap,
   Esc, `::backdrop` for free), the `popover` attribute for the milestones popover, `<select>` for pickers,
   `<input type="search">`, `<details>` where something folds, real `<button>`s and `<a>`s, system fonts. Custom-draw
   only the card face and the logo. SF Symbols may not be used outside Apple platforms: icons are a small inline
   SVG set drawn to match their regular weight (1.6 px stroke at 22 px, round caps): list, plus, gear, xmark,
   checkmark, chevron, back, retry, search.
6. **Calm motion.** The iOS durations (`standard` 0.25 s ease-in-out), nothing bounces. Every animation has a
   `prefers-reduced-motion` variant (§4).
7. **Accessible by default.** 44 px hit targets, visible `:focus-visible` rings (2 px ink), WCAG AA on every text
   (measured by `design-review.py --mode web`), `prefers-contrast: more`, text in rem so browser zoom and iPhone
   Dynamic Type (`-apple-system-body`) scale it, landmarks and labels on every icon button.

## 2. Tokens (the app's own `tokens.css`)

The values of `Theme.swift`, as CSS custom properties. Themes: **System** (follows `prefers-color-scheme`), Light,
Dark, Forest, chosen in Settings and stored in `localStorage`; an explicit choice sets `data-theme` on `<html>`
and wins over the system scheme. Forest forces the dark scheme.

| Token | Light | Dark | Forest | Note |
|---|---|---|---|---|
| `--background` | `#F9FAF5` | `#1A1A1A` | `#0E1913` | |
| `--surface` | `#FFFFFF` | `#252525` | `#16241B` | list rows, form groups, sheets' fields |
| `--ink` | `#1C1C1C` | `#F2F2F0` | `#EEF2EC` | |
| `--ink-secondary` | `#6B6B69` | `#8A8A88` | `#83938A` | web value in light (5.1:1), as on the site |
| `--ink-receded` | **`#737371`** | `#8A8A88` | `#83938A` | web: iOS `#8A8A88` is 3.3:1 in light, and WCAG's "large text" starts at 24 px (not 19 pt medium); `#737371` is 4.5:1 and still a clear step below ink (3.6:1 between them) |
| `--hairline` | black 8% | white 8% | white 8% | |
| `--accent` | `#B8325A` | `#ED6E8C` | `#ED6E8C` | the app's accent rules, not the site's (below) |
| `--destructive` | **`#D70015`** | **`#FF6961`** | **`#FF6961`** | Delete only. iOS system red is 3.55:1 on white on the web's terms; these are Apple's Increase Contrast reds (5.4 / 5.4 / 5.7:1) |

- **Accent:** the web app is the app, so it follows the app's accent rules (design-system.md, "Accent"): only the
  number in Study's counter, the text caret/selection, and the logo. No pink anywhere else (not links, buttons,
  focus rings or hints). The static site's "no pink in chrome" rule stays for the site.
- `prefers-contrast: more`: `--ink-secondary` becomes ink; `--ink-receded` stays (it carries the weight transfer
  and is already 4.5:1).
- **Type:** the system font stack, body 17 px in rem, the iOS text styles (`--text-large-title` 34 … `--text-footnote`
  13). Card text grows one step on wide windows (`--card-scale: 1.25` from 1024 px: a laptop is read from about 1.5×
  a phone's distance). Only card text scales; chrome stays at its size.
- **Spacing** 4/8/16/24/40, radius 12 (rows), 20 (photo, sheet), 44 px controls.

## 3. Layout and widths

| Width | Study | Deck, editor, settings |
|---|---|---|
| < 600 (phone) | the iOS screen: bar 16 px from the edges, card text in the full column (24 px margins), row at the bottom; no key hints | full-window views |
| 600–719 | same, key hints on | full-window views |
| ≥ 720 | Study in a centred 640 × 600 column (vertically centred when the window is taller) | a 640 px sheet (`<dialog>`, radius 20, max 760 tall) over a dimmed Study, like an iPad form sheet; as wide as Study's column, so it covers its bar and its close button sits over the Deck button |
| ≥ 1024 | card text × 1.25; bar inset 24 px | same |

Safe areas through `env(safe-area-inset-*)` (`viewport-fit=cover`); `100dvh` so mobile Safari's bars don't hide
the rating row.

## 4. Input and motion

**Keyboard** (one place: a `?` shortcuts sheet lists them; hints show on the controls):

| Key | Action | iOS equivalent |
|---|---|---|
| Space, Enter | Show answer | tap the card / "Show answer" |
| ← or 1 | Forgot | "Forgot" |
| → or 2 | Got it | "Got it" |
| ↓ / ↑ | Hard / Easy | the rating drag's down/left and up/right ends (spec 019): the arrows follow the dial's geometry |
| E | edit the card's text inline (Enter saves, Esc cancels) | double-tap the text (spec 010) |
| R | the report menu | double-tap elsewhere on the card (spec 015) |
| D | open Cards (Deck); `/` focuses search there | `list.bullet` |
| N | new card | `plus` |
| Esc | close the sheet / popover / edit | close button |
| ⌘/Ctrl + Enter | Save in the editor | `checkmark` |

Shortcuts are single keys without modifiers only when no text field has focus, and never override browser keys.
**Pointer:** click = tap; double-click = double-tap (edit / report, as on iOS); hover shows a hairline circle behind
icon buttons and a hairline fill behind text buttons. **Touch:** tap to reveal, the same quiet buttons; double-tap as
on iOS. The 96-dot rating drag (spec 019) is the one iOS interaction not in v1: keys give the four grades on a
keyboard. From tablet width (about 720 px) the rating row shows all four buttons (Forgot · Hard · Got it · Easy)
for pointer and touch alike (user, 2026-11-30); below that, a phone browser gets Forgot / Got it. See decision 4.

**Motion:** reveal = the answer fades in and the question crossfades to `--ink-receded` (0.25 s ease-in-out); the
answer's space is reserved before reveal, so the question never moves (017 rule 8); the reveal lift (017 #14) only
when the question would sit > 40 px above centre. Next card: 0.25 s fade, no slide. Sheets: fade + 8 px rise
(0.25 s). Logo: the launch mark on "All caught up" and the loading mark after 0.5 s of loading, drawn as inline SVG
with the brand geometry (`docs/design/brand/logo-*.svg`), animated with CSS (`stroke-dashoffset`; the 3D tilt with
`transform: rotate3d` + `perspective`). **Reduce Motion:** no lift, no rise, no tilt or draw-in (the finished mark),
the loading mark pulses opacity; the question's colour crossfade stays (017 #17).

## 5. Screens

Copy, states and ids follow the iOS specs cited; ids keep the iOS `accessibilityIdentifier` names as `id`/`data-testid`
so tests read the same (`study.reveal`, `study.forgot`, `study.gotIt`, `study.remaining`, …).

### Sign-in (`SignIn`; specs 030c, 030f, 030g)
The consent page's column, optically centred (48 px above the middle): the logo mark 72 px (`logo-light`/`logo-dark`
SVG), "la carte" in title bold, "Sign in to get your deck." in secondary ink, then **Continue with Apple** above
**Continue with Google**: the two 44 px pills to Apple's and Google's guidelines, official files only (as on the
consent page), Apple black on light / white on dark, Google's Light / Dark button colours. Under them a two-line
error slot (030c decision 8 copy) and a "Privacy" link. No server field (the web app talks to its own origin).
Both buttons start the server's OAuth redirect flow (§7); while it runs the pressed button shows a small spinner.

### Study (`Study` = `StudyBar` + `CardFace` + `RatingRow`; specs 001, 009c, 011, 014d, 015, 017, 021)
- **Bar:** Deck (list) left, Add (plus) right, both 44 px; between them the counter "**8** to review" / "**3** at
  risk" / "**15** new", footnote-size secondary ink with only the number in accent. Click opens the milestones
  popover (`popover` attribute, anchored under the counter; rows only, as on iOS). The same slot shows the notices
  ("Reviews done", "Reported", "Couldn't save the edit", …) in secondary ink, no accent.
- **Card text:** spec 017 unchanged, measured in the web column (≤ 578 px wide, 24 px margins): question ≤ 24 chars
  large title medium, 25–60 title medium, longer or with a line break title2 medium; the answer one tier below
  (short: title2, regular under a centred question, medium under a leading one; else body). **Alignment from
  rendered lines:** 1–2 lines centre (with `text-wrap: balance`), 3+ lines lead; one axis per card (#16): under a
  leading question the answer leads too. **Weight transfer** (#17, #18): on reveal the question goes
  `--ink-receded`, the answer is ink. Overlong content scrolls inside the stage; the bar and row never scroll.
  Line measurement: the same "taller than when clamped to 2 lines" check, done with `-webkit-line-clamp: 2` on a
  hidden clone (`ResizeObserver` re-runs it on resize).
- **Row:** before reveal one quiet "Show answer"; after, "Forgot" and "Got it", title3 ink text buttons 40 px apart,
  each with its key cap 8 px below (18 px tall, hairline 16% ink, radius 4) on keyboards only. While ↓/↑ is held the
  labels read "Hard"/"Easy" as on iOS (019 #6).
- **Person cards** (014d): photo 240 px wide 4:5 radius 20 (300 px at × 1.25), hint "Name and description?" under it;
  revealed layout photo → name → description as on iOS. A failed photo shows the hairline placeholder and files the
  silent `broken_photo` report.
- **Report** (015, 016): the iOS confirmation dialog's items, as a small `<dialog>` menu anchored to the card (no
  title): "Ask about this card", "This is wrong", "I don't want this card", "I doubt this is correct", "I want it
  phrased differently", "Other…", Cancel. "Other…" opens "What's wrong?" with a text field and "Report". "Ask about
  this card" opens the chosen AI app's **web** URL with the prompt (Vibe → Le Chat, Claude, ChatGPT, Perplexity, Grok,
  Copy only), in a new tab.
- **Inline edit** (010): the text becomes a `contenteditable`-free `<textarea>` in the same font, colour and width;
  caret in accent; Enter saves (optimistic `PATCH /cards/{id}`), Esc cancels.

### All caught up, empty, error, loading
- **All caught up:** the launch mark 64 px (draws in once), "All caught up" in the question's large style, "Next card
  in 23 hours" in subheadline secondary ink, optically centred; bar keeps Deck and Add, no counter.
- **No cards yet** / "Ask your agent to add some"; **Can't reach your deck** with a retry icon button (001 #5–7).
- **Loading:** nothing for 0.5 s, then the loading mark (009c #4).

### Cards (deck) and search (`Deck`, `SearchField`, `NoteRow`; specs 002, 009a, 014c, 028)
A sheet (full window on a phone): close (xmark) left, Settings (gear) and Add (plus) right; "Cards" title bold; a
search field always visible (`/` focuses it; 0.3 s debounce, `GET /notes?query=`); one row per note: `surface`,
radius 12, hairline ring, 8 px apart; meta line (queue label left from `note.next`, "N directions" right), front in
ink, back in secondary ink, one line each with an ellipsis; person rows with a 44 px circle photo. Click opens the
editor. Delete: a row's context menu (right-click / long-press: Edit, Delete) and the Delete key on a focused row;
both delete at once, as iOS's swipe does. Empty states "No matches", "No cards yet", "Can't reach your deck". A
`9 notes · 14 cards` footnote closes the list.

### Note editor (`NoteEditor`; specs 014c, 027, 009b)
A sheet: Cancel (xmark) left, title centred ("New card" / "Edit card" / "New person" / "Edit person"), Save
(checkmark) right, disabled until valid. New notes: a Basic | Person segmented control. Fields in one `surface`
group with a caption label each (Front, Back; or Photo URL with an 88 px circle preview, Name, Description
"Role, or how you know them"). "Directions" as checkmark rows (`role="checkbox"`, never toggles), footer "Each
direction is its own card." / "Choose at least one direction". Editing an existing note adds "Delete card" (destructive) at
the bottom. Closing with changes asks "Discard changes?" (a `<dialog>` alert).

### Settings (`Settings`; specs 003, 004, 016b, 030c, 030d, 033)
A sheet pushed from Cards (back chevron). Groups as on iOS, in order:
1. **Account:** email + "Signed in with Google/Apple"; "Access tokens" ›; "Sign Out".
2. **Connect an AI App:** one row that opens **`/connect`** (the existing server page, same tab, back returns to
   the app); footer "Let Claude, ChatGPT or Vibe read and add cards in your deck." The app doesn't rebuild it.
3. **Appearance:** System / Light / Dark / Forest segmented control; applies at once.
4. **Ask AI:** App picker (`<select>` styled as a value row).
5. "Privacy Policy" ↗ and **Delete Account** (destructive), footer "Deletes your account and all its data from the
   server."

**Access tokens** (030d): rows with name and "Created · Last used · Expires" footnote, a "Revoke" text button in
destructive red (the web has no swipe); + opens the form (name, expiry Never / 30 days / 90 days / 1 year); the new
token is shown once, monospaced, with "Copy" and "You won't see this token again."

### Delete account (030c decision 9)
An alert `<dialog>` in the system alert's shape (300 px, radius 16, two buttons): "Delete your account?" /
"Your deck, reviews, activity and feedback are deleted from the server. This can't be undone." / Cancel ·
**Delete Account** (destructive, bold). Focus starts on Cancel. Then `DELETE /me`; on success, the sign-in screen;
on failure "Couldn't delete your account. Try again."

## 6. Blind A/B: the study screen

Three directions, full viewports at 390 and 1440, light and dark, front and revealed, judged blind by design-critic
(round 1):

| Direction | Score |
|---|---|
| Paper: the iOS screen, chrome in the window corners, key caps under the buttons | **7.5** (won) |
| Column: everything in a centred 640 px column, one separate hint line | 6.5 |
| Card: the text on a white/grey card surface, chrome outside | 4.5 |

The card lost on "one thing on screen" (the slab outweighs the word; dark mode a muddy grey step). The winner took
the column's centred 640 px bar and its distance to the actions, plus the critic's fixes (8 px cap gap, one cap
size, reserved answer slot, balanced wrap).

Round 2 (not blind: the revised winner and every other screen): **Study 8.5/10, other screens 7/10**, "iterate,
close". Taken after it: the study column down to 600 px tall (actions closer to the answer), sheets 640 px wide
(the 560 px sheet let Study's bar show beside it), no default button border on form rows (dark bevel), an iOS-style
up/down chevron on the Ask AI picker, sign-in 48 px above centre, a 1 px Privacy underline. Declined: a darker
receded question (70% ink): spec 017 #18 deliberately lightened it on iOS (user, 2026-11-29); the web value
`#737371` is the lightest that meets 4.5:1, so the two platforms stay as close as WCAG allows. Every render passes
`design-review.py --mode web` (82 of 82: 14 screens × 390/1440 × light/dark, plus 13 forest).

## 7. Svelte structure, and what is SPA-only

Components (each mock page marks them): `App` (theme, auth state, view switch) · `SignIn` · `Study` (`StudyBar`,
`Counter` + `Milestones` popover, `CardFace` with `CardText`, `RatingRow`, `ReportMenu`, `CaughtUp`, `Message`) ·
`Sheet` (the `<dialog>` wrapper) · `Deck` (`SearchField`, `NoteRow`) · `NoteEditor` · `Settings` (`Group`, `Row`,
`Segmented`) · `AccessTokens` · `Alert` · `Logo` (`progress`, launch / loading variants) · `Icon`. One global
`tokens.css` + base; everything else in component `<style>` blocks.

Nothing here needs SvelteKit-style server rendering. Flags for the architect:
- **Routing:** client-side. The views are Study (root), Cards, editor, Settings, tokens; sheets are state, not
  pages. If they get URLs (`/app/cards`, `/app/settings`), the server must answer every `/app/*` with `index.html`
  (one SPA fallback route); with hash URLs it needn't. **Deep links are not required by the design.**
- **First paint:** no SSR, so the shell paints `background` at once (inline-free: theme read by a tiny blocking
  `theme.js` before the CSS loads, to avoid a light flash in dark/forest) and the loading mark only after 0.5 s.
- **OAuth:** a public client with PKCE and an https redirect to `/app/` (the callback is handled client-side). The
  server needs a built-in first-party client (like `la-carte-ios`): a DCR client would get the agents' consent page
  and is refused `DELETE /me` and `POST /me/tokens` (`_app_only`, auth.py). Where the tokens live (memory + refresh
  token in storage vs an httpOnly cookie) is the architect's call; the design doesn't depend on it.
- **Same origin** avoids CORS (today only `/token` and `/revoke` send CORS headers) and keeps `/connect` and
  `/privacy` one click away.
- **CSP:** the app needs `script-src 'self'` and `connect-src 'self'`; no inline scripts, no web fonts, no third
  parties (the Ask AI links open new tabs, they don't fetch).

## 8. Out of v1 by design
Nothing the iOS app lacks (no stats, streaks, decks, import). The widget and the share/Ask-AI native handoffs are
iOS-only; the rating drag waits on decision 4.

## 9. Open questions for the user
1. **Scope of v1:** study only (sign-in, Study, all-caught-up, Settings with sign out / theme / delete account), or
   editing too (Cards, search, editor, access tokens)? The design covers both; study-only halves the work.
2. **URL:** `/app` on the API's host (the proposal), or a subdomain?
3. **Same server:** served by the API (same origin: no CORS, one deploy, `/connect` and `/privacy` beside it), or a
   separate static host (needs CORS on the REST routes and a second deploy)?
4. **Rating drag on the web:** v1 with Forgot / Got it on touch and the four grades on keys (proposal), or port the
   96-dot dial for pointer and touch?

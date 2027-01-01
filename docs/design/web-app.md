# Web app: design exploration (2026-11-30)

Owner: design-lead. **Status: phases 1–3 built and live. From 1024 px the app now has its own desktop layout (§14,
2026-12-01), which replaces this doc's "the window is the phone screen" rule at those widths.** The web version of La Carte: sign in, then study and
edit the one deck in a browser. Same feature set as the iOS app, nothing new. When the user has answered the open
questions (end of this doc), architect turns this into a spec; this doc stays the design reference for it.

**Stack (user, 2026-11-30):** plain **Svelte** (a Vite single-page app calling the existing REST API), not SvelteKit,
styled with **Tailwind CSS v4**, **mobile first**. Its own codebase and its own stylesheet: no code shared with the
static site pages (`api/.../site/`, `site.css`, `oauth.py` templates). Same design-system *values* (colours, type
scale, spacing) as `Theme.swift` and the site, defined again in the app's Tailwind theme (§2).

Mockups (static HTML + Tailwind, not committed): `<scratchpad>/design-lead/tw/`: `src/app.css` is the stylesheet of
§2, `gen.py` writes the pages from the recipes of §6, `build.sh` compiles (Tailwind CLI 4.3) and renders,
`renders/` holds the PNGs (390, 768, 1440 × light, dark, plus forest). Each page marks its Svelte component with
`data-component`.

## 1. Principles: the iOS app's minimalism, in a browser

1. **One thing on screen.** Study is the card's text, centred, large; everything else is quiet. No dashboard, no
   stats. Below 1024 px the window is the phone screen; from 1024 px the app is a desktop app with a sidebar (§14).
2. **Paper, not UI.** Flat `background`, no card surface behind the text (the blind A/B rejected one, §7), no
   gradients, no shadows except a sheet over the window.
3. **Phone first, then the same composition wider.** Every screen is designed at 390 px; wider windows add
   (`md:`, `lg:`), they never re-lay it out. From 720 px Study keeps the phone's composition in a centred
   640 × 600 px column, so the eye never travels to the window's corners; lists and forms use the same 640 px measure.
4. **Keyboard-first, pointer and touch equal.** Every action has a key; key hints show only where there is a
   keyboard and a fine pointer (the `keys:` variant, from 600 px wide), under the control they trigger, never as a
   separate instruction line. On a phone's touch screen the screen is exactly the phone app.
5. **The platform's own components first** (the web's "native first"): `<dialog>` for sheets and alerts (focus trap,
   Esc, `::backdrop` for free), the `popover` attribute for the milestones popover, `<select>` for pickers,
   `<input type="search">`, `<details>` where something folds, real `<button>`s and `<a>`s, system fonts. Custom-draw
   only the card face and the logo. SF Symbols may not be used outside Apple platforms: icons are a small inline
   SVG set drawn to match their regular weight (1.6 px stroke at 22 px, round caps): list, plus, gear, xmark,
   checkmark, chevron, back, retry, search.
6. **Calm motion.** The iOS durations (`standard` 0.25 s ease-in-out), nothing bounces. Every animation has a
   `motion-reduce:` variant (§4).
7. **Accessible by default.** 44 px hit targets, visible `:focus-visible` rings (2 px ink), WCAG AA on every text
   (measured by `design-review.py --mode web`), `prefers-contrast: more`, text in rem so browser zoom and iPhone
   Dynamic Type (`-apple-system-body`) scale it, landmarks and labels on every icon button.

## 2. Tailwind setup

**Version: Tailwind v4** (CSS-first `@theme`, no `tailwind.config.js`), through the official Vite plugin
(`tailwindcss` + `@tailwindcss/vite` in the app's own `package.json`; it scans the `.svelte` files itself). No
reason for v3: v4 is current, needs no PostCSS config, and its theme variables are real CSS variables, which is how
the runtime themes work. No other CSS framework, no component library, no `tailwind-merge`.

**One stylesheet**, `src/app.css`, holds everything global: the theme, the four colour themes, two variants, four
small utilities, the third-party sign-in buttons. Components use utility classes only; **no `<style>` blocks** in
Svelte components (if a component needs one, the missing piece belongs in `app.css` as a token or utility).
`prettier-plugin-tailwindcss` sorts the classes.

### The stylesheet

```css
/* la carte web app: the ONE global stylesheet (docs/design/web-app.md, "Tailwind setup"). Tailwind v4, CSS-first.
   Everything else is utility classes in the Svelte markup. Values are Theme.swift's (web contrast fixes noted). */
@import "tailwindcss" source(".");  /* classes come from src/ only (not the lint fixtures) */

/* ---------- Theme tokens: the only values utilities may use ---------- */
@theme {
  /* Reset Tailwind's defaults so only la carte's tokens exist (text-red-500, rounded-xl, shadow-lg… don't compile). */
  --color-*: initial;
  --text-*: initial;
  --radius-*: initial;
  --shadow-*: initial;
  --breakpoint-*: initial;
  --container-*: initial;

  /* Breakpoints (rem = 16 px in media queries, whatever the root font size). Mobile first: no prefix = phone. */
  --breakpoint-sm: 37.5rem;   /* 600: key hints may show (with the keys: variant) */
  --breakpoint-md: 45rem;     /* 720: Study becomes a centred column, sheets float, four rating buttons */
  --breakpoint-lg: 64rem;     /* 1024: card text x 1.25, bar inset 24 */

  --font-sans: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;
  --font-mono: ui-monospace, "SF Mono", Menlo, monospace;

  /* Spacing: one 4 px step. Design-system steps: 1 xs 4 · 2 s 8 · 4 m 16 · 6 l 24 · 10 xl 40; 11 = the 44 px control. */
  --spacing: 4px;
  /* Named layout sizes (h-*, max-h-*, min-h-* …): the only non-step lengths. */
  --spacing-study: 600px;   /* Study's column height from md */
  --spacing-sheet: 760px;   /* a floating sheet's height from md */
  --spacing-dock: 116px;    /* the rating row's reserved height */
  --spacing-sheet-max: calc(100dvh - 80px);  /* a floating <dialog> sheet: 40 px from the window's edges (§6 note) */

  /* iOS text styles over a 17 px body (rem, so zoom and iPhone Dynamic Type scale them). */
  --text-large-title: 2rem;      --text-large-title--line-height: 1.15;
  --text-title: 1.647rem;        --text-title--line-height: 1.2;
  --text-title2: 1.294rem;       --text-title2--line-height: 1.3;
  --text-title3: 1.176rem;       --text-title3--line-height: 1.2;
  --text-body: 1rem;             --text-body--line-height: 1.5;
  --text-subheadline: 0.882rem;  --text-subheadline--line-height: 1.4;
  --text-footnote: 0.765rem;     --text-footnote--line-height: 1.385;
  /* Card face (spec 017 tiers). Only these scale on wide windows (--card-scale). */
  --text-card-1: calc(2rem * var(--card-scale));      --text-card-1--line-height: 1.15;   /* question <= 24 chars */
  --text-card-2: calc(1.647rem * var(--card-scale));  --text-card-2--line-height: 1.2;    /* question 25-60 */
  --text-card-3: calc(1.294rem * var(--card-scale));  --text-card-3--line-height: 1.3;    /* question > 60 or a break; short answer */
  --text-card-body: calc(1rem * var(--card-scale));   --text-card-body--line-height: 1.45; /* long answer */
  --tracking-title: -0.01em;

  --radius-key: 4px;      /* key caps */
  --radius-thumb: 8px;    /* segmented control's selected segment */
  --radius-seg: 10px;     /* segmented control */
  --radius-row: 12px;     /* list rows, groups, search field, text-button hover */
  --radius-alert: 16px;
  --radius-sheet: 20px;   /* sheets, person photo */

  --container-measure: 640px;  /* Study's column, sheets, lists and forms */
  --container-card: 34rem;     /* the card text column (578 px) */
  --container-signin: 22rem;
  --container-alert: 300px;

  --shadow-sheet: 0 0 0 1px var(--hairline), 0 24px 64px rgb(0 0 0 / 0.18);
  --shadow-alert: 0 0 0 1px var(--hairline), 0 24px 64px rgb(0 0 0 / 0.2);
  --shadow-thumb: 0 1px 3px rgb(0 0 0 / 0.08);
  --shadow-popover: 0 0 0 1px var(--hairline), 0 4px 16px rgb(0 0 0 / 0.08);  /* the milestones popover: no halo on the paper */

  --default-transition-duration: 250ms;               /* motion "standard" */
  --default-transition-timing-function: ease-in-out;
  --animate-fade-in: fade-in 250ms ease-in-out;
  --animate-sheet-in: sheet-in 250ms ease-in-out;
  --animate-pulse-mark: pulse-mark 1.6s ease-in-out infinite;
  @keyframes fade-in { from { opacity: 0; } }
  @keyframes sheet-in { from { opacity: 0; transform: translateY(8px); } }
  @keyframes pulse-mark { 50% { opacity: 0.4; } }
}

/* Colour utilities point at the runtime theme variables below (inline: bg-ink compiles to var(--ink)). */
@theme inline {
  --color-background: var(--background);
  --color-surface: var(--surface);
  --color-surface-raised: var(--surface-raised);
  --color-thumb: var(--thumb);
  --color-ink: var(--ink);
  --color-ink-secondary: var(--ink-secondary);
  --color-ink-receded: var(--ink-receded);
  --color-hairline: var(--hairline);
  --color-accent: var(--accent);
  --color-destructive: var(--destructive);
  --color-scrim: rgb(0 0 0 / 0.25);
  --color-transparent: transparent;
}

/* ---------- Themes: System (no attribute, follows the OS), Light, Dark, Forest ---------- */
@layer base {
  :root {
    color-scheme: light dark;
    --background:    light-dark(#F9FAF5, #1A1A1A);
    --surface:       light-dark(#FFFFFF, #252525);
    --surface-raised: light-dark(#FFFFFF, #303030); /* alerts, action sheets: dark lifts what floats (1.29:1 on dimmed rows) */
    --thumb:         light-dark(#FFFFFF, rgb(255 255 255 / 0.2));  /* segmented thumb: dark 1.9:1 on its track (surface was 1.03) */
    --ink:           light-dark(#1C1C1C, #F2F2F0);
    --ink-secondary: light-dark(#6B6B69, #8E8E8C);  /* web: 5.1:1 in light, as on the site; dark 4.67:1 on surface */
    --ink-receded:   light-dark(#737371, #8E8E8C);  /* web: iOS #8A8A88 is 3.3:1 in light (#737371 4.5:1), 4.43 on dark surface */
    --hairline:      light-dark(rgb(0 0 0 / 0.08), rgb(255 255 255 / 0.08));
    --accent:        light-dark(#B8325A, #ED6E8C);
    --destructive:   light-dark(#D70015, #FF6961);  /* Apple's Increase Contrast reds: 5.4 / 5.4 / 5.7:1 */
    --card-scale: 1;
    --person-text: calc(7rem * var(--card-scale));  /* room a person card keeps under its photo: name + description */
  }
  :root[data-theme="light"] { color-scheme: light; }
  :root[data-theme="dark"] { color-scheme: dark; }
  :root[data-theme="forest"] {
    color-scheme: dark;  /* forest forces the dark scheme, as in the app */
    --background: #0E1913; --surface: #16241B; --ink: #EEF2EC; --ink-secondary: #83938A; --ink-receded: #83938A;
    --surface-raised: #22362A;  /* 1.37:1 on dimmed forest rows */
  }
  @media (prefers-contrast: more) { :root, :root[data-theme] { --ink-secondary: var(--ink); } }  /* receded stays: 4.5:1, carries 017 #17 */
  @media (min-width: 64rem) { :root { --card-scale: 1.25; } }               /* a laptop is read from ~1.5x a phone's distance */

  html { font-size: 106.25%; line-height: 1.5; -webkit-text-size-adjust: 100%; text-size-adjust: 100%; }
  @supports (font: -apple-system-body) and (-webkit-touch-callout: none) {
    html { font: -apple-system-body; line-height: 1.5; }  /* iPhone Safari: follow Dynamic Type */
  }
  body { background: var(--background); color: var(--ink); -webkit-font-smoothing: antialiased; }
  ::selection { background: color-mix(in srgb, var(--accent) 28%, transparent); }
  input, textarea { caret-color: var(--accent); }  /* accent rule: the text caret */
  /* <dialog> UA defaults cleared once (§6 "<dialog> note"): sheets and alerts carry their own recipes. */
  dialog { margin: auto; padding: 0; border: 0; max-width: none; max-height: none; color: inherit; background: none; }
  /* One clear control everywhere (§6 `SearchField`): the engines' own (Chromium blue, WebKit grey) are hidden. */
  input[type="search"]::-webkit-search-cancel-button, input[type="search"]::-webkit-search-decoration { appearance: none; }
}

/* ---------- Variants ---------- */
/* dark: the dark scheme, whichever way it was chosen (System + OS dark, Dark, Forest). Colours never need it (the
   tokens switch); it is for assets: the logo files and the third-party sign-in buttons. */
@custom-variant dark {
  &:where([data-theme="dark"], [data-theme="dark"] *, [data-theme="forest"], [data-theme="forest"] *) { @slot; }
  @media (prefers-color-scheme: dark) { &:where(:root:not([data-theme]), :root:not([data-theme]) *) { @slot; } }
}
/* keys: there is a keyboard and a fine pointer (a Mac, a PC, an iPad with a trackpad). Key hints only. */
@custom-variant keys (@media (hover: hover) and (pointer: fine));

/* ---------- The few utilities Tailwind lacks ---------- */
@utility focus-ring { &:focus-visible { outline: 2px solid var(--ink); outline-offset: 2px; } }
@utility focus-ring-inset { &:focus-visible { outline-offset: -2px; } }  /* rows inside a clipped group */
@utility safe-area {
  padding: env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left);
}
/* iOS inset-grouped separators: a hairline between children, inset 16 px from the leading edge. */
@utility separators-inset {
  & > * { position: relative; }
  & > * + *::before { content: ""; position: absolute; top: 0; left: 16px; right: 0; border-top: 1px solid var(--hairline); }
}
/* The milestones popover hangs 8 px under the counter (CSS anchor positioning; without it, the UA centres it). */
@utility anchor-counter { anchor-name: --counter; }
@utility under-counter {
  @supports (position-area: bottom) {
    position-anchor: --counter; position-area: bottom; justify-self: anchor-center; inset: auto; margin: 8px 0 0;
  }
}
/* A <progress> drawn as a 4 px ink bar on a hairline track, the same in every engine. */
@utility progress-ink {
  appearance: none; border: 0; border-radius: 9999px; overflow: hidden; background: var(--hairline); color: var(--ink);
  &::-webkit-progress-bar { background: var(--hairline); }
  &::-webkit-progress-value { background: var(--ink); border-radius: 9999px; }
  &::-moz-progress-bar { background: var(--ink); border-radius: 9999px; }
}
/* Study's stage measures its own height, so a person photo can fit it (§5 "Person cards"). */
@utility stage-box { container-type: size; }
/* A person photo: 240 px wide at most, smaller when the stage can't also hold the name and description under it
   (never under 120 px: below that the stage scrolls). Height from aspect-4/5. */
@utility photo-fit { width: clamp(120px, (100cqh - var(--person-text)) * 0.8, 240px); }

/* ---------- Third-party buttons: the only literal colours (Apple's and Google's sign-in guidelines) ---------- */
@layer components {
  .signin-button {
    @apply flex h-11 w-full items-center justify-center overflow-hidden rounded-full px-4 font-medium leading-none focus-ring;
    font-size: 19px;
    background: light-dark(#fff, #131314); color: light-dark(#1f1f1f, #e3e3e3);   /* Google Light / Dark */
    border: 1px solid light-dark(#747775, #8e918f);
  }
  .signin-button.apple { background: light-dark(#000, #fff); color: light-dark(#fff, #000); border: 0; }
}
```

### What it maps

| Design system | Tailwind | Utilities |
|---|---|---|
| Colours `background`, `surface`, `ink`, `secondaryInk`, `recededInk`, hairline, accent, destructive | `--color-*` pointing at runtime variables (`@theme inline`) | `bg-background`, `bg-surface`, `text-ink`, `text-ink-secondary`, `text-ink-receded`, `ring-hairline`, `text-accent`, `text-destructive`, `bg-scrim`; opacity modifiers work (`ring-ink/16`, `bg-ink/4`) |
| Themes System / Light / Dark / Forest | `light-dark()` pairs on `:root` + `data-theme` on `<html>` | nothing: every colour utility switches by itself |
| iOS text styles | `--text-*` with line heights | `text-large-title` … `text-footnote` |
| Card face (017) | `--text-card-*` × `--card-scale` | `text-card-1/2/3/body` |
| Spacing 4/8/16/24/40, 44 control | `--spacing: 4px` | steps `1 2 4 6 10` and `11`; `3` (12) and `2.75` (11) for list rows only |
| Layout sizes | `--spacing-study/sheet/dock`, `--container-measure/card/signin/alert` | `md:h-study`, `md:h-sheet`, `min-h-dock`, `max-w-measure`, `max-w-card` |
| Radii 4/8/10/12/16/20 | `--radius-*` | `rounded-key`, `-thumb`, `-seg`, `-row`, `-alert`, `-sheet`, `rounded-full` |
| Focus ring (2 px ink, 2 px out) | `@utility focus-ring` (+ `focus-ring-inset` inside clipped groups) | on every interactive element |
| Motion `standard` | default transition 250 ms ease-in-out; `--animate-*` | `transition-colors`, `animate-fade-in`, `animate-sheet-in`, `animate-pulse-mark` |

**Themes.** System = no `data-theme`; `color-scheme: light dark` lets `light-dark()` follow the OS. An explicit
choice in Settings sets `data-theme="light" | "dark" | "forest"` on `<html>` (stored in `localStorage`, applied by
a tiny blocking `theme.js` before the CSS so dark and forest never flash light). Forest forces the dark scheme and
overrides five colours; accent and destructive keep their dark values. **Colours never use `dark:`**: the variables
switch. `dark:` (System + OS dark, Dark, Forest) exists only for assets: the logo files (`dark:hidden` /
`hidden dark:block`). There is no `forest:` variant; nothing needs one.

**Contrast (web-only values).** `--ink-receded` `#737371` in light (iOS `#8A8A88` is 3.3:1 on the web's terms, and
WCAG's "large text" starts at 24 px, not 19 pt medium; `#737371` is 4.5:1 and still a clear step below ink).
`--ink-secondary` `#6B6B69` in light (5.1:1, as on the site). In dark both are `#8E8E8C` (iOS `#8A8A88` is 4.43:1 on
the dark `surface` #252525, where alerts, popovers and deck rows put secondary text; `#8E8E8C` is 4.67:1 there and
5.3:1 on `background`; the step is invisible beside iOS). `--destructive` is Apple's Increase Contrast red
(`#D70015` / `#FF6961`: 5.4 / 5.4 / 5.7:1; system red is 3.55:1 on white). `prefers-contrast: more` turns secondary
ink into ink in every theme; receded ink stays (it carries the weight transfer and is already 4.5:1).

**Accent:** the web app is the app, so it follows the app's accent rules (design-system.md, "Accent"): only the
number in Study's counter (`text-accent`), the text caret and selection (base layer), and the logo. No `text-accent`
anywhere else (links, buttons, focus rings, hints). The static site's "no pink in chrome" rule stays for the site.

**Variants.** `keys:` = `(hover: hover) and (pointer: fine)`: key hints only, always with `sm:` (`keys:sm:block`).
`hover:` is already hover-capable-only in v4, so touch never sticks a hover state. `motion-reduce:` /
`motion-safe:` for every animation (§4). `aria-pressed:`, `aria-checked:`, `focus-within:`, `placeholder:`,
`backdrop:` (on `<dialog>`) are Tailwind's own.

**Engineer additions reviewed (phase 1, 2026-11-30), all accepted into the stylesheet above:** `source(".")` (only
`src/` is scanned, so the design lint's fixtures can't leak classes into the build); the `<dialog>` reset in the base
layer and `--spacing-sheet-max` (as §6's note asked); `anchor-counter` / `under-counter` (CSS anchor positioning for
the milestones popover, with the UA's centred popover as the fallback where `position-area` is unsupported: fine);
`progress-ink` (the milestone rows' bar, one look in every engine); the two-line error slot on sign-in as a grid
stack (`grid *:col-start-1 *:row-start-1`: `*:` is Tailwind's own child variant, not an arbitrary one, so rule 2
allows it). **Not accepted:** `min-h-19` on Study's bar: it is a border-box height, so it holds 76 px but the `lg`
bar with the counter is 92 (`lg:py-6`), and the card jumps 16 px when a notice replaces the counter. The bar's
height comes from a 44 px slot instead (§6 `StudyBar`). Added by design-lead after the review: `stage-box`,
`photo-fit`, `--person-text` (the person photo, §5) and the dark `#8E8E8C` secondary/receded ink (contrast, below).

### Rules

1. **Mobile first.** Unprefixed classes are the phone (390). `sm:` `md:` `lg:` only add; never write a phone style
   behind `max-*:`.
2. **Tokens only.** The defaults are reset (`--color-*: initial` …), so `text-red-500`, `rounded-xl`, `shadow-lg`
   don't compile. **No arbitrary values** (`w-[37px]`, `bg-[#fff]`, `grid-cols-[44px_1fr]`) and no arbitrary
   variants (`[&>*]:`). A missing value becomes a named, commented token in `@theme` or a named `@utility` in
   `app.css`, reviewed by design-lead. The one exception: the Apple and Google sign-in buttons' literal colours,
   which those companies' guidelines fix (`.signin-button` in `@layer components`).
3. **One owner per property.** A recipe never sets a property its variants change: `CELL` sets no colour, so a
   destructive row adds `text-destructive` without a conflict (two utilities of one property in one class list
   resolve by stylesheet order, not class order).
4. **Recipes live in components.** The class lists of §6 are each written once, in their Svelte component; variants
   are props (`<TextButton wide>`, `<Cell destructive>`), not copied lists.
5. `@apply` only inside `app.css` (the sign-in buttons), never in components.

## 3. Breakpoints and layout

| Prefix | From | What changes |
|---|---|---|
| (none) | 0, designed at **390** | the iOS screens: Study bar 16 px from the edges, card text in the full width (24 px margins), rating row at the bottom with **Forgot · Got it**; sheets fill the window; no key hints |
| `sm` | 600 | key hints may show (`keys:sm:`): only with a keyboard and a fine pointer |
| `md` | 720 | **four rating buttons, Forgot · Hard · Got it · Easy** (pointer and touch alike; user, 2026-11-30); Study becomes a centred column 640 wide and 600–720 tall (§15; vertically centred, bottom padding 24 instead of 48, 64 px kept above the row); sheets float: 640 wide, 760 tall at most, radius 20, 40 px from the window's edges, over a dimmed Study (an iPad form sheet; as wide as Study's column, so it covers its bar and its close button sits over the Deck button) |
| `lg` | 1024 | **the desktop layout (§14)**: sidebar + content panes, no sheets for Cards / editor / Settings; card text × 1.25 (`--card-scale`: a laptop is read from about 1.5× a phone's distance; only card text scales, chrome stays its size); Study bar inset 24 px top and bottom |

Past 1024 the layout is §14's; Study's 640 px column (600–720 tall, §15) and its 1.25 type stay as they are (an `xl:` step would only
spread the card to the corners). Breakpoints are in rem (16 px in media queries
whatever the root size). Safe areas through `safe-area` (`env(safe-area-inset-*)`, `viewport-fit=cover`); `h-dvh`
so mobile Safari's bars don't hide the rating row.

## 4. Input and motion

**Keyboard** (one place: a `?` shortcuts sheet lists them; hints show on the controls):

| Key | Action | iOS equivalent |
|---|---|---|
| Space, Enter | Show answer | tap the card / "Show answer" |
| 1 or ← | Forgot | "Forgot" |
| 2 or ↓ | Hard | the rating drag's down/left end (spec 019) |
| 3 or → | Got it | "Got it" |
| 4 or ↑ | Easy | the rating drag's up/right end |
| E | edit the card's text inline (Enter saves, Esc cancels) | double-tap or long-press the revealed text (spec 050) |
| R | the quick report: Ask + the five reasons | double-tap the revealed card outside the text (spec 050) |
| D | open Cards (Deck); `/` focuses search there | `list.bullet` |
| N | new card | `plus` |
| B | previous card: the last rated card, to change its rating (spec 038) | left-edge back swipe |
| Esc | close the sheet / popover / edit; on a previous card, back to studying (spec 038) | close button / forward swipe |
| ⌘/Ctrl + Enter | Save in the editor | `checkmark` |

Digits follow the four buttons' reading order (and Anki's 1–4, which keyboard users of flashcard apps know); the
arrows keep the dial's geometry. Both always work. **Key caps:** with two buttons (below `md`) Forgot and Got it
show ← and →; with four, 1 2 3 4. Shortcuts are single keys without modifiers only when no text field has focus,
and never override browser keys.

**Pointer:** click = tap; double-click = double-tap (edit on the text, quick report elsewhere, as on iOS);
right-click = long press (the Study menu; edit on the revealed text, spec 050); hover shows a hairline circle behind
icon buttons and a hairline fill behind text buttons. **Touch:** tap to reveal, the same quiet buttons; double-tap as
on iOS. Below 720 px a phone browser gets Forgot / Got it (the 96-dot rating drag, spec 019, is not in v1; decision 4).

**Motion:** reveal = the answer fades in (`animate-fade-in`) and the question crossfades to `text-ink-receded`
(`transition-colors`, 0.25 s ease-in-out); the answer's space is reserved before reveal (`invisible` slot), so the
question never moves (017 rule 8); the reveal lift (017 #14) only when the question would sit > 40 px above centre
(`motion-safe:` transform). Next card: 0.25 s fade, no slide. Sheets: `animate-sheet-in` (fade + 8 px rise).
Logo (**v1, decided 2026-11-30 after phase 1**): the launch mark on "All caught up" fades in once
(`motion-safe:animate-fade-in`, 0.25 s); the loading mark, after 0.5 s of loading, pulses opacity
(`animate-pulse-mark`, 1.6 s, the same with Reduce Motion: it moves nothing). Both are inline SVG with the brand
geometry (`docs/design/brand/logo-*.svg`), `fill-ink` and `fill-accent`. The iOS draw-in and 3D tilt are not
ported in v1: the brand mark is two filled shapes, not strokes, so a `stroke-dashoffset` draw-in would need a
separate stroke geometry, and the tilt is a flourish on a screen seen a few seconds a day. A calm fade is on brand;
revisit only if the web gets its own launch screen. **Reduce Motion** (`motion-reduce:`): no lift, sheets fade
without the rise (`motion-reduce:animate-fade-in`), the launch mark appears without the fade; the question's colour
crossfade and the answer's fade stay (017 #17: they don't move anything).

## 5. Screens

Each screen: the phone first, then what `md:` / `lg:` add. Copy, states and ids follow the iOS specs cited; ids keep
the iOS `accessibilityIdentifier` names as `data-testid` so tests read the same (`study.reveal`,
`study.rate.again|hard|good|easy`, `study.remaining`, …; the full list is in spec 034). Class lists: §6.

### Sign-in (`SignIn`; specs 030c, 030f, 030g)
**Phone:** the consent page's column, 24 px margins, optically centred (its centre 48 px above the middle): the logo mark 72 px,
"la carte" in title bold, "Sign in to get your deck." in secondary ink, then **Continue with Apple** above **Continue
with Google**: the two 44 px pills to Apple's and Google's guidelines, official files only (as on the consent page),
Apple black on light / white on dark, Google's Light / Dark button colours. Under them a one-line error slot, 16 px
below Google (030c decision 8 copy, ink, subheadline; reserved so a short error moves nothing, a rare two-line one
pushes Privacy down one line), then the "Privacy" link 8 px below the slot (44 px under Google in all; decided
after phase 1: the two-line slot left 64 px of blank paper there, which read as a mistake). No server field (the web app talks to its own origin). Both buttons start the
server's OAuth redirect flow (§8); while it runs the pressed button shows a small spinner.
**Wider:** the column stops at 22 rem; nothing else changes.

### Study (`Study` = `StudyBar` + `CardFace` + `RatingRow`; specs 001, 009c, 011, 014d, 015, 017, 021)
**Phone:**
- **Bar:** Deck (list) left, Add (plus) right, both 44 px, 16 px from the edges; between them the counter "**8** to
  review" / "**3** at risk" / "**15** new", subheadline secondary ink with only the number in accent. Click opens the
  milestones popover (`popover` attribute, anchored under the counter; rows only, as on iOS). The same slot shows
  the notices ("Reviews done", "Reported", "Couldn't save the edit", …) in secondary ink, no accent.
- **Card text:** spec 017 unchanged, measured in the card column (window − 48 px, at most 578 px): question ≤ 24
  chars `text-card-1` medium, 25–60 `text-card-2` medium, longer or with a line break `text-card-3` medium; the
  answer one tier below (short: `text-card-3`, regular under a centred question, medium under a leading one; else
  `text-card-body`, always **regular**, as iOS's `.body`). **Alignment from rendered lines:** 1–2 lines centre (`text-center`, balanced wrap), 3+ lines
  lead (`text-left`, pretty wrap); one axis per card (#16): under a leading question the answer leads too.
  **Weight transfer** (#17, #18): on reveal the question goes `text-ink-receded`, the answer is ink. Overlong content
  scrolls inside the stage; the bar and row never scroll. Line measurement: the same "taller than when clamped to 2
  lines" check, done with `line-clamp-2` on a hidden clone (`ResizeObserver` re-runs it on resize; the tier and axis
  classes are the only classes the script chooses).
- **Row:** before reveal one quiet "Show answer"; after, **Forgot** and **Got it**, title3 ink text buttons 40 px
  apart, 48 px above the bottom edge. While ↓/↑ is held the labels read "Hard"/"Easy" as on iOS (019 #6).
- **Person cards** (014d): photo 4:5 `rounded-sheet`, **240 px wide at most and capped to the stage's height**, hint
  "Name and description?" under it; revealed layout photo → name → description as on iOS. The photo yields, never
  the text: it is as wide as leaves `--person-text` (7 rem × card scale: name + description + gaps) free under it in
  the stage, between 120 and 240 px (`stage-box` on the stage, `photo-fit aspect-4/5` on the photo). Front and
  revealed use the same size, so nothing moves on reveal. On a phone the stage is tall and the photo is 240; in
  Study's 600 px column it is about 225 px at `md` and 185 at `lg` (decided 2026-11-30 after phase 1: the earlier
  300 px `lg` photo filled the whole stage and pushed the name below the fold; a taller column was refused because
  laptop windows are often under 750 px, and a fixed smaller size would still break in short windows). A failed
  photo shows the hairline placeholder and files the silent `broken_photo` report.
- **Report** (015, 016): the iOS confirmation dialog's items, as a `<dialog>` action sheet from the bottom (no
  title): "Ask about this card", "This is wrong", "I don't want this card", "I doubt this is correct", "I want it
  phrased differently", "Other…", Cancel. "Other…" opens "What's wrong?" with a text field and "Report". "Ask about
  this card" opens the chosen AI app's **web** URL with the prompt (Vibe → Le Chat, Claude, ChatGPT, Perplexity, Grok,
  Copy only), in a new tab. **Notice wording on the web:** iOS's "Copied · X isn't installed" can't happen (a web page
  always opens, and a `noopener` tab gives no handle to tell whether a blocker stopped it). The clipboard is written
  first, in the same click or key handler, then the tab opens. Three notices, secondary ink in the bar's slot as
  every notice: copy succeeded → **"Copied"** (every app, Copy only too, as on iOS); copy rejected (no permission,
  page not focused) and the app is Claude or ChatGPT, whose prompt travels in the URL → **"Opened in Claude"** /
  **"Opened in ChatGPT"**; copy rejected otherwise → **"Couldn't copy"**.
- **Inline edit** (010): the text becomes a `<textarea>` in the same font, colour and width (`field-sizing-content`);
  caret in accent; Enter saves (optimistic `PATCH /cards/{id}`), Esc cancels.

**`sm:` + `keys:`** each rating button shows its key cap 8 px under the label (18 px tall, `ring-ink/16`,
`rounded-key`): Space; ← →.
**`md:`** the whole screen moves into the centred 640 × 600 column, row 24 px above its bottom; the row shows
**Forgot · Hard · Got it · Easy**, 32 px apart (caps 1 2 3 4); holding ↓/↑ no longer relabels (Hard and Easy are on
screen). The report menu becomes a centred modal action sheet, 300 px (`max-w-alert`), over the scrim (decided
2026-11-30 after phase 1, replacing "anchored to the card": the card is the whole stage, so there is no small source
to point at; iPadOS and macOS show a source-less confirmation dialog centred, and a modal `<dialog>` keeps the focus
trap and Esc for free, which an anchored popover would need rebuilding). The two groups carry **no shadow** at any
width: the scrim already lifts them, and two shadows overlapped into a dark band between the groups.
**`lg:`** card text × 1.25 (the person photo stays capped, above); bar inset 24 px.

### All caught up, empty, error, loading
- **All caught up:** the launch mark 64 px (draws in once), "All caught up" in `text-card-1` medium, "Next card in 23
  hours" in subheadline secondary ink, optically centred (48 px above the middle); bar keeps Deck and Add, no counter.
- **No cards yet** / "Ask your agent to add some"; **Can't reach your deck** with a retry icon button (001 #5–7).
- **Loading:** nothing for 0.5 s, then the loading mark (009c #4).
All follow Study's `md:` column and `lg:` scale.

### Cards (deck) and search (`Deck`, `SearchField`, `NoteRow`; specs 002, 009a, 014c, 028)
**Phone:** a full-window sheet: close (xmark) left, Settings (gear) and Add (plus) right; "Cards" title bold; a
search field always visible (0.3 s debounce, `GET /notes?query=`; its focus ring is drawn on the field, not the
input); one row per note: `surface`, radius 12, hairline ring, 8 px apart; meta line (queue label left from
`note.next`, "N directions" right), front in ink, back in secondary ink, one line each with an ellipsis; person rows
with a 44 px circle photo. Tap opens the editor. Delete: a row's context menu (long-press / right-click: Edit,
Delete) and the Delete key on a focused row; both delete at once, as iOS's swipe does. Empty states "No matches",
"No cards yet", "Can't reach your deck". A `9 notes · 14 cards` footnote closes the list (a filtered list too: it counts
the matches). The row menu (Edit, Delete) is an action sheet: bottom of the window on a phone, centred from `md`.
**`sm:` + `keys:`** the search field shows its `/` cap (`/` focuses it) while the query is empty; with a query the
field's own clear button takes that place (one trailing control, never two).
**`md:`** the sheet floats (§3).

### Note editor (`NoteEditor`; specs 014c, 027, 009b)
**Phone:** a full-window sheet: Cancel (xmark) left, title centred ("New card" / "Edit card" / "New person" / "Edit
person"), Save (checkmark) right, disabled until valid. New notes: a Basic | Person segmented control (220 px,
centred). Fields in one `surface` group with a caption label each (Front, Back; or Photo URL, Name, Description
"Role, or how you know them"); once the Photo URL holds a URL, an 88 px circle preview appears above the group (none
while it's empty: an empty grey disc is noise). "Directions" as checkmark rows (`role="checkbox"`, never toggles),
footer "Each direction is its own card." (person: "Each direction is its own card: it shows that field and asks for
the rest.", as iOS) / "Choose at least one direction". Editing an existing note adds "Delete card" (destructive) at
the bottom, 40 px below the footer (`mt-10`: a destructive row keeps its distance). A note that can't be loaded keeps
the "Edit card" / "Edit person" title (or "Edit card" when the type is unknown), hides Save, and shows "Couldn't load
this card" or "Can't reach your deck" + retry (state titles have no full stop). Closing with changes asks "Discard changes?" (an alert, below).
**`md:`** the sheet floats.

### Settings (`Settings`; specs 003, 004, 016b, 030c, 030d, 033)
**Phone:** a full-window sheet pushed from Cards (back chevron). Groups as on iOS, in order:
1. **Account:** email + "Signed in with Google/Apple"; "Access tokens" ›; "Sign Out".
2. **Connect an AI App:** one row that opens **`/connect`** (the existing server page, same tab, back returns to
   the app); footer "Let Claude, ChatGPT or Vibe read and add cards in your deck." The app doesn't rebuild it.
3. **Appearance:** System / Light / Dark / Forest segmented control in a group; applies at once.
4. **Ask AI:** App picker (`<select>` styled as a value row with an up/down chevron).
5. "Privacy Policy" ↗ and **Delete Account** (destructive), footer "Deletes your account and all its data from the
   server."

**Access Tokens** (030d; titles in Title Case as iOS: "Access Tokens", "New Token", "Token Created"): rows with name
and a "Created · Last used · Expires" footnote, a "Revoke" text button in destructive red (the web has no swipe)
that asks first (alert "Revoke “<name>”?" / "Scripts and agents using it stop working." / Cancel · **Revoke**);
+ opens the form (name, expiry Never / 30 days / 90 days / 1 year); the new token is shown once, monospaced
(`font-mono`), with "Copy" and "You won't see this token again." Footnote copy: dates "12 Nov" in the current
year, "10 Feb 2027" otherwise (Apple's Mail/Files convention); "Last used" relative ("today", "2 hours ago", iOS
`.relative(.named)`) or "Never used"; "Expires 10 Feb" only when the token expires (no "Never expires", as iOS).
Each part is a `whitespace-nowrap` span, so lines break only at the " · " separators.
**`md:`** the sheet floats.

### Alerts: delete account (030c decision 9), discard changes
At every width the system alert's shape: 300 px (24 px from a phone's edges at most), radius 16, two buttons:
"Delete your account?" / "Your deck, reviews, activity and feedback are deleted from the server. This can't be
undone." / Cancel · **Delete Account** (destructive, semibold). Focus starts on Cancel. Then `DELETE /me`; on success,
the sign-in screen; on failure "Couldn't delete your account. Try again."

## 6. Component recipes

The class lists, exactly as the mockups use them (`gen.py`). Each is written once, in its Svelte component.

**Shared**

| Component | Classes |
|---|---|
| `IconButton` | `grid size-11 shrink-0 cursor-pointer place-items-center rounded-full text-ink hover:bg-hairline focus-ring` |
| `Icon` (`<svg>`) | `size-5.5` + attributes `fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"` |
| `TextButton` | `inline-flex min-h-11 min-w-11 cursor-pointer flex-col items-center justify-center gap-2 rounded-row px-4 text-title3 text-ink hover:bg-hairline focus-ring`; `wide` prop: `inline-flex` → `hidden md:inline-flex` |
| `KeyHint` (span around `<kbd>`) | `hidden text-footnote text-ink-secondary keys:sm:block` |
| `<kbd>` | `inline-block font-sans h-4.5 min-w-4.5 rounded-key px-1.25 text-center leading-4.25 ring-1 ring-ink/16 ring-inset` |
| `Logo` (asset swap) | `… dark:hidden` + `… hidden dark:block` (the inline-SVG `Logo` component takes `fill-ink` / `fill-accent` and needs neither) |

**Study**

| Component | Classes |
|---|---|
| `Study` frame / column | `h-dvh md:grid md:place-items-center` / `safe-area flex h-dvh flex-col md:h-study md:max-h-dvh md:w-full md:max-w-measure` |
| `StudyBar` / its centre slot | `flex items-center justify-between gap-2 p-4 lg:py-6` / `flex min-h-11 items-center justify-center` (the slot holds the counter or a notice; 44 px whatever is in it, so the card never moves when they swap) |
| `Counter` / its number | `inline-flex min-h-11 cursor-pointer items-center rounded-full px-4 text-subheadline text-ink-secondary hover:bg-hairline focus-ring` / `font-normal text-accent` |
| notice | `text-center text-subheadline text-ink-secondary` |
| `CardFace` stage | `grid min-h-0 flex-1 items-center-safe overflow-y-auto px-6 stage-box` |
| person photo / placeholder | `photo-fit aspect-4/5 rounded-sheet bg-hairline object-cover` (no `w-*`; §5) |
| map-card stage (spec 061: place, station map, lines map, location) | `grid-rows-map-card content-center-safe pt-1.5 pb-4 md:pt-0` = `var(--spacing-map-title) minmax(240px,var(--spacing-map-card)) var(--spacing-map-answer)` (spec 061 N1–N3): fixed title box, content `justify-end` (name row, 16 and a 44 px roundel row only on cards with badges, 24; N10) and answer box (24 + one `text-subheadline` line), the block centred with 6 px of headroom over it at phone width only (`pt-1.5 md:pt-0`, N12 amended: bar ink → name ink 43 px on 390 × 844; desktop keeps Rev 2's table); map row as tall as the stage leaves, 240 px to `--spacing-map-card` 520 px (≈ 462 on 390 × 844), full column width (location too, N7), never × `--card-scale` (the name is: `--spacing-map-name` = scaled `text-card-1` line, N11); fades 40 CSS px (N4); stage `md:pb-8` |
| `ReportMenu` (`<dialog>`) / group / item | `mx-auto mb-0 w-full max-w-measure animate-sheet-in p-2 pb-6 backdrop:bg-scrim motion-reduce:animate-fade-in md:mb-auto md:max-w-alert md:p-0 overflow-visible` (`overflow-visible`: a modal dialog is `overflow: auto` by the UA, which clips the groups' shadow) / `overflow-hidden rounded-alert bg-surface-raised separators-inset md:shadow-alert` (from `md` it floats over dimmed rows of
the same surface and needs the lift), Cancel's group + `mt-2` / `flex min-h-11 w-full cursor-pointer items-center justify-center px-4 py-2.75 text-body hover:bg-ink/4 focus-ring focus-ring-inset`, Cancel + `font-semibold` |
| `CardText` | `mx-auto flex w-full max-w-card flex-col gap-6` + `text-center *:text-balance` (1–2 lines) or `text-left *:text-pretty` (3+) |
| question | `font-medium tracking-title transition-colors` + tier + `text-ink` → `text-ink-receded` on reveal |
| answer / its reserved slot | `text-ink animate-fade-in` + tier / `invisible` + tier |
| tiers | `text-card-1` · `text-card-2` · `text-card-3` · `text-card-body` |
| `RatingRow` | `flex min-h-dock items-start justify-center gap-10 px-6 pt-4 pb-12 md:gap-8 md:pb-6` |
| `CaughtUp` / title / next | `mb-12 grid justify-items-center gap-6 text-center` / `text-card-1 font-medium tracking-title` / `text-subheadline text-ink-secondary` |

**Sheets, lists, forms**

| Component | Classes |
|---|---|
| `Sheet` | scrim `fixed inset-0 flex items-center justify-center bg-scrim md:p-10` around the panel `flex size-full flex-col overflow-hidden bg-background animate-sheet-in motion-reduce:animate-fade-in md:h-sheet md:max-h-full md:max-w-measure md:rounded-sheet md:shadow-sheet` (a flex scrim: a grid one leaves `max-h-full` unresolved and the sheet overflows short windows) |
| `SheetBar` / heading | `flex items-center justify-between gap-2 p-4` / `text-body font-semibold` |
| pane / inner | `min-h-0 flex-1 overflow-y-auto px-4 pb-10` / `mx-auto max-w-measure` |
| screen title | `text-title font-bold tracking-title` |
| `SearchField` (`<label>`) | `my-4 flex min-h-11 items-center gap-2 rounded-row bg-surface px-4 text-ink-secondary ring-1 ring-hairline focus-within:outline-2 focus-within:outline-offset-2 focus-within:outline-ink`; glyph `size-4.25` stroke 1.8 (the placeholder's weight, not an icon button's 22 px) |
| its clear button (with a query, in place of the `/` cap) | `<button type="button" aria-label="Clear search" data-testid="deck.search.clear">` `-mr-3.5 grid size-11 shrink-0 cursor-pointer place-items-center rounded-full text-ink-secondary hover:text-ink focus-ring`; glyph `xmark.circle.fill` drawn at `size-4.25` (17 px, the search glyph's size): `<circle cx=8.5 cy=8.5 r=8.5 fill=currentColor>` + an x from 6 to 11 on both axes, `stroke-surface` 1.6 round caps. The 44 px box centres the glyph, `-mr-3.5` puts its right edge 16 px from the field's edge, mirroring the search glyph. Click: empty the query, keep focus in the input |
| its input / `/` cap | `min-w-0 flex-1 bg-transparent text-ink outline-none placeholder:text-ink-secondary` / `hidden font-sans rounded-key px-1.25 text-footnote ring-1 ring-hairline ring-inset keys:sm:inline` |
| list | `grid grid-cols-1 gap-2` (`grid-cols-1` is `minmax(0,1fr)`: without it a long truncated row widens the column past the window) |
| `NoteRow` | `block rounded-row bg-surface px-4 py-3 ring-1 ring-hairline hover:ring-ink/20 focus-ring`; meta `flex justify-between gap-4 text-footnote text-ink-secondary`; front `truncate`; back `truncate text-ink-secondary`; person: `mt-1 flex items-center gap-3` around the avatar and a `min-w-0` text block |
| avatar | `size-11 shrink-0 rounded-full bg-hairline object-cover` |
| count footnote | `mt-6 text-center text-footnote text-ink-secondary` |
| `Group` title / group | `mx-4 mt-6 mb-2 text-body font-semibold first:mt-4` / `overflow-hidden rounded-row bg-surface ring-1 ring-hairline separators-inset` |
| `Cell` | `flex min-h-11 w-full items-center justify-between gap-4 px-4 py-2.75 text-left` (no colour: ink by inheritance; `destructive` prop adds `text-destructive`) |
| `Cell` as button/link | the above + `cursor-pointer hover:bg-ink/4 focus-ring focus-ring-inset` |
| cell detail / value / chevron | `block text-footnote text-ink-secondary` / `inline-flex items-center gap-1.5 text-ink-secondary` / `h-3.25 w-2 shrink-0 text-ink-secondary` |
| group footnote | `mx-4 mt-2 text-footnote text-pretty text-ink-secondary` |
| `Field` / label / input | `grid min-h-11 w-full gap-0.5 px-4 py-2.75 text-left` / `text-footnote text-ink-secondary` / `field-sizing-content min-h-6 resize-none bg-transparent text-ink outline-none placeholder:text-ink-secondary`; single-line inputs (Photo URL) + `text-ellipsis` |
| `Segmented` / segment | `grid rounded-seg bg-ink/6 p-0.5` + `grid-cols-4 mx-4` (Appearance, inside a `py-2` group) or `grid-cols-2 mx-auto my-4 w-55` (Basic / Person) / `min-h-8 cursor-pointer rounded-thumb text-subheadline text-ink focus-ring aria-pressed:bg-thumb aria-pressed:font-semibold aria-pressed:shadow-thumb` |
| Revoke | `-mr-4 min-h-11 shrink-0 cursor-pointer rounded-row px-4 text-body text-destructive hover:bg-hairline focus-ring` (`-mr-4`: the button sits in a `px-4` cell; its text ends 16 px from the group edge like every chevron and value; the hover pill runs to the edge and the group's `overflow-hidden` clips it) |
| `Alert` (`<dialog>`) | `w-full max-w-alert overflow-hidden rounded-alert bg-surface-raised text-center shadow-alert backdrop:bg-scrim`; body `px-4 pt-5 pb-4`, title `text-body leading-snug font-semibold`, message `mt-1 text-footnote`; actions `grid grid-cols-2 border-t border-hairline`, buttons `min-h-11 cursor-pointer focus-ring focus-ring-inset`, the second + `border-l border-hairline font-semibold text-destructive` |
| `SignIn` | `safe-area h-dvh` > `grid h-full place-items-center p-6` > `mb-24 w-full max-w-signin text-center`; mark `mx-auto size-18`; title `mt-6 text-title font-bold tracking-title`; line `mt-2 text-ink-secondary`; buttons `mt-10 grid gap-3` of `.signin-button` (`.apple`); legal `mt-6 text-footnote text-ink-secondary`, link `underline decoration-1 underline-offset-3 focus-ring` |

**`<dialog>` note.** The mockups draw sheets and alerts with a fixed wrapper, because a static page can't open a
modal. In the app they are `<dialog>`s opened with `showModal()`: the UA's dialog defaults are cleared once in
`app.css`'s base layer (`dialog { margin: auto; padding: 0; border: 0; max-width: none; max-height: none; color:
inherit; background: none; }`), `backdrop:bg-scrim` replaces the scrim's background, and the panel classes stay as
above. The 40 px window margin from `md` then needs a named token (`--spacing-sheet-max: calc(100dvh - 80px)`, used
as `md:max-h-sheet-max`): engineers add the token, never the arbitrary value.

## 7. Blind A/B

### Round 1–2: the study screen (before Tailwind)
Three directions, full viewports at 390 and 1440, light and dark, front and revealed, judged blind by design-critic:

| Direction | Score |
|---|---|
| Paper: the iOS screen, chrome in the window corners, key caps under the buttons | **7.5** (won) |
| Column: everything in a centred 640 px column, one separate hint line | 6.5 |
| Card: the text on a white/grey card surface, chrome outside | 4.5 |

The card lost on "one thing on screen" (the slab outweighs the word; dark mode a muddy grey step). The winner took
the column's centred 640 px bar and its distance to the actions, plus the critic's fixes (8 px cap gap, one cap
size, reserved answer slot, balanced wrap). Round 2 (not blind): **Study 8.5/10, other screens 7/10**. Taken after
it: the study column 600 px tall, sheets 640 px wide, no default button border on form rows, an up/down chevron on
the Ask AI picker, sign-in 48 px above centre, a 1 px Privacy underline. Declined: a darker receded question (70%
ink): spec 017 #18 deliberately lightened it on iOS (user, 2026-11-29); `#737371` is the lightest that meets 4.5:1.

### Round 3: hand-written CSS vs Tailwind mobile-first (2026-11-30)
Does the move to Tailwind change anything a user sees? The current hand-written mockups against the Tailwind
mobile-first ones, unlabelled (A/B in random order), 36 full-viewport pairs: Study (front, revealed, long card, all
caught up), Cards, editor, Settings, sign-in at **390 and 768**, light and dark, plus forest. Judged by
design-critic, key revealed after the verdict.

| Version | Score |
|---|---|
| Hand-written CSS (before) | 6.5 |
| **Tailwind, mobile first** | **7.5** (won) |

- Phone Study screens are pixel-identical. At 768 only the Tailwind version shows the four rating buttons (Forgot ·
  Hard · Got it · Easy, gaps equal edge to edge, group centred, caps 8 px under the labels); the old one still had two.
- Lists and forms are 2–4 px denser per row (iOS footnote/subheadline line heights instead of an inherited 1.5):
  rated slightly better, closer to iOS. Sign-in's title block is tighter: slightly better. No colour, contrast or
  theme change; no regression.
- Fixed after the verdict (both versions had them): the deck rows overflowed a phone window (a long truncated row
  widened the grid column; `grid-cols-1` fixes it, and "N directions" shows again); sign-in sat 25 px above the
  middle instead of 48 (`mb-24`); footnote line height set to iOS's 13/18 (1.385).
- Also found while converting: destructive rows rendered in ink when the cell recipe set a colour (rule 3), the
  sheet overflowed short windows with a grid scrim (now flex), `<kbd>` inherited Tailwind's monospace (now
  `font-sans`), and forest kept its secondary ink under Increase Contrast (now overridden in every theme).

Every render passes `design-review.py --mode web`: **126 of 126** (14 screens × 390/768/1440 × light/dark, plus 14
forest screens × 3 widths).

## 8. Svelte structure, and what is SPA-only

Components (each mock page marks them): `App` (theme, auth state, view switch) · `SignIn` · `Study` (`StudyBar`,
`Counter` + `Milestones` popover, `CardFace` with `CardText`, `RatingRow`, `ReportMenu`, `CaughtUp`, `Message`) ·
`Sheet` (the `<dialog>` wrapper) · `Deck` (`SearchField`, `NoteRow`) · `NoteEditor` · `Settings` (`Group`, `Cell`,
`Segmented`) · `AccessTokens` · `Alert` · `Logo` (`progress`, launch / loading variants) · `Icon` · `TextButton`,
`IconButton`, `KeyHint`. Styling: §2 and §6 (one `app.css`, utilities in markup, no component `<style>`).

Nothing here needs SvelteKit-style server rendering. Flags for the architect:
- **Routing:** client-side. The views are Study (root), Cards, editor, Settings, tokens; sheets are state, not
  pages. If they get URLs (`/app/cards`, `/app/settings`), the server must answer every `/app/*` with `index.html`
  (one SPA fallback route); with hash URLs it needn't. **Deep links are not required by the design.**
- **First paint:** no SSR, so the shell paints `background` at once (theme read by a tiny blocking `theme.js`
  before the CSS loads, to avoid a light flash in dark/forest) and the loading mark only after 0.5 s.
- **Build:** Vite + `@tailwindcss/vite` emit one hashed CSS file (unused utilities are never generated); no runtime
  CSS-in-JS.
- **OAuth:** a public client with PKCE and an https redirect to `/app/` (the callback is handled client-side). The
  server needs a built-in first-party client (like `la-carte-ios`): a DCR client would get the agents' consent page
  and is refused `DELETE /me` and `POST /me/tokens` (`_app_only`, auth.py). Where the tokens live (memory + refresh
  token in storage vs an httpOnly cookie) is the architect's call; the design doesn't depend on it.
- **Same origin** avoids CORS (today only `/token` and `/revoke` send CORS headers) and keeps `/connect` and
  `/privacy` one click away.
- **CSP:** the app needs `script-src 'self'` and `connect-src 'self'`; `style-src 'self'` holds (Tailwind emits a
  file, no inline styles); no web fonts, no third parties (the Ask AI links open new tabs, they don't fetch).

## 9. Out of v1 by design
Nothing the iOS app lacks (no stats, streaks, decks, import). The widget and the share/Ask-AI native handoffs are
iOS-only; the rating drag waits on decision 4.

## 10. Open questions for the user
**Answered by the user, 2026-11-30** (spec [034](../specs/034-web-app.md)): 1. study **and** editing (sign-in, Study,
Cards + search, editor, Settings with tokens); 2. `/app` on the API's host; 3. served by the API, same origin, one
deploy; 4. Forgot / Got it below 720 px, four buttons from 720, keys 1–4 and the arrows; the dial is not ported.
1. **Scope of v1:** study only (sign-in, Study, all-caught-up, Settings with sign out / theme / delete account), or
   editing too (Cards, search, editor, access tokens)? The design covers both; study-only halves the work.
2. **URL:** `/app` on the API's host (the proposal), or a subdomain?
3. **Same server:** served by the API (same origin: no CORS, one deploy, `/connect` and `/privacy` beside it), or a
   separate static host (needs CORS on the REST routes and a second deploy)?
4. **Rating on a phone browser:** Forgot / Got it below 720 px (proposal; four buttons from 720 are decided), or port
   the 96-dot dial for touch at phone width?

## 11. Phase 1 implementation review (2026-11-30)

Branch `web-app` at c49e39d, renders at 390 / 768 / 1440 × light / dark (+ forest). `design-review.py --mode web`:
93 of 96 PASS; the 3 FAILs were the dark disabled "Report" button at 4.43:1 (fixed by the dark ink token, §2).
design-critic, against the mockups, not blind: **fidelity 9/10** (element boxes within a pixel on sign-in, front,
revealed, long, all caught up at every width), **screens on their own 6/10** (the person card and the popovers).
Decisions taken: person photo capped to the stage (§5), report menu centred from `md` (§5), logo fade and pulse
for v1 (§4), web "Ask" notices (§5), app.css additions (§2), the bar's 44 px slot (§6), sign-in's one-line error
slot (§5), long answers regular (§5).

**Fixes for web-engineer** (each one is the doc's current text; QA re-renders the same screens after):
1. `web/src/app.css`: take the §2 stylesheet's new lines: dark `--ink-secondary` / `--ink-receded` `#8E8E8C`;
   `--person-text` in `:root`; `--shadow-popover`; utilities `stage-box` and `photo-fit`.
2. `PersonCard.svelte` (photo and placeholder): replace `aspect-4/5 w-60 … lg:w-75` with
   `photo-fit aspect-4/5 rounded-sheet bg-hairline` (+ `object-cover` on the `<img>`). `CardFace.svelte` stage
   (line ~80): add `stage-box`. Check at 1440 × 800 that name and description sit inside the stage with air above
   the rating row, and that overlong content scrolls in the stage instead of being clipped.
3. `PersonCard.svelte`: the photo must not move on reveal (017 rule 8; it rises 29.5 px today). On the front,
   render the answer fields (name, description) as an `invisible` `aria-hidden` block, and stack the hint over it
   (`grid *:col-start-1 *:row-start-1`, hint `self-start`), as `CardFace` reserves a text card's answer.
4. `CardFace.svelte` (answer classes): `text-card-body` answers are regular, drop `font-medium` for that tier;
   medium stays only for a short `text-card-3` answer under a leading question.
5. `Study.svelte` header: drop `min-h-19`; wrap the slot's content (counter, notices) in
   `<div class="flex min-h-11 items-center justify-center">`, rendered even when empty, so the bar is 76 px below
   `lg` and 92 px from `lg` whatever it holds (today the card shifts 16 px at `lg` when a notice replaces the
   counter, and caught-up / empty / offline sit 8 px high).
6. `Study.svelte`, while editing inline: the slot shows `Enter to save · Esc to cancel` (`text-subheadline
   text-ink-secondary`, `hidden keys:sm:block`) instead of nothing; on touch it stays empty, as on iOS, where the
   keyboard says it.
7. `ReportMenu.svelte`: remove `shadow-alert` from both groups (`group` and the Cancel group); the scrim lifts them.
8. `ReportMenu.svelte`, "What's wrong?" field: `bg-surface ring-1 ring-ink/16` instead of `bg-background
   ring-hairline` (a field in a white alert reads as a field); no placeholder (iOS has none).
9. `Counter.svelte` popover: `shadow-sheet` → `shadow-popover`.
10. `SignIn.svelte`: the error slot reserves one line (`&nbsp;` once, not `&nbsp;<br />&nbsp;`), `mt-4`; Privacy
    `mt-2`.
11. `state/study.svelte.ts` + `lib/askAI.ts`: the Ask notices of §5: "Copied"; on a rejected copy "Opened in
    Claude" / "Opened in ChatGPT" for those two apps, "Couldn't copy" otherwise. Copy before `open`, same handler.
12. `RatingRow.svelte`, below `md`: while ↓/↑ relabels Forgot → Hard or Got it → Easy, the buttons must not shift.
    Stack both labels in each button (`grid *:col-start-1 *:row-start-1`), the inactive one `invisible`, so the
    button is always as wide as its wider label.
13. `Shortcuts.svelte`: key caps in this sheet `min-w-6` so single-glyph caps line up (arrows and digits wobble by
    2 px today); the sheet is content-sized from `md`: `md:h-fit` (on the `<dialog>`, which
    is the panel here; `md:max-h-sheet-max` still caps it) instead of `md:h-sheet`, and its inner column `md:h-auto`.

Accepted as is: the report action sheet on a phone shows the dimmed rating row through the 8 px gap above Cancel
(iOS does the same); the counter hides while editing (as iOS, `StudyView` line 87); the milestones popover's done
step in secondary ink with a check (as iOS).

**For the architect (spec 034):** AC 15's "240 px, 300 from 1024" becomes "at most 240 px, capped to the stage
(web-app.md §5)"; AC 16's "popover anchored to the card from 720" becomes "a centred action sheet from 720"; AC 17
adds the rejected-copy notices; the logo ACs read fade-in / pulse (§4).

## 12. Phase 2 implementation review (2026-11-30)

Branch `web-app-2` at c04bd34: Cards, search, the row menu, the note editor and the discard alert, 12 screens at
390 / 768×1024 / 1440×900 × light / dark. `design-review.py --mode web`: 72 of 72 PASS. design-critic, against the
mockups, not blind: **fidelity 8.5/10, screens on their own 8/10**. Measured as drawn: rows (16 px edges, radius 12,
8 px gaps, 92 / 96 px tall), 44 px thumbnails, 220 px segmented control, 88 px preview, 47 px direction rows, the
floating sheet (640 × 760, centred), the 300 px alert. Accepted: no gear until phase 3; the discard alert's iOS copy
"Discard changes?" / Keep editing · **Discard**; the person directions footer (iOS copy, now in §5); the count
footnote under search results (§5).

**Fixes for web-engineer** (each is the doc's current text; QA re-renders the same screens after):
1. `Deck.svelte` SearchField: the search glyph is 22 px (the icon-button size); make it `size-4.25`, stroke 1.8
   (an `Icon` size/stroke prop, or a `search` glyph drawn at that size). Mock: 17 px at y 138.5.
2. `NoteEditor.svelte` line ~168: the Delete card group `mt-6` → `mt-10` (24 → 40 px below the footer).
3. `NoteEditor.svelte` not-found / offline: the header says "New card" with a disabled check. Keep the edit title
   ("Edit card" when the note's type is unknown), don't render Save in those phases, and drop the full stop:
   "Couldn't load this card".
4. `Deck.svelte` SearchField: render the `/` key cap only while the query is empty (with a query, the native clear
   button is the one trailing control).
5. `NoteEditor.svelte` Photo URL input: + `text-ellipsis` (the URL is cut mid-glyph at the field's edge today).
6. `ActionSheet.svelte` and `ReportMenu.svelte` action group: + `md:shadow-alert` (dark, 1440: the menu's `#252525`
   sat on dimmed `#1C1C1C` rows at about 1.1:1 and read as another row).


**QA follow-ups** (`qa/reports/034-phase2.md`, screens in `qa/screenshots/034-phase2/web/`; measured on the Chromium
PNGs, contrast as WCAG ratios):
7. **Basic | Person in dark.** Measured (`web-editor-new-person-390-dark`): thumb `#252525` on track `#272726`,
   **1.03:1**, and the thumb is the *darker* one (`surface` is darker than `ink/6` over `background`). iOS lifts the
   thumb in dark (grey thumb on a near-black track). New token `--thumb: light-dark(#FFFFFF, rgb(255 255 255 / 0.2))`
   + `--color-thumb` (§2; translucent so forest tints itself); segment `aria-pressed:bg-surface` →
   **`aria-pressed:bg-thumb`** (§6). Dark: 1.91:1 on the sheet's track, 1.89:1 inside a Settings group; ink on the
   thumb 6.97 / 6.15:1. Light is unchanged (`#FFFFFF`). Appearance's segmented control gets it too (same component).
8. **Action sheet at 1440.** The shadow never rendered: no ring, no shadow pixel at the group's edge in light or dark
   (`web-deck-menu-1440-*`, row `y 806`: `#1C1C1C` straight to `#252525`). A modal `<dialog>` is `overflow: auto`
   (HTML rendering defaults) and `ActionSheet`'s dialog wraps the groups exactly from `md` (`md:p-0`), so it clips
   their `md:shadow-alert`. Two changes:
   - `ActionSheet.svelte` dialog: + **`overflow-visible`**.
   - Shadow alone is too little in dark (black on near-black; tone stays 1.11:1, `#252525` on dimmed `#1C1C1C`).
     New token `--surface-raised: light-dark(#FFFFFF, #303030)`, forest `#22362A` (§2): what floats over content
     is lighter in dark, as iOS's elevated colours. `ActionSheet.svelte` `group`, `ReportMenu.svelte` and
     `Alert.svelte` dialogs: **`bg-surface` → `bg-surface-raised`**. Dark 1.29:1 on dimmed rows plus the hairline
     ring and shadow; forest 1.37:1; ink 11.8:1, destructive 4.68:1 on it. Rule: no `ink-secondary` text on
     `surface-raised` (4.0:1); the alert's message stays `ink`.
9. **Focus ring on Close in the not-found editor.** The browser is right by its own rules: after a page load with no
   pointer input, programmatic focus matches `:focus-visible`, and `showModal()` focuses the first control. But the
   design is wrong: an iOS sheet opens with nothing highlighted, and Close is not where the user's attention
   belongs. Decision: **a sheet focuses its title on open**, not its first control (the APG pattern when the
   first control isn't the natural start; VoiceOver reads the title, Tab goes to Close next).
   - `Sheet.svelte`: after `showModal()`, focus `#{labelledby}` (`dialog.querySelector<HTMLElement>("#" + labelledby)?.focus()`
     in the `modal` attach or an `onopen` step; Sheet only).
   - The titles it points at (`NoteEditor.svelte` `#editor-title`, `Deck.svelte` `#deck-title`, later Settings):
     + **`tabindex="-1"`** and **`outline-none`** (a heading is not a control: no ring, ever).
   - Unchanged: a new card still focuses its first field (`focusFirstField` runs after, in a microtask); `/` still
     focuses search; `Alert` still focuses Keep editing (a default button is the right start there); a real Tab
     still shows the ring on Close.
   QA: re-render `web-editor-notfound-*`, `web-editor-edit-*`, `web-deck-list-*` (no ring); assert
   `document.activeElement` is the title in the edit and not-found cases and the first textarea in new.
10. **Search clear button** (`deck.search.clear`), recipe in §6 `SearchField`:
   - app.css base: hide `::-webkit-search-cancel-button` and `::-webkit-search-decoration` (§2), both engines,
     so ours is the only one.
   - Rendered only while the query is non-empty, in the `/` cap's place (§5: one trailing control).
   - `<button type="button" aria-label="Clear search" data-testid="deck.search.clear"
     class="-mr-3.5 grid size-11 shrink-0 cursor-pointer place-items-center rounded-full text-ink-secondary hover:text-ink focus-ring">`.
     44 × 44 hit area, exactly the field's height, so the field doesn't grow.
   - Glyph: `xmark.circle.fill` at 17 px (`size-4.25`, the search glyph's size): a `currentColor` disc
     (`r = 8.5`) with an x from 6 to 11 on both axes in a 17-unit viewBox, `stroke-surface`, width 1.6, round caps.
     `ink-secondary` disc: 5.1:1 light, 4.67:1 dark on the field.
   - Position: `-mr-3.5` (14 px) into the field's 16 px right padding; the 44 px box centres the 17 px glyph with
     13.5 px either side, so the glyph's right edge sits 15.5 ≈ 16 px from the field's edge, mirroring the search
     glyph's 16 px on the left. The input's `gap-2` stays.
   - Click: set the query to "" (results come back at once, no debounce needed for empty) and focus the input. Esc
     in a non-empty field clears it as before.

## 13. Phase 3 implementation review (2026-11-30)

Branch `web-app-3` at ea9b48b: Settings (+ forest, delete alert, delete error), Access Tokens (list, empty, create,
created), 390 / 768×1024 / 1440×900 × light / dark. `design-review.py --mode web`: **48 of 48 PASS** (contrast min
4.67). design-critic, against the mockups, not blind: **fidelity 8.5/10, screens on their own 7.5/10**. Measured as
drawn: group titles and cells to the pixel (47 px cells, 16 px insets, `mt-10` = 40 px before Privacy), account line,
Appearance thumb dark `#5B5B5A` on `#323231` 1.89:1 (§12 item 7), Ask AI value + up/down chevron, the 300 px alert on
`surface-raised` (1.41:1 on the dim), create form and shown-once block as iOS. Accepted from iOS: Title Case titles,
the Ask AI footnote, the tokens footnote "A token lets a script or an MCP client use your deck. Keep it secret, like
a password." (§5 updated).

**Fixes for web-engineer** (QA re-renders `web-settings-error-*`, `web-tokens-list-*`, `web-settings-*` after):
1. `Settings.svelte` delete failure: the `settings.error` footnote lands below the fold at every width (390: y 831,
   viewport 844; 1440: outside the floating sheet), so a failed delete looks like nothing happened. Replace it
   with an `Alert` as iOS (`SettingsView.swift:48`): title "Couldn't delete your account. Try again.", one **OK**
   button (single-button variant: `grid-cols-1`, OK `font-semibold`, no destructive). Keep its test id on the alert.
2. `AccessTokens.svelte` Revoke button: + **`-mr-4`** (§6 Revoke). Today its text ends 32 px from the group's edge,
   every other trailing element 16 px.
3. `lib/format.ts` `tokenDetail` → return the parts (array); `AccessTokens.svelte` renders each in a
   `<span class="whitespace-nowrap">` joined by " · " (today "Last used 2 / hours ago" breaks inside a phrase).
   Copy (§5): drop the year for dates in the current year ("Created 12 Nov"), keep it otherwise ("Expires 10 Feb
   2027"); drop "Never expires" (iOS omits it; Never is the default, so it would sit on almost every row). Unit-test
   both date cases.
4. Group footnote recipe (Settings' and AccessTokens' footnote class): + **`text-pretty`** ("app." widowed on the
   Ask AI footnote at 390).
5. Revoke asks first: one tap on the web is one gesture (iOS needs swipe + tap). Reuse `Alert`: "Revoke “<name>”?" /
   "Scripts and agents using it stop working." / Cancel · **Revoke** (destructive, semibold); focus starts on
   Cancel. Test ids `tokens.revoke.confirm` / `tokens.revoke.cancel`.


## 14. Desktop (from 1024 px, 2026-12-01)

User, on the live app: "looks wrong. like phone design weird on pc (works for phone format) but pc format should look pc
native." Everything below 1024 px stays exactly as §3–§6. From `lg` (1024) the app is laid out like a Mac or desktop web
app (Apple Notes and Mail, Things, Linear): a sidebar, content in panes, and pointer-sized controls. Study stays the calm
centred card.

### 14.1 What read as "phone on a PC" (renders of `0d26e02` at 1440×900 and 1280×800)
1. **Cards, the editor and Settings are iPad form sheets**: 640 px panels over a grey scrim that dims the empty Study
   behind them, with an `xmark` to close. On a 1440 px screen the list shows 6 notes and wastes about 55 % of the window.
2. **Navigation is iOS's**: Settings is reached only from Cards (gear → a pushed sheet with a back chevron). There is
   no app-level navigation, and the window never shows where you are.
3. **Study's bar floats in mid-window**: the list and plus icons and the counter sit inside the 640 px column at
   y ≈ 196, like a phone nav bar dropped into the page. The icons have no labels and the app shows no name.
4. **Phone list rows**: each note is its own rounded `surface` box about 100 px tall, with three lines.
5. **Phone editor**: the editor replaces the list as another sheet, with a `checkmark` as Save, a full-width
   "Delete card" row, and a centred 88 px avatar.
6. **Action sheets**: right-clicking a row opens an iOS action sheet (Edit / Delete / Cancel) over a scrim, not a menu.
7. **Touch sizes everywhere**: 44 px icon buttons, 47 px cells and 17 px body text in lists, at about 1.5× a desktop
   app's density.

### 14.2 The direction: sidebar + panes (blind A/B, §14.11)
```
┌──────────────┬────────────────────────────────────────────────────────┐
│ ▮ la carte   │                                                        │  Study: the 640 × 600 column
│ ▭ Study      │                  22 to review                          │  centred in the content area
│ ☰ Cards    7 │                  serendipity                           │
│ + New card N │          finding something good without …              │
│              │          Forgot    Hard    Got it    Easy              │
│ ⚙ Settings   │            1        2        3        4                │
│ ada@…        │                                                        │
└──────────────┴────────────────────────────────────────────────────────┘
┌──────────────┬──────────────────────┬─────────────────────────────────┐
│ sidebar      │ Cards 7 notes·11  +  │ Edit card            Revert Save│  Cards: list + editor pane
│              ├──────────────────────┼─────────────────────────────────┤  (one 52 px toolbar line,
│              │ [Search          / ] │ ┌ Front ──────────────┐         │   one hairline under it)
│              │ serendipity      New │ │ Back                │         │
│              │ Ada Lovelace  3 days │ └─────────────────────┘         │
└──────────────┴──────────────────────┴─────────────────────────────────┘
```
Renders (real Svelte components with the tokens and recipes below, 1440×900, 1280×800, 1024×768, light and dark):
`design-review.py --mode web` **42 of 42 PASS**.

### 14.3 Tokens (`app.css`)
```css
/* in @theme */
--container-sidebar: 232px;   /* desktop: the sidebar */
--container-list: 360px;      /* desktop: the Cards list pane */
/* utilities */
@utility shell-sidebar { grid-template-columns: var(--container-sidebar) minmax(0, 1fr); }
@utility split-list { grid-template-columns: var(--container-list) minmax(0, 1fr); }
```
Two more spacing steps for desktop only: `8` (32 px, a pointer-sized control) and `13` (52 px, the toolbar line). As
everywhere, no arbitrary values.

**Touch at 1024+ (iPad landscape, touch laptops):** the layout is the same, but the controls stay 44 px. Every
compact height in this section is written `h-11 keys:h-8` (sidebar items, buttons, the search field, icon buttons):
32 px only with a fine pointer (the `keys:` variant, §2). List rows already pass 44.

### 14.4 How it is built (for web-engineer)
- `App.svelte` holds one rune, `wide = matchMedia("(min-width: 64rem)")`, and listens for changes. CSS alone can't do
  this: a modal `<dialog>` can't become an inline pane. When `wide`, App renders `Shell` (sidebar + content) and puts
  the route's view in the content area. Otherwise it renders exactly what it renders today.
- `Sheet.svelte` gets an `inline` prop. When `inline`, it renders a `<section aria-labelledby>` (`flex h-full min-h-0
  flex-col`) instead of the modal `<dialog>`, with no scrim, focus trap or `animate-sheet-in`. Deck, NoteEditor,
  Settings and AccessTokens pass `inline={wide}`. Their headers switch on `wide` too (14.6–14.8). Stores, routes and
  behaviour don't change.
- Routes don't change: `/app/` Study, `/app/cards` Cards with no selection, `/app/cards/<id>` and `/app/cards/new` Cards
  with the editor pane, `/app/settings`, `/app/settings/tokens`. Clicking a sidebar item `navigate`s to its route, so
  Back and Forward work as they do today. At `wide`, Cards stays mounted under the editor (the list is visible).
- Resizing across 1024 swaps layouts on the same route. An open editor keeps its store, so no edit is lost.

### 14.5 Shell and sidebar (`Shell.svelte`, new)
| Element | Classes / content |
|---|---|
| shell | `grid h-dvh shell-sidebar` |
| sidebar `<aside>` | `flex min-h-0 flex-col border-r border-hairline bg-ink/3 px-3 pb-3` |
| brand row | `flex h-13 shrink-0 items-center gap-2 px-2.5`: `Logo variant="still"` `size-4.5` + "la carte" `text-subheadline font-semibold tracking-title` (not a link) |
| `<nav aria-label="la carte">` | `mt-2 grid gap-0.5`: **Study** (glyph `stack`, new: a 15 × 12 rounded rect with a 9 px line above it, the `rectangle.stack` idea), **Cards** (`list`, with the note count) |
| nav item (`<a href>`) | `flex h-11 keys:h-8 w-full cursor-pointer items-center gap-2.5 rounded-thumb px-2.5 text-subheadline text-ink hover:bg-ink/4 focus-ring`; current: `aria-current="page"` + `bg-ink/6 font-medium`; glyph `size-4.5` stroke 1.7 in `text-ink-secondary`; count `text-footnote text-ink-secondary tabular-nums` on the right |
| New card (`<button>`) | the nav-item recipe + `mt-4 text-ink-secondary hover:text-ink`, glyph `plus`, a trailing `N` key cap (the `/` cap recipe, `keys:` only) |
| bottom block | `mt-auto grid gap-0.5`: **Settings** (`gear`, nav item), then the account email `truncate px-2.5 pt-2 text-footnote text-ink-secondary` |
| content | `min-h-0 min-w-0` |

There is no due count on Study: Study's own counter says it, with its milestone popover, and the critic flagged a
second "22" as duplication. The Cards count is the number of notes (`deck.notes.length` once loaded; hidden until
then). Every glyph in the chrome is 18 px, logo included (design-review's sibling-size check).

**Ids:** `nav.study`, `nav.cards`, `nav.cards.count`, `nav.add`, `nav.settings`, `nav.account`.

### 14.6 Study at `wide`
- The frame stays `h-dvh md:grid md:place-items-center`, but now inside the content area, so the 640 × 600 column
  centres in the space right of the sidebar.
- **The bar loses its two icon buttons** (Cards and Add are in the sidebar): `study.deck` and `study.add` are not
  rendered at `wide`. The 44 px slot with the counter or notice stays where it is, so the card doesn't move.
- **Rating row:** four equal columns, so the 1 2 3 4 caps sit on one grid. Each `TextButton` in the row gets
  `lg:w-24`, and the row `lg:gap-2` (96 px columns). The hover fill (`hover:bg-hairline`, radius 12) already shows
  them as buttons.
- All caught up, empty, offline, loading, the report menu (centred, §5), the shortcuts sheet and the milestones
  popover: unchanged.

### 14.7 Cards (list pane + editor pane)
`Deck` at `wide`: `grid h-full split-list`. The left column is the list pane; the right column is the editor pane or
the empty pane.

| Element | Classes / content |
|---|---|
| list pane | `flex min-h-0 flex-col border-r border-hairline` |
| toolbar | `flex h-13 shrink-0 items-center gap-2 border-b border-hairline pr-2 pl-4`: "Cards" (`#deck-title`, `text-subheadline font-semibold`, `tabindex=-1 outline-none`) · count `flex-1 text-footnote text-ink-secondary` ("7 notes · 11 cards": the count footnote moves here from under the list) · `+` icon button `grid size-11 keys:size-8 place-items-center rounded-thumb hover:bg-ink/6 focus-ring`, glyph 18 px, `aria-label="New card"`, id `deck.add` |
| search | `mx-3 mt-3 mb-2 flex h-11 keys:h-8 items-center gap-2 rounded-thumb bg-ink/5 px-2.5 text-ink-secondary focus-within:outline-2 focus-within:outline-ink`; glyph `size-4` stroke 1.8; input `text-subheadline`; the `/` cap and the clear button as §6 (clear button `size-8 -mr-1.5`) |
| list | `<ul>` `min-h-0 flex-1 overflow-y-auto px-2 pb-4` |
| row (`NoteRow wide`) | `flex w-full cursor-pointer items-center gap-3 rounded-thumb px-3 py-2 text-left focus-ring hover:bg-ink/4`; selected (`aria-current="true"`): `bg-ink/7`. Line 1: `flex items-baseline gap-3` = front (person: name) `min-w-0 flex-1 truncate text-subheadline font-medium text-ink` + queue label `shrink-0 text-footnote text-ink-secondary`. Line 2: back (person: description) `block truncate text-subheadline text-ink-secondary`. Person: avatar `size-9 rounded-full` before the text. "N directions" is not in the row (it is in the editor's Directions group). 56–60 px per row |
| empty pane (no selection) | `grid place-items-center text-subheadline text-ink-secondary`: "No card selected", id `deck.detail.empty` |
| messages (No matches, No cards yet, offline) | in the list pane, as today, `mt-16` |

**Selection** is the route. Clicking a row navigates to `/app/cards/<id>`, and the row matching the route is
selected. ↑ and ↓ on a focused row move focus and selection (navigate with `replace`, so Back doesn't walk the list).
Enter on a row focuses the editor's first field. Delete and Backspace on a focused row delete it, as today.
**Right-click** opens a menu at the pointer instead of the action sheet: a `popover` element positioned at the click,
`min-w-40 rounded-row bg-surface-raised p-1 shadow-popover`, items `flex h-11 keys:h-7 w-full items-center rounded-thumb
px-2.5 text-subheadline hover:bg-ink/6 focus-ring`, Edit and Delete (Delete `text-destructive`), no Cancel (Esc and an
outside click close it: `popover="auto"`). Ids stay `deck.row.<id>.edit` / `.delete`.

### 14.8 Note editor pane (`NoteEditor` at `wide`)
| Element | Classes / content |
|---|---|
| pane | `flex h-full min-h-0 flex-col` (the inline Sheet) |
| toolbar | `flex h-13 shrink-0 items-center justify-between gap-2 border-b border-hairline px-6`: title left (`#editor-title`, `text-subheadline font-semibold`, same strings as today), then on the right **Revert** (only while dirty) and **Save** |
| button recipe | `inline-flex h-11 keys:h-8 cursor-pointer items-center rounded-thumb px-3 text-subheadline font-medium focus-ring` |
| Revert | + `text-ink-secondary hover:bg-ink/4 hover:text-ink`; puts the fields back to the loaded note (a new note: empties them). id `editor.revert` |
| Save | enabled: + `bg-ink text-background hover:bg-ink/85`; disabled (`!canSave`, nothing to save or invalid): + `cursor-default text-ink-secondary ring-1 ring-ink/16 ring-inset`, with `disabled`. (A grey fill measured 4.50:1 in dark and failed design-review, so it is outlined.) id `editor.save` |
| body | `min-h-0 flex-1 overflow-y-auto px-6 pb-10` > `max-w-measure` (**left-aligned**, no `mx-auto`: the form starts under the toolbar title) |
| person preview | 88 px circle, left-aligned (`mt-6`, no `mx-auto`) |
| groups, fields, Directions, footers | §6 recipes unchanged; Directions rows `min-h-10` (40 px) with an 18 px check |
| Basic / Person (new note) | the segmented control left-aligned (`my-4 w-55`, no `mx-auto`) |
| Delete | no longer a full-width group. `mt-10 flex items-center justify-between px-4`: "Added 12 Nov" (`created_at`, the §5 date format, `text-footnote text-ink-secondary`) on the left, and the button recipe + `-mr-3 text-destructive hover:bg-ink/4` "Delete card" on the right, same behaviour and id `editor.delete` |

The `xmark` Close is not rendered at `wide` (the pane closes when you pick something else). **Leaving a dirty editor**
(another row, a sidebar item, Esc, Back) asks "Discard changes?" through the existing Alert, as closing the sheet does
today. **Keys:** ⌘S / Ctrl+S and ⌘Enter / Ctrl+Enter save (preventDefault on the browser's Save Page); Esc in a field
blurs to the selected row; Esc on the row with a clean editor clears the selection (`/app/cards`). New card (`N`, the
sidebar or the `+`) opens `/app/cards/new` in the pane and focuses Front, as today.

### 14.9 Settings and Access Tokens (panes)
`Settings` at `wide`: the inline Sheet in the content area. Toolbar `flex h-13 shrink-0 items-center border-b
border-hairline px-6` with "Settings" (`#settings-title`, `text-subheadline font-semibold`). No back chevron
(`settings.back` is not rendered; the sidebar is the way out). Body `px-6 pb-10` > `max-w-measure`, left-aligned; every
group as §5/§6. **Access Tokens** replaces Settings in the same pane. Its toolbar starts with a text button "Settings"
(`text-subheadline text-ink-secondary hover:text-ink`, glyph `back` 18 px, id `tokens.back`), then the title "Access
Tokens", with `+` on the right. The create and created forms stay dialogs. The sidebar keeps **Settings** current on
both routes.

**Alerts** (delete account, revoke, discard) stay the centred 300 px alert at every width: that is the desktop shape
already. Sign-in is unchanged: a centred column is what desktop sign-in pages look like.

### 14.10 Keyboard at `wide` (additions; §4 still holds)
| Key | Action |
|---|---|
| S | Study (when no text field is focused) |
| D | Cards (as today) |
| N | New card, in the editor pane |
| / | focus search (on Cards; from Study: go to Cards, then focus search) |
| ↑ ↓ | move the selection in the Cards list |
| ⌘S / Ctrl+S, ⌘Enter / Ctrl+Enter | Save in the editor |
| Esc | editor field → its row; row → clear the selection |

Study's keys (Space, 1–4, arrows, E, R, ?) work only while Study is the current section. The `?` shortcuts sheet gets
the new rows. Show ⌘ on Apple platforms and Ctrl elsewhere (`navigator.userAgentData?.platform ?? navigator.platform`).

### 14.11 Blind A/B (design-critic, 2026-12-01)
Three versions, unlabelled and in random order, 18 full-screen renders: Study front and revealed (1440×900 light,
1280×800 dark) and Cards with a basic and a person note open (1440×900 light, 1280×800 light and dark). Judged against
Apple's Mac and iCloud apps, Linear and Things. Key revealed after the verdict.

| Version | Study | Cards | Overall |
|---|---|---|---|
| Current (sheets over Study) | 5 | 2 | **3** |
| **Sidebar + list + editor pane** (this section) | 7 | 8 | **8** (won) |
| Top bar with tabs + table + inspector | 7 | 7 | 7 |

The top bar lost because its centred text tabs and outlined "New card" button read as a website header, not an app,
and because it stacked two toolbars whose rules didn't line up. Its table was liked: a possible later dense view at
1280+ (not in this change). Taken from the critic after the verdict and in the renders above:
- One 52 px toolbar line with one hairline across the list and editor panes.
- The editor form left-aligned under its title.
- `+` labelled "New card" in the sidebar, plus a `+` in the list toolbar.
- No duplicated due count.
- Save outlined until there is something to save.
- Equal rating columns.

Declined: a collapsible sidebar during Study. With two items it is quiet, and a toggle is more chrome. Revisit if
users ask.

### 14.12 For QA
New Playwright screens at 1440×900 and 1280×800 (light, dark): Study front and revealed, Cards with no selection, Cards
with a basic and a person note, the dirty editor, new card, the row menu, Settings, Access Tokens. Phone and 768
renders must be byte-identical to before. Tests that run at desktop width and use `study.deck`, `study.add`,
`deck.close` or `settings.back` must use the `nav.*` ids there.

## 15. Large screens: the study screen (2026-12-10)

Owner feedback: "the buttons like Show answer are too close to the actual question" on the website.

### 15.1 Rules adopted (sources)
| Rule | Source |
|---|---|
| Card and its rating row are **one centred group**, separated from everything else by space; the gap *between* card and row must be clearly larger than the gaps *inside* the card (24 px), or the row reads as part of the answer | NN/g, [Proximity](https://www.nngroup.com/articles/gestalt-proximity/) ("varying amounts of whitespace to either unite or separate"); HIG [Layout](https://developer.apple.com/design/human-interface-guidelines/layout) ("use negative space … to show which elements are related") |
| Leave room around buttons so they are distinct from content; hit regions ≥ 44 pt; same-size buttons for a set of choices | HIG [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons) |
| **Don't dock the row to the window's bottom edge** on a desktop: macOS windows get dragged below the screen, and Fitts says the target should stay near where the eye and pointer already are | HIG [Layout](https://developer.apple.com/design/human-interface-guidelines/layout), macOS ("Avoid placing controls … at the bottom of a window"); NN/g [Fitts's law](https://www.nngroup.com/articles/fitts-law/) |
| Don't stretch: fixed-width buttons, a capped text column (~60 characters), content scaled modestly, critical content in one viewport | M3 adaptive guidance ([codelab](https://developer.android.com/codelabs/adaptive-material-guidance): "max line length of 60 characters", buttons "fixed to a certain width"); NN/g [Content dispersion](https://www.nngroup.com/articles/content-dispersion/); Baymard [line length](https://baymard.com/blog/line-length-readability) 50–75 |
| A 1280–1920 window minus the sidebar is M3 *expanded* to *extra-large*: it needs its own proportions, not the phone column scaled | M3 [window size classes](https://developer.android.com/develop/ui/compose/layouts/adaptive/use-window-size-classes) |
| Keyboard first on desktop: keep the Space / 1–4 caps | HIG [Designing for macOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos) |

### 15.2 What was wrong (renders of `3b4e480`, CSS px, ink to ink)
The Study column was a fixed **640 × 600** box from `md` up, centred in the pane. In 800–1080 px tall windows it used
55–75 % of the height and left 100–240 px empty above and below, while the stage inside it (≈ 392 px) was too short for
a picture: the photo and the map fill it and sit on the row.

| Card, revealed | 1280×800 | 1440×900 | 1920×1080 | 768×1024 | 390×844 |
|---|---|---|---|---|---|
| basic (answer → row) | 168 | 168 | 168 | 183 | 315 |
| person (description → row) | **42** | **42** | **42** | **34** | 161 |
| station map (name → row) | **46** | **46** | **46** | **41** | — |
| front: question → "Show answer" | 220 | 220 | 220 | 230 | 362 |
| column height / window | 75 % | 67 % | 56 % | 59 % | 100 % |

Map 292 px and photo ≈ 185 × 230 at 1440×900, in a 2880 × 1800 render with ≈ 600 px of it empty. The report dialog
(centred 300 px action sheet over the scrim) is fine and stays.

### 15.3 The fix (from `md`, 720 px; phones unchanged)
- **A taller column, never docked:** `--spacing-study` becomes `clamp(600px, 100dvh - 120px, 720px)` (was 600px):
  800 → 680, 900 and taller → 720. Still centred and `max-w-measure` (640) wide, so the rating row stays 140 px or more
  above the window's bottom edge at 900 (HIG: no controls at a macOS window's bottom). A first proposal let it grow to
  840 and lost the blind A/B (§15.4): the row read as docked to the bottom.
- **A fixed gap between card and row:** the stage's own bottom padding is `md:pb-16 lg:pb-24` (64 / 96 px). The photo
  and map fits read the stage's content box, so pictures shrink to keep it. Measured from card ink to the row's
  labels, the gap is at least 2× the largest gap inside the card. The row keeps its fixed place in the column, so it
  doesn't move on reveal or between cards (iOS parity, muscle memory).
- **Pictures use the room (`lg` only):** the photo cap goes from 240 to **280 px** (`--photo-max`). The neighbours line
  strip stays at 340. Map cards' maps don't scale (spec 061: the column's height is their limit; `--map-max` is gone); their name does (N11).
- **Action sheet centred on the content pane** at `lg` (`pane-center`: translate by half the sidebar), not on the
  window. This covers the report menu and the Cards menus.
- Unchanged: the bar, `--card-scale` 1.25, the text column (578 px), the rating row (four 96 px columns, 1–4 caps,
  "Show answer" with a Space cap), and every phone class (390 renders are byte-identical).

### 15.4 Measured after (`fcf16ce`, CSS px, card ink → row labels)
| Card | 1280×800 | 1440×900 | 1920×1080 | 390×844 |
|---|---|---|---|---|
| basic revealed (answer → row) | 168 → ~240 | 168 → 276 | 168 → ~276 | 315 (same) |
| front (question → "Show answer") | 220 → ~290 | 220 → 329 | 220 → ~329 | 362 (same) |
| person revealed | 42 → 138.5 | 42 → 138.5 | 42 → ~140 | 161 (same) |
| station map revealed | 46 → 142.5 | 46 → 142.5 | 46 → ~143 | — |
| lines map revealed | 22 → 118 | 22 → 118 | 22 → ~118 | 119 (same) |
| row → window bottom | 150 → 110 | 200 → 140 | 290 → 230 | — |

Map 292 → 315 px and photo 244 → 268 px tall at 1440×900. Every picture card clears 2× its largest inner gap (58 px).
The 390 renders are byte-identical to `3b4e480`.

### 15.5 Blind A/B (design-critic, 2026-12-10; key revealed after each verdict)
| Round | Proposal | Current | Proposal | Verdict |
|---|---|---|---|---|
| 1 | column up to 840 tall, 64 px pad, photo 320 / map 440 | 6.5 | 5 | lost: row read as docked to the bottom; text cards spread out |
| 2 | column 600–720, 64 px pad, photo 280 / map 380, sheet on the pane | 4 | 7 | won; asked for 2× the inner gap on pictures |
| 3 | round 2 + `lg:pb-24` (96 px) | 5 | **8** | won clearly; "good enough to show the owner" |

Declined after round 3: pulling text cards closer to the row (the critic found 276–329 px "loose"). The owner asked for
more separation, not less, and the row must not move between cards. Revisit only if the owner says text cards now feel
disconnected.

### 15.6 For QA
- `web/e2e/station-map.spec.ts` `expectCleanLayout`: the map is up to **380** px from `lg` (340 below). Line 119
  (`<= 340.5`) and line 153 (labels inside a 340 square) must use the viewport's cap (or the map's own width).
- Desktop screenshots in `desktop-screens.spec.ts`, `screens.spec.ts`, `station-map.spec.ts` and `person-lines.spec.ts`
  at 1280/1440 change (taller column, bigger pictures). 390 and phone screenshots must stay byte-identical.
- `study.spec.ts` "photo box after reveal" (line ~428) and "Forgot → Hard moves nothing" must still pass. The row
  doesn't move on reveal.
- Check the report menu and the Cards row/filter sheets at 1280/1440: centred on the content pane (x = 232 + pane/2).
- `person-lines.spec.ts` stage overflow at 1280×720: the column is 600 there, with 96 px of padding from `lg`. Check that
  a long person caption still fits without scrolling, or note it as expected scrolling.

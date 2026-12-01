# /connect v2: pick your app, one button, one line

Design note for the architect (owner: design-lead, 2026-11-30). Replaces the page structure of specs 033c/033d
(one long page of numbered steps). Every command, link, diff, note and privacy rule of 033d stays the source of
truth; this note changes **where** they sit and **what the reader has to do**.

The user, after testing the live page: "It should show the logo and their associated product, and clicking on
one should be a new page, not a scroll. And then it puts the thing in your clipboard. No one wants to read steps.
Just say what to do."

Mockups: real `site.css` plus this note's additions, rendered with `scripts/web-render.sh` at 390 and 1440,
light and dark (scratch renders, not committed; `design-review.py --mode web`: all PASS). Blind A/B against the
current page (design-critic, 2026-11-30): this design 8/10, the current page 4/10. The critic's fixes are folded in
below.

## Routes

| Route | Page |
|---|---|
| `/connect` | Home: the grid of apps |
| `/connect/<slug>` | One app. Slugs = 033d's: `claude`, `chatgpt`, `vibe`, `claude-code`, `codex`, `pi`, `vibe-cli`, `vscode`, `cursor` |

- Old anchors (`/connect#codex`) land on the home grid, where the app is one tap away. No redirect script.
- The app's "Open on Your Mac" and Handoff URL stays exactly `<base>/connect` (033d AC 15).
- Same headers, CSP, `Cache-Control` and `copy.js` on all ten pages. No query, ever (fragments only).
- Unknown slug: 404 (the site's normal one).

## Home (`/connect`)

Top to bottom: brand bar · `h1` "Connect an AI agent" · lead "Let your AI read and add cards in your deck. Pick
your app." · group label "Chat apps" · 3 tiles · group label "Coding agents and editors" · 6 tiles (two rows of
three) · privacy note (one line, below) · footer.

- **Tiles**: an `<a class="tile" href="/connect/<slug>">` holding the app's official mark and its product name.
  `--surface` fill, 1 px `--hairline` ring, radius 16, no shadow. Coding tiles add a 13 px `--ink-secondary`
  caption under the name, "Terminal" or "Editor": Claude and Claude Code (and ChatGPT/Codex, Vibe/Vibe CLI) share
  a mark, and the caption tells them apart at a glance. Three per row at every width (`repeat(3, 1fr)`,
  gap 12). Phone: mark 44 px, name 15 px weight 500, min height 112. ≥ 481 px: mark 56 px, name 17 px, min height
  140. Hover: the ring becomes `--ink-secondary`. Focus: 2 px ink outline, offset 3.
- The mark has `alt=""` (the name is the link's text, so VoiceOver reads "Claude, link").
- Group labels: 13 px `--ink-secondary`, regular weight, `h2` for structure, 40 px above, 8 px to the tiles. Two
  groups, not three: "Coding agents and editors" keeps both rows of three full (Claude Code, Codex, Pi / Vibe CLI,
  VS Code, Cursor), and the reader doesn't care whether VS Code is an "editor".
- No numbers, no steps, no URL on the home.

## App page (`/connect/<slug>`)

Top to bottom:

1. Brand bar, then `‹ All apps` (`href="/connect"`, 15 px ink, the `‹` at 1.5em `aria-hidden`, 44 px tall).
2. **Header**: the mark at 64 px on the left; on the right the product name (`h1`, 28 px title, weight 700) and
   one 15 px `--ink-secondary` line under it that fits one line at 390 (e.g. "Web, desktop and iPhone",
   "OpenAI · terminal and IDE").
3. **The primary action**, 40 px below: a full-width button (the column, at every width), 52 px tall, radius 14, `--ink` fill,
   `--background` text, 17 px weight 600. The only filled control on the site. No icon, no pink, no blue.
4. **The next line**, 16 px below: one sentence, 17 px weight 600, ink, `text-wrap: balance`. It is the whole
   instruction: imperative, no "Step", no number, ≤ 60 characters, says "the URL", never "it". It sits **after**
   the button because it is what you do after clicking (the critic suggested above; reading order = doing order).
5. What the button put on the clipboard, visible (pastejacking transparency): label "Connector URL" (13 px
   secondary) + the code block, with the small **Copy** button inside it (copies, opens nothing; "Copy only"
   read as a warning). For CLIs the command
   block, no button inside (the primary is the copy).
6. Small disclosures (15 px `--ink-secondary` summary, the system marker in `--ink-secondary` at 0.8em, 44 px
   row; their text 15 px secondary): **What it changes** (CLIs and
   editors; the 033d diff + note, unchanged), **No browser on that computer?** (CLIs; 033d's token text).
7. The 033d note, if any, as one 15 px secondary paragraph.
8. Privacy note (below), footer.

### The primary action per kind

| Kind | Apps | Element | Label | On click | Next line |
|---|---|---|---|---|---|
| Chat app, direct add | Claude | `<a href="https://claude.ai/customize/connectors?modal=add-custom-connector&connectorName=La%20Carte&connectorUrl=<pct url>" target="_blank">` (documented install link; `claude://` drops the parameters, so https on every device) | "Add to Claude" | opens Claude's Add custom connector dialog, name and URL prefilled; copies nothing | "Press Add in Claude, then Connect and sign in." |
| Chat app, paste | ChatGPT, Vibe | `<a data-copy="<slug>-url" href="<app link>">` | "Copy URL and open <App>" | copies the URL, then the link opens the app (no `preventDefault`) | ChatGPT: "Click Add custom MCP server, paste the URL and press Create." · Vibe: "Paste the URL in New connector › Add custom connector › Server URL." (labels from the Vibe 1.3.0 bundle) |
| CLI | Claude Code, Codex, Pi, Vibe CLI | `<button data-copy="<slug>-command" hidden>` | "Copy command" → "Copied" 2 s | copies the command | "Paste in Terminal and press Return." |
| Editor (direct add) | VS Code, Cursor | `<a href="<033d link>">` | "Add to VS Code" / "Add to Cursor" | opens the editor's install dialog | "Click Install in VS Code, then sign in." / "Click Install in Cursor, then sign in." |

- *Superseded by "Phone and computer setups" below (the setup picks the link, no more per-pointer swaps).*
  **Which link on which device, without script**: two anchors, one shown per CSS media query. A pointer device
  (`hover: hover`) gets the app link (`lechat://app/connections`); a phone (`hover: none and pointer: coarse`)
  gets the https link (`https://chat.mistral.ai/chat/`). Mac only: one 15 px secondary line under the next line,
  "No Vibe app? Open it in the browser" (https, `target="_blank"`). Claude and ChatGPT are https everywhere.
- A direct-add page keeps the URL block, labelled "Or paste the connector URL yourself", with its Copy button.
- Editors on a phone: the button stays (it can't do anything useful there) → show instead one secondary line
  "Open this page on your Mac." and hide the button under `hover: none and pointer: coarse`.
- **Without JavaScript or clipboard access**: CLI buttons stay `hidden` and the command block (select-all) is the
  fallback; the chat-app link still opens the app, but its label would lie, so the label's "Copy URL and " part is
  a `<span class="if-copy">` shown only when `copy.js` has set `html.can-copy`. Without it the label reads "Open
  Claude" and the URL block with its select-all is right there.
- Chat-app next lines name the button the app shows **where the link lands**. They depend on the parallel deep-link
  research; the architect fixes them in the source-of-truth table, design-lead checks the wording.

### copy.js (grows a little, still ≤ 1.5 KB, still the 033d deny-list)

```js
// for every [data-copy]: show it; on click write the target's textContent.
// a <button>: "Copied" for 2 s.  an <a>: the default action (open the link) is not prevented.
```
- No `href`, `location`, `open(` or `http` in the script: the anchor navigates by itself, the script never
  navigates. The deny-list holds unchanged.
- `writeText` is called synchronously inside the click handler (user activation), before the browser leaves for
  the app. **QA must verify** in Safari and Chrome on the Mac that the clipboard holds the URL after the app opens
  (open question 2). If a browser drops it, the fallback is: `preventDefault`, `await writeText`, then
  `el.click()` once more with a guard flag. Still no `location`.

### Copy (the fallback)

The existing 033c `Copy` button inside the URL block. Above 480 px a 104 px right gutter; at phone width its own
row at the block's bottom-right (033c rule: a 72–88 px gutter breaks the URL mid-word at 390).

## Phone and computer setups (2026-11-30, after 033e)

The user: "Do we have a different setup when we detect the page is opened on phone vs PC? Because the apps
aren't the same. With a button like: you are following setup for phone, open on laptop for laptop setup."

Every /connect page holds **two setups**, a phone one and a computer one. The page picks one by CSS, the page shows
which one you see (a Phone | Computer segmented control), and one tap switches. No script, no User-Agent, no query.

### What a phone can actually do (facts, 2026-11-30)

| App | Add the connector on a phone? | Phone setup |
|---|---|---|
| Claude | **Probably, in the app (beta).** Anthropic: "Installing connectors on mobile is currently in beta—Claude Desktop and web remain the primary path for custom connectors" (support.claude.com 11176164); the custom-connector article documents web steps only. The Claude iOS app (`com.anthropic.claude`) claims exactly our link as a universal link: claude.ai's AASA lists `/customize/connectors` with `?modal=add-custom-connector`. So "Add to Claude" on an iPhone with Claude installed opens the app's add dialog; without the app, Safari's web dialog. Added once, it works in the app ("available … the next time you log in … on Claude for iOS or Android"). | Same "Add to Claude" link. Under it: "Opens the Claude app if you have it. Fields empty? Add it in the browser", the second link = the same URL + `#no_universal_links` (excluded in claude.ai's AASA, so it stays in Safari). |
| ChatGPT | **No, web only.** help.openai.com 12584461: "Can I connect custom MCP servers on mobile? No - web only." `chatgpt.com/plugins` **is** a universal link (ChatGPT's AASA), so today's link opens the iPhone app, which can't add one. | "Copy URL and open ChatGPT" → `https://chatgpt.com/plugins#no_universal_links` (excluded in ChatGPT's AASA: stays in Safari). Line: "ChatGPT adds MCP servers on the web only, so this opens your browser." |
| Vibe (Mistral) | **Undocumented in the app.** Docs describe web steps only ("Open the Connectors page from the sidebar", docs.mistral.ai/vibe/work/web/connectors/mcp-connectors). `chat.mistral.ai/chat/*` is a universal link (opens the Vibe app, where adding is undocumented). Account connectors then work in the app (research `vibe.md`, inferred). | "Copy URL and open Vibe" → `https://chat.mistral.ai/connections` (not claimed by the app: stays in Safari; **QA verifies it lands on Connectors**, else `https://chat.mistral.ai/`). Line: "Opens in your browser. Once added, it works in the Vibe app too." |
| Claude Code, Codex, OpenCode, Pi, Vibe CLI, T3 Code, VS Code, Cursor | No: they run on a computer. | Not listed one by one. Home: one line naming them (below). Their own pages: "Runs on your computer. Set it up there." + "Send this page to your computer". |

Mistral's AASA has no `no_universal_links` exclusion, hence a path it doesn't claim. These AASA facts were read
from the live files on 2026-11-30; they can change, so `test_site.py` pins only our links, and QA checks the
three chat links on the iPhone once.

### Choosing the setup

- **CSS, not User-Agent.** Phone = `(hover: none) and (pointer: coarse) and ((max-width: 500px) or (max-height:
  500px))`. The size clause keeps every iPad (shortest side ≥ 744) on the computer setup, as asked, and catches a phone
  in landscape (height ≤ 440). UA sniffing was rejected: iPadOS sends a Mac UA, Chrome's UA reduction blurs the rest,
  and a UA-varied page needs `Vary: User-Agent` on a `max-age=300` page. CSS also lets the renders show both setups.
- **The switch is a fragment, `#phone` / `#computer`**, read by `:target` (`body:has(#phone:target)` beats the media
  query). Two empty `<span class="setup-target" id="phone|computer">` sit at the very top of `.page`
  (`position: absolute; top: 0`), so following the switch scrolls to the top, not to a section. No JS, no reload,
  Back undoes it, nothing reaches the server (fragments are never sent: the 033d privacy rule holds).
- Both setups are in the HTML; the hidden one is `display: none` (out of the accessibility tree too).
- **The choice follows you**: tiles in the phone setup link to `/connect/<slug>#phone`, in the computer setup to
  `#computer`; each setup's `‹ All apps` goes back to `/connect#phone` / `#computer`. A fresh visit (no fragment) is
  detected again.
- Browsers without `:has()` (Safari < 15.4) get the media query only; the switch does nothing there. Accepted.
- The app's "Open on Your Mac" and Handoff URL stays `<base>/connect` (no fragment): on the Mac it lands on the
  computer setup by itself.

### The switch: a segmented control (every page, both setups)

`<nav class="seg" aria-label="Setup">` with two anchors, **Phone** (`href="#phone"`) and **Computer**
(`href="#computer"`); the current one has `aria-current="true"`. Each setup holds its own copy with its own segment
selected, so the selection needs no script. iOS segmented-control look: track `--hairline` fill, radius 9,
padding 2; segments min 84 × 32, radius 7, 13 px weight 500; the selected one `--surface` with a 1 px soft shadow
(dark: `color-mix(--ink 24%, --surface)`, no shadow), weight 600. Each segment's hit area is extended to 44 px
(`::after`, inset -6px 0). Place: one place on every page, left-aligned, 24 px under the title block (home: the lead; app pages: the
header), then 24 px to the button. (Round 2 put it top-right on the `‹ All apps` row: it moved around between pages
and crowded that row at 390.)
Why a segmented control and not a sentence bar: the first prototype had a bordered bar "Showing the phone setup ·
Laptop setup ›"; the critic read it as a text field or a tile, and at 1280 it was the noisiest thing above the grid.
A segmented control is the native "which view am I in / switch it" control: it states the current setup (selected)
and the other one in one tap.
**One word for the computer: "Computer"** (desktops aren't laptops). "Mac" only where it is Mac-only.

### Phone setup

**Home:** h1, lead, switch, "Chat apps" + the same 3 tiles, then "Coding agents and editors" and, with no card:
1. one 17 px ink line, regular: "Claude Code, Codex, OpenCode, Pi, Vibe CLI, T3 Code, VS Code and Cursor run on your
   computer." (names from `connect_pages.py`, so a new tile appears here too; no mark strip: unlabelled marks read as
   decoration and T3 Code has none),
2. **"Send this page to your computer"**: full-width 52 px, **outlined** (1 px inset ink ring, ink text): on the
   home the tiles are the main path, so no filled control there,
3. one 15 px secondary line: "Or open `<base>/connect` on your computer." (the address in ink, a `<wbr>` after each
   `/` so it only breaks there; the no-JS path, and the share button's source text). A boxed field here read as a
   second handoff.

**App page, chat apps:** switch, header, then the primary (filled, as today), the phone next line, one secondary
line (table below), the URL block ("Connector URL" / "Or paste the connector URL yourself") with Copy, the note.
Next lines on a phone: ChatGPT "Tap Add custom MCP server, paste the URL, tap Create."; Vibe "Paste the URL in New
connector › Add custom connector." (the app's own labels; a no-break space before `›` so it never starts a line);
Claude "Press Add, then Connect and sign in." Notes on a phone: ChatGPT "On Business and Enterprise plans, an admin
may need to allow it. On Plus and Pro, ChatGPT can't add cards: use Claude or Vibe." (links to their `#phone` pages;
Codex is no answer on a phone); Vibe "On a Team plan, an admin may need to add it."; Claude its 033e note.

**App page, coding agents and editors:** switch, header, then "Runs on your computer. Set it up there." (the
next-line style, first: the why before the action; the h1 already names the app), the **filled** "Send this page
to your computer" (the page's one action), then the same "Or open `<base>/connect/<slug>` on your computer." line. No command, diff, token block or note on the phone: those wait on the computer. Privacy note: "… The button
only shares this page's address."

**"Send this page to your computer"** (`data-share="<id of the address span>"`, `hidden` until copy.js): with
`navigator.share` it opens the system share sheet (`{ url }`: AirDrop, Messages, Mail, Notes: the native way to
move a link to another device); without it, it copies the URL and reads "Link copied" for 2 s. The URL is the
page's own text (`<base>/connect[/<slug>]`, no fragment, so the computer detects its own setup), never `location`:
the copy.js deny-list holds (`<wbr>` adds no text). Without JS the button stays hidden and the line is the way. Handoff (Safari on
the Mac offers the page in the Dock) works by itself and isn't mentioned: it needs the same Apple Account, Safari
and Bluetooth, and the critic called it jargon.

### Computer setup

Today's 033e pages, unchanged, plus the switch on the `‹ All apps` row (home: under the lead). The per-pointer swaps inside a page (`on-touch`/`on-pointer`:
Vibe's app link vs https, editors' "Open this page on your Mac.") are gone: the setup decides now. Vibe keeps
"No Vibe app? Open it in the browser" (an iPad or a Mac without the app).

### For the engineer (api)

- `connect_pages.py`: per chat app, the phone fields: `phone_link` (ChatGPT, Vibe; Claude = its link),
  `phone_next`, `phone_line`; drop `next_touch` (becomes Vibe's `phone_next`).
- Templates: both setups in `connect.html` and `connect-app.html` (one template still), the two fragment targets,
  the switch, the home's coding block; privacy note per setup. `site.py` `tiles(group, setup)`.
- `copy.js`: `[data-share]` as above (≤ 1.5 KB, no `location`/`open(`/`http`).
- CSS: the setup rules, `.seg`, `.toprow`, `.primary.secondary` (outlined).
- Prototype that produced the renders: branch `scratch/connect-phone-proto` (not for merge: proto-quality
  `site.py`, no tests; it still says `#laptop` where this note says `#computer`).
- Tests: both setups present on every page; phone links carry `#no_universal_links` (Claude's fallback,
  ChatGPT); no query anywhere; the switch hrefs; each setup's tile/back fragments.

### Review record

Blind A/B with design-critic against the 033e build (3106bef), five full-page pairs (home 390 and 1280; ChatGPT,
Vibe, Claude Code at 390), letters shuffled per pair:
- Round 1 (bordered "Showing the phone setup · Laptop setup ›" bar): proposed **7.6**, current **5.4**; wins all five.
- Round 2 (segmented switch, "computer", copy fixes): proposed **8**, current **5**; wins all five
  (home-390 8/5, home-1280 8/7, ChatGPT 8/5, Vibe 7/6, Claude Code 8/4). Round-3 fixes (switch in one place,
  address as a plain line breaking at `/`, "your browser" not "Safari") were checked by design-review (60/60 PASS),
  not re-scored.
- Not fixed here, both versions: the T3 Code tile has no mark (owner decision 033e: names only; the critic calls it
  the one thing that looks broken); Copy sits on its own row under the URL at phone width (033c rule).

### For QA

- Renders: `--path '/connect#phone'` shows the phone setup in the WebKit renderer (its media is a Mac's); the
  automatic pick needs a phone: iPhone simulator Safari or the device (left for the user if it needs the device).
- On an iPhone, once: Claude link opens the app's prefilled dialog (with the app) and the web dialog (without, or
  the Safari link); ChatGPT link stays in Safari and the clipboard holds the URL; Vibe link lands on Connectors.
- Share sheet appears from "Send this page to your computer" in iPhone Safari; AirDrop to the Mac opens
  `/connect` on the computer setup.

## Logos

- Official files only, byte-for-byte, SHA-256 pinned in `test_site.py` (the Apple / Google rule in
  `docs/design-system.md`, "Third-party artwork"). Never redraw, recolour or re-export; CSS may scale (aspect
  kept). Served from `static/` like `apple-logo-*.svg` under `img-src 'self'`.
- Light and dark through `<picture><source media="(prefers-color-scheme: dark)">` only where the owner ships a dark
  variant. One file per scheme otherwise.
- Bare marks only, no app-icon squares (the Codex app icon's baked light square glared in dark and failed
  `capture edges`). Each mark sits in a 44 / 56 / 64 px box (`object-fit: contain`), then a per-file
  `transform: scale()` aims for equal optical weight, not equal boxes: open, thin marks get bigger, solid ones
  smaller. OpenAI Blossom 1.65, Pi 1.33, Mistral 1, Claude spark 0.9, T3 glyph 0.9, Cursor 0.84, VS Code 0.8, OpenCode
  0.72 (a solid block, still the heaviest; brightest in dark). Measured ink at 1280 (56 px slot, CSS px): Blossom 46×46, Pi 44×44, Claude 50×50, Mistral 49×35, VS Code
  45×45, Cursor 42×47, OpenCode 33×40, T3 50×31 (693 px² light, 592 dark; 0.8 gave 549 / 469, too light; 1.0
  would fill the slot's full width); coverage-weighted ink 660–1000 px² in light (was 555–1230). Scaling only,
  aspect kept; a new logo gets its scale from the same measurement.
  The slot clips (`.mark { overflow: clip }`): a scaled file's transparent box never leaves the slot (it hit the
  20 px page margin at 320/390 and failed `overflow`), while its ink must stay inside the slot (check: renders
  pixel-identical with and without the clip; a new scale that crops ink is too big).
- Tile content is top-aligned (16 px top padding, 24 px from 481 px wide), so the marks of a row stay on one line
  when a name wraps ("Claude Code" at 320). A names-only tile keeps an empty mark slot, so its name sits on the row's
  name line (T3 Code until spec 033f wires its glyph).
- **One derived mark, T3 Code** (user decision 2026-11-30: "cut the logo inside the rounded thing and use a
  background"): its only official mark is an app-icon square, so the glyph path is lifted verbatim from the official
  SVG, the rounded-square path dropped, the viewBox cropped to the glyph; the tile surface is the background. The
  icon is a white glyph on black: `t3code-mark-black.svg` (#000) on light, `t3code-mark-white.svg` (#fff) on dark,
  a `<picture>` pair like the Blossom. Source and approval are in each file's XML comment. No other path changed.
- Per-app sourcing: see the table below.

| Tile | File (as published) | SHA-256 | Source | Status, rules |
|---|---|---|---|---|
| Claude | `Claude Spark - Clay.svg` | `6d53db4be375e899c937c26cf16684a80d6e869b1928d72b37748bef2560e219` | anthropic.com/press-kit (zip › Claude logos › 3 Claude Spark) | Official kit. No colour/proportion change, clear space, no implied endorsement. **Anthropic's trademark guidelines require prior approval** (marketing@anthropic.com) |
| Claude Code | same spark | same | same | The kit's Claude Code logo is a ~7:1 wordmark lockup (spark + "Claude Code"), no square mark; the spark is its symbol. Same approval question |
| ChatGPT | `OAI_OpenAI-Blossom_Black.svg` / `_White.svg` (dark) | `75c1e9ff…8fae92a` / `01d15876…7ce87285` | cdn.openai.com/brand/openai-logos.zip (linked from openai.com/brand) | Official kit; no ChatGPT-only mark (chatgpt.com's favicon is the Blossom). Use as provided, lots of space, not more prominent than our brand. **Co-branding needs approval** (partnercomms@openai.com) |
| Codex | same Blossom files | same | same | No Codex mark in the kit. An owner-hosted Codex app-icon PNG exists on openai.com/codex (not in the kit, baked backdrop): rejected |
| Vibe | `Mistral-Icon-Gradient-RGB.svg` | `5aa0534fb52009c3ef9321544cd14d4b84ba34d4ee041abb3bdde9c3f2e765ca` | mistral.ai/brand (Mistral_Logos_2026.zip) | Official kit; no Vibe-specific mark. Clear space = symbol height, min 20 px, gradient default, no recolour. Nothing on third-party use |
| Vibe CLI | same | same | same | No own mark found |
| Pi | `logo-auto.svg` | `abd66e7868b2d24f0f0895f9237ee8a6dcb22337583b0dc54aeb595acecb4d6b` | pi.dev ("Download SVG") | Owner-published, no guidelines; repo MIT (code, not trademark) |
| VS Code | `vscode.svg` | `74ad401c6487a0dc5af1f6b2935556ab2d3553ae45effc7e1697b4d117d046b6` | code.visualstudio.com/brand (icons zip) | Official kit. 25% clear space, no added background/text. **Forbids using the icon "to promote your own product"**; documentation is allowed. Attribution line: "Visual Studio Code, VS Code, and the Visual Studio Code icon are trademarks of Microsoft Corporation." |
| Cursor | `CUBE_2D_LIGHT.svg` / `CUBE_2D_DARK.svg` (dark) | `c483c02f78eb2619778fdd959e72a9adfac4844854472cd2653d4cbfd60e4d71` / `cd0e3e5d8991a4cdd4577f8896cd063105207665165c73e25a1ff918dd367eb7` | cursor.com/brand (brand-assets zip) | Official kit. Naming rules only ("Cursor") |
| T3 Code | `t3code-mark-black.svg` / `t3code-mark-white.svg` (dark), **derived** | `48a72a56b8577e7d86c1e527d14029a4de3e2ed0edf0b6546335111b6847fd44` / `359eccf96e76a0bcd8985584b38c0cafd96de71bd5312d30507ac93e8d054071` | github.com/pingdotgg/t3code `assets/prod/logo.svg` (SHA-256 `fbceddbceeb75136fb8e2c702cf0fe459d153b629abbda6262a63d7c4c65e673`, same at 7380d2a and 163c174) | Glyph path verbatim, background square removed, viewBox cropped, fill #000 / #fff (the icon's own two colours); the user approved the crop (2026-11-30). No published brand guidelines. Scale 0.9 |

Full hashes and download URLs: pin them in `test_site.py` like `test_apple_web.py` does.

## Privacy note (all ten pages, one 13 px secondary line above the footer)

- Home: "No forms, no cookies. We count page views anonymously." (spec 036)
- Paste chat app: "… The button copies and opens <App>, nothing else."
- Direct add (Claude, editors): "… The button only opens <App>."
- CLI: "… The button only copies: nothing runs until you paste."
- The source-code link (`LA_CARTE_SOURCE_URL`) stays on every page, after the note.

## What stays from 033c/033d

Commands, links, diffs, diff notes, notes, token texts, the no-input rule, the text-only copy targets with `.tok`
spans, the headers and CSP, the off-site link allow-list (now per page: each app page links only to its own
app), the single same-origin script, no third-party subresource, `Copy` → "Copied" 2 s.

Dropped: the in-page index (`nav.toc`), the numbered `ol` steps, the per-app `open '…'` command for Claude and
Vibe (the button does it; keep it only if a test needs it), the "Connector URL" section at the top of the old page.

## Open questions (for the architect)

1. **Closed 2026-11-30: option (b).** The user: "Ship logos now with a trademark line". Logos on every tile
   except T3 Code (app-icon square only); footer line `TRADEMARKS` in `site.py`, with Microsoft's VS Code
   attribution (spec 033e decision 6). Original question: **Trademark permission (owner's call).** Anthropic asks for prior approval, OpenAI for co-branding
   approval, and Microsoft forbids the VS Code icon "to promote your own product" (a how-to page is arguably
   documentation). Options: (a) ask Anthropic, OpenAI and Microsoft by email and ship logos once they say yes;
   (b) ship now with the logos as nominative "connect to X" use, plus a one-line trademark attribution in the
   footer of /connect pages; (c) ship the same grid with names only (tiles keep their size, the mark slot
   collapses) and add logos per owner as permissions arrive. Design works with all three; (c) is the safe default.
2. **Clipboard + navigation in one click.** `writeText` in the click handler, then the link opens a native app.
   QA must verify the clipboard holds the URL after `claude://` and `lechat://` open the app, in Safari and Chrome
   on the Mac (and the https universal links on the iPhone). Fallback recipe above.
3. **Direct-add links** (research `connect-research/direct-add.md`, 2026-11-30): Claude (https, documented),
   VS Code, Cursor, LM Studio (`lmstudio://add_mcp?…`) and Goose (`goose://extension?…`) add the connector from a
   link; Vibe and ChatGPT don't. LM Studio and Goose (backlog #79) would be two more "Add to <App>" editor-style
   tiles; their logos need sourcing like the others. The user should confirm the Claude dialog opens prefilled.
4. **The next lines name buttons.** Vibe's come from its app bundle; ChatGPT's "Add custom MCP server" and
   Claude's "Add" / "Connect" still need a look by the user or QA.
5. **The app's Connect an AI App screen** keeps its 033d guides; only the web changes. If the user wants the same
   simplification in the app, that's a separate spec.
6. **Routes**: `/connect/<slug>` as nine `PAGES` entries generated from one template (site.py), or nine files?
   Design wants one template so every page is identical in structure.

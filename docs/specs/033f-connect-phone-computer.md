# 033f — /connect phone and computer setups

Status: ready
Owners: design-lead (T3 Code mark, in progress) → api-engineer (web) → code-reviewer → qa-validator → the user
(iPhone checks). No iOS change.
Amends: [033e](033e-connect-v2.md) (and through it 033d). Where they disagree, 033f wins. 033d's "Source of truth"
table, as extended by 033e, stays the source of truth for every command, link, diff and note; this spec adds the
phone texts, the phone links and the "Using another tool?" section to it.
Design: [`docs/design/connect.md`](../design/connect.md), section "Phone and computer setups" (design-lead, 181e227;
blind A/B round 2: proposed 8, current 5, wins all five pairs). Where the note disagrees with itself, the switch
sits **under the title block on every page** (round 3), not on the `‹ All apps` row.
Prototype (reference only, not for merge): branch `scratch/connect-phone-proto`. It says `#laptop` where this spec
says `#computer`, reuses ids across setups (not allowed here, decision 7) and has no tests.
Design reference: the 033e renders of `/connect` (home 390/1280, ChatGPT, Vibe, Claude Code at 390); iOS segmented
control (Settings-style) for the switch.

## Goal
The user: "Do we have a different setup when we detect the page is opened on phone vs PC? Because the apps aren't
the same. With a button like: you are following setup for phone, open on laptop for laptop setup."

Every `/connect*` page holds two setups, **Phone** and **Computer**. CSS picks one; a Phone | Computer segmented
control shows which one you see and switches with one tap. The phone setup only offers what a phone can do (the
three chat apps, with links that land where adding a connector works) and sends everything else to the computer.
The home also gets a short **"Using another tool?"** section for any other MCP client (user request, 2026-11-30).

## User stories
- On my iPhone I open `/connect`. I see "Phone" selected, the three chat apps, one line saying the coding tools run
  on my computer, and "Send this page to your computer". I tap it and AirDrop the page to my Mac.
- On my iPhone I tap ChatGPT, then "Copy URL and open ChatGPT": Safari opens chatgpt.com (not the ChatGPT app,
  which can't add MCP servers) with the URL on my clipboard.
- On my iPhone I tap Claude, then "Add to Claude": the Claude app opens its add dialog, prefilled.
- On my iPhone I tap Codex: "Runs on your computer. Set it up there." and the send button. No command.
- On my Mac I see the 033e pages with "Computer" selected. I tap "Phone" to see what my phone would show.
- I use an MCP client that has no tile. At the bottom of `/connect` I copy the URL (or a config snippet) and read
  how to sign in.

## Decisions
1. **Detection is CSS only.** Phone setup = the media query
   `(hover: none) and (pointer: coarse) and ((max-width: 500px) or (max-height: 500px))`; everything else (Mac, PC,
   every iPad) gets the computer setup. No User-Agent sniffing, no `Vary`, no query string, no script decides.
2. **The switch is a fragment.** Two empty `<span class="setup-target" id="phone">` / `id="computer"` sit first
   inside `.page` (`position: absolute; top: 0`, so following them scrolls to the top). `body:has(#phone:target)`
   shows the phone setup and `body:has(#computer:target)` the computer one, overriding the media query. The hidden
   setup is `display: none`. Fragments never reach the server (033d privacy rule holds). Without `:has()`
   (Safari < 15.4) only the media query works: accepted.
3. **The segmented control.** In each setup: `<nav class="seg" id="seg-in-<setup>" aria-label="Setup">` with two
   anchors, `Phone` (`href="#phone"`) and `Computer` (`href="#computer"`); the anchor of the setup it sits in has
   `aria-current="true"`. One place on every page: left-aligned, 24 px under the title block (home: under the lead;
   app pages: under the header), 24 px above the first action. Look: design note "The switch".
4. **The choice carries through links.** Phone setup: tiles link to `/connect/<slug>#phone`, `‹ All apps` to
   `/connect#phone`. Computer setup: `#computer` likewise. In-text links between app pages (ChatGPT's note, Vibe
   CLI's note, T3 Code's lines) carry their setup's fragment too. A visit with no fragment is detected again. The
   app's "Open on Your Mac" / Handoff URL stays `<base>/connect` (no fragment).
5. **Computer setup = the 033e pages**, plus the switch. The per-pointer swaps are removed: no `.on-touch` /
   `.on-pointer` class, rule or element remains. So: Vibe has one primary (`vibe-app-link`, `lechat://app/connections`),
   `vibe-web-link` and `vibe-next-touch` are gone, `vibe-browser-line` shows always (iPad / Mac without the app);
   `vscode-mac-only` and `cursor-mac-only` are gone and the editors' `<slug>-next` shows always.
6. **Phone setup** (texts in "Source of truth" below):
   - **Home**: switch, "Chat apps" + the 3 chat tiles, "Coding agents and editors" + one ink line naming the 8
     coding tiles (built from `CONNECT_PAGES`, so a new tile appears here too), the **outlined** "Send this page to
     your computer" button, and the "Or open `<base>/connect` on your computer." line. Then "Using another tool?" as
     a closed `<details>`.
   - **Chat app pages**: switch, header, the filled primary, the phone next line, one phone line, the URL block with
     Copy, the phone note.
     - Claude: the same Claude add link as the computer (a universal link the Claude iOS app claims: opens its add
       dialog, else Safari's). The phone line links the same URL + `#no_universal_links` (stays in the browser).
     - ChatGPT: `https://chatgpt.com/plugins#no_universal_links` (stays in Safari: the ChatGPT app can't add MCP
       servers), copy-then-open like the computer.
     - Vibe: `https://chat.mistral.ai/connections` (not claimed by the Vibe app: stays in the browser),
       copy-then-open. If QA finds it doesn't land on Connectors, use `https://chat.mistral.ai/` and say so.
   - **Coding agent and editor pages** (8): switch, header, the line "Runs on your computer. Set it up there.", the
     **filled** "Send this page to your computer", the "Or open `<base>/connect/<slug>` on your computer." line. No
     command, diff, token block, note or other line.
7. **Ids are unique per page.** The computer setup keeps every 033e id unchanged (033e tests keep passing on it).
   Every id inside the phone setup ends in `-phone` (list under "Accessibility identifiers"). `data-copy` and
   `data-share` always point at an id in the same setup.
8. **"Send this page to your computer"** = `<button type="button" class="primary" data-share="<address id>" hidden>`
   (home: `class="primary secondary"`, outlined). `copy.js` unhides it when `navigator.share` or
   `navigator.clipboard` exists. Click: with `navigator.share`, `navigator.share({ url })`, rejection swallowed;
   else `navigator.clipboard.writeText(url)` and the label reads "Link copied" for 2 s, then its own text again.
   `url` = the `textContent` of the address span (`<base>/connect` or `<base>/connect/<slug>`, no fragment, so the
   computer detects its own setup). The address span is built by `site.py`: every part `html.escape`d, a `<wbr>`
   after each `/` (adds no text). The script never reads `location` or `href`: the deny-list holds.
9. **"Using another tool?"** (home only, both setups; no new page). Computer: a section with `h2` "Using another
   tool?" after the coding tiles. Phone: a closed `<details id="other-phone">` with that summary, after the send
   block (manual config happens on a computer). Content, top to bottom: one guidance line; label "Connector URL" +
   `other-url` with Copy; label "Or in a config file" + `other-config` (JSON) with Copy; then a `<details
   id="other-token">` "No browser sign-in in your tool?" with the token line, `other-token-config` with Copy, and one
   secondary line on the variable syntax. Token: "Settings › Access Tokens" in the app (030d's screen; the web
   can't link into the app, so it is named, not linked). A `/connect/other` page was considered and rejected: one
   short section is enough, and the home stays the only place listing "what else".
   - The config snippets are **config text, not commands**: they are the one exception to 033e AC 8's "no newline"
     rule. Every other pastejacking rule holds (text-only target, no `cat >>`, `<<`, `curl`, `| sh`, no token).
   - Why two snippets: an `Authorization` header with an unset `LA_CARTE_TOKEN` sends `Bearer ` and stops the
     OAuth path in some clients, so the header is only in the token variant.
10. **T3 Code gets a mark** (the user's decision, 2026-11-30): the mark cut out of T3 Code's app icon
    (pingdotgg/t3code `assets/prod/logo.svg`), files `t3code-mark*.svg` under `site/media/logos/` from design-lead.
    It is the one third-party file that is not the owner's bytes (the square backdrop removed, nothing else
    changed); its SHA-256 (our file) and the source commit are pinned in `test_site.py` like the others, and it
    passes 033e AC 20's logo safety scan. Its scale comes from design-lead's measurement (design note "Logos"). The
    `TRADEMARKS` line already names T3 Code and says La Carte isn't affiliated (T3's `TRADEMARK.md` forbids implying
    endorsement). 033e's Logo files row and decision 6 are updated in this change; `docs/design-system.md`
    "Third-party artwork" records the exception.
11. **Raw placeholders.** 033e's list of five grows to exactly eight: plus `tiles_chat_phone` (`connect.html`),
    `page_link_wbr` (both templates; built by `site.py`, every part escaped) and `phone_note` (`connect-app.html`,
    `connect_pages.py` constants only). Everything else in the new parts (the coding names line, the snippets, the
    phone texts) uses escaped `{{…}}`. No nested if-blocks (033e decision 2 holds).
12. **No REST, MCP, OAuth or iOS change.**

## Source of truth (additions to 033e's)
`<url>` = the connector URL (tests: `https://la-carte.example/mcp`); `<base>` = the public base URL (tests:
`https://la-carte.example`). `›` in Vibe's next line is preceded by a no-break space (U+00A0).

### Phone links (allow-list per page, added to 033e's)
| Page | Link | Attributes |
|---|---|---|
| `claude` | the Claude add link (primary) and the Claude add link + `#no_universal_links` (phone line) | `target="_blank" rel="noopener noreferrer"` |
| `chatgpt` | `https://chatgpt.com/plugins#no_universal_links` | same |
| `vibe` | `https://chat.mistral.ai/connections` | same |

033e's `vibe` entry `https://chat.mistral.ai/chat/` stays (computer browser line). Coding and editor pages and the
home gain no off-site link.

### Phone texts, chat apps
| slug | Primary (id, label) | Next (`<slug>-next-phone`) | Line (`<slug>-line-phone`) | Note (`<slug>-note-phone`) |
|---|---|---|---|---|
| `claude` | `claude-add-link-phone`, "Add to Claude" (copies nothing) | "Press Add, then Connect and sign in." | "Opens the Claude app if you have it. Fields empty? <a id="claude-browser-link-phone">Add it in the browser</a>" | 033e's Claude note, unchanged |
| `chatgpt` | `chatgpt-link-phone`, `data-copy="chatgpt-url-phone"`, if-copy/no-copy label as 033e | "Tap Add custom MCP server, paste the URL, tap Create." | "ChatGPT adds MCP servers on the web only, so this opens your browser." | "On Business and Enterprise plans, an admin may need to allow it. On Plus and Pro, ChatGPT can't add cards: use <a href="/connect/claude#phone">Claude</a> or <a href="/connect/vibe#phone">Vibe</a>." **(re-check, see below)** |
| `vibe` | `vibe-link-phone`, `data-copy="vibe-url-phone"`, if-copy/no-copy label | "Paste the URL in New connector › Add custom connector." | "Opens in your browser. Once added, it works in the Vibe app too." | "On a Team plan, an admin may need to add it." |

URL block on the phone: Claude "Or paste the connector URL yourself", ChatGPT/Vibe "Connector URL"; `<slug>-url-phone`
with its Copy button (`data-copy="<slug>-url-phone"`, `hidden`).

**Before shipping**: the "On Plus and Pro, ChatGPT can't add cards" claim (also in 033d's computer note) must be
re-checked against help.openai.com on the day of merge (developer mode / custom connectors availability per plan).
If it changed, the architect updates both notes; QA records the check (AC 17).

### Phone texts, coding agents, editors, home
- App page line (`<slug>-remote-phone`): "Runs on your computer. Set it up there."
- Button (`<slug>-send-phone`, home `send-phone`): "Send this page to your computer"; no-share fallback label "Link
  copied".
- Address line (`<slug>-address-line-phone`, home `address-line-phone`): "Or open <span id="<slug>-address-phone">
  `<base>/connect/<slug>`</span> on your computer." (home: `address-phone`, `<base>/connect`).
- Home coding line (`coding-names-phone`): "Claude Code, Codex, OpenCode, Pi, Vibe CLI, T3 Code, VS Code and Cursor
  run on your computer." (names in `CONNECT_PAGES` order, ", " and a final " and ").

### Privacy notes per setup
Computer setup: 033e's, unchanged (`privacy-note`). Phone setup (`privacy-note-phone`), all starting "This page sends
nothing back: no forms, no analytics, no cookies.":
- home: + " The Send button only shares this page's address."
- `claude`: + " The button only opens Claude."
- `chatgpt`, `vibe`: + " The button copies and opens <App>, nothing else."
- coding agents and editors: + " The button only shares this page's address."
The source-code sentence follows each note as in 033e.

### Using another tool? (home, both setups)
| Element (computer id / phone id) | Content |
|---|---|
| `h2` (computer) / `summary` of `other-phone` | "Using another tool?" |
| `other-next` / `other-next-phone` | "Add the URL as a remote MCP server. If your tool offers OAuth or sign-in with your browser, choose it." |
| label + `other-url` / `other-url-phone` (Copy) | "Connector URL", `<url>` |
| label + `other-config` / `other-config-phone` (Copy) | "Or in a config file", the JSON below |
| `details#other-token` / `other-token-phone`, summary | "No browser sign-in in your tool?" |
| its first line | "Create a token in the La Carte app: Settings › Access Tokens. Put it in LA_CARTE_TOKEN on your computer and send it as a Bearer header. This page never shows a token." |
| `other-token-config` / `other-token-config-phone` (Copy) | the token JSON below |
| `other-token-meta` / `other-token-meta-phone` | "${LA_CARTE_TOKEN} is how many tools read an environment variable; check how yours does." |

`other-config` (2-space indent, no trailing newline):
```json
{
  "mcpServers": {
    "la-carte": {
      "url": "<url>"
    }
  }
}
```
`other-token-config`:
```json
{
  "mcpServers": {
    "la-carte": {
      "url": "<url>",
      "headers": {
        "Authorization": "Bearer ${LA_CARTE_TOKEN}"
      }
    }
  }
}
```
Both live as constants in `connect_pages.py` (`OTHER_CONFIG`, `OTHER_TOKEN_CONFIG`) with `<url>` substituted once,
and are filled escaped; the URL inside is a `<span class="tok">` like every other copy target.

## Acceptance criteria
pytest: `LA_CARTE_PUBLIC_URL=https://la-carte.example`. "Setup X" = the element `.setup-X` of a page. 033e's ACs
stand except: AC 1's tile hrefs (now with `#computer`, AC 4 here), AC 5's Vibe clause (one primary), AC 6's
`vibe-next-touch` (gone), AC 11 (replaced by AC 2 here), AC 12's T3 Code clause (AC 13 here), AC 14's raw list
(AC 12 here). 033e's per-page assertions run on the computer setup.

| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | Every `/connect*` page (home + 11) holds `span.setup-target#phone` and `span.setup-target#computer` as the first children of `.page`, exactly one `.setup-phone` and one `.setup-computer` region (privacy notes aside, they are per setup), and no id appears twice | pytest |
| 2 | `site.css` holds the phone media query of decision 1 verbatim, rules with `body:has(#phone:target)` and `body:has(#computer:target)`, and no `on-touch`/`on-pointer`; no template or page holds `on-touch`/`on-pointer` | pytest |
| 3 | Each setup holds `nav.seg#seg-in-<setup>[aria-label="Setup"]` with exactly two anchors, "Phone" `href="#phone"` and "Computer" `href="#computer"`; only the anchor of its own setup has `aria-current="true"` | pytest |
| 4 | Fragments: phone home tiles (`tile-<slug>-phone`, 3, chat only) link to `/connect/<slug>#phone`; computer tiles (`tile-<slug>`, 11) to `/connect/<slug>#computer`; `back-phone` → `/connect#phone`, `back` → `/connect#computer`; every in-text link to another `/connect/<slug>` in a setup ends in that setup's fragment. No `/connect` link on any page holds `?` | pytest |
| 5 | Phone home: the 3 chat tiles, `coding-names-phone` equal to the text above, `send-phone` (`button.primary.secondary[data-share="address-phone"][hidden]`), `address-phone` text `https://la-carte.example/connect`, and no tile for a coding app in the phone setup | pytest |
| 6 | Phone chat pages: exactly one `.primary` in the phone setup; its id, label, `href`, `target`/`rel` and `data-copy` are the "Phone texts" table's; `claude-add-link-phone` `href` equals the Claude add link exactly and `claude-browser-link-phone` equals it + `#no_universal_links`; `chatgpt-link-phone` = `https://chatgpt.com/plugins#no_universal_links`; `vibe-link-phone` = `https://chat.mistral.ai/connections`. Next, line and note texts equal the table; next lines ≤ 60 characters; Vibe's has U+00A0 before `›` | pytest |
| 7 | Phone coding and editor pages (8): the phone setup holds `<slug>-remote-phone`, `<slug>-send-phone` (`button.primary[data-share="<slug>-address-phone"][hidden]`), `<slug>-address-phone` with text `https://la-carte.example/connect/<slug>`, and no `pre`, `code`, `details`, `.diff`, `data-copy`, note or `-other` line | pytest |
| 8 | Computer setup = 033e: on every app page 033e's ids, texts and primaries hold inside `.setup-computer`; Vibe has one primary (`vibe-app-link`) and `vibe-browser-line`; `vibe-web-link`, `vibe-next-touch`, `vscode-mac-only`, `cursor-mac-only` exist nowhere; the editors' `<slug>-next` has no class hiding it | pytest |
| 9 | Privacy: each page's `privacy-note` and `privacy-note-phone` equal "Privacy notes per setup"; every 033d/033e rule holds on both setups and the whole page: 033d AC 11 headers, no input element, one `<script>` (`/site/copy.js`, `defer`), no `on*=`, per-page off-site allow-list (033e + "Phone links"), pastejacking (AC 10), no `lc_pat_`, no `{{` left | pytest |
| 10 | "Using another tool?": both setups of the home hold the elements of its table with those texts (computer: an `h2`; phone: inside a `details#other-phone` without `open`); `other-config*` and `other-token-config*` parse as JSON equal to the snippets with the test URL; each copy target's only children are bare `span.tok`; none holds `lc_pat_`, `cat >>`, `<<`, `curl` or `\| sh`; the token appears only as `${LA_CARTE_TOKEN}`; every Copy button's `data-copy` points at a target in the same setup | pytest |
| 11 | `copy.js` ≤ 1.5 KB, still free of 033e AC 10's deny-list (the "starts with `if (navigator.clipboard)`" assertion is updated to the new shape, the deny-list is not). Node harness: (a) with `navigator.share`: `[data-share]` unhidden, a click calls `share` once with `{ url: <target textContent> }` and writes nothing to the clipboard, a rejected share throws nothing; (b) clipboard only: unhidden, a click writes the target text, the label reads "Link copied", one 2000 ms timer, then the original label; (c) neither: stays `hidden`, nothing called. 033e's `[data-copy]` harness results are unchanged | pytest (Node) |
| 12 | Raw placeholders in committed templates are exactly 033e's five plus `tiles_chat_phone`, `page_link_wbr`, `phone_note` (decision 11); no nested if-blocks; the address spans' text has no `<`, `#` or `?` | pytest |
| 13 | T3 Code: its tile and header have the `t3code-mark*.svg` `<img alt="">` (plus a dark `<source>` if design-lead ships one); the file is in the pinned-hash table and passes AC 20's scan; no tile or header is names-only any more | pytest |
| 14 | Renders (light + dark; `scripts/web-render.sh --out <dir> --path '<path>:<name>'`): `web-connect-home-phone` (`/connect#phone`) at 320, 390; `web-connect-home-computer` (`/connect#computer`) at 390, 1280; `web-connect-claude-phone`, `-chatgpt-phone`, `-vibe-phone`, `-codex-phone` at 390; `web-connect-vibe-computer`, `-vscode-computer`, `-t3-code-computer` at 390 and 1280; `web-connect-home-other-open` (`--details-open`, both setups at 390). `design-review.py --mode web` passes on all. The no-fragment default is judged in iPhone simulator Safari (phone) and the Mac render (computer) | QA |
| 15 | Browser (Mac, Safari and Chrome): tapping Phone then Computer switches with no reload and Back undoes it; a tile followed from the phone setup opens its page on the phone setup; Copy on `other-config` puts the JSON on the clipboard | QA |
| 16 | iPhone simulator Safari (`/connect`, no fragment): the phone setup is shown; in landscape too; an iPad simulator shows the computer setup. "Send this page to your computer" opens the share sheet | QA (simulator) |
| 17 | The ChatGPT Plus/Pro claim was re-checked on help.openai.com before merge; the QA report quotes the source and date, or the notes were updated | QA (report) |
| 18 | Left for the user: the checklist below | manual |

## Left for the user (real iPhone, about 5 minutes)
1. [ ] **Claude**: on `/connect/claude` (phone setup), "Add to Claude" opens the Claude app's add dialog with La Carte
   and the URL filled in; "Add it in the browser" stays in Safari with the same dialog.
2. [ ] **ChatGPT**: "Copy URL and open ChatGPT" stays in Safari (does not open the ChatGPT app), and the clipboard
   holds the URL there.
3. [ ] **Vibe**: "Copy URL and open Vibe" lands on Mistral's Connectors page in Safari.
4. [ ] **Share sheet**: "Send this page to your computer" shows the system share sheet; AirDrop to the Mac opens
   `/connect` on the computer setup.

## Screens & states
- Home: phone setup (Using another tool? closed / open), computer setup (section visible).
- App page, phone: direct (Claude), paste (ChatGPT, Vibe), remote (any coding agent or editor: one state).
- App page, computer: 033e's states, minus the touch variants. Renders in AC 14.
- The send button's "Link copied" state is not rendered (the share sheet is the iPhone path).

## TCA shape (iOS)
None. The app's Connect an AI App screen and its "Open on Your Mac" URL (`<base>/connect`) are unchanged.

## API / MCP changes
- **No REST, MCP or OAuth change.**
- Web (api-engineer, branch `connect-phone` from `main`):
  - `connect_pages.py`: per chat row `phone_link`, `phone_next`, `phone_line`, `phone_note`, `phone_privacy`; drop
    `next_touch`, the touch/pointer classes and `vibe-web-link`; `OTHER_CONFIG`, `OTHER_TOKEN_CONFIG`, the other-tool
    texts; T3 Code's `Logo`.
  - Templates: both setups in `connect.html` and `connect-app.html` (still one template for the 11 pages), the two
    targets, the switch, the phone blocks, the other-tool section in both setups (written out twice in
    `connect.html`, values filled by `fill()`).
  - `site.py`: `tiles(group, setup)` (fragment + id suffix), `page_link_wbr`, the coding names line; `fill()` raw
    list per decision 11.
  - `copy.js`: `[data-share]` per decision 8.
  - `site.css`: setup rules, `.seg`, `.primary.secondary` (outlined), the remote block; remove `.on-touch`/
    `.on-pointer`.
  - `site/media/logos/t3code-mark*.svg` from design-lead (do not edit the bytes); its hash in `test_site.py`.
  - `test_site.py`: ACs 1–13; 033e's tests scoped to `.setup-computer` where ids moved.

## Accessibility identifiers (web element ids)
- Every page: `phone`, `computer` (fragment targets), `seg-in-phone`, `seg-in-computer`, `privacy-note`,
  `privacy-note-phone`.
- Home, phone: `tile-claude-phone`, `tile-chatgpt-phone`, `tile-vibe-phone`, `coding-names-phone`, `send-phone`,
  `address-line-phone`, `address-phone`, `other-phone`, `other-next-phone`, `other-url-phone`, `other-config-phone`,
  `other-token-phone`, `other-token-config-phone`, `other-token-meta-phone`.
- Home, computer: 033e's `tile-<slug>` (11), `other`, `other-next`, `other-url`, `other-config`, `other-token`,
  `other-token-config`, `other-token-meta`.
- App pages, phone: `back-phone`; chat: `<slug>-url-phone`, `<slug>-next-phone`, `<slug>-line-phone`,
  `<slug>-note-phone`, `claude-add-link-phone`, `claude-browser-link-phone`, `chatgpt-link-phone`,
  `vibe-link-phone`; coding/editors: `<slug>-remote-phone`, `<slug>-send-phone`, `<slug>-address-line-phone`,
  `<slug>-address-phone`.
- App pages, computer: 033e's, unchanged.
- Removed: `vibe-web-link`, `vibe-next-touch`, `vscode-mac-only`, `cursor-mac-only`.

## Design notes
`docs/design/connect.md` "Phone and computer setups" is the design. This spec adds: the "Using another tool?"
section (same `.label` + `.snippet` + `<details>` styles as the app pages, no new component; on the computer its
`h2` uses the group-label style, 40 px above); the T3 Code mark replaces the names-only tile (design-lead checks the
home render with it).

## Implementation order
0. **design-lead** (in progress): `t3code-mark*.svg`, its scale, the source commit for the hash table.
1. **api-engineer** (`connect-phone`): everything under "API / MCP changes". If the T3 Code mark isn't committed
   yet, start without it and add it last (AC 13). → **code-reviewer** → **qa-validator** (ACs 1–17; renders;
   design-critic only if design-lead asks).
2. **The user**: the iPhone checklist.

## Out of scope
- A `/connect/other` page, per-client instructions for untiled clients (backlog #79 adds real tiles).
- User-Agent detection, a remembered choice (cookie or storage), a query parameter.
- Handoff mentions on the page; the app's Connect an AI App screen.
- A `--touch` mode for `web-render.sh` (033e Tooling request; fragments make it unnecessary for this spec).
- Accessibility (VoiceOver, text size) tests: deferred until release.

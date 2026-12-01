# QA: 034 phase 4 — Web app desktop from 1024 px (ACs 46–61, web-app.md §14)

Verdict: **PASS** (re-run 3 below: bug 3 fixed; bugs 1 and 2 fixed in re-run 2)

## Re-run 3 — 2026-12-01 · `web-desktop` at `46bfa75` (engineer's fix for bug 3)
Runs: `qa/screenshots/034p4-r4/web/{chromium,webkit}/`. Commands: `scripts/web-test.sh` (✅),
`scripts/web-e2e.sh 034p4-r4` (✅ 261 passed / 0 failed / 31 skipped).

| Item | Result | Evidence |
|---|---|---|
| Bug 3 (re-clicking the current sidebar item) | **FIXED** | `desktop_studyKeysAfterSameItem` (real click on `nav.study` while on Study, then Space shows `study.rate.good`) passes in Chromium and WebKit |
| AC 50, 57, 61 | PASS | all of `desktop_study`, `desktop_keys`, `desktop_studyKeysAfter*` green in both browsers |
| ACs 46–49, 51–56, 58–60 | PASS | unchanged, all green in this run |

Visual: `chromium/web-study-front-1440-light.png` (full screen) unchanged: sidebar with Study selected, card
centred, Show answer + Space hint; no visual checklist item fails.


## Re-run 2 (superseded) — 2026-12-01 · `web-desktop` at `7442583` (engineer's fixes for bugs 1 and 2)
Runs: `qa/screenshots/034p4-r2/web/{chromium,webkit}/`. Commands: `scripts/web-test.sh` (✅),
`scripts/web-e2e.sh 034p4-r2` (❌ 1 failed / 260 passed / 31 skipped; the one failure is bug 3).

New tests in `web/e2e/desktop.spec.ts` (Chromium + WebKit):
- `desktop_rowMenuStays`: a real right-click held 150 ms (`mouse.down/up`), menu still open 500 ms later with Edit
  focused; hovering inside keeps it; Esc closes and focuses the row; right-clicking a second row while open shows one
  menu for that row at the new pointer (±1 px); a sidebar click closes it and navigates.
- `desktop_studyKeysAfterDiscard`: dirty editor → `nav.study` → Discard → Space reveals.
- `desktop_studyKeysAfterKeyboardNav`: focus `nav.study`, Enter, Space reveals.
- `desktop_studyKeysAfterSameItem`: on Study, click `nav.study`, Space reveals (fails in Chromium, bug 3).

| Item | Result | Evidence |
|---|---|---|
| Bug 1 (WebKit row menu) | **FIXED** | `desktop_rowMenu`, `desktop_rowMenuStays`, `desktop_layout`, `desktop_sizes_mouse/_touch`, `desktopScreens_1440_light`, `cardsScreens_1440_light` pass in WebKit with real mouse right-clicks; `webkit/web-deck-menu-1440-light.png` |
| Bug 2 (Study keys after a sidebar click) | **FIXED** for a section change | `desktop_studyKeysAfterNav`, `_AfterDiscard`, `_AfterKeyboardNav`, `study_keys`, `settings_aiAppDrivesAsk` pass in both browsers |
| Missing WebKit shots | Taken | `webkit/web-deck-menu-1440-light.png`, `webkit/web-settings-1440-light.png`, `webkit/web-tokens-list-1440-light.png` |
| AC 53, 59 | PASS (now in WebKit too) | as above |
| AC 50, 57, 61 | **FAIL** (bug 3 only) | everything else in `desktop_study`, `desktop_keys` passes |
| ACs 46–49, 51, 52, 54–56, 58, 60 | PASS | unchanged from run 1, all green in this run |

Visual (full screens, 2880 × 1800): `chromium/web-study-front-1440-{light,dark}.png`,
`chromium/web-editor-dirty-1440-{light,dark}.png`, `chromium/web-deck-menu-1440-{light,dark}.png`,
`webkit/web-deck-menu|settings|tokens-list-1440-light.png`: menu at the pointer over its row, Delete in the
destructive colour, Edit/Delete only; Settings groups left-aligned under the 52 px toolbar; Tokens pane with back,
title and add; no visual checklist item fails.

### Bug 3 (minor) — clicking the sidebar item you are already on leaves Study's keys dead (Chromium)
`web/src/components/Shell.svelte` moves focus into the content only when `section` changes. Clicking the current item
leaves focus on the `<a>` (Chromium focuses links on click; WebKit doesn't), and `isShortcut` (`web/src/lib/keys.ts`)
gives Space/Enter on a link to the browser. Repro: Chromium, 1440 × 900, `/app` (Study, front showing), click
`nav.study`, press Space → expected the answer (AC 50/57 "behave as in phase 1") → actual nothing, no focus ring shown.
Same user-visible defect as bug 2 through a natural click (re-clicking Study), silently, in the most common browser;
hence filed. Test: `desktop_studyKeysAfterSameItem`. Fix idea: also move focus to the content when a sidebar item is
clicked while its section is already current (e.g. in `follow`), not only on a section change.

---

## Run 1 (superseded) — Date: 2026-12-01 · Branch `web-desktop` at `fec9554` (57dd22f + review fixes) · Chromium + WebKit (Playwright)
Runs: `qa/screenshots/034p4/` (final full suite), `qa/screenshots/034p4/render/` (design-review renders),
merge-base baseline `0d26e02` rendered from a scratch worktree for AC 60
Commands: `scripts/web-e2e.sh 034p4` (❌ 11 failed / 243 passed / 31 skipped, every failure is bug 1 or 2),
`scripts/web-test.sh` (✅), `scripts/web-render.sh` + `design-review.py --mode web` (✅ 60 of 60 PASS)

## Tests
- New `web/e2e/desktop.spec.ts` (18 tests, 1440 × 900 unless stated) and `web/e2e/desktop-screens.spec.ts` (§14.12).
- Migrated to the shell (AC 49 mapping): `settings.spec.ts` (`study.deck`→`nav.cards`, `deck.settings`→`nav.settings`,
  `settings.back`→`nav.cards`, `deck.close`→`nav.study`), `study.spec.ts` (`study_keys`, `study_keyHints_mouse`
  ignores the sidebar's own `N` cap), and the 1440 branch of `cards-screens` / `settings-screens` / `screens` (they no
  longer write the names `desktop-screens` owns).
- `cards.spec.ts` is the phase-2 **sheet** suite (dialog roles, close-to-Study, 44 px row photo, sheet geometry): an id
  swap can't make it test anything at 1280, where there are no sheets. It now runs at 1023 × 800 (widest phone-layout
  window, sheets float from 720); `sheets_geometry_1440x900` became `_1022x900`. Its wide equivalents are in
  `desktop.spec.ts`. The 390 and 768 code paths of every phase 1–3 test are unchanged in behaviour.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 46 | PASS | `desktop_layout` (aside 232 px with 1 px right hairline, content = width − 232, no `dialog[open]`, no Study behind panes, at 1024/1280/1440 on all six routes; phone layout at 1023), `desktop_resize` (no reload, dirty values kept both ways). WebKit run of `desktop_layout` stops at its row-menu step (bug 1); Chromium passes |
| 47 | PASS | `desktop_sidebar` (order, brand 52 px not a link, `nav` label, count absent until `/notes` resolves, account email truncates, no due count, all aside SVGs 18 × 18); `web-study-front-1440-light.png` |
| 48 | PASS | `desktop_nav` (single `aria-current="page"` per route; clicks push 4 entries; Back ×4 / Forward ×4 follow) |
| 49 | PASS | `desktop_layout` (all eight ids absent at 1024+, present at 1023; `deck.menu.cancel` absent from the wide menu in Chromium) |
| 50 | **FAIL** | Geometry PASS (`desktop_study`: card centre within 1 px of the content centre at 1440/1280/1024; bar keeps its 44 px slot and lg height, card top unchanged; rating buttons 96 px, 8 px gaps, caps on one grid; shortcuts, milestones, report menu). Behaviour FAIL in Chromium: after clicking `nav.study`, Space does not reveal (bug 2) |
| 51 | PASS | `desktop_cards` (list pane 360 px at x 232, toolbar 52 px, "3 notes · 5 cards", `deck.add` "New card", search under toolbar, label on line 1 right, back on line 2, person photo 36 px, rows ≥ 44, `deck.detail.empty`, shared hairline); `web-deck-noselection-1440-light.png`, `web-deck-basic-1440-light.png` |
| 52 | PASS | `desktop_selection` (click → route + `aria-current`, cold load selects, ↓↑ with `history.length` unchanged, Enter focuses Front, Delete/Backspace delete) |
| 53 | **FAIL** | Chromium PASS (`desktop_rowMenu`: popover top-left at the pointer ±1 px, Edit/Delete, no Cancel, Esc and outside click close, Edit/Delete act; `web-deck-menu-1440-light.png`). WebKit: the menu never stays open (bug 1) |
| 54 | PASS | `desktop_editor` (Revert only while dirty, restores fields + directions; Save disabled clean/invalid; "Added 1 Dec" left, Delete right; new-note Revert empties); `web-editor-dirty-1440-dark.png` |
| 55 | PASS | `desktop_discard` (another row, `nav.study/cards/add/settings`, Esc, Back: Keep Editing focused, stays with URL + values; Discard goes; clean leaves at once) |
| 56 | PASS | `desktop_settings` (52 px toolbar, groups in order and left-aligned; Tokens pane with `tokens.back`, title, `tokens.add`; delete-account alert, create and created forms are centred dialogs); `web-settings-1440-dark.png`, `web-tokens-list-1280-light.png` |
| 57 | **FAIL** | `desktop_keys` PASS (S, D, N, `/` from Study, letters type in fields, Alt held does nothing, ⌘S / Ctrl+S save with `defaultPrevented`, ⌘/Ctrl+Enter, Esc field → row → `/app/cards`, Study keys on Cards send no review). Fails on bug 2: Study's keys don't act after the sidebar click (Chromium) |
| 58 | PASS | `desktop_shortcuts` (desktop rows; Ctrl on this UA's Windows platform, ⌘ with a Mac platform injected; `N` and `/` caps with mouse, `/` hides when typed); touch: caps hidden; `web-study-shortcuts-1440-dark.png` |
| 59 | PASS (Chromium) | `desktop_sizes_mouse`: all ten controls 32 px, menu items 28 px, rows ≥ 44, widths 232/360. `desktop_sizes_touch`: all 44 px, same widths; `web-deck-basic-1440-light-touch.png`. WebKit can't reach the menu (bug 1) |
| 60 | PASS (with note) | 390 and 768 phase 1–3 tests pass unmodified in behaviour. Byte identity is not achievable even merge-base vs merge-base: two runs of `0d26e02` differ on 60 of 136 PNGs (random user emails, token values, the server port in photo URLs, shadow/animation timing). Branch vs merge base differ on the same categories with the same pixel counts; side-by-sides of the two branch-only diffs (`study-report-768-light`, `editor-discard-768-light`) are visually identical |
| 61 | **FAIL** | Zero CSP violations / console errors in every passing phase-4 test, Chromium and WebKit (helpers' auto guard); testids present; `web-test.sh` ✅; `design-review.py --mode web` 60/60 PASS on `app-*` renders at 1440 × 900, 1280 × 800, 1024 × 768, light + dark. Fails only because phase-4 tests fail (bugs 1, 2) |
| Review fixes | PASS | `desktop_reviewFixes`: sidebar count unaffected by search, ⌘S keeps focus in the field, ⌘S prevented under the discard prompt, ↑ + Keep Editing keeps focus on the open row, Esc on a non-field control of a dirty pane prompts, pane Delete goes to `/app/cards` (not Back) |

## Visual review (full screens, `qa/screenshots/034p4/web/`)
- [x] Sidebar, list pane and editor pane read as a desktop app; one hairline across the 52 px toolbars; light, dark
  (`web-deck-basic-1440-light.png`, `web-editor-dirty-1440-dark.png`, `web-deck-person-1280-dark.png`).
- [x] Save outlined when clean, filled when dirty; Revert secondary; "Added 1 Dec" / "Delete card" on one row.
- [x] Study column centred in the content area, equal rating columns (`web-study-revealed-1280-dark.png`).
- [x] Touch: same layout, 44 px controls, no `N` / `/` caps (`web-deck-basic-1440-light-touch.png`).
- [x] 1024 boundary: shell fits, no overflow (`web-deck-basic-1024-light.png`).
- [x] No truncation beyond the designed ellipses; no default blue tint.

## Bugs
1. **Row menu never shows in WebKit (Safari) when wide** — `web/src/components/Deck.svelte:66-75` (`openMenu`) with
   `popover="auto"` at `Deck.svelte:276`. WebKit fires `contextmenu` on the right button's *mousedown*; the popover
   opens, then the same click's `pointerup` lands outside it and light-dismiss closes it at once. Measured event order
   in WebKit: `pointerdown, mousedown, contextmenu, toggle open, pointerup, mouseup, toggle closed`. Real Safari and
   Chrome on macOS also fire `contextmenu` on mousedown, so this likely hits every Mac user.
   Repro: WebKit, 1440 × 900, `/app/cards`, right-click a row → expected the Edit/Delete menu at the pointer → actual
   nothing (`:popover-open` count 0). Fails `desktop_rowMenu`, `desktop_layout`, `desktop_sizes_mouse/_touch`,
   `desktopScreens_1440_light`, `cardsScreens_1440_light` (WebKit). Fix idea: show the popover after that click's
   `pointerup` (or ignore the first pointerup), or `popover="manual"` with own Esc / outside-click handling.
2. **After clicking a sidebar item, Study's keys are dead (Chromium)** — `web/src/components/Shell.svelte:37-40`
   (`follow` navigates but leaves focus on the clicked `<a>`), and `web/src/lib/keys.ts:64` ignores Space/Enter on a
   focused link. Repro: Chromium, 1440 × 900, click `nav.cards`, then `nav.study`, press Space → expected the answer
   (AC 50 "behave as in phase 1", AC 57) → actual nothing; R then does nothing either (no reveal). Clicking elsewhere
   first works. Fails `desktop_studyKeysAfterNav`, `study_keys`, `settings_aiAppDrivesAsk` (Chromium; WebKit doesn't
   focus links on click). Fix idea: after a sidebar navigation move focus into the content (as sheets focus their
   title) or blur the link.

## Notes
- Shift is not treated as a modifier for S/D/N (Shift+N opens New card). The spec's "no modifier" is read as
  ⌘/Ctrl/Alt since `?` needs Shift; not filed.
- Tooling request: `web-render.sh --env LA_CARTE_WEB_DIR=<wt>/web/dist-render --path '/app/render.html#…'`
  (docs/testing.md) answers HTTP 404 because the API serves `/app` only when the folder has an `index.html`, which the
  render build lacks. I rendered from a copy with `render.html` duplicated as `index.html`. The script or the render
  build should provide it.

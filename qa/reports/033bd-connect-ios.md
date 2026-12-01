# QA: 033b / 033c (iOS row) / 033d / 033e (OpenCode row) / backlog #82 — Connect an AI App on iOS

Verdict: PASS
Date: 2026-12-01 · Simulator: iPhone 17 Pro / iOS 27 · Branch `connect-ai` at ed3e640 (+ this QA commit)
Runs: `qa/screenshots/033d-mock/` (all 5 tests of `ConnectAIUITests` + `AccessTokensUITests`; 3 Connect tests then
failed only on test-side lazy-list lookups, fixed), `qa/screenshots/033d-mock2/` (the 3 fixed tests, green)
Commands: `scripts/ios-ui-test.sh --split 4 033d-mock -only-testing:…ConnectAIUITests -only-testing:…AccessTokensUITests`
(AccessTokens + openLeavesForPage ✅), `scripts/ios-ui-test.sh --split 3 033d-mock2 …` (3/3 ✅). No `e2e.sh` run: the
only request is `createToken` (030d, already covered live); full suite left to CI (affected classes only, per policy).

## CI run 46526819615 ("iOS UI (rest)")
Both failures were stale tests, not app bugs: `AccessTokensUITests:49` still expected the 90-day default (backlog #82
changed it to Never), and `ConnectAIUITests` still asserted 033's texts (Claude Code "Terminal", old command without
`--scope user`, old Vibe steps, old ChatGPT note). Both updated here.

## Acceptance criteria (iOS)
| Spec / # | Result | Evidence |
|---|---|---|
| 033d 1 (+033b 1, 033e 17) | PASS | Sections Connector URL, Apps, Coding Agents (Claude Code, Codex, OpenCode, Pi, Vibe CLI), Editors (VS Code, Cursor), Open on Your Mac, in order, with detail lines and footers: `033d-mock2/connect-list-{light,dark}.png`, `connect-list-bottom-{light,dark}.png`. `ConnectSection.allCases` drives the view (`ConnectAIView.swift:11`) |
| 033b 2 / 033d 2 | PASS (UI) | Every coding agent's title, steps, command, diff, diff note and note asserted word for word against the 033d/033e table; exact per-client texts also unit (`ConnectTextsTests`) |
| 033d 5 (033b 3) | PASS | Claude Code command `… --scope user la-carte https://la-carte.example/mcp ; claude mcp login la-carte`; Pi's with `;` and `--description`: `connect-guide-claudecode-*.png` |
| 033b 4 | PASS | Codex Copy Command → "Copied", sheet stays, app stays foreground, back to "Copy Command" ≥ 1.9 s |
| 033b 5 | PASS | `settings.connect.guide.share` exists, enabled, "Share" (item: unit) |
| 033d 7 | PASS | No `settings.connect.guide.config/.configPath/.configText/.copyPath/.copyConfig` on any CLI or editor guide |
| 033b 7 / #82 | PASS | Expiry reads Never on open for all 5 agents; "Create a Token for Codex" → `lc_pat_mock…`, picker + create gone, footnote "It never expires…", token steps, command and diff: `connect-guide-codex-token-{light,dark}.png`, footnote readable in `connect-guide-vibecli-token-bottom-light.png` |
| 033d 4 | PASS | "What it changes" + diff + note under the command on every agent and editor guide (always shown); token diff in token mode; no diff/command/note contains the token; Vibe `.env` line `<your token>`: `connect-guide-vibecli-token-{light,dark}.png` |
| 033d 19 (033b 11) | PASS (UI side) | Close in token mode, reopen: no token, OAuth command, expiry Never |
| 033d 8 | PASS | VS Code / Cursor: steps, `open '<link>'` command, Share, diff, note; Copy Command → Copied, stays in app; no token section: `connect-guide-vscode-{light,dark}.png`, `connect-guide-cursor-*.png` |
| 033d 9 / 033 5 | PASS | Apps guides: ChatGPT note and Vibe steps/note are 033d's; no command/diff/token: `connect-guide-vibe-*.png`, `connect-guide-claude-*.png` |
| 033 6 | PASS | Open still leaves to claude.ai / chatgpt.com / chat.mistral.ai: `033d-mock/connect-open-*-light.png` |
| 033c 11 | PASS | `settings.connect.openOnMac` "Open on Your Mac", enabled, last, with footer (share URL: unit) |
| 033d 17 | PASS (code review) | `ConnectAIView.swift:25-28`: `.userActivity(NSUserActivityTypeBrowsingWeb)`, `webpageURL = store.webURL`, `isEligibleForHandoff = true` |
| 033d 20 | PASS | `connect-list`, `connect-guide-codex`, `connect-guide-codex-token`, `connect-guide-vibecli-token`, `connect-guide-vscode`, light + dark, in `033d-mock2/` |
| 033d 21 / 033e 16 | as before | Claude Code matched (033cd/033e reports); Codex, OpenCode, Pi, Vibe CLI, VS Code, Cursor not installed on the QA Mac |
| 030d (AccessTokens) | PASS | `testAccessTokens_listCreateCopyDoneRevoke` green with the Never default (`033d-mock/tokens-*`) |
| 033b 8–13, 033d 6, 15, 18, 22 | unit | Logic/pasteboard/request ACs: engineer's TestStore tests (not UI) |
| Accessibility (VoiceOver, text size) | deferred | Per policy |

## Visual review (full screens)
- [x] Theme background edge to edge, light + dark; native grouped Form; system glass sheet.
- [x] Only Copy Command is prominent; Share, Copy Token, Create a Token are plain ink; no system blue, no pink.
- [x] Diffs monochrome, monospaced, wrap (VS Code's long path wraps; nothing scrolls sideways).
- [x] Guide opens usable at the large detent; long content scrolls and the token footnote is reachable.
- Note (not a bug): the token wraps at the UUID's hyphen (`lc_pat_mock…-` / `…`), as any long monospaced token.

## Left for the user
- 033d AC 23 checklist, in particular **Handoff**: with Connect an AI App open on the iPhone, the Mac shows a Handoff
  icon that opens `<PUBLIC>/connect`.
- 033b AC 15: Copy Command → Universal Clipboard paste on the Mac, sign-in, `claude mcp list`; token copy expiry (2 min).
- Diff fidelity for the CLIs/editors not installed here (Codex, OpenCode, Pi, Vibe CLI, VS Code, Cursor).

## Bugs
None.

# QA: 033 Connect an AI App (Settings)

Verdict: **PASS** (AC 11 left for the user, as the spec says)
Date: 2026-11-30 · Simulator: CI `iPhone 17` / latest iOS (this Mac's simulators are wedged until a reboot, so every UI
run was on CI) · App: branch `connect-ai` @ d4273ad (code unchanged since review), tests @ 6bcf614
Runs: `qa/screenshots/033-ci/` (screenshots and test logs of the "rest" shard of CI run 46466488095, final)
Commands:
- CI `ci.yml` on `ci-connect-ai` (workflow_dispatch), run **46466488095** @ 6bcf614: `ConnectAIUITests` **2 of 2
  passed** first try (light + dark) in the "rest" shard. E2E (live API) green; UI shards deck, notes, study-logo,
  widget-lengths, ratings-activity green. The "rest" shard is red only from `SignInUITests` flakes (see "Regressions").
  theme-report, edit-settings and iOS unit tests were not run ("job was not acquired by Runner", macOS capacity).
  They were green in run 46406927229 @ d4273ad, which has the same app code. This branch only
  adds a UI test file since then.
- Earlier runs (test-side fixes only): 46429457355 (first version; frame edges, a timing check and a >128-char query
  were test bugs), 46446310669 (upper bound on the "Copied" revert too tight for CI; every SignIn test green there).
- `scripts/ios-ui-test.sh 033-mock` / `scripts/e2e.sh 033-e2e`: not run locally (simulators wedged). The feature sends
  no API request (AC 9), so it has no live-API flow. CI's E2E job is green.

## Tests (ios/LaCarteUITests/ConnectAIUITests.swift)
The class is not named in a CI shard, so the "rest" shard runs it (`-only-testing:LaCarteUITests` minus the named
classes). Its logs show both tests ran there.
- `testConnectAI_listGuidesCopyAndClose` (light + dark, mock, signed in): Settings row position + footer → push →
  URL → Copy URL timing → four rows in order → each of the four guides (title, numbered steps, button, note, command
  only for Claude Code) → Copy Command keeps the sheet up, then reverts → close while "Copied" and reopen: reads
  "Copy Command" → close button → swipe down. Checks the app stays in front after every dismissal.
- `testConnectAI_openLeavesForPage` (light): there is no openURL test hook, so it checks Safari's launch. For Claude,
  ChatGPT and Vibe, Open brings Safari to the front, Safari's address shows the app's host, and back in La Carte the
  guide is gone and "Connect an AI App" is on screen. Pasteboard contents and the exact URL are unit-tested (AC 6).

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `settings-connect-{light,dark}.png`: its own section under Account (below Sign Out, above Appearance) with chevron and the decision 1 footer. The test asserts row under `settings.signOut`, above `settings.privacy`, footer text, and the pushed bar "Connect an AI App". `connect-list-*.png`. Unit: `withAServerTheConnectRowShowsAndPushesTheScreen`, `withoutAServerTheConnectRowIsHidden` |
| 2 | PASS | `settings.connect.url` label == `https://la-carte.example/mcp` (`connect-list-*.png`, monospaced). Unit test with and without a trailing slash on the base |
| 3 | PASS | "Copy URL" → "Copied" (`connect-url-copied-*.png`) → "Copy URL". Timed from before the tap: never under 1.9 s, back after 4.3–4.5 s on CI (runner latency). Exact 2 s and the copied string: unit `copyURLCopiesTheConnectorURLAndSaysCopiedForTwoSeconds` (TestClock) |
| 4 | PASS | Rows in order with labels `Claude, Web, desktop and iPhone` / `ChatGPT, Web` / `Vibe, Web and app` / `Claude Code, Terminal` and the Apps footer (`connect-list-*.png`, log) |
| 5 | PASS | All four guides checked word for word in light and dark: steps (with 1., 2., …), button, note (log lines `QA: <app> steps`). `connect-guide-claude-*.png`, `connect-guide-claudecode-*.png` |
| 6 | PASS | Unit `openCopiesTheURLDismissesAndOpensTheAppsPage` (copy before open, exact URLs). UI: Safari comes to the front showing `claude.ai`, `chatgpt.com`, `chat.mistral.ai` (`connect-open-*-light.png`, log), and the guide is dismissed |
| 7 | PASS | Command label == `claude mcp add --transport http la-carte https://la-carte.example/mcp`. Copy Command → "Copied" (`connect-guide-claudecode-copied-*.png`) with the sheet still up and the app in front, then back to "Copy Command" (≥ 1.9 s). Closing during "Copied" clears it (reopened guide reads "Copy Command") |
| 8 | PASS | Close button (each guide) and a swipe down dismiss; the app stays in front and "Copy URL" doesn't change. Unit `closingTheGuideCopiesAndOpensNothing` |
| 9 | PASS | Unit: `ConnectAIFeatureTests` override no `apiClient` endpoint besides `baseURL` |
| 10 | PASS | `settings-connect`, `connect-list`, `connect-guide-claude`, `connect-guide-claudecode`, each `-light` and `-dark`, in `qa/screenshots/033-ci/` |
| 11 | LEFT FOR THE USER | Device + real server: each Open lands on a page where the steps make sense; connect Claude (web) and Vibe end to end and add a card |

## Visual review (docs/design-system.md checklist; full-screen CI screenshots)
- [x] Background edge to edge, light + dark: `Theme.background` under the Form and in Settings. Rows on `Theme.surface`
  like the rest of Settings (`connect-list-light/dark.png`).
- [x] No default blue tint and no pink anywhere (`connect-guide-claude-light.png`: the button is a neutral bordered
  pill with ink text; the close button is ink). Text only, no logos (decision 7).
- [x] Guide sheet: system glass at the medium detent, no opaque background. Steps are a numbered list with hanging
  indents, the note in `.meta` secondary ink, the command monospaced and wrapped (`connect-guide-claudecode-dark.png`).
- [x] Long text wraps, no truncation: the URL fits on one line, the command wraps onto 2 lines, the Claude note onto 3.
- [x] Native feel: plain Settings-style list, chevron on the pushed row, title-plus-secondary-line app rows like
  `04-list-dark.jpg`.
- Deferred: Dynamic Type XL and VoiceOver (docs/testing.md, accessibility deferred).

## Regressions
- `SignInUITests/testSignIn_signedOutLaunchThenSignIn` failed both iterations in run 46466488095 ("signIn.google moved
  while signing in"). `testSignIn_browserSheetStub` failed once, then passed on retry. Neither test touches this
  feature. Every SignIn test passed in run 46446310669 on the same app code, also run after `ConnectAIUITests`. The
  SignIn timing flakiness is being worked on separately on `ci-qa-flaky` (ea9eba7 "robust sign-in busy capture"). They are not a 033 regression and don't block this verdict.

## Bugs
None.

## Tooling request
- No local simulator meant three full 8-shard CI runs (≈ 1 h each with the macOS runner queue) to iterate one test
  class. A `workflow_dispatch` input to run a single class or shard (e.g. `only: ConnectAIUITests`) would cut that to
  one job and free runners for the other agents.

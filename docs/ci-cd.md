# CI/CD: from a push to production

Owner: `cicd-lead` agent. Workflows: `.github/workflows/ci.yml` (every push/PR/nightly) `ui-only.yml` (manual: selected UI tests, below) and `renders.yml` (manual: iOS render PNGs, below). Signing, Ad Hoc builds
(`adhoc.yml`) and TestFlight releases (`testflight.yml`) belong to `release-engineer` (see `release.md`). The API server setup is in `deploy.md`.

## Pipeline map

Every run starts with `What changed` (`ci/changes.sh`, ≈ 10 s), which decides which of the jobs below run
(see *Path filters*).

```
pull_request ──┬─ API (ruff + pytest)          ubuntu   ~1 min
               ├─ Web app (checks)             ubuntu   scripts/web-test.sh, ≈ 1 min
               ├─ Web E2E (Playwright 1/2, 2/2) ubuntu, Playwright container, 2 shards in parallel: ≈ 13 min
               ├─ API (docker compose + /me + /app/) ubuntu, repo-root build incl. the web app (was ~25 s)
               ├─ iOS unit tests               xcode-27
               └─ iOS UI smoke (light, 9 tests) xcode-27: simulator boots in the background while the app
                                                builds, then tests the build      → PR feedback ≈ slowest job

push to main ──┬─ API ───────────────────────────────┐
               ├─ Web app + Web E2E ─────────────────┤
               ├─ API image ─────────────────────────┤
               ├─ iOS unit tests                     ├─► Deploy API (Dokploy) → wait → scripts/api-live-check.sh
               └─ iOS UI build (once: build-for-testing → artifact `ui-products`)
                    ├─ iOS E2E (live API), same build ┘    ≈ 19 min after the run starts
                    └─ iOS UI, 17 shards (light + dark), no build: download, boot, test
                         notes │ deck │ edit-study │ widget │ study-menu │ ratings │ theme-report │ study-logo │
                         connect-ai-agents │ connect-ai-guides │ settings-tokens │ settings-reminder │ signin-notes │ curves-lines │
                         geo-map │ place-station-maps │ rest

nightly 03:00 UTC (schedule) and manual run (workflow_dispatch): same jobs as a push to main. The nightly runs
nothing when `main`'s HEAD already passed (a push run or its re-run): on 2026-12-18 it re-tested green 20132d6 and took
a macOS runner for 2.4 h (*Path filters*).
The deploy job runs only on push and on a manual run of main.
manual run with web_e2e_args, on a branch: What changed → Web E2E (Playwright 1/1) only (see Web E2E).
```

Concurrency: on a PR, a new push cancels the old run. On `main`, a running run is never cancelled (nor its
deploy), but GitHub keeps only **one pending run per group**: each new push replaces the waiting one. With several
pushes an hour and a 45 min full run, most commits get no run of their own. That is by design: the waiting run is
always the newest commit, and its `What changed` diff starts at the last green run of `main`, so it tests the
changes of every commit in between. One run at a time on `main` also means deploys run one at a time and in commit
order (the deploy job also has its own `deploy-api` group). A run per commit is not possible: the free plan has
5 macOS jobs and a full run uses 6.
The free plan runs at most 5 macOS jobs at once: unit tests + the UI build start together; when the build ends,
E2E and 3 shards start (unit tests still run, ≈ 20 min since `ScreenColorTests` takes ≈ 14 min on CI); 2 more
shards start when the unit job and E2E end (≈ 13 min later), the other 9 as earlier shards end (≈ 400 macOS
job-minutes per full run, so the last shard ends ≈ 85–90 min after the UI build).
A `pending` run on `main` is waiting for the running one (a full run is ≈ 45–55 min), not stuck. The 5 macOS slots
are per account, not per group: a nightly (own group) and manual runs on `ci-*` branches (one group per ref) start
next to `main`'s running run and take its slots, so it can sit with queued shards for hours (2026-11-30: main
46411867687 ran 2 h+ behind a late nightly and two branch runs, with 5345d97 pending behind it and the deploy blocked).
If `main` has been running or pending for over an hour, `gh run list -s queued` and `-s in_progress`: cancel branch
runs (re-run them later) and a nightly whose E2E already failed (its deploy is skipped anyway). GitHub can also
cancel a macOS job it cannot place ("The job was not acquired by Runner of type hosted", run 45692283093): the run
ends red/cancelled and `rerun-unacquired.yml` re-runs its failed jobs (*Runner and Xcode*).
While `main` has no green run, `ci/changes.sh` diffs against the last
green one, so even API-only pushes run the full iOS suite: fix red `main` first.

Speed settings (measured 2026-11-22, run 45032373007):
- `BUILD_SLOTS: 1` (workflow env): `scripts/_ios-env.sh` splits CPUs over 2 build slots by default, which gave
  the 3-CPU runner `-jobs 1` (app build ≈ 15 min per job). One slot = `-jobs 3`.
- Build once: `ci/build-ui-tests.sh` runs the same `build-for-testing` as `scripts/ios-ui-test.sh`; the test jobs
  get the `.xctestproducts` as a tar artifact (a zip artifact drops executable bits) and run
  `UI_TEST_PRODUCTS=<dir> scripts/ios-ui-test.sh …`, which then skips its build.
- `ci/boot-simulator.sh --start` / `--wait`: the boot (CoreSimulator start ≈ 1 min, data migration ≈ 2 min,
  appearance switch, one system-app launch so SpringBoard is not "Busy") overlaps the build or the download.
  It prints how long each phase took. It also marks the keyboard's "slide to type" intro as shown (in
  `com.apple.keyboard.preferences`, which iOS 26+ reads, and `com.apple.Preferences`): that screen covered the
  first keyboard on CI and swallowed typing.
- XCTest's cold-launch timeout ("Timed out while launching application via Xcode") is retried once by the
  UI test helpers (`launch` in `ios/LaCarteUITests/Support.swift`). A pre-test warm-up launch (`--warm-app`,
  removed) did not prevent it (run 45052223117: `LogoUITests/testLogo_gallery` still timed out) and cost
  0.6–1.4 min per job.
- A runner refused by the simulator ("Application failed preflight checks … Busy") is retried once inside
  `scripts/ios-ui-test.sh` (`scripts/_ui-retry.sh`, `CI infra` warning); refused twice prints
  `TESTS: infra failure (…)` and fails. `ci/ui-test.sh` wraps every UI run and only covers prebuilt products
  that ran no test at all (`TESTS: none run`): it waits 30 s and retries once. A failing test is retried once only in
  the full-suite shards (see *Flaky tests*); smoke, E2E and local runs never retry (E2E: see *E2E host load*).
- The `ui-products` download (shards and E2E) is tried twice, 30 s apart (`continue-on-error` on the first
  `download-artifact`, which has no retry of its own): `ETIMEDOUT` failed the `settings-signin` shard on 2026-12-04.

Screenshots: each UI job uploads its own artifact (`screenshots-smoke`, `screenshots-<shard>`, `screenshots-e2e`). Just
before the upload, `ci/artifact-safe-names.sh qa/screenshots` replaces the characters `upload-artifact` rejects
(`" : < > | * ?`, CR, LF) with `_`: one such name (an XCUITest attachment named
`Debug description for "NotificationShortLookView" …`) failed the whole upload of a shard in run 45925206158.
A failed test's screen recording is in `recordings/<test>.mp4` with `<test>.activities.tsv` (XCTest steps at video
seconds, docs/testing.md), in every UI artifact.

### Failure summary

Why a job failed is on the run's summary page, without opening the raw log. The API pytest step, every
`ci/build-ui-tests.sh` step, the UI smoke step and the shard test steps (`ci.yml` and `ui-only.yml`) `tee` their
output to `$RUNNER_TEMP/<step>.log` (`shell: bash -eo pipefail {0}`, so `tee` never hides a failure). The job's last
step, `if: failure()`, runs `ci/summary.sh "<job or shard>" <logs>`: a `### <title>` header and, per log, the lines
matching `^TESTS:|✘|FAILED|^E  |error:` (our test summary, pytest failures, xcodebuild errors) plus the indented
lines right after each, at most 60 (then `… N more`). A log with no such line shows its last 20 lines; a log whose
step never ran says so. The API image job puts `docker logs api` through it. Try it locally:
`GITHUB_STEP_SUMMARY=/tmp/s.md ci/summary.sh "title" some.log` (stdout when the variable is unset).

### Lint

Job `Lint workflows (actionlint)` runs only when `.github/` or `ci/` changed (`ci/changes.sh` output `ci`), in
parallel with the other jobs (≈ 15 s on ubuntu, off the critical path). Same check locally (0 findings):
```bash
uvx --from actionlint-py==1.7.12.25 actionlint -shellcheck=
```
`-shellcheck=` turns off actionlint's shellcheck pass over `run:` scripts (the runner has shellcheck; 2 info-level
findings today, in `adhoc.yml` and `ui-only.yml`'s intended `$ONLY_TESTING` split). Shell scripts, not gated yet
(21 known warnings, 0 real bugs):
```bash
uvx --from shellcheck-py==0.11.0.1 shellcheck -S warning scripts/*.sh ci/*.sh marketing/*.sh
```

## Web E2E

`Web E2E (Playwright N/2)` runs `scripts/web-e2e.sh ci --shard=N/2` as two parallel jobs (job timeout 45 min each)
next to `Web app (checks)` (`scripts/web-test.sh`). Playwright's `--shard` splits the Chromium + WebKit tests evenly
by count, so a shard is ≈ 12–15 min plus < 1 min of setup (container, vite build, APIs). In one job the suite took
21–29 min since spec 056 (geo tests), 27.1 min clean, and 2 of 3 main runs hit the old 30 min timeout (50468200333,
50480332440). Both shards must pass for the deploy (`needs.web-e2e.result` is `success` only when every shard is);
`fail-fast` is off so the other shard still reports its own failures. Artifacts per shard: `screenshots-web-N`
(always) and, on a failure, `web-e2e-traces-N` (the failed tests' `trace.zip` + error context:
`npx playwright show-trace <dir>/trace.zip`). The failure summary also prints when the job is cancelled, which
includes hitting the timeout. Jobs run inside Playwright's official image `mcr.microsoft.com/playwright:v<version>-noble`. The
version comes from `web/package-lock.json` (`@playwright/test`, output `playwright` of `What changed`), so a
Playwright bump moves the image with it. The image holds the browsers, their system packages and Node 26;
`PLAYWRIGHT_DEPS_INSTALLED=1` makes the script skip `playwright install --with-deps` (apt), and its plain
`playwright install` finds the browsers already there. Python comes from uv (`uv python install 3.13`, put on PATH:
the scripts call `python3`). Both web jobs gate the deploy when `web/` changed.

Why: on the bare runner, `--with-deps` ran apt at the mirror's speed: 5 min 13 s in run 46604262858, ≈ 17 min in
46664871674, where the 20 min step timed out mid-WebKit (tests themselves ≈ 6 min).

**Web E2E only (Linux repro).** A web test that fails only on CI (Linux Chromium/WebKit) can be rerun alone, on
Linux, with any Playwright args, without the macOS jobs:
```bash
gh workflow run ci.yml -R me-env/la-carte --ref <branch> -f web_e2e_args='--project=chromium -g "study flow"'
gh run watch -R me-env/la-carte "$(gh run list -R me-env/la-carte -w ci.yml -b <branch> -e workflow_dispatch -L 1 --json databaseId -q '.[0].databaseId')"
gh run download -R me-env/la-carte <run id> -p 'screenshots-web-*' -p 'web-e2e-traces-*' -D /tmp/ci-web
```
The args go to `scripts/web-e2e.sh ci …` after a shell-style split (quotes work, nothing is evaluated). The run is
`What changed` (which only reports `web=true`, no diff) and one `Web E2E (Playwright 1/1)` job (a filter could
leave a shard empty, and Playwright fails a run with no tests): no web checks, API, image,
iOS or deploy job. Branches only: on `main` the run fails at once, because a green run of `main` is the base of
`ci/changes.sh` and the CI gate of `testflight.yml`, and a web-E2E-only run must never be either (branch runs are
neither). Concurrency group `ci-web-e2e-only-<ref>`: it never cancels or replaces a full run of that branch, and a
newer web-E2E-only run on the same branch cancels the older one. To test `main`'s code, push it to a branch
(`git push origin main:ci-web-repro`).

## E2E host load

`iOS E2E (live API)` runs four APIs (`scripts/e2e.sh`: seeded, empty, activity, latency, plus the PostHog capture
server; ≈ 190 MB each, idle between requests, no `--reload`) and the simulator on one 3-vCPU, 7 GB runner.
`ci/host-load.sh` samples the runner every 5 s for the whole job (load, CPU %, free / compressed memory, swap,
pageins, swapouts, top 6 processes by CPU with their priority; simulator processes such as `LaCarte`, `SpringBoard`,
`backboardd` show up as host processes). Each sample ends with a `mem MB:` line (RSS per group: the app with its
extensions, the UI test runner, the APIs (Python + their uv parents), the rest of the simulator, xcodebuild, and the
3 largest processes), so app memory growth can be told apart from pressure on the whole runner. The step `Host load`
puts the 10 worst samples on the run's page and copies the log to the artifact (`screenshots-e2e` →
`ci-e2e/logs/host-load.log`). Line up a stall with a test log's `started` time + `t =` offset (UTC on the runner).

Measured 2026-12-03 (before the sampler): E2E passed 16 runs in a row (11 on `xcode-27`) until spec 040 merged
(26bc2e2), then failed 5 of 5 attempts. Each failure is a stall of 1–2 min that slows everything at once: the API
answers in 60–120 s requests it serves in 5–300 ms (`api-empty.log`, server-side time), single XCUITest queries take
30–57 s, a terminate 48 s. Ruled out: the API code and seeding (done 5 min before), uvicorn reload (not used), the
number of APIs (unchanged since 037; idle), concurrent jobs of this repo (attempt 2 of run 47044680116 ran alone and
stalled at the same point). In 2 of 3 runs the stall started right after `testInstantFrame_resume_liveAPI` brought
the app back from ≈ 50 s on the Home screen; the mock shard's 21 s Home wait did not stall. Green runs had 20–25 s
stalls too, which no earlier test was sensitive to. Locally (`scripts/e2e.sh`, 14 CPUs) the 16 tests take 3.9 min
(CI 12–14 min) and the app itself uses 0.7–2 cores in bursts. Bigger runners: not available (the org is on the free
plan; larger runners need GitHub Team and are billed per minute: $0.16/min for macOS XL at its 2023 launch, no free minutes).

2026-12-04 (QA, runs with the sampler): `testInstantFrame_resume_liveAPI` failed 2 of 3 runs because the whole
runner froze: a ≈ 2 min gap in the samples, load 450–680, ≈ 100–250 MB free with heavy pageins, local API requests
of 77–102 s. At the worst sample the top CPU process was `BackgroundShortcutRunner` (90 %, 277 MB). **Choice: retry
a failed E2E test once** (`-retry-tests-on-failure -test-iterations 2`, as the shards; `ci/ui-test.sh` flags a test
that passed only on retry). Not a bigger runner (above: not on the free plan); not a quarantine (the test covers the
resume path, spec 040, and the freeze is the runner's). Pending, owner `qa-validator`: `scripts/e2e.sh` does not pass
extra xcodebuild args through yet, and each live test must be safe to rerun after a partial first try (e.g.
InstantFrame posts a card to the EMPTY API and deletes it at the end; a leftover card would break
`testStudy_emptyDeck_liveAPI`). Until both land, E2E does not retry. The new `mem MB:` lines tell whether the app
or the runner causes the pressure.

2026-12-06 (cicd-lead, the 26 sampled E2E runs of 2026-12-03..06): the simulator's own system services starve the
runner, not this job's concurrency. Inside the job run one simulator (no clones: `UI_POOL_SIZE=1`, `UI_WORKERS=1`),
one `xcodebuild test-without-building` (no build), the four APIs + capture server (≈ 1 % of the sampled CPU) and
the failed-test recording (no encoder in the samples). Load average sits at 400–580 (median per run) in green and red
runs alike, free RAM ≈ 100–160 MB, compressed memory grows from 0.45 to 1.8 GB during the job, and the sampler
itself misses up to 152 s (the VM froze). Of the top-6 CPU samples: `diagnosticd` 30 % (the simulator streams every
system log live), `LaCarte` 22 %, `apsd` 8 %, xcodebuild 3 %, then widget extensions (Health, Fitness, Calendar,
News, Safari), `amsengagementd`, `STExtractionService`, `BackgroundShortcutRunner` and host Spotlight
(`mds_stores` ≈ 250 MB). A fresh iOS 27 boot runs ≈ 290 simulator processes whose RSS sums to ≈ 29 GB on a 7 GB
runner. Bigger runner: checked again, not possible (`gh api orgs/me-env` → plan `free`; the org's hosted-runners API
answers "not supported for this organization").
**Change: a lean E2E simulator.** `SIM_LEAN=1 ci/boot-simulator.sh` (E2E job only) disables and stops 35 launchd
jobs the app never uses (`LEAN_JOBS`: chronod and so every widget extension, push, Health/Fitness, Spotlight, Siri
and Apple Intelligence, News/Weather/Tips/Game Center, Screen Time), right after the boot (≈ 26 s locally, during the
artifact download), and the
job turns off the runner's Spotlight (`mdutil -a -i off`). Measured locally on a fresh iOS 27.0 boot, first 4 min:
291 → 201 simulator processes, 521 → 374 CPU s, 29.1 → 21.0 GB summed RSS (−28 % each). `simctl boot
--disabledJob` has no effect on iOS 27 (the jobs still ran), hence `launchctl disable` + `bootout` after boot; the
simulator refuses `log config` for the system mode, so the live log stream stays. The disables outlive `simctl
erase`, and with 7 more jobs disabled (Watch/Wallet companions, account sync) the next boot never finished: CI only,
on its fresh device. Local check: the 17 live tests passed on a simulator trimmed after boot (all 42 jobs; `CI=1 scripts/e2e.sh`,
7.6 min). Since 2026-12-17 also in every mock shard (see *UI query stalls*). Compare a run's `host-load.log` with the numbers
above before extending it.

## UI query stalls

Symptom: a test fails with `Failed to get matching snapshots: Timed out while evaluating UI query` after taking far
longer than usual: 2026-12-17 `ConnectAIUITests/testConnectAI_listGuidesCopyAndClose_light` 548 s (its `_dark` twin
310 s, run 49943623023), `StationMapUITests/testStationMap_menuNoEdit` 356 s (136 s on its retry, 50000782574),
`SignInUITests/testSignIn_browserSheetStub` 455 s then 428 s on its retry (the retry failed an assertion at
`SignInUITests.swift:169` instead; sent to qa-validator). XCTest asks the app for an accessibility snapshot on each
query; the request times out when the app or the VM is starved. Both runner images and both Xcodes had them, so
the pin (above) removes a variable, not the cause. The cause is the one measured in *E2E host load*: a 3-vCPU, 7 GB
runner with ≈ 290 simulator processes.

In place before: one simulator per runner, no Xcode parallel clones; the keyboard's "slide to type" intro marked
shown; one system-app launch after boot; one retry of a failed test (`-retry-tests-on-failure -test-iterations 2`);
600 s per-test allowance (`scripts/ios-ui-test.sh`); the 36 min deadline. Added 2026-12-17:
- **Lean simulator in every mock shard** (`SIM_LEAN`, the 35 `LEAN_JOBS` E2E has run with since
  2026-12-06: −28 % simulator CPU and RSS; E2E was green in the last 3 full runs of `main`).
  No other UI test class uses widgets, push, Spotlight, Siri, Health or Screen Time (checked in
  `ios/LaCarteUITests` and `LaCarteKit/Sources`: only `WidgetCenter.reloadAllTimelines()`, harmless without
  chronod). `WidgetUITests` drive the in-app gallery (`LA_CARTE_SCREEN=widget`), not the Home Screen, so `widget`
  is lean too: left non-lean on branch run 50025731058, it was that run's only stall
  (`testWidget_galleryForcedThemes`, `WidgetUITests.swift:162`, killed at the 600 s allowance). Smoke stays as it
  was (it builds on its runner).
- **Runner Spotlight off** in the shards (`mdutil -a -i off`), as in E2E.
- Pinned Xcode and runtime, and the toolchain at the top of every summary.

Considered, not done: erasing the simulator between classes (a reboot costs 1–3 min, ≈ 25 classes; the stalls
happen mid-test, not after a dirty state); a lower allowance (stalled tests took 356–548 s, healthy ones up to
511 s, `CardFontUITests/testCardFont_settingsControlsLiveAndRelaunch`: a lower global value would kill healthy
tests; a per-test `executionTimeAllowance` in a test is qa-validator's call); the hardware keyboard (a `simctl boot`
without Simulator.app has none); more iterations (a real failure would cost 3 attempts). Measure the effect with
the `### Test time` of the next full runs (table in *Shards*).

## Runner and Xcode

Every macOS job (`ci.yml`, `ui-only.yml`, `testflight.yml`, `adhoc.yml`) runs on `runs-on: xcode-27`, GitHub's
Xcode 27 image (macOS 27, GA 2026-10, [runner-images#15397](https://github.com/actions/runner-images/issues/15397);
[readme](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)). There is no
`macos-27` label; `macos-26` only has Xcode 26.x, whose iOS 26 SDK App Store Connect flags (ITMS-90725).
**Pinned toolchain** (`ci.yml`, `ui-only.yml`, `renders.yml`): workflow env `XCODE: "27.2"` (setup-xcode
`xcode-version: ${{ env.XCODE }}`) and `OS: 27.2` (simulator runtime; repo variable `CI_IOS_VERSION` overrides it),
so every job of a run builds and tests with the same Xcode and runtime. Why: the `xcode-27` label is served by more
than one image version at once, and `latest-stable` followed the image. On 2026-12-17 runs 49943623023,
49973067050 and 50000782574 each mixed image 20261123.0387.2 (Xcode 27.2, 27B52) and 20261216.0451.1 (Xcode 27.3 RC,
27C47; its slowest shards were 10–25 % slower); the UI build ran on 27.2 and some shards tested it with 27.3. Both
images have Xcode 27.2 and the iOS 27.2 simulators (27.3 has no iOS 27.3 simulator runtime yet), so 27.2 is the pin.
The runner image itself cannot be pinned on GitHub-hosted runners. The image's default `Xcode.app` is 27.1, so keep
the setup-xcode step. **Bump:** when a new Xcode is on every image (check the readme of the image versions the last
runs got), change `XCODE` and `OS` together in the three workflows, and run `ui-only.yml` on a branch first.
`testflight.yml` and `adhoc.yml` (release-engineer) still use `latest-stable`.
Every macOS job runs `ci/toolchain.sh` right after setup-xcode: it prints the runner image (`ImageOS`,
`ImageVersion`), macOS, CPUs, RAM and Xcode (and fails if Xcode is not `XCODE`), and writes them to
`$RUNNER_TEMP/toolchain.txt`; `ci/boot-simulator.sh` adds the runtime it booted (identifier, build, UDID). Both
`ci/summary.sh` modes (failure summary, shard test time) print that file at the top, so a failure or a slow shard
shows its image and toolchain on the run's page.
Simulators: `iPhone 17` on iOS 27.2; the image also has iPhone 17e, 18 Pro, 18 Pro Max, Air.
`testflight.yml` stops before archiving if the iOS SDK is below 27.

**Jobs that never get a runner.** Since 2026-12-25 about half of the `ci.yml` runs had macOS jobs cancelled after
15–60 min in the queue with "The job was not acquired by Runner of type hosted even after multiple attempts", no
runner name and no step (e.g. runs 51817550363, 52133647697, 52184686049 on 3 attempts, 52204821337 with only 2
macOS jobs queued and nothing else running). Checked 2026-12-28: not our setup. The `xcode-27` label is still valid
and unchanged (runner-images README, image 20261216.0451 "Deployed"; no deprecation or rename announcement); the
repo's Actions are enabled; billing shows the macOS minutes fully discounted (public repo, free plan, no spending
limit hit); no other repo of the org was running macOS jobs. Other public repos report the same on `xcode-27` since
early December ([community#215053](https://github.com/orgs/community/discussions/215053), e.g.
[vitruvian-core#5920](https://github.com/VitruvianSoftware/vitruvian-core/issues/5920),
[bible-on-site#4257](https://github.com/bible-on-site/bible-on-site/issues/4257)): GitHub-side xcode-27 capacity,
no status incident. Not fixable by a label: `macos-26` has only Xcode 26 (ITMS-90725 above), `xcode-27-xlarge`
needs a paid plan. Mitigation: `rerun-unacquired.yml` (`workflow_run` on CI, UI tests (selected), TestFlight,
renders, Ad Hoc) waits 5 min, then `ci/rerun-unacquired.sh` re-runs the run's failed jobs, only if one of them has
that annotation and no runner, no job that had a runner failed (`--failed` would re-run a real failure too, so such a
run stays red), the branch has not moved on, and the run is below 3 attempts. GitHub may not fire
`workflow_run` again for an attempt the workflow token started, so count on one automatic re-run; re-run by hand
after that (`gh run rerun <id> --failed`). Dry run on a past run: `ci/rerun-unacquired.sh <run-id> --dry-run`.
`.github/actionlint.yaml` declares the
`xcode-27` label (actionlint 1.7.12 does not know it yet).

## Releasing the app

Tag a commit of `main` whose CI is green and push the tag: `git tag vX.Y.Z origin/main && git push origin vX.Y.Z`.
That runs `testflight.yml` only (`ci.yml` triggers on branches, so no API deploy; `adhoc.yml` is manual). Details:
`release.md` "Releasing a version".

## Path filters

`ci/changes.sh` sorts the changed files (a PR: against its base; a push to `main`: against the newest `main` commit
with a green CI run; manual runs: everything; nightly: nothing when `main`'s HEAD already has a green non-PR run,
else everything; a skipped nightly is a green run of an already green commit, so it never hides a failure):

| Changed | Runs on a PR | Runs on `main` |
|---|---|---|
| only `docs/`, `qa/`, `marketing/`, `.claude/`, `*.md`, `LICENSE`, `.gitignore`, `adhoc.yml`, `ui-only.yml`, `renders.yml` | `What changed` only | `What changed` only (no deploy) |
| also `api/`, `scripts/api-*` | API + web + API image | API + web + API image, UI build + E2E, then deploy |
| also `web/`, `scripts/web-*`, `.dockerignore` | web + API image | web + API image, then deploy (the image contains the web build) |
| also `docker-compose.yml` | API image | API image, then deploy |
| anything else (`ios/`, other `scripts/`, `ci/`, `ci.yml`, …) | everything (unit + API + smoke) | everything |

Any change under `.github/` or `ci/` (or a run that runs everything) also runs `Lint workflows (actionlint)`
(see *Lint*). Unknown paths run everything, so a new top-level file is tested until it is added to a list. A red or cancelled
run never becomes a base, so its changes are tested again by the next run.

## Run one test class on CI

For a test that fails only on CI: *Actions → UI tests (selected) → Run workflow*, or
```bash
gh workflow run ui-only.yml -R me-env/la-carte -f tests="LaCarteUITests/DeckUITests"   # --ref <branch> for a branch
gh run watch -R me-env/la-carte "$(gh run list -R me-env/la-carte -w ui-only.yml -L 1 --json databaseId -q '.[0].databaseId')"
gh run download -R me-env/la-carte <run id> -n screenshots-selected -D /tmp/ci-selected
```
`tests` is space-separated `-only-testing` targets (`LaCarteUITests/<Class>` or `LaCarteUITests/<Class>/<test>`).
One macOS job (`.github/workflows/ui-only.yml`): the same build (`ci/build-ui-tests.sh`), background boot as
`ci.yml`, then only those tests. With `record` (default on) the artifact `screenshots-selected` keeps
every test's recording (`recordings/`) and the runner output (`logs/`). No deploy, no other jobs.

## iOS renders on CI

To see iOS screens without a local simulator: *Actions → iOS renders → Run workflow*, or
```bash
gh workflow run renders.yml -R me-env/la-carte --ref <branch> -f tests="ScreenColorTests/StudyRenders"
gh run watch -R me-env/la-carte "$(gh run list -R me-env/la-carte -w renders.yml -L 1 --json databaseId -q '.[0].databaseId')"
gh run download -R me-env/la-carte <run id> -n renders-ios -D /tmp/renders-ios
```
`tests` (default `ScreenColorTests`) is space-separated LaCarteKit `-only-testing` targets, e.g. `DesignSystemTests/RenderTests`
or one Swift Testing test with its `()`. One macOS job runs `scripts/ios-test.sh --render` on them (what each target
draws: `testing.md`, *Logo*, *Study* and *Widget renders*) and uploads the PNGs as the artifact `renders-ios`, also when a test fails. Not part
of push/PR CI. GitHub runs the `renders.yml` of `--ref`, so a branch cut before it landed needs `main` merged in
first. ScreenColorTests/StudyRenders: ≈ 12 min, 388 PNGs (≈ 37 MB).

## Gates

| What | Gated by | Not gated by |
|---|---|---|
| API deploy (image: API + web app) | `API (docker compose)` green, plus `Web app` when `web/` (or the API) changed, plus `API (ruff + pytest)` and `iOS E2E (live API)` when the API changed, on that exact commit, which is also the head of `main`; only when an image input (`api/`, `web/`, `docker-compose.yml`, `.dockerignore`) changed since the last green run | iOS unit tests and UI shards (the app ships separately, via `testflight.yml`) |
| TestFlight release (`testflight.yml`, on a `vX.Y.Z` tag push) | the tag is `vX.Y.Z`, its commit is on `main` and has a green `ci.yml` run on `main` (re-run the job once CI is green) | anything else: manual runs (`-f version=X.Y.Z`) skip the CI check |
| PR merge | every job of the PR run that its changes need (unit + API + smoke) | the full UI suite (it runs on `main` and nightly) |

**Smoke set** (in `ci.yml`, job `ios-ui-smoke`): core study, deck, settings/setup and refresh flows in light
mode. `qa-validator` owns the list. Keep it under about 10 tests and pick tests that are not flaky.

**Shards** (job `ios-ui`, matrix): whole `XCTestCase` classes, balanced on measured CI durations. Every shard prints
its `### Test time` (minutes per class, retries included; `ci/summary.sh --timing`) on the run's page, and a
`UI shard near its timeout` warning above 30 min of tests (the step times out at 40, the job at 55: download up to
6 min on xcode-27 + boot + tests + upload). At 36 min `ci/ui-test.sh` (`UI_TEST_DEADLINE: 2160`) interrupts the
shard's xcodebuild (SIGINT: it writes the result bundle) and fails the run with an `UI tests stopped at the deadline`
error, so the script still exports screenshots + logs (≈ 20 s) and the job uploads them; a failed shard also uploads
its `xcresult-<shard>` (7 days, open in Xcode). Checked locally (`UI_TEST_DEADLINE=420`, DeckUITests): stopped at
420 s, 49 screenshots + logs exported, the running test reported `Testing was canceled`. Before (backlog 99), the 40 min timeout killed the export and a
timed-out shard kept nothing (46737257204 connect-ai: "No files were found"). The deadline does nothing once
xcodebuild has printed `** TEST EXECUTE SUCCEEDED/FAILED **` (until 2026-12-17 it also fired during the export and
failed a green shard: 50000782574 transit-maps, 16 of 16 tests passed). The `rest` shard runs
`-only-testing:LaCarteUITests` minus every class the other shards name, so a new class runs there without any change.
On that warning, move a class to the smallest named shard (and add it to `rest`'s skips). `MarketingUITests` (demo
frames) never runs on CI. The `*_liveAPI` tests skip in the mock shards and run in E2E.

Why 8 small shards, not 5 (or 6): the free plan runs 5 macOS jobs and unit + E2E hold 2 of them for ≈ 13 min after the
UI build, so shards run in waves (3, then 2, then the rest). Model (shard job = tests + ≈ 2 min xcodebuild + ≈ 5 min
download/boot; 138 min of tests): 5 shards end ≈ +48 min after the build, 6 ≈ +60 (the 6th waits a full wave), 7
≈ +53, 8 ≈ +49 with every shard at ≈ 16–20 min of tests instead of 28–36 (run 46350347974's `deck-settings-study`
took 39 of its 40 min). Cost: ≈ +20 macOS runner-minutes per run (more `download + boot`), so a queued run behind it
waits ≈ 4 min longer.

Per-class times below: minutes of test cases on xcode-27 (retries and stalls included), mean over the shard jobs of
runs 49943623023, 49973067050 and 50000782574 (attempt 1; 2026-12-17, ≈ 366 min of tests in all, ≈ 22.9 per shard).
A class or test split out of its class is named by its tests.

| Shard | Classes: mean min of tests | Shard mean |
|---|---|---|
| notes | Notes without `personCreateEditDelete` 15.1, Refresh 3.3, Transit `studyStrips` 3.9 | 22.3 |
| deck | Deck without `testDeckLabels_*` 21.7, CardFont `study_forest` 0.7 | 22.4 |
| edit-study | StudyEdit 9.7, TapEdit 9.9, LaCarte 2.7 | 22.3 |
| widget | Widget 23.8 | 23.8 |
| study-menu | StudyMenu without `doubleTapNeverOpensFullMenu` 14.8, StudyLengths 7.4 | 22.2 |
| ratings | Ratings 14.9, Deck `testDeckLabels_*` 6.3, StudyMenu `doubleTapNeverOpensFullMenu` 2.2 | 23.4 |
| theme-report | Theme without `forcedSchemesAndBackToSystem` 8.4, Report 16.1 | 24.5 |
| study-logo | StudyAnswerAlign 8.1, StudyMilestones 5.4, Logo 4.3, CardFont `study_light` 3.9, PersonDescription ≈ 2 (estimate, spec 063) | ≈ 23.7 |
| connect-ai-agents | ConnectAI `codingAgentGuidesAndToken_*_{light,dark}` 19.4, Activity 4.9 | 24.3 |
| connect-ai-guides | ConnectAI, the other tests 17.4, CardFont `settingsControlsLiveAndRelaunch` 5.2 | 22.6 |
| settings-tokens | Settings without `testSettings_reminder*` 13.0, AccessTokens 6.4, Transit without `studyStrips` 3.8 | 23.2 |
| settings-reminder | Settings `testSettings_reminder*` 17.0, Study 1.9, Theme `forcedSchemesAndBackToSystem` 4.0 | 22.9 |
| signin-notes | SignIn 16.1 (two stalled attempts in 50000782574; ≈ 11 without), Notes `personCreateEditDelete` 5.5, CardFont `study_dark` 2.4 | 24.0 |
| curves-lines | Curves 9.6, StudyLineBreak 7.5, DeckFilter 7.4 | 24.5 |
| geo-map | GeoMap 14.6 (2027-01-01, see below) | 14.6 |
| place-station-maps | StationMap 10.6 (zoom 3.1), PlaceMap 7.4 (2027-01-01, see below) | 18.0 |
| rest | InstantFrame 11.2, Rerate 7.3, StudyRevealLift 1.4, Launch 1.0, StudyLatency (live only, skips) + any new class | 20.9 |

Each shard job ≈ tests + ≈ 2 min (xcodebuild start, export) + ≈ 6–8 min (setup, download, boot, upload): ≈ 25–33
min. The step stops at 36 min, which leaves ≈ 33 min of test cases. A class's time varies up to 1.5× from run to run
(shared runners: app launches 9–18 s, single queries 10–30 s on bad runs), so the rule is **mean ≤ ≈ 24 min of tests
per shard** (was median ≤ 21 until the suite outgrew 16 × 21 min): its slow run (≤ ≈ 32) still fits under the 36 min
deadline, a retried long test does not always. A class over ≈ 15 min is split by test
(`-only-testing` the moved tests in one shard, `-skip-testing` them where the rest of the class runs). A test burning its 600 s allowance and its retry
does not, by design (it is stopped, its screenshots uploaded).

Why 12 (2026-12-03): one simulator per runner stays (the xcode-27 runner has 3 vCPUs and 7 GB; the slow launches and
queries are CPU starvation on that VM, and a second simulator would make the time-bounded tests worse). The extra 2
shards cost ≈ 2 × 8 = 16 macOS job-minutes (setup + download + boot) per full run, ≈ +3 min wall-clock on the 5 slots;
`rest` stops burning a 42 min job that ended red with 3 classes never run, so the net is ≈ +0–5 min, for a `main`
whose every class runs.

2026-11-25: `rest` had grown to Logo + Notes + StudyEdit + StudyLengths + StudyMilestones + Refresh + Widget
(≈ 48 min of tests) and hit the 40 min step timeout on every run since 2026-11-23 (runs 45137446390, 45165043450,
45398848333, 45608039397; `WidgetUITests`, 12 min on CI, never ran). Rebalanced.
2026-11-26: 029 added `ActivityUITests` and `NotesUITests` grew to ≈ 17 min: `rest` hit the 40 min timeout again (run
45811826958). Notes, Logo and StudyMilestones moved to a 5th shard.
2026-11-30: 5 shards ran 28–36 min of tests (steps 27–39 min; runs 46340463520, 46350347974, 46359689416): split into
8 shards.
2026-12-01: `ConnectAIUITests` (connect-ai merge) landed in `rest` (11.5–22.4 min on macos-26) and took it to
28–43 min: `rest` hit the 40 min step timeout in 46545248012 and 46619299226 (macos-26) and 46632217665 (xcode-27,
where AccessTokens + 1 ConnectAI test alone took 19 min). ConnectAI got its own shard; every shard rebalanced for the
1.25× slower xcode-27 (table above).
2026-12-02: connect-ai still hit the 40 min step timeout (46712499360, 46737257204; 10 min allowance exceeded, then
the retry). QA split its long tests into light/dark (6afb161); they run in `connect-ai-agents` with Activity, the
rest of ConnectAI with Settings (`connect-ai-settings`), edit-settings → `edit-study`, ratings-activity → `ratings`.
2026-12-03: `rest` (the catch-all) had collected every class added since 2026-12-01 (Curves 035, StudyLatency 037,
Rerate 038, Transit 039, InstantFrame 040, StudyLineBreak) on top of SignIn + AccessTokens: ≈ 45 min of tests. It hit
the 36 min deadline on 5 runs in a row (46997957730 a9a9d6c, 47003754273 and 47009366441 26bc2e2, 47035038763 687efac;
Transit and StudyLatency never ran on CI, SignIn rarely finished). The "xcodebuild crash" in 46997957730 is the stack
xcodebuild prints when `ci/ui-test.sh` interrupts it at the deadline (that run's `connect-ai-settings` also hit the
deadline: 32 min of tests). Fix: 12 shards (table above); `widget-lengths` → `widget`, `connect-ai-settings` →
`connect-ai-guides` + `settings-signin`, new `curves-tokens`; `rest` keeps Rerate, InstantFrame, Transit, StudyLatency.
**A new class must move out of `rest` in the feature that adds it** (QA adds it to a shard with room, or asks
cicd-lead): the 30 min warning alone was ignored for two days.
2026-12-03: 041 put all of `CardFontUITests` (≈ 11 min on CI, 12.8 with a retry) in `curves-tokens`, which hit the
36 min deadline in 47089806541 (Curves + AccessTokens alone took 22 min there). Split by test over the three
smallest shards: the Settings test → `ratings`, `study_dark` → `connect-ai-guides`, `study_light` + `study_forest` →
`curves-tokens`.
2026-12-05: 045/046 added DeckFilter (5.5 min on CI) and StudyMenu (15.5, estimated 8) to `widget`: ≈ 42 min of tests,
it hit the 36 min deadline in 47557848118 and 47570263474 (Widget never ran) and ran 32 min in 47555815078.
`settings-signin` (Settings 13 + SignIn 11.5 + TapEdit 5–9.5) hit it in 47555815078 and 47570263474; `deck` (26.2,
31.9 at worst) and `notes` (23.8, 28.5) ran 29.5–34 min steps. The 12 shards held ≈ 285 min of tests (median), ≈ 23.8
per shard: no balance fits the ≤ 22 rule. Fix: 14 shards (table above), Deck and Notes split by test; new
`study-menu`, `settings-signin` → `settings-tokens` + `signin-notes`, `curves-tokens` → `curves-lines`. Cost:
≈ +16 macOS job-minutes per full run (2 × ≈ 8 min setup, download, boot, xcodebuild start), ≈ +4 %, against
shards that burned 36 min and failed the run. Why 14, not 13: 13 averages 21.9 min, no slack at all; 15 (≈ 19)
would cost another 8 job-minutes for no shard over the rule.
2026-12-17: the 16 shards ran 17–30 min of tests (mean, table above); theme-report (30.4), transit-maps (29.3),
curves-lines (25.9), connect-ai-agents (25.3) and study-menu (24.4) were over, settings-reminder (17.0), notes,
rest and settings-tokens had room. Moved: Study + Theme `forcedSchemesAndBackToSystem` → `settings-reminder`;
Transit `studyStrips` → `notes`, the rest of Transit → `settings-tokens`; StudyRevealLift and Launch → `rest`;
StudyMenu `doubleTapNeverOpensFullMenu` → `ratings`. Every shard now 20.9–24.5. A 17th shard would not shorten the
run (5 macOS slots: the suite runs in waves either way) and costs ≈ 8 job-minutes.
2027-01-01: `transit-maps` (GeoMap + PlaceMap + StationMap) outgrew its shard: 39 min job on 3d09814b (run
53128231843, 31.1 min of tests: Geo 14.1, Place 6.4, Station 10.6), then on 22a1c37a (run 53189942994) 23 tests
passed in ≈ 31 min and the deadline stopped `StationMap/testStationMap_zoom` (3.1 min when green). Split by class, not
by raising the deadline: `geo-map` (GeoMap, 14.1–15.1 min) and `place-station-maps` (PlaceMap 6.4–8.3 + StationMap
10.6, ≈ 17–19 min). Both under the 24 min rule; `geo-map` has room for the next map class. Cost: ≈ +8 macOS
job-minutes per full run (one more setup + download + boot).

**Quarantine** (`-skip-testing` in the shard, `ci.yml`). A quarantined test still runs locally and in
`ui-only.yml`; the owner fixes it, then removes the skip.

None.

Not quarantined: `AccessTokensUITests/testAccessTokens_capMessage` exceeded the 600 s allowance in 46664871674
(16 real token creations, still progressing at 600 s, not hung); rewritten with stubs (backlog 98, f20e389) first.

Per-test allowance stays at 600 s (`scripts/ios-ui-test.sh`): each test over it on CI is long by step count, not
hung, and splitting keeps a failing test cheap to retry. connect-ai timed out at 40 min (46664871674) because two
tests each burned ≈ 10 min and were retried, not because the class was slow as a whole.

Released 2026-12-01: `ConnectAIUITests/testConnectAI_codingAgentGuidesAndToken` (over the 600 s allowance in
46664871674; 200 s locally), split into `…_claudeCodeCodex` (108 s locally) and `…_openCodePiVibeCLI` (116 s);
`ConnectAIUITests/testConnectAI_listGuidesCopyAndClose` (`Expected label 'Copied'` in 46619299226 and 46664871674: one
accessibility query outlasted the 2 s "Copied"), now reads "Copied" from screenshots taken right after the tap (Vision
text recognition, no tree query) and allows 30 s for the revert; 177 → 141 s locally (scrolls up, not down, to the app
rows). Released 2026-12-01: `WidgetUITests/testWidget_galleryForestAndForcedThemes` (≈ 690 s on xcode-27, over the 600 s allowance), split into `testWidget_galleryForest` and `testWidget_galleryForcedThemes`. Released 2026-11-27: `DeckUITests/testDeck_addFromDeck` (the app re-requests Front focus until UIKit
really begins editing; spec 002 #6). Released 2026-11-26: `LogoUITests/testStudy_launchShowsFirstCardNoLogo` (one query per check;
limit 2.5 s when `CI` is set, which `scripts/ios-ui-test.sh` passes to the test runner as `TEST_RUNNER_CI`; 1.5 s locally).

**Flaky tests.** The full-suite shards run with `-retry-tests-on-failure -test-iterations 2`: a test that fails
then passes keeps the shard green, and `ci/ui-test.sh` prints a `Flaky UI test (passed on retry)` warning on the
run's summary page. Why: from 2026-11-23 to 25, every full run (≈ 120 tests) had 1–2 failures, each time a different
test, on the same or unrelated commits (Ratings, Report, StudyLengths, Deck, Logo): CI-load timing, not regressions,
and `main` never went green (so `ci/changes.sh` ran the full suite on every push). The owner (`qa-validator` for UI
tests) fixes any test that shows up in those warnings; one that fails both attempts turns the run red as before, and
a test that is red in 2 runs gets quarantined above.

Seen once or twice (not quarantined): `StudyLengthsUITests/testStudyLengths_scrollBarOnRevealOnly` failed once in 5 runs on the
same commit ("no scroll bar flash on revealing a long card"); fixed 2026-11-26: `barPoints` counts frames from the
start of a tap (not after it returns) over 2.5 s. `ReportUITests/testAsk_copiesCardText`
failed twice on 2026-11-23/24 (empty pasteboard), passed since. `ReportUITests/testReport_menuOpensAndCancels` failed
once (run 45706902438, "dialog still shown after Cancel"), passed in the 4 runs before. `RatingsUITests/testRatings_dragReviewFailureThenRetry` failed
once (rerun of 45706902438, '"study.front" Any missing').

**Stall guard** (`scripts/_lock.sh --slots`, dev-velocity's fix for a hung `fseventsd` on the Mac) is off on CI
(`CI` set → `STALL_MIN=0`), like the FSEvents shim. It counts only the CPU of the wrapped command's own process
tree, not the simulator's test processes, so in run 45811826958 it killed `scripts/ios-test.sh` 10 min into
`ScreenColorTests` (which prints nothing until it ends) and the unit job failed with exit 124 and "result bundle
Info.plist does not exist".

## API deploy

Dokploy's auto-deploy is **off** for the API compose service. The job `deploy-api` runs
`ci/deploy-api.sh`:

The image inputs are `api/`, `web/`, `docker-compose.yml` and the root `.dockerignore`: the compose file builds
`api/Dockerfile` from the repo root, and its first stage builds the web app (spec 034).

1. Dokploy builds the head of `main`, not a given commit. If `main` has moved on since this commit, it deploys
   only when the head has the same image inputs (so the image is the tested one); otherwise it skips and the newer
   run deploys. Without this, busy days (a push every few minutes, deploy ≈ 18 min into the run) never deployed
   (run 45071709294 skipped).
2. If the live `/health` build hash already equals this commit's and the image inputs did not change since the
   previous push (`github.event.before`) nor since the last green run (`What changed`'s base, which covers pushes
   whose runs were cancelled), it skips (nothing to deploy). The hash covers only the API's `.py` files, so a
   web-only change is found by the diff, not the hash.
3. `POST $DOKPLOY_URL/api/compose.deploy` with header `x-api-key` and `{"composeId", "title": "CI <sha7>"}`.
   The call only queues the deploy.
4. It polls `GET /api/deployment.allByCompose?composeId=…` until the deployment with that title is `done`
   (fails on `error`/`cancelled`, or after 15 min).
5. It runs `scripts/api-live-check.sh` against the `LA_CARTE_LIVE_URL` secret (never printed) until the public `/health` reports this commit's
   build and `/app/` answers with the web app (fails after 1 min). The web build has no version on the live
   site yet, so after a web-only change this proves the web app is served, not which build: the Dokploy
   deployment's `done` status is what says the new image runs.

Why the API and not the per-service webhook: Dokploy's webhook (`/api/deploy/compose/<token>`) refuses
requests when auto-deploy is off and expects a git-provider push payload.

Retry a failed deploy: *Actions → CI → Run workflow* on `main` (it runs everything, then deploys after E2E).

### One-time setup (manager)

1. **Dokploy** → your project → the API compose service → *General*: turn **Auto Deploy off**. Keep the
   provider on branch `main`.
2. **Dokploy** → *Settings → Profile → API/CLI*: generate an API key. Dokploy keys carry the creating
   user's permissions (no per-service scope). Prefer a member that can only deploy this project.
3. **GitHub** → repo *Settings → Environments* → **New environment `api-prod`**. Under *Deployment branches
   and tags*, choose *Selected branches* → `main`. Then add:
   ```bash
   gh secret   set DOKPLOY_API_KEY    --env api-prod                                  # paste the key
   gh variable set DOKPLOY_URL        --env api-prod --body 'https://<your Dokploy host>'
   gh variable set DOKPLOY_COMPOSE_ID --env api-prod --body '<your compose id>'
   gh secret   set LA_CARTE_LIVE_URL  --env api-prod --body 'https://<your API host>'   # secret: masked in logs
   ```
   Without these values the job prints a notice and skips (forks).
4. **Before `release-accounts` (accounts, spec 030; encryption, spec 032a) merges:** set the Dokploy env from
   the upgrade checklist in `docs/deploy.md` (the one list; a setting reaches the container only if
   `docker-compose.yml` lists it). A missing required value makes the API refuse to start, so the deploy job
   fails at step 5 and prod stays down until it is set. `/health` stays public (no bearer), so
   `scripts/api-live-check.sh` and the deploy check need no token. CI's image check boots the API through
   `docker-compose.yml` with throwaway values (https public URL, random DB key, owner email, token) and calls
   `/health` and `/me`, so a compose mistake fails CI, not the deploy. A setting it does not pass gets the
   compose file's default. It also checks the image holds `/app/web/index.html` and no `node_modules`, and that
   `/app/` answers with the web app (spec 034 A13).
5. **Repo-root build context (spec 034).** Nothing changes in Dokploy: it clones the repo and runs the compose
   file at *Compose Path* `./docker-compose.yml`, whose `build.context: .` is the repo root (Compose resolves it
   against the compose file's folder), and the root `.dockerignore` keeps the context to `api/` + `web/` sources.
   Check on the first deploy of the web app: *Compose Path* is still `./docker-compose.yml`, the deployment log
   shows the `web` stage (`npm ci`, `vite build`), and the server has room for it (Node image ≈ 80 MB, one
   `npm ci` per deploy).

## Rollback

One step, through the same gate: `git revert <bad sha> && git push`. CI tests the revert, then deploys it
(about 5 min). Dokploy has no documented "redeploy a previous deployment" for compose services, and with
auto-deploy off it always builds the head of `main`. The revert is the rollback.

The deck itself lives in the `la-carte-data` volume. Deploys normally leave it alone, but a start can migrate
it: the accounts release's first start encrypts the database (032a) and migrates it (030a), and the old code
can't open the result. So reverting that release alone is not a rollback: follow the rollback subsection in
`docs/deploy.md` (restore `la-carte.db.pre-032-*.bak`, then revert). Data written since the deploy is lost, and
it is only possible while that `.bak` still exists. Restoring data in general is covered in `deploy.md` →
Backups.

## Expected timings

| Run | Before (run 45032373007, 2026-11-22) | After (run 45037833157) |
|---|---|---|
| PR | unit 13 min; smoke ≈ 15 min build + boot + tests | unit 9.3–10.5 min; smoke ≈ 7 min build (boot overlapped) + tests: to be measured on the next PR |
| push to main, iOS | 43 min (4 shards of 27–32 min: boot 3–4.5, build ≈ 15, tests 8–10; E2E after unit, 30 min). 8 classes (≈ 50 tests) never ran | UI build 6.8 min once; shards (download 2.3 + boot wait ≈ 1–3 + tests 16–20) 21–27 min, E2E 13.9 min (done at +21); iOS done at ≈ +38 min with all classes (≈ 95 mock tests instead of 45) |
| API live after push to main | ~5 min, only after API tests pass | ≈ 19 min after the run starts (run 45071709294): also gated on E2E (2026-11-22, path filters) |

Web app (2026-11-30, spec 034): `scripts/web-test.sh` takes ≈ 4 s locally with `node_modules` present; on CI
add Node setup + `npm ci` from the npm cache. `API (docker compose)` was 23–27 s (runs 46402479433, 46411867687)
and now also pulls `node:26-trixie-slim` and runs `npm ci` + `vite build` in the image: to be measured on the
first runs. Both run on ubuntu next to the iOS jobs, so PR and deploy wall-clock should not move (deploy stays
gated on E2E for API changes; a web-only change deploys right after the web and image jobs).

Path filters (2026-11-22): before, 15 of the 18 pushes to `main` between 18:06 and 20:42 UTC were cancelled while
waiting, and the last full run (45058790864) waited 40 min for the slot, then took 45 min.
Of the 136 commits on 2026-11-22, 36 were docs-only (now ≈ 1 min), 7 API-only (≈ 19 min: UI build + E2E, no
shards or unit) and 93 touched the app (full run). A waiting run covers the union since the last green run, so
most runs stay full: the filters mainly stop docs pushes from holding the slot; the real cost is the 45 min full run.

Before: every UI job built the app itself at `-jobs 1`. Test steps have timeouts (shard 40, E2E 30, smoke 20 min;
unit and build jobs 30): a hung test held a shard for over 50 min (and main's run queue behind it).
Next levers: the unit job (≈ 22 min, ≈ 14 of them `ScreenColorTests`; it holds a macOS slot the 4th/5th shards wait
for), the artifact download (2.3 min for 224 MB), caching SwiftPM/DerivedData for the PR build.

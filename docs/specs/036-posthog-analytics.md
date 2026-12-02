# 036 — PostHog: server logs, usage counts, web page views, MCP tool usage

Status: ready
Owners: api-engineer (036a) ∥ web-engineer (036b, codes against the contract below) → code-reviewer →
qa-validator; secrets-guard before the push; the manager shows the new `/privacy` text to the user before deploy.
iOS screens are a later spec (backlog #89), not in the 1.0.0 build.
Depends on: nothing in flight. Touches `api/` (new `analytics.py`, `config.py`, `app.py`, `mcp_server.py`, `rest.py`,
`oauth.py`, `site.py`/`site/privacy.html`, `webapp.py`), `web/` (new `src/lib/analytics.ts`, `main.ts`, `api.ts`,
`types.ts`), `docker-compose.yml`, `docs/deploy.md`.
Amends: 030h (decision 1 "no analytics" and the privacy text), 029 decision 2 ("no third-party SDK" stays true for
the app's activity log; analytics are separate), 034 (the `/app` CSP's `connect-src`).
Design reference: none (no visible change except `/privacy`).

## Goal
The developer sees how la-carte is used without ever seeing a card: reviews per day, sign-ins by provider, notes
added, page views of the site and the web app, web vitals, server logs, and which MCP tools agents call (how often,
how fast, how often they fail and on which argument, from which client), to improve the tool descriptions.
Everything goes to PostHog's EU cloud. Nothing is sent when the key is unset (dev, tests, CI).

## User stories
- As the developer, I open PostHog and see reviews per day, sign-ins by provider and notes added, split by source.
- As the developer, I see which MCP tools Claude, ChatGPT or Vibe call, their error rate and latency, and which
  argument fails validation most, then fix that tool's description.
- As the developer, I search the server's logs in PostHog instead of the Dokploy console.
- As a user, I read in `/privacy` exactly what is counted, and nothing I write in a card ever leaves for PostHog.

## Research (2026-12-01, read-only)
- PostHog account: one EU organization (`https://eu.i.posthog.com`), one project already used by another app of the
  owner; IP anonymization on, session recording off, autocapture allowed, heatmaps on, cookieless server hash off.
  Logs, MCP analytics, LLM analytics, error tracking and product analytics are available.
- MCP Analytics' Python SDK (`posthog.mcp`, `posthog>=8`, beta) captures `$mcp_parameters` and `$mcp_response` (card
  text) with no switch to stop it (only a `before_send` that removes them afterwards), adds a `context` argument to
  every tool schema by default, and links tool calls to the client through `Mcp-Session-Id`, which our stateless
  `/mcp` doesn't keep. Docs: posthog.com/docs/mcp-analytics (installation/python, events, privacy).
- Logs: GA, OpenTelemetry OTLP over HTTP to `<host>/i/v1/logs` with `Authorization: Bearer <project key>`; 10 GB a
  month free, 14 days retention (posthog.com/docs/logs/installation/python, /pricing). The EU URL is the US path on
  the EU host: api-engineer confirms it on the first deploy.
- posthog-js `cookieless_mode: 'always'` stores nothing on the device and needs no banner per PostHog's guidance
  (posthog.com/tutorials/cookieless-tracking); it requires the project setting "cookieless tracking" on.

## Decisions
1. **Reuse the existing PostHog EU project** (user decision 2026-12-01, replacing a separate "la-carte" project).
   It is shared with another app of the owner, so everything la-carte sends carries `app: "la-carte"`: server events
   (a property), web events (added in `before_send`) and log records (an OTLP resource attribute, next to
   `service.name: "la-carte-api"`). Filter every insight and dashboard on it. Project-level settings are shared:
   la-carte's own privacy comes from its client options (decision 8) and server code, not from the project.
2. **Config.** `LA_CARTE_POSTHOG_KEY` (the project key, `phc_…`) and `LA_CARTE_POSTHOG_HOST` (default
   `https://eu.i.posthog.com`). Key unset or empty: no PostHog client is created, no log exporter is attached, no
   page or tool call is counted, `GET /analytics/config` answers `{"posthog": null}`. Both go through
   `docker-compose.yml` with empty defaults and into `docs/deploy.md`. The key is only in Dokploy's env, never in the
   repo (decision 12). One switch: key set = logs + events + web on.
3. **Identity: anonymized, no person profiles.** The owner's App Store label declares anonymized data used to
   improve the app, no tracking (user decision 2026-12-01), so a stable hash of the user id (pseudonymous, relinkable
   by us) is not enough. API events use `distinct_id = HMAC-SHA256(daily_salt, str(user_id)).hexdigest()[:32]`,
   where `daily_salt` is 32 random bytes held in memory only, replaced at each UTC midnight (and at each restart),
   never stored or logged. So events of one user group within a UTC day (daily active users, reviews per user per
   day) but can't be tied to an account or across days, by PostHog or by us once the salt is gone. The email is never
   hashed or sent. Every server event has `process_person_profile: False` (no person records). Site page views use a
   fresh random UUID per event. The web app is anonymous (cookieless, no `identify`). Nothing is deleted on
   `DELETE /me`: nothing in PostHog can be tied to the account.
4. **No card text, ever: allowlisted properties only.** Server events are built in one module
   (`api/src/la_carte_api/analytics.py`) from enums, counts, durations, anonymized ids (decision 3) and names of tools, fields and
   errors. Never: field values, card or note text, photo URLs, search queries, report comments, feedback text, tool
   arguments or results, exception messages, emails, tokens, client IPs, query strings.
5. **API events** (`analytics.py`, sent through `posthog` Python, background thread, flushed on shutdown):

   | Event | When | Properties |
   |---|---|---|
   | `review_rated` | a rating is stored (REST `POST /cards/{id}/review`, MCP `review_card`) | `rating` (`again`…`easy`), `source`, `has_confidence` |
   | `notes_added` | notes are created (REST `POST /notes`, MCP `add_notes`), once per request | `count` (notes created), `cards` (cards created), `skipped` (duplicates), `types` (`["basic","person"]` present), `source` |
   | `signed_in` | a sign-in completes (`/oauth/callback`, `POST /oauth/apple`) | `provider` (`apple`\|`google`\|`fake`), `client` (`ios`\|`web`\|`agent`), `new_account` |
   | `account_deleted` | `DELETE /me` succeeds | `provider` (sent before the row is gone) |
   | `$pageview` | `GET` of a site page (decision 7) | `$current_url` (`<public_url><path>`), `$pathname`, `$host`, `$referrer` (the Referer's origin only, external origins only) |
   | `$mcp_tool_call` | every MCP tool call (decision 6) | see decision 6 |

   `source` is `ios` / `web` (first-party client ids), `mcp` (an MCP call), `token` (REST with a personal access
   token). Capture never raises and never blocks a request (PostHog's queue; errors logged as the exception type).
6. **MCP tool usage: our own event, not the beta SDK.** The SDK would read card text in our process, change our tool
   schemas and lose the client on stateless HTTP. Instead `build_mcp` uses a small `MCPServer` subclass whose
   `call_tool(name, arguments, context)` times the call and emits `$mcp_tool_call` (PostHog's event name and property
   names, so its MCP views can read them) with:
   `$mcp_tool_name`, `$mcp_duration_ms`, `$mcp_is_error`, `$mcp_error_type` (the exception class: `ToolError`,
   `ValidationError`, `NotFound`, `InvalidNote`…, or the unknown-tool case `UnknownTool`), `$mcp_error_fields` (for
   argument validation errors only: each error's `loc` path with list indexes as `*` and its `type`, e.g.
   `["notes.*.fields: missing"]`, never `input` or `msg`), `$mcp_client_name` (the OAuth client's DCR `client_name`,
   e.g. "Claude", cached per `client_id`, at most 60 chars; a personal access token: `personal token`),
   `$mcp_user_agent` (the first product token of `User-Agent`, e.g. `claude-code/2.1.3`, at most 60 chars), `auth`
   (`oauth`\|`token`). The call's result or exception is passed through unchanged. Prompts are not counted (backlog).
   If PostHog's MCP analytics view needs `$mcp_source: "posthog_mcp_analytics"` to list them, api-engineer adds it;
   otherwise a plain insight on `$mcp_tool_call` does the job.
7. **Site page views are counted server-side, no JavaScript.** `/`, `/privacy`, `/support`, `/connect` and
   `/connect/<slug>` stay script-free (030h) and cookie-free: their `GET` handler queues a `$pageview` (decision 5).
   Not counted: `HEAD`, a `User-Agent` matching `bot|crawl|spider|preview|monitor` (case-insensitive), `/site/*`,
   icons, `/health`. This counts views per page and referrers, not unique visitors.
8. **Web app (`/app`): posthog-js, cookieless, page views + web vitals only.** At start the app fetches
   `GET /analytics/config`; `{"posthog": null}` or a failed fetch: posthog-js is never initialised. Otherwise it is
   initialised with: `api_host: host`, `cookieless_mode: 'always'`, `persistence: 'memory'`, `autocapture: false`,
   `capture_pageview: 'history_change'`, `capture_pageleave: false`, `disable_session_recording: true`,
   `enable_heatmaps: false`, `capture_exceptions: false`, `capture_dead_clicks: false`, `disable_surveys: true`,
   `person_profiles: 'never'`, `capture_performance: { web_vitals: true, network_timing: false,
   web_vitals_attribution: false }` (network timing would send URLs with search queries; attribution would name the
   page element behind a slow metric), `disable_external_dependency_loading: true` (no script from PostHog's CDN;
   web-engineer bundles the web-vitals extension if it is not in the main bundle), `advanced_disable_flags: true`,
   `disable_product_tours: true`, `disable_conversations: true`, `disable_web_experiments: true` (these requests
   skip `before_send`: `/flags` carries the initial URL and referrer as person properties, remote config and product
   tours hang off it, conversations send the current URL; we use none of them), and a `before_send` that (a)
   adds `app: "la-carte"`, (b) rewrites every URL-valued property (`$current_url`, `$pathname`, `$referrer`,
   `$initial_*`, `$prev_pageview_*`, web vitals' URLs) to origin + the route template without query or hash
   (`/app/cards/<id>` → `/app/cards/:id`; `/app/callback?code=…` → `/app/callback`), and (c) drops any event that is
   not `$pageview` or `$web_vitals`. posthog-js is imported lazily (dynamic `import()`), so a disabled install loads
   none of it. No `identify`, no element of the study card or editor is ever read.
9. **`/app` CSP**: when the key is set, `connect-src 'self' <host>` (the configured host's origin); unset: unchanged.
   No reverse proxy for now (backlog): some ad blockers will drop web events, which is acceptable.
10. **Server logs to PostHog Logs (OpenTelemetry).** When the key is set, `create_app` attaches an OTLP log handler
    (`opentelemetry-sdk` + `opentelemetry-exporter-otlp-proto-http`, `BatchLogRecordProcessor`) for the loggers
    `la_carte_api` and `uvicorn.error` at INFO and above, with resource `service.name=la-carte-api`. Not
    `uvicorn.access` (since spec 037: its raw paths hold card ids; the `la_carte_api.http` line carries the same
    requests as route templates); it stays on stdout. stdout logging stays as today (Dokploy). A filter on that
    handler only: an exception is exported as its type and stack frames (file, line, function), **never its
    message or locals** (a pydantic or SQL error message can hold card text). The handler is flushed on shutdown.
    Today's log calls already log only types and counts (checked 2026-12-01); new log calls keep that rule
    (`docs/architecture.md`).
11. **Session replay: off** (project setting off, `disable_session_recording: true`). Not masked-on: the app is
    nothing but card text, so masking would leave nothing useful. **No cookie banner**: no analytics cookie or
    storage (cookieless + memory), site pages count server-side; the only cookie stays `lc_web` (sign-in).
12. **Secrets.** The `phc_` project key is write-only and shipped to browsers, so not secret, but it stays out of
    the repo (env only, read at runtime by the web app). Tests use `phc_test`. A personal API key (`phx_…`) is a
    secret and is never needed by the app. secrets-guard: block any `phc_` or `phx_` value other than `phc_test`
    (manager routes this rule to instructions-keeper for `.claude/agents/secrets-guard.md`).

## API / MCP changes
- `GET /analytics/config` (public, no token, `Cache-Control: public, max-age=300`):
  `{"posthog": {"key": "phc_…", "host": "https://eu.i.posthog.com"}}` or `{"posthog": null}`. Added to
  `PUBLIC_PATHS` and the REST table in `docs/architecture.md`. Consumed by the web app only for now: the iOS
  `APIClient` + `DecodingTests` get it in the iOS spec (#89), when the app reads it (deliberate exception to "all
  sides in the same feature": no unused client code).
- New settings `posthog_key: str | None`, `posthog_host: str = "https://eu.i.posthog.com"`.
- New dependencies: `posthog` (8.x), `opentelemetry-sdk`, `opentelemetry-exporter-otlp-proto-http`.
- MCP: no tool, schema or description change (the subclass only observes).
- `web/src/lib/types.ts` (`AnalyticsConfig`), `api.ts` (`analyticsConfig()`), `web/tests/decoding.test.ts`.

## Privacy page (`site/privacy.html`, amends 030h's text)
Replace "There are no ads, no tracking and no third-party analytics." with:
> There are no ads and no tracking.
>
> **Usage statistics and server logs.** To see how la-carte is used and fix problems, we send PostHog, an analytics
> service hosted in the EU, counts of what happens: a card rated (and how), notes added (how many, never what),
> sign-ins (Apple or Google), pages viewed on this site and in the web app, how fast the web app loads, and which
> tools AI agents call, how long they take and whether they fail. These events are anonymized: they carry a code
> that changes every day and can't be traced back to your account, never your email, and never contain card text,
> notes, photo links, searches or what agents send or receive. The server's technical logs go there too, without card text, emails or tokens. The web app sets no
> cookie and stores nothing for statistics, and nothing records your screen. PostHog deletes the logs after 14
> days.

In "Who can see it", after "Google and Apple are used only to sign you in.": "PostHog processes the usage
statistics and logs above for us, in the EU." In "How long": add "usage statistics as above." The "Last updated"
date becomes the deploy date.

## App Store privacy label
Already declared by the owner (anonymized logs, metrics, analytics and crashes, used to improve the app, no
tracking): no App Store Connect action. This spec stays inside it: anonymized ids (decision 3), app improvement only,
nothing shared for ads or combined with third-party data. Any later change that would need a stable per-user id,
identity linking or tracking needs the owner's label change first. The iOS spec (#89) aligns
`ios/LaCarte/PrivacyInfo.xcprivacy` with the label in the first build after 1.0.0.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | Key unset: no PostHog client and no OTLP handler exist after `create_app`; a full flow (sign in, add notes, review, MCP calls, site pages, `DELETE /me`) makes no request to any PostHog host (network calls to it fail the test); `GET /analytics/config` → `{"posthog": null}` | pytest |
| 2 | Key `phc_test`: `GET /analytics/config` → `{"posthog": {"key": "phc_test", "host": "https://eu.i.posthog.com"}}` without a token; `LA_CARTE_POSTHOG_HOST` overrides the host | pytest |
| 3 | Key set, a recording fake client: a REST review emits one `review_rated` (`rating`, `source: ios` with the iOS client's token, `has_confidence`); an MCP `review_card` emits `source: mcp`; a PAT REST review `source: token` | pytest |
| 4 | `POST /notes` / MCP `add_notes` of 2 basic notes (one a duplicate) emit one `notes_added` with `count: 1`, `cards: 2`, `skipped: 1`, `types: ["basic"]` | pytest |
| 5 | Sign-in via the fake provider (web flow) emits `signed_in` with `provider: fake`, `client: web`, `new_account: true`, then `false` on the second sign-in; `DELETE /me` emits `account_deleted` | pytest |
| 6 | Two events of one user on the same UTC day share a `distinct_id`; after the salt rotates (injected clock or a test hook) they differ; the id never equals or contains the user id or `sha256(user_id)`; two users differ; page views get a random UUID; every event has `process_person_profile: False` and `app: "la-carte"` | pytest |
| 7 | **No card text**: a flow whose note fields, photo URL, search query, report comment and feedback hold the sentinel `ZEBRA-7-SENTINEL`, with one MCP call failing validation on that value and one logged exception whose message holds it, produces events and exported log records (JSON-dumped) without the sentinel, the fake user's email, any bearer token or any `?` query | pytest |
| 8 | `$mcp_tool_call`: a successful `find_notes` has `$mcp_tool_name`, `$mcp_duration_ms` ≥ 0, `$mcp_is_error: false`, `$mcp_client_name` (the DCR `client_name` for an OAuth token, `personal token` for a PAT), `$mcp_user_agent`, `auth`; an `add_notes` call missing `fields` has `$mcp_is_error: true`, `$mcp_error_type`, `$mcp_error_fields` containing `notes.*.fields: missing`; an unknown note id gives `$mcp_error_type: NotFound`; the tool's reply or error to the client is byte-for-byte what it is with the key unset; no `$mcp_parameters` or `$mcp_response` property exists | pytest |
| 9 | `GET /`, `/privacy`, `/support`, `/connect`, `/connect/claude` each emit one `$pageview` with the path; a `Referer` from another site keeps its origin only; `HEAD`, a `Googlebot` UA and `/site/site.css` emit none; the pages' HTML is unchanged (no `<script>` added) | pytest |
| 10 | Key set: `/app` responses' CSP has `connect-src 'self' https://eu.i.posthog.com`; unset: exactly the 034 CSP | pytest |
| 11 | Log export: an INFO log of `la_carte_api` reaches the exporter (in-memory exporter in tests) with `service.name=la-carte-api`; an exception record carries its type and frames, not its message | pytest |
| 12 | `/privacy` contains "PostHog", "hosted in the EU", "anonymized", "never contain card text", "sets no cookie", "14 days" and no longer "no third-party analytics" | pytest |
| 13 | Web: config `{"posthog": null}` or a failed fetch → posthog-js is never imported or initialised | vitest |
| 14 | Web: with a config, `init` gets exactly decision 8's privacy options (`cookieless_mode: 'always'`, `persistence: 'memory'`, `autocapture: false`, `disable_session_recording: true`, `person_profiles: 'never'`, `network_timing: false`, …) and the config's key and host | vitest |
| 15 | Web: `before_send` maps `https://x/app/cards/3f2…?q=a#b` → `https://x/app/cards/:id`, `/app/callback?code=c&state=s` → `/app/callback`, `/app/settings/tokens` unchanged; drops an `$autocapture` or `$exception` event; adds `app` | vitest |
| 16 | E2E with key `phc_test` and host `https://posthog.invalid` (requests intercepted): opening `/app`, studying a card, searching and editing a note sends `$pageview`s whose URLs are route templates, no request body contains the deck's card text or the search query, and no cookie or `localStorage`/`sessionStorage` key starting with `ph_` exists | UI (Playwright) |
| 17 | E2E with the key unset: no request to any PostHog host while using `/app` | UI (Playwright) |
| 18 | After deploy (manager with the owner): PostHog "la-carte" shows `$pageview` for `/` and `/app`, a `review_rated`, a `$mcp_tool_call` from a real agent with its client name, and server logs; the EU logs URL works | manual |

## Screens & states
No new screen. QA captures `web-privacy` (iPhone width + desktop, light + dark) after the text change.

## TCA shape (iOS)
None in this spec (backlog #89).

## Accessibility identifiers
None.

## Owner actions (later; the build ships without keys, user decision 2026-12-01)
1. In the existing EU project (decision 1): Web analytics → **enable cookieless tracking** (required by
   `cookieless_mode: 'always'`); logs retention 14 days (the privacy text). Session replay, heatmaps and autocapture
   stay as the other app needs them: la-carte's client options turn them off for its own pages.
2. Put `LA_CARTE_POSTHOG_KEY=<the project's phc_ key>` (and `LA_CARTE_POSTHOG_HOST` only if not the EU default) in
   Dokploy. Then AC 18.

## Phases (both start now, in parallel worktrees; no key needed anywhere)
- **036a, api-engineer** (`api/**`, `docker-compose.yml`, `docs/deploy.md`): settings + `GET /analytics/config` +
  the `/app` CSP first (the web contract), then events, the MCP subclass, site page views, log export, the privacy
  text. Every test runs with a fake recording client / in-memory exporter; the real client is only built when the key
  is set.
- **036b, web-engineer** (`web/**` except `e2e/`): `analytics.ts` against the contract above, mocked config in
  vitest. No API needed to start.
- **QA** (qa-validator) after both merge: AC 16 with `phc_test` + an intercepted fake host, AC 17 unset.
- **Deploy with the key unset**: a no-op in production (`{"posthog": null}`, no exporter, `/privacy` text live but
  accurate as soon as the key is added; the manager shows the text to the user first). The owner actions above turn
  it on later, with no code change.
- **iOS** (#89, ios-engineer): a later spec, after 1.0.0 is approved.

## Out of scope
- iOS SDK and screen views (#89, after 1.0.0 is approved); session replay; heatmaps; autocapture; surveys; feature
  flags; experiments; error tracking (`$exception`) beyond the logs; LLM analytics (`$ai_*`).
- MCP prompt usage, `$mcp_initialize` / `tools/list` events (stateless `/mcp`), the beta `posthog.mcp` SDK.
- A reverse proxy for web events (backlog #90), unique visitors on the site pages, linking web and API identities.
- Dashboards: built in PostHog by the manager after deploy (no code), with the owner's OK.

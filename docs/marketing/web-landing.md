# Web pages copy and media (spec 030h)

Owner: marketing. The words and media for `/`, `/support` and `/privacy`; design-lead's note in
`docs/specs/030h-web-landing-privacy.md` decides the look, api-engineer builds the HTML from this file.
Placeholders are the spec's (`{{support_email}}`, `{{app_store_url}}`, `{{operator}}`) with their
`<!-- if … -->…<!-- end -->` blocks; nothing else here is a variable. The visible name follows the brand kit:
**la carte**, lowercase, no hyphen (the repo and package keep `la-carte`).

## Media (`api/src/la_carte_api/site/media/`)

Since 2026-12-07 the page shows the same content as the approved App Store set (`app-store-media.md`): cut from its
App Preview and screenshots, not re-recorded.

| File | Size | What |
|---|---|---|
| `app-demo-dark.mp4` | 600×1304, 13 s, 285 kB | H.264, no audio, faststart, loops: the App Preview without its sign-in tail. petrichor revealed and swiped to Got it, Ada Lovelace's portrait revealed and swiped, Châtelet on metro line 1 revealed in the strip and rated Got it, "All caught up" with the logo (2.5 s), back to petrichor through the bare background |
| `app-demo-dark-poster.webp` | 600×1304, 5 kB | The video's first frame (petrichor, "Show answer", 3 to review) |
| `person-dark.webp` | 600×1304, 31 kB | App Store shot 2 without its frame: Hermann Ebbinghaus revealed, "Discovered the forgetting curve", Forgot / Got it |
| `metro-dark.webp` | 600×1304, 32 kB | Spec 049 map card, framed and unframed like App Store shot 3 (2026-12-10): a small map of central Paris around Châtelet (lines 1, 4, 7, 11, 14 and their neighbours, the Seine, Louvre, Sainte-Chapelle), the centre station a large ring with no name, "?" under the map, "Show answer". No credit on the card (049 decision 17); see "Map credit" below |
| `widget-{light,dark}.webp` | 510×510, 8–9 kB each | The small widget: "8 to review", 9-day streak (2026-11-28; the App Store set has no widget) |

**App Store set now light (2026-12-17).** The landing keeps this dark cut: it already shows current screens (the
person card and the 049 station map), so it is not stale. `build-web-media.py` reads the dark 2026-12-05 set on the
SSD (`<ssd>/la-carte/marketing/app-store-dark/`), not the new light out_dir: moving the page to the light set means
light file names in the page template (api-engineer) and a scheme switch in the builder, one change.

**One scheme.** The App Store set existed in dark only, so the page shows the dark demo and screens in both schemes,
one file each: on the light page they read as a phone, like Apple's own product pages. Only the widget keeps a light
and a dark file. A light version would need a light run of `testAppStorePreview` / `testMarketing_5_appStore` (both
dark-only today).

Screens are 2x for a 300 px wide phone, plain rectangles with the status bar painted over (no device frame, no
transparency): CSS rounds them, 12% of their width per the brand kit. The App Store frame's rounded corners and edge
are filled with the screen's own background, so only the CSS radius shows. The widget is square; its corners are its
own surface colour, round them like an iOS small widget (≈ 13% of its width). All media on the page: ~0.35 MB.

No agent video yet: Video B (`agent-video.md`) was never recorded (it needs VHS and a demo Claude Code profile).
Until it exists, the "any AI agent" line stands on its own, with no media.

Reproduce: build the App Store set first (`app-store-media.md`, "Reproduce": its out_dir is on the external SSD or
in a scratch folder, never in git), then:

```bash
uv run marketing/build-web-media.py <app_store_out_dir>   # reads app-preview-6.9.mp4, iphone-6.9-2-person.png, iphone-6.9-3-metro.png
```

**Metro still, until the App Store set has a map shot.** The set on the SSD (2026-12-05) predates spec 049 and
`testMarketing_5_appStore` still shoots the strip (`mock-transit` has no map card), so `metro-dark.webp` comes from
the dark `study-map-front` of `StationMapUITests/testStationMap_study` (`mock-station-map`), run on the iPhone 17 Pro
Max (`SIMULATOR="iPhone 17 Pro Max" scripts/ios-ui-test.sh <run> -only-testing:LaCarteUITests/StationMapUITests/testStationMap_study`):
that PNG goes through build-app-store's `framed()` as shot 3 ("Learn the metro, stop by stop"), then
build-web-media's `unframed()` + `save()`, both imported from a scratch script (not in git). Once the marketing test
shoots the map, the plain command above replaces this.

**Map credit.** The landing shows the map as a static image with no menu, so the app's long-press credit (049
decision 17) is not reachable from it: the page carries "© OpenStreetMap contributors" (the short form the OSMF guidelines accept) under the metro
screenshot's caption, linking `https://www.openstreetmap.org/copyright` (ODbL 4.3; OSMF attribution guidelines: in the vicinity,
no interaction needed).

The video's cut is found in the preview itself (its last still run is the sign-in screen, the 0.27 s fade before it is
build-app-store's seam), so a new preview with other timings needs no edit here.

## Landing (`/`)

- `<title>`: la carte: minimalist flashcards for iPhone
- `<meta name="description">`: One deck of flashcards with spaced repetition. Any AI agent can add cards to it.
- Icon `alt`: (empty: the name follows it) `alt=""`
- `h1`: la carte
- Tagline: Minimalist flashcards for iPhone
- Badge: `alt="Download on the App Store"`, links `{{app_store_url}}`. Unset: the text link "Join the beta on
  TestFlight" (`#testflight-link`, `data-attr="testflight_clicked"`) to `{{testflight_url}}`
  (`LA_CARTE_TESTFLIGHT_URL`, only an `https://testflight.apple.com/join/<code>` link); neither: "Coming soon to
  the App Store"
- Demo video `aria-label`: "la carte in use: a word, a person and a metro station, each revealed with a tap and rated
  Got it, until All caught up"
- Demo Reduce Motion still `alt`: "A single word, petrichor, alone on the screen"
- Screenshots (`alt`), in this order, with an optional one-line caption under each:
  1. person (caption: Put names to faces): "A person card, revealed: a portrait of Hermann Ebbinghaus, “Discovered the forgetting curve”, and the
     Forgot and Got it buttons"
  2. metro: "A metro card: a small map of central Paris with its metro lines and nearby stations, the station at
     the centre left unnamed, a question mark under the map" · caption: Learn the metro · credit: © OpenStreetMap contributors
  3. widget: "The small Home Screen widget: 8 to review, and a 9-day streak shown as a grid of dots" · caption: Your
     streak on the Home Screen
- Three lines (bold lead, then the line):
  - **One deck.** Words, facts, people and metro stations, one card at a time.
  - **Spaced repetition.** Each card comes back just before you'd forget it.
  - **Your AI agent can add cards.** Ask Claude or any MCP agent: "add these to my deck."
- Footer: Privacy · Support · © la carte

### Layout (design-lead, 2026-12-10)

The look is design-lead's (`docs/design-system.md`, "Web"); these are the rules the copy and media must fit.

| Width | Layout |
|---|---|
| ≤ 480 (390 reference) | One centred column: icon, title, tagline, the TestFlight link as a filled pill (centred, auto width) with "Or use it in your browser" under it, then the demo phone (78% wide, 340 max); person and metro side by side, the widget under them (its caption may be wider than it, one line); the three lines stacked, centred; "How it works"; footer |
| 481–959 (768) | The same column, 640 max |
| ≥ 960 (1280, 1440+) | One 960 px frame, centred, cut into three equal columns (56 px gaps) that every section shares. **Hero:** copy over columns 1–2 (icon 80, title 60 px, tagline 22, then one action row: the TestFlight pill, or the App Store badge, with "Or use it in your browser" beside it), the demo phone filling column 3, the copy centred vertically on it, the hero inside a 900 px tall first screen. **Shots:** person, metro, widget, one per column at the column width; the widget (square) sits on the phones' bottom line so the three captions (15 px) share one baseline. **Lines:** one per column, 20 px, the bold lead on its own line, left-aligned. **How it works:** column 1 holds the heading and one line, "The app and your AI agents share one deck: the app to study, your agents to add cards and quiz you." (this width only); the diagram (420 max) centred on columns 2–3, its top on the heading's. 120 px between sections |

- The first screen at 1280×900 must show the product (the demo phone) and the action: nothing goes above the hero.
- Captions: one short line each (person "Put names to faces", metro "Learn the metro", widget "Your streak on the Home
  Screen"). The metro shot is a map, so it always carries the credit under its caption, one small line:
  "© OpenStreetMap contributors", linking the OSM copyright page (ODbL: a static image, so the credit must be visible
  without any interaction).
- A fourth feature line or a fourth shot breaks the three-up rows: ask design-lead first.

## Support (`/support`)

- `<title>`: Support · la carte
- `h1`: Support
- `<!-- if support_email -->` Questions or problems? Email [{{support_email}}](mailto:{{support_email}}).
  We usually answer within a few days. `<!-- end -->`
- **Delete your account.** In the app: Settings → Delete Account. It deletes your account and everything in it
  right away. `<!-- if support_email -->`Or email us and we'll delete it within 30 days.`<!-- end -->`
- **Connect an AI agent.** Add this site's address followed by `/mcp` as a custom connector in your agent (for
  example Claude), then sign in.
- **Report a wrong card.** Hold your finger on the card in the app and choose Report: your agent can fix it.
- Link: [Privacy policy](/privacy)
- Footer: same as the landing.

## Privacy policy (`/privacy`)

Final draft. Needs the user's approval before it deploys. It covers what the app and server collect **once
030a–g and 032a ship** (accounts, Google/Apple sign-in, hashed tokens, Delete Account, encryption at rest): today's
`main` has none of that yet, so this page must not deploy ahead of them, or the account and encryption lines are
wrong. `Last updated` is the deploy
date, written into the file by api-engineer (not a runtime placeholder).

> # la carte privacy policy
> Last updated: {deploy date, e.g. 15 December 2026}
>
> la carte is a flashcard app with spaced repetition. This service is run by {{operator}}.
> `<!-- if support_email -->`Contact: {{support_email}}.`<!-- end -->`
>
> ## What we collect
> - **Your email address and an account identifier.** When you sign in with Google or Apple, we receive your email
>   address and that provider's identifier for your account, and we create our own account id. If you use Apple's
>   Hide My Email, we only get the relay address Apple gives us. We ask Google only for `openid email` and Apple
>   only for your email: never your name, photo or contacts. We also note when you last used the service.
> - **Your deck**: the notes and cards you or your AI agents create, including any photo links you add, your
>   settings, and the review history of each card (every rating and its date).
> - **Reports and feedback**: card reports you file in the app (with any comment) and feedback you or your agents
>   send.
> - **App activity**: what you do in the app (a card shown, revealed or rated and how long that took, notes
>   created, edited or deleted, a report sent, a photo that failed to load, the app opened or closed, errors),
>   with the app version, the iOS version, your time zone and a random id for each app session. It never
>   contains card text. We keep it for 90 days.
> - **Connected agents**: the name an AI agent registers with when you connect it, and its sign-in tokens.
> - **Sign-in tokens.** Our own tokens are stored only as one-way hashes. For Sign in with Apple we keep a token
>   from Apple that is used only to revoke Apple sign-in when you delete your account.
> - **Server logs**: like most web servers, ours records each request's IP address, time and path (without the
>   query string: never your searches or card text), to keep the service running and secure. They are rotated
>   automatically: only the newest few megabytes are kept.
>
> We don't collect passwords (la carte has none), names, photos, contacts, location, payment details or
> advertising identifiers. There are no ads, no tracking and no third-party analytics. The website sets no
> cookies; signing in an AI agent uses one cookie for the length of that sign-in only.
>
> **In App Store terms**, the app collects: Email Address, User ID, Product Interaction, Other Diagnostic Data and
> Other User Content, all linked to your account, all for app functionality only, none for tracking.
>
> ## How your data is protected
> Our database and its backups are encrypted at rest with a server key, so someone who steals the database file
> or a backup can't read anything in it, not even your email.
>
> This is not end-to-end encryption. The server decrypts your data to run the app and the AI agents you connect,
> so the server, and so the developer who runs it, can technically read your deck.
>
> | If someone gets… | What they can read |
> |---|---|
> | A stolen copy of our database or a backup | Nothing |
> | The server, or the developer who runs it | Your data, as needed to run the service |
> | One of your sign-in tokens | Your deck, until the token is revoked or expires |
>
> ## Why
> To run the app (your deck, scheduling, the widget, the AI agents you connect) and to answer support requests.
> The legal basis is providing the service you asked for.
>
> ## Who can see it
> You, through the app and the agents you connect. The developer can read the feedback you send and your related
> app activity, which never contains card text, to improve la carte. The developer can technically read your deck
> too (see "How your data is protected") but doesn't look at it unless you ask or it's needed to keep the service
> running. We never sell or share your data. Google and Apple are used only to sign you in. Your data is stored
> on the server that hosts la carte.
>
> When you connect an AI agent, what it reads from your deck is handled under that agent provider's own policy.
> The same goes for "Ask about this card": it opens the AI app you chose (or copies the card) with that card's
> question and answer, and that app's policy applies from there.
>
> ## How long
> Until you delete your account; app activity for 90 days; server logs until rotated out. Server backups are kept up
> to 30 days, so deleted data leaves the backups within 30 days.
>
> ## Delete your account
> In the app: Settings → Delete Account. It deletes your account, deck, review history, reports, feedback and
> activity right away, and revokes Sign in with Apple. Copies left in our encrypted backups are gone within
> 30 days. `<!-- if support_email -->`Or email {{support_email}} and we'll delete it within 30 days.`<!-- end -->`
>
> ## Your rights
> You can ask for a copy of your data, its correction or its deletion
> `<!-- if support_email -->`at {{support_email}}`<!-- end -->`, and complain to your data protection authority.
>
> ## Children
> la carte is not directed at children under 13.
>
> ## Changes
> We update this page and its date when this policy changes.

### Changes from the spec's draft, and why
Checked against `main` and specs 030a/b/e/f (accounts aren't in code yet):
- Review history: no duration is stored per review (`ReviewLog` has rating, date, drag confidence); the timings
  live in app activity, so "how long it took" moved there.
- Activity: listed the real event kinds (`ActivityClient/Activity.swift`) and the session id.
- Added **server logs** (uvicorn's access log is on: IP, path). Kept until rotated out: `docker-compose.yml`
  rotates them by size (about 4 MB of the newest lines, `docs/deploy.md` "Server logs"), so the policy says
  "only the newest few megabytes", not a number of days.
- Added **connected agents** (030b's `oauthclient` rows) and the **sign-in cookie** (030b's `lc_auth`).
- Added **Ask about this card** (it puts the card's text in a claude.ai / chatgpt.com link).
- Added "last used" (030a's `last_seen_at`) and settings (new-card step).
- Added the App Store terms line (AC 7).
- Kept every 030h AC 4 phrase verbatim. 032 changed (user, 2026-11-28): no per-user key, only 032a's server key.
  The AC 4 phrases for 032 are being rewritten by architect; align the exact wording once they land (today the
  page says "can't read" and "not end-to-end encryption").
- Spec 032a (encryption at rest): added "How your data is protected" (encrypted at rest, a stolen file or backup
  is unreadable, the server and so the operator can technically read the data, not end-to-end, plus a plain threat
  table); "Who can see it", "Server logs" (query strings dropped) and "Delete your account" amended to match.

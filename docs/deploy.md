# Deploy: the API on Dokploy

Owner: `cicd-lead` agent. The API (`api/`) runs as a single container behind Dokploy's Traefik,
with HTTPS on your domain and the SQLite deck on a persistent named volume. The phone (Ad Hoc build,
see `release.md`), the web app (`/app`, spec 034) and any MCP agent talk to the same deck.

```
docker-compose.yml (repo root)
  service "api"  build: context . (repo root), dockerfile api/Dockerfile
                 (stage web: Node, `npm ci` + `npm run build` of web/; runtime: uv-built venv, Python 3.13 slim,
                 non-root, the web build in /app/web = LA_CARTE_WEB_DIR, no Node and no node_modules)
                 The root .dockerignore is an allow-list: only api/ and web/ sources reach the build.
    listens 0.0.0.0:8000, not published on the host, Traefik reaches it on the Docker network
    env      LA_CARTE_OWNER_EMAIL (required with data or a token) → the account that owns the deck (spec 030a)
             LA_CARTE_API_TOKEN (optional)  → imported at the first accounts start as the owner's PAT `legacy`
             LA_CARTE_PUBLIC_URL (optional) → https base URL (host, port, path only; /connect pastes it into shell commands, so anything else stops the start): OAuth issuer, MCP resource <url>/mcp, icon
             LA_CARTE_DB_KEY (required with a public URL) → SQLCipher key of the whole database file (spec 032a)
             LA_CARTE_DB_KEY_NEW (only to rotate) → the new key; the start rekeys the file (see below)
             LA_CARTE_GOOGLE_CLIENT_ID, _SECRET (both or neither) → Google sign-in (spec 030b); unset = off
             LA_CARTE_APPLE_TEAM_ID, _KEY_ID, _PRIVATE_KEY_B64, _BUNDLE_ID (all four or none) → Sign in with
               Apple in the app (spec 030e); unset = off; a partial set or a bad key stops the start
             LA_CARTE_SIGNUP (default open)  → `open`, or `allowlist`: only LA_CARTE_ALLOWED_EMAILS + the owner
             LA_CARTE_ALLOWED_EMAILS (allowlist only) → comma-separated emails
             LA_CARTE_SUPPORT_EMAIL, LA_CARTE_OPERATOR_NAME, LA_CARTE_APP_STORE_URL (optional) → web pages (030h)
             LA_CARTE_TESTFLIGHT_URL (optional) → landing's beta link while LA_CARTE_APP_STORE_URL is unset
             LA_CARTE_SOURCE_URL (optional) → /connect's privacy note links to the source code (033d)
             LA_CARTE_POSTHOG_KEY (optional) → PostHog project key (phc_…): usage events, server logs, web page
             views (spec 036); unset = all off. LA_CARTE_POSTHOG_HOST (default https://eu.i.posthog.com)
    auth     Authorization: Bearer <a user's token> on every request except the deliberately public ones:
             /health, the icons, the web pages (/, /privacy, /support, /connect, /site/…), the web app's files
             (/app, /app/*), the OAuth sign-in (/authorize, /token, /revoke, /register, /oauth/*, including the
             web app's cookie session /oauth/session*, /.well-known/*), /analytics/config and the API docs
             (/docs, /redoc, /openapi.json)
    volume   la-carte-data → /data/la-carte.db
    logging  json-file, rotated: 2 files of 2 MB at most (/privacy: "only the newest few megabytes")
```

## One-time setup in Dokploy

1. **Generate the database key** on your Mac and keep it in your password manager:
   ```bash
   openssl rand -hex 32     # the database key (LA_CARTE_DB_KEY)
   ```
   Only when importing a pre-accounts deck's token (`LA_CARTE_API_TOKEN`, see step 4): that is the token the
   app, widget and agents already use, so reuse it; never generate a new one for a new install (users sign in).
   **The database key is the only way to read the deck.** Keep a copy **offline**, outside the server and
   outside Dokploy (password manager, plus a printed or offline copy): if Dokploy, the server or its env are
   lost, the volume and every backup are unreadable without it, for every account. Nobody can recover it.
2. **Create the service.** In a project → *Create Service* → **Compose** (type *Docker Compose*, not *Stack*).
3. **Provider** (General tab): GitHub (or Git with the SSH URL for a private repo), branch `main`,
   **Compose Path** `./docker-compose.yml`. The compose file sits at the repo root and builds from the repo root
   (`api/Dockerfile`, which also builds `web/`), so nothing else is needed for the monorepo. Turn **Auto Deploy off**: CI deploys only after the API tests
   pass on that commit (`ci-cd.md`).
4. **Environment** tab: add
   ```
   LA_CARTE_OWNER_EMAIL=<the email of your Apple or Google account>
   LA_CARTE_API_TOKEN=<the existing token>                          # only to import a pre-accounts deck's token
   LA_CARTE_DB_KEY=<the database key from step 1>
   LA_CARTE_PUBLIC_URL=https://<your API host>
   LA_CARTE_GOOGLE_CLIENT_ID=<Google "Web application" client id>   # sign-in (spec 030b)
   LA_CARTE_GOOGLE_CLIENT_SECRET=<its secret>
   LA_CARTE_APPLE_TEAM_ID=<Apple team id>                           # Sign in with Apple (spec 030e)
   LA_CARTE_APPLE_KEY_ID=<the Sign in with Apple key's id>
   LA_CARTE_APPLE_PRIVATE_KEY_B64=<base64 -i AuthKey_<KEYID>.p8 | tr -d '\n'>
   LA_CARTE_APPLE_BUNDLE_ID=<the app's bundle id>
   LA_CARTE_APPLE_SERVICES_ID=<Services ID, Return URL <public url>/oauth/callback>  # agents (spec 030g)
   LA_CARTE_SIGNUP=allowlist                                        # optional, default open
   LA_CARTE_ALLOWED_EMAILS=<a@example.com,b@example.com>            # allowlist only
   LA_CARTE_SUPPORT_EMAIL=<contact email>                           # web pages (spec 030h)
   LA_CARTE_OPERATOR_NAME=<who runs the service>
   LA_CARTE_APP_STORE_URL=<App Store link>                          # optional; unset: TestFlight or "Coming soon"
   LA_CARTE_TESTFLIGHT_URL=<https://testflight.apple.com/join/...>  # optional; other values count as unset
   LA_CARTE_SOURCE_URL=<public repository URL>                      # optional; unset: no source link (033d)
   LA_CARTE_POSTHOG_KEY=<the "la-carte" project's phc_ key>         # optional; unset: no analytics (036)
   LA_CARTE_POSTHOG_HOST=<only if not https://eu.i.posthog.com>
   ```
   Without both Google values the API starts with Google sign-in off (personal access tokens only); Google
   sign-in also needs `LA_CARTE_PUBLIC_URL` with https. Only variables listed in `docker-compose.yml` reach
   the container: a new setting needs a line there too.
   Dokploy writes them to a `.env` next to the compose file, and the compose file passes them to the
   container. At its first start the API creates the owner's account and stores `LA_CARTE_API_TOKEN` (if set,
   hashed) as the
   owner's personal access token `legacy`; after that the token variable is ignored and can be removed.
   The import happens only on that first start (the one that creates the accounts tables, or migrates
   to them): revoking `legacy`, deleting the owner's account (`DELETE /me`) or changing
   `LA_CARTE_OWNER_EMAIL` later never brings the token back, even if the variable is still set.
   **Order for an existing deck (spec 030a):** set `LA_CARTE_OWNER_EMAIL` *before* deploying the accounts
   version. A database with data refuses to start without it (log: "This deck has data: set
   LA_CARTE_OWNER_EMAIL …") and is left untouched; with it, migration 030 backs the file up
   (`la-carte.db.pre-030-<timestamp>.bak`) and gives every row to the owner. Keep `LA_CARTE_API_TOKEN` for
   that first start, so the app, widget and agents keep working on the same token.
   See "Database encryption" below for what `LA_CARTE_DB_KEY` does on the first start, and "Upgrade the
   existing production deck" for the full order.
5. **Domains** tab → *Add Domain*: service `api`, host e.g. `carte.example.com`, path `/`, **container
   port `8000`**, HTTPS on, certificate *Let's Encrypt*. Point the DNS A record of that host at the
   server first. Dokploy adds the Traefik labels itself, so the compose file has none. (Free `sslip.io`
   domains are HTTP only, so use a real domain: the phone and MCP send the token, and it must not travel
   over plain HTTP.)
6. **Deploy**, then check:
   ```bash
   URL=https://carte.example.com TOKEN=<a personal access token>   # your values
   curl -s $URL/health                              # {"status":"ok","build":"…"}  (no token needed)
   curl -s -o /dev/null -w '%{http_code}\n' $URL/cards                                   # 401
   curl -s -H "Authorization: Bearer $TOKEN" $URL/me                                     # {"email":…}
   ```
7. **Did the deploy land?** `/health` reports `build`, a hash of the API's Python source. Compare it with
   your working tree (no token needed; exit 0 = up to date, 1 = behind):
   ```bash
   scripts/api-live-check.sh $URL        # or: export LA_CARTE_LIVE_URL=$URL; scripts/api-live-check.sh
   ```

**Server logs.** `docker-compose.yml` rotates the container's logs (`logging:` json-file, `max-size: 2m`,
`max-file: "2"`): at most about 4 MB of the newest lines are kept, older ones are deleted, and a redeploy
(a new container) drops them. The privacy policy (`/privacy`) promises exactly this ("only the newest few
megabytes"): change both together. Dokploy's log view still works. Keep Dokploy's *Requests* monitoring
(Traefik's access log) off: it logs full URLs and keeps them on its own terms, so the policy (query strings
never logged, only the newest few megabytes kept) would no longer hold.

**Keep the volume.** The deck lives only in the named volume `la-carte-data`. Redeploys and image
rebuilds keep it. Don't switch it to a bind mount or an absolute host path (Dokploy cleans those), and
don't delete the service's volumes when you remove or recreate the service.

### Why no proxy or host settings are needed

- The image sets `FORWARDED_ALLOW_IPS=*`, so uvicorn trusts Traefik's `X-Forwarded-For/Proto` (proxy
  headers are on by default). That's safe because port 8000 is never published, so only Traefik can reach it.
- The MCP endpoint has DNS-rebinding (Host header) protection off (`api/src/la_carte_api/app.py`). Access is
  controlled by the bearer token, so it accepts your public hostname as is.

## Database encryption (spec 032a)

The whole SQLite file (every table, index and journal, and the API's own `.bak` copies) is encrypted with
SQLCipher (AES-256) under `LA_CARTE_DB_KEY`: 64 hex characters, `openssl rand -hex 32`. It lives only in
Dokploy's env and in your offline copies, never in the repo.

- **Required in production.** With `LA_CARTE_PUBLIC_URL` set to a non-loopback URL, the API refuses to start
  without it, or with a value that isn't 64 hex ("Set LA_CARTE_DB_KEY: 64 hex characters, e.g. openssl rand
  -hex 32"). Locally (no public URL, or a loopback one) and without the key, it runs on plain SQLite. The value
  is never logged.
- **Losing it loses every account.** No key, no deck: not for you, not for the users. Keep it in your password
  manager **and** an offline copy before the first deploy with it.
- **First start on an existing plaintext deck:** the API encrypts the file before any migration, checks that
  every table kept its rows, and keeps the plaintext original as `la-carte.db.pre-032-<timestamp>.bak` (log:
  "database encrypted; the plaintext copy … stays until you delete it"). Later starts do nothing. Once you have
  checked the deployed deck (the checks of "Upgrade the existing production deck"), **delete the plaintext
  copies** from the volume: `la-carte.db.pre-032-*.bak` and every older migration backup
  (`la-carte.db.pre-012-*.bak`, `.pre-014-`, `.pre-014a-`, `.pre-015-`, `.pre-021-`), i.e. every
  `la-carte.db.pre-*.bak` dated before the encryption. They are the only unencrypted data left (with volume
  backups taken before the deploy, which age out). **Not** `la-carte.db.pre-030-*.bak`: migration 030 runs
  after the encryption in the same start, so that copy is encrypted. Deleting `.pre-032` ends the rollback
  path (below).
- **Wrong key:** the API refuses to start ("LA_CARTE_DB_KEY doesn't open this database") and leaves the file
  untouched. An encrypted file with no key set refuses too ("This database is encrypted: set LA_CARTE_DB_KEY").
- **Rotate the key:** generate a new one, save it offline, set `LA_CARTE_DB_KEY_NEW=<new>` next to the current
  `LA_CARTE_DB_KEY` and redeploy. The start rekeys the file and logs "rekeyed: set LA_CARTE_DB_KEY to the new
  value and remove LA_CARTE_DB_KEY_NEW": do that, redeploy. A restart in between is fine (it opens with the new
  key). Backups taken before the rotation still need the old key: keep it until they age out (30 days).
- **Open the file for debugging** (`sqlite3` can't): with the `sqlcipher` CLI (`brew install sqlcipher`, or the
  distro package) on a copy of the file:
  ```
  sqlcipher la-carte.db
  sqlite> PRAGMA key = "x'<the 64 hex>'";
  sqlite> .tables
  ```
  Avoid typing the key where your shell history keeps it.

## Upgrade the existing production deck

The one-time upgrade of the running pre-accounts deck (plaintext, one shared token) to accounts (spec 030)
and encryption (spec 032a). The first start encrypts the file, then migrates it; keep this order:

1. **Take a Dokploy volume backup** of `la-carte-data` (Volume Backups → run it manually), and check it
   landed in the S3 destination.
2. **Set the env in Dokploy** (Environment tab; nothing deploys yet):
   - `LA_CARTE_OWNER_EMAIL=<the Google or Apple email you will sign in with>`.
   - `LA_CARTE_DB_KEY=<openssl rand -hex 32>`: **save it in your password manager and an offline copy first**.
   - **Keep** `LA_CARTE_API_TOKEN` (the token the app, widget and Claude Code use today): it becomes the
     owner's personal access token `legacy` on this start.
   - The Google values (`LA_CARTE_GOOGLE_CLIENT_ID`, `_SECRET`) and the Apple values (`LA_CARTE_APPLE_TEAM_ID`,
     `_KEY_ID`, `_PRIVATE_KEY_B64`, `_BUNDLE_ID`, `_SERVICES_ID`).
3. **Merge and deploy.** The log shows "database encrypted; the plaintext copy … stays until you delete it".
4. **Run the checks** (with `URL` set as in setup step 6):
   ```bash
   URL=https://<your API host>
   curl -s $URL/health                                           # {"status":"ok","build":"…"}
   curl -s -H "Authorization: Bearer <the old token>" $URL/me    # your owner email
   ```
   Then: the iPhone app shows your deck, the widget updates, and Claude Code still answers (`claude mcp list`
   shows `la-carte` connected; ask it for your due cards).
5. **Remove `LA_CARTE_API_TOKEN`** from the env (the token itself keeps working as `legacy` until you revoke it).
   First make sure its value is in your password manager: a rollback needs it back.
6. **Only then delete the plaintext backups** (the list in "Database encryption": `.pre-032` and every older
   `la-carte.db.pre-*.bak`, not `.pre-030`). This ends the rollback path.

### Rollback

Only while `la-carte.db.pre-032-*.bak` exists: it is the untouched plaintext file from before this upgrade
(pre-030 schema, the old token).

1. Stop the service in Dokploy.
2. On the server, copy the backup over the deck (Dokploy prefixes the volume name: find it with
   `docker volume ls | grep la-carte-data`):
   ```bash
   docker run --rm -v <volume>:/data alpine sh -c \
     'cp /data/la-carte.db.pre-032-<timestamp>.bak /data/la-carte.db && rm -f /data/la-carte.db-journal /data/la-carte.db-wal /data/la-carte.db-shm'
   ```
   (The `rm` drops any leftover `la-carte.db-journal`, `-wal` or `-shm`: they belong to the encrypted file.)
3. Revert the merge on `main` and remove `LA_CARTE_DB_KEY` from the env (the old version doesn't read it).
   Set `LA_CARTE_API_TOKEN` back to the old token (from your password manager) if you removed it: the old
   version requires it and uses it as its only auth.
4. Deploy.

**Everything written since the upgrade deploy is lost** (reviews, new cards, accounts, tokens): the file is
the deck as it was just before it.

## Backups

The whole deck is one SQLite file, encrypted (above): `/data/la-carte.db` in the `la-carte-data` volume. Every
backup is encrypted the same way: it needs `LA_CARTE_DB_KEY` (the one current when it was taken) to restore.

- **Automatic (recommended):** Dokploy → the compose service → *Volume Backups* → create one with
  service `api`, volume `la-carte-data`, a daily cron (`0 3 * * *`), and an S3 destination (set up first
  under Settings → S3 Destinations). Turn on *Turn off container* during the backup so SQLite is never
  copied in the middle of a write. It's a few seconds of downtime.
- **Manual, consistent snapshot** (SSH on the server, while the app runs):
  ```bash
  docker ps --filter "label=com.docker.compose.service=api" --format '{{.Names}}'   # find the la-carte one
  C=<that container name>
  docker exec -i "$C" python - <<'EOF'    # an encrypted copy, same key
  import os, sqlcipher3
  db = sqlcipher3.connect("/data/la-carte.db")
  db.execute("PRAGMA key = \"x'%s'\"" % os.environ["LA_CARTE_DB_KEY"])
  db.execute("VACUUM INTO '/data/backup.db'")
  EOF
  docker cp "$C":/data/backup.db ./la-carte-$(date +%F).db && docker exec "$C" rm /data/backup.db
  ```
  To restore, stop the service, copy the file into the volume over `/data/la-carte.db`, delete any leftover
  `la-carte.db-journal`, `-wal` or `-shm` next to it, then start it. With the file at `./backup.db` on the
  server and the volume name from `docker volume ls | grep la-carte-data` (Dokploy prefixes it):
  ```bash
  docker run --rm -v <volume>:/data -v "$PWD":/in alpine sh -c \
    'cp /in/backup.db /data/la-carte.db && rm -f /data/la-carte.db-journal /data/la-carte.db-wal /data/la-carte.db-shm'
  ```

## Connect Claude Code (MCP)

```bash
claude mcp add --transport http la-carte https://carte.example.com/mcp \
  --header "Authorization: Bearer <token>"
```
Then ask "add these words to my deck". `claude mcp list` should show `la-carte` as connected.

## Point the iPhone app at it

The app has **no server setting** (spec 030c): it talks only to the URL baked in at build time
(`LA_CARTE_DEFAULT_API_URL`; the App Store build points at the hosted server). To self-host, build the app from
source with `LA_CARTE_DEFAULT_API_URL = https://carte.example.com` in `ios/Config/Signing.local.xcconfig`, and
register your own Google OAuth client ("Web application", redirect URI
`https://carte.example.com/oauth/callback`) for the API's `LA_CARTE_GOOGLE_CLIENT_ID` / `_SECRET`. Sign-up is
open by default (`LA_CARTE_SIGNUP=open`; `allowlist` + `LA_CARTE_ALLOWED_EMAILS` to restrict it). Full steps:
`docs/specs/030-accounts-google-login.md` ("Self-hosting").

## Web pages and what the privacy policy promises

The env list is in step 4 above (the full list with notes: spec 030 "Secrets and env"; where each value comes
from: its "What the user provides"). Secrets only in Dokploy, never in the repo.
- The landing page is `<PUBLIC>/`, the privacy policy `<PUBLIC>/privacy`, support `<PUBLIC>/support`, served
  by the same container and filled at startup from `LA_CARTE_SUPPORT_EMAIL` (unset: no contact line),
  `LA_CARTE_OPERATOR_NAME` (unset: "the developer of la carte"), `LA_CARTE_APP_STORE_URL` (unset: the
  `LA_CARTE_TESTFLIGHT_URL` link "Join the beta on TestFlight", only an `https://testflight.apple.com/join/...` URL)
  and neither: "Coming soon to the App Store": restart after a change. `/connect` (spec 033d) also links its privacy note to
  `LA_CARTE_SOURCE_URL` (the public repository; unset: no link).
- The privacy policy's "Last updated" is written in `api/src/la_carte_api/site/privacy.html`: change it with the text.
- Volume backups: keep **30 days or less** (the privacy policy promises it).
- Server logs: only the newest few megabytes (the `logging:` rotation in `docker-compose.yml`, see above).

## Web app (`/app`, spec 034)

The image builds `web/` and the API serves it at `https://carte.example.com/app` (same origin, same deploy): no
extra env var, no extra Dokploy service, no new provider setting (Google and Apple still return to
`<public url>/oauth/callback`; "Continue with Apple" on the web needs `LA_CARTE_APPLE_SERVICES_ID`). The web app
only works on `LA_CARTE_PUBLIC_URL`'s exact origin: its OAuth redirect is `<public url>/app/callback` and its
session routes (`/oauth/session*`) refuse any other `Origin`. Building the image needs Node only inside Docker
(the `web` stage); the build output is never committed.

**Don't host the API next to untrusted subdomains.** The web app's refresh token lives in the `lc_web` cookie
(HttpOnly, `SameSite=Strict`, `Path=/oauth/session`). It can't use the `__Host-` prefix (that requires `Path=/`),
so a sibling subdomain under the same parent domain (e.g. someone else's app on `*.example.com`) could set a
look-alike `lc_web` cookie for our host ("cookie tossing") and pin the web app to an attacker's session. Give the
API a domain whose other subdomains you control.

## Run the production image locally

```bash
LA_CARTE_OWNER_EMAIL=dev@example.com LA_CARTE_API_TOKEN=$(openssl rand -hex 32) \
  LA_CARTE_DB_KEY=$(openssl rand -hex 32) docker compose up --build   # a throwaway key: local data only
docker build -f api/Dockerfile -t la-carte-api . && docker run --rm -p 8000:8000 -e LA_CARTE_OWNER_EMAIL=dev@example.com \
  -e LA_CARTE_API_TOKEN=dev -e LA_CARTE_DB_KEY=$(openssl rand -hex 32) la-carte-api   # no host port in compose: add one to test
```
CI (`.github/workflows/ci.yml`, job *API (docker compose)*) boots the API through `docker-compose.yml` with
throwaway values and checks `/health` and an authenticated `/me`.

Known local issue: on Apple M4 Macs with an older Docker Desktop, the arm64 container can crash
right away with exit code 132 (SIGILL). The Linux VM advertises SME, and the `cryptography` wheel
(pulled in by `mcp`) dies when it probes for it. Servers aren't affected. Locally, update Docker
Desktop or run with `--platform linux/amd64`.

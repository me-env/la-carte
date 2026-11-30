#!/usr/bin/env bash
# The web app against a local API (spec 034): `vite build --watch` into web/dist, served by the API at
# http://127.0.0.1:${LA_CARTE_PORT:-8000}/app/ with the fake identity provider (signs in $LA_CARTE_FAKE_EMAIL, default
# dev@example.com). The API runs from a temp dir (api/.env is never read) on its own SQLite file, kept across runs
# (LA_CARTE_DATABASE_URL overrides it). Ctrl-C stops both.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/web"

want="$(cat .node-version)"
if [ "$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null)" != "$want" ]; then
  for dir in "/opt/homebrew/opt/node@$want/bin" "$(mise where "node@$want" 2>/dev/null)/bin"; do
    if [ -x "$dir/node" ]; then PATH="$dir:$PATH"; break; fi
  done
fi
if [ ! -f node_modules/.package-lock.json ] || [ package-lock.json -nt node_modules/.package-lock.json ]; then
  npm ci --no-audit --no-fund
fi

port="${LA_CARTE_PORT:-8000}"
data="${TMPDIR:-/tmp}/la-carte-web-dev"
mkdir -p "$data"
npx vite build --watch --logLevel warn &
watcher=$!
trap 'kill "$watcher" 2>/dev/null; wait "$watcher" 2>/dev/null || true' EXIT

cd "$data"
echo "web-dev: http://127.0.0.1:$port/app/ (fake sign-in as ${LA_CARTE_FAKE_EMAIL:-dev@example.com})"
env -u LA_CARTE_PUBLIC_URL LA_CARTE_IDENTITY_PROVIDER=fake LA_CARTE_FAKE_EMAIL="${LA_CARTE_FAKE_EMAIL:-dev@example.com}" \
  LA_CARTE_DATABASE_URL="${LA_CARTE_DATABASE_URL:-sqlite:///$data/dev.db}" LA_CARTE_WEB_DIR="$ROOT/web/dist" \
  LA_CARTE_PORT="$port" uv run --project "$ROOT/api" uvicorn la_carte_api.app:create_app --factory --reload \
  --reload-dir "$ROOT/api/src" --host 127.0.0.1 --port "$port"

#!/usr/bin/env bash
# Web app checks (spec 034 decision 4), the one command for engineers and CI: npm ci (when node_modules is stale) →
# prettier → eslint → svelte-check → vitest → vite build → lint:design (reads the build). Any warning fails.
# Node: the major in web/.node-version; when `node` is another major, Homebrew's node@<major> or mise's is used.
set -euo pipefail
cd "$(dirname "$0")/../web"

want="$(cat .node-version)"
if [ "$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null)" != "$want" ]; then
  for dir in "/opt/homebrew/opt/node@$want/bin" "$(mise where "node@$want" 2>/dev/null)/bin"; do
    if [ -x "$dir/node" ]; then PATH="$dir:$PATH"; break; fi
  done
fi
[ "$(node -p 'process.versions.node.split(".")[0]')" = "$want" ] ||
  { echo "web-test: Node $want is required (web/.node-version); found $(node -v)" >&2; exit 1; }

if [ ! -f node_modules/.package-lock.json ] || [ package-lock.json -nt node_modules/.package-lock.json ]; then
  npm ci --no-audit --no-fund
fi

npx prettier --check --log-level warn .
npx eslint --max-warnings 0 .
npx svelte-check --tsconfig ./tsconfig.json --fail-on-warnings --output machine | tail -1
npx vitest run --silent
npx vite build --logLevel warn
npm run --silent lint:design

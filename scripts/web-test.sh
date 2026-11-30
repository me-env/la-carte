#!/usr/bin/env bash
# Web app checks (spec 034 decision 4), the one command for engineers and CI: npm ci (when node_modules is stale) →
# prettier → eslint → svelte-check → vitest → vite build → lint:design (reads the build). Any warning fails.
# Node and npm ci: _web-env.sh.
set -euo pipefail
source "$(dirname "$0")/_web-env.sh"

npx prettier --check --log-level warn .
npx eslint --max-warnings 0 .
npx svelte-check --tsconfig ./tsconfig.json --fail-on-warnings --output machine | tail -1
npx vitest run --silent
npx vite build --logLevel warn
npm run --silent lint:design

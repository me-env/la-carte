#!/usr/bin/env bash
# Sourced by web-test.sh and web-dev.sh: cd into web/, put Node <web/.node-version> on PATH (Homebrew's node@<major>
# or mise's when `node` is another major), and `npm ci` when node_modules is older than package-lock.json.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT/web"

want="$(cat .node-version)"
if [ "$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null)" != "$want" ]; then
  for dir in "/opt/homebrew/opt/node@$want/bin" "$(mise where "node@$want" 2>/dev/null)/bin"; do
    if [ -x "$dir/node" ]; then PATH="$dir:$PATH"; break; fi
  done
fi
[ "$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null)" = "$want" ] ||
  { echo "$(basename "$0"): Node $want is required (web/.node-version); found $(node -v 2>/dev/null || echo none)" >&2; exit 1; }

if [ ! -f node_modules/.package-lock.json ] || [ package-lock.json -nt node_modules/.package-lock.json ]; then
  npm ci --no-audit --no-fund
fi

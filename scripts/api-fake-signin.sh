#!/usr/bin/env bash
# Spec 030b AC 18, API side: signs in over HTTP as the app (`la-carte-ios`, PKCE) through the fake identity provider,
# mints a personal access token with POST /me/tokens and checks it reads /me. Prints only the token on stdout.
#   scripts/api-fake-signin.sh <url>   an API already started with LA_CARTE_IDENTITY_PROVIDER=fake (it signs in
#                                      LA_CARTE_FAKE_EMAIL); e2e can seed with the printed token
#   scripts/api-fake-signin.sh         self-check: starts its own fake-provider API on a fresh database, then stops it
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
url="${1:-}"

if [[ -z "$url" ]]; then
  tmp=$(mktemp -d)
  port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
  (cd "$ROOT/api" && LA_CARTE_DATABASE_URL="sqlite:///$tmp/signin.db" LA_CARTE_IDENTITY_PROVIDER=fake \
    LA_CARTE_PORT="$port" exec uv run --quiet uvicorn la_carte_api.app:create_app --factory \
    --host 127.0.0.1 --port "$port" >"$tmp/api.log" 2>&1) &
  server=$!
  trap 'rc=$?; kill "$server" 2>/dev/null; wait "$server" 2>/dev/null || true; rm -rf "$tmp"; exit $rc' EXIT
  url="http://127.0.0.1:$port"
  for _ in $(seq 1 100); do curl -sf "$url/health" >/dev/null && break; sleep 0.1; done
  curl -sf "$url/health" >/dev/null || { echo "API did not start:" >&2; tail -20 "$tmp/api.log" >&2; exit 1; }
fi
url="${url%/}"

fail() { echo "fake sign-in: $*" >&2; exit 1; }
location() {
  local headers
  headers=$(curl -s -o /dev/null -D - "$1") || fail "cannot reach $url"
  printf '%s\n' "$headers" | tr -d '\r' | sed -n 's/^[Ll]ocation: //p'
}
json() { python3 -c "import json, sys; print(json.load(sys.stdin)[\"$1\"])"; }

verifier=$(openssl rand -base64 48 | tr '+/' '-_' | tr -d '=\n')
challenge=$(printf %s "$verifier" | openssl dgst -sha256 -binary | openssl base64 | tr '+/' '-_' | tr -d '=\n')
redirect="lacarte://oauth"

provider=$(location "$url/authorize?response_type=code&client_id=la-carte-ios&redirect_uri=lacarte%3A%2F%2Foauth&code_challenge=$challenge&code_challenge_method=S256&state=e2e&scope=deck")
[[ "$provider" == */oauth/fake/authorize\?* ]] || fail "/authorize did not go to the fake provider (is LA_CARTE_IDENTITY_PROVIDER=fake?)"
callback=$(location "$provider")
[[ "$callback" == */oauth/callback\?* ]] || fail "the fake provider did not return to /oauth/callback"
back=$(location "$callback")
[[ "$back" == "$redirect?"* ]] || fail "/oauth/callback did not return to the app"
[[ "$back" != *error=* ]] || fail "sign-in refused: ${back#*\?}"
code=$(python3 -c 'import sys, urllib.parse as u; print(u.parse_qs(u.urlparse(sys.argv[1]).query)["code"][0])' "$back")

access=$(curl -sf "$url/token" -d grant_type=authorization_code --data-urlencode "code=$code" \
  --data-urlencode "redirect_uri=$redirect" -d client_id=la-carte-ios --data-urlencode "code_verifier=$verifier" \
  | json access_token) || fail "/token refused the code"
pat=$(curl -sf "$url/me/tokens" -H "Authorization: Bearer $access" -H 'Content-Type: application/json' \
  -d '{"name": "e2e"}' | json token) || fail "POST /me/tokens failed"
provider_name=$(curl -sf "$url/me" -H "Authorization: Bearer $pat" | json provider) || fail "the token can't read /me"
[[ "$provider_name" == "fake" ]] || fail "/me says provider $provider_name, expected fake"
echo "fake sign-in OK: app tokens → personal access token → /me" >&2
echo "$pat"

#!/bin/bash
# After an upload: waits until App Store Connect has processed build VERSION (BUILD_NUMBER), then adds it to
# every internal TestFlight group of the app that doesn't get all builds automatically. Groups with
# hasAccessToAllBuilds already have it; Apple rejects adding a build to them (422 "Cannot add internal group").
#   AC_API_KEY_PATH=…/AuthKey_<KEY_ID>.p8 ci/testflight-groups.sh    the build in build/LaCarte.xcarchive
#   VERSION=1.0.0 BUILD_NUMBER=202611301200 … ci/testflight-groups.sh  any other build
# Needs the API key (AC_API_KEY_PATH or AC_API_KEY_BASE64, as for signing); the app is found by bundle ID.
# Nothing secret is printed: the token stays in a variable, curl runs without -v.
set -euo pipefail
source "$(dirname "$0")/_env.sh"
archived() { plutil -extract "ApplicationProperties.$1" raw "$ARCHIVE/Info.plist" 2>/dev/null; }
VERSION="${VERSION:-$(archived CFBundleShortVersionString)}"; VERSION="${VERSION#v}"
BUILD_NUMBER="${BUILD_NUMBER:-$(archived CFBundleVersion)}"
[ -n "$VERSION" ] && [ -n "$BUILD_NUMBER" ] || { echo "error: no archive: set VERSION and BUILD_NUMBER" >&2; exit 1; }
WAIT_MINUTES="${WAIT_MINUTES:-30}"
API="https://api.appstoreconnect.apple.com/v1"
KEY="$(asc_key_path)"
BUNDLE_ID="$(signing_setting LA_CARTE_BUNDLE_ID_PREFIX).app"

b64url() { base64 | tr -d '=\n' | tr '/+' '_-'; }

# ES256 JWT, 10 minutes. openssl signs in DER; JWT wants the raw r||s (32 bytes each).
token() {
  local now header payload sig
  now="$(date +%s)"
  header="$(printf '{"alg":"ES256","kid":"%s","typ":"JWT"}' "$ASC_KEY_ID" | b64url)"
  payload="$(printf '{"iss":"%s","iat":%d,"exp":%d,"aud":"appstoreconnect-v1"}' "$ASC_ISSUER_ID" "$now" $((now + 600)) | b64url)"
  sig="$(printf '%s.%s' "$header" "$payload" | openssl dgst -sha256 -sign "$KEY" -binary \
    | openssl asn1parse -inform DER | sed -n 's/.*INTEGER *://p' \
    | while read -r n; do n="$(printf '%64s' "$n" | tr ' ' 0)"; printf '%s' "${n: -64}"; done \
    | xxd -r -p | b64url)"
  printf '%s.%s.%s' "$header" "$payload" "$sig"
}

# asc <method> <path> [json body]: prints the response; fails with Apple's error message, never the token.
asc() {
  local out code
  out="$(mktemp)"
  code="$(curl -sS -o "$out" -w '%{http_code}' -X "$1" "$API$2" \
    -H "Authorization: Bearer $(token)" -H 'Content-Type: application/json' ${3:+--data "$3"})"
  if [ "${code:0:1}" != 2 ]; then
    echo "✗ $1 $2: HTTP $code $(jq -r '[.errors[]? | .detail // .title] | join("; ")' "$out" 2>/dev/null)" >&2
    rm -f "$out"; return 1
  fi
  cat "$out"; rm -f "$out"
}

APP_ID="$(asc GET "/apps?filter%5BbundleId%5D=$BUNDLE_ID&fields%5Bapps%5D=bundleId" \
  | jq -r --arg b "$BUNDLE_ID" '.data[] | select(.attributes.bundleId == $b) | .id')"
[ -n "$APP_ID" ] || { echo "✗ no App Store Connect app for $BUNDLE_ID" >&2; exit 1; }

echo "==> Waiting for $VERSION ($BUILD_NUMBER) to finish processing (up to $WAIT_MINUTES min)"
deadline=$(( $(date +%s) + WAIT_MINUTES * 60 ))
while :; do
  build="$(asc GET "/builds?filter%5Bapp%5D=$APP_ID&filter%5Bversion%5D=$BUILD_NUMBER&filter%5BpreReleaseVersion.version%5D=$VERSION&fields%5Bbuilds%5D=processingState" \
    | jq -r '.data[0] | select(.) | "\(.id) \(.attributes.processingState)"')"
  state="${build#* }"
  case "$state" in
    VALID) break ;;
    FAILED|INVALID) echo "✗ build $BUILD_NUMBER is $state in App Store Connect" >&2; exit 1 ;;
  esac
  [ "$(date +%s)" -lt "$deadline" ] \
    || { echo "✗ build $BUILD_NUMBER not processed after $WAIT_MINUTES min (state: ${state:-not listed yet})" >&2; exit 1; }
  sleep 30
done
BUILD_ID="${build%% *}"
echo "✓ processed (VALID)"

# One line per internal group: "<id> <hasAccessToAllBuilds>".
groups="$(asc GET "/betaGroups?filter%5Bapp%5D=$APP_ID&filter%5BisInternalGroup%5D=true&fields%5BbetaGroups%5D=hasAccessToAllBuilds&limit=50" \
  | jq -r '.data[] | "\(.id) \(.attributes.hasAccessToAllBuilds == true)"')"
[ -n "$groups" ] || { echo "✗ the app has no internal TestFlight group" >&2; exit 1; }
# Group names stay out of the log (public repo: they can be people's names).
added=0; automatic=0
while read -r gid all; do
  if [ "$all" = true ]; then automatic=$((automatic + 1)); continue; fi
  asc POST "/betaGroups/$gid/relationships/builds" "{\"data\":[{\"type\":\"builds\",\"id\":\"$BUILD_ID\"}]}" >/dev/null
  added=$((added + 1))
done <<< "$groups"
echo "✓ $VERSION ($BUILD_NUMBER) added to $added internal TestFlight group(s); $automatic more get every build automatically"

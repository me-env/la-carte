#!/bin/bash
# Archives the app (Release). Version comes from VERSION (e.g. tag v1.2.0 → 1.2.0),
# build number from BUILD_NUMBER (Ad Hoc CI: run number). Default: latest v* tag (no tag: error) and a UTC timestamp
# (YYYYMMDDHHMM, what TestFlight uploads use: it only goes up, docs/release.md).
# The server (spec 030c): env LA_CARTE_DEFAULT_API_URL (CI: repository variable) overrides the xcconfig value
# (empty in Signing.xcconfig, yours in Signing.local.xcconfig). ci/verify-ipa.sh rejects an empty or non-https one.
set -euo pipefail
source "$(dirname "$0")/_env.sh"
LATEST_TAG="$(git -C "$ROOT" describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)"
VERSION="${VERSION:-$LATEST_TAG}"
VERSION="${VERSION#v}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
  || { echo "error: version '$VERSION' is not X.Y.Z: set VERSION=X.Y.Z (no v* tag to default to)" >&2; exit 1; }
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
flags="$(auth_flags)"
rm -rf "$ARCHIVE"
# A command-line setting beats the xcconfig; an exported env var alone doesn't (the xcconfig sets it empty).
server=()
if [ -n "${LA_CARTE_DEFAULT_API_URL:-}" ]; then
  server=(LA_CARTE_DEFAULT_API_URL="$LA_CARTE_DEFAULT_API_URL")
elif [ -n "${CI:-}" ]; then
  echo "error: LA_CARTE_DEFAULT_API_URL is not set (repository variable, docs/release.md)" >&2
  exit 1
fi

# shellcheck disable=SC2086  # $flags is a word list
xcodebuild archive \
  -project "$ROOT/ios/LaCarte.xcodeproj" \
  -scheme LaCarte \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "$ARCHIVE" \
  -skipMacroValidation \
  $flags \
  CODE_SIGN_STYLE=Automatic \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  ${server[@]+"${server[@]}"} \
  -quiet
echo "==> Archived $VERSION ($BUILD_NUMBER) → $ARCHIVE"

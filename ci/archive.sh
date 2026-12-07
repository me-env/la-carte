#!/bin/bash
# Archives the app (Release). Version comes from VERSION (e.g. tag v1.2.0 → 1.2.0),
# build number from BUILD_NUMBER (Ad Hoc CI: run number). Default: latest v* tag (no tag: error) and a UTC timestamp
# (YYYYMMDDHHMM, what TestFlight uploads use: it only goes up, docs/release.md).
# The server (spec 030c): env LA_CARTE_DEFAULT_API_URL (CI: repository variable) overrides the xcconfig value
# (empty in Signing.xcconfig, yours in Signing.local.xcconfig). ci/verify-ipa.sh rejects an empty or non-https one.
#
# No certificate, profile or account here: the archive is ad hoc signed ("-") and ci/export-ipa.sh signs it for
# distribution. Automatic signing at archive time used an Apple Development certificate, and every fresh CI
# runner (empty keychain) created a new one through the API key, until the team hit Apple's certificate limit
# (v1.0.6, 2026-12-07; docs/release.md "Certificates").
set -euo pipefail
source "$(dirname "$0")/_env.sh"
LATEST_TAG="$(git -C "$ROOT" describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)"
VERSION="${VERSION:-$LATEST_TAG}"
VERSION="${VERSION#v}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
  || { echo "error: version '$VERSION' is not X.Y.Z: set VERSION=X.Y.Z (no v* tag to default to)" >&2; exit 1; }
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
rm -rf "$ARCHIVE"
# A command-line setting beats the xcconfig; an exported env var alone doesn't (the xcconfig sets it empty).
server=()
if [ -n "${LA_CARTE_DEFAULT_API_URL:-}" ]; then
  server=(LA_CARTE_DEFAULT_API_URL="$LA_CARTE_DEFAULT_API_URL")
elif [ -n "${CI:-}" ]; then
  echo "error: LA_CARTE_DEFAULT_API_URL is not set (repository variable, docs/release.md)" >&2
  exit 1
fi

# Xcode refuses an ad hoc identity for targets with these entitlements (App Group, Sign in with Apple),
# so build unsigned, then sign below.
xcodebuild archive \
  -project "$ROOT/ios/LaCarte.xcodeproj" \
  -scheme LaCarte \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "$ARCHIVE" \
  -skipMacroValidation \
  CODE_SIGNING_ALLOWED=NO \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  ${server[@]+"${server[@]}"} \
  -quiet

# Ad hoc signature carrying the target's entitlements file, its $(VARS) expanded from the target's build settings.
# The export keeps these entitlements in the distribution signature (ci/verify-ipa.sh checks them).
adhoc_sign() {
  local bundle="$1" target settings file out var value
  target="$(basename "${bundle%.*}")"
  settings="$(xcodebuild -showBuildSettings -project "$ROOT/ios/LaCarte.xcodeproj" -target "$target" \
    -configuration Release -sdk iphoneos 2>/dev/null)"
  file="$(sed -n 's/^ *CODE_SIGN_ENTITLEMENTS = //p' <<<"$settings")"
  [ -n "$file" ] || { echo "error: $target has no CODE_SIGN_ENTITLEMENTS" >&2; exit 1; }
  out="$BUILD/$target.entitlements"
  cp "$ROOT/ios/$file" "$out"
  for var in $(grep -o '\$([A-Z_]*)' "$out" | tr -d '$()' | sort -u); do
    value="$(sed -n "s/^ *$var = //p" <<<"$settings")"
    [ -n "$value" ] || { echo "error: $target: \$($var) is empty" >&2; exit 1; }
    sed -i '' "s|\$($var)|$value|g" "$out"
  done
  codesign --force --sign - --entitlements "$out" --generate-entitlement-der "$bundle"
}
APP="$ARCHIVE/Products/Applications/LaCarte.app"
# Extensions first: the app's signature seals them.
for appex in "$APP"/PlugIns/*.appex; do adhoc_sign "$appex"; done
adhoc_sign "$APP"
# An unsigned build leaves the archive's team empty; the export signs for this one (ExportOptions teamID too).
plutil -replace ApplicationProperties.Team -string "$TEAM_ID" "$ARCHIVE/Info.plist"
echo "==> Archived $VERSION ($BUILD_NUMBER) → $ARCHIVE"

#!/bin/bash
# Sanity checks on the exported .ipa, for the app and every embedded extension (spec 007: the widget):
# signature valid, Ad Hoc profile for the right bundle ID, which devices can install it, the App Group, and
# Sign in with Apple (spec 030f) on the app only, and the server URL (spec 030c) in the app and every extension.
# EXPORT_METHOD=appstore (scripts/ios-testflight.sh): an App Store profile instead (no device list).
set -euo pipefail
source "$(dirname "$0")/_env.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
unzip -q "$IPA" -d "$TMP"
APP="$(echo "$TMP"/Payload/*.app)"
PREFIX="$(signing_setting LA_CARTE_BUNDLE_ID_PREFIX)"
GROUP="group.$PREFIX.app"
APPSTORE=0; [ "${EXPORT_METHOD:-adhoc}" = appstore ] && APPSTORE=1
KIND="Ad Hoc"; [ $APPSTORE = 1 ] && KIND="App Store"
shopt -s nullglob
APPEXES=("$APP"/PlugIns/*.appex)

# Prints the value at a key path in a plist (keys may contain dots, so not plutil -extract) as JSON.
plist_get() {
  python3 -I -c '
import json, plistlib, sys
v = plistlib.load(open(sys.argv[1], "rb"))
for k in sys.argv[2:]:
    v = v.get(k) if isinstance(v, dict) else None
print(json.dumps(v, sort_keys=True))' "$@"
}

codesign --verify --deep --strict "$APP"
echo "✓ codesign valid (app and ${#APPEXES[@]} extension(s))"

# check_bundle <bundle> <expected bundle ID>: prints the bundle's device list to $TMP/<name>.devices.
check_bundle() {
  local bundle="$1" expected_id="$2" name; name="$(basename "$bundle")"
  local id; id="$(plutil -extract CFBundleIdentifier raw "$bundle/Info.plist")"
  [ "$id" = "$expected_id" ] || { echo "✗ $name: bundle ID $id, expected $expected_id"; exit 1; }
  codesign --verify --strict "$bundle"

  local profile="$TMP/$name.profile.plist"
  security cms -D -i "$bundle/embedded.mobileprovision" > "$profile"
  [ "$(plist_get "$profile" Entitlements get-task-allow)" = "false" ] \
    || { echo "✗ $name: development profile, expected $KIND"; exit 1; }
  [ "$(plist_get "$profile" Entitlements application-identifier)" = "\"$TEAM_ID.$id\"" ] \
    || { echo "✗ $name: profile is not for $TEAM_ID.$id"; exit 1; }
  local devices; devices="$(plist_get "$profile" ProvisionedDevices)"
  if [ $APPSTORE = 1 ]; then
    [ "$devices" = "null" ] && [ "$(plist_get "$profile" Entitlements beta-reports-active)" = "true" ] \
      || { echo "✗ $name: not an App Store profile (has devices or no beta-reports-active)"; exit 1; }
  else
    [ "$devices" != "null" ] && [ "$devices" != "[]" ] || { echo "✗ $name: profile has no ProvisionedDevices"; exit 1; }
  fi
  echo "$devices" | tr -d '[]" ' | tr ',' '\n' | grep -v '^null$' | sort > "$TMP/$name.devices" || true

  codesign -d --entitlements - --xml "$bundle" > "$TMP/$name.entitlements.plist" 2>/dev/null
  # With an extension, both targets share the App Group: the signature must carry it, and the profile allow it.
  if [ ${#APPEXES[@]} -gt 0 ]; then
    [ "$(plist_get "$TMP/$name.entitlements.plist" com.apple.security.application-groups)" = "[\"$GROUP\"]" ] \
      || { echo "✗ $name: signed App Groups $(plist_get "$TMP/$name.entitlements.plist" com.apple.security.application-groups), expected [\"$GROUP\"]"; exit 1; }
    plist_get "$profile" Entitlements com.apple.security.application-groups | grep -q "\"$GROUP\"" \
      || { echo "✗ $name: profile doesn't include App Group $GROUP"; exit 1; }
  fi
  echo "✓ $name ($id): $KIND profile '$(plist_get "$profile" Name | tr -d '"')'$([ $APPSTORE = 1 ] || echo ", $(wc -l < "$TMP/$name.devices" | tr -d ' ') device(s)")"
}

# check_server <bundle>: LaCarteDefaultAPIURL is an https URL with a host. Not printed: CI logs are public.
check_server() {
  local url problem=""; url="$(plutil -extract LaCarteDefaultAPIURL raw "$1/Info.plist" 2>/dev/null || true)"
  if [ -z "$url" ]; then problem="empty"
  elif ! [[ "$url" =~ ^https://[^/[:space:]\$]+ ]]; then problem="not https://<host>"; fi
  [ -z "$problem" ] \
    || { echo "✗ $(basename "$1"): LaCarteDefaultAPIURL is $problem: set LA_CARTE_DEFAULT_API_URL (docs/release.md)"; exit 1; }
}

check_bundle "$APP" "$PREFIX.app"
check_server "$APP"
# Sign in with Apple (spec 030f): signed into the app, allowed by its profile. The profile only has it once the
# capability is on the App ID (docs/release.md "Sign in with Apple").
APP_NAME="$(basename "$APP")"
[ "$(plist_get "$TMP/$APP_NAME.entitlements.plist" com.apple.developer.applesignin)" = '["Default"]' ] \
  || { echo "✗ $APP_NAME: signed Sign in with Apple $(plist_get "$TMP/$APP_NAME.entitlements.plist" com.apple.developer.applesignin), expected [\"Default\"] (ios/Config/LaCarte.entitlements)"; exit 1; }
plist_get "$TMP/$APP_NAME.profile.plist" Entitlements com.apple.developer.applesignin | grep -q '"Default"' \
  || { echo "✗ $APP_NAME: profile doesn't include Sign in with Apple: enable it on the App ID (docs/release.md) and re-run"; exit 1; }
for appex in ${APPEXES[@]+"${APPEXES[@]}"}; do  # bash 3.2: empty array + set -u
  check_bundle "$appex" "$PREFIX.app.widget"
  check_server "$appex"
  # The phone needs its UDID in every embedded profile, or the whole install fails.
  diff -q "$TMP/$(basename "$APP").devices" "$TMP/$(basename "$appex").devices" >/dev/null \
    || { echo "✗ $(basename "$appex"): device list differs from the app's (re-run the build so Xcode regenerates both profiles)"; exit 1; }
  # The widget never signs in: Sign in with Apple stays out of its entitlements.
  [ "$(plist_get "$TMP/$(basename "$appex").entitlements.plist" com.apple.developer.applesignin)" = "null" ] \
    || { echo "✗ $(basename "$appex"): signed with Sign in with Apple, expected only the app (ios/Config/LaCarteWidget.entitlements)"; exit 1; }
done
echo "✓ Sign in with Apple signed and provisioned on the app only"
echo "✓ server URL set (https) on every target"
[ ${#APPEXES[@]} -eq 0 ] || echo "✓ App Group $GROUP signed and provisioned on every target"

if [ $APPSTORE = 0 ]; then
  echo "✓ installs on:"
  sed 's/^/    /' "$TMP/$(basename "$APP").devices"
fi
echo "✓ version $(plutil -extract CFBundleShortVersionString raw "$APP/Info.plist") ($(plutil -extract CFBundleVersion raw "$APP/Info.plist"))"

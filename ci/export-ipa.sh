#!/bin/bash
# Exports the archive as an .ipa.
#   EXPORT_METHOD=adhoc (default)  Ad Hoc: installs on devices registered on the team
#   EXPORT_METHOD=appstore         App Store Connect / TestFlight; with UPLOAD=1, uploads instead of writing the .ipa
set -euo pipefail
source "$(dirname "$0")/_env.sh"
case "${EXPORT_METHOD:-adhoc}" in
  adhoc) NAME=AdHoc ;;
  appstore) NAME=AppStore ;;
  *) echo "error: EXPORT_METHOD must be adhoc or appstore" >&2; exit 1 ;;
esac
flags="$(auth_flags)"
# ExportOptions gets the team from Signing.xcconfig (see _env.sh), not a hard-coded value.
OPTIONS="$BUILD/ExportOptions-$NAME.plist"
cp "$ROOT/ios/Config/ExportOptions-$NAME.plist" "$OPTIONS"
plutil -insert teamID -string "$TEAM_ID" "$OPTIONS"
if [ "${UPLOAD:-0}" = 1 ]; then
  [ "$NAME" = AppStore ] || { echo "error: UPLOAD=1 needs EXPORT_METHOD=appstore" >&2; exit 1; }
  plutil -replace destination -string upload "$OPTIONS"
  OUT="$BUILD/upload"  # xcodebuild writes its logs here; the exported .ipa stays in place
else
  OUT="$EXPORT"
fi
rm -rf "$OUT"

# shellcheck disable=SC2086  # $flags is a word list
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportPath "$OUT" \
  -exportOptionsPlist "$OPTIONS" \
  $flags
if [ "$OUT" = "$EXPORT" ]; then echo "==> Exported $IPA ($NAME)"; else echo "==> Uploaded to App Store Connect"; fi

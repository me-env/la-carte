#!/usr/bin/env bash
# TestFlight build: archive, export for App Store Connect, verify, upload. Twin of scripts/ios-adhoc.sh.
#   scripts/ios-testflight.sh                 archive + export + verify + upload (Xcode account)
#                                             with an API key, also waits for processing and adds the build
#                                             to every internal TestFlight group (ci/testflight-groups.sh)
#   scripts/ios-testflight.sh --no-upload     stop after verify (build/export/LaCarte.ipa, App Store signed)
#   AC_API_KEY_PATH=/path/AuthKey_<KEY_ID>.p8 ASC_KEY_ID=<KEY_ID> scripts/ios-testflight.sh   with an API key
# Version: VERSION=X.Y.Z, else the latest v* tag (none: error). CI releases come from tags (docs/release.md).
# Build number: ci/archive.sh's UTC timestamp (YYYYMMDDHHMM) unless BUILD_NUMBER is set. It must be higher
# than every build already uploaded for the same version, so don't mix in small numbers (docs/release.md).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UPLOAD=1
[ "${1:-}" = "--no-upload" ] && UPLOAD=0
# A key decoded from AC_API_KEY_BASE64 lands in build/; never leave it behind.
trap 'rm -f "$ROOT/build/asc-key.p8"' EXIT
export EXPORT_METHOD=appstore
"$ROOT/ci/archive.sh"
"$ROOT/ci/export-ipa.sh"
"$ROOT/ci/verify-ipa.sh"
if [ "$UPLOAD" = 1 ]; then
  UPLOAD=1 "$ROOT/ci/export-ipa.sh"
  if [ -n "${AC_API_KEY_PATH:-}${AC_API_KEY_BASE64:-}" ]; then
    "$ROOT/ci/testflight-groups.sh"
  else
    echo "==> Uploaded. No API key: add the build to the internal groups in App Store Connect → TestFlight once processed."
  fi
fi

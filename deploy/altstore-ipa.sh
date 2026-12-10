#!/bin/sh
# Build an unsigned MyHealthTrackr .ipa for AltStore to sign and install.
#
# Usage (from the repository root):
#   deploy/altstore-ipa.sh
#
# Writes myhealthtrackr_application/build/MyHealthTrackr.ipa. AltStore signs
# it with your Apple ID and refreshes it over Wi-Fi every few days while
# AltServer is running on this Mac, so it does not expire after 7 days.
# Rebuild and re-add it in AltStore only when the app's code changes.
#
# Optional: API_BASE_URL=https://... deploy/altstore-ipa.sh to point at another API.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT/myhealthtrackr_application"
FLUTTER="${FLUTTER:-$HOME/sdks/flutter/bin/flutter}"
DERIVED="${TMPDIR:-/tmp}/myhealthtrackr-altstore-build"
OUT="$APP_DIR/build/MyHealthTrackr.ipa"
export LANG="${LANG:-en_US.UTF-8}"

DEFINES=""
if [ -n "${API_BASE_URL:-}" ]; then
  DEFINES="--dart-define=API_BASE_URL=$API_BASE_URL"
fi

cd "$APP_DIR"
# shellcheck disable=SC2086
"$FLUTTER" build ios --release --config-only --no-codesign $DEFINES

cd ios
xcodebuild -workspace Runner.xcworkspace -scheme Runner -configuration Release \
  -destination "generic/platform=iOS" -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  -quiet build

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir "$STAGE/Payload"
cp -R "$DERIVED/Build/Products/Release-iphoneos/Runner.app" "$STAGE/Payload/"
mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"
(cd "$STAGE" && zip -qry "$OUT" Payload)

echo "Built $OUT ($(du -h "$OUT" | cut -f1))."
echo "AirDrop it to your iPhone (Save to Files), then in AltStore: My Apps > + > pick the file."

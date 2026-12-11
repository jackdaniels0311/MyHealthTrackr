#!/bin/sh
# Build MyHealthTrackr in release mode and install it on a plugged-in iPhone.
#
# Usage (from the repository root, with the iPhone plugged in and unlocked):
#   deploy/iphone.sh
#
# The app is signed with Xcode's free Personal Team, so each install stops
# opening after 7 days. Running this again rebuilds, renews the provisioning
# profile and reinstalls over the top. Your data lives on the server, so
# nothing is lost.
#
# Optional: API_BASE_URL=http://... deploy/iphone.sh to point at another API.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT/myhealthtrackr_application"
FLUTTER="${FLUTTER:-$HOME/sdks/flutter/bin/flutter}"
DERIVED="${TMPDIR:-/tmp}/myhealthtrackr-iphone-build"
BUNDLE_ID="com.jackdaniels.MyHealthTrackr"
export LANG="${LANG:-en_US.UTF-8}"

# First connected physical iPhone (simulators report Reality "simulated").
DEVICE="${IPHONE_UDID:-$(xcrun devicectl list devices --hide-default-columns \
  --columns Identifier Model Reality 2>/dev/null \
  | awk '/iPhone/ && !/simulated/ {print $1; exit}')}"
if [ -z "$DEVICE" ]; then
  echo "No iPhone found. Plug it in, unlock it and tap Trust if asked." >&2
  exit 1
fi
echo "Installing on iPhone $DEVICE"
# Pair if needed (the phone may ask to Trust this Mac); harmless when already paired.
xcrun devicectl manage pair --device "$DEVICE" >/dev/null 2>&1 || true

DEFINES=""
if [ -n "${API_BASE_URL:-}" ]; then
  DEFINES="--dart-define=API_BASE_URL=$API_BASE_URL"
fi

# Xcode reuses a cached profile until it expires, so a reinstall alone would
# not push the 7-day limit back. Remove this app's cached profile once it is
# older than RENEW_AFTER_HOURS (default 24) so Xcode makes a fresh one.
PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
NOW="$(date +%s)"
for P in "$PROFILES"/*.mobileprovision; do
  [ -f "$P" ] || continue
  PL="$(security cms -D -i "$P" 2>/dev/null)" || continue
  APPID="$(printf '%s' "$PL" | plutil -extract Entitlements.application-identifier raw - 2>/dev/null || true)"
  # The app and its home screen widget each have a profile.
  case "$APPID" in *".$BUNDLE_ID" | *".$BUNDLE_ID".*) ;; *) continue ;; esac
  CREATED="$(printf '%s' "$PL" | plutil -extract CreationDate raw -)"
  CREATED_S="$(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$CREATED" +%s)"
  if [ $((NOW - CREATED_S)) -ge $((${RENEW_AFTER_HOURS:-24} * 3600)) ]; then
    echo "Renewing provisioning profile made $CREATED"
    rm -f "$P"
  fi
done

cd "$APP_DIR"
# shellcheck disable=SC2086
"$FLUTTER" build ios --release --config-only --no-codesign $DEFINES

cd ios
xcodebuild -workspace Runner.xcworkspace -scheme Runner -configuration Release \
  -destination "generic/platform=iOS" -derivedDataPath "$DERIVED" \
  -allowProvisioningUpdates -quiet build

APP="$DERIVED/Build/Products/Release-iphoneos/Runner.app"
xcrun devicectl device install app --device "$DEVICE" "$APP"
[ -n "${NO_LAUNCH:-}" ] || xcrun devicectl device process launch --device "$DEVICE" "$BUNDLE_ID" \
  || echo "Installed. Open MyHealthTrackr on the phone (the first time, trust the developer in Settings > General > VPN & Device Management)."

EXPIRES="$(security cms -D -i "$APP/embedded.mobileprovision" | plutil -extract ExpirationDate raw -)"
echo "Done. This install works until $EXPIRES (UTC). Run deploy/iphone.sh again before then."

#!/bin/sh
# Keep MyHealthTrackr from expiring on the iPhone, without AltStore.
#
#   deploy/iphone-auto-renew.sh install    # schedule it (twice a day, from now on)
#   deploy/iphone-auto-renew.sh uninstall  # stop the schedule
#   deploy/iphone-auto-renew.sh run        # what the schedule runs
#   deploy/iphone-auto-renew.sh status     # last result and when it expires
#
# The schedule calls "run" at 09:13 and 19:13 (and on wake if the Mac was
# asleep then). "run" does nothing until the last good install is 3 days old,
# then rebuilds with a fresh 7-day profile and installs it over Wi-Fi (or
# USB). If the phone isn't reachable it tries again at the next slot, so
# there are several chances before the 7 days run out.
#
# Needs: Mac awake and logged in at some point, iPhone on the same Wi-Fi with
# "Show this iPhone when on Wi-Fi" ticked in Finder, Xcode signed in to your
# Apple ID.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LABEL="com.jackdaniels.myhealthtrackr.renew"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
STATE="$HOME/Library/Application Support/MyHealthTrackr"
STAMP="$STATE/last-install"
LOG="$HOME/Library/Logs/MyHealthTrackr-renew.log"
RENEW_AFTER_DAYS="${RENEW_AFTER_DAYS:-3}"

notify() {
  osascript -e "display notification \"$1\" with title \"MyHealthTrackr\"" >/dev/null 2>&1 || true
}

case "${1:-run}" in
install)
  mkdir -p "$HOME/Library/LaunchAgents" "$STATE"
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$ROOT/deploy/iphone-auto-renew.sh</string><string>run</string></array>
  <key>StartCalendarInterval</key>
  <array>
    <dict><key>Hour</key><integer>9</integer><key>Minute</key><integer>13</integer></dict>
    <dict><key>Hour</key><integer>19</integer><key>Minute</key><integer>13</integer></dict>
  </array>
  <key>EnvironmentVariables</key>
  <dict><key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string></dict>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
EOF
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$PLIST"
  echo "Scheduled. Log: $LOG"
  ;;
uninstall)
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  rm -f "$PLIST"
  echo "Schedule removed."
  ;;
status)
  if [ -f "$STAMP" ]; then cat "$STAMP"; else echo "No scheduled install has succeeded yet."; fi
  launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1 && echo "Schedule: on" || echo "Schedule: off"
  ;;
run)
  mkdir -p "$STATE"
  echo "--- $(date)"
  if [ -f "$STAMP" ]; then
    AGE=$(( $(date +%s) - $(stat -f %m "$STAMP") ))
    if [ "$AGE" -lt $((RENEW_AFTER_DAYS * 86400)) ]; then
      echo "Last install is $((AGE / 3600))h old; nothing to do."
      exit 0
    fi
  fi
  if OUT="$(NO_LAUNCH=1 RENEW_AFTER_HOURS=0 "$ROOT/deploy/iphone.sh" 2>&1)"; then
    printf '%s\n' "$OUT" | tail -2
    printf '%s\n' "$OUT" | grep '^Done\.' > "$STAMP"
    notify "Renewed on your iPhone for another 7 days."
  else
    printf '%s\n' "$OUT" | tail -15
    echo "Renew failed; will retry at the next slot."
    # Only nag when it's getting close to expiring.
    if [ ! -f "$STAMP" ] || [ $(( $(date +%s) - $(stat -f %m "$STAMP") )) -gt $((5 * 86400)) ]; then
      notify "Couldn't renew the app. Put your iPhone on home Wi-Fi or plug it in, then run deploy/iphone.sh."
    fi
    exit 1
  fi
  ;;
*)
  echo "Usage: $0 install|uninstall|run|status" >&2
  exit 2
  ;;
esac

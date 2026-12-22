#!/bin/bash
# Opens a built app in the simulator with a simulated ski day and photographs each screen.
# Usage: screenshots.sh boot|shoot phone|watch
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p screenshots
products=build/Build/Products
bundle=io.github.yassan01.skitracker

if [ "$2" = watch ]; then
  want='^Apple Watch Series \d+ \(4[56]mm\)$'
  bundle=$bundle.watchkitapp
  built=$products/Release-watchsimulator/SkiTrackerWatch.app
  screens="start expiring run lift warning controls record"
else
  want='^iPhone \d+ Pro$'
  built=$products/Release-iphonesimulator/SkiTracker.app
  screens="today expiring run lift day track map season card share friends group record photos photocard viewer"
fi

device=$(xcrun simctl list devices available --json | python3 -c '
import json, re, sys
runtimes = json.load(sys.stdin)["devices"]
found = [d for k in sorted(runtimes, reverse=True) for d in runtimes[k] if re.search(sys.argv[1], d["name"])]
print(found[0]["udid"])' "$want")

if [ "$1" = boot ]; then
  xcrun simctl boot "$device" || true
  exit 0
fi

xcrun simctl bootstatus "$device" -b >/dev/null
if [ "$2" = phone ]; then
  xcrun simctl status_bar "$device" override --time 12:06 --batteryState charged --batteryLevel 100 --cellularBars 4 || true
fi
xcrun simctl install "$device" "$built"
xcrun simctl privacy "$device" grant location "$bundle" || true
if [ "$2" = phone ]; then
  xcrun simctl privacy "$device" grant photos "$bundle" || true
  # simctl writes the old kind of photo permission, which iOS then ignores. Version 2 is the current kind.
  permissions=~/Library/Developer/CoreSimulator/Devices/$device/data/Library/TCC/TCC.db
  sqlite3 "$permissions" "UPDATE access SET auth_value = 2, auth_version = 2 WHERE service = 'kTCCServicePhotos'" || true
  xcrun simctl spawn "$device" launchctl stop com.apple.tccd || true
  echo "photo permission: $(sqlite3 "$permissions" "SELECT client, auth_value, auth_version FROM access WHERE service LIKE 'kTCCServicePhotos%'" | tr '\n' ' ')"
  # The simulator shares the Mac's network, so the app talks to a real friends server.
  PORT=8787 node server/server.js &
  server=$!
  trap 'kill $server' EXIT
fi
xcrun simctl location "$device" set 47.05,11.45 || true
ready=$(xcrun simctl get_app_container "$device" "$bundle" data)/tmp/ready
note=${ready%ready}note

failed=0
for screen in $screens; do
  rm -f "$ready" "$note"
  case $screen in
    share|photocard) expected="card 1080x1350" ;;
    photos|viewer) expected="4 photos" ;;
    friends|group) expected="3 friends, no problem" ;;
    *) expected= ;;
  esac
  xcrun simctl launch --terminate-running-process "$device" "$bundle" -demo "$screen" -AppleLocale en_AT -AppleLanguages "(en)" >/dev/null
  waited=0
  until [ -e "$ready" ] || [ $waited -ge 45 ]; do sleep 1; waited=$((waited + 1)); done
  if [ ! -e "$ready" ]; then
    echo "error: $2-$screen never appeared"
    failed=1
  fi
  if [ -n "$expected" ]; then
    until [ -e "$note" ] || [ $waited -ge 45 ]; do sleep 1; waited=$((waited + 1)); done
    found=$(cat "$note" 2>/dev/null || true)
    echo "$2-$screen found: $found"
    if [ "$found" != "$expected" ]; then
      echo "error: $2-$screen should have found: $expected"
      failed=1
    fi
  fi
  # Let animations finish, and give maps time to load.
  case $screen in track|map|record|photos|photocard|viewer|friends|group) sleep 6 ;; *) sleep 2 ;; esac
  running=$(xcrun simctl spawn "$device" launchctl list)
  if [[ $running != *"$bundle"* ]]; then
    echo "error: $2-$screen closed by itself"
    failed=1
  fi
  xcrun simctl io "$device" screenshot "screenshots/$2-$screen.png" 2>/dev/null
  echo "$2-$screen after ${waited}s"
done
if [ $failed = 1 ]; then
  find ~/Library/Logs/DiagnosticReports -name 'SkiTracker*' 2>/dev/null | head -1 | while read -r report; do
    python3 -c '
import json, sys
body = json.loads(open(sys.argv[1]).read().split("\n", 1)[1])
print("error: crashed:", body.get("exception"), body.get("asi"))
for f in body["threads"][body.get("faultingThread", 0)]["frames"][:15]: print("  ", f.get("symbol"), f.get("sourceFile"), f.get("sourceLine"))' "$report" || true
  done
fi
exit $failed

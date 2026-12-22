#!/bin/bash
# Opens a built app in the simulator with a simulated ski day and photographs each screen.
# Usage: screenshots.sh phone|watch
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p screenshots
products=build/Build/Products
app=io.github.yassan01.skitracker

device() {
  xcrun simctl list devices available --json | python3 -c '
import json, re, sys
want = re.compile(sys.argv[1])
runtimes = json.load(sys.stdin)["devices"]
found = [(k, d) for k in sorted(runtimes, reverse=True) for d in runtimes[k] if want.search(d["name"])]
print(found[0][1]["udid"] if found else "")
print(found[0] if found else "none", file=sys.stderr)' "$1"
}

shoot() { # device, bundle, prefix, screens...
  local id=$1 bundle=$2 prefix=$3
  shift 3
  for screen in "$@"; do
    xcrun simctl launch --terminate-running-process "$id" "$bundle" -demo "$screen" -AppleLocale en_AT -AppleLanguages "(en)" >/dev/null
    case $screen in track|map) sleep 8 ;; *) sleep 4 ;; esac
    xcrun simctl io "$id" screenshot "screenshots/$prefix-$screen.png" 2>/dev/null
    echo "$prefix-$screen"
  done
}

if [ "${1:-phone}" = watch ]; then
  watch=$(device '^Apple Watch Series \d+ \(4[56]mm\)$')
  xcrun simctl bootstatus "$watch" -b >/dev/null
  xcrun simctl install "$watch" "$products/Debug-watchsimulator/SkiTrackerWatch.app"
  shoot "$watch" "$app.watchkitapp" watch start run lift warning controls
else
  phone=$(device '^iPhone \d+ Pro$')
  xcrun simctl bootstatus "$phone" -b >/dev/null
  xcrun simctl status_bar "$phone" override --time 12:06 --batteryState charged --batteryLevel 100 --cellularBars 4 || true
  xcrun simctl install "$phone" "$products/Debug-iphonesimulator/SkiTracker.app"
  xcrun simctl privacy "$phone" grant location "$app" || true
  shoot "$phone" "$app" phone today run lift day track map season
fi

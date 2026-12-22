#!/bin/bash
# Builds SkiTracker.ipa for a real iPhone and Watch. It belongs to no Apple account:
# the program that installs it signs it with yours.
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf build/device build/ipa
mkdir -p build/ipa/Payload

xcodebuild -project SkiTracker.xcodeproj -scheme SkiTracker -destination 'generic/platform=iOS' \
  -derivedDataPath build/device -configuration Release CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" \
  CODE_SIGNING_ALLOWED=NO build > build/device.log 2>&1 \
  || { grep -E "error:" build/device.log | sort -u; tail -30 build/device.log; exit 1; }

cp -R build/device/Build/Products/Release-iphoneos/SkiTracker.app build/ipa/Payload/
app=build/ipa/Payload/SkiTracker.app
watch=$app/Watch/SkiTrackerWatch.app
widgets=$app/PlugIns/SkiTrackerWidgets.appex

# A placeholder signature leaves room for the real one and records that the watch needs Health.
codesign --force --sign - "$widgets"
codesign --force --sign - --entitlements Watch/Watch.entitlements "$watch"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"

fail() { echo "error: $1"; exit 1; }
value() { plutil -extract "$2" raw "$1/Info.plist"; }
id=$(value "$app" CFBundleIdentifier)
[ "$(value "$watch" WKCompanionAppBundleIdentifier)" = "$id" ] || fail "the watch app belongs to another iPhone app"
for part in "$app" "$watch" "$widgets"; do
  case $(value "$part" CFBundleIdentifier) in "$id"|"$id".*) ;; *) fail "$part has an unrelated identifier" ;; esac
  value "$part" CFBundleName >/dev/null
  echo "$(value "$part" CFBundleIdentifier) $(value "$part" CFBundleShortVersionString) ($(value "$part" CFBundleVersion)), needs $(value "$part" MinimumOSVersion), runs on $(lipo -archs "$part/$(value "$part" CFBundleExecutable)")"
done
lipo "$watch/$(value "$watch" CFBundleExecutable)" -verify_arch arm64_32 || fail "the watch app misses older watches"
value "$watch" NSHealthShareUsageDescription >/dev/null
[ "$(value "$watch" UIBackgroundModes.0)" = location ] || fail "the watch app may not record in the background"
codesign -d --entitlements - --xml "$watch" 2>/dev/null | grep -q com.apple.developer.healthkit || fail "the watch app does not ask for Health"
[ -z "$(find "$app" -name embedded.mobileprovision)" ] || fail "contains someone's signing profile"

(cd build/ipa && zip -qry ../SkiTracker.ipa Payload)
shasum -a 256 build/SkiTracker.ipa
du -h build/SkiTracker.ipa

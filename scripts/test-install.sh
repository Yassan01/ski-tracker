#!/bin/bash
# Tests Install.command with a pretend Xcode, iPhone and Watch. Needs a Mac, but changes nothing on it.
set -uo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
export HOME=$box/home FAKE=$box/fake
data="$HOME/Library/Application Support/Ski Tracker"
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
repo="$HOME/ski & tracker"
mkdir -p "$FAKE/bin" "$repo/scripts" "$repo/SkiTracker.xcodeproj" "$HOME/Applications/Xcode.app/Contents"
cp Install.command "$repo/"
touch "$repo/SkiTracker.xcodeproj/project.pbxproj"
now=$(date +%s)
day=86400
failed=0

echo "== The real tools"
/usr/bin/jq --version
xcrun devicectl list devices --timeout 5 --json-output "$box/real.json" >/dev/null && jq -c '.result.devices | length' "$box/real.json"
xcrun devicectl device install app --help | grep -E "^USAGE|--device|--timeout"
xcrun devicectl device info lockState --help | grep -E "^USAGE"
xcrun devicectl manage pair --help | grep -E "^USAGE"
xcodebuild -help 2>&1 | grep -E "allowProvisioning|destination-timeout|checkFirstLaunch|downloadPlatform"

echo "== Pretend tools"
cat >"$FAKE/bin/sign" <<'FAKE'
#!/bin/bash
# Wraps a list the way Apple's signature does: unreadable bytes directly before and after it.
{ printf '0\202\377\000\001\n\000\240\202'; cat "$1"; printf '\000\240\202\n\377\000'; } >"$2"
FAKE
cat >"$repo/scripts/generate.sh" <<'FAKE'
FAKE
cat >"$FAKE/bin/xcodebuild" <<'FAKE'
#!/bin/bash
# Like Xcode: signs with a saved permission if there is one, and only asks Apple for a new one if there isn't.
echo "xcodebuild $*" >>"$FAKE/calls"
case "$*" in -checkFirstLaunchStatus) exit 0 ;; esac
[ -e "$FAKE/broken" ] && { echo "error: No Accounts: Add a new account in Accounts settings."; exit 65; }
case "$*" in *id=WATCH1*) echo WATCH1 >>"$FAKE/known" ;; *id=PHONE2*) echo PHONE2 >>"$FAKE/known" ;; esac
case "$*" in *generic/platform=iOS*) ;; *) exit 0 ;; esac
[ -s "$FAKE/known" ] || { echo "error: Your team has no devices from which to generate a provisioning profile."; exit 65; }
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles"
while [ $# -gt 0 ]; do [ "$1" = -derivedDataPath ] && out=$2/Build/Products/Release-iphoneos/SkiTracker.app; shift; done
permit() {
  local saved=$profiles/$1.mobileprovision
  if [ ! -e "$saved" ]; then
    cat >"$FAKE/plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Entitlements</key><dict><key>application-identifier</key><string>ABCDE12345.io.github.yassan01.$1</string></dict>
<key>ExpirationDate</key><date>$(date -u -r $(($(date +%s) + 7 * 86400)) +%Y-%m-%dT%H:%M:%SZ)</date>
<key>ProvisionedDevices</key><array>$(sort -u "$FAKE/known" | sed 's/.*/<string>&<\/string>/')</array>
</dict></plist>
PLIST
    printf %s "$(cat "$FAKE/plist")" >"$FAKE/list"
    sign "$FAKE/list" "$saved"
  fi
  mkdir -p "$2" && cp "$saved" "$2/embedded.mobileprovision"
}
permit skitracker "$out"
permit skitracker.widgets "$out/PlugIns/SkiTrackerWidgets.appex"
permit skitracker.watchkitapp "$out/Watch/SkiTrackerWatch.app"
FAKE
cat >"$FAKE/bin/xcrun" <<'FAKE'
#!/bin/bash
echo "xcrun $*" >>"$FAKE/calls"
case "$*" in
  "devicectl list devices"*)
    while [ $# -gt 0 ]; do [ "$1" = --json-output ] && cp "$FAKE/devices.json" "$2"; shift; done ;;
  "devicectl device install app"*)
    case "$*" in *"$(cat "$FAKE/locked" 2>/dev/null || echo nobody)"*) echo "ERROR: The device is locked."; exit 1 ;; esac ;;
esac
FAKE
for tool in launchctl open osascript; do printf '#!/bin/bash\necho "%s $*" >>"$FAKE/calls"\n' $tool >"$FAKE/bin/$tool"; done
cat >"$FAKE/bin/defaults" <<'FAKE'
#!/bin/bash
[ "$3" = IDEProvisioningTeamByIdentifier ] || exit 1
cat <<'LIST'
{
    "11111111-2222-3333-4444-555555555555" =     (
                {
            isFreeProvisioningTeam = 1;
            teamID = ABCDE12345;
            teamName = "Test Person (Personal Team)";
            teamType = "Personal Team";
        }
    );
}
LIST
FAKE
chmod +x "$FAKE"/bin/* "$repo/scripts/generate.sh"
plutil -create xml1 "$HOME/Applications/Xcode.app/Contents/version.plist"
plutil -insert CFBundleShortVersionString -string 99.0 "$HOME/Applications/Xcode.app/Contents/version.plist"
export PATH=$FAKE/bin:$PATH

device() { # type, id, name, state, connection
  printf '{"identifier":"X","connectionProperties":{"pairingState":"paired","tunnelState":"%s","transportType":"%s"},"deviceProperties":{"name":"%s","developerModeStatus":"enabled"},"hardwareProperties":{"deviceType":"%s","udid":"%s","reality":"physical"}}' "$4" "$5" "$3" "$1" "$2"
}
devices() { # state, connection
  printf '{"result":{"devices":[%s,%s,%s,%s]}}' "$(device iPhone PHONE1 "Other iPhone" disconnected wired)" \
    "$(device iPhone PHONE2 "My iPhone" "$1" "$2")" "$(device appleWatch WATCH1 "My Watch" "$1" localNetwork)" \
    "$(device iPad IPAD1 iPad disconnected wired)" >"$FAKE/devices.json"
}
run() { : >"$FAKE/calls"; "$repo/Install.command" "$@" >"$box/output" 2>&1; }
check() { # what, then a command that must succeed
  local what=$1
  shift
  if "$@"; then echo "ok    $what"; else echo "error: $what"; [ $failed = 1 ] || { sed 's/^/      | /' "$FAKE/calls" "$box/output"; tail -5 "$data/log.txt"; } 2>/dev/null; failed=1; fi
}
called() { grep -q -- "$1" "$FAKE/calls"; }
not() { ! "$@"; }
fresh() { [ "$(cat "$data/until-$1")" -gt $((now + 69 * day / 10)) ]; }
age() { # Makes everything look as if this many days are left.
  local file
  for file in built until-phone until-watch; do echo $((now + $1 * day)) >"$data/$file"; done
  for file in "$profiles"/*.mobileprovision; do
    LC_ALL=C sed "s/<date>.*<\/date>/<date>$(date -u -r $((now + $1 * day)) +%Y-%m-%dT%H:%M:%SZ)<\/date>/" "$file" >"$box/old"
    mv "$box/old" "$file"
  done
}

echo "== First time, with two iPhones"
devices connected localNetwork
run <<<"2"
check "installs on the chosen iPhone" called "install app --device PHONE2"
check "installs on the Watch" called "install app --device WATCH1.*/Watch/SkiTrackerWatch.app"
check "leaves the other iPhone alone" not called "install app --device PHONE1"
check "tells Apple about both first" called "platform=watchOS,id=WATCH1"
check "iPhone has 7 days" fresh phone
check "Watch has 7 days" fresh watch
check "turns on the hourly check" called "launchctl bootstrap"
check "the hourly check is written correctly" plutil -lint "$HOME/Library/LaunchAgents/io.github.yassan01.skitracker.renew.plist"
check "it points to this folder" [ "$(plutil -extract ProgramArguments.3 raw -o - "$HOME/Library/LaunchAgents/io.github.yassan01.skitracker.renew.plist")" = "$(cd "$repo" && pwd)/Install.command" ]
check "finishes" grep -q "Done" "$box/output"

echo "== An hour later"
run --auto
check "does nothing" not called "xcodebuild\|devicectl"

echo "== 3 days left"
age 3
run --auto
check "builds again" called "clean build"
check "iPhone has 7 days again" fresh phone
check "Watch has 7 days again" fresh watch
check "no warning" not called osascript

echo "== 3 days left, Watch locked"
age 3
echo WATCH1 >"$FAKE/locked"
run --auto
check "iPhone is renewed" fresh phone
check "Watch isn't" not fresh watch
rm "$FAKE/locked"
run --auto
check "the next hour the Watch is renewed" fresh watch
check "without building again" not called xcodebuild
check "and without touching the iPhone" not called "install app --device PHONE2"

echo "== 1 day left, nobody home"
age 1
devices unavailable localNetwork
run --auto
check "doesn't build" not called xcodebuild
check "warns" called "osascript.*stops working"
run --auto
check "doesn't warn every hour" not called osascript

echo "== 1 day left, signed out of Xcode"
devices disconnected localNetwork
rm -f "$data/told"
touch "$FAKE/broken"
before=$(cat "$profiles"/*.mobileprovision | shasum)
run --auto
check "says what to do" called "osascript.*sign in again"
check "keeps the old permissions" [ "$(cat "$profiles"/*.mobileprovision | shasum)" = "$before" ]
run --auto
check "doesn't keep trying every hour" not called xcodebuild
rm "$FAKE/broken"
run </dev/null
check "a double-click renews at once" fresh watch

echo "== Nothing could be installed"
run --off
echo "device install app" >"$FAKE/locked"
run <<<"2"
check "doesn't claim to be done" not grep -q "Done" "$box/output"
check "says so" grep -q "Nothing was installed" "$box/output"
rm "$FAKE/locked"

echo "== Turned off"
run <<<"2"
check "on" [ -e "$HOME/Library/LaunchAgents/io.github.yassan01.skitracker.renew.plist" ]
run --off
check "removes the hourly check" [ ! -e "$HOME/Library/LaunchAgents/io.github.yassan01.skitracker.renew.plist" ]
exit $failed

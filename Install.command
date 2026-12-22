#!/bin/bash
# Puts Ski Tracker on your iPhone and Apple Watch and keeps it working. Double-click it, or run it in Terminal.
#
# Apps installed with a free Apple ID run for 7 days. After the first time, the Mac renews them by itself
# whenever fewer than 5 days are left and the iPhone or Watch is on the same Wi-Fi.
#
#   ./Install.command         install, or renew right now
#   ./Install.command --off   stop the automatic renewal and forget the devices, for example for a new iPhone
#   ./Install.command --auto  what the Mac runs every hour
set -uo pipefail

id=io.github.yassan01.skitracker
label=$id.renew
data="$HOME/Library/Application Support/Ski Tracker"
agent="$HOME/Library/LaunchAgents/$label.plist"
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
app=$data/SkiTracker.app
day=86400
auto=
tab=$(printf '\t')

say() { if [ -n "$auto" ]; then echo "$(date '+%d %b %H:%M') $*"; else printf '\n%s\n' "$*"; fi; }
fail() { say "$*"; exit 1; }
saved() { cat "$data/$1" 2>/dev/null || echo "${2:-}"; }
save() { printf '%s\n' "$2" >"$data/$1"; }
when() { date -r "$1" '+%A %d %B, %H:%M'; }
name_of() { if [ "$1" = phone ]; then echo iPhone; else echo Watch; fi; }
notify() { osascript -e 'on run argv' -e 'display notification (item 1 of argv) with title "Ski Tracker"' -e 'end run' "$1" >/dev/null 2>&1; }

# Waits a few seconds. Succeeds if the person typed s to skip.
skipped() { local typed=; read -r -t 4 typed; [ "$typed" = s ]; }

only_one_at_a_time() {
  if ! mkdir "$data/lock" 2>/dev/null; then
    kill -0 "$(saved lock/pid 0)" 2>/dev/null && [ "$(saved lock/pid 0)" != 0 ] && fail "Ski Tracker is already being renewed. Try again in a few minutes."
  fi
  save lock/pid $$
  trap 'rm -rf "$data/lock"' EXIT
}

# MARK: Xcode

find_xcode() {
  local found version best=0
  for found in /Applications/Xcode*.app "$HOME"/Applications/Xcode*.app; do
    version=$(plutil -extract CFBundleShortVersionString raw -o - "$found/Contents/version.plist" 2>/dev/null) || continue
    if [ "$(printf '%s\n%s\n' "$best" "$version" | sort -V | tail -1)" = "$version" ]; then
      best=$version
      xcode=$found
    fi
  done
  [ -n "${xcode:-}" ] && export DEVELOPER_DIR="$xcode/Contents/Developer"
}

# One line per team in Xcode's accounts: id, name.
teams() {
  { defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier || defaults read com.apple.dt.Xcode IDEProvisioningTeams; } 2>/dev/null |
    awk -F' = ' '/teamID = /{gsub(/[";]/, "", $2); id = $2} /teamName = /{gsub(/[";]/, "", $2); print id "\t" $2}' | sort -u
}

choose_team() {
  local found
  team=$(saved team)
  [ -n "$team" ] && return
  found=$(teams)
  if [ -z "$found" ]; then
    say "Sign in to Xcode with an Apple ID: in the menu, Xcode → Settings → Accounts, then +.
Any Apple ID works, it doesn't have to be the one on the iPhone. Always use the same one.
If nothing happens here after you signed in: click the blue SkiTracker at the top left in Xcode,
then Signing & Capabilities, and pick your name as the Team."
    open -a "$xcode" SkiTracker.xcodeproj
    while [ -z "$found" ]; do
      sleep 4
      found=$(teams)
      [ -z "$found" ] && found=$(grep -m1 -oE 'DEVELOPMENT_TEAM = "?[A-Z0-9]{10}' SkiTracker.xcodeproj/project.pbxproj | grep -oE '[A-Z0-9]{10}$')
    done
  fi
  pick "Which Apple ID should sign the app?" "$found"
  team=$picked
  save team "$team"
}

# Asks only if there is more than one line. Each line is: value, tab, name.
pick() {
  local count number=
  count=$(printf '%s\n' "$2" | wc -l | tr -d ' ')
  if [ "$count" = 1 ]; then number=1; fi
  while ! [ "${number:-0}" -ge 1 ] 2>/dev/null || [ "$number" -gt "$count" ]; do
    say "$1"
    printf '%s\n' "$2" | awk -F'\t' '{print "  " NR "  " $2}'
    read -r -p "Number: " number || exit 1
  done
  picked=$(printf '%s\n' "$2" | sed -n "${number}p" | cut -f1)
}

# MARK: Devices

# One line per iPhone and Watch: kind, id, paired, Developer Mode, reachable, connection, name.
devices() {
  xcrun devicectl list devices --timeout 15 --json-output "$data/devices.json" >/dev/null 2>&1 || return 1
  jq -r '.result.devices[]
    | .connectionProperties as $c | .hardwareProperties as $h
    | {iPhone: "phone", appleWatch: "watch"}[$h.deviceType // ""] as $kind
    | select($kind != null and ($h.reality // "physical") == "physical" and $h.udid != null)
    | [$kind, $h.udid, $c.pairingState // "-", .deviceProperties.developerModeStatus // "-",
       (if ($c.tunnelState // "unavailable") == "unavailable" then "away" else "here" end),
       $c.transportType // "-", .deviceProperties.name // $h.marketingName // $kind]
    | @tsv' "$data/devices.json"
}

is_here() { devices | awk -F'\t' -v id="$1" '$2 == id && $3 == "paired" && $5 == "here" {found = 1} END {exit !found}'; }

choose_device() {
  local kind=$1 all ready asked=
  if [ -n "$(saved "$kind")" ]; then return; fi
  while :; do
    all=$(devices | awk -F'\t' -v kind="$kind" '$1 == kind')
    ready=$(printf '%s\n' "$all" | awk -F'\t' '$3 == "paired" && $4 == "enabled" {print $2 "\t" $7}')
    [ -n "$ready" ] && break
    if [ -n "$(printf '%s\n' "$all" | awk -F'\t' '$3 == "paired"')" ]; then
      if [ "$asked" != mode ]; then
        asked=mode
        say "On the $(name_of "$kind"), turn on Settings → Privacy & Security → Developer Mode (at the bottom).
It restarts and asks once more. If the switch isn't there, restart the $(name_of "$kind") and look again.
I'm waiting for it. To go on without the $(name_of "$kind"), type s and press Return."
      fi
    elif [ -z "$asked" ]; then
      asked=pair
      if [ "$kind" = phone ]; then
        say "Connect the iPhone with a cable, unlock it, and tap Trust when it asks.
I'm waiting for it. To go on without the iPhone, type s and press Return."
      else
        say "Now the Watch. Keep it unlocked on your wrist, next to the iPhone. Wi-Fi and Bluetooth must be on for both.
In Xcode, open Window → Devices and Simulators (or Device Hub), and pair the Watch if it's offered there.
Confirm on the Watch if it asks. The first time takes several minutes.
I'm waiting for it. To go on without the Watch, type s and press Return."
      fi
      open -a "$xcode" SkiTracker.xcodeproj
    fi
    if [ "$kind" = phone ]; then
      printf '%s\n' "$all" | awk -F'\t' '$3 != "paired" && $6 == "wired" {print $2}' | while read -r unpaired; do
        xcrun devicectl manage pair --device "$unpaired" --timeout 30 >/dev/null 2>&1 </dev/null
      done
    fi
    if skipped; then return; fi
  done
  pick "Which $(name_of "$kind") should get the app?" "$ready"
  save "$kind" "$picked"
}

# MARK: Building

# Apple's permission for an app is a readable list inside a signature.
permission() { LC_ALL=C sed -n -e '/<?xml/,/<\/plist>/{' -e 's/^.*<?xml/<?xml/' -e 's/<\/plist>.*$/<\/plist>/' -e p -e '}' "$1" 2>/dev/null; }
field() { permission "$1" | plutil -extract "$2" raw -o - - 2>/dev/null; }

# When the first of the app's parts stops working, in seconds since 1970.
app_until() {
  local file text first=
  for file in "$app"/embedded.mobileprovision "$app"/PlugIns/*/embedded.mobileprovision "$app"/Watch/*/embedded.mobileprovision; do
    text=$(field "$file" ExpirationDate) && text=$(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$text" +%s 2>/dev/null) || { echo 0; return; }
    if [ -z "$first" ] || [ "$text" -lt "$first" ]; then first=$text; fi
  done
  echo "${first:-0}"
}

xcode_build() {
  xcodebuild -project SkiTracker.xcodeproj -configuration Release -derivedDataPath "$data/build" \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration -destination-timeout 900 \
    "$@" DEVELOPMENT_TEAM="$team" >"$data/xcode.log" 2>&1 </dev/null && return
  if [ -z "$auto" ] && grep -q "is not installed" "$data/xcode.log" && [ -z "${downloaded:-}" ]; then
    downloaded=1
    say "Xcode still needs its parts for iOS and watchOS. Downloading them, which can take a long time."
    xcodebuild -downloadPlatform iOS && xcodebuild -downloadPlatform watchOS && xcode_build "$@"
    return
  fi
  return 1
}

why_not() {
  local log=$data/xcode.log
  if grep -qiE "no accounts?\b|session.*expired|unable to log in|sign in" "$log"; then
    echo "Xcode is no longer signed in. Open Xcode → Settings → Accounts and sign in again with the same Apple ID."
  elif grep -qiE "license|first launch|runFirstLaunch" "$log"; then
    echo "Xcode was updated. Open it once and agree to what it asks."
  elif grep -qiE "bundle identifier.*(cannot|failed)|failed registering bundle|not available. please enter a different" "$log"; then
    echo "The app's name is already taken by another Apple ID. Use the Apple ID that installed it the first time."
  elif grep -qi "maximum" "$log"; then
    echo "Apple's limit for free Apple IDs is reached: 10 new apps a week, and 3 apps on an iPhone."
  else
    echo "Xcode could not build the app:"
    grep -E "error:" "$log" | sort -u | head -5
    echo "Everything it said is in: $log"
  fi
}

# Apple only signs for devices it knows, and Xcode reports a device when it builds for exactly that one.
introduce() {
  local kind udid scheme platform
  for kind in watch phone; do
    udid=$(saved "$kind")
    if [ -z "$udid" ] || [ "$(saved "known-$kind")" = "$team $udid" ]; then continue; fi
    if [ $kind = watch ]; then scheme=SkiTrackerWatch platform=watchOS; else scheme=SkiTracker platform=iOS; fi
    say "Preparing the $(name_of $kind). Keep it unlocked. This can take 15 minutes the first time."
    if xcode_build -scheme $scheme -destination "platform=$platform,id=$udid" build; then
      save "known-$kind" "$team $udid"
    else
      say "$(why_not)"
    fi
  done
}

build() {
  local file aside=$data/profiles built=$data/build/Build/Products/Release-iphoneos/SkiTracker.app
  [ -n "$auto" ] || introduce
  say "Building the app."
  # Xcode reuses its saved permissions until the last day, so they go aside to make it ask Apple for new ones.
  mkdir -p "$aside"
  for file in "$profiles"/*.mobileprovision; do
    case $(field "$file" Entitlements.application-identifier) in
      "$team.$id" | "$team.$id."* | "$team.*") mv "$file" "$aside/" ;;
    esac
  done
  if xcode_build -scheme SkiTracker -destination generic/platform=iOS clean build; then
    rm -rf "$aside" "$app"
    ditto "$built" "$app"
    save built "$(app_until)"
    rm -f "$data/failed"
    return
  fi
  mkdir -p "$profiles"
  for file in "$aside"/*.mobileprovision; do
    [ -e "$file" ] && mv -n "$file" "$profiles/"
  done
  rm -rf "$aside"
  save failed "$(date +%s)"
  problem=$(why_not)
  return 1
}

# MARK: Installing

put_on() {
  local kind=$1 path=$app udid
  udid=$(saved "$kind")
  if [ "$kind" = watch ]; then path=$app/Watch/SkiTrackerWatch.app; fi
  if ! permission "$path/embedded.mobileprovision" | grep "$udid" >/dev/null; then
    rm -f "$data/known-$kind"
    problem="Apple doesn't know this $(name_of "$kind") yet, so it has to be prepared again."
    return 1
  fi
  say "Installing on the $(name_of "$kind")."
  if xcrun devicectl device install app --device "$udid" --timeout 600 "$path" >"$data/install-$kind.log" 2>&1 </dev/null; then
    save "until-$kind" "$(saved built)"
    say "The $(name_of "$kind") app works until $(when "$(saved built)")."
    return
  fi
  problem="The $(name_of "$kind") didn't take the app: $(grep -iE "error|reason|locked" "$data/install-$kind.log" | head -3)"
  return 1
}

# MARK: By itself

renew() {
  local kind now due= here=
  now=$(date +%s)
  problem=
  for kind in phone watch; do
    if [ -n "$(saved $kind)" ] && [ "$(saved until-$kind 0)" -lt $((now + 5 * day)) ]; then due="$due $kind"; fi
  done
  [ -n "$due" ] || return 0
  for kind in $due; do
    if is_here "$(saved "$kind")"; then here="$here $kind"; fi
  done
  if [ -z "$here" ]; then
    problem="It hasn't been on the same Wi-Fi as this Mac."
  elif [ "$(saved built 0)" -lt $((now + 6 * day)) ] && [ "$(saved failed 0)" -gt $((now - 6 * 3600)) ]; then
    problem="Building the app failed. Double-click Install.command to see why."
  elif [ "$(saved built 0)" -ge $((now + 6 * day)) ] || build; then
    for kind in $here; do put_on "$kind" || say "$problem"; done
  else
    say "$problem"
  fi
  for kind in $due; do
    if [ "$(saved until-$kind 0)" -lt $((now + 2 * day)) ] && [ "$(saved told 0)" -lt $((now - 12 * 3600)) ]; then
      save told "$now"
      say "Warned about the $(name_of $kind). $problem"
      notify "The $(name_of $kind) app stops working on $(when "$(saved until-$kind 0)"). $problem"
    fi
  done
}

every_hour() {
  local folder
  folder=$(pwd | sed 's/&/\&amp;/g; s/</\&lt;/g')
  mkdir -p "$(dirname "$agent")"
  cat >"$agent" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$label</string>
<key>ProgramArguments</key><array>
<string>/usr/bin/caffeinate</string><string>-i</string><string>/bin/bash</string><string>$folder/Install.command</string><string>--auto</string>
</array>
<key>StartCalendarInterval</key><dict><key>Minute</key><integer>20</integer></dict>
<key>ProcessType</key><string>Background</string>
</dict></plist>
PLIST
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null
  launchctl bootstrap "gui/$(id -u)" "$agent"
}

over_wifi() {
  local tries=0 udid
  udid=$(saved phone)
  if [ -z "$udid" ] || [ -n "$(saved wifi)" ]; then return; fi
  say "Last check: unplug the iPhone now, and keep it on the same Wi-Fi as this Mac.
(To skip this, type s and press Return.)"
  while [ $tries -lt 30 ]; do
    if devices | awk -F'\t' -v id="$udid" '$2 == id && $5 == "here" && $6 == "localNetwork" {found = 1} END {exit !found}' &&
      xcrun devicectl device info lockState --device "$udid" --timeout 20 >/dev/null 2>&1 </dev/null; then
      save wifi yes
      say "It works without the cable."
      return
    fi
    if skipped; then return; fi
    tries=$((tries + 1))
  done
  say "This Mac can't see the iPhone over Wi-Fi. Check that both are on the same Wi-Fi and not on a guest network.
Until that works, connect the cable once every few days. The Mac then renews the app within an hour."
}

# MARK: Start

main() {
  local kind before answer
  cd "$(dirname "$0")" || exit 1
  mkdir -p "$data"
  case ${1:-} in
    --off)
      launchctl bootout "gui/$(id -u)/$label" 2>/dev/null
      rm -rf "$agent" "$data"
      say "The Mac no longer renews Ski Tracker. Double-click Install.command to turn it on again."
      return ;;
    --auto)
      auto=1
      tail -n 300 "$data/log.txt" >"$data/log.old" 2>/dev/null
      mv -f "$data/log.old" "$data/log.txt"
      exec >>"$data/log.txt" 2>&1
      only_one_at_a_time
      team=$(saved team)
      find_xcode
      renew
      return ;;
  esac

  case $PWD/ in
    "$HOME/Desktop/"* | "$HOME/Documents/"* | "$HOME/Downloads/"* | "$HOME/Library/Mobile Documents/"*)
      fail "Please move the ski-tracker folder to your home folder first. macOS doesn't let the automatic renewal read this one." ;;
  esac
  if ! find_xcode; then
    open "macappstore://apps.apple.com/app/id497799835"
    fail "This needs Xcode, Apple's free developer program. The App Store opens now. Install it, open it once,
choose iOS and watchOS when it asks, and then start this again."
  fi
  if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
    open -a "$xcode"
    say "Xcode opens now. Agree to its terms, and choose iOS and watchOS when it asks. I'm waiting for it."
    until xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; do sleep 4; done
  fi
  only_one_at_a_time

  if [ -d .git ] && [ "${1:-}" != --updated ]; then
    before=$(git rev-parse HEAD)
    git pull -q --ff-only 2>/dev/null || say "Couldn't get the newest version, so I'm using this one."
    if [ "$(git rev-parse HEAD)" != "$before" ]; then
      rm -rf "$data/lock"
      exec ./Install.command --updated
    fi
  fi
  ./scripts/generate.sh >"$data/generate.log" 2>&1 || fail "The project could not be created: $(tail -3 "$data/generate.log")"
  choose_team
  choose_device phone
  choose_device watch
  [ -n "$(saved phone)$(saved watch)" ] || fail "There is no iPhone or Watch to install it on."

  say "If the Mac asks for its password so that codesign can use a key, enter it and choose Always Allow."
  build || fail "$problem"
  for kind in phone watch; do
    [ -n "$(saved $kind)" ] || continue
    until put_on $kind; do
      say "$problem"
      read -r -p "Unlock the $(name_of $kind) and press Return to try again, or type s to skip it: " answer || break
      [ "$answer" = s ] && break
      [ -e "$data/known-$kind" ] || build || say "$problem"
    done
  done
  [ -n "$(saved until-phone)$(saved until-watch)" ] || fail "Nothing was installed. Double-click Install.command to try again."
  every_hour || say "The automatic renewal could not be turned on."
  over_wifi
  say "Done. If the iPhone says it doesn't trust the developer: Settings → General → VPN & Device Management → your Apple ID → Trust.
Then open the app on both, and allow location, and Health on the Watch.

From now on this Mac renews the app by itself when it's switched on and the iPhone and Watch are on the same Wi-Fi.
Before a ski trip, double-click Install.command to start with the full 7 days, and open both apps once."
}

main "$@"
exit

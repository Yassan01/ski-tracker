#!/bin/bash
# Creates SkiTracker.xcodeproj, which you then open in Xcode. Run it again after an update.
set -euo pipefail
cd "$(dirname "$0")/.."

# Keeps the team you picked in Xcode.
DEVELOPMENT_TEAM=$(grep -m1 -oE 'DEVELOPMENT_TEAM = "?[A-Z0-9]{10}' SkiTracker.xcodeproj/project.pbxproj 2>/dev/null | grep -oE '[A-Z0-9]{10}$' || true)
export DEVELOPMENT_TEAM

# XcodeGen's official release, checked before it runs. Homebrew compiles it from scratch on Intel Macs.
tools=$(mktemp -d)
trap 'rm -rf "$tools"' EXIT
curl -fsSL --retry 3 -o "$tools/xcodegen.zip" https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip
echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  $tools/xcodegen.zip" | shasum -a 256 -c -
unzip -q "$tools/xcodegen.zip" -d "$tools"
"$tools/xcodegen/bin/xcodegen"

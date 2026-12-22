#!/bin/bash
# Creates SkiTracker.xcodeproj on a build machine.
set -euo pipefail
cd "$(dirname "$0")/.."
tools=${RUNNER_TEMP:-$(mktemp -d)}
# The official release, because Homebrew compiles it from scratch on Intel Macs.
curl -fsSL --retry 3 -o "$tools/xcodegen.zip" https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip
echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  $tools/xcodegen.zip" | shasum -a 256 -c
unzip -qo "$tools/xcodegen.zip" -d "$tools"
"$tools/xcodegen/bin/xcodegen"

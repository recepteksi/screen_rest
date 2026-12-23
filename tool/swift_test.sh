#!/bin/bash
# The Swift tests of the example's RunnerTests, with coverage:
#   tool/swift_test.sh ios|macos     (writes coverage/swift-<system>.json)
set -euo pipefail
cd "$(dirname "$0")/.."
system=$1
out=$PWD/coverage
mkdir -p "$out"
rm -rf "build/swift-$system.xcresult"
if [ "$system" = macos ]; then
  target="platform=macOS"
  build=(macos)
else
  phone=$(xcrun simctl list devices available | grep -m1 -oE 'iPhone.*\([0-9A-F-]{36}\)' | grep -oE '[0-9A-F-]{36}')
  target="platform=iOS Simulator,id=$phone"
  build=(ios --simulator)
fi
(cd example && flutter build "${build[@]}" --debug --config-only)
# TEST_RUNNER_CI arrives in the tests as CI.
TEST_RUNNER_CI=${CI:-} xcodebuild test -quiet \
  -workspace "example/$system/Runner.xcworkspace" -scheme Runner \
  -destination "$target" -derivedDataPath "build/swift-$system" \
  -enableCodeCoverage YES -resultBundlePath "build/swift-$system.xcresult"
xcrun xccov view --report --json "build/swift-$system.xcresult" > "$out/swift-$system.json"

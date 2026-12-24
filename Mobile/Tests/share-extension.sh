#!/bin/bash
# Use a dedicated, booted test simulator. The fixture creates one test idea.
set -euo pipefail
cd "$(dirname "$0")"
sim="${1:?Pass the UDID of a booted iPhone test simulator}"
if xcrun simctl get_app_container "$sim" local.paper.TestHost app >/dev/null 2>&1; then
    echo "The share fixture is already installed on this simulator." >&2
    exit 1
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/Host.app"
cp ShareHost/Info.plist "$work/Host.app"
xcrun --sdk iphonesimulator swiftc -parse-as-library \
  -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  -target "$(uname -m)-apple-ios17.0-simulator" ShareHost/Host.swift -o "$work/Host.app/Host"
codesign --sign - --force "$work/Host.app"
xcrun simctl install "$sim" "$work/Host.app"
trap 'xcrun simctl uninstall "$sim" local.paper.TestHost || true; rm -rf "$work"' EXIT
xcodebuild -project ../iOS/PaperPrompter.xcodeproj -scheme PaperPrompter \
  -destination "id=$sim" -parallel-testing-enabled NO \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) PAPER_SHARE_TEST' \
  -only-testing:FlowTests/ShareTests test

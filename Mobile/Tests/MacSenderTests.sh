#!/bin/bash
# Run on macOS with a checkout of the Mac app that includes PhoneTransfer.swift.
set -euo pipefail
cd "$(dirname "$0")/../.."
receiver="${1:-Sources/PhoneTransfer.swift}"
if [[ ! -f "$receiver" ]]; then
    echo "Pass the path to Paper Prompter 2.2’s Sources/PhoneTransfer.swift." >&2
    exit 1
fi
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
swiftc -swift-version 5 -parse-as-library Mobile/Core/Idea.swift Mobile/iOS/App/MacSender.swift \
    "$receiver" Mobile/Tests/MacSenderTests.swift -o "$temp/interop"
"$temp/interop"

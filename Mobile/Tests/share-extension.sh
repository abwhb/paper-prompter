#!/bin/bash
# Use a dedicated, booted test simulator. The fixture leaves its test ideas in the notebook.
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
# A synthetic silent test pattern makes file integrity verifiable without private media.
ffmpeg -loglevel error -f lavfi -i "testsrc2=s=240x400:r=24:d=4" -pix_fmt yuv420p -c:v libx264 -movflags +faststart "$work/Host.app/sample.mp4"
codesign --sign - --force "$work/Host.app"
xcrun simctl install "$sim" "$work/Host.app"
trap 'xcrun simctl uninstall "$sim" local.paper.TestHost || true; rm -rf "$work"' EXIT
conditions='$(inherited) PAPER_SHARE_TEST'
# Opt in only on a fresh test simulator with no personal media.
if [[ "${TEST_PHOTOS:-0}" == "1" ]]; then
    xcrun simctl addmedia "$sim" "$work/Host.app/sample.mp4"
    conditions+=" PAPER_PHOTOS_TEST"
fi
start=$(date +%s)
xcodebuild -project ../iOS/PaperPrompter.xcodeproj -scheme PaperPrompter \
  -destination "id=$sim" -parallel-testing-enabled NO \
  "SWIFT_ACTIVE_COMPILATION_CONDITIONS=$conditions" \
  -only-testing:FlowTests/ShareTests test

# Discard the sender, then find the byte-identical copy inside the receiving app.
xcrun simctl uninstall "$sim" local.paper.TestHost
trap 'rm -rf "$work"' EXIT
group="$(xcrun simctl get_app_container "$sim" com.bigosoft.paperprompter group.com.bigosoft.paperprompter)"
python3 - "$group/Notebook" "$work/Host.app/sample.mp4" "$start" <<'PYEOF'
import json,pathlib,subprocess,sys
root,sample=map(pathlib.Path,sys.argv[1:3])
expected=sample.read_bytes()
found=set()
for path in root.glob("*/idea.json"):
    idea=json.loads(path.read_text())
    if idea.get("modified",0) < int(sys.argv[3]):continue
    if not idea.get("title","").startswith("Sample movie ") or not idea.get("reference"):continue
    movie=path.parent/idea["reference"]
    if movie.is_file() and movie.read_bytes()==expected:
        subprocess.run(["ffmpeg","-loglevel","error","-xerror","-i",str(movie),"-f","null","-"],check=True)
        found.add(idea["source"])
assert {"","https://www.instagram.com/reel/DEMO/"}.issubset(found), "Missing video or accompanying source URL"
print("Standalone video and video with source link matched and decoded after removing sender")
PYEOF

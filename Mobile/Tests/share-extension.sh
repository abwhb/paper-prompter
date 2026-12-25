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
reel="https://www.instagram.com/reel/DEMO/"
for path in root.glob("*/idea.json"):
    idea=json.loads(path.read_text())
    if idea.get("modified",0) < int(sys.argv[3]): continue
    title=idea.get("title","")
    if not title.startswith(("Sample movie ", "Camera angle ")): continue
    kind=title.split()[2]
    expected_source = {
        "video": "", "excerpt": "", "xpost": "https://x.com/studio/status/12345",
        "tiktok": "https://vm.tiktok.com/ZDemo/", "web": "https://example.org/research?page=2#methods",
    }.get(kind, reel)
    assert idea["source"] == expected_source, (kind, "wrong source")
    if kind in {"url","link","broken","invalid","xpost","web","excerpt"}:
        assert not idea.get("reference"), (kind, "unexpected video")
        assert list(path.parent.iterdir()) == [path], (kind, "orphaned video")
    else:
        movie=path.parent/idea["reference"]
        assert movie.is_file() and movie.read_bytes()==expected, (kind, "different movie bytes")
        subprocess.run(["ffmpeg","-loglevel","error","-xerror","-i",str(movie),"-f","null","-"],check=True)
    if kind in {"combined","file-url","alternate","both","broken","invalid","link"}:
        assert idea["notes"]=="Example framing", (kind, "missing caption")
    if kind in {"web","xpost","tiktok"}:
        assert idea["notes"] == {"web":"Check the methodology.", "xpost":"Look at the opening line.",
                                  "tiktok":"Match the cut to the beat."}[kind], (kind, "lost caption")
    if kind=="excerpt":
        assert idea.get("sharedText") and idea["notes"]=="Start with the outcome, then explain how you got there."
    found.add(kind)
required={"excerpt","web","tiktok","xpost","url","link","broken","video","both","combined","file-url","alternate","invalid"}
assert required.issubset(found), ("missing cases",required-found)
print("Checked source links, link-only saves and offline playback after removing sender:", sorted(found))
PYEOF

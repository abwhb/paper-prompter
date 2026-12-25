#!/bin/bash
# Run only on a dedicated, English-language iPhone simulator with the app installed.
set -euo pipefail
cd "$(dirname "$0")"
sim="${1:?Pass the UDID of the booted iPhone test simulator}"
group=$(xcrun simctl get_app_container "$sim" com.bigosoft.paperprompter group.com.bigosoft.paperprompter)
xcrun simctl terminate "$sim" com.bigosoft.paperprompter 2>/dev/null || true
dir="$group/Notebook/$(uuidgen)"
mkdir -p "$group/Notebook"
edge="$group/Notebook/$(uuidgen)"
mkdir "$dir" "$edge"
trap 'rm -f "$dir/check.m4a" "$dir/idea.json"; rm -f "$edge/quiet.m4a" "$edge/long.m4a" "$edge/idea.json"; rmdir "$dir" "$edge" || true' EXIT
sample=../Offline/vendor/whisper.cpp/samples/jfk.wav
ffmpeg -loglevel error -i "$sample" -af volume=0 -ar 44100 -ac 1 -c:a aac "$edge/quiet.m4a"
ffmpeg -loglevel error -stream_loop 16 -i "$sample" -t 180 -ar 44100 -ac 1 -c:a aac "$edge/long.m4a"
ffmpeg -loglevel error -i "$sample" -ar 44100 -ac 1 -c:a aac "$dir/check.m4a"
python3 - "$dir" "$edge" <<'PY'
import json,pathlib,sys,time
p=pathlib.Path(sys.argv[1])
entry=dict(version=1,id=p.name,modified=time.time(),pinned=True,script="",title="A line worth keeping",
           notes="Keep this line.",source="https://x.com/studio/status/12345",takes=[],voice=["check.m4a"],shots=[])
(p/"idea.json").write_text(json.dumps(entry))
e=pathlib.Path(sys.argv[2])
entry.update(id=e.name,source="https://vm.tiktok.com/ZDemo/",title="A quiet moment",notes="Leave room for a pause.",voice=["quiet.m4a","long.m4a"])
(e/"idea.json").write_text(json.dumps(entry))
PY
conditions='$(inherited) OFFLINE_SPEECH_TEST'
# Opt in only on a disposable simulator. Deny the mic before tapping Record.
if [[ "${TEST_DENIED_MIC:-0}" == "1" ]]; then
    xcrun simctl privacy "$sim" revoke microphone com.bigosoft.paperprompter
    conditions+=" RESEARCH_DENIED_MIC"
fi
xcodebuild -project ../iOS/PaperPrompter.xcodeproj -scheme PaperPrompter \
  -destination "id=$sim" -parallel-testing-enabled NO \
  "SWIFT_ACTIVE_COMPILATION_CONDITIONS=$conditions" \
  -only-testing:FlowTests/OfflineNoteTests test
python3 - "$dir" "$edge" <<'PY'
import pathlib,sys,json
p=pathlib.Path(sys.argv[1])
note=json.loads((p/"idea.json").read_text())
assert note["source"]=="https://x.com/studio/status/12345"
text=note["notes"].lower()
assert text.startswith("keep this line.\n") and "fellow americans" in text
assert text.count("country")==2 and len(text.splitlines())==2
assert note["voice"]==["check.m4a"] and (p/"check.m4a").stat().st_size>0
e=pathlib.Path(sys.argv[2])
other=json.loads((e/"idea.json").read_text())
assert other["source"]=="https://vm.tiktok.com/ZDemo/"
assert other["notes"]=="Leave room for a pause." and other["voice"]==["quiet.m4a","long.m4a"]
assert all((e/clip).stat().st_size>0 for clip in other["voice"])
print("Silence and cancelling at the duration limit both preserved text and audio.")
print("Saved offline transcript. Original note and AAC retained. Retry did not duplicate text.")
PY

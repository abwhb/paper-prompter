# Release checks

1. Start from a clean checkout. Bump the short version and bundle number in Resources/Info.plist.
2. Run `make test` in a Mac desktop session. Review the example windows in build/.work at normal and narrow widths. Verify editing, keyboard shortcuts, saving, reopening and restoring a previous draft or edit.
3. Run `make release` to build arm64 and x86_64 into one app. The default ZIP is a development preview. Mark it unnotarized wherever it appears.
4. To distribute a notarized build, use a Developer ID Application identity and an existing notarytool keychain profile. Pass DEVELOPER_ID and NOTARY_PROFILE in your environment to `make release`. The script applies hardened runtime signing, submits the app to Apple, staples the ticket and verifies Gatekeeper assessment. Never commit credentials or certificates.
5. Unpack the ZIP in a clean directory, verify both architectures, launch and check for update regressions. Publish only build/release/*.zip and SHA256SUMS with the matching tag. Verify the release links and checksum after downloading.

## Recording smoke test

Test denied access, a real microphone, a second camera, and a disconnected input. Record a ten-second take with a clap at each end. Play it back, check both claps against the picture and confirm the file has no text overlay. Repeat in voice-only mode. Stop during the countdown, test low storage, and check that starting a second take leaves the first one untouched. The automated tests never activate the camera or microphone.

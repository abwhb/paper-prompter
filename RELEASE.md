# Release checks

1. Start from a clean checkout. Bump the short version and bundle number in Resources/Info.plist.
2. Run `make test` in a Mac desktop session. Review the example windows in build/.work at normal and narrow widths. Verify editing, keyboard shortcuts, saving, reopening and restoring a previous draft or edit.
3. Run `make release` to build arm64 and x86_64 into one app. The default ZIP is a development preview. Mark it unnotarized wherever it appears.
4. To distribute a notarized build, use a Developer ID Application identity and an existing notarytool keychain profile. Pass DEVELOPER_ID and NOTARY_PROFILE in your environment to `make release`. The script applies hardened runtime signing, submits the app to Apple, staples the ticket and verifies Gatekeeper assessment. Never commit credentials or certificates.
5. Unpack the ZIP in a clean directory, verify both architectures, launch and check for update regressions. Publish only build/release/*.zip and SHA256SUMS with the matching tag. Verify the release links and checksum after downloading.

## Phone inbox checks

- Run `make test-phone` after the Android unit tests have populated the Gradle cache. The test uses JDK 17 or newer, the Android 36 SDK, an isolated loopback receiver, disposable keys and a scratch clipboard. Check Android QR decoding, acknowledged delivery, retry after a lost receipt, rejection of invalid messages and exact copied text.
- On both phones, test a fresh pairing, a link with a note, a script and a resend after turning Wi-Fi off. Verify that the Mac saves each idea once without replacing a live script. Check that **Use in prompter** archives the current draft first. Revoke the pairing, then verify that old codes no longer work. Don't include a real pairing code in screenshots or bug reports.
- With VoiceOver, verify inbox selection, receiver status, copy feedback and the delete confirmation. Check the optional iPhone QR import using AirDrop to a device you control. Delete the image afterward and revoke the test pairing.

## Recording smoke test

Test denied access, a real microphone, a second camera, and a disconnected input. Record a ten-second take with a clap at each end. Play it back, check both claps against the picture and confirm the file has no text overlay. Repeat in voice-only mode. Stop during the countdown, test low storage, and check that starting a second take leaves the first one untouched. The automated tests never activate the camera or microphone.

1. Choose an iPhone via Continuity Camera. Check the resolutions and available frame rates, then change quality between takes. Compare the connected status and the saved movie in QuickTime’s Movie Inspector. Reconnect and check preferences for the iPhone and built-in camera independently.
2. Open iPhone framing, disable Center Stage, and try the widest setting in the macOS Video menu. Confirm the app resets digital zoom to 1×. Compare the preview behind the script and in the sidebar against the movie at 1× and 2×, including a non-widescreen format if available.
3. Check settings stay locked during recording and export. For zoomed takes compare the cropped movie with its full-frame original in Originals. Confirm audio and duration match. Verify an interrupted export leaves the original playable.

## Disconnect regression

Use a dedicated test folder and a consenting tester. Set a short automatic recording limit in any unattended hardware test. Keep personal takes out of the test folder.

- With preview behind the text, record, stop and immediately switch cameras. Verify the selector locks until the new connection is ready. Switch microphones, repeat in the sidebar and press Disconnect. The saved file must remain playable and the camera indicator should go out when no other apps are using it.
- Check a rapid Start and Stop, application quit while connected, interruption during recording and a late picker event. Verify the app stays responsive, preserves any finalized take and can connect again. Cancel a pending permission request and confirm that granting it later cannot silently open a device.
- `make test` simulates the main-thread callback from a stopping session, preview moves, file delegate events, switch ordering and canceled permission requests without opening devices.
- With an iPhone and a separate microphone, tap Disconnect on the phone mid-take. Confirm the save message appears only after a successful file callback. Keep the app open, plug the phone back into the Mac, lock and mount it. Confirm the camera reappears, reconnect, record a second take and check both files independently. A missing or failed file must never receive the saved message.

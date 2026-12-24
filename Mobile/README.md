# First Draft

Collect a reference while scrolling, jot down why it worked, then rehearse your own version. First Draft keeps each idea, its script and its shot list together on your phone. Free, MIT licensed, no account or hosted database.

![First Draft on an iPhone simulator showing the notebook, script editor and rehearsal view](Brand/Preview.png)

[Try a sample idea](Examples/first-take.paper.json) · [iPhone source](iOS/) · [Android source](Android/) · [Mac app](../)

## Save a video on iPhone

1. In Photos or Files, select one video and tap **Share → First Draft**. If you don’t see the icon, swipe to the end of the apps row and choose **More → Edit**. Add First Draft to Favorites.
2. Check the preview, add a thought if you like and tap **Save video**. Open **Notebook → Videos** to play it offline. The copy stays in First Draft if you delete the original.
3. For a Reel, open Instagram’s system share sheet and choose **First Draft**. When Instagram sends just a URL, tap **Save link** to bookmark it or **Add video from Photos** to pair it with a copy you have permission to use. If you only see **Copy link**, paste it into a new idea. You can attach a video later from the Notes tab.

A bookmark still needs access to the original post. Only the **Saved video** label means there’s an offline copy. The iPhone app accepts one playable MOV, MP4 or M4V up to 500 MB. When the sender includes both a file and a link, First Draft keeps them together.

![iPhone simulator sharing a four-second test video, confirming the save and opening the saved copy](Brand/Share.png)

## Go from idea to script

1. Add a voice note about what caught your attention. On supported devices and languages, the app requests on-device transcription. If recognition fails, the original voice recording stays available. You can always type.
2. Turn the thought into a script. Try two openings with the sample, check off shots and rehearse. Adjust the reading speed and type size before recording. The words stay off the recorded video.
3. Send a script to the [Mac app](../) as plain text. For an AI collaborator, share the agent brief, review the response and paste the words you want to keep. Review links and private notes before sharing with another service.

## What stays on the phone

- Each idea is a local file. The iPhone app and its share extension use the same App Group folder. Device backups depend on your OS and settings.
- The share extension also accepts plain text. The app never downloads a movie from a link.
- iPhone voice notes last up to 55 seconds each. The app requires [on-device recognition](https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition) and keeps the audio if recognition is unavailable. There is no bundled language model or per-minute service.
- **Work with an agent** makes a brief you can inspect before copying. An agent can see only what you choose to give it through this workflow. Paste a proposed draft and save it as a separate script to keep both versions.

## Updating from Paper Prompter

First Draft is the new name of the mobile app. The app identifiers, shared folder, and `.paper.json` format stay the same. Install the update over your previous version to keep local ideas and recordings. Keep using [Paper Prompter on Mac](../) for desktop recording. The Xcode project and scheme retain their original internal names.

## Take an idea to another phone

Export a `.paper.json` file through the system share sheet. Use AirDrop, Files or another destination you choose, then import it on the second phone. The new idea gets its own ID. The file includes the title, source URL, notes, script and checklist. Transfer audio and video separately. Copies are independent and edits do not sync. Back up important material before uninstalling.

## Build the iPhone app

Open [PaperPrompter.xcodeproj](iOS/PaperPrompter.xcodeproj) in Xcode 26 or newer. Choose the PaperPrompter scheme and an iPhone simulator running iOS 17 or newer. Run the UI tests with Product → Test. Use a real phone for Instagram, microphone, offline speech and camera checks.

For a device build, select your developer team for the app and share extension. Set the same unique base identifier in PAPER_ID for both targets in Debug and Release. The extension adds .Share. Register the matching App Group (group. followed by your base identifier), replace the group string in [Paper.entitlements](iOS/Paper.entitlements), and enable that group on both targets. Keep signing assets out of Git.

To exercise the share sheet, use a dedicated, booted iPhone simulator in English with FFmpeg and Python 3 installed on your Mac. From the repository root run `Mobile/Tests/share-extension.sh SIMULATOR_UDID`. A temporary host shares sample text, a silent MP4 and an MP4 with a fictional Reel link. The test opens the saved videos, removes the host, then compares and decodes the copies. It leaves the test ideas in the simulator. To test the link and Photos picker together, run the same command with `TEST_PHOTOS=1` on a fresh simulator with an empty photo library. This adds a four-second test pattern to Photos. Neither test signs in to Instagram.

Run the portable model and script checks from the repository root.

```sh
swiftc Mobile/Core/Idea.swift Sources/Script.swift Mobile/Tests/main.swift -o /tmp/paper-checks
/tmp/paper-checks
```

[Report a problem](https://github.com/abwhb/paper-prompter/issues) with your device, OS version and steps. Please leave out private links, scripts and recordings.

## Android companion preview

Open [Android](Android/) in Android Studio with JDK 17, SDK 36 and Build Tools 36.0.0 installed. From that directory run `./gradlew :app:assembleDebug` and use an Android 12 or newer device. This is a source preview. Hardware testing is pending.

In your gallery or Files, share a single video (up to 500 MB) to **First Draft** and confirm **Save video**. To pair a bookmark with a clip, share the link and tap **Add video from device**. Playback depends on the codecs your phone supports.

Share text or a link, write notes, dictate with a supported on-device speech service, build a shot list and rehearse with speed, type and mirror controls. **Save a copy** and **Import** exchange the same draft files as iPhone. **Share script** sends text and **Agent brief** prepares a request for a writing assistant. Android currently saves the transcript only. Camera recording and voice note playback are iPhone features.

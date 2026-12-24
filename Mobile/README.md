# First Draft

Collect a reference while scrolling, jot down why it worked, then rehearse your own version. First Draft keeps each idea, its script and its shot list together on your phone. Free, MIT licensed, no account or hosted database.

![First Draft on an iPhone simulator showing the notebook, script editor and rehearsal view](Brand/Preview.png)

[Try a sample idea](Examples/first-take.paper.json) · [iPhone source](iOS/) · [Android source](Android/) · [Mac app](../)

## Try it on iPhone

1. Share a post from Instagram through the system share sheet. Pick **First Draft** in More. If your app only offers Copy Link, paste the URL in a new idea. A link stays a bookmark. The original post must still be accessible when you open it. For a copy of a video you own, share the actual movie file from Photos or Files.
2. Add a voice note about what caught your attention. On supported devices and languages, the app requests on-device transcription. If recognition fails, the original voice recording stays available. You can always type.
3. Turn the thought into a script. Try two openings with the sample, check off shots and rehearse. Adjust the reading speed and type size before recording. The words stay off the recorded video.
4. Send a script to the [Mac app](../) as plain text. For an AI collaborator, share the agent brief, review the response and paste the words you want to keep. Review links and private notes before sharing with another service.

Tap the sliders in the prompter before opening the camera to choose 720p, 1080p or 4K. Zoom options depend on the selected lens and format. If the chosen resolution is unavailable, check the preview for the actual setting. Record a short test before filming a long take.

### What stays on the phone

- Each idea is a local file. The iPhone app and its share extension use the same App Group folder. Device backups depend on your OS and settings.
- The share extension accepts one shared link, text, or a local MOV, MP4 or M4V up to 500 MB. A private or deleted Reel can become unavailable. The app never fetches a movie from a link.
- iPhone voice notes last up to 55 seconds each. The app requires [on-device recognition](https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition) and keeps the audio if recognition is unavailable. There is no bundled language model or per-minute service.
- **Work with an agent** makes a brief you can inspect before copying. An agent can see only what you choose to give it through this workflow. Paste a proposed draft and save it as a separate script to keep both versions.

## Updating from Paper Prompter

First Draft is the new name of the mobile app. The app identifiers, shared folder, and `.paper.json` format stay the same. Install the update over your previous version to keep local ideas and recordings. Keep using [Paper Prompter on Mac](../) for desktop recording. The Xcode project and scheme retain their original internal names.

## Take an idea to another phone

Export a `.paper.json` file through the system share sheet. Use AirDrop, Files or another destination you choose, then import it on the second phone. The new idea gets its own ID. The file includes the title, source URL, notes, script and checklist. Transfer audio and video separately. Copies are independent and edits do not sync. Back up important material before uninstalling.

## Build the iPhone app

Open [PaperPrompter.xcodeproj](iOS/PaperPrompter.xcodeproj) in Xcode 26 or newer. Choose the PaperPrompter scheme and an iPhone simulator running iOS 17 or newer. Run the UI tests with Product → Test. Use a real phone for Instagram, microphone, offline speech and camera checks.

For a device build, select your developer team for the app and share extension. Set the same unique base identifier in PAPER_ID for both targets in Debug and Release. The extension adds .Share. Register the matching App Group (group. followed by your base identifier), replace the group string in [Paper.entitlements](iOS/Paper.entitlements), and enable that group on both targets. Keep signing assets out of Git.

To exercise the iOS share sheet, use a dedicated, booted iPhone simulator in English. From the repository root run `Mobile/Tests/share-extension.sh SIMULATOR_UDID`. This installs a temporary host app and shares sample text containing a fictional Reel link. It verifies the saved idea and the cleaned URL, removes the host, and leaves the idea in the test notebook. The test never signs in to Instagram.

Run the portable model and script checks from the repository root.

```sh
swiftc Mobile/Core/Idea.swift Sources/Script.swift Mobile/Tests/main.swift -o /tmp/paper-checks
/tmp/paper-checks
```

[Report a problem](https://github.com/abwhb/paper-prompter/issues) with your device, OS version and steps. Please leave out private links, scripts and recordings.

## Android companion preview

Open [Android](Android/) in Android Studio with JDK 17, SDK 36 and Build Tools 36.0.0 installed. From that directory run `./gradlew :app:assembleDebug` and use an Android 12 or newer device. This is a source preview. Hardware testing is pending.

Share text or a link, write notes, dictate with a supported on-device speech service, build a shot list and rehearse with speed, type and mirror controls. **Save a copy** and **Import** exchange the same draft files as iPhone. **Share script** sends text and **Agent brief** prepares a request for a writing assistant. Android currently saves the transcript only. Camera recording, voice playback and movie attachments are iPhone features.

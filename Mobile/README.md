# Someplace

Someplace is an open-source notebook for creators. Save a post, video or passage while you’re researching. Leave a voice note about what you want to remember. When you’re ready to film, turn your notes into a script and read it to camera.

Your notebook lives on your phone. No account required. The source is available under the [MIT license](../LICENSE). Download [Someplace on the App Store](https://apps.apple.com/app/id6851833848).

[Support](https://abwhb.github.io/paper-prompter/someplace/) · [iPhone privacy policy](https://abwhb.github.io/paper-prompter/someplace/privacy/)

![Someplace on an iPhone simulator showing the notebook, script editor and rehearsal view](Brand/Preview.png)

[Try a sample idea](Examples/first-take.paper.json) · [iPhone source](iOS/) · [Android source](Android/) · [Mac app](../)

## Send to Mac in 1.1

Open **Phone inbox** in [Paper Prompter 2.2.1 for Mac](https://github.com/abwhb/paper-prompter/releases/tag/v2.2.1) and enable receiving. The direct Mac preview is not notarized. On your iPhone open **More → Pair Mac**. Scan the private QR or import it using **Choose a QR image**. On Android, open **Pair Mac**. Use the same trusted Wi-Fi.

Open an idea. On iPhone choose **Share → Send to Mac** and confirm. On Android choose **Send to Mac**. The inbox gets a separate copy of the title, link, notes and script. Audio, video and checklists stay on the phone. Delivery waits for a receipt from the Mac. On iPhone check pending text in **More → Phone inbox**, retry or forget the Mac to discard pending copies. Deleting a note does not recall a copy you sent.

Run `Mobile/Tests/MacSenderTests.sh` on macOS for the Swift interop checks. No real pairing secrets are needed.

## Leave a note to yourself

Tap **New idea** on iPhone and start typing. You can skip the title. Tap the pin to keep a note at the top of your notebook. To talk instead, tap the waveform on the notebook or **Speak** inside a note. On Android, tap **Record**.

Record up to three minutes at a time. When you stop, the app saves the recording first, then adds the transcript to your note. Play the original whenever you like. If Auto gets the language wrong, pick a language and tap **Transcribe** beside that clip. You can edit the text directly.

Both apps include [multilingual Whisper Base](https://github.com/openai/whisper) in a [60 MB quantized file](https://huggingface.co/ggerganov/whisper.cpp/blob/main/ggml-base-q5_1.bin) and run it on the CPU with [whisper.cpp](https://github.com/ggml-org/whisper.cpp/tree/v1.9.6). There is no first-run download, speech API, account or usage fee. Whisper transcribes speech. It does not write or rewrite scripts. Accuracy varies by language, recording conditions and speaker. [Licenses](Offline/model/NOTICES.txt).

## Keep your research together

1. On X, TikTok, Instagram, a browser or another app that shares links, text or videos, choose **Share → Someplace**. On iPhone, use **More → Edit** in the apps row to add Someplace to Favorites.
2. On iPhone, **Save link** keeps a bookmark and any supplied caption. **Save video** keeps the actual file alongside its source when the sender includes a playable copy. **Save text** keeps a selected passage. You can leave the title blank.
3. Open **Research**. Tap the microphone on a saved item on iPhone, or **Record** on Android. Explain why you saved it, then stop. The audio and searchable transcript stay with that item. On iPhone, recording starts in Someplace because [Apple restricts microphone use in share extensions](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/ExtensionOverview.html).
4. Search for a phrase, source or handle. Use **All sources** in the iPhone Research view to narrow the list to one site. Ordinary typed notes stay in the main notebook.

Someplace recognizes X and Twitter, TikTok, Instagram, YouTube, Threads, Reddit, LinkedIn, Facebook, Pinterest and Bluesky. Other sites display their domain. The app reads what the sender provides locally, without accounts, remote link previews or redirect lookups. A link can require internet access and permission to view the original. A bookmark cannot play offline.

If a service only offers **Copy link**, paste it into **New idea → Add a link or video** on iPhone. If you already have an authorized copy of a clip, you can attach it from the Notes tab.

![iPhone simulator showing a test link shared to Someplace, the link preview and a saved note about a camera cut](Brand/Share.png)

## Keep a video offline on iPhone

In Photos or Files, select one playable MOV, MP4 or M4V up to 500 MB. Tap **Share → Someplace**, check the preview and tap **Save video**. When the sender provides both a file and a link, Someplace keeps them together.

Open **Notebook → Videos** to play the local copy. Deleting the original in Photos leaves the saved copy in Someplace.

![iPhone simulator showing a sample video shared to Someplace, a preview and an offline copy in the notebook](Brand/Offline.png)

## Go from idea to script

1. Open a note on iPhone and tap **Copy notes to script**. If you have already started writing, **Append notes to script** adds the text at the end.
2. Turn the thought into a script. Try two openings with the sample, check off shots and rehearse. Adjust the reading speed and type size before recording. The words stay off the recorded video.
3. Send a script to the [Mac app](../) as plain text. For an AI collaborator, share the agent brief, review the response and paste the words you want to keep. Review links and private notes before sharing with another service.

## What stays on the phone

- Each idea is a local file. The iPhone app and its share extension use the same App Group folder. Device backups depend on your OS and settings.
- The share extension also accepts plain text. The app never downloads a movie from a link.
- Voice notes and their transcripts stay on the device. You can cancel transcription on iPhone and retry from the saved recording. Deleting an idea also removes its saved media.
- **Work with an agent** makes a brief you can inspect before copying. An agent can see only what you choose to give it through this workflow. Paste a proposed draft and save it as a separate script to keep both versions.

## Updating an earlier build

Someplace replaces the earlier First Draft and Paper Prompter mobile builds. The app identifiers, shared folder, and `.paper.json` format stay the same. Install the update over your previous version to keep local ideas and recordings. Keep using [Paper Prompter on Mac](../) for desktop recording. The Xcode project and scheme retain their original internal names.

## Take an idea to another phone

Export a `.paper.json` file through the system share sheet. Use AirDrop, Files or another destination you choose, then import it on the second phone. The new idea gets its own ID. The file includes the title, source URL, notes, script and checklist. Transfer audio and video separately. Copies are independent and edits do not sync. Back up important material before uninstalling.

## Build the iPhone app

With CMake, Xcode 26 or newer and the iOS SDK installed, run the setup command from the repository root. It checks the hashes of the model and whisper.cpp source, then builds static libraries for iPhone and the host simulator architecture. These generated files stay out of Git.

```sh
Mobile/Offline/prepare.sh
```

Open [PaperPrompter.xcodeproj](iOS/PaperPrompter.xcodeproj). Choose the PaperPrompter scheme and an iPhone simulator running iOS 17 or newer. Run Product → Test. On a real phone, check social sharing, camera recording and voice notes in airplane mode.

For a device build, select your developer team for the app and share extension. Set the same unique base identifier in PAPER_ID for both targets in Debug and Release. The extension adds .Share. Register the matching App Group (group. followed by your base identifier), replace the group string in [Paper.entitlements](iOS/Paper.entitlements), and enable that group on both targets. Keep signing assets out of Git.

For a dedicated simulator only, run `TEST_DENIED_MIC=1 Mobile/Tests/voice-notes.sh SIMULATOR_UDID` to deny microphone access and test the voice button, filter, permission message and transcription of a public sample. This leaves microphone access denied on that simulator.

To exercise the share sheet, use a dedicated, booted iPhone simulator in English with FFmpeg and Python 3 installed on your Mac. From the repository root run `Mobile/Tests/share-extension.sh SIMULATOR_UDID`. The temporary sender supplies a silent MP4, fictional Instagram, TikTok, X and web links, captions and a selected passage in different combinations. It also simulates a missing file, a second file representation and HTML mislabeled as video. The test checks the saved link and caption, opens the videos, removes the sender, then compares and decodes the copies. It leaves the test ideas in the simulator. To test the link and Photos picker together, run the same command with `TEST_PHOTOS=1` on a fresh simulator with an empty photo library. This adds a four-second test pattern to Photos. Neither test signs in to Instagram.

For a live check, share a post from X, a video from TikTok and an authorized Instagram Reel directly to Someplace without tapping **Download**. Record the iOS and sender versions and whether the extension offers **Save link** or **Save video**. For a video, close Instagram, turn on airplane mode and reopen the idea in **Videos**. Play through the end. Repeat with downloads disabled. The simulator can verify how Someplace handles an attachment, but only a device check can establish which representations Instagram sends.

For the offline voice test, install the app on that simulator first, then run `Mobile/Tests/voice-notes.sh SIMULATOR_UDID`. It converts the speech sample supplied by whisper.cpp to AAC, checks retry, silence and cancellation on a three-minute clip, verifies the saved audio and text and removes its temporary entries.

Run the portable model and script checks from the repository root.

```sh
swiftc Mobile/Core/Idea.swift Sources/Script.swift Mobile/Tests/main.swift -o /tmp/paper-checks
/tmp/paper-checks
```

[Report a problem](https://github.com/abwhb/paper-prompter/issues) with your device, OS version and steps. Please leave out private links, scripts and recordings.

## Android companion preview

Follow the [Android setup and test instructions](Android/README.md). Run `Mobile/Offline/prepare.sh android` before building with Gradle. This is a source preview for Android 12 and newer. Hardware testing is pending.

In your gallery or Files, share a single video (up to 500 MB) to **Someplace** and confirm **Save video**. To pair a bookmark with a clip, share the link and tap **Add video from device**. Playback depends on the codecs your phone supports.

Share text or a link, record and play back voice notes, build a shot list and rehearse with speed, type and mirror controls. **Save a copy** and **Import** exchange the same draft files as iPhone. **Share script** sends text and **Agent brief** prepares a request for a writing assistant. Recording a video through the prompter is currently available on iPhone only.

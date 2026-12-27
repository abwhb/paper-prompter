# Android companion

## Save research

Share a post, text excerpt, article or video to **Someplace** using the Android share sheet. The saved idea opens immediately. Tap **Record** at the bottom of the screen to add a voice note to that idea. Your shared caption stays above the transcript.

Open **Notebook → Research** to find saved references. Search for a platform, a handle, a phrase from the post or a line you recorded. Each card has its own **Record** button. The source label recognizes X (including Twitter), TikTok, Instagram, Threads, YouTube, Reddit, LinkedIn, Facebook, Pinterest and Bluesky. Other sites show their hostname.

**Text** marks a shared excerpt. Ordinary notes you type stay in **All**. **Link** opens the original online. **Saved video** means you have a local file. If the sender provides a video, choose **Save video** to keep a copy. If the file fails, any accompanying link and caption are still saved. Short links stay intact and the app never requests a preview or downloads a video from a web page.

## Send to Mac

Use **Pair Mac** to scan the private code in Paper Prompter’s **Phone inbox**. Open a saved idea, finish any voice transcription and tap **Send to Mac**. The Mac receives a copy of the title, cleaned web link, notes (including transcript) and script. Audio, video and the shot list stay on your phone. Nothing is sent when you simply share a post into Someplace or record a note.

See [Local sharing](LOCAL_SHARING.md) for pairing, offline retries, moving between networks, copying into ChatGPT and the privacy model.

## Voice notes

Use **Record** from the notebook or within an idea. Stop at any time during the three-minute recording. The app saves the original audio before transcribing it locally with multilingual Whisper Base. Edit the transcript in your notes. To correct the detected language, choose a language from the **Auto** menu and tap **Transcribe** by that clip. The menu offers automatic detection and twelve explicit language choices.

Audio stays in private storage as mono 16 kHz PCM WAV. Leaving the app stops the microphone. If the process ends after saving but before transcription finishes, open the idea and tap **Transcribe** to retry. A draft file carries the note text without the recording. Deleting the idea deletes its clips.

## Build

Use JDK 17, Android SDK 36, Build Tools 36.0.0, NDK 27.1.12297006 and CMake 3.22.1. From the repository root, run the following commands.

```sh
Mobile/Offline/prepare.sh android
cd Mobile/Android
./gradlew :app:assembleDebug :app:testDebugUnitTest :app:lintDebug
```

The first setup downloads and checks the shared model and whisper.cpp source. The Android build packages the model and licenses in the APK. Voice transcription works without an internet connection or a phone speech recognition service. The app supports Android 12 and later on arm64-v8a phones and x86_64 emulators.

## Test

Run `tests/research.sh` with JDK 17 to check sample shares, tracking removal, captions, source labels, link filtering and search. The fixtures use fictional posts and never contact a social platform. After assembling the debug APK, run `JSON_JAR=/path/to/json.jar tests/research.sh` with a local `org.json` JVM jar to also check that shared text survives two draft transfers and ordinary notes keep their original format.

For a device check, share a TikTok short link and an X post separately. Record a different phrase in each, then reopen the app and search **Research** for each phrase. Check that each card has the expected link and transcript. Repeat with a web article, a selected sentence and a local video. Only the file should play offline.

Run `tests/voice.sh` from this directory after setup. This also needs FFmpeg and a host CMake with Ninja. It compiles the same JNI bridge for the host JVM and checks the WAV writer, an interrupted read, length limits, silence, draft separation, deletion, retry and a real transcript of the public sample included in whisper.cpp. It does not access the microphone.

For a device check, install the build, enable airplane mode and capture a note. Confirm that the timer stops, the transcript appears and playback works after restarting the app. Try changing notes during transcription, switching languages and denying microphone permission. Turn airplane mode off after testing.

# Android companion

Use **Record** from the notebook or within an idea. Stop at any time during the three-minute recording. The app saves the original audio before transcribing it locally with multilingual Whisper Base. Edit the transcript in your notes. To correct the detected language, choose a language from the **Auto** menu and tap **Transcribe** by that clip. The menu offers automatic detection and twelve explicit language choices.

Audio stays in private storage as mono 16 kHz PCM WAV. Leaving the app stops the microphone. If the process ends after saving but before transcription finishes, open the idea and tap **Transcribe** to retry. A draft file carries the note text without the recording. Deleting the idea deletes its clips.

## Build

Use JDK 17, Android SDK 36, Build Tools 36.0.0, NDK 27.1.12297006 and CMake 3.22.1. From the repository root, run the following commands.

```sh
Mobile/Offline/prepare.sh android
cd Mobile/Android
./gradlew :app:assembleDebug :app:lintDebug
```

The first setup downloads and checks the shared model and whisper.cpp source. The Android build packages the model and licenses in the APK. Voice transcription works without an internet connection or a phone speech recognition service. The app supports Android 12 and later on arm64-v8a phones and x86_64 emulators.

## Test

Run `tests/voice.sh` from this directory after setup. This also needs FFmpeg and a host CMake with Ninja. It compiles the same JNI bridge for the host JVM and checks the WAV writer, an interrupted read, length limits, silence, draft separation, deletion, retry and a real transcript of the public sample included in whisper.cpp. It does not access the microphone.

For a device check, install the build, enable airplane mode and capture a note. Confirm that the timer stops, the transcript appears and playback works after restarting the app. Try changing notes during transcription, switching languages and denying microphone permission. Turn airplane mode off after testing.

#!/usr/bin/env bash
# Requires a host JDK 17, CMake, Ninja, FFmpeg, and the prepared shared model.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname)" == Darwin && ! -f "${JAVA_HOME:-}/include/jni.h" ]]; then
  export JAVA_HOME="$(/usr/libexec/java_home -v 17)"
fi
if [[ -n "${JAVA_HOME:-}" ]]; then export PATH="$JAVA_HOME/bin:$PATH"; fi
if ! command -v cmake > /dev/null; then
  export PATH="${ANDROID_HOME:-$HOME/Library/Android/sdk}/cmake/3.22.1/bin:$PATH"
fi
bin=build/voice-test
src=app/src/main/java/com/bigosoft/paperprompter
cmake -S app/src/main/cpp -B "$bin" -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build "$bin" --target voice_jni -j 3
javac --release 17 -d "$bin" "$src"/VoiceFile.java "$src"/OfflineWhisper.java tests/VoiceTest.java
ffmpeg -v error -y -i ../Offline/vendor/whisper.cpp/samples/jfk.wav -f s16le -ar 16000 -ac 1 "$bin/jfk.pcm"
java -ea -cp "$bin" -Djava.library.path="$bin" com.bigosoft.paperprompter.VoiceTest \
  "$bin/jfk.pcm" ../Offline/model/ggml-base-q5_1.bin

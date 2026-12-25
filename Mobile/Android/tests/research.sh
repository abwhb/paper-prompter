#!/usr/bin/env bash
# Local JVM checks. No phone, Android SDK, network or microphone is needed.
set -euo pipefail
cd "$(dirname "$0")/.."
bin=build/research-test
mkdir -p "$bin"
javac --release 17 -d "$bin" app/src/main/java/com/bigosoft/paperprompter/Research.java tests/ResearchTest.java
java -ea -cp "$bin" com.bigosoft.paperprompter.ResearchTest

# Exercise the Android decoder itself if a local JVM org.json implementation is available.
if [[ -n "${JSON_JAR:-}" ]]; then
  classes=app/build/intermediates/javac/debug/compileDebugJavaWithJavac/classes
  sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
  classpath="$JSON_JAR:$classes:$sdk/platforms/android-36/android.jar"
  javac --release 17 -cp "$classpath" -d "$bin" tests/TransferTest.java
  java -ea -cp "$classpath:$bin" com.bigosoft.paperprompter.TransferTest
fi

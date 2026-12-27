#!/bin/sh
# Run after building testDebugUnitTest. Data, QR and clipboard are isolated from the real app.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cache="${GRADLE_USER_HOME:-$HOME/.gradle}/caches/modules-2/files-2.1"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}/platforms/android-36/android.jar"
cp="$work:$sdk"
for jar in "$cache"/com.google.zxing/core/3.5.3/*/core-3.5.3.jar "$cache"/org.json/json/20240303/*/json-20240303.jar; do
  test -f "$jar" || { echo "Run :app:testDebugUnitTest first." >&2; exit 1; }
  cp="$jar:$cp"
done
src=Mobile/Android/app/src/main/java/com/bigosoft/paperprompter
javac -encoding UTF-8 --release 17 -cp "$cp" -d "$work" "$src/MacWire.java" "$src/MacDelivery.java" Tests/Interop/PhonePeer.java
java -Djava.awt.headless=true -cp "$cp" com.bigosoft.paperprompter.PhonePeer build/.work/PhonePeer "$work"

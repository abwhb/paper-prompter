#!/usr/bin/env bash
# Download build inputs once. No network access is used by the app.
set -euo pipefail
cd "$(dirname "$0")"
version=1.9.6
source_hash=7ab15dc88022d2425ad94dcffd8abbf1b6d7018089b4e48d6b40780738e0b445
model_hash=422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898
mkdir -p vendor model build
fetch() {
    local dest=$1 hash=$2 url=$3
    if [[ ! -f "$dest" ]]; then
        curl --fail --location --show-error --retry 3 --output "$dest.part" "$url"
        printf '%s  %s\n' "$hash" "$dest.part" | shasum -a 256 --check
        mv "$dest.part" "$dest"
    fi
    printf '%s  %s\n' "$hash" "$dest" | shasum -a 256 --check
}
fetch model/ggml-base-q5_1.bin "$model_hash" https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base-q5_1.bin
src=vendor/whisper.cpp
tarball="vendor/whisper-$version.tar.gz"
fetch "$tarball" "$source_hash" "https://codeload.github.com/ggml-org/whisper.cpp/tar.gz/refs/tags/v$version"
if [[ ! -f "$src/.version" || "$(<"$src/.version")" != "$source_hash" ]]; then
    temp=$(mktemp -d vendor/extract.XXXXXX)
    tar -xzf "$tarball" --strip-components=1 -C "$temp"
    printf '%s\n' "$source_hash" > "$temp/.version"
    if [[ -e "$src" ]]; then mv "$src" "$temp.old"; fi
    mv "$temp" "$src"
fi
if [[ "${1:-}" == android ]]; then exit 0; fi
if ! command -v cmake >/dev/null; then
    export PATH="${ANDROID_HOME:-$HOME/Library/Android/sdk}/cmake/3.22.1/bin:$PATH"
fi
command -v cmake >/dev/null || { echo 'Install CMake for the iOS build.' >&2; exit 1; }
for sdk in iphoneos iphonesimulator; do
    arch=arm64
    if [[ $sdk == iphonesimulator ]]; then arch=$(uname -m); fi
    dir="build/$sdk"
    cmake -S "$src" -B "$dir" -G "Unix Makefiles" \
        -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$sdk" \
        -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 \
        -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF \
        -DWHISPER_BUILD_EXAMPLES=OFF -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_SERVER=OFF \
        -DGGML_OPENMP=OFF -DGGML_METAL=OFF -DGGML_BLAS=OFF -DGGML_NATIVE=OFF \
        -DGGML_ACCELERATE=ON
    cmake --build "$dir" --target whisper --parallel 4
    xcrun libtool -static -o "$dir/libLocalWhisper.a" "$dir/src/libwhisper.a" "$dir"/ggml/src/libggml*.a
done
